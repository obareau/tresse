import CTresse
import CoreMIDI
import Foundation

/// L'entrée MIDI : canaux 1 à 8 vers les pistes 1 à 8, les autres vers la piste choisie.
/// Un port virtuel « Tresse » est toujours ouvert pour les autres apps.
final class MIDI {
    struct Source: Equatable { let ref: MIDIEndpointRef, id: Int32, name: String }
    enum Choice: Equatable { case all, none, one(Int32, String) }

    private var client = MIDIClientRef(), port = MIDIPortRef(), inlet = MIDIEndpointRef()
    private var connected: [Source] = []
    private(set) var problem: String?
    var choice: Choice = MIDI.stored() { didSet { MIDI.store(choice); connect() } }

    // partagés avec le fil CoreMIDI
    private let lock = NSLock()
    private var track = 0, seen = 0, routed = [Int](repeating: 0, count: 128)
    var selected: Int { get { lock.lock(); defer { lock.unlock() }; return track } set { lock.lock(); track = newValue; lock.unlock() } }
    /// Compte les notes reçues, pour la lampe.
    var count: Int { lock.lock(); defer { lock.unlock() }; return seen }

    func start() {
        let e = MIDIClientCreateWithBlock("Tresse" as CFString, &client) { [weak self] n in
            if n.pointee.messageID == .msgSetupChanged { DispatchQueue.main.async { self?.connect() } }
        }
        guard e == noErr else { problem = "MIDI INDISPONIBLE"; return }
        MIDIInputPortCreateWithProtocol(client, "Entrée" as CFString, ._1_0, &port) { [weak self] list, _ in self?.receive(list) }
        MIDIDestinationCreateWithProtocol(client, "Tresse" as CFString, ._1_0, &inlet) { [weak self] list, _ in self?.receive(list) }
        MIDIObjectSetIntegerProperty(inlet, kMIDIPropertyUniqueID, 0x54524553)       // toujours le même : Logic le reconnaît d'une fois sur l'autre
        connect()
    }
    func stop() { if client != 0 { MIDIClientDispose(client); client = 0; port = 0 } }

    static func sources() -> [Source] {
        (0..<MIDIGetNumberOfSources()).map { i in
            let e = MIDIGetSource(i)
            var s: Unmanaged<CFString>?, id: Int32 = 0
            MIDIObjectGetStringProperty(e, kMIDIPropertyDisplayName, &s)
            MIDIObjectGetIntegerProperty(e, kMIDIPropertyUniqueID, &id)
            return Source(ref: e, id: id, name: (s?.takeRetainedValue() as String?) ?? "Sans nom")
        }
    }
    private func connect() {
        guard port != 0 else { return }
        let want = MIDI.sources().filter { s in
            switch choice { case .all: return true; case .none: return false; case .one(let id, _): return s.id == id }
        }
        for s in connected where !want.contains(s) { MIDIPortDisconnectSource(port, s.ref) }
        for s in want where !connected.contains(s) { MIDIPortConnectSource(port, s.ref, nil) }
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
    private static func stored() -> Choice {
        let d = UserDefaults.standard
        if let n = d.string(forKey: "midi.nom") { return .one(Int32(truncatingIfNeeded: d.integer(forKey: "midi.id")), n) }
        return d.bool(forKey: "midi.aucune") ? .none : .all
    }
    private static func store(_ c: Choice) {
        let d = UserDefaults.standard
        d.removeObject(forKey: "midi.nom"); d.removeObject(forKey: "midi.id"); d.set(c == .none, forKey: "midi.aucune")
        if case .one(let id, let n) = c { d.set(n, forKey: "midi.nom"); d.set(Int(id), forKey: "midi.id") }
    }

    private func receive(_ list: UnsafePointer<MIDIEventList>) {
        lock.lock(); defer { lock.unlock() }            // un seul écrivain à la fois dans la file du moteur
        for p in list.unsafeSequence() {
            let n = Int(p.pointee.wordCount)
            withUnsafeBytes(of: p.pointee.words) { raw in
                let words = raw.bindMemory(to: UInt32.self)
                var i = 0
                while i < min(n, words.count) {
                    let w = words[i], kind = w >> 28, status = (w >> 20) & 15, channel = Int((w >> 16) & 15), note = Int((w >> 8) & 0x7F), vel = Int32(w & 0x7F)
                    if kind == 2, status == 9 || status == 8 {
                        let on = status == 9 && vel > 0
                        if on { seen += 1 }
                        if on, channel >= trackCount { routed[note] = track }       // le relâchement suit sa note, même si la piste a changé
                        _ = tr_midi_note(Int32(channel < trackCount ? channel : routed[note]), Int32(note), on ? vel : 0)
                    }
                    i += kind < 3 ? 1 : kind < 5 ? 2 : 4
                }
            }
        }
    }
}
