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
    enum Catalog { case sounds, motifs, takes, arp, song, scale, lfo, vary, moves, chord, macro, wav, groove, recall, melt, cross, scene }
    let arp = ArpPanel(), song = SongPanel(), scale = ScalePanel(), lfo = LfoPanel(), vary = VaryPanel(), moves = MovesPanel(), chord = ChordPanel(), macro = MacroPanel(), wav = WavPanel(), groove = GroovePanel(), recall = RecallPanel(), melt = MeltPanel(), cross = CrossPanel(), stage = ScenePanel()
    var open: Catalog? { didSet { if open != oldValue { first = 0 }; hovered = nil; needsDisplay = true } }
    var browsing: Bool { open != nil }
    private var families: [Catalog: Int] = [:]
    var family: Int { get { families[open ?? .sounds] ?? 0 } set { families[open ?? .sounds] = newValue; first = 0; hovered = nil; needsDisplay = true } }
    var chooseMotif: ((Motif) -> Void)?, keepMotif: (() -> Void)?, keepPart: (() -> Void)?, dropMotif: ((String) -> Void)?, dropMacro: ((String) -> Void)?
    /// Un ensemble amène aussi ses sons et son tempo.
    var withKit = true { didSet { needsDisplay = true; if withKit != oldValue { onKit?(withKit) } } }
    var onKit: ((Bool) -> Void)?
    /// L'étagère des prises.
    var takes: Takes?, playTake: ((Take) -> Void)?, takeMenu: ((Take) -> NSMenu)?, openFolder: (() -> Void)?           // le menu du dossier
    var freshTake: URL?                 // celle qui vient d'arriver
    private var pressed: (Take, CGPoint)?
    private let loopBox = CGRect(x: 404, y: 5, width: 150, height: 18)
    func cassette(_ i: Int) -> CGRect { CGRect(x: 14 + CGFloat(i % 4) * 173, y: 30 + CGFloat(i / 4) * 105, width: 165, height: 90) }
    var folderCorner: CGPoint { let s = bounds.width / Self.size.width; return CGPoint(x: keepBox.minX * s, y: (keepBox.maxY + 4) * s) }
    private let kitBox = CGRect(x: 404, y: 5, width: 150, height: 18)
    private let partBox = CGRect(x: 250, y: 5, width: 146, height: 18)
    private var mineOpen: Bool { family == names.count - 1 }
    /// Partout sauf chez EUCLIDE, qui va à tous les sons.
    private var offersKit: Bool { open == .motifs && names[family] != "EUCLIDE" }
    private var wholeShelf: Bool { open == .motifs && (family == names.count - 1 || Motifs.all[family].motifs.first?.whole == true) }
    var choose: ((Preset) -> Void)?, keep: (() -> Void)?, step: ((Int) -> Void)?, dropMine: ((String) -> Void)?
    private var first = 0 { didSet { needsDisplay = true } }
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var catalog: [Family] { Presets.all }
    private var names: [String] { open == .motifs ? Motifs.all.map(\.name) : catalog.map(\.name) }
    private var count: Int { open == .motifs ? Motifs.all[family].motifs.count : catalog[family].presets.count }
    private static let columns = 4, rows = 6
    private let keepBox = CGRect(x: 562, y: 5, width: 142, height: 18), arrows = [CGRect(x: 676, y: 202, width: 28, height: 22), CGRect(x: 470, y: 202, width: 28, height: 22)]
    /// Les onglets se partagent la largeur, les noms longs en ayant plus.
    private func tab(_ i: Int) -> CGRect {
        let n = names, air = (690.8 - 5.15 * CGFloat(n.reduce(0) { $0 + $1.count })) / CGFloat(n.count)
        return CGRect(x: 12 + 5.15 * CGFloat(n[..<i].reduce(0) { $0 + $1.count }) + air * CGFloat(i), y: 30, width: 5.15 * CGFloat(n[i].count) + air - 2.8, height: 20)
    }
    func cell(_ i: Int) -> CGRect { CGRect(x: 12 + CGFloat(i % 4) * 173.5, y: 58 + CGFloat(i / 4) * 28, width: 169, height: 24) }
    func revealTake(_ i: Int) { let r = i / 4; if r < first { first = r } else if r > first + 1 { first = r - 1 } }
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
        arpStep = withUnsafeBytes(of: scene.state.arp) { Int($0.bindMemory(to: Int32.self)[scene.track]) }
        let now = "\(open == .arp ? arpStep : open == .song ? song.seen(scene.state) : 0) \(scene.track) \(scene.pattern) \(scene.preset) \(scene.engines) \(scene.motif)"
        if !browsing || now != seen || open == .lfo || open == .vary || open == .moves || open == .macro || open == .wav || open == .melt || open == .scene || ((open == .scale || open == .chord || open == .groove) && glow.contains { $0 > 0.02 }) || (open == .takes && takes?.playing != nil) { needsDisplay = true }
        seen = now
    }
    private var seen = "", arpStep = -1

    private let area = CGRect(x: 14, y: 30, width: 688, height: 166)
    private func angle(_ k: Int, _ x: CGFloat) -> Double { 2 * .pi * (Double((x - area.minX) / area.width) * 1.25 + Double(k) / 8 + turn) }
    private func height(_ k: Int, _ x: CGFloat) -> CGFloat { area.midY + CGFloat(sin(angle(k, x))) * area.height * 0.42 }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(superview)
        if e.modifierFlags.contains(.control) { return rightMouseDown(with: e) }
        if open == .arp { arp.down(spot(e)); needsDisplay = true; return }
        if open == .scale { scale.down(spot(e)); needsDisplay = true; return }
        if open == .recall { recall.down(spot(e)); needsDisplay = true; return }
        if open == .melt { melt.down(spot(e)); needsDisplay = true; return }
        if open == .cross { cross.down(spot(e)); needsDisplay = true; return }
        if open == .scene { stage.down(spot(e), erase: e.modifierFlags.contains(.option)); needsDisplay = true; return }
        if open == .groove { groove.down(spot(e), reset: e.modifierFlags.contains(.option)); needsDisplay = true; return }
        if open == .lfo { lfo.down(spot(e)); needsDisplay = true; return }
        if open == .vary { vary.down(spot(e)); needsDisplay = true; return }
        if open == .chord { chord.down(spot(e), exact: e.modifierFlags.contains(.shift)); needsDisplay = true; return }
        if open == .wav { wav.down(spot(e)); needsDisplay = true; return }
        if open == .macro { macro.down(spot(e), erase: e.modifierFlags.contains(.option)); needsDisplay = true; return }
        if open == .moves { moves.down(spot(e), erase: e.modifierFlags.contains(.option)); needsDisplay = true; return }
        if open == .song { song.down(spot(e), e.modifierFlags.contains(.shift)); needsDisplay = true; return }
        if open == .takes, let i = takeAt(spot(e)), let t = takes?.all[i] { pressed = (t, spot(e)); return }
        tap(CGRect(origin: spot(e), size: .zero))
    }
    override func mouseUp(with e: NSEvent) { arp.up(); lfo.up(); if open == .groove { groove.up(); needsDisplay = true }; recall.up(); if open == .cross { cross.up(); needsDisplay = true }; moves.up(); chord.up(); macro.up(); if open == .wav { wav.up(); needsDisplay = true }; if open == .macro || open == .moves || open == .chord { needsDisplay = true }; if open == .song { song.up(); needsDisplay = true }; if let (t, _) = pressed { pressed = nil; playTake?(t) } }
    /// Une cassette se tire de l'étagère vers le Finder ou un autre logiciel.
    override func mouseDragged(with e: NSEvent) {
        if open == .arp { arp.drag(spot(e)); needsDisplay = true; return }
        if open == .scale { return }
        if open == .recall { recall.drag(spot(e)); needsDisplay = true; return }
        if open == .melt { return }
        if open == .cross { cross.drag(spot(e)); needsDisplay = true; return }
        if open == .scene { return }
        if open == .groove { groove.drag(spot(e)); needsDisplay = true; return }
        if open == .lfo { lfo.drag(spot(e)); needsDisplay = true; return }
        if open == .vary { return }
        if open == .wav { wav.drag(spot(e)); needsDisplay = true; return }
        if open == .macro { macro.drag(spot(e)); needsDisplay = true; return }
        if open == .moves { moves.drag(spot(e)); needsDisplay = true; return }
        if open == .chord { chord.drag(spot(e)); needsDisplay = true; return }
        if open == .song { song.drag(spot(e)); needsDisplay = true; return }
        guard let (t, from) = pressed, hypot(spot(e).x - from.x, spot(e).y - from.y) > 5, let k = takes?.all.firstIndex(of: t) else { return }
        pressed = nil
        if !t.stems.isEmpty, stemBox(cassette(k - first * 4)).contains(from) { return dragStems(t, e) }
        let s = bounds.width / Self.size.width, r = cassette(k - first * 4), it = NSDraggingItem(pasteboardWriter: t.url as NSURL)
        let pic = NSImage(size: r.size, flipped: true) { _ in
            NSGraphicsContext.current?.cgContext.translateBy(x: -r.minX, y: -r.minY); self.drawCassette(t, r, false); return true
        }
        it.setDraggingFrame(CGRect(x: r.minX * s, y: r.minY * s, width: r.width * s, height: r.height * s), contents: pic)
        beginDraggingSession(with: [it], event: e, source: self)
    }
    /// Le coin PISTES de l'étiquette : tiré, il donne tous les fichiers séparés d'un coup.
    func stemBox(_ r: CGRect) -> CGRect { CGRect(x: r.maxX - 10 - (r.width / 2 - 52), y: r.minY + 44, width: r.width / 2 - 52, height: 21) }
    private func dragStems(_ t: Take, _ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        let all = t.stems.enumerated().map { (i, u) -> NSDraggingItem in
            let it = NSDraggingItem(pasteboardWriter: u as NSURL), n = Ink.text(u.deletingPathExtension().lastPathComponent, 10, Ink.black, bold: true), z = CGSize(width: n.size().width + 12, height: 18)
            it.setDraggingFrame(CGRect(x: p.x + 8, y: p.y + CGFloat(i) * 20, width: z.width, height: z.height), contents: NSImage(size: z, flipped: true) { b in Ink.orange.setFill(); Ink.round(b, 3).fill(); n.draw(at: CGPoint(x: 6, y: 2)); return true })
            return it
        }
        beginDraggingSession(with: all, event: e, source: self)
    }
    private func spot(_ e: NSEvent) -> CGPoint { let p = convert(e.locationInWindow, from: nil), s = bounds.width / Self.size.width; return CGPoint(x: p.x / s, y: p.y / s) }
    private func takeAt(_ q: CGPoint) -> Int? { (0..<8).first { cassette($0).contains(q) }.map { $0 + first * 4 }.flatMap { $0 < (takes?.all.count ?? 0) ? $0 : nil } }
    private func index(_ q: CGPoint) -> Int? {
        if open == .takes { return takeAt(q) }
        let n = count
        return (0..<(Self.columns * Self.rows)).first { cell($0).contains(q) }.map { $0 + first * Self.columns }.flatMap { $0 < n ? $0 : nil }
    }
    func tap(_ r: CGRect) {
        let q = CGPoint(x: r.midX, y: r.midY)
        if let i = arrows.firstIndex(where: { $0.contains(q) }), !browsing { step?(i == 0 ? 1 : -1); return }
        if open == .arp { arp.down(q); arp.up(); needsDisplay = true; return }
        if open == .scale { scale.down(q); needsDisplay = true; return }
        if open == .recall { recall.down(q); recall.up(); needsDisplay = true; return }
        if open == .melt { melt.down(q); needsDisplay = true; return }
        if open == .cross { cross.down(q); cross.up(); needsDisplay = true; return }
        if open == .scene { stage.down(q); needsDisplay = true; return }
        if open == .groove { groove.down(q); groove.up(); needsDisplay = true; return }
        if open == .lfo { lfo.down(q); lfo.up(); needsDisplay = true; return }
        if open == .vary { vary.down(q); needsDisplay = true; return }
        if open == .wav { wav.down(q); wav.up(); needsDisplay = true; return }
        if open == .macro { macro.down(q, erase: false); macro.up(); needsDisplay = true; return }
        if open == .moves { moves.down(q, erase: false); moves.up(); needsDisplay = true; return }
        if open == .chord { chord.down(q); chord.up(); needsDisplay = true; return }
        if open == .song { song.down(q, false); song.up(); needsDisplay = true; return }
        if open == .takes {
            if keepBox.contains(q) { openFolder?() } else if loopBox.contains(q) { takes?.loop.toggle(); needsDisplay = true } else if let i = takeAt(q), let t = takes?.all[i] { playTake?(t) }
            return
        }
        if browsing {
            if keepBox.contains(q) { open != .motifs ? keep?() : keepMotif?() } else if open == .motifs, partBox.contains(q) { keepPart?() } else if offersKit, kitBox.contains(q) { withKit.toggle() }
            else if let f = names.indices.first(where: { tab($0).contains(q) }) { family = f }
            else if let i = index(q) { if open == .motifs { chooseMotif?(Motifs.all[family].motifs[i]) } else { choose?(catalog[family].presets[i]) } }
            return
        }
        guard area.insetBy(dx: 0, dy: -8).contains(q) else { return }
        pick?((0..<trackCount).min { abs(height($0, q.x) - q.y) < abs(height($1, q.x) - q.y) }!)
    }
    override func rightMouseDown(with e: NSEvent) {
        if open == .vary { if let i = vary.part(spot(e)) { NSMenu.popUpContextMenu(song.menu(part: i), with: e, for: self) }; return }
        if open == .macro { if let n = macro.own(spot(e)) { eraseMenu(n, e) } else { macro.drop(spot(e)) }; needsDisplay = true; return }
        if open == .scene {
            if case .slot(let i)? = stage.at(spot(e)), stage.project().scenes[i] != nil {
                let m = NSMenu(); for (n, a) in [("Remplacer par ce qui joue", #selector(replaceScene)), ("Effacer la scène", #selector(eraseScene))] { let it = NSMenuItem(title: n, action: a, keyEquivalent: ""); it.target = self; it.tag = i; m.addItem(it) }
                NSMenu.popUpContextMenu(m, with: e, for: self)
            }
            return
        }
        if open == .scale || open == .cross || open == .recall || open == .melt || open == .groove || open == .lfo || open == .moves || open == .chord { return }
        if open == .song { if let m = song.menu(spot(e)) { NSMenu.popUpContextMenu(m, with: e, for: self) }; return }
        if open == .takes {
            if let i = takeAt(spot(e)), let t = takes?.all[i], let m = takeMenu?(t) { NSMenu.popUpContextMenu(m, with: e, for: self) }
            return
        }
        guard open != .arp, browsing, family == names.count - 1, let i = index(spot(e)) else { return }
        eraseMenu(open == .motifs ? Motifs.mine[i].name : catalog[family].presets[i].name, e)
    }
    @objc private func replaceScene(_ i: NSMenuItem) { stage.replace(i.tag); needsDisplay = true }
    @objc private func eraseScene(_ i: NSMenuItem) { stage.slot(i.tag, erase: true); needsDisplay = true }
    private func eraseMenu(_ n: String, _ e: NSEvent) {
        let m = NSMenu(), it = NSMenuItem(title: "Effacer « \(n) »", action: #selector(erase), keyEquivalent: "")
        it.target = self; it.representedObject = n; m.addItem(it)
        NSMenu.popUpContextMenu(m, with: e, for: self)
    }
    @objc private func erase(_ i: NSMenuItem) { if let n = i.representedObject as? String { open == .macro ? dropMacro?(n) : open == .motifs ? dropMotif?(n) : dropMine?(n) }; hovered = nil; macro.hovered = nil; needsDisplay = true }
    override func scrollWheel(with e: NSEvent) {
        guard browsing, open != .arp, open != .scale, open != .lfo, open != .vary, open != .moves, open != .chord, open != .macro, open != .wav, open != .groove, open != .recall, open != .melt, open != .cross, open != .scene else { return }
        if open == .song {
            rest += e.scrollingDeltaY / (e.hasPreciseScrollingDeltas ? 40 : 1)
            let n = Int(rest); rest -= CGFloat(n); if n != 0 { song.scroll(-n); needsDisplay = true }
            return
        }
        let lines = ((open == .takes ? takes?.all.count ?? 0 : count) + Self.columns - 1) / Self.columns, rows = open == .takes ? 2 : Self.rows
        rest += e.scrollingDeltaY / (e.hasPreciseScrollingDeltas ? 28 : 1)
        let n = Int(rest); rest -= CGFloat(n)
        first = max(0, min(max(0, lines - rows), first - n))
    }
    private var rest: CGFloat = 0
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with e: NSEvent) {
        if open == .arp { let s = arp.at(spot(e)); if s != arp.hovered { arp.hovered = s; needsDisplay = true }; return }
        if open == .chord { let s = chord.at(spot(e)); if s != chord.hovered { chord.hovered = s; needsDisplay = true }; return }
        if open == .wav { let s = wav.at(spot(e)); if s != wav.hovered { wav.hovered = s; needsDisplay = true }; return }
        if open == .macro { let s = macro.at(spot(e)); if s != macro.hovered { macro.hovered = s; needsDisplay = true }; return }
        if open == .moves { moves.mouse = spot(e); moves.hovered = moves.at(spot(e)); needsDisplay = true; return }
        if open == .vary { vary.hovered = vary.at(spot(e)); needsDisplay = true; return }
        if open == .recall { let s = recall.at(spot(e)); if s != recall.hovered { recall.hovered = s; needsDisplay = true }; return }
        if open == .melt { let s = melt.at(spot(e)); if s != melt.hovered { melt.hovered = s; needsDisplay = true }; return }
        if open == .cross { let s = cross.at(spot(e)); if s != cross.hovered { cross.hovered = s; needsDisplay = true }; return }
        if open == .scene { let s = stage.at(spot(e)); if s != stage.hovered { stage.hovered = s; needsDisplay = true }; return }
        if open == .groove { let s = groove.at(spot(e)); if s != groove.hovered { groove.hovered = s; needsDisplay = true }; return }
        if open == .lfo { lfo.hovered = lfo.at(spot(e)); needsDisplay = true; return }
        if open == .scale { let s = scale.at(spot(e)); if s != scale.hovered { scale.hovered = s; needsDisplay = true }; return }
        if open == .song { let s = song.at(spot(e)); if s != song.hovered { song.hovered = s; needsDisplay = true }; return }
        hovered = browsing ? index(spot(e)) : nil
    }
    override func mouseExited(with e: NSEvent) { hovered = nil; vary.hovered = nil; moves.hovered = nil; if chord.hovered != nil { chord.hovered = nil; needsDisplay = true }; if lfo.hovered != nil { lfo.hovered = nil; needsDisplay = true }; if scale.hovered != nil { scale.hovered = nil; needsDisplay = true }; if song.hovered != nil { song.hovered = nil; needsDisplay = true }; if arp.hovered != nil { arp.hovered = nil; needsDisplay = true } }

    private func drawCatalog() {
        let motifs = open == .motifs
        Ink.text(!motifs ? "SONS · PISTE \(scene.track + 1)" : "MOTIF \(scene.pattern + 1) · " + (mineOpen ? "LES TIENS" : wholeShelf ? "LES HUIT PISTES" : "PISTE \(scene.track + 1)"), 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        if offersKit {
            (withKit ? Ink.orange : Ink.c(0x2E2E2E)).setFill(); Ink.round(kitBox, 4).fill()
            Ink.center(Ink.text(withKit ? (wholeShelf ? "AVEC SONS ET TEMPO" : "AVEC LE SON") : "NOTES SEULES", 10, withKit ? Ink.black : Ink.c(0xF2F2F2), bold: true, kern: 0.5), kitBox.midX, kitBox.midY)
        }
        if motifs {
            Ink.c(0x2E2E2E).setFill(); Ink.round(partBox, 4).fill()
            Ink.center(Ink.text("GARDER LA PISTE \(scene.track + 1)…", 10, Ink.c(0xF2F2F2), bold: true, kern: 0.5), partBox.midX, partBox.midY)
        }
        Ink.c(0x2E2E2E).setFill(); Ink.round(keepBox, 4).fill()
        Ink.center(Ink.text(!motifs ? "GARDER CE SON…" : "GARDER LE MOTIF \(scene.pattern + 1)…", 10, Ink.c(0xF2F2F2), bold: true, kern: 0.5), keepBox.midX, keepBox.midY)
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
            while n.count > 1, Ink.text(n, 11, Ink.paper, bold: true).size().width > (Presets.families.indices.contains(family) && Presets.families[family].name == "WAV" && !motifs ? 142 : 108) { n = String(n.dropLast(n.hasSuffix("…") ? 2 : 1)) + "…" }
            Ink.text(n, 11, on ? Ink.black : Ink.c(0xF2F2F2), bold: true).draw(at: CGPoint(x: r.minX + 8, y: r.midY - 7))
            let t = Ink.text(EngineInfo.all[Int(list[i].sound[P.engine])].short == "WAV" && Presets.families.indices.contains(family) ? "" : EngineInfo.all[Int(list[i].sound[P.engine])].short, 8.5, on ? Ink.c(0x0A0A0A, 0.7) : Ink.c(0xF2F2F2, 0.4))
            t.draw(at: CGPoint(x: r.maxX - 7 - t.size().width, y: r.midY - 5))
        }
        Ink.text("Clic : charger et écouter · ⌘↓ ⌘↑ : suivant, précédent · les pas, le niveau et le pan ne bougent pas", 9.5, Ink.c(0xF2F2F2, 0.5)).draw(at: CGPoint(x: 14, y: 244))
    }

    /// Deux planches, et une cassette par prise.
    private func drawShelf() {
        let list = takes?.all ?? [], lines = (list.count + 3) / 4
        first = max(0, min(first, lines - 2))
        Ink.text(list.isEmpty ? "ÉTAGÈRE" : "ÉTAGÈRE · \(list.count) PRISE\(list.count > 1 ? "S" : "")", 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        let loop = takes?.loop == true
        for (r, t, on) in [(loopBox, loop ? "ÉCOUTE EN BOUCLE" : "ÉCOUTE UNE FOIS", loop), (keepBox, "DOSSIER DES PRISES…", false)] {
            (on ? Ink.orange : Ink.c(0x2E2E2E)).setFill(); Ink.round(r, 4).fill()
            Ink.center(Ink.text(t, 10, on ? Ink.black : Ink.c(0xF2F2F2), bold: true, kern: 0.5), r.midX, r.midY)
        }
        for row in 0..<2 {
            let y = 121 + CGFloat(row) * 105                // la planche, son chant, et l'ombre tramée dessous
            Ink.c(0xCFC8BB).setFill(); CGRect(x: 6, y: y, width: 704, height: 4).fill()
            Ink.c(0x8C857A).setFill(); CGRect(x: 6, y: y + 4, width: 704, height: 3).fill()
            Ink.c(0x3A3632).setFill()
            for x in stride(from: CGFloat(8), to: 708, by: 4) { CGRect(x: x, y: y + 8, width: 1.5, height: 1.5).fill(); CGRect(x: x + 2, y: y + 10.5, width: 1.5, height: 1.5).fill() }
        }
        for k in 0..<8 where k + first * 4 < list.count { let i = k + first * 4; drawCassette(list[i], cassette(k), hovered == i) }
        if list.isEmpty { Ink.center(Ink.text("Rien encore. Choisis un nombre de mesures, puis PRISE.", 11.5, Ink.c(0xF2F2F2, 0.6)), Self.size.width / 2, 80) }
        if lines > 2 {
            let r = CGRect(x: 709, y: 32, width: 3, height: 195)
            Ink.c(0x1F1F1F).setFill(); Ink.round(r, 1.5).fill()
            Ink.orange.setFill(); Ink.round(CGRect(x: r.minX, y: r.minY + r.height * CGFloat(first) / CGFloat(lines), width: 3, height: r.height * 2 / CGFloat(lines)), 1.5).fill()
        }
        do {                                    // où l'on est : la fin du chemin compte plus que son début
            var p = Recorder.folder == Recorder.home ? "Musique/Tresse" : (Recorder.folder.path as NSString).abbreviatingWithTildeInPath
            while p.count > 2, Ink.text(p, 9.5, Ink.orange).size().width > 230 { p = "…" + p.dropFirst(p.hasPrefix("…") ? 2 : 1) }
            Ink.text(p, 9.5, Ink.orange).draw(at: CGPoint(x: 166, y: 8))
        }
        Ink.text("Clic : écouter · tirer : vers un autre logiciel ; par le coin PISTES, toutes les pistes · clic droit : renommer, corbeille", 9.5, Ink.c(0xF2F2F2, 0.5)).draw(at: CGPoint(x: 14, y: 248))
    }
    private func drawCassette(_ t: Take, _ r: CGRect, _ hover: Bool) {
        let on = takes?.playing == t.url, new = freshTake == t.url, at = on ? CGFloat(takes?.progress ?? 0) : 0
        (hover ? Ink.c(0x4A4540) : Ink.c(0x33302C)).setFill(); Ink.round(r, 6).fill()
        (on || new ? Ink.orange : Ink.c(0x5E5851)).setStroke(); let edge = Ink.round(r.insetBy(dx: 0.75, dy: 0.75), 6); edge.lineWidth = on || new ? 1.5 : 1; edge.stroke()
        Ink.c(0x12100F).setFill()
        for p in [CGPoint(x: r.minX + 5, y: r.minY + 5), CGPoint(x: r.maxX - 5, y: r.minY + 5), CGPoint(x: r.minX + 5, y: r.maxY - 5), CGPoint(x: r.maxX - 5, y: r.maxY - 5)] { NSBezierPath(ovalIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)).fill() }
        // l'étiquette : le nom, l'onde, une bande tramée
        let l = CGRect(x: r.minX + 10, y: r.minY + 7, width: r.width - 20, height: 63)
        Ink.paper.setFill(); Ink.round(l, 3).fill()
        var n = t.title
        while n.count > 1, Ink.text(n, 8.5, Ink.black, bold: true).size().width > l.width - 10 { n = String(n.dropLast(n.hasSuffix("…") ? 2 : 1)) + "…" }
        Ink.text(n, 8.5, Ink.black, bold: true).draw(at: CGPoint(x: l.minX + 5, y: l.minY + 3))
        Ink.c(0x0A0A0A, 0.35).setFill(); CGRect(x: l.minX + 5, y: l.minY + 15, width: l.width - 10, height: 0.7).fill()
        for (i, v) in t.wave.enumerated() {
            let h = max(1, CGFloat(v) * 15), x = l.minX + 5 + CGFloat(i) * (l.width - 10) / 64
            (on && CGFloat(i) / 64 <= at ? Ink.c(0xD9540B) : Ink.black).setFill(); CGRect(x: x, y: l.minY + 25 - h / 2, width: 1.4, height: h).fill()
        }
        // la fenêtre et ses deux bobines : la bande passe de l'une à l'autre
        let w = CGRect(x: l.midX - 42, y: l.minY + 36, width: 84, height: 23)
        Ink.orange.setFill(); CGRect(x: l.minX, y: w.minY + 3, width: l.width, height: 17).fill()
        Ink.black.setFill(); Ink.round(w, 11.5).fill()
        if !t.stems.isEmpty {
            let b = stemBox(r)
            Ink.center(Ink.text("\(t.stems.count)", 9, Ink.black, bold: true), b.midX, b.minY + 6)
            Ink.center(Ink.text("PISTE" + (t.stems.count > 1 ? "S" : ""), 5.5, Ink.black, bold: true), b.midX, b.minY + 14.5)
        }
        for (x, full) in [(w.minX + 15, 1 - at), (w.maxX - 15, at)] {
            let c = CGPoint(x: x, y: w.midY), tape = 6 + 4.5 * full
            Ink.c(0x5A3A22).setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - tape, y: c.y - tape, width: 2 * tape, height: 2 * tape)).fill()
            Ink.paper.setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - 5.5, y: c.y - 5.5, width: 11, height: 11)).fill()
            for k in 0..<3 {
                let a = Double(k) * .pi / 3 + (on ? CACurrentMediaTime() * 3 : 0), u = CGPoint(x: cos(a) * 5, y: sin(a) * 5)
                Ink.line(CGPoint(x: c.x - u.x, y: c.y - u.y), CGPoint(x: c.x + u.x, y: c.y + u.y), 1.6, Ink.black)
            }
        }
        Ink.center(Ink.text(t.label, 8.5, on ? Ink.orange : Ink.paper, bold: true), r.midX, r.maxY - 10)
    }

    private func drawMotifs() {
        let list = Motifs.all[family].motifs, soft = Ink.c(0xF2F2F2, 0.5)
        if list.isEmpty { Ink.center(Ink.text("GARDER CE MOTIF : les huit pistes et leurs sons. GARDER LA PISTE : ses notes seules.", 11.5, Ink.c(0xF2F2F2, 0.6)), Self.size.width / 2, 140) }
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
        let what = mineOpen ? "Clic : charger dans le motif \(scene.pattern + 1) · clic droit : effacer" : wholeShelf ? (withKit ? "Clic : remplace le motif \(scene.pattern + 1), les sons, leur mélange et le tempo" : "Clic : remplace les notes du motif \(scene.pattern + 1) ; tes sons restent") : "Clic : les notes" + (offersKit && withKit ? " et le son" : "") + " de la piste \(scene.track + 1), dans le motif \(scene.pattern + 1)"
        Ink.text(what + " · ⌘Z : revenir · ⌘↓ ⌘↑ : suivant, précédent", 9.5, soft).draw(at: CGPoint(x: 14, y: 244))
    }

    override func draw(_ dirty: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext, scene.lanes.count == trackCount else { return }
        let s = bounds.width / Self.size.width
        g.scaleBy(x: s, y: s)
        Ink.black.setFill(); Ink.round(CGRect(origin: .zero, size: Self.size), 8).fill()
        if open == .arp { return arp.draw(track: scene.track, step: arpStep) }
        if open == .takes { return drawShelf() }
        if open == .vary { return vary.draw(scene.state) }
        if open == .wav { return wav.draw() }
        if open == .macro { return macro.draw(scene.state) }
        if open == .moves { return moves.draw(track: scene.track, engine: scene.engines[scene.track], scene.state) }
        if open == .recall { return recall.draw() }
        if open == .melt { return melt.draw(scene.state) }
        if open == .cross { return cross.draw() }
        if open == .scene { return stage.draw(scene.state, glow: glow) }
        if open == .groove { return groove.draw(scene.state, glow: glow) }
        if open == .lfo { return lfo.draw(track: scene.track, scene.state) }
        if open == .chord { return chord.draw(scene.state, glow: glow) }
        if open == .scale { return scale.draw(scene.state, glow: glow) }
        if open == .song { return song.draw(scene.state, pattern: scene.pattern) }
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

extension BraidView: NSDraggingSource {
    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { .copy }
}
