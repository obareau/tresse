import AppKit
import CTresse

/// Le mouvement d'un bouton dans un motif : un point par pas. Là où il n'y en a pas, c'est la valeur de la façade.
struct Motion: Equatable {
    static let none = Float(TR_NO_POINT)
    var points = [Float](repeating: Motion.none, count: stepCount), length = stepCount
    var isEmpty: Bool { !points.contains { $0 > Motion.none / 2 } }
    func point(_ i: Int) -> Float? { let v = points[((i % length) + length) % length]; return v > Motion.none / 2 ? v : nil }
    /// La valeur jouée à `pos` pas du début du motif : une droite d'un point au suivant.
    func at(_ pos: Double, _ base: Float) -> Float {
        let p = max(0, pos).truncatingRemainder(dividingBy: Double(length)), i = Int(p), a = point(i) ?? base, b = point(i + 1) ?? base
        return a + (b - a) * Float(p - Double(i))
    }
}
extension P {
    /// Les réglages qui peuvent bouger, dans l'ordre de l'écran.
    static let moves = [harm, timbre, morph, decay, color, fmAmt, timbreAmt, morphAmt, aux, glide, filter, drive, crush, stutter, pan, delay, reverb, level, lfoAmt, lfo2Amt, blend]
}
extension Lane {
    /// Change le mouvement d'un réglage ; un mouvement sans point n'existe plus.
    mutating func move(_ p: Int, length: Int, _ f: (inout Motion) -> Void) {
        var m = motion[p] ?? Motion(length: length); f(&m); motion[p] = m.isEmpty ? nil : m
    }
}

/// L'écran des mouvements : la ligne que suit un bouton, à dessiner à la souris, et les vingt boutons qui peuvent bouger.
final class MovesPanel {
    enum Spot: Hashable { case curve, knob(Int), span(Int), wipe, wipeAll }
    var lane: () -> Lane = { Lane() }, base: (Int) -> Float = { _ in 0 }, edit: (String, (inout Lane) -> Void) -> Void = { _, _ in }, hold: (Bool) -> Void = { _ in }
    var hovered: Spot?, mouse: CGPoint?
    var param = P.filter
    /// La durée d'un nouveau mouvement : 1, 2 ou 4 mesures, ou celle de la piste.
    private(set) var choice = 2
    private var last: (i: Int, v: Float)?, erasing = false
    func length(_ k: Int) -> Int { k == 3 ? lane().length : 16 << k }
    var fresh: Int { length(choice) }

    static let area = CGRect(x: 12, y: 30, width: 692, height: 138)
    static func box(_ s: Spot) -> CGRect {
        switch s {
        case .curve: return area
        case .knob(let i): return CGRect(x: 12 + CGFloat(i % 11) * 62.95, y: 174 + CGFloat(i / 11) * 33, width: 61, height: 30)
        case .span(let i): return i < 3 ? CGRect(x: 250 + CGFloat(i) * 47, y: 5, width: 44, height: 18) : CGRect(x: 391, y: 5, width: 62, height: 18)
        case .wipe: return CGRect(x: 460, y: 5, width: 92, height: 18)
        case .wipeAll: return CGRect(x: 558, y: 5, width: 146, height: 18)
        }
    }
    static let spots: [Spot] = [.curve] + P.moves.indices.map { .knob($0) } + (0..<4).map { .span($0) } + [.wipe, .wipeAll]
    func at(_ q: CGPoint) -> Spot? { Self.spots.first { Self.box($0).insetBy(dx: -1, dy: -1).contains(q) } }

    private var motion: Motion { lane().motion[param] ?? Motion(length: fresh) }
    private static let low = area.maxY - 14, tall = area.height - 36
    private func y(_ v: Float) -> CGFloat { let k = P.all[param]; return Self.low - CGFloat((v - k.low) / (k.high - k.low)) * Self.tall }
    private func read(_ q: CGPoint) -> (Int, Float) {
        let k = P.all[param], n = motion.length, i = max(0, min(n - 1, Int((q.x - Self.area.minX) / Self.area.width * CGFloat(n))))
        var v = k.clamp(k.low + Float((Self.low - q.y) / Self.tall) * (k.high - k.low))
        if k.bipolar, abs(v) < 0.04 { v = 0 }; if k.steps != nil { v = v.rounded() }
        return (i, v)
    }

    func down(_ q: CGPoint, erase: Bool) {
        switch at(q) {
        case .curve: erasing = erase; last = nil; hold(true); drag(q)
        case .knob(let i): param = P.moves[i]; if let m = lane().motion[param] { choice = (0..<4).first { length($0) == m.length } ?? choice }
        case .span(let i): choice = i; let n = fresh, p = param; if lane().motion[p] != nil { edit("Durée du mouvement") { $0.motion[p]?.length = n } }
        case .wipe: let p = param; edit("Effacer le mouvement") { $0.motion[p] = nil }
        case .wipeAll: edit("Effacer les mouvements") { $0.motion = [:] }
        case nil: break
        }
    }
    func drag(_ q: CGPoint) {
        mouse = q
        guard last != nil || Self.area.insetBy(dx: -1, dy: -1).contains(q) else { return }
        let (i, v) = read(q), from = last ?? (i, v), p = param, off = erasing
        edit("Dessiner le mouvement") { l in l.move(p, length: self.fresh) { m in
            for j in min(i, from.i)...max(i, from.i) { m.points[j] = off ? Motion.none : i == from.i ? v : from.v + (v - from.v) * Float(j - from.i) / Float(i - from.i) }
        } }
        last = (i, v)
    }
    func up() { if last != nil { last = nil; hold(false) } }

    private func hint(_ m: Motion?) -> String {
        let k = P.all[param]
        switch hovered {
        case .curve: return "Dessine la ligne à la souris · Option : effacer · le trait gris : la valeur du bouton, là où il n'y a pas de point"
        case .knob(let i) where P.moves[i] == P.blend && lane().motion[P.blend] == nil: return "LE FONDU : d'un oscillateur à l'autre · il faut d'abord deux sons, dans CROISER"
        case .knob(let i): let p = P.moves[i]; return P.all[p].name + (lane().motion[p] == nil ? " : pas de mouvement dans ce motif" : " : bouge dans ce motif")
        case .span(3): return "Le mouvement dure autant que la piste, \(lane().length) pas, et tourne avec elle"
        case .span(let i): return "Le mouvement dure \(1 << i) mesure\(i > 0 ? "s" : ""), puis recommence, même si la piste est plus courte"
        case .wipe: return m == nil ? "\(k.name) ne bouge pas" : "Efface la ligne de \(k.name), et garde les autres"
        case .wipeAll: return "Efface tous les mouvements de cette piste dans ce motif"
        case nil: return "REC et lecture, puis tourne un bouton : son mouvement s'écrit ici · ou dessine-le à la souris"
        }
    }

    func draw(track: Int, engine: Int, _ st: tr_state_t) {
        let l = lane(), m = l.motion[param], ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5), k = P.all[param], n = (m ?? motion).length, home = base(param), a = Self.area
        Ink.text("MOUVEMENTS · PISTE \(track + 1) · " + EngineInfo.all[engine].short, 11, Ink.orange, bold: true, kern: 0.6).draw(at: CGPoint(x: 14, y: 7))
        func chip(_ s: Spot, _ t: String, _ on: Bool, _ dim: Bool = false) {
            let b = Self.box(s); (on ? Ink.orange : hovered == s ? Ink.c(0x3A3A3A) : Ink.c(0x2E2E2E)).setFill(); Ink.round(b, 4).fill()
            Ink.center(Ink.text(t, 9.5, on ? Ink.black : dim ? soft : ink, bold: true), b.midX, b.midY)
        }
        for i in 0..<4 { chip(.span(i), i < 3 ? "\(1 << i) MES" : "PISTE \(l.length)", m == nil ? i == choice : length(i) == n && (i == choice || !(0..<4).contains { $0 != i && $0 == choice && length($0) == n })) }
        chip(.wipe, "EFFACER", false, m == nil); chip(.wipeAll, "TOUT EFFACER", false, l.motion.isEmpty)

        Ink.c(0x141414).setFill(); Ink.round(a, 5).fill()
        let w = a.width / CGFloat(n), here = st.playing ? max(0, st.pos).truncatingRemainder(dividingBy: Double(n)) : -1
        for i in stride(from: 4, to: n, by: 4) { Ink.c(i % 16 == 0 ? 0x3A3A3A : 0x202020).setFill(); CGRect(x: a.minX + CGFloat(i) * w, y: a.minY + 20, width: 1, height: a.height - 20).fill() }
        for i in 0..<n where l.steps[i % l.length].on { Ink.c(0xE8E4DC, 0.45).setFill(); CGRect(x: a.minX + CGFloat(i) * w + 0.5, y: a.maxY - 7, width: max(1.5, min(9, w - 2)), height: 3).fill() }     // les coups de la piste
        let zero = y(home)
        Ink.c(0x6E675F).setFill(); CGRect(x: a.minX, y: zero - 0.5, width: a.width, height: 1).fill()
        if let m = m {
            let line = NSBezierPath(), under = NSBezierPath(); under.move(to: CGPoint(x: a.minX, y: zero))
            for i in 0...n { let q = CGPoint(x: a.minX + CGFloat(i) * w, y: y(m.point(i) ?? home)); i == 0 ? line.move(to: q) : line.line(to: q); under.line(to: q) }
            under.line(to: CGPoint(x: a.maxX, y: zero)); under.close(); line.lineWidth = 2; line.lineJoinStyle = .round
            Ink.sieve(here < 0 ? 42 : 22, Ink.orange).setFill(); under.fill(); (here < 0 ? Ink.orange : Ink.c(0x9A4A12)).setStroke(); line.stroke()
            if here >= 0 {
                NSGraphicsContext.saveGraphicsState(); NSBezierPath(rect: CGRect(x: a.minX, y: a.minY, width: CGFloat(here) * w, height: a.height)).addClip()
                Ink.sieve(50, Ink.orange).setFill(); under.fill(); Ink.orange.setStroke(); line.stroke(); NSGraphicsContext.restoreGraphicsState()
            }
            if n <= 32 { for i in 0..<n { if let v = m.point(i) { Ink.orange.setFill(); CGRect(x: a.minX + CGFloat(i) * w - 2, y: y(v) - 2, width: 4, height: 4).fill() } } }
        } else if st.playing == false || last == nil { Ink.center(Ink.text("PAS DE MOUVEMENT", 10, Ink.c(0xF2F2F2, 0.28), bold: true, kern: 1), a.midX, zero < a.midY ? zero + 30 : zero - 26) }
        let now = m.map { $0.at(max(0, here), home) } ?? home
        if here >= 0 {
            let q = CGPoint(x: a.minX + CGFloat(here) * w, y: y(now))
            Ink.c(0xFFFFFF, 0.25).setFill(); CGRect(x: q.x - 0.5, y: a.minY + 20, width: 1, height: a.height - 20).fill()
            Ink.black.setFill(); NSBezierPath(ovalIn: CGRect(x: q.x - 7, y: q.y - 7, width: 14, height: 14)).fill(); ink.setFill(); NSBezierPath(ovalIn: CGRect(x: q.x - 4.5, y: q.y - 4.5, width: 9, height: 9)).fill()
        }
        Ink.text(k.name, 10, m == nil ? soft : Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: a.minX + 8, y: a.minY + 4))
        var said = Say.param(param, now, engine: engine)
        if hovered == .curve, let q = mouse { let (i, v) = read(q); said = "PAS \(i + 1) · " + Say.param(param, v, engine: engine) }
        let t = Ink.text(said, 11, ink, bold: true); t.draw(at: CGPoint(x: a.maxX - 8 - t.size().width, y: a.minY + 4))

        for (i, p) in P.moves.enumerated() {
            let b = Self.box(.knob(i)), on = p == param, o = l.motion[p], c = on ? Ink.black : o == nil ? Ink.c(0xF2F2F2, 0.55) : Ink.orange
            (on ? Ink.orange : hovered == .knob(i) ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(b, 4).fill()
            Ink.center(Ink.text(p == P.lfoAmt ? "FORCE LFO 1" : p == P.lfo2Amt ? "FORCE LFO 2" : P.all[p].name, 8, c, bold: true), b.midX, b.minY + 8)
            let r = CGRect(x: b.minX + 7, y: b.minY + 16, width: b.width - 14, height: 10), z = P.all[p], path = NSBezierPath()
            func h(_ v: Float) -> CGFloat { r.maxY - CGFloat((v - z.low) / (z.high - z.low)) * r.height }
            if let o = o { for j in 0...o.length { let q = CGPoint(x: r.minX + r.width * CGFloat(j) / CGFloat(o.length), y: h(o.point(j) ?? base(p))); j == 0 ? path.move(to: q) : path.line(to: q) } }
            else { path.move(to: CGPoint(x: r.minX, y: h(base(p)))); path.line(to: CGPoint(x: r.maxX, y: h(base(p)))) }
            path.lineWidth = o == nil ? 1 : 1.5; (o == nil ? c.withAlphaComponent(0.35) : c).setStroke(); path.stroke()
        }
        Ink.text(hint(m), 9.5, soft).draw(at: CGPoint(x: 14, y: 246))
    }
}
