import Foundation

/// Un bouton de contrôleur relié à un réglage de la façade.
struct Link: Equatable {
    var channel: Int, cc: Int, zone: Zone
    /// La piste réglée ; nil : la piste choisie.
    var track: Int?
    /// Un bouton rotatif sans fin, qui envoie des crans ; ou une touche qui fait elle-même la bascule.
    var other = false
    var key: Int { channel << 7 | cc }
    var tag: String { channel == 0 ? "\(cc)" : "\(channel + 1)·\(cc)" }
}

/// Le contrôle par CC : apprendre les liaisons, les garder, et traduire ce que le contrôleur envoie.
/// Les liaisons vont avec le matériel, pas avec la musique : elles ont leur propre fichier.
final class Remote {
    static var file: URL { Store.folder.appendingPathComponent("commandes-midi.json") }
    private(set) var links: [Link] = []
    /// Un bouton attend de passer par la valeur affichée avant de la prendre : rien ne saute.
    var soft = true { didSet { if soft != oldValue { save() } } }
    var learning = false { didSet { target = nil; onChange() } }
    var target: Zone? { didSet { onChange() } }

    var read: (Link) -> (Knob, Float) = { _ in (P.all[0], 0) }, write: (Link, Float) -> Void = { _, _ in }
    var press: (Link, Bool) -> Void = { _, _ in }, tell: (String) -> Void = { _ in }, onChange: () -> Void = {}, name: (Link) -> String = { _ in "" }
    private var seen: [Int: Float] = [:], put: [Int: Float] = [:], down: Set<Int> = [], learnt: (Int, Double) = (-1, 0)

    func link(_ z: Zone) -> Link? { links.first { $0.zone == z } }
    func change(_ z: Zone, _ f: (inout Link) -> Void) { if let i = links.firstIndex(where: { $0.zone == z }) { f(&links[i]); seen = [:]; put = [:]; down = []; save(); onChange() } }
    func forget(_ z: Zone) { links.removeAll { $0.zone == z }; save(); onChange() }
    func forgetAll() { links = []; save(); onChange() }

    static func isKnob(_ z: Zone) -> Bool { switch z { case .dial(let d): return !Face.isSwitch(d); case .level, .tempo: return true; default: return false } }
    /// Une touche qui a deux états, et que le contrôleur peut donc tenir lui-même.
    static func isLatch(_ z: Zone) -> Bool { switch z { case .play, .rec, .arp, .scale, .mute, .solo, .dial(.param(P.hold)): return true; default: return false } }

    func receive(_ channel: Int, _ cc: Int, _ v: Int, at now: Double = CFAbsoluteTimeGetCurrent()) {
        let key = channel << 7 | cc
        if learning { return learn(channel, cc, key, now) }
        guard let l = links.first(where: { $0.key == key }) else { return }
        guard Remote.isKnob(l.zone) else {
            let on = v >= 64
            if l.other, Remote.isLatch(l.zone) { return press(l, on) }
            if on != down.contains(key) { if on { down.insert(key) } else { down.remove(key) }; press(l, on) }
            return
        }
        let (k, at) = read(l), span = k.high - k.low
        if l.other {                                            // des crans : 1, 2, 3… en avant, 127, 126… en arrière
            let n = Float(v < 64 ? v : v - 128)
            return write(l, at + n * (l.zone == .tempo || k.steps != nil ? 1 : span / 128))
        }
        // 64 est le milieu juste d'un réglage qui va des deux côtés
        let f = !k.bipolar ? Float(v) / 127 : v <= 64 ? Float(v) / 128 : 0.5 + Float(v - 64) / 126
        var x = k.low + f * span
        if l.zone == .tempo { x = x.rounded() }
        let before = seen[key]; seen[key] = x
        let near = k.steps == nil ? abs(x - at) <= span * 0.02 : k.clamp(x) == at
        guard !soft || put[key] == at || near || before.map({ ($0 - at) * (x - at) <= 0 }) == true else { return tell("\(name(l)) attend : tourne le bouton \(x < at ? "vers la droite" : "vers la gauche"), jusqu'à la valeur affichée") }
        write(l, x)
        put[key] = read(l).1
        tell("")
    }
    private func learn(_ channel: Int, _ cc: Int, _ key: Int, _ now: Double) {
        // le bouton qu'on vient de relier tourne encore : il ne prend pas le réglage suivant
        if key == learnt.0, now - learnt.1 < 0.7 { learnt.1 = now; return }
        guard let z = target else { return tell(links.first { $0.key == key }.map { "CC \(cc), canal \(channel + 1) : \(name($0))" } ?? "CC \(cc), canal \(channel + 1) : libre · clique d'abord un réglage") }
        let old = links.first { $0.key == key && $0.zone != z }
        links.removeAll { $0.key == key || $0.zone == z }
        let l = Link(channel: channel, cc: cc, zone: z)
        links.append(l); learnt = (key, now); seen[key] = nil; put[key] = nil; down.remove(key)
        save(); target = nil
        tell("CC \(cc), canal \(channel + 1) → \(name(l))" + (old.map { " · il réglait \(name($0))" } ?? ""))
    }

    // MARK: le fichier

    private struct Saved: Codable { var cc: Int, canal: Int, vers: String, numero: Int?, piste: Int?, autre: Bool? }
    private struct Book: Codable { var format = "tresse-commandes", version = 1, douceur: Bool, liaisons: [Saved] }
    private static func code(_ z: Zone) -> (String, Int?)? {
        switch z {
        case .dial(.param(let p)): return (P.all[p].key, nil)
        case .dial(.global(let g)): return (G.all[g].key, nil)
        case .tempo: return ("tempo", nil)
        case .play: return ("lecture", nil)
        case .rec: return ("rec", nil)
        case .take: return ("prise", nil)
        case .arp: return ("arpege", nil)
        case .scale: return ("gamme", nil)
        case .level(let t): return ("piste-niveau", t)
        case .mute(let t): return ("piste-muette", t)
        case .solo(let t): return ("piste-solo", t)
        case .track(let t): return ("piste-choisie", t)
        case .pattern(let p): return ("motif", p)
        case .hold(let i): return ("tenir", i)
        default: return nil
        }
    }
    static let linkable: [Zone] = Face.zones.map(\.0).filter { code($0) != nil }
    private static let named = Dictionary(uniqueKeysWithValues: linkable.map { z -> (String, Zone) in let c = code(z)!; return (c.0 + (c.1.map { " \($0)" } ?? ""), z) })

    func load() {
        guard let d = try? Data(contentsOf: Remote.file) else { return }
        guard let b = try? JSONDecoder().decode(Book.self, from: d) else {          // illisible : mis de côté, jamais écrasé
            try? FileManager.default.moveItem(at: Remote.file, to: Remote.file.deletingPathExtension().appendingPathExtension("illisible-\(Int(Date().timeIntervalSince1970)).json")); return
        }
        for s in b.liaisons where (0..<120).contains(s.cc) && (1...16).contains(s.canal) {
            guard let z = Remote.named[s.vers + (s.numero.map { " \($0 - 1)" } ?? "")], !links.contains(where: { $0.zone == z || $0.key == (s.canal - 1) << 7 | s.cc }) else { continue }
            links.append(Link(channel: s.canal - 1, cc: s.cc, zone: z, track: s.piste.flatMap { (1...trackCount).contains($0) ? $0 - 1 : nil }, other: s.autre == true))
        }
        soft = b.douceur
    }
    private func save() {
        let all = links.compactMap { l in Remote.code(l.zone).map { Saved(cc: l.cc, canal: l.channel + 1, vers: $0.0, numero: $0.1.map { $0 + 1 }, piste: l.track.map { $0 + 1 }, autre: l.other ? true : nil) } }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true)
            try e.encode(Book(douceur: soft, liaisons: all)).write(to: Remote.file, options: .atomic)
        } catch { tell("Les liaisons MIDI ne s'écrivent pas : " + error.localizedDescription) }
    }
}
