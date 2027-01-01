import AppKit
import CTresse

/// La gamme commune : une tonique, un mode, et les pistes qui n'y vont pas.
struct Scale: Equatable {
    var on = false, root = 9, mode = 1, free: Set<Int> = []

    static let modes: [(name: String, steps: [Int], what: String)] = [
        ("MAJEUR", [0, 2, 4, 5, 7, 9, 11], "claire, sans ombre"), ("MINEUR", [0, 2, 3, 5, 7, 8, 10], "sombre ; la plus courante en électronique"), ("MIN. HARMONIQUE", [0, 2, 3, 5, 7, 8, 11], "mineure, avec une sensible qui tire vers la tonique"),
        ("DORIEN", [0, 2, 3, 5, 7, 9, 10], "mineure, mais lumineuse : house, jazz"), ("PHRYGIEN", [0, 1, 3, 5, 7, 8, 10], "mineure et tendue : techno, acid"), ("MIN. MÉLODIQUE", [0, 2, 3, 5, 7, 9, 11], "mineure en bas, majeure en haut"),
        ("LYDIEN", [0, 2, 4, 6, 7, 9, 11], "majeure qui flotte : ambient"), ("MIXOLYDIEN", [0, 2, 4, 5, 7, 9, 10], "majeure et rugueuse : funk, rock"), ("LOCRIEN", [0, 1, 3, 5, 6, 8, 10], "instable, sans quinte juste"),
        ("PENTA MINEURE", [0, 3, 5, 7, 10], "cinq notes : rien ne frotte"), ("PENTA MAJEURE", [0, 2, 4, 7, 9], "cinq notes, en clair"), ("BLUES", [0, 3, 5, 6, 7, 10], "la pentatonique mineure et sa note bleue"),
        ("ANDALOUSE", [0, 1, 4, 5, 7, 8, 10], "phrygienne à tierce majeure : flamenco"), ("ORIENTALE", [0, 1, 4, 5, 7, 8, 11], "deux grands écarts"), ("HIRAJOSHI", [0, 2, 3, 7, 8], "cinq notes, du Japon"),
        ("PAR TONS", [0, 2, 4, 6, 8, 10], "sans centre : le rêve"), ("DIMINUÉE", [0, 2, 3, 5, 6, 8, 9, 11], "ton, demi-ton : le suspense"), ("QUINTES", [0, 7], "la tonique et sa quinte, rien d'autre"),
    ]
    /// Un bit par note, DO en premier.
    var pitches: Int { Self.modes[mode].steps.reduce(0) { $0 | 1 << ((root + $1) % 12) } }
    var name: String { Say.notes[root] + " " + Self.modes[mode].name }
}

extension Project {
    /// Cette piste joue-t-elle dans la gamme ?
    func scaled(_ t: Int) -> Bool { scale.on && !scale.free.contains(t) && !EngineInfo.drums.contains(Int(sounds[t][P.engine])) && !Waves.cut(sounds[t]) }
    /// La note qu'on entendra pour celle-ci, avant le TON de la piste.
    func heard(_ t: Int, _ n: Int) -> Int { let up = Int(sounds[t][P.tune]); return scaled(t) ? Int(tr_snap(Int32(scale.pitches), Int32(n + up))) - up : n }

    /// La gamme qui va le mieux aux notes déjà posées ; nil s'il n'y en a pas.
    func guessScale() -> Scale? {
        var all = [Double](repeating: 0, count: 12), low = all, total = 0.0
        for t in 0..<trackCount where !scale.free.contains(t) && !EngineInfo.drums.contains(Int(sounds[t][P.engine])) && !Waves.cut(sounds[t]) {
            let up = Int(sounds[t][P.tune])
            for p in patterns { for s in p.lanes[t].steps.prefix(p.lanes[t].length) where s.on {
                let n = s.note + up, w = Double(s.len) / 4, c = ((n % 12) + 12) % 12
                all[c] += min(4, w); total += min(4, w); if n < 52 { low[c] += min(4, w) }
            } }
        }
        guard total > 0 else { return nil }
        let bass = low.reduce(0, +)
        var best = (-1.0, scale)
        // de la plus courante à la plus rare : à égalité, la première
        for (rank, m) in [1, 0, 3, 4, 7, 6, 2].enumerated() { for r in 0..<12 {
            let inside = Self.sum(all, Scale.modes[m].steps, r) / total
            let center = (all[r] + all[(r + 7) % 12] * 0.4) / total + (bass > 0 ? low[r] / bass * 0.6 : 0)
            let score = inside * 3 + center * 0.6 - Double(rank) * 0.001
            if score > best.0 { best = (score, Scale(on: true, root: r, mode: m, free: scale.free)) }
        } }
        return best.1
    }
    private static func sum(_ h: [Double], _ s: [Int], _ r: Int) -> Double { s.reduce(0) { $0 + h[(r + $1) % 12] } }
}

/// L'écran de la gamme : les douze notes en cercle, reliées quand elles sont dans la gamme ; celles qui sonnent s'allument.
final class ScalePanel {
    enum Spot: Hashable { case on, guess, note(Int), mode(Int), track(Int) }
    var project: () -> Project = { Project() }, edit: (String, (inout Scale) -> Void) -> Void = { _, _ in }, guess: () -> Void = {}
    var hovered: Spot?

    private static let center = CGPoint(x: 132, y: 136), radius: CGFloat = 86
    private static func place(_ n: Int, _ r: CGFloat = radius) -> CGPoint { let a = CGFloat(n) * .pi / 6 - .pi / 2; return CGPoint(x: center.x + cos(a) * r, y: center.y + sin(a) * r) }
    static func box(_ s: Spot) -> CGRect {
        switch s {
        case .on: return CGRect(x: 562, y: 5, width: 142, height: 18)
        case .guess: return CGRect(x: 404, y: 5, width: 150, height: 18)
        case .note(let n): let p = place(n); return CGRect(x: p.x - 15, y: p.y - 15, width: 30, height: 30)
        case .mode(let i): return CGRect(x: 268 + CGFloat(i % 3) * 146.5, y: 32 + CGFloat(i / 3) * 23.5, width: 143, height: 20.5)
        case .track(let t): return CGRect(x: 268 + CGFloat(t) * 54.8, y: 195, width: 52, height: 38)
        }
    }
    static let spots: [Spot] = [.on, .guess] + (0..<12).map { .note($0) } + Scale.modes.indices.map { .mode($0) } + (0..<trackCount).map { .track($0) }
    func at(_ q: CGPoint) -> Spot? { Self.spots.first { Self.box($0).insetBy(dx: -1, dy: -1).contains(q) } }

    func down(_ q: CGPoint) {
        switch at(q) {
        case .on: edit("Gamme") { $0.on.toggle() }
        case .guess: guess()
        case .note(let n): edit("Tonique") { $0.root = n; $0.on = true }
        case .mode(let i): edit("Mode") { $0.mode = i; $0.on = true }
        case .track(let t): if !drum(t) { edit("Piste accordée") { $0.free.formSymmetricDifference([t]) } }
        case nil: break
        }
    }
    private func drum(_ t: Int) -> Bool { EngineInfo.drums.contains(Int(project().sounds[t][P.engine])) || Waves.cut(project().sounds[t]) }

    private func hint(_ s: Scale) -> String {
        switch hovered {
        case .on: return "En marche, les pistes accordées jouent la note de la gamme la plus proche · tes pas gardent leurs notes"
        case .guess: return "Cherche la gamme qui va le mieux aux notes de tous tes motifs"
        case .note(let n): return "\(Say.notes[n]) : en faire la tonique, la note où tout revient"
        case .mode(let i): return "\(Scale.modes[i].name) : \(Scale.modes[i].what)"
        case .track(let t): return drum(t) ? "Piste \(t + 1) : une percussion, jamais accordée" : "Piste \(t + 1) : " + (s.free.contains(t) ? "libre, elle joue ses notes telles quelles" : "accordée") + " · clic : changer"
        case nil: return s.on ? "Pas, arpèges, clavier et MIDI : tout joue en \(s.name)" : "La gamme est arrêtée : choisis une tonique ou un mode pour la lancer"
        }
    }

    func draw(_ st: tr_state_t, glow: [CGFloat]) {
        let p = project(), s = p.scale, ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5), mask = s.pitches
        Ink.text("GAMME · " + s.name, 11, s.on ? Ink.orange : soft, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        func chip(_ b: Spot, _ t: String, _ on: Bool, _ size: CGFloat = 10) {
            (on ? Ink.orange : hovered == b ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(Self.box(b), 4).fill()
            Ink.center(Ink.text(t, size, on ? Ink.black : ink, bold: true, kern: 0.3), Self.box(b).midX, Self.box(b).midY)
        }
        chip(.on, s.on ? "GAMME EN MARCHE" : "GAMME ARRÊTÉE", s.on); chip(.guess, "D'APRÈS MES PAS", false)
        for i in Scale.modes.indices { chip(.mode(i), Scale.modes[i].name, i == s.mode, 9.5) }

        // ce qui sonne : une note par piste, qui s'éteint
        let heard = withUnsafeBytes(of: st.heard) { $0.bindMemory(to: Int32.self).map(Int.init) }
        var lit = [CGFloat](repeating: 0, count: 12)
        for t in 0..<trackCount where heard[t] >= 0 && !drum(t) { lit[heard[t] % 12] = max(lit[heard[t] % 12], glow[t]) }

        let ring = NSBezierPath(ovalIn: CGRect(x: Self.center.x - Self.radius, y: Self.center.y - Self.radius, width: 2 * Self.radius, height: 2 * Self.radius))
        ring.lineWidth = 1; Ink.c(0x2E2E2E).setStroke(); ring.stroke()
        let inside = (0..<12).map { (s.root + $0) % 12 }.filter { mask >> $0 & 1 == 1 }, web = NSBezierPath()
        for (i, n) in inside.enumerated() { i == 0 ? web.move(to: Self.place(n)) : web.line(to: Self.place(n)) }
        web.close(); web.lineWidth = 2.5; web.lineJoinStyle = .round
        Ink.c(0xF97316, s.on ? 0.14 : 0.04).setFill(); web.fill(); (s.on ? Ink.orange : Ink.c(0x5E5851)).setStroke(); web.stroke()
        for n in inside where lit[n] > 0.05 { Ink.line(Self.place(n, 34), Self.place(n), 3 * lit[n] + 0.5, Ink.c(0xF2F2F2, lit[n])) }
        for n in 0..<12 {
            let c = Self.place(n), isIn = mask >> n & 1 == 1, root = n == s.root, r: CGFloat = (root ? 16 : isIn ? 14 : 11) + lit[n] * 3
            let o = NSBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            Ink.black.setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - r - 3, y: c.y - r - 3, width: 2 * r + 6, height: 2 * r + 6)).fill()
            let quiet: CGFloat = s.on ? 1 : 0.45
            if root { Ink.c(0xF97316, quiet).setFill(); o.fill() } else if isIn { Ink.c(0xE8E4DC, quiet).setFill(); o.fill() } else { (lit[n] > 0.05 ? Ink.c(0x5A2D0E) : Ink.c(0x161616)).setFill(); o.fill(); Ink.c(0x3A3A3A).setStroke(); o.lineWidth = 1; o.stroke() }
            if hovered == .note(n) { Ink.c(0xFFFFFF).setStroke(); o.lineWidth = 2; o.stroke() }
            Ink.center(Ink.text(Say.notes[n], Say.notes[n].count > 3 ? 8 : 9.5, isIn ? Ink.black : soft, bold: true), c.x, c.y)
        }
        Ink.center(Ink.text(Say.notes[s.root], 20, s.on ? Ink.orange : soft, bold: true), Self.center.x, Self.center.y - 5)
        Ink.center(Ink.text("\(inside.count) NOTES", 8.5, soft, bold: true, kern: 1), Self.center.x, Self.center.y + 13)

        Ink.text("PISTES ACCORDÉES", 9, soft, bold: true, kern: 1).draw(at: CGPoint(x: 268, y: 178))
        for t in 0..<trackCount {
            let b = Self.box(.track(t)), d = drum(t), on = !d && !s.free.contains(t)
            (on ? (s.on ? Ink.orange : Ink.c(0x7A746C)) : hovered == .track(t) && !d ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(b, 5).fill()
            let c = on ? Ink.black : d ? Ink.c(0xF2F2F2, 0.28) : ink
            Ink.center(Ink.text("\(t + 1)", 13, c, bold: true), b.midX, b.minY + 12)
            Ink.center(Ink.text(d ? (Waves.cut(p.sounds[t]) ? "COUPÉ" : "PERCU") : on ? EngineInfo.all[Int(p.sounds[t][P.engine])].short : "LIBRE", 8, c, bold: true), b.midX, b.minY + 28)
        }
        Ink.text(hint(s), 9.5, soft).draw(at: CGPoint(x: 14, y: 246))
    }
}
