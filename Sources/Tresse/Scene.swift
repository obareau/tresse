import AppKit
import CTresse

/// Une scène : un motif, et les pistes qui s'y taisent.
struct Scene: Equatable { var pattern = 0, mutes: Set<Int> = [] }

/// LA SCÈNE ENREGISTRÉE : ce qui joue, mesure par mesure, puis les parties d'un morceau.
struct Performance {
    private struct Bar: Equatable { var pattern: Int, from: Int, mutes: Set<Int> }
    private var bars: [Int: Bar] = [:]
    let first: Int
    private(set) var last = -1, phase = 0.0
    init(first: Int) { self.first = first }
    var count: Int { max(0, last - first + 1) }
    /// `pos` : en pas depuis PLAY ; `start` : où le motif a commencé. Ce qui change dans la première moitié d'une mesure est pour elle ; après, pour la suivante.
    mutating func hear(pos: Double, start: Double, pattern: Int, mutes: Set<Int>) {
        guard pos >= 0 else { return }
        let b = Int(pos / 16); phase = pos / 16 - Double(b); guard b >= first else { return }
        last = max(last, b)
        if phase < 0.5 || bars[b] == nil { bars[b] = Bar(pattern: pattern, from: max(0, b - Int((start / 16).rounded())), mutes: mutes) }
    }
    /// Une dernière mesure à peine commencée ne compte pas.
    func parts(_ p: Project) -> [SongPart] {
        var out: [SongPart] = [], end = last; if phase < 0.5, end > first { end -= 1 }
        guard end >= first else { return [] }
        var was: Bar?
        for b in first...end {
            guard let now = bars[b] ?? was.map({ Bar(pattern: $0.pattern, from: $0.from + 1, mutes: $0.mutes) }) else { continue }
            if let w = was, w.pattern == now.pattern, w.mutes == now.mutes, w.from + 1 == now.from { out[out.count - 1].bars += 1 } else { out.append(SongPart(pattern: now.pattern, mutes: now.mutes, bars: 1, from: now.from)) }
            was = now
        }
        return out.map { x in
            // des tours entiers, depuis le début du motif : une partie comme les autres
            func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }
            var x = x; let l = p.patterns[x.pattern], lap = l.lanes.reduce(16) { $0 / gcd($0, $1.length) * $1.length } / 16
            x.from = min(999, x.from % max(1, lap))
            if x.from == 0, x.bars * 16 % l.longest == 0, x.bars * 16 / l.longest <= 64 { x.turns = x.bars * 16 / l.longest; x.bars = 0 } else { x.bars = min(999, x.bars) }
            return x
        }
    }
}

/// LA SCÈNE : de grosses touches pour jouer en direct. Tout part ensemble, au début de la mesure.
final class ScenePanel {
    enum Spot: Hashable { case pattern(Int), track(Int), slot(Int), ready, go, all, cancel, record }
    static let slots = 8
    var project: () -> Project = { Project() }, state: () -> tr_state_t = { tr_state() }
    /// Les pistes qui se taisent en ce moment, solo compris.
    var quiet: () -> Set<Int> = { [] }, launch: (Int?, Set<Int>) -> Void = { _, _ in }, keep: (Int, Scene?) -> Void = { _, _ in }
    /// Ce qui attend la mesure.
    var waiting: () -> (pattern: Int?, mutes: Set<Int>?) = { (nil, nil) }
    /// L'enregistrement : rien, prêt à partir, ou le nombre de mesures prises.
    var record: () -> Void = {}, recording: () -> Int? = { nil }
    var hovered: Spot?
    /// PRÉPARER : on compose sans rien lancer.
    private(set) var draft: Scene?

    static func box(_ s: Spot) -> CGRect {
        switch s {
        case .pattern(let i): return CGRect(x: 12 + CGFloat(i % 4) * 62, y: 30 + CGFloat(i / 4) * 44, width: 58, height: 40)
        case .track(let t): return CGRect(x: 272 + CGFloat(t % 2) * 128, y: 30 + CGFloat(t / 2) * 44, width: 124, height: 40)
        case .slot(let i): return CGRect(x: 536 + CGFloat(i % 2) * 85, y: 30 + CGFloat(i / 2) * 44, width: 81, height: 40)
        case .ready: return CGRect(x: 12, y: 212, width: 120, height: 28)
        case .go: return CGRect(x: 138, y: 212, width: 120, height: 28)
        case .all: return CGRect(x: 272, y: 212, width: 124, height: 28)
        case .cancel: return CGRect(x: 400, y: 212, width: 124, height: 28)
        case .record: return CGRect(x: 536, y: 212, width: 166, height: 28)
        }
    }
    static let spots: [Spot] = (0..<patternCount).map { .pattern($0) } + (0..<trackCount).map { .track($0) } + (0..<slots).map { .slot($0) } + [.ready, .go, .all, .cancel, .record]
    func at(_ q: CGPoint) -> Spot? { Self.spots.first { Self.box($0).insetBy(dx: -1, dy: -1).contains(q) } }
    func fresh() { draft = nil }

    private var now: Scene { let w = waiting(); return Scene(pattern: w.pattern ?? Int(state().pattern), mutes: w.mutes ?? quiet()) }
    func down(_ q: CGPoint, erase: Bool = false) {
        guard let s = at(q) else { return }
        switch s {
        case .pattern(let i): if draft != nil { draft!.pattern = i } else { launch(waiting().pattern == i ? Int(state().pattern) : i, now.mutes) }
        case .track(let t): if draft != nil { draft!.mutes.formSymmetricDifference([t]) } else { launch(nil, now.mutes.symmetricDifference([t])) }
        case .slot(let i): slot(i, erase: erase)
        case .ready: draft = draft == nil ? now : nil
        case .go: if let d = draft { draft = nil; launch(d.pattern, d.mutes) }
        case .all: if draft != nil { draft!.mutes = [] } else { launch(nil, []) }
        case .record: record()
        case .cancel: if draft != nil { draft = nil } else { launch(Int(state().pattern), quiet()) }
        }
    }
    func slot(_ i: Int, erase: Bool = false) {
        let all = project().scenes; guard all.indices.contains(i) else { return }
        if erase { return keep(i, nil) }
        if let s = all[i] { if draft != nil { draft = s } else { launch(s.pattern, s.mutes) } } else { keep(i, draft ?? now) }
    }
    func flip(_ t: Int) { if draft != nil { draft!.mutes.formSymmetricDifference([t]) } else { launch(nil, now.mutes.symmetricDifference([t])) } }
    func replace(_ i: Int) { keep(i, draft ?? now) }

    func draw(_ st: tr_state_t, glow: [CGFloat]) {
        let p = project(), ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5), w = waiting(), heard = quiet(), cur = Int(st.pattern), d = draft, blink = CACurrentMediaTime().truncatingRemainder(dividingBy: 0.4) < 0.2, pending = w.pattern != nil || w.mutes != nil
        Ink.text("LA SCÈNE" + (d != nil ? " · TU PRÉPARES" : ""), 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        // seize cases : où en est la mesure, et donc quand ça part
        let in16 = st.playing ? Int(max(0, st.pos)) % 16 : -1
        for i in 0..<16 { (i <= in16 ? pending ? Ink.orange : ink : Ink.c(0x2E2E2E)).setFill(); CGRect(x: 272 + CGFloat(i) * 15.9, y: 12, width: 13, height: 6).fill() }
        let r = Ink.text(!st.playing ? "À L'ARRÊT" : pending ? "PART DANS \(16 - in16) PAS" : "MESURE \(Int(st.pos) / 16 + 1)", 9, pending ? Ink.orange : soft, bold: true); r.draw(at: CGPoint(x: 702 - r.size().width, y: 9))
        func cap(_ s: Spot, _ fill: NSColor, _ edge: NSColor?) -> CGRect { let r = Self.box(s); fill.setFill(); Ink.round(r, 5).fill(); if let e = edge { e.setStroke(); let o = Ink.round(r.insetBy(dx: 1, dy: 1), 4); o.lineWidth = 2; o.stroke() }; return r }
        for i in 0..<patternCount {
            let on = i == (d?.pattern ?? cur), wait = d == nil && w.pattern == i, full = !p.patterns[i].isEmpty, lit = on || (wait && blink)
            let b = cap(.pattern(i), lit ? Ink.orange : hovered == .pattern(i) ? Ink.c(0x3A3A3A) : Ink.c(full ? 0x262626 : 0x171717), wait || (d != nil && i == cur && !on) ? Ink.c(0xF97316, 0.7) : nil), c = lit ? Ink.black : full ? ink : Ink.c(0xF2F2F2, 0.3)
            Ink.text("\(i + 1)", 13, c, bold: true).draw(at: CGPoint(x: b.minX + 6, y: b.minY + 4))
            // le motif en petit : une ligne par piste
            for t in 0..<trackCount { let l = p.patterns[i].lanes[t]; for j in 0..<16 where l.steps[j % l.length].on { c.setFill(); CGRect(x: b.maxX - 31 + CGFloat(j) * 1.65, y: b.minY + 8 + CGFloat(t) * 3.2, width: 1.3, height: 2).fill() } }
        }
        for t in 0..<trackCount {
            let off = (d?.mutes ?? heard).contains(t), change = d != nil ? off != heard.contains(t) : w.mutes.map { $0.contains(t) != off } ?? false, lit = d == nil && change && blink ? off : !off
            let b = cap(.track(t), lit ? Ink.c(0xE8E4DC) : hovered == .track(t) ? Ink.c(0x3A3A3A) : Ink.c(0x171717), change ? Ink.orange : nil)
            // son niveau, sur le bord droit
            if d == nil, lit { let h = max(0, min(1, glow[t])) * 30; Ink.c(0x0A0A0A, 0.12).setFill(); CGRect(x: b.maxX - 13, y: b.minY + 5, width: 7, height: 30).fill(); Ink.orange.setFill(); CGRect(x: b.maxX - 13, y: b.minY + 35 - h, width: 7, height: h).fill() }
            let n = p.labels[t].isEmpty ? EngineInfo.all[Int(p.sounds[t][P.engine])].short : p.labels[t], c = lit ? Ink.black : soft
            Ink.text("\(t + 1)", 15, lit ? Ink.black : Ink.orange, bold: true).draw(at: CGPoint(x: b.minX + 8, y: b.midY - 9)); Ink.text(String(n.prefix(14)), 9, c, bold: true).draw(at: CGPoint(x: b.minX + 26, y: b.minY + 7))
            Ink.text(off ? change && d == nil ? "REVIENT" : "COUPÉE" : change && d == nil ? "SE COUPE" : "JOUE", 8, change && !lit ? Ink.orange : c, bold: change).draw(at: CGPoint(x: b.minX + 26, y: b.minY + 21))
        }
        for i in 0..<Self.slots {
            let s = p.scenes[i], on = s != nil && s == (d ?? Scene(pattern: cur, mutes: heard)), b = cap(.slot(i), on ? Ink.orange : hovered == .slot(i) ? Ink.c(0x3A3A3A) : Ink.c(s == nil ? 0x121212 : 0x262626), nil), c = on ? Ink.black : ink
            guard let s = s else { Ink.center(Ink.text("+", 15, soft, bold: true), b.midX, b.midY - 1); continue }
            Ink.text(String(UnicodeScalar(UInt8(65 + i))), 15, on ? Ink.black : Ink.orange, bold: true).draw(at: CGPoint(x: b.minX + 7, y: b.midY - 9)); Ink.text("MOTIF \(s.pattern + 1)", 8.5, c, bold: true).draw(at: CGPoint(x: b.minX + 24, y: b.minY + 7))
            for t in 0..<trackCount { (s.mutes.contains(t) ? c.withAlphaComponent(0.2) : c).setFill(); CGRect(x: b.minX + 24 + CGFloat(t) * 6, y: b.minY + 24, width: 4.5, height: 8).fill() }
        }
        func key(_ s: Spot, _ t: String, _ on: Bool, _ live: Bool) { let b = cap(s, on ? Ink.orange : hovered == s && live ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F), nil); Ink.center(Ink.text(t, 10, on ? Ink.black : live ? ink : Ink.c(0xF2F2F2, 0.3), bold: true), b.midX, b.midY) }
        key(.ready, d == nil ? "PRÉPARER" : "LAISSER TOMBER", false, true); key(.go, "ENVOYER", d != nil, d != nil); key(.all, "TOUT REMETTRE", false, !(d?.mutes ?? w.mutes ?? heard).isEmpty); key(.cancel, "ANNULER", false, pending || d != nil)
        let n = recording(); key(.record, n == nil ? "● EN MORCEAU" : n == 0 ? "● PRÊT" : "■ FINIR · \(n!) MES", n != nil && (n! > 0 || blink || !st.playing), true)
        let hint: String
        switch hovered {
        case .pattern(let i): hint = d != nil ? "Le motif \(i + 1) partira avec ENVOYER" : "Le motif \(i + 1), à la mesure suivante · encore un clic : annuler"
        case .track(let t): hint = (d != nil ? "Coupée ou non, quand tu feras ENVOYER" : "Coupe ou remet la piste à la mesure suivante") + " · touche \(t + 1) du clavier"
        case .slot(let i): hint = p.scenes[i] == nil ? "Clic : garder ici " + (d != nil ? "ce que tu prépares" : "le motif et les coupures en cours") : "Clic : le motif \(p.scenes[i]!.pattern + 1) et ses coupures, ensemble · ⇧\(i + 1) · clic droit : remplacer, effacer"
        case .ready: hint = d == nil ? "Choisis un motif et des coupures sans rien changer à ce qui joue" : "Oublie ce que tu préparais"
        case .go: hint = "Tout part ensemble, au début de la mesure suivante"
        case .all: hint = "Les huit pistes reviennent, à la mesure suivante"
        case .record: hint = n == nil ? "Joue : tes motifs et tes coupures deviennent un MORCEAU, à retoucher ensuite" : n == 0 ? (st.playing ? "L'enregistrement part à la mesure suivante" : "Il part avec la lecture · Espace") : "Arrête tout, et range la scène dans MORCEAU · STOP fait pareil"
        case .cancel: hint = "Plus rien n'attend la mesure"
        case nil: hint = "1 à 8 : couper, remettre · ⇧1 à ⇧8 : tes scènes · MACRO et les effets à tenir sont juste en dessous"
        }
        Ink.text(hint, 9.5, soft).draw(at: CGPoint(x: 14, y: 250))
    }
}
