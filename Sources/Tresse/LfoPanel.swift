import AppKit
import CTresse

/// L'écran des LFO : les deux courbes de la piste, telles que le réglage visé les suit, et le point qui les parcourt.
final class LfoPanel {
    enum Spot: Hashable { case curve(Int), force(Int), shape(Int, Int), rate(Int, Int), dest(Int, Int) }
    var sound: () -> [Float] = { P.all.map(\.start) }, set: (Int, Float) -> Void = { _, _ in }, live: (Int, Float) -> Void = { _, _ in }, hold: (Bool) -> Void = { _ in }
    var hovered: Spot?
    private var grabbed: (lfo: Int, y: CGFloat, from: Float)?, sliding: Int?

    static let rates = Int(TR_LFO_RATES), shapes = Int(TR_LFO_SHAPES), dests = Int(TR_LFO_DESTS), long = Int(TR_LFO_LONG)
    private static func top(_ l: Int) -> CGFloat { 30 + CGFloat(l) * 107 }
    static func box(_ s: Spot) -> CGRect {
        let x: CGFloat = 372
        switch s {
        case .curve(let l): return CGRect(x: 12, y: top(l), width: 348, height: 99)
        case .shape(let l, let i): return CGRect(x: x + CGFloat(i) * 47.6, y: top(l), width: 45.5, height: 27)
        case .dest(let l, let i): return CGRect(x: x + CGFloat(i) * 37, y: top(l) + 31, width: 35, height: 19)
        case .rate(let l, let i): return CGRect(x: x + 24 + CGFloat(i) * 23.8, y: top(l) + 54, width: 22.2, height: 19)
        case .force(let l): return CGRect(x: x, y: top(l) + 78, width: 332, height: 20)
        }
    }
    static let spots: [Spot] = (0..<2).flatMap { l in [.curve(l), .force(l)] + (0..<shapes).map { .shape(l, $0) } + (0..<dests).map { .dest(l, $0) } + (0..<rates).map { .rate(l, $0) } }
    func at(_ q: CGPoint) -> Spot? { Self.spots.first { Self.box($0).insetBy(dx: -1, dy: -1).contains(q) } }

    private static func bar(_ l: Int) -> CGRect { let b = box(.force(l)); return CGRect(x: b.minX + 84, y: b.midY - 2, width: b.width - 90, height: 4) }
    func down(_ q: CGPoint) {
        switch at(q) {
        case .shape(let l, let i): set(P.lfos[l].shape, Float(i))
        case .dest(let l, let i): set(P.lfos[l].dest, Float(i))
        case .rate(let l, let i): set(P.lfos[l].rate, Float(i - Self.long))
        case .force(let l): sliding = l; hold(true); drag(q)
        case .curve(let l): grabbed = (l, q.y, sound()[P.lfos[l].amt]); hold(true)
        case nil: break
        }
    }
    func drag(_ q: CGPoint) {
        if let l = sliding { let b = Self.bar(l); live(P.lfos[l].amt, Float((q.x - b.minX) / b.width)) }
        if let g = grabbed { live(P.lfos[g.lfo].amt, g.from + Float((g.y - q.y) / 90)) }
    }
    func up() { if sliding != nil || grabbed != nil { sliding = nil; grabbed = nil; hold(false) } }

    /// Où le LFO emmène ce qu'il vise, de 0 en bas à 1 en haut ; w va de -1 à 1, force non comprise.
    private static func reach(_ v: [Float], _ l: Int, _ w: Float) -> Float {
        let amt = v[P.lfos[l].amt], x = w * amt, to: Float
        switch Int(v[P.lfos[l].dest]) {
        case 0: to = v[P.timbre] + x / 2
        case 1: to = v[P.morph] + x / 2
        case 2: to = v[P.harm] + x / 2
        case 3: to = 0.5 + x * amt / 2
        case 4: to = (v[P.filter] + x * 0.6 + 1) / 2
        case 5: to = v[P.level] * (1 - amt / 2 + x / 2)
        case 7: to = v[P.crush] + x / 2
        case 8: to = v[P.stutter] / P.all[P.stutter].high + x
        default: to = (v[P.pan] + x + 1) / 2
        }
        return max(0, min(1, to))
    }
    /// Ce que vaut là le réglage visé, en clair.
    private static func say(_ v: [Float], _ l: Int, _ y: Float) -> String {
        let e = Int(v[P.engine]), d = Int(v[P.lfos[l].dest]), name = Say.dests[d]
        switch d {
        case 0: return name + " " + Say.percent(y)
        case 1: return e == Speech.engine ? Speech.word(v[P.harm], y) : name + " " + Say.percent(y)
        case 2: return Say.param(P.harm, y, engine: e)
        case 3: return String(format: "%+.1f", (y - 0.5) * 24)
        case 4: return Say.param(P.filter, y * 2 - 1, engine: e)
        case 5, 7: return name + " " + Say.percent(y)
        case 8: return name + " " + Say.param(P.stutter, y * P.all[P.stutter].high, engine: e)
        default: return "PAN " + Say.param(P.pan, y * 2 - 1, engine: e)
        }
    }

    private func hint(_ v: [Float]) -> String {
        switch hovered {
        case .curve(let l): return "Glisser de haut en bas : la force du LFO \(l + 1) · le trait gris : le réglage de la façade, autour duquel il balaie"
        case .force(let l): return "La force du LFO \(l + 1) : de combien il pousse ce qu'il vise"
        case .shape(_, let i): return Say.lfoShapes[i] + " : " + ["va et vient, tout en rondeur", "va et vient, tout droit", "monte, puis retombe d'un coup", "saute en haut, puis descend", "deux positions, moitié-moitié",
                                                                  "une position au hasard à chaque tour ; la même suite à chaque PLAY", "glisse d'un hasard à l'autre ; la même suite à chaque PLAY"][i]
        case .rate(_, let i): return "Un tour en \(i < 5 ? "\(16 >> i) mesure\(i < 4 ? "s" : "")" : Say.lfoRates[i] + " de ronde") · chaque PLAY repart du début"
        case .dest(_, let i): return "Fait bouger " + ["TIMBRE", "MORPH" + (Int(v[P.engine]) == Speech.engine ? " : la voyelle, ou le mot" : ""), "HARMONICS", "la hauteur, jusqu'à une octave de chaque côté", "le filtre", "le niveau, vers le bas", "la place dans la stéréo", "BROYER", "BÉGAYER, pas après pas"][i]
        case nil: return "Deux LFO qui visent la même chose s'ajoutent · les réglages de la façade restent le centre du balayage"
        }
    }

    func draw(track: Int, _ st: tr_state_t) {
        let v = sound(), ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5), at = withUnsafeBytes(of: st.lfo) { $0.bindMemory(to: Double.self).map { $0 } }
        Ink.text("LFO · PISTE \(track + 1) · " + EngineInfo.all[Int(v[P.engine])].short, 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        for l in 0..<2 { lane(l, v, at[track * 2 + l], track, ink, soft) }
        Ink.text(hint(v), 9.5, soft).draw(at: CGPoint(x: 14, y: 246))
    }
    private func fill(_ s: Spot, _ on: Bool) -> CGRect { let b = Self.box(s); (on ? Ink.orange : hovered == s ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(b, 4).fill(); return b }

    private func lane(_ l: Int, _ v: [Float], _ at: Double, _ track: Int, _ ink: NSColor, _ soft: NSColor) {
        let k = P.lfos[l], shape = Int(v[k.shape]), rate = Int(v[k.rate]) + Self.long, dest = Int(v[k.dest]), amt = v[k.amt]
        for i in 0..<Self.shapes {
            let on = i == shape, b = fill(.shape(l, i), on).insetBy(dx: 7, dy: 7), p = NSBezierPath(), turns = i > 4 ? 5.0 : 1.5
            for n in 0...60 {
                let t = Double(n) / 60 * turns, y = CGFloat(tr_lfo(Int32(i), Int32(t), t - floor(t), 3, 0)), q = CGPoint(x: b.minX + b.width * CGFloat(n) / 60, y: b.midY - y * b.height / 2)
                n == 0 ? p.move(to: q) : p.line(to: q)
            }
            p.lineWidth = 1.6; p.lineJoinStyle = .round; (on ? Ink.black : Ink.orange).setStroke(); p.stroke()
        }
        for i in 0..<Self.dests { let b = fill(.dest(l, i), i == dest); Ink.center(Ink.text(Say.dests[i], 7.5, i == dest ? Ink.black : ink, bold: true), b.midX, b.midY) }
        for i in 0..<Self.rates { let b = fill(.rate(l, i), i == rate); Ink.center(Ink.text(i < 5 ? "\(16 >> i)" : Say.lfoRates[i], i < 5 ? 9.5 : 7.5, i == rate ? Ink.black : ink, bold: true), b.midX, b.midY) }
        Ink.text("MES", 8.5, soft, bold: true).draw(at: CGPoint(x: 373, y: Self.box(.rate(l, 0)).midY - 6))
        let f = Self.box(.force(l)), b = Self.bar(l), x = b.minX + b.width * CGFloat(amt)
        Ink.text("FORCE", 9, ink, bold: true).draw(at: CGPoint(x: f.minX + 1, y: f.midY - 6)); Ink.text(Say.percent(amt), 10, amt > 0 ? Ink.orange : soft, bold: true).draw(at: CGPoint(x: f.minX + 44, y: f.midY - 7))
        Ink.c(0x2E2E2E).setFill(); Ink.round(b, 2).fill(); Ink.c(0xF97316, 0.6).setFill(); Ink.round(CGRect(x: b.minX, y: b.minY, width: x - b.minX, height: 4), 2).fill()
        Ink.orange.setFill(); Ink.round(CGRect(x: x - 3, y: f.midY - 7, width: 6, height: 14), 2).fill()

        // la courbe : deux tours, ou huit quand c'est le hasard qui tire ; la page tourne quand le point en sort
        // sous VOIX, les voyelles que la courbe traverse, dans la marge
        let vowels = amt > 0 && dest == 1 && Int(v[P.engine]) == Speech.engine && !Speech.banks.contains { $0.name == Speech.place(v[P.harm]) }, margin: CGFloat = vowels ? 22 : 8
        let c = Self.box(.curve(l)), g = CGRect(x: c.minX + margin, y: c.minY, width: c.width - margin - 8, height: c.height), low = c.maxY - 9, tall = c.height - 30, span = shape > 4 ? 8 : 2, page = Int(at) / span * span, here = at - Double(page)
        Ink.c(0x141414).setFill(); Ink.round(c, 5).fill()
        if hovered == .curve(l) || grabbed?.lfo == l { Ink.c(0x3A3A3A).setStroke(); let o = Ink.round(c.insetBy(dx: 0.5, dy: 0.5), 5); o.lineWidth = 1; o.stroke() }
        func y(_ r: Float) -> CGFloat { low - CGFloat(r) * tall }
        for i in 1..<span { Ink.c(0x262626).setFill(); CGRect(x: g.minX + g.width * CGFloat(i) / CGFloat(span), y: low - tall, width: 1, height: tall).fill() }
        let quiet = amt == 0, center = y(quiet ? 0.5 : Self.reach(v, l, dest == 5 ? 1 : 0))
        Ink.c(0x5E5851).setFill(); CGRect(x: g.minX, y: center - 0.5, width: g.width, height: 1).fill()
        if vowels { for (i, n) in ["A", "E", "I", "O", "U"].enumerated() { let h = y(Float(i) / 4); Ink.c(0x2A2A2A).setFill(); CGRect(x: g.minX, y: h - 0.5, width: g.width, height: 1).fill(); Ink.text(n, 8.5, soft, bold: true).draw(at: CGPoint(x: c.minX + 9, y: h - 5.5)) } }
        func point(_ t: Double) -> CGPoint {
            let w = tr_lfo(Int32(shape), Int32(page + Int(t)), t - floor(t), Int32(track), Int32(l))
            return CGPoint(x: g.minX + g.width * CGFloat(t / Double(span)), y: quiet ? y(0.5 + w * 0.3) : y(Self.reach(v, l, w)))
        }
        let pts = (0..<Int(g.width)).map { point((Double($0) + 0.5) / Double(g.width) * Double(span)) }, line = NSBezierPath(), under = NSBezierPath()
        under.move(to: CGPoint(x: pts[0].x, y: center))
        for (i, q) in pts.enumerated() { i == 0 ? line.move(to: q) : line.line(to: q); under.line(to: q) }
        under.line(to: CGPoint(x: pts.last!.x, y: center)); under.close()
        line.lineWidth = 2; line.lineJoinStyle = .round
        if quiet { Ink.c(0x4A4540).setStroke(); line.stroke() } else {
            Ink.sieve(22, Ink.orange).setFill(); under.fill()
            Ink.c(0x9A4A12).setStroke(); line.stroke()
            NSGraphicsContext.saveGraphicsState()                   // ce qui est déjà joué s'allume
            NSBezierPath(rect: CGRect(x: c.minX, y: c.minY, width: g.minX - c.minX + g.width * CGFloat(here / Double(span)), height: c.height)).addClip()
            Ink.sieve(50, Ink.orange).setFill(); under.fill(); Ink.orange.setStroke(); line.stroke()
            NSGraphicsContext.restoreGraphicsState()
            let q = point(min(here, Double(span) - 1e-6))
            Ink.black.setFill(); NSBezierPath(ovalIn: CGRect(x: q.x - 7, y: q.y - 7, width: 14, height: 14)).fill()
            ink.setFill(); NSBezierPath(ovalIn: CGRect(x: q.x - 4.5, y: q.y - 4.5, width: 9, height: 9)).fill()
        }
        Ink.text("LFO \(l + 1)", 10, quiet ? soft : Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: c.minX + 8, y: c.minY + 4))
        let w = tr_lfo(Int32(shape), Int32(Int(at)), at - floor(at), Int32(track), Int32(l))
        let now = quiet ? Ink.text("FORCE À ZÉRO : IL SE TAIT", 9, soft, bold: true) : Ink.text(Self.say(v, l, Self.reach(v, l, w)), 11, ink, bold: true)
        now.draw(at: CGPoint(x: c.maxX - 8 - now.size().width, y: c.minY + 4))
    }
}
