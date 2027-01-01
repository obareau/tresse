import CTresse
import CoreMIDI
import Foundation

/// Le MIDI. En entrée, canaux 1 à 8 vers les pistes 1 à 8, les autres vers la piste choisie ; en sortie, piste 1 à 8 sur les canaux 1 à 8.
/// Deux ports virtuels « Tresse », un par sens, sont toujours ouverts aux autres apps.
final class MIDI {
    struct Source: Equatable { let ref: MIDIEndpointRef, id: Int32, name: String }
    enum Choice: Equatable { case all, none, one(Int32, String) }       // all, en sortie : le seul port « Tresse »
    enum Sync: String { case own = "interne", midi, link }

    private var client = MIDIClientRef(), port = MIDIPortRef(), exit = MIDIPortRef()
    private(set) var inlet = MIDIEndpointRef(), outlet = MIDIEndpointRef()
    private var connected: [Source] = []
    private(set) var problem: String?
    var choice: Choice = MIDI.stored("midi") { didSet { MIDI.store(choice, "midi"); connect() } }
    var out: Choice = MIDI.stored("midi.sortie") { didSet { MIDI.store(out, "midi.sortie"); hush(); connect(); mode() } }
    var sendClock = MIDI.memory?.bool(forKey: "horloge.envoi") ?? false { didSet { MIDI.memory?.set(sendClock, forKey: "horloge.envoi"); mode() } }
    var sync = Sync(rawValue: MIDI.memory?.string(forKey: "horloge") ?? "") ?? .own { didSet { MIDI.memory?.set(sync.rawValue, forKey: "horloge"); mode(was: oldValue) } }
    var shareStart = MIDI.memory?.bool(forKey: "link.depart") ?? false { didSet { MIDI.memory?.set(shareStart, forKey: "link.depart"); mode(was: .own) } }
    /// Le tempo à proposer en ouvrant une session Link.
    var tempo: () -> Float = { 120 }
    /// Un essai ne touche pas aux réglages.
    private static let memory: UserDefaults? = ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] == nil ? .standard : nil

    /// Dit au moteur ce qu'il envoie et ce qu'il suit.
    private func mode(was: Sync? = nil) {
        if let w = was { if sync == .link { _ = tr_link(true, shareStart, tempo()) } else if w == .link { _ = tr_link(false, false, tempo()) } }
        _ = tr_midi_mode(out != .none, out != .none && sendClock, sync == .midi)
    }

    // partagés avec le fil CoreMIDI
    private let lock = NSLock()
    private var leader: Int32?, heard: UInt64 = 0           // la source dont on suit l'horloge : une seule à la fois
    private var target = MIDIEndpointRef(), sounding = Set<UInt32>(), waiting: [tr_midi] = [], running = false
    private var controls: [(Int, Int, Int)] = []
    /// Les boutons d'un contrôleur : canal, numéro, valeur ; appelé sur le fil principal.
    var onControl: ((Int, Int, Int) -> Void)?
    private var track = 0, seen = 0, routed = [Int](repeating: 0, count: 128)
    var selected: Int { get { lock.lock(); defer { lock.unlock() }; return track } set { lock.lock(); track = newValue; lock.unlock() } }
    /// Compte les notes reçues, pour la lampe.
    var count: Int { lock.lock(); defer { lock.unlock() }; return seen }

    func start() {
        let e = MIDIClientCreateWithBlock("Tresse" as CFString, &client) { [weak self] n in
            if n.pointee.messageID == .msgSetupChanged { DispatchQueue.main.async { self?.connect() } }
        }
        guard e == noErr else { problem = "MIDI INDISPONIBLE"; return }
        MIDIInputPortCreateWithProtocol(client, "Entrée" as CFString, ._1_0, &port) { [weak self] list, from in self?.receive(list, Int32(truncatingIfNeeded: Int(bitPattern: from))) }
        MIDIDestinationCreateWithProtocol(client, "Tresse" as CFString, ._1_0, &inlet) { [weak self] list, _ in self?.receive(list, 0) }
        MIDIObjectSetIntegerProperty(inlet, kMIDIPropertyUniqueID, 0x54524553)       // toujours le même : Logic le reconnaît d'une fois sur l'autre
        MIDIOutputPortCreate(client, "Sortie" as CFString, &exit)
        MIDISourceCreateWithProtocol(client, "Tresse" as CFString, ._1_0, &outlet)
        MIDIObjectSetIntegerProperty(outlet, kMIDIPropertyUniqueID, 0x54524F55)
        if MIDI.memory == nil { for p in [inlet, outlet] { MIDIObjectSetIntegerProperty(p, kMIDIPropertyPrivate, 1) } }     // un essai ne joue pas dans les autres apps
        connect()
        mode(was: .own)
        running = true
        let t = Thread { [weak self] in while self?.send() == true { usleep(1500) } }
        t.qualityOfService = .userInteractive; t.name = "Sortie MIDI"
        t.start()
    }

    /// Ce qui est dû part avec son heure exacte, trois millisecondes d'avance au plus. Rend false quand c'est fini.
    private func send() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard running else { return false }
        var m = tr_midi()
        while tr_midi_next(&m) { waiting.insert(m, at: waiting.lastIndex { $0.host <= m.host }.map { $0 + 1 } ?? 0) }
        let limit = Double(mach_absolute_time()) + 0.003 * Audio.second
        while let m = waiting.first, m.host <= limit {
            waiting.removeFirst()
            let w = m.size == 1 ? 0x1000_0000 | UInt32(m.data.0) << 16 : 0x2000_0000 | UInt32(m.data.0) << 16 | UInt32(m.data.1) << 8 | UInt32(m.data.2)
            let key = UInt32(m.data.0 & 15) << 8 | UInt32(m.data.1)
            if m.size == 3 { if m.data.0 >> 4 == 9 { sounding.insert(key) } else { sounding.remove(key) } }
            post(w, UInt64(max(0, m.host)))
        }
        return true
    }
    private func post(_ word: UInt32, _ at: MIDITimeStamp) {
        var list = MIDIEventList(), w = word
        let p = MIDIEventListInit(&list, ._1_0)
        _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, p, at, 1, &w)
        MIDIReceivedEventList(outlet, &list)
        if target != 0 { MIDISendEventList(exit, target, &list) }
    }
    /// Relâche tout ce qui sonne dehors.
    private func hush() {
        lock.lock(); defer { lock.unlock() }
        guard outlet != 0 else { return }
        for k in sounding { post(0x2080_0000 | (k >> 8) << 16 | (k & 127) << 8, 0) }
        sounding = []
    }
    func stop() { hush(); lock.lock(); running = false; lock.unlock(); if client != 0 { MIDIClientDispose(client); client = 0; port = 0; outlet = 0 } }

    func sources() -> [Source] { (0..<MIDIGetNumberOfSources()).map { MIDI.about(MIDIGetSource($0)) }.filter { $0.ref != outlet } }
    func destinations() -> [Source] { (0..<MIDIGetNumberOfDestinations()).map { MIDI.about(MIDIGetDestination($0)) }.filter { $0.ref != inlet } }
    /// Un bus IAC rend ce qu'on lui donne : y envoyer et l'écouter à la fois tournerait en rond.
    private static func loops(_ a: MIDIEndpointRef, _ b: MIDIEndpointRef) -> Bool {
        var x = MIDIEntityRef(), y = MIDIEntityRef(), d: Unmanaged<CFString>?
        guard MIDIEndpointGetEntity(a, &x) == noErr, MIDIEndpointGetEntity(b, &y) == noErr, x == y, x != 0 else { return false }
        return MIDIObjectGetStringProperty(a, kMIDIPropertyDriverOwner, &d) == noErr && (d?.takeRetainedValue() as String?)?.contains("IAC") == true
    }
    private static func about(_ e: MIDIEndpointRef) -> Source {
            var s: Unmanaged<CFString>?, id: Int32 = 0
            MIDIObjectGetStringProperty(e, kMIDIPropertyDisplayName, &s)
            MIDIObjectGetIntegerProperty(e, kMIDIPropertyUniqueID, &id)
            return Source(ref: e, id: id, name: (s?.takeRetainedValue() as String?) ?? "Sans nom")
    }
    private func connect() {
        guard port != 0 else { return }
        var to = MIDIEndpointRef()
        if case .one(let id, _) = out { to = destinations().first { $0.id == id }?.ref ?? 0 }
        lock.lock(); target = to; lock.unlock()
        let want = sources().filter { s in
            if to != 0, MIDI.loops(s.ref, to) { return false }
            switch choice { case .all: return s.name != "Tresse" && MIDI.memory != nil;       // deux Tresse ouvertes ne s'écoutent pas l'une l'autre ; un essai n'écoute personne
            case .none: return false; case .one(let id, _): return s.id == id }
        }
        for s in connected where !want.contains(s) { MIDIPortDisconnectSource(port, s.ref) }
        for s in want where !connected.contains(s) { MIDIPortConnectSource(port, s.ref, UnsafeMutableRawPointer(bitPattern: Int(s.id))) }
        connected = want
    }
    var label: String {
        if let p = problem { return p }
        switch choice {
        case .all: return "toutes"
        case .none: return "aucune"
        case .one(_, let n): return connected.isEmpty ? n + " (débranchée)" : n
        }
    }
    var clockLabel: String {
        switch sync {
        case .own: return sendClock && out != .none ? "interne, envoyée" : "interne"
        case .midi: return tr_state().sync == 2 ? "MIDI reçue" : "attend le MIDI"
        case .link: let n = Int(tr_link_peers()); return n == 0 ? "Link, seul" : "Link, \(n + 1) apps"
        }
    }
    private static func stored(_ k: String) -> Choice {
        guard let d = memory else { return .all }
        if let n = d.string(forKey: k + ".nom") { return .one(Int32(truncatingIfNeeded: d.integer(forKey: k + ".id")), n) }
        return d.bool(forKey: k + ".aucune") ? .none : .all
    }
    private static func store(_ c: Choice, _ k: String) {
        guard let d = memory else { return }
        d.removeObject(forKey: k + ".nom"); d.removeObject(forKey: k + ".id"); d.set(c == .none, forKey: k + ".aucune")
        if case .one(let id, let n) = c { d.set(n, forKey: k + ".nom"); d.set(Int(id), forKey: k + ".id") }
    }

    /// L'horloge, le départ, l'arrêt et la position. La première source qui bat est suivie, jusqu'à une seconde de silence.
    private func realtime(_ w: UInt32, _ from: Int32, _ stamp: UInt64) {
        let s = Int32((w >> 16) & 0xFF), now = stamp == 0 ? mach_absolute_time() : stamp
        guard [0xF2, 0xF8, 0xFA, 0xFB, 0xFC].contains(s) else { return }
        if leader != from { guard leader == nil || Double(now) - Double(heard) > Audio.second else { return }; leader = from }
        heard = now
        _ = tr_midi_realtime(s, Int32((w >> 8) & 127 | (w & 127) << 7), Double(now))
    }
    private func handControls() {
        lock.lock(); let all = controls; controls = []; lock.unlock()
        for (c, n, v) in all { onControl?(c, n, v) }
    }
    private func receive(_ list: UnsafePointer<MIDIEventList>, _ from: Int32) {
        lock.lock(); defer { lock.unlock() }            // un seul écrivain à la fois dans la file du moteur
        for p in list.unsafeSequence() {
            let n = Int(p.pointee.wordCount), stamp = p.pointee.timeStamp
            withUnsafeBytes(of: p.pointee.words) { raw in
                let words = raw.bindMemory(to: UInt32.self)
                var i = 0
                while i < min(n, words.count) {
                    let w = words[i], kind = w >> 28, status = (w >> 20) & 15, channel = Int((w >> 16) & 15), note = Int((w >> 8) & 0x7F), vel = Int32(w & 0x7F)
                    if kind == 1 { realtime(w, from, stamp) }
                    if kind == 2, status == 9 || status == 8 {
                        let on = status == 9 && vel > 0
                        if on { seen += 1 }
                        if on, channel >= trackCount { routed[note] = track }       // le relâchement suit sa note, même si la piste a changé
                        _ = tr_midi_note(Int32(channel < trackCount ? channel : routed[note]), Int32(note), on ? vel : 0)
                    }
                    if kind == 2, status == 11, note < 120 {        // au-delà, des ordres de service
                        seen += 1
                        if controls.isEmpty { DispatchQueue.main.async { [weak self] in self?.handControls() } }
                        controls.append((channel, note, Int(vel)))
                    }
                    i += kind < 3 ? 1 : kind < 5 ? 2 : 4
                }
            }
        }
    }
}
