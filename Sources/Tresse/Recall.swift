import AppKit
import CTresse

/// Tout ce que les doigts jouent est retenu, REC ou non. Une phrase : des notes sans silence d'une mesure entre elles.
final class Recall {
    struct Hit: Equatable { var at: Double, origin: Double, run: Int, playing: Bool, track: Int, step: Step, arp: Bool, up: Double? }
    /// Une note à sa place sur la grille, en pas ; `off` : ce qui l'en séparait.
    struct Note: Equatable { var q: Int, track: Int, step: Step, arp: Bool, off: Double }
    struct Phrase { var notes: [Note], playing: Bool, pace: Double
        static func bar(_ q: Int) -> Int { Int(floor(Double(q) / 16)) }
        var first: Int { Self.bar(notes.map(\.q).min() ?? 0) }
        var last: Int { Self.bar(notes.map(\.q).max() ?? 0) }
        /// La fenêtre qu'on prendrait sans rien demander : toute la phrase, ou ses quatre dernières mesures.
        var window: (bar: Int, bars: Int) { let n = last - first + 1; return n > 4 ? (last - 3, 4) : (first, n == 3 ? 4 : n) }
        func inside(_ bar: Int, _ bars: Int) -> [Note] { notes.filter { $0.q >= bar * 16 && $0.q < (bar + bars) * 16 } }
    }
    private(set) var hits: [Hit] = []
    static let most = 4000

    func absorb(_ w: tr_played) {
        let t = Int(w.track)
        if w.up != 0 {
            if let i = hits.lastIndex(where: { $0.track == t && $0.run == Int(w.run) }), hits[i].up == nil, hits[i].step.note == Int(w.s.note) { hits[i].up = w.at }
            return
        }
        // une piste joue une note à la fois : la nouvelle finit celle d'avant
        if let i = hits.lastIndex(where: { $0.track == t && $0.run == Int(w.run) }), hits[i].up == nil { hits[i].up = w.at }
        hits.append(Hit(at: w.at, origin: w.origin, run: Int(w.run), playing: w.playing != 0, track: t, step: Step(w.s), arp: w.arp != 0, up: w.arp != 0 ? w.at + Double(w.s.len) / 8 : nil))
        if hits.count > Self.most { hits.removeFirst(hits.count - Self.most) }
    }
    func forget() { hits = [] }

    /// De la plus ancienne à la dernière.
    var phrases: [Phrase] {
        var groups: [[Hit]] = [], end = 0.0
        for h in hits {
            if let l = groups.last?.last, l.run == h.run, h.at - end < 16 { groups[groups.count - 1].append(h); end = max(end, h.up ?? h.at) } else { groups.append([h]); end = h.up ?? h.at }
        }
        return groups.map(Self.phrase)
    }
    /// À l'arrêt, rien ne bat la mesure : le tempo des doigts se cherche autour de celui de Tresse, et la première note est le premier temps.
    static func fit(_ at: [Double]) -> (pace: Double, shift: Double) {
        guard at.count > 4, let a = at.first, at.last! - a > 4 else { return (1, 0) }
        var best = (cost: Double.infinity, pace: 1.0, shift: 0.0)
        for i in -90...90 {
            let pace = exp(Double(i) / 400), r = at.map { x -> Double in let q = (x - a) * pace; return q - q.rounded() }, m = r.reduce(0, +) / Double(r.count)
            let cost = (r.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(r.count)).squareRoot() + 0.12 * abs(log(pace))
            if cost < best.cost { best = (cost, pace, m) }
        }
        return (best.pace, best.shift)
    }
    private static func phrase(_ h: [Hit]) -> Phrase {
        let live = h[0].playing, (pace, shift) = live ? (1, 0) : fit(h.map(\.at)), zero = live ? h.last!.origin : h[0].at
        return Phrase(notes: h.map { x in
            let at = (x.at - zero) * pace - shift, q = Int((at + 0.5).rounded(.down)); var s = x.step
            if !x.arp { s.len = max(1, min(128, Int((((x.up ?? x.at + 1) - x.at) * pace * 8).rounded()))) }
            return Note(q: q, track: x.track, step: s, arp: x.arp, off: at - Double(q))
        }, playing: live, pace: pace)
    }
    /// Pose une fenêtre dans un motif. `over` : par-dessus ce qui y est. Rend le nombre de notes posées.
    @discardableResult static func write(_ f: Phrase, _ bar: Int, _ bars: Int, only: Int?, over: Bool, _ p: inout Project, _ q: Int) -> Int {
        let mine = f.inside(bar, bars).filter { only == nil || $0.track == only }
        for t in Set(mine.map(\.track)) {
            var l = p.patterns[q].lanes[t], done = Set<Int>()
            if over { let was = l; if l.length < bars * 16 { l.length = bars * 16; for i in 0..<l.length { l.steps[i] = was.steps[i % was.length] } } } else { l.steps = Lane().steps; l.length = bars * 16 }
            for n in mine where n.track == t {
                // en lecture, chaque note retombe là où on l'a entendue dans la boucle
                let i = ((f.playing ? n.q : n.q - bar * 16) % l.length + l.length) % l.length
                if n.arp, !done.insert(i).inserted { continue }
                l.steps[i] = n.step
            }
            p.patterns[q].lanes[t] = l
            if mine.contains(where: { $0.track == t && $0.arp }) { p.arps[t][A.steps] = 0 }        // l'arpège est écrit : ses pas se jouent tels quels
        }
        return mine.count
    }
}

/// L'écran RATTRAPER : les dernières phrases jouées, et la fenêtre qu'on en garde.
final class RecallPanel {
    enum Spot: Hashable { case before, after, roll, bars(Int), all, over, put }
    let memory = Recall()
    var track: () -> Int = { 0 }, pattern: () -> Int = { 0 }, put: () -> Void = {}
    var hovered: Spot?, over = false, all = true
    /// La phrase montrée, comptée depuis la dernière ; et la fenêtre choisie à la main.
    private(set) var back = 0, chosen: (bar: Int, bars: Int)?
    private var dragging = false
    private static let field = CGRect(x: 14, y: 32, width: 688, height: 142), sizes = [1, 2, 4]

    static func box(_ s: Spot) -> CGRect {
        switch s {
        case .before: return CGRect(x: 530, y: 5, width: 24, height: 18)
        case .after: return CGRect(x: 680, y: 5, width: 24, height: 18)
        case .roll: return field
        case .bars(let i): return CGRect(x: 14 + CGFloat(i) * 62, y: 186, width: 58, height: 26)
        case .all: return CGRect(x: 212, y: 186, width: 140, height: 26)
        case .over: return CGRect(x: 358, y: 186, width: 112, height: 26)
        case .put: return CGRect(x: 482, y: 186, width: 220, height: 26)
        }
    }
    static let spots: [Spot] = [.before, .after, .roll, .all, .over, .put] + sizes.indices.map { .bars($0) }
    func at(_ q: CGPoint) -> Spot? { Self.spots.first { Self.box($0).contains(q) } }

    func fresh() { back = 0; chosen = nil }
    var phrase: Recall.Phrase? { let p = memory.phrases; return p.isEmpty ? nil : p[max(0, p.count - 1 - back)] }
    var window: (bar: Int, bars: Int) { chosen ?? phrase?.window ?? (0, 1) }
    /// Huit mesures au plus, autour de la fenêtre.
    private func view(_ f: Recall.Phrase) -> (bar: Int, bars: Int) {
        let w = window, lo = min(f.first, w.bar), hi = max(f.last, w.bar + w.bars - 1), n = max(1, hi - lo + 1)
        return n <= 8 ? (lo, n) : (max(lo, min(hi - 7, w.bar + w.bars - 6)), 8)
    }
    func turn(_ d: Int) { let n = memory.phrases.count; back = max(0, min(n - 1, back + d)); chosen = nil }
    func down(_ q: CGPoint) {
        switch at(q) {
        case .before: turn(1)
        case .after: turn(-1)
        case .bars(let i): let w = window, n = Self.sizes[i]; chosen = (max(phrase?.first ?? 0, w.bar + w.bars - n), n)
        case .all: all.toggle()
        case .over: over.toggle()
        case .put: put()
        case .roll: dragging = true; span = phrase.map(view); drag(q)
        case nil: break
        }
    }
    private var span: (bar: Int, bars: Int)?
    func drag(_ q: CGPoint) {
        guard dragging, let v = span else { return }
        let b = v.bar + max(0, min(v.bars - 1, Int((q.x - Self.field.minX) / Self.field.width * CGFloat(v.bars)))), n = window.bars
        chosen = (v.bars >= n ? max(v.bar, min(v.bar + v.bars - n, b - (n - 1) / 2)) : v.bar, n)
    }
    func up() { dragging = false; span = nil }

    private func chip(_ s: Spot, _ t: String, _ on: Bool, _ live: Bool = true) {
        let r = Self.box(s); (on && live ? Ink.orange : hovered == s && live ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(r, 4).fill()
        Ink.center(Ink.text(t, 10, !live ? Ink.c(0xF2F2F2, 0.3) : on ? Ink.black : Ink.c(0xF2F2F2), bold: true), r.midX, r.midY)
    }
    func draw() {
        let soft = Ink.c(0xF2F2F2, 0.5), r = Self.field, count = memory.phrases.count
        Ink.text("RATTRAPER", 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        Ink.c(0x141210).setFill(); Ink.round(r, 5).fill()
        guard let f = phrase else {
            Ink.center(Ink.text("JOUE QUELQUE CHOSE", 17, Ink.orange, bold: true, kern: 1), r.midX, r.midY - 12)
            Ink.center(Ink.text("au clavier, à la souris ou en MIDI : Tresse retient tout, même sans REC", 11, soft), r.midX, r.midY + 12)
            return
        }
        chip(.before, "◀", false, back < count - 1); chip(.after, "▶", false, back > 0)
        Ink.center(Ink.text(back == 0 ? "DERNIÈRE PHRASE" : "PHRASE \(count - back) SUR \(count)", 9, soft, bold: true), 617, 14)
        let v = view(f), w = window, step = r.width / CGFloat(v.bars * 16), x0 = { (q: Double) in r.minX + CGFloat(q - Double(v.bar * 16)) * step }
        NSGraphicsContext.saveGraphicsState(); Ink.round(r, 5).addClip()
        let win = CGRect(x: x0(Double(w.bar * 16)), y: r.minY, width: CGFloat(w.bars * 16) * step, height: r.height)
        Ink.c(0x2A1A0E).setFill(); win.fill()
        for i in 0...(v.bars * 4) { Ink.c(0xF2F2F2, i % 4 == 0 ? 0.28 : 0.08).setFill(); CGRect(x: r.minX + CGFloat(i * 4) * step - 0.5, y: r.minY, width: 1, height: r.height).fill() }
        // chaque piste a son couloir ; la hauteur des notes se lit dedans
        let tracks = Set(f.notes.map(\.track)).sorted(), tall = (r.height - 12) / CGFloat(tracks.count)
        for (k, t) in tracks.enumerated() {
            let mine = f.notes.filter { $0.track == t }, lo = mine.map(\.step.note).min()!, hi = mine.map(\.step.note).max()!, y0 = r.minY + 6 + CGFloat(k) * tall
            if k > 0 { Ink.c(0xF2F2F2, 0.1).setFill(); CGRect(x: r.minX, y: y0 - 0.5, width: r.width, height: 1).fill() }
            let h = max(4, min(13, (tall - 6) / CGFloat(hi - lo + 1)))
            for n in mine {
                let keep = n.q >= w.bar * 16 && n.q < (w.bar + w.bars) * 16 && (all || t == track()), a = x0(Double(n.q)), y = hi == lo ? y0 + tall / 2 - h / 2 : y0 + 3 + CGFloat(hi - n.step.note) / CGFloat(hi - lo) * (tall - 6 - h)
                let b = CGRect(x: a + 0.5, y: y, width: max(4, CGFloat(n.step.len) / 8 * step - 1), height: h)
                (keep ? Ink.orange : Ink.c(0x6E675E)).setFill(); Ink.round(b, 2).fill()
                // là où les doigts sont vraiment tombés
                Ink.c(0xFFFFFF, keep ? 0.9 : 0.4).setFill(); CGRect(x: a + CGFloat(n.off) * step - 0.5, y: y - 1.5, width: 1.5, height: h + 3).fill()
            }
            if tracks.count > 1 { Ink.text("\(t + 1)", 9, soft, bold: true).draw(at: CGPoint(x: r.minX + 4, y: y0 + 1)) }
        }
        NSGraphicsContext.restoreGraphicsState()
        Ink.orange.setStroke(); let o = Ink.round(win.intersection(r).insetBy(dx: 1, dy: 1), 4); o.lineWidth = 2; o.stroke()
        for (i, n) in Self.sizes.enumerated() { chip(.bars(i), "\(n) MES", n == w.bars) }
        let n = f.inside(w.bar, w.bars).filter { all || $0.track == track() }.count
        chip(.all, all ? "TOUTES LES PISTES" : "PISTE \(track() + 1)", false); chip(.over, over ? "PAR-DESSUS" : "REMPLACER", over); chip(.put, n == 0 ? "RIEN ICI" : "POSER DANS LE MOTIF \(pattern() + 1)", true, n > 0)
        let hint: String
        switch hovered {
        case .before, .after: hint = "Les phrases d'avant : un silence d'une mesure, PLAY ou STOP les séparent"
        case .roll: hint = "Glisser : choisir les mesures à garder · trait blanc : là où tes doigts sont tombés"
        case .bars: hint = "Combien de mesures garder"
        case .all: hint = all ? "Toutes les pistes jouées dans la fenêtre · clic : seulement la piste \(track() + 1)" : "Seulement la piste \(track() + 1) · clic : toutes celles que tu as jouées"
        case .over: hint = over ? "Tes notes s'ajoutent aux pas déjà là" : "Tes notes remplacent les pas de la piste · clic : les ajouter par-dessus"
        case .put: hint = "Écrit les notes orange dans le motif · ⌘Z revient en arrière"
        case nil: hint = f.playing ? "Les notes retombent là où tu les as entendues · ⌘Y pose la dernière phrase sans passer par ici" : "Jouée à l'arrêt : la première note est le premier temps" + (abs(f.pace - 1) > 0.02 ? " · ton tempo, \(f.pace > 1 ? "plus lent" : "plus rapide"), est ramené à celui de Tresse" : "")
        }
        Ink.text(hint, 9.5, soft).draw(at: CGPoint(x: 14, y: 232))
    }
}
