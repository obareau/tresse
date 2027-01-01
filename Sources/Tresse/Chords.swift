import AppKit
import CTresse

/// Les accords d'une piste : une forme bâtie dans la gamme, la façon d'en étaler les notes, et l'égrené.
enum Chord {
    static let kinds: [(name: String, what: String)] = [
        ("SEUL", "une note à la fois, comme avant"), ("TRIADE", "trois notes, l'accord de tous les jours"), ("SEPTIÈME", "quatre notes, plus doux : house, soul"), ("NEUVIÈME", "ample et rêveur, sans la quinte"),
        ("SIXTE", "chaud, un peu rétro"), ("SUS 2", "ouvert, ni majeur ni mineur"), ("SUS 4", "en attente, qui demande une suite"), ("QUINTE", "deux notes et l'octave : lourd, rien ne frotte avec la disto"),
        ("OCTAVES", "la même note sur trois étages"), ("QUARTES", "froid et suspendu : dark ambient"), ("GRAPPE", "trois notes voisines qui frottent : la tension"),
    ]
    static let voicings: [(name: String, what: String)] = [
        ("SERRÉ", "les notes l'une sur l'autre, depuis celle qu'on joue"), ("RENVERSÉ 1", "la tierce en bas : plus léger"), ("RENVERSÉ 2", "la quinte en bas, pour les accords de trois notes et plus"),
        ("OUVERT", "la deuxième note monte d'une octave : plus d'air"), ("AU PLUS PRÈS", "les notes restent dans la même octave : les accords s'enchaînent sans sauter"),
    ]
    static func notes(_ s: [Float], _ scale: Scale, on n: Int) -> [Int] {
        if EngineInfo.drums.contains(Int(s[P.engine])) { return [n] }
        var out = [Int32](repeating: 0, count: Int(TR_VOICES))
        let k = tr_chord(Int32(s[P.chord]), Int32(s[P.voicing]), Int32(scale.pitches), Int32(scale.root), Int32(n), &out)
        return out.prefix(Int(k)).map(Int.init)
    }
    /// Le nom qu'un musicien lui donnerait : LAm7, SOL7, SI°…
    static func name(_ kind: Int, _ notes: [Int]) -> String {
        guard let r = notes.first else { return "" }
        let i = Set(notes.map { (($0 - r) % 12 + 12) % 12 }), root = Say.notes[((r % 12) + 12) % 12]
        switch kind {
        case 1, 2, 3, 4:
            let minor = i.contains(3) && !i.contains(4), flat = i.contains(6) && !i.contains(7)
            if minor, flat { return root + (kind == 2 && i.contains(10) ? "m7b5" : kind == 2 && i.contains(9) ? "°7" : "°") }
            let base = root + (minor ? "m" : ""), sharp = i.contains(4) && i.contains(8) && !i.contains(7) ? "+" : "", seven = i.contains(11) ? " maj" : ""
            switch kind {
            case 2 where i.contains(10) || i.contains(11): return base + seven + "7" + sharp
            case 3 where i.contains(10) || i.contains(11): return base + seven + (i.contains(2) ? "9" : i.contains(1) ? "7b9" : "7")
            case 4: return base + (i.contains(9) ? "6" : i.contains(8) ? "b6" : "") + (i.contains(8) ? "" : sharp)
            default: return base + sharp
            }
        case 5: return root + (i.contains(2) ? " sus2" : i.contains(1) ? " susb2" : "")
        case 6: return root + (i.contains(5) ? " sus4" : i.contains(6) ? " sus#4" : "")
        case 7: return root + (i.contains(7) ? "5" : i.contains(6) ? "b5" : "")
        default: return root
        }
    }
}

/// L'écran des accords : leur forme, le clavier où ils se posent, et une touche par degré de la gamme.
final class ChordPanel {
    enum Spot: Hashable { case kind(Int), voicing(Int), strum, scale, guess, key(Int), degree(Int) }
    var project: () -> Project = { Project() }, track: () -> Int = { 0 }, set: (Int, Float) -> Void = { _, _ in }, hold: (Bool) -> Void = { _ in }
    /// Joue la hauteur entendue `n` tant que la souris appuie ; nil : relâche.
    var play: (Int?) -> Void = { _ in }, openScale: () -> Void = {}, guess: () -> Void = {}, octave: () -> Int = { 3 }
    var hovered: Spot?
    private var held: Spot?

    static let low = 24, high = 96                                 // de DO1 à DO7
    private static let keys = CGRect(x: 12, y: 86, width: 692, height: 74), ivory = (low...high).filter { !Face.blackIn.contains($0 % 12) }
    private static let wide = keys.width / CGFloat(ivory.count)
    static func key(_ n: Int) -> CGRect {
        let black = Face.blackIn.contains(n % 12), i = CGFloat(ivory.firstIndex(of: black ? n + 1 : n) ?? 0), x = keys.minX + i * wide
        return black ? CGRect(x: x - wide * 0.3, y: keys.minY, width: wide * 0.6, height: 44) : CGRect(x: x, y: keys.minY, width: wide - 1.5, height: keys.height)
    }
    /// La hauteur de chaque degré, depuis la tonique la plus proche du clavier de la façade.
    private var degrees: [Int] { let s = project().scale, b = 12 * (octave() + 1) + s.root - (s.root > 6 ? 12 : 0); return Scale.modes[s.mode].steps.map { b + $0 } }
    func box(_ s: Spot) -> CGRect {
        switch s {
        case .kind(let i): return CGRect(x: 12 + CGFloat(i) * 63.05, y: 30, width: 61, height: 21)
        case .voicing(let i): return CGRect(x: 12 + CGFloat(i) * 92, y: 56, width: 89, height: 21)
        case .strum: return CGRect(x: 472, y: 56, width: 232, height: 21)
        case .scale: return CGRect(x: 562, y: 5, width: 142, height: 18)
        case .guess: return CGRect(x: 404, y: 5, width: 150, height: 18)
        case .key(let n): return Self.key(n)
        case .degree(let i): let n = CGFloat(degrees.count), w = (692 + 4) / n; return CGRect(x: 12 + CGFloat(i) * w, y: 170, width: w - 4, height: 68)
        }
    }
    var spots: [Spot] { Chord.kinds.indices.map { .kind($0) } + Chord.voicings.indices.map { .voicing($0) } + [.strum, .scale, .guess] + degrees.indices.map { .degree($0) }
        + (Self.low...Self.high).sorted { Face.blackIn.contains($0 % 12) && !Face.blackIn.contains($1 % 12) }.map { .key($0) } }
    func at(_ q: CGPoint) -> Spot? { spots.first { box($0).insetBy(dx: -0.75, dy: -1).contains(q) } }
    private var drum: Bool { EngineInfo.drums.contains(Int(project().sounds[track()][P.engine])) }

    func down(_ q: CGPoint) {
        let s = at(q); held = s
        switch s {
        case .kind(let i): set(P.chord, Float(i))
        case .voicing(let i): set(P.voicing, Float(i))
        case .strum: hold(true); drag(q)
        case .scale: openScale()
        case .guess: guess()
        case .key(let n): play(n)
        case .degree(let i): play(degrees[i])
        case nil: break
        }
    }
    func drag(_ q: CGPoint) {
        if held == .strum { let b = box(.strum); set(P.strum, Float(max(0, min(1, (q.x - b.minX - 80) / (b.width - 86))))); return }
        // d'une touche à l'autre sans lâcher, comme sur un clavier
        guard let s = at(q), s != held else { return }
        switch (held, s) {
        case (.degree?, .degree(let i)): held = s; play(nil); play(degrees[i])
        case (.key?, .key(let n)): held = s; play(nil); play(n)
        default: break
        }
    }
    func up() {
        switch held { case .strum?: hold(false); case .key?, .degree?: play(nil); default: break }
        held = nil
    }

    private func hint(_ s: [Float]) -> String {
        if drum { return "Cette piste est une percussion : choisis un autre oscillateur pour lui donner des accords" }
        switch hovered {
        case .kind(let i): return Chord.kinds[i].name + " : " + Chord.kinds[i].what
        case .voicing(let i): return Chord.voicings[i].name + " : " + Chord.voicings[i].what
        case .strum: return "Les notes partent l'une après l'autre, comme sur une guitare, jusqu'à 80 ms d'écart"
        case .scale: return "Les accords prennent leurs notes dans cette gamme, même si GAMME est arrêtée · clic : en changer"
        case .guess: return "Cherche la gamme qui va le mieux aux notes de tous tes motifs"
        case .key(let n): return Say.note(n) + " : " + notes(s, n).map(Say.note).joined(separator: " ")
        case .degree(let i): return notes(s, degrees[i]).map(Say.note).joined(separator: " ") + " · tenir pour l'écouter · REC et lecture : il s'écrit"
        case nil:
            let e = Int(s[P.engine])
            if s[P.chord] > 0, e == 6 || e == 14 { return "\(EngineInfo.all[e].short) joue déjà un accord avec HARMONICS : ici, ils s'ajoutent" }
            return s[P.chord] < 0.5 ? "Choisis une forme : chaque note de la piste deviendra un accord, toujours dans la gamme" : "Pas, clavier, arpèges et MIDI : chaque note de la piste joue son accord"
        }
    }
    private func notes(_ s: [Float], _ n: Int) -> [Int] { Chord.notes(s, project().scale, on: n) }

    func draw(_ st: tr_state_t, glow: [CGFloat]) {
        let p = project(), t = track(), s = p.sounds[t], ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5), kind = drum ? 0 : Int(s[P.chord]), mask = p.scale.pitches
        Ink.text("ACCORDS · PISTE \(t + 1) · " + EngineInfo.all[Int(s[P.engine])].short, 11, Ink.orange, bold: true, kern: 0.6).draw(at: CGPoint(x: 14, y: 7))
        func chip(_ b: Spot, _ name: String, _ on: Bool, _ size: CGFloat = 9, dim: Bool = false) {
            let r = box(b); (on ? Ink.orange : hovered == b ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(r, 4).fill()
            Ink.center(Ink.text(name, size, on ? Ink.black : dim ? soft : ink, bold: true), r.midX, r.midY)
        }
        chip(.scale, p.scale.name, false, 9.5); chip(.guess, "TROUVER LA GAMME", false, 9.5)
        for (i, k) in Chord.kinds.enumerated() { chip(.kind(i), k.name, i == kind, dim: drum) }
        for (i, v) in Chord.voicings.enumerated() { chip(.voicing(i), v.name, i == Int(s[P.voicing]) && kind > 0, dim: kind == 0) }
        let b = box(.strum), v = CGFloat(s[P.strum]), bar = CGRect(x: b.minX + 80, y: b.midY - 3, width: b.width - 86, height: 6)
        Ink.c(hovered == .strum ? 0x3A3A3A : 0x1F1F1F).setFill(); Ink.round(b, 4).fill()
        Ink.text("ÉGRENÉ \(Int((v * 80).rounded()))", 9, kind == 0 ? soft : ink, bold: true).draw(at: CGPoint(x: b.minX + 7, y: b.midY - 6))
        Ink.c(0x0A0A0A).setFill(); Ink.round(bar, 3).fill()
        (kind == 0 ? soft : Ink.orange).setFill(); Ink.round(CGRect(x: bar.minX, y: bar.minY, width: max(6, bar.width * v), height: 6), 3).fill()

        // le clavier : l'accord qui sonne, ou celui qu'on montre du doigt
        let last = withUnsafeBytes(of: st.heard) { Int($0.bindMemory(to: Int32.self)[t]) }
        var show = last, full = glow[t] > 0.02 || held != nil
        if case .degree(let i)? = hovered, held == nil { show = degrees[i]; full = true } else if case .key(let n)? = hovered, held == nil { show = n; full = true }
        let lit = Set(show >= 0 ? notes(s, show) : [])
        for n in Self.ivory + (Self.low...Self.high).filter({ Face.blackIn.contains($0 % 12) }) {
            let r = Self.key(n), black = Face.blackIn.contains(n % 12), inside = mask >> (n % 12) & 1 == 1, path = Ink.round(r, black ? 2 : 2.5)
            (black ? Ink.c(inside ? 0x3A3632 : 0x181818) : inside ? Ink.paper : Ink.c(0x6E6962)).setFill(); path.fill()
            if black { Ink.black.setStroke(); path.lineWidth = 1; path.stroke() }
            if lit.contains(n) { (full ? Ink.orange : Ink.sieve(50, Ink.orange)).setFill(); path.fill() }
            if n == show, lit.contains(n) { Ink.black.setFill(); NSBezierPath(ovalIn: CGRect(x: r.midX - 2.5, y: r.maxY - (black ? 9 : 10), width: 5, height: 5)).fill() }
            else if n % 12 == 0 { Ink.center(Ink.text("\(n / 12 - 1)", 7.5, Ink.c(0x0A0A0A, 0.55), bold: true), r.midX, r.maxY - 7) }
        }

        // un accord par degré
        let roman = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII"]
        for (i, d) in degrees.enumerated() {
            let r = box(.degree(i)), all = notes(s, d), here = last >= 0 && last % 12 == d % 12, on = held == .degree(i) || here && glow[t] > 0.3, k = Ink.key(r, 6, down: held == .degree(i), on ? Ink.orange : hovered == .degree(i) ? Ink.c(0x3A3A3A) : Ink.cap)
            let c = on ? Ink.black : ink, name = Chord.name(kind, all)
            Ink.text(roman[i], 8.5, on ? Ink.black : Ink.orange, bold: true).draw(at: CGPoint(x: k.minX + 6, y: k.minY + 4))
            Ink.center(Ink.text(name, name.count > 8 ? 10 : name.count > 6 ? 11 : 14, c, bold: true), k.midX, k.midY - 1)
            Ink.center(Ink.text(all.map { Say.notes[$0 % 12] }.joined(separator: " "), all.count > 3 ? 7.5 : 8.5, c.withAlphaComponent(on ? 0.8 : 0.5)), k.midX, k.maxY - 10)
        }
        Ink.text(hint(s), 9.5, soft).draw(at: CGPoint(x: 14, y: 246))
    }
}
