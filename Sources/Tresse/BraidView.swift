import AppKit
import CTresse

/// L'écran : une vraie tresse à huit brins, un par piste. Chaque brin vibre avec l'onde de sa piste ;
/// les perles sont ses pas, et celle qui sonne s'allume.
final class BraidView: NSView {
    static let size = CGSize(width: 716, height: 270)
    struct Scene {
        var lanes: [Lane] = [], engines: [Int] = [], silent: [Bool] = [], track = 0, page = 0, pattern = 0, state = tr_state(), name = ""
        var values: [Float] = [0, 0, 0], sound = "", preset = "", motif = ""
    }
    var scene = Scene()
    var pick: ((Int) -> Void)?
    /// Un catalogue à la place de la tresse : les sons, ou les motifs.
    enum Catalog { case sounds, motifs }
    var open: Catalog? { didSet { if open != oldValue { first = 0 }; hovered = nil; needsDisplay = true } }
    var browsing: Bool { open != nil }
    private var families: [Catalog: Int] = [:]
    var family: Int { get { families[open ?? .sounds] ?? 0 } set { families[open ?? .sounds] = newValue; first = 0; hovered = nil; needsDisplay = true } }
    var chooseMotif: ((Motif) -> Void)?, keepMotif: (() -> Void)?, dropMotif: ((String) -> Void)?
    /// Un ensemble amène aussi ses sons et son tempo.
    var withKit = false { didSet { needsDisplay = true } }
    private let kitBox = CGRect(x: 404, y: 5, width: 150, height: 18)
    private var offersKit: Bool { open == .motifs && (family == 0 || family == names.count - 1) }
    var choose: ((Preset) -> Void)?, keep: (() -> Void)?, step: ((Int) -> Void)?, dropMine: ((String) -> Void)?
    private var first = 0 { didSet { needsDisplay = true } }
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var catalog: [Family] { Presets.all }
    private var names: [String] { open == .motifs ? Motifs.all.map(\.name) : catalog.map(\.name) }
    private var count: Int { open == .motifs ? Motifs.all[family].motifs.count : catalog[family].presets.count }
    private static let columns = 4, rows = 6
    private let keepBox = CGRect(x: 562, y: 5, width: 142, height: 18), arrows = [CGRect(x: 676, y: 202, width: 28, height: 22), CGRect(x: 470, y: 202, width: 28, height: 22)]
    private func tab(_ i: Int) -> CGRect { CGRect(x: 12 + CGFloat(i) * 57.8, y: 30, width: 55, height: 20) }
    func cell(_ i: Int) -> CGRect { CGRect(x: 12 + CGFloat(i % 4) * 173.5, y: 58 + CGFloat(i / 4) * 28, width: 169, height: 24) }
    /// Montre la page où se trouve ce son.
    func reveal(_ i: Int) { let r = i / Self.columns; if r < first { first = r } else if r >= first + Self.rows { first = r - Self.rows + 1 } }
    private var waves = [[Float]](repeating: [Float](repeating: 0, count: 360), count: trackCount), glow = [CGFloat](repeating: 0, count: trackCount)
    private var hits = [UInt32](repeating: 0, count: trackCount), turn = 0.0

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

    func refresh() {
        let h = withUnsafeBytes(of: scene.state.hits) { Array($0.bindMemory(to: UInt32.self)) }
        for k in 0..<trackCount {
            glow[k] = h[k] != hits[k] ? 1 : glow[k] * 0.86
            var w = [Float](repeating: 0, count: 720)
            tr_scope(Int32(k), &w, 720)
            // calée sur un passage à zéro : l'onde tient en place
            let s = (1..<340).first { w[$0 - 1] <= 0 && w[$0] > 0 } ?? 0
            waves[k] = Array(w[s..<(s + 360)])
        }
        hits = h
        if scene.state.playing { turn = scene.state.pos / 64 }
        // un catalogue ne bouge pas avec la musique : il ne se redessine que s'il change
        let now = "\(scene.track) \(scene.pattern) \(scene.preset) \(scene.engines) \(scene.motif)"
        if !browsing || now != seen { needsDisplay = true }
        seen = now
    }
    private var seen = ""

    private let area = CGRect(x: 14, y: 30, width: 688, height: 166)
    private func angle(_ k: Int, _ x: CGFloat) -> Double { 2 * .pi * (Double((x - area.minX) / area.width) * 1.25 + Double(k) / 8 + turn) }
    private func height(_ k: Int, _ x: CGFloat) -> CGFloat { area.midY + CGFloat(sin(angle(k, x))) * area.height * 0.42 }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(superview)
        if e.modifierFlags.contains(.control) { return rightMouseDown(with: e) }
        tap(CGRect(origin: spot(e), size: .zero))
    }
    private func spot(_ e: NSEvent) -> CGPoint { let p = convert(e.locationInWindow, from: nil), s = bounds.width / Self.size.width; return CGPoint(x: p.x / s, y: p.y / s) }
    private func index(_ q: CGPoint) -> Int? {
        let n = count
        return (0..<(Self.columns * Self.rows)).first { cell($0).contains(q) }.map { $0 + first * Self.columns }.flatMap { $0 < n ? $0 : nil }
    }
    func tap(_ r: CGRect) {
        let q = CGPoint(x: r.midX, y: r.midY)
        if let i = arrows.firstIndex(where: { $0.contains(q) }), !browsing { step?(i == 0 ? 1 : -1); return }
        if browsing {
            if keepBox.contains(q) { open == .motifs ? keepMotif?() : keep?() } else if offersKit, kitBox.contains(q) { withKit.toggle() }
            else if let f = names.indices.first(where: { tab($0).contains(q) }) { family = f }
            else if let i = index(q) { if open == .motifs { chooseMotif?(Motifs.all[family].motifs[i]) } else { choose?(catalog[family].presets[i]) } }
            return
        }
        guard area.insetBy(dx: 0, dy: -8).contains(q) else { return }
        pick?((0..<trackCount).min { abs(height($0, q.x) - q.y) < abs(height($1, q.x) - q.y) }!)
    }
    override func rightMouseDown(with e: NSEvent) {
        guard browsing, family == names.count - 1, let i = index(spot(e)) else { return }
        let n = open == .motifs ? Motifs.mine[i].name : catalog[family].presets[i].name
        let m = NSMenu(), it = NSMenuItem(title: "Effacer « \(n) »", action: #selector(erase), keyEquivalent: "")
        it.target = self; it.representedObject = n; m.addItem(it)
        NSMenu.popUpContextMenu(m, with: e, for: self)
    }
    @objc private func erase(_ i: NSMenuItem) { if let n = i.representedObject as? String { open == .motifs ? dropMotif?(n) : dropMine?(n) }; hovered = nil; needsDisplay = true }
    override func scrollWheel(with e: NSEvent) {
        guard browsing else { return }
        let lines = (count + Self.columns - 1) / Self.columns
        rest += e.scrollingDeltaY / (e.hasPreciseScrollingDeltas ? 28 : 1)
        let n = Int(rest); rest -= CGFloat(n)
        first = max(0, min(max(0, lines - Self.rows), first - n))
    }
    private var rest: CGFloat = 0
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with e: NSEvent) { hovered = browsing ? index(spot(e)) : nil }
    override func mouseExited(with e: NSEvent) { hovered = nil }

    private func drawCatalog() {
        let motifs = open == .motifs
        Ink.text(!motifs ? "SONS · PISTE \(scene.track + 1)" : "MOTIF \(scene.pattern + 1) · " + (offersKit ? "LES HUIT PISTES" : "PISTE \(scene.track + 1)"), 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        if offersKit {
            (withKit ? Ink.orange : Ink.c(0x2E2E2E)).setFill(); Ink.round(kitBox, 4).fill()
            Ink.center(Ink.text(withKit ? "AVEC SONS ET TEMPO" : "NOTES SEULES", 10, withKit ? Ink.black : Ink.c(0xF2F2F2), bold: true, kern: 0.5), kitBox.midX, kitBox.midY)
        }
        Ink.c(0x2E2E2E).setFill(); Ink.round(keepBox, 4).fill()
        Ink.center(Ink.text(motifs ? "GARDER CE MOTIF…" : "GARDER CE SON…", 10, Ink.c(0xF2F2F2), bold: true, kern: 0.5), keepBox.midX, keepBox.midY)
        for (i, f) in names.enumerated() {
            let on = i == family, r = tab(i)
            (on ? Ink.orange : Ink.c(0x1A1A1A)).setFill(); Ink.round(r, 4).fill()
            Ink.center(Ink.text(f, 8.5, on ? Ink.black : Ink.c(0xF2F2F2, 0.75), bold: on), r.midX, r.midY)
        }
        let lines = (count + Self.columns - 1) / Self.columns
        if lines > Self.rows {                          // une glissière : il y en a d'autres plus bas
            let h = CGFloat(Self.rows) * 28 - 4, r = CGRect(x: 706, y: 58, width: 4, height: h)
            Ink.c(0x1F1F1F).setFill(); Ink.round(r, 2).fill()
            Ink.orange.setFill(); Ink.round(CGRect(x: r.minX, y: r.minY + h * CGFloat(first) / CGFloat(lines), width: 4, height: h * CGFloat(Self.rows) / CGFloat(lines)), 2).fill()
        }
        if motifs { return drawMotifs() }
        let list = catalog[family].presets
        if list.isEmpty { Ink.center(Ink.text("Règle un son, puis GARDER CE SON : il t'attendra ici.", 11.5, Ink.c(0xF2F2F2, 0.6)), Self.size.width / 2, 140) }
        for k in 0..<(Self.columns * Self.rows) {
            let i = k + first * Self.columns
            guard i < list.count else { break }
            let r = cell(k), on = list[i].name == scene.preset && list[i].sound[P.engine] == Float(scene.engines[scene.track])
            (on ? Ink.orange : hovered == i ? Ink.c(0x3A3A3A) : Ink.c(0x1A1A1A)).setFill(); Ink.round(r, 4).fill()
            var n = list[i].name
            while n.count > 1, Ink.text(n, 11, Ink.paper, bold: true).size().width > 108 { n = String(n.dropLast(n.hasSuffix("…") ? 2 : 1)) + "…" }
            Ink.text(n, 11, on ? Ink.black : Ink.c(0xF2F2F2), bold: true).draw(at: CGPoint(x: r.minX + 8, y: r.midY - 7))
            let t = Ink.text(EngineInfo.all[Int(list[i].sound[P.engine])].short, 8.5, on ? Ink.c(0x0A0A0A, 0.7) : Ink.c(0xF2F2F2, 0.4))
            t.draw(at: CGPoint(x: r.maxX - 7 - t.size().width, y: r.midY - 5))
        }
        Ink.text("Clic : charger et écouter · ⌘↓ ⌘↑ : suivant, précédent · les pas, le niveau et le pan ne bougent pas", 9.5, Ink.c(0xF2F2F2, 0.5)).draw(at: CGPoint(x: 14, y: 244))
    }

    private func drawMotifs() {
        let list = Motifs.all[family].motifs, soft = Ink.c(0xF2F2F2, 0.5)
        if list.isEmpty { Ink.center(Ink.text("Compose un motif, puis GARDER CE MOTIF : il t'attendra ici, avec ses sons.", 11.5, Ink.c(0xF2F2F2, 0.6)), Self.size.width / 2, 140) }
        for k in 0..<(Self.columns * Self.rows) {
            let i = k + first * Self.columns
            guard i < list.count else { break }
            let r = cell(k), m = list[i], on = Motifs.all[family].name + m.name == scene.motif
            (on ? Ink.orange : hovered == i ? Ink.c(0x3A3A3A) : Ink.c(0x1A1A1A)).setFill(); Ink.round(r, 4).fill()
            var n = m.name
            while n.count > 1, Ink.text(n, 10, Ink.paper, bold: true).size().width > 105 { n = String(n.dropLast(n.hasSuffix("…") ? 2 : 1)) + "…" }
            Ink.text(n, 10, on ? Ink.black : Ink.c(0xF2F2F2), bold: true).draw(at: CGPoint(x: r.minX + 7, y: r.midY - 6.5))
            // le motif en petit : une ligne par piste, ou la mélodie à sa hauteur
            let b = CGRect(x: r.maxX - 53, y: r.minY + 4, width: 48, height: 16), ink = on ? Ink.black : Ink.orange
            let notes = m.parts.compactMap { $0 }.flatMap { p in p.lane.steps.prefix(16).filter(\.on).map(\.note) }, low = notes.min() ?? 0, span = max(1, (notes.max() ?? 0) - low)
            for (t, p) in m.parts.enumerated() {
                guard let p else { continue }
                for j in 0..<16 {
                    let s = p.lane.steps[j % p.lane.length], x = b.minX + CGFloat(j) * 3
                    if m.parts.count > 1 {
                        guard s.on else { continue }
                        ink.setFill(); CGRect(x: x, y: b.minY + CGFloat(t) * 2, width: 2.2, height: 1.4).fill()
                    } else if !s.on { ink.withAlphaComponent(0.25).setFill(); CGRect(x: x, y: b.maxY - 1.5, width: 2.2, height: 1.5).fill() }
                    else if p.drum { let h = b.height * CGFloat(s.vel) / 127; ink.withAlphaComponent(s.prob < 100 ? 0.55 : 1).setFill(); CGRect(x: x, y: b.maxY - h, width: 2.2, height: h).fill() }
                    else { ink.setFill(); CGRect(x: x, y: b.maxY - 3 - CGFloat(s.note - low) / CGFloat(span) * (b.height - 3), width: 2.2, height: 3).fill() }
                }
            }
        }
        let what = offersKit ? (withKit ? "Clic : remplace le motif \(scene.pattern + 1), les sons, leur mélange et le tempo" : "Clic : remplace les notes du motif \(scene.pattern + 1) ; tes sons restent") : "Clic : remplace les notes de la piste \(scene.track + 1) dans le motif \(scene.pattern + 1)"
        Ink.text(what + " · ⌘Z : revenir · ⌘↓ ⌘↑ : suivant, précédent", 9.5, soft).draw(at: CGPoint(x: 14, y: 244))
    }

    override func draw(_ dirty: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext, scene.lanes.count == trackCount else { return }
        let s = bounds.width / Self.size.width
        g.scaleBy(x: s, y: s)
        Ink.black.setFill(); Ink.round(CGRect(origin: .zero, size: Self.size), 8).fill()
        if browsing { return drawCatalog() }
        let first = scene.page * 16, steps = withUnsafeBytes(of: scene.state.step) { $0.bindMemory(to: Int32.self).map(Int.init) }

        // la tête de lecture de la piste choisie
        let at = steps[scene.track] - first, stepW = area.width / 16
        for i in 0...16 where i % 4 == 0 { Ink.line(CGPoint(x: area.minX + CGFloat(i) * stepW, y: area.minY - 2), CGPoint(x: area.minX + CGFloat(i) * stepW, y: area.maxY + 2), 1, Ink.c(0x2E2E2E)) }
        if scene.state.playing, (0..<16).contains(at) {
            Ink.c(0xF97316, 0.16).setFill()
            CGRect(x: area.minX + CGFloat(at) * stepW, y: area.minY - 2, width: stepW, height: area.height + 4).fill()
        }

        // Une tresse : la hauteur suit sin θ, la profondeur sin 2θ. Deux brins qui se croisent sont toujours l'un dessus, l'autre dessous.
        g.setLineCap(.butt); g.setLineJoin(.round)
        for over in [false, true] {
            for k in 0..<trackCount {
                let mine = k == scene.track, quiet = scene.silent[k], gain: CGFloat = 46
                var run: [CGPoint] = [], flat: [CGPoint] = []
                func lay() {
                    if flat.count > 1 {
                        for (w, c) in [(CGFloat(13), Ink.black), (8, mine ? Ink.c(0x5A2D0E) : Ink.c(quiet ? 0x181818 : 0x2A2A2A))] {
                            g.setStrokeColor(c.cgColor); g.setLineWidth(w); g.addLines(between: flat); g.strokePath()
                        }
                        g.setStrokeColor((mine ? Ink.orange : quiet ? Ink.c(0x484848) : Ink.c(0xF2F2F2)).cgColor)
                        g.setLineWidth(mine ? 2 : 1.4); g.addLines(between: run); g.strokePath()
                    }
                    run = []; flat = []
                }
                var i = 0
                while i <= 344 {
                    let x = area.minX + CGFloat(i) * 2, a = angle(k, x)
                    // un point de plus à chaque bout : les tronçons se recouvrent et le brin reste continu
                    if [a, angle(k, x - 2), angle(k, x + 2)].contains(where: { (sin(2 * $0) >= 0) == over }) {
                        let y = height(k, x), v = CGFloat(waves[k][min(359, i)])
                        flat.append(CGPoint(x: x, y: y)); run.append(CGPoint(x: x, y: y - max(-20, min(20, v * gain))))
                    } else { lay() }
                    i += 1
                }
                lay()
            }
        }
        // les perles
        for k in 0..<trackCount {
            let l = scene.lanes[k], mine = k == scene.track
            for i in 0..<16 where first + i < l.length && l.steps[first + i].on {
                let x = area.minX + (CGFloat(i) + 0.5) * stepW, y = height(k, x), now = scene.state.playing && steps[k] == first + i
                let r: CGFloat = 3 + CGFloat(l.steps[first + i].vel) / 127 * 2 + (now ? glow[k] * 4 : 0)
                Ink.black.setFill(); NSBezierPath(ovalIn: CGRect(x: x - r - 2, y: y - r - 2, width: 2 * r + 4, height: 2 * r + 4)).fill()
                (scene.silent[k] ? Ink.c(0x484848) : now && glow[k] > 0.3 || mine ? Ink.orange : Ink.c(0xF2F2F2)).setFill()
                NSBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)).fill()
            }
        }

        // les mots
        let e = scene.engines[scene.track], info = EngineInfo.all[e], soft = Ink.c(0xF2F2F2, 0.55), st = scene.state
        Ink.text(scene.name.isEmpty ? "SANS NOM" : scene.name.uppercased(), 10.5, soft, kern: 1).draw(at: CGPoint(x: 14, y: 8))
        let bar = st.playing ? "\(Int(st.pos) / 16 + 1).\(Int(st.pos) % 16 / 4 + 1)" : "—"
        let right = Ink.text("MOTIF \(scene.pattern + 1)   PAGE \(scene.page + 1)   \(bar)", 10.5, soft, kern: 1)
        right.draw(at: CGPoint(x: Self.size.width - 14 - right.size().width, y: 8))
        Ink.text("\(scene.track + 1)", 26, Ink.orange, bold: true).draw(at: CGPoint(x: 14, y: 207))
        Ink.text(info.name, 13, Ink.c(0xF2F2F2), bold: true, kern: 1).draw(at: CGPoint(x: 40, y: 206))
        if let c = EngineInfo.choice(e, scene.values[0]) {
            let x = 40 + Ink.text(info.name, 13, Ink.black, bold: true, kern: 1).size().width + 12
            Ink.text(c, 13, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: x, y: 206))
        }
        for (r, t) in zip(arrows, ["›", "‹"]) { Ink.c(0x1F1F1F).setFill(); Ink.round(r, 4).fill(); Ink.center(Ink.text(t, 16, Ink.orange, bold: true), r.midX, r.midY - 1) }
        Ink.center(Ink.text(scene.sound, 11.5, Ink.c(0xF2F2F2), bold: true), 587, 213)
        for (i, (a, b)) in [("H", info.h), ("T", info.t), ("M", info.m)].enumerated() {
            let x = 40 + CGFloat(i) * 226
            Ink.text(a, 10, Ink.orange, bold: true).draw(at: CGPoint(x: x, y: 228))
            Ink.text(b, 10, soft).draw(at: CGPoint(x: x + 12, y: 228))
            Ink.c(0x2E2E2E).setFill(); CGRect(x: x, y: 246, width: 206, height: 5).fill()
            Ink.c(0xF2F2F2).setFill(); CGRect(x: x, y: 246, width: 206 * CGFloat(scene.values[i]), height: 5).fill()
        }
    }
}
