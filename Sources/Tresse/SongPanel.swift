import AppKit
import CTresse

/// Le morceau, sur l'écran de la tresse : un ticket par partie, dans l'ordre où elles se jouent.
final class SongPanel {
    enum Spot: Hashable { case on, loop, record, part(Int), less(Int), more(Int), mute(Int, Int), leave(Int), add }
    var project: () -> Project = { Project() }, edit: (String, (inout Song) -> [Int]?) -> Void = { _, _ in }
    var go: (Int) -> Void = { _ in }, record: () -> Void = {}, recording: () -> Bool = { false }
    var hovered: Spot?, pop: (NSMenu, CGPoint) -> Void = { _, _ in }
    private var first = 0, pressed: (Int, CGPoint)?, moving: CGPoint?, shown = 0
    private var song: Song { project().song }

    static let onBox = CGRect(x: 562, y: 5, width: 142, height: 18), loopBox = CGRect(x: 404, y: 5, width: 150, height: 18), recBox = CGRect(x: 250, y: 5, width: 146, height: 18)
    private static let perRow = 6
    /// La place d'un ticket à l'écran.
    func card(_ i: Int) -> CGRect { let k = i - first * Self.perRow; return CGRect(x: 12 + CGFloat(k % Self.perRow) * 116.5, y: 30 + CGFloat(k / Self.perRow) * 106, width: 110, height: 101) }
    private var visible: Range<Int> { let a = first * Self.perRow; return a..<(a + 2 * Self.perRow) }
    func box(_ s: Spot) -> CGRect {
        switch s {
        case .on: return Self.onBox
        case .loop: return Self.loopBox
        case .record: return Self.recBox
        case .part(let i): return card(i)
        case .add: return card(song.parts.count)
        case .less(let i): let r = card(i); return CGRect(x: r.minX + 38, y: r.minY + 5, width: 17, height: 17)
        case .more(let i): let r = card(i); return CGRect(x: r.maxX - 23, y: r.minY + 5, width: 17, height: 17)
        case .mute(let i, let t): let r = card(i); return CGRect(x: r.minX + 7 + CGFloat(t) * 12.1, y: r.minY + 62, width: 11.3, height: 13)
        case .leave(let i): let r = card(i); return CGRect(x: r.minX + 7, y: r.minY + 78.5, width: 96, height: 13.5)
        }
    }
    func at(_ q: CGPoint) -> Spot? {
        for s in [Spot.on, .loop, .record] where box(s).contains(q) { return s }
        let n = song.parts.count
        for i in visible where i <= n && card(i).contains(q) {
            if i == n { return n < Int(TR_SONG) ? .add : nil }
            return ([.less(i), .more(i), .leave(i)] + (0..<trackCount).map { Spot.mute(i, $0) }).first { box($0).insetBy(dx: -0.4, dy: -1).contains(q) } ?? .part(i)
        }
        return nil
    }
    func scroll(_ d: Int) { first = max(0, min(max(0, song.parts.count / Self.perRow - 1), first + d)) }
    private func reveal(_ i: Int) { let r = i / Self.perRow; if r < first { first = r } else if r > first + 1 { first = r - 1 } }

    func down(_ q: CGPoint, _ shift: Bool) {
        let s = at(q)
        func turn(_ i: Int, _ d: Int) { edit("Tours") { if $0.parts[i].bars > 0 { $0.parts[i].bars = max(1, min(999, $0.parts[i].bars + d * (shift ? 4 : 1))) } else { $0.parts[i].turns = max(1, min(64, $0.parts[i].turns + d * (shift ? 4 : 1))) }; return nil } }
        switch s {
        case .on: if song.parts.isEmpty { add() }; edit("Morceau") { $0.on.toggle(); return nil }
        case .loop: edit("Boucle") { $0.loop.toggle(); return nil }
        case .record: record()
        case .less(let i): turn(i, -1)
        case .more(let i): turn(i, 1)
        case .mute(let i, let t): edit("Piste muette") { $0.parts[i].mutes.formSymmetricDifference([t]); return nil }
        case .leave(let i): pop(leaves(i), CGPoint(x: box(.leave(i)).minX, y: box(.leave(i)).maxY + 2))
        case .add: add()
        case .part(let i): pressed = (i, q)
        case nil: break
        }
    }
    func drag(_ q: CGPoint) { if let (_, from) = pressed, moving != nil || hypot(q.x - from.x, q.y - from.y) > 6 { moving = q } }
    func up() {
        defer { pressed = nil; moving = nil }
        guard let (i, _) = pressed else { return }
        guard let q = moving else { return go(i) }
        let to = slot(q)
        guard to != i, to != i + 1 else { return }
        edit("Déplacer la partie") { s in
            var order = Array(s.parts.indices); order.remove(at: i); order.insert(i, at: to > i ? to - 1 : to)
            s.parts = order.map { s.parts[$0] }; return order
        }
    }
    /// Entre quelles parties on lâcherait.
    private func slot(_ q: CGPoint) -> Int {
        let row = q.y < 30 + 103 ? 0 : 1, col = max(0, min(Self.perRow, Int(((q.x - 12) / 116.5).rounded())))
        return min(song.parts.count, (first + row) * Self.perRow + col)
    }
    private func add() {
        let n = shown, t = max(1, 64 / project().patterns[n].longest)
        edit("Ajouter une partie") { $0.parts.append(SongPart(pattern: n, turns: t)); return nil }
        reveal(song.parts.count)
    }

    private final class Item: NSMenuItem {
        let run: () -> Void
        init(_ t: String, _ f: @escaping () -> Void) { run = f; super.init(title: t, action: #selector(act), keyEquivalent: ""); target = self }
        required init(coder: NSCoder) { fatalError() }
        @objc func act() { run() }
    }
    func menu(_ q: CGPoint) -> NSMenu? {
        switch at(q) { case .part(let k), .less(let k), .more(let k), .mute(let k, _), .leave(let k): return menu(part: k); default: return nil }
    }
    /// Les passages, à choisir pour une partie.
    func leaves(_ i: Int) -> NSMenu {
        let m = NSMenu(), now = song.parts[i].leave
        for (k, p) in Passage.all.enumerated() {
            let it = Item(p.name) { [weak self] in self?.edit("Passage") { if $0.parts.indices.contains(i) { $0.parts[i].leave = k }; return nil } }
            let t = NSMutableAttributedString(string: p.name, attributes: [.font: NSFont.menuFont(ofSize: 0)])
            t.append(NSAttributedString(string: "   " + p.hint, attributes: [.font: NSFont.menuFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
            it.attributedTitle = t; it.state = k == now ? .on : .off; m.addItem(it)
            if k == 0 { m.addItem(.separator()) }
        }
        return m
    }
    func menu(part i: Int) -> NSMenu {
        let m = NSMenu(), which = NSMenu(), p = project(), sub = NSMenuItem(title: "Jouer un autre motif", action: nil, keyEquivalent: "")
        for n in 0..<patternCount {
            let it = Item("Motif \(n + 1)" + (p.patterns[n].isEmpty ? " (vide)" : "")) { [weak self] in self?.edit("Motif de la partie") { $0.parts[i].pattern = n; return nil } }
            it.state = p.song.parts[i].pattern == n ? .on : .off; which.addItem(it)
        }
        sub.submenu = which; m.addItem(sub)
        let end = NSMenuItem(title: "Finir par", action: nil, keyEquivalent: ""); end.submenu = leaves(i); m.addItem(end)
        if p.song.parts.count < Int(TR_SONG) { m.addItem(Item("Dupliquer") { [weak self] in self?.edit("Dupliquer la partie") { s in let n = s.parts.count; s.parts.insert(s.parts[i], at: i + 1); return Array(0...i) + [-1] + Array((i + 1)..<n) } }) }
        if !p.song.parts[i].mutes.isEmpty { m.addItem(Item("Faire jouer toutes les pistes") { [weak self] in self?.edit("Pistes de la partie") { $0.parts[i].mutes = []; return nil } }) }
        m.addItem(.separator())
        m.addItem(Item("Retirer la partie") { [weak self] in self?.remove(i) })
        return m
    }
    func remove(_ i: Int) { edit("Retirer la partie") { s in var o = Array(s.parts.indices); o.remove(at: i); s.parts.remove(at: i); return o }; scroll(0) }

    /// Ce qui bouge avec la musique : la partie, et où elle en est.
    func seen(_ s: tr_state_t) -> Int { s.song < 0 ? -1 - Int(s.songFrom) : Int(s.song) * 1_000_000 + Int(s.turn) * 1000 + Int(s.pos) + Int(s.passage) * 10_000_000_000 + (Int(s.songNext) + 1) * 100_000_000 }

    private func hint() -> String {
        switch hovered {
        case .on: return "En marche, PLAY joue le morceau ; arrêté, PLAY joue le motif affiché"
        case .loop: return "UNE FOIS : la lecture s'arrête à la fin · EN BOUCLE : elle reprend à la première partie"
        case .record: return "Joue le morceau du début à la fin et l'enregistre ; avec + PISTES, un fichier par piste"
        case .less(let i), .more(let i): if song.parts.indices.contains(i), song.parts[i].bars > 0 { return "Sa durée en mesures" + (song.parts[i].from > 0 ? " · le motif y entre à sa mesure \(song.parts[i].from + 1)" : "") + " ; Majuscule : par quatre" }; return "Combien de fois le motif tourne ; Majuscule : par quatre"
        case .mute(_, let t): return "La piste \(t + 1) joue ou se tait dans cette partie"
        case .leave(let i) where song.parts.indices.contains(i): let p = Passage.all[song.parts[i].leave]; return "Fin de la partie — " + p.name + " : " + p.hint
        case .add: return "Ajoute le motif affiché à la fin du morceau"
        default: return "Clic : partir d'ici, ou y aller à la mesure suivante · tirer : déplacer · clic droit : motif, dupliquer, retirer"
        }
    }
    func draw(_ s: tr_state_t, pattern: Int) {
        shown = pattern
        let p = project(), parts = p.song.parts, ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5)
        first = max(0, min(max(0, parts.count / Self.perRow - 1), first))
        if s.song >= 0, pressed == nil, hovered == nil { reveal(Int(s.song)) }
        let steps = p.songSteps, bars = Double(steps) / 16
        Ink.text("MORCEAU" + (steps == 0 ? "" : " · " + (steps % 16 == 0 ? "\(steps / 16)" : String(format: "%.1f", bars)) + " MES · " + Takes.clock(bars * 240 / Double(p.global[G.tempo]))), 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        let rec = recording()
        for (b, t, on) in [(Spot.record, rec ? "ARRÊTER LA PRISE" : "PRISE DU MORCEAU", rec), (.loop, p.song.loop ? "EN BOUCLE" : "UNE FOIS", p.song.loop), (.on, p.song.on ? "MORCEAU EN MARCHE" : "MORCEAU ARRÊTÉ", p.song.on)] {
            (on ? Ink.orange : hovered == b ? Ink.c(0x3A3A3A) : Ink.c(0x2E2E2E)).setFill(); Ink.round(box(b), 4).fill()
            Ink.center(Ink.text(t, 10, on ? Ink.black : ink, bold: true, kern: 0.5), box(b).midX, box(b).midY)
        }
        for i in visible where i < parts.count { ticket(i, parts[i], p, s, card(i), ghost: moving != nil && pressed?.0 == i) }
        if visible.contains(parts.count), parts.count < Int(TR_SONG) {
            let r = card(parts.count), o = Ink.round(r.insetBy(dx: 1, dy: 1), 6), on = hovered == .add
            o.lineWidth = 1.5; o.setLineDash([4, 4], count: 2, phase: 0); (on ? Ink.orange : Ink.c(0x5E5851)).setStroke(); o.stroke()
            Ink.center(Ink.text("+", 24, on ? Ink.orange : soft, bold: true), r.midX, r.midY - 9)
            Ink.center(Ink.text("MOTIF \(pattern + 1)", 9.5, on ? Ink.orange : soft, bold: true), r.midX, r.midY + 15)
        }
        if let q = moving, let (i, _) = pressed {
            let to = slot(q), k = to - first * Self.perRow, end = k > 0 && k % Self.perRow == 0 && q.x > 400        // en bout de rangée, le trait reste sur la rangée visée
            let c = end ? card(to - 1) : card(to)
            Ink.orange.setFill(); CGRect(x: end ? c.maxX + 1.5 : c.minX - 4.5, y: c.minY, width: 3, height: c.height).fill()
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current?.cgContext.setAlpha(0.85)
            ticket(i, parts[i], p, s, CGRect(x: q.x - 55, y: q.y - 20, width: 110, height: 101), ghost: false)
            NSGraphicsContext.restoreGraphicsState()
        }
        let rows = parts.count / Self.perRow + 1
        if rows > 2 {
            let r = CGRect(x: 710, y: 32, width: 3, height: 200)
            Ink.c(0x1F1F1F).setFill(); Ink.round(r, 1.5).fill()
            Ink.orange.setFill(); Ink.round(CGRect(x: r.minX, y: r.minY + r.height * CGFloat(first) / CGFloat(rows), width: 3, height: r.height * 2 / CGFloat(rows)), 1.5).fill()
        }
        Ink.text(hint(), 9.5, soft).draw(at: CGPoint(x: 14, y: 246))
    }

    /// Le passage, dessiné en tout petit.
    static func glyph(_ k: Int, _ r: CGRect, _ c: NSColor) {
        c.setFill(); c.setStroke()
        func bar(_ x: CGFloat, _ w: CGFloat, _ h: CGFloat) { CGRect(x: r.minX + x, y: r.maxY - h * r.height, width: w, height: h * r.height).fill() }
        func wedge(_ a: CGFloat, _ b: CGFloat) { let p = NSBezierPath(); p.move(to: CGPoint(x: r.minX, y: r.maxY)); p.line(to: CGPoint(x: r.minX, y: r.maxY - a * r.height)); p.line(to: CGPoint(x: r.maxX, y: r.maxY - b * r.height)); p.line(to: CGPoint(x: r.maxX, y: r.maxY)); p.close(); p.fill() }
        switch k {
        case 1: for (i, h) in [0.5, 1, 0.35, 0.7, 1, 0.5].enumerated() { bar(CGFloat(i) * 3.1, 2, h) }
        case 2: for (i, x) in [0, 4, 7.5, 10.5, 13, 15, 16.8].enumerated() { bar(x, i < 4 ? 1.8 : 1.1, 0.3 + 0.7 * CGFloat(i) / 6) }
        case 3: for i in 0..<4 { let o = NSBezierPath(ovalIn: CGRect(x: r.minX + CGFloat(i) * 4.7, y: r.midY - 1.7, width: 3.4, height: 3.4)); o.lineWidth = 0.8; if i == 0 { o.fill() } else { o.stroke() } }
        case 4: wedge(0.12, 1)
        case 5: wedge(1, 0.12)
        case 6: for (i, h) in [1, 0.72, 0.5, 0.32, 0.18].enumerated() { bar(CGFloat(i) * 3.9, 1.8, h) }
        case 7: for x in [0, 1, 6, 7, 11, 12, 15, 16.5] as [CGFloat] { bar(x, 0.9, 0.9) }
        case 8: let p = NSBezierPath(); p.lineWidth = 1.3; p.move(to: CGPoint(x: r.minX, y: r.minY + 1)); p.curve(to: CGPoint(x: r.maxX, y: r.maxY - 0.7), controlPoint1: CGPoint(x: r.midX + 3, y: r.minY + 1), controlPoint2: CGPoint(x: r.midX + 2, y: r.maxY)); p.stroke()
        case 9: bar(0, 2, 1); bar(4, 2, 1); let o = NSBezierPath(rect: CGRect(x: r.minX + 8.5, y: r.minY + 0.5, width: 9, height: r.height - 1)); o.lineWidth = 0.8; o.stroke()
        default: bar(0, 18, 0.14)
        }
    }

    /// Un ticket : le motif et ses tours, sa partition en petit, les huit pistes à pointer, et le chemin parcouru.
    private func ticket(_ i: Int, _ part: SongPart, _ p: Project, _ s: tr_state_t, _ r: CGRect, ghost: Bool) {
        let now = Int(s.song) == i, next = Int(s.songNext) == i, from = s.song < 0 && Int(s.songFrom) == i && p.song.on
        let paper = ghost ? Ink.c(0x4A4540) : now ? Ink.orange : Ink.paper, black = Ink.black, d = CGPoint(x: r.minX - card(i).minX, y: r.minY - card(i).minY)
        func at(_ b: Spot) -> CGRect { box(b).offsetBy(dx: d.x, dy: d.y) }
        paper.setFill(); Ink.round(r, 6).fill()
        Ink.black.setFill()                                                 // les encoches d'un ticket
        for x in [r.minX, r.maxX] { NSBezierPath(ovalIn: CGRect(x: x - 4, y: r.minY + 52.5, width: 8, height: 8)).fill() }
        if next || from { Ink.orange.setStroke(); let o = Ink.round(r.insetBy(dx: 1, dy: 1), 6); o.lineWidth = 2; if next { o.setLineDash([5, 3], count: 2, phase: 0) }; o.stroke() }
        Ink.center(Ink.text("\(part.pattern + 1)", 17, black, bold: true), r.minX + 20, r.minY + 14)
        for (b, t) in [(Spot.less(i), "−"), (.more(i), "+")] {
            let k = at(b)
            (hovered == b ? Ink.c(0x4A4540) : black).setFill(); Ink.round(k, 4).fill()
            Ink.center(Ink.text(t, 11, Ink.c(0xF2F2F2), bold: true), k.midX, k.midY)
        }
        Ink.center(Ink.text(part.bars > 0 ? "\(part.bars)M" : "×\(part.turns)", 11.5, black, bold: true), (at(.less(i)).maxX + at(.more(i)).minX) / 2, r.minY + 13.5)
        // la partition : huit lignes de seize pas
        let b = CGRect(x: r.minX + 8, y: r.minY + 26, width: r.width - 16, height: 30), lanes = p.patterns[part.pattern].lanes, w = b.width / 16
        for (t, l) in lanes.enumerated() {
            for j in 0..<16 {
                let on = l.steps[j % l.length].on
                black.withAlphaComponent(!on ? 0.1 : part.mutes.contains(t) ? 0.22 : 1).setFill()
                CGRect(x: b.minX + CGFloat(j) * w, y: b.minY + CGFloat(t) * 3.7, width: w - 1.2, height: 2.6).fill()
            }
        }
        for t in 0..<trackCount {
            let k = at(.mute(i, t)), off = part.mutes.contains(t)
            (off ? black.withAlphaComponent(0.12) : black).setFill(); Ink.round(k, 2.5).fill()
            Ink.center(Ink.text("\(t + 1)", 8, off ? black.withAlphaComponent(0.45) : Ink.c(0xF2F2F2), bold: true), k.midX, k.midY)
            if off { Ink.line(CGPoint(x: k.minX + 2, y: k.maxY - 2), CGPoint(x: k.maxX - 2, y: k.minY + 2), 1, black.withAlphaComponent(0.45)) }
        }
        let strip = at(.leave(i)), going = now && s.passage != 0, none = part.leave == 0
        if none && hovered != .leave(i) { black.withAlphaComponent(0.1).setFill() } else { (going ? Ink.c(0xFFFFFF) : hovered == .leave(i) ? Ink.c(0x4A4540) : black).setFill() }
        Ink.round(strip, 3).fill()
        let tint = going ? black : none && hovered != .leave(i) ? black.withAlphaComponent(0.5) : now ? Ink.c(0xF2F2F2) : Ink.orange
        Self.glyph(part.leave, CGRect(x: strip.minX + 5, y: strip.minY + 3, width: 18, height: 7.5), tint)
        Ink.text(Passage.all[part.leave].name, 8.5, tint, bold: true, kern: 0.2).draw(at: CGPoint(x: strip.minX + 29, y: strip.minY + 1.5))
        let bar = CGRect(x: r.minX + 8, y: r.minY + 94.5, width: r.width - 16, height: 3)
        black.withAlphaComponent(0.18).setFill(); bar.fill()
        if now { let long = CGFloat(p.patterns[part.pattern].longest), f = part.bars > 0 ? CGFloat(s.pos / 16 - Double(part.from)) / CGFloat(part.bars) : (CGFloat(s.turn) + min(1, CGFloat(s.pos.truncatingRemainder(dividingBy: Double(long))) / long)) / CGFloat(part.turns); black.setFill(); CGRect(x: bar.minX, y: bar.minY, width: bar.width * min(1, f), height: bar.height).fill() }
    }
}
