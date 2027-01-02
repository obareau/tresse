import AppKit
import CTresse

/// Le groove : chaque piste traîne ou pousse, balance un pas sur deux, et se trompe un peu, comme quelqu'un.
enum Groove {
    /// Ce que font une grosse caisse, une caisse claire, un charley, une percussion, une basse, et tout le reste : décalage, balancement, main humaine.
    private typealias Feel = (Float, Float, Float)
    static let all: [(name: String, what: String)] = [
        ("DROIT", "tout tombe pile, comme avant"), ("MPC", "un pas sur deux un peu tard, la caisse à peine retenue"), ("IVRE", "la caisse devant, la basse derrière, les charleys qui titubent"), ("AU FOND", "tout se pose derrière la grosse caisse : soul, dub, hip-hop lent"),
        ("PRESSÉ", "les charleys et la caisse poussent : techno, punk, drum and bass"), ("GARAGE", "charleys et percussions balancent, le reste tient droit"), ("HUMAIN", "de petits écarts de place et de force, jamais deux fois les mêmes"), ("FATIGUÉ", "une machine dont l'horloge s'use"),
    ]
    private static let feels: [[Feel]] = [
        Array(repeating: (0, 0, 0), count: 6),
        [(0, 0.3, 0.08), (0.1, 0.3, 0.12), (0, 0.36, 0.15), (0.05, 0.36, 0.2), (0.05, 0.3, 0.1), (0.08, 0.3, 0.15)],
        [(0.12, 0.1, 0.3), (-0.3, 0, 0.25), (0.05, 0.5, 0.45), (0.15, 0.35, 0.5), (0.5, 0.15, 0.3), (0.35, 0.2, 0.35)],
        [(0, 0.1, 0.08), (0.4, 0.1, 0.15), (0.12, 0.2, 0.2), (0.25, 0.2, 0.25), (0.3, 0.1, 0.15), (0.35, 0.1, 0.2)],
        [(0, 0, 0.05), (-0.2, 0, 0.12), (-0.35, 0, 0.15), (-0.3, 0, 0.2), (-0.1, 0, 0.1), (-0.05, 0, 0.12)],
        [(0, 0.15, 0.05), (0.12, 0.2, 0.1), (0, 0.6, 0.2), (0.05, 0.7, 0.25), (0.1, 0.35, 0.1), (0.1, 0.4, 0.15)],
        [(0, 0, 0.25), (0, 0, 0.45), (0, 0, 0.55), (0, 0, 0.65), (0, 0, 0.4), (0, 0, 0.5)],
        [(0.1, 0.15, 0.7), (-0.1, 0.1, 0.9), (0.15, 0.2, 1), (-0.15, 0.3, 1), (0.25, 0, 0.8), (0.2, 0.15, 1)],
    ]
    static let keys = [P.push, P.sway, P.human]
    /// Son rôle se lit dans son oscillateur ; à défaut, dans sa place parmi les huit.
    static func part(_ p: Project, _ t: Int) -> Int { role(p, t) }
    private static func role(_ p: Project, _ t: Int) -> Int {
        switch Int(p.sounds[t][P.engine]) { case 21: return 0; case 22: return 1; case 23: return 2; case 17, 18: return 3; default: return min(t, 5) }
    }
    static func wear(_ i: Int, _ p: inout Project) {
        for t in 0..<trackCount { let f = feels[i][role(p, t)]; p.sounds[t][P.push] = f.0; p.sounds[t][P.sway] = f.1; p.sounds[t][P.human] = f.2 }
    }
    static func straight(_ s: [Float]) -> Bool { keys.allSatisfy { s[$0] == 0 } }
    /// Le groove que porte le projet, s'il est tel quel.
    static func worn(_ p: Project) -> Int? { all.indices.first { var q = p; wear($0, &q); return (0..<trackCount).allSatisfy { t in keys.allSatisfy { q.sounds[t][$0] == p.sounds[t][$0] } } } }
    /// La place du pas, en part de pas après la grille : sur le temps, puis entre deux temps. SWING compris.
    static func places(_ s: [Float], swing: Float) -> (Float, Float) { let a = s[P.push] * Float(TR_LEAN); return (a, a + max(0, min(1, swing + s[P.sway])) * 0.5) }
}

/// L'écran GROOVE : huit réglettes. La première pastille est le pas sur le temps, la seconde celui d'après ; on les tire.
final class GroovePanel {
    enum Spot: Hashable { case listen, ready(Int), name(Int), strong(Int), weak(Int), human(Int) }
    var project: () -> Project = { Project() }, track: () -> Int = { 0 }, wear: (Int) -> Void = { _ in }, pick: (Int) -> Void = { _ in }
    var set: (Int, Int, Float) -> Void = { _, _, _ in }, hold: (Bool) -> Void = { _ in }, listen: () -> Void = {}
    var hovered: Spot?
    private var held: (spot: Spot, x: CGFloat, from: Float)?

    private static func top(_ t: Int) -> CGFloat { 66 + CGFloat(t) * 22 }
    private static let line = CGRect(x: 124, y: 0, width: 330, height: 20), unit: CGFloat = 126, zero: CGFloat = 124 + 72       // zero : la grille du premier pas
    static func box(_ s: Spot) -> CGRect {
        switch s {
        case .listen: return CGRect(x: 300, y: 5, width: 160, height: 18)
        case .ready(let i): return CGRect(x: 12 + CGFloat(i) * 86.8, y: 28, width: 84, height: 21)
        case .name(let t): return CGRect(x: 12, y: top(t), width: 108, height: 20)
        case .strong(let t): return CGRect(x: 124, y: top(t), width: 130, height: 20)
        case .weak(let t): return CGRect(x: 254, y: top(t), width: 200, height: 20)
        case .human(let t): return CGRect(x: 560, y: top(t), width: 144, height: 20)
        }
    }
    static let spots: [Spot] = [.listen] + Groove.all.indices.map { .ready($0) } + (0..<trackCount).flatMap { [.name($0), .strong($0), .weak($0), .human($0)] }
    func at(_ q: CGPoint) -> Spot? { Self.spots.first { Self.box($0).insetBy(dx: 0, dy: -1).contains(q) } }
    private static func bar(_ t: Int) -> CGRect { let b = box(.human(t)); return CGRect(x: b.minX + 6, y: b.midY - 2, width: b.width - 50, height: 4) }

    /// `reset` : la pastille revient sur la grille.
    func down(_ q: CGPoint, reset: Bool = false) {
        guard let s = at(q) else { return }
        switch s {
        case .listen: listen()
        case .ready(let i): wear(i)
        case .name(let t): pick(t)
        case .strong(let t), .weak(let t), .human(let t):
            let k = Self.key(s); pick(t); hold(true); if reset { set(t, k, 0); hold(false); return }
            held = (s, q.x, project().sounds[t][k]); if case .human = s { drag(q) }
        }
    }
    private static func key(_ s: Spot) -> Int { switch s { case .strong: return P.push; case .weak: return P.sway; default: return P.human } }
    func drag(_ q: CGPoint) {
        guard let h = held else { return }
        let dx = Float((q.x - h.x) / Self.unit)
        func snap(_ v: Float) -> Float { abs(v) < 0.03 ? 0 : max(-1, min(1, v)) }
        switch h.spot {
        case .strong(let t): set(t, P.push, snap(h.from + dx / Float(TR_LEAN)))
        case .weak(let t): set(t, P.sway, snap(h.from + dx * 2))
        case .human(let t): let b = Self.bar(t); set(t, P.human, max(0, min(1, Float((q.x - b.minX) / b.width))))
        default: break
        }
    }
    func up() { if held != nil { held = nil; hold(false) } }

    private func hint(_ p: Project) -> String {
        switch hovered {
        case .listen: return "Prend le groove d'une boucle de batterie : Tresse écoute où tombent ses coups, et le donne à tes huit pistes"
        case .ready(let i): return Groove.all[i].name + " : " + Groove.all[i].what + " · tes sons et tes motifs ne changent pas"
        case .name(let t): return "Piste \(t + 1) · clic : la choisir"
        case .strong: return "Tirer : toute la piste traîne à droite, ou pousse à gauche · ⌥-clic : pile sur la grille"
        case .weak: return "Tirer : un pas sur deux arrive plus tard, en plus du SWING général, ou l'annule · ⌥-clic : rien de plus"
        case .human: return "La main humaine : chaque pas tombe un peu à côté, et un peu plus ou moins fort · ⌥-clic : aucune"
        case nil: return Groove.worn(p) == 0 ? "Choisis un groove, ou tire les pastilles · il reste quand tu changes de motif ou de son" : "Le groove reste quand tu changes de motif ou de son · REC et l'écriture des pas n'en tiennent pas compte"
        }
    }
    func draw(_ st: tr_state_t, glow: [CGFloat]) {
        let p = project(), ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5), swing = p.global[G.swing], ms = 15_000 / max(20, p.global[G.tempo]), now = Groove.worn(p)
        Ink.text("GROOVE", 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        let side = Ink.text("SWING GÉNÉRAL " + Say.global(G.swing, swing), 9, soft, bold: true); side.draw(at: CGPoint(x: 704 - side.size().width, y: 9))
        do { let b = Self.box(.listen); Ink.c(hovered == .listen ? 0x4A4540 : 0x2E2E2E).setFill(); Ink.round(b, 4).fill(); Ink.center(Ink.text("LE GROOVE D'UN WAV ▾", 9.5, ink, bold: true), b.midX, b.midY) }
        for (i, g) in Groove.all.enumerated() {
            let b = Self.box(.ready(i)); (now == i ? Ink.orange : hovered == .ready(i) ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(b, 4).fill()
            Ink.center(Ink.text(g.name, 9.5, now == i ? Ink.black : ink, bold: true), b.midX, b.midY)
        }
        Ink.center(Ink.text("SUR LE TEMPS", 7, soft, bold: true), Self.zero, 58); Ink.center(Ink.text("LE PAS D'APRÈS", 7, soft, bold: true), Self.zero + Self.unit, 58); Ink.text("MAIN HUMAINE", 7, soft, bold: true).draw(at: CGPoint(x: 566, y: 53.5))
        for t in 0..<trackCount {
            let s = p.sounds[t], r = Self.line.offsetBy(dx: 0, dy: Self.top(t)), n = Self.box(.name(t)), me = t == track(), (a, b) = Groove.places(s, swing: swing), h = CGFloat(s[P.human])
            (me ? Ink.orange : hovered == .name(t) ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(n, 4).fill()
            let label = p.labels[t].isEmpty ? EngineInfo.all[Int(s[P.engine])].short : p.labels[t]
            Ink.text("\(t + 1)", 10, me ? Ink.black : Ink.orange, bold: true).draw(at: CGPoint(x: n.minX + 6, y: n.midY - 6.5)); Ink.text(String(label.prefix(13)), 8.5, me ? Ink.black : ink, bold: true).draw(at: CGPoint(x: n.minX + 20, y: n.midY - 5.5))
            Ink.c(0x141210).setFill(); Ink.round(r, 4).fill()
            for i in -2...10 { let x = Self.zero + CGFloat(i) * Self.unit / 4; if x > r.minX + 2, x < r.maxX - 2 { Ink.c(0xF2F2F2, i % 4 == 0 ? 0.45 : 0.1).setFill(); CGRect(x: x - 0.5, y: r.minY + (i % 4 == 0 ? 0 : 6), width: 1, height: i % 4 == 0 ? r.height : r.height - 12).fill() } }
            for (i, at) in [a, 1 + b].enumerated() {
                let x = Self.zero + CGFloat(at) * Self.unit, spot: Spot = i == 0 ? .strong(t) : .weak(t), on = held?.spot == spot || hovered == spot, moved = i == 0 ? a != 0 : s[P.sway] != 0 || a != 0
                if h > 0 { let w = h * CGFloat(TR_WOBBLE) * Self.unit + 5; Ink.sieve(50, Ink.c(0xF97316, 0.75)).setFill(); Ink.round(CGRect(x: x - w, y: r.minY + 4, width: 2 * w, height: r.height - 8), 3).fill() }
                let k = CGRect(x: x - 5, y: r.minY + (i == 0 ? 2 : 4), width: 10, height: r.height - (i == 0 ? 4 : 8))
                (glow[t] > 0.3 ? Ink.c(0xFFFFFF) : moved ? Ink.orange : Ink.c(on ? 0xF2F2F2 : 0xB8B2A8)).setFill(); Ink.round(k, 3).fill()
                if on { Ink.black.setFill(); CGRect(x: x - 0.75, y: k.minY + 4, width: 1.5, height: k.height - 8).fill() }
            }
            let late = Int((a * ms).rounded()), words = (late == 0 ? "PILE" : "\(late > 0 ? "+" : "−")\(abs(late)) MS") + "  " + "\(Int((50 + (b - a) * 50).rounded())) %"
            Ink.text(words, 9, Groove.straight(s) ? soft : ink, bold: true).draw(at: CGPoint(x: 462, y: r.midY - 6))
            let u = Self.bar(t); Ink.c(0x2E2E2E).setFill(); Ink.round(u, 2).fill(); Ink.c(0xF97316, 0.6).setFill(); Ink.round(CGRect(x: u.minX, y: u.minY, width: u.width * h, height: 4), 2).fill()
            (h > 0 ? Ink.orange : Ink.c(0xB8B2A8)).setFill(); Ink.round(CGRect(x: u.minX + u.width * h - 3, y: u.midY - 7, width: 6, height: 14), 2).fill()
            Ink.text("\(Int((h * 100).rounded())) %", 9, h > 0 ? ink : soft, bold: true).draw(at: CGPoint(x: u.maxX + 9, y: u.midY - 6))
        }
        Ink.text(hint(p), 9.5, soft).draw(at: CGPoint(x: 14, y: 248))
    }
}
