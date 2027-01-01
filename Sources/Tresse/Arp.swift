import CTresse
import Foundation

/// L'arpégiateur d'une piste : ses réglages, et le motif d'Arpège qui lui donne son rythme.
enum A {
    static let on = 0, mode = 1, order = 2, rate = 3, octaves = 4, latch = 5, chord = 6, steps = 7, gate = 8, dir = 9
    static let all: [Knob] = [
        Knob(0, "marche", "ARP", 0, 1, 0, steps: 2, ""),
        Knob(1, "mode", "MODE", 0, 1, 0, steps: 2, ""),
        Knob(2, "ordre", "ORDRE", 0, Float(TR_ARP_ORDERS - 1), 0, steps: Int(TR_ARP_ORDERS), ""),
        Knob(3, "debit", "DÉBIT", 0, Float(TR_ARP_RATES - 1), 3, steps: Int(TR_ARP_RATES), ""),
        Knob(4, "octaves", "OCTAVES", 1, 4, 2, steps: 4, ""),
        Knob(5, "maintien", "MAINTIEN", 0, 1, 0, steps: 2, ""),
        Knob(6, "accord", "ACCORD", 0, Float(TR_ARP_CHORDS - 1), 0, steps: Int(TR_ARP_CHORDS), ""),
        Knob(7, "egrene", "PAS", 0, 1, 1, steps: 2, ""),
        Knob(8, "duree", "DURÉE", 0, 1, 0.5, ""),
        Knob(9, "sens", "SENS", 0, 3, 0, steps: 4, ""),
    ]
    /// Chaque ordre, et ce qu'il fait d'un accord de quatre notes.
    static let orders: [(String, [Int], String)] = [
        ("MONTÉE", [0, 1, 2, 3], "du grave à l'aigu"), ("DESCENTE", [3, 2, 1, 0], "de l'aigu au grave"),
        ("ALLER-RET.", [0, 1, 2, 3, 2, 1], "monte puis descend"), ("AL.-RET.+", [0, 1, 2, 3, 3, 2, 1, 0], "monte puis descend, les bouts joués deux fois"),
        ("RETOUR-AL.", [3, 2, 1, 0, 1, 2], "descend puis monte"), ("RET.-AL.+", [3, 2, 1, 0, 0, 1, 2, 3], "descend puis monte, les bouts joués deux fois"),
        ("JOUÉ", [1, 3, 0, 2], "dans l'ordre où les touches ont été enfoncées"), ("CONVERGENT", [0, 3, 1, 2], "des bords vers le milieu"),
        ("DIVERGENT", [2, 1, 3, 0], "du milieu vers les bords"), ("CONV-DIV.", [0, 3, 1, 2, 1, 3, 0], "vers le milieu, puis retour aux bords"),
        ("POUCE", [0, 1, 0, 2, 0, 3], "la plus grave revient entre chaque note"), ("POUCE A-R", [0, 1, 0, 2, 0, 3, 0, 2], "la plus grave revient, en montant puis en descendant"),
        ("AURIC.", [0, 3, 1, 3, 2, 3], "la plus aiguë revient entre chaque note"), ("AURIC. A-R", [0, 3, 1, 3, 2, 3, 1, 3], "la plus aiguë revient, en montant puis en descendant"),
        ("HASARD", [2, 0, 2, 1, 3, 1], "n'importe laquelle"), ("SANS REDITE", [2, 0, 3, 1], "toutes passent avant qu'une revienne"),
        ("HASARD FIGÉ", [1, 3, 0, 2], "un ordre tiré au sort, puis répété"), ("MARCHE", [1, 2, 1, 0, 1, 2, 3], "une voisine, au-dessus ou au-dessous"),
        ("ESCALIER", [0, 1, 2, 1, 2, 3], "trois marches, puis on repart une plus haut"), ("UNE SUR 2", [0, 2, 1, 3], "saute une note sur deux"),
        ("REBOND", [0, 2, 1, 3, 2, 4], "chaque note, puis la même à l'octave"), ("RENVERS.", [0, 1, 2, 1, 2, 3], "l'accord se renverse à chaque tour"),
    ]
    static let rates = ["1/4", "1/8", "1/8T", "1/16", "1/16T", "1/32"]
    static let chords = ["TENU", "OCT", "5", "MAJ", "MIN", "SUS4", "7", "MAJ7", "MIN7", "6/9", "MAJ9", "MIN9", "M11", "DIM", "AUG"]
    static let dirs = ["AVANT", "ARRIÈRE", "ALLER-RETOUR", "HASARD"]
}

/// Un motif d'Arpège, dans son écriture : `0` `12` `-5` une note, `.` un silence, puis `!` accent, `'` doux, `?` `??` au hasard,
/// `*2` répétée, `~` `/` liée à la suivante, `_` longue, `>` brève, `@2:4` au deuxième tour sur quatre.
struct ArpMotif {
    let name: String, text: String, rate: Int, octaves: Int, direction: Int, gate: Double, bands: String
    init(_ name: String, _ text: String, rate: Int = 3, octaves: Int = 1, direction: Int = 0, gate: Double = 0.5, bands: String = "") {
        self.name = name; self.text = text; self.rate = rate; self.octaves = octaves; self.direction = direction; self.gate = gate; self.bands = bands
    }
    static let straight = ArpMotif("TOUT DROIT", "0")
    /// Les motifs, rangés par style, et retrouvés par « style/nom ».
    static let named = Dictionary(uniqueKeysWithValues: arpLibrary.flatMap { s in s.motifs.map { (s.style + "/" + $0.name, $0) } })
    static func find(_ n: String) -> ArpMotif { named[n] ?? straight }

    struct Read: Equatable { var steps = [tr_step](repeating: .rest, count: Int(TR_ARP_STEPMAX)), length = 1, lanes = [0, 0, 0, 0] }
    static let cache = NSCache<NSString, Box>()
    final class Box { let r: Read; init(_ r: Read) { self.r = r } }
    var read: Read {
        let k = "\(text)|\(gate)|\(bands)" as NSString
        if let b = Self.cache.object(forKey: k) { return b.r }
        let r = parse(); Self.cache.setObject(Box(r), forKey: k); return r
    }
    var flat: Bool { Set(read.steps.prefix(read.length).filter { $0.on == 1 && $0.spare != 1 }.map(\.note)).count < 2 }
    private func parse() -> Read {
        var r = Read(), n = 0
        for w in text.split(separator: " ").prefix(Int(TR_ARP_STEPMAX)) {
            var s = tr_step.rest; s.len = UInt8(gate * 100)
            defer { r.steps[n] = s; n += 1 }
            let digits = w.prefix { $0 == "-" || $0.isNumber }
            guard let v = Int(digits) else { continue }
            var marks = String(w.dropFirst(digits.count))
            s.on = 1; s.note = UInt8(64 + max(-12, min(12, v)))
            if let at = marks.firstIndex(of: "@") {
                let c = marks[marks.index(after: at)...].split(separator: ":").compactMap { UInt8($0) }
                if c.count == 2 { s.spare = c[1] << 4 | c[0] } else if marks.hasSuffix("@F") { s.spare = 1 }
                marks = String(marks[..<at])
            }
            if marks.contains("??") { s.prob = 25 } else if marks.contains("?") { s.prob = 50 }
            if marks.contains("!") { s.vel = 125 }
            if marks.contains("'") { s.vel = 68 }
            if marks.contains("_") { s.len = 95 }
            if marks.contains(">") { s.len = 15 }
            if marks.contains("~") || marks.contains("/") { s.slide = 1 }
            if let i = marks.firstIndex(of: "*"), let k = marks[marks.index(after: i)...].first?.wholeNumberValue { s.ratchet = UInt8(max(1, min(4, k))) }
        }
        r.length = max(1, n)
        for b in bands.split(separator: "|") {
            let w = b.split(separator: " "), v = w.dropFirst().compactMap { Int($0) }.prefix(Int(TR_ARP_STEPMAX))
            guard let key = w.first, let k = ["vel", "gate", "prob", "raf"].firstIndex(of: String(key)) else { continue }
            r.lanes[k] = v.count
            for (i, x) in v.enumerated() {
                switch k { case 0: r.steps[i].vel = UInt8(clamping: x); case 1: r.steps[i].len = UInt8(clamping: x); case 2: r.steps[i].prob = UInt8(clamping: x); default: r.steps[i].ratchet = UInt8(max(1, min(4, x))) }
            }
        }
        return r
    }
}
extension tr_step: Equatable {
    static let rest = tr_step(on: 0, note: 64, vel: 100, prob: 100, ratchet: 1, slide: 0, len: 50, spare: 0, lock: (-1, -1, -1, -1), chord: 0, strum: 0)
    public static func == (a: tr_step, b: tr_step) -> Bool {
        a.on == b.on && a.note == b.note && a.vel == b.vel && a.prob == b.prob && a.ratchet == b.ratchet && a.slide == b.slide && a.len == b.len && a.spare == b.spare && a.lock == b.lock && a.chord == b.chord && a.strum == b.strum
    }
}

struct Arp: Equatable {
    var v = A.all.map(\.start), motif = ""
    subscript(_ k: Int) -> Int { get { Int(v[k]) } set { v[k] = Float(newValue) } }
    var on: Bool { v[A.on] > 0.5 }
    var name: String { ArpMotif.named[motif] == nil ? ArpMotif.straight.name : String(motif.split(separator: "/", maxSplits: 1)[1]) }
    /// Un motif arrive avec son débit, son sens et ses octaves, sauf s'il tient sur une seule note : les octaves restent alors comme elles sont.
    mutating func load(_ n: String) {
        let m = ArpMotif.find(n)
        motif = ArpMotif.named[n] == nil ? "" : n
        if !motif.isEmpty { self[A.rate] = m.rate; self[A.dir] = m.direction; if !m.flat { self[A.octaves] = m.octaves } }
    }
}
