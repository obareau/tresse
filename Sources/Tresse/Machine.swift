import UniformTypeIdentifiers
import AppKit
import Carbon.HIToolbox
import CTresse

/// Un vumètre sur son propre calque : il bouge sans faire redessiner la façade.
final class Meter: NSView {
    let design: CGRect, paint: () -> Void
    init(_ r: CGRect, _ f: @escaping () -> Void) { design = r; paint = f; super.init(frame: .zero); wantsLayer = true }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func draw(_ dirty: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.scaleBy(x: bounds.width / design.width, y: bounds.height / design.height)
        g.translateBy(x: -design.minX, y: -design.minY)
        paint()
    }
}

/// La machine : la façade est dessinée une fois par taille, le reste suit la musique.
final class Machine: NSView {
    static let margin: CGFloat = 16, caption: CGFloat = 30
    static let design = CGSize(width: Face.size.width + 2 * margin, height: Face.size.height + 2 * margin + caption)

    let store: Store, remote = Remote(), recorder = Recorder(), takes = Takes(), braid = BraidView(frame: .zero)
    var onTick: (() -> Void)?
    var ports = (midi: "", output: "", clock: "") { didSet { if ports != oldValue { redraw(captionBox) } } }
    var outputMenu: (() -> NSMenu)?, midiMenu: (() -> NSMenu)?, clockMenu: (() -> NSMenu)?
    private var outputBox = CGRect.zero, midiBox = CGRect.zero, clockBox = CGRect.zero
    var problem: String? { didSet { if problem != oldValue { redraw(captionBox) } } }
    var midiLamp = false { didSet { if midiLamp != oldValue { redraw(captionBox) } } }

    private(set) var track = 0 { didSet { if track != oldValue { chosen = nil; needsDisplay = true; showPlace(); onTrack?(track) } } }
    var onTrack: ((Int) -> Void)?
    private var page = 0, follow = true, octave = 3
    private var chosen: Int? { didSet { if chosen != oldValue { needsDisplay = true } } }      // le pas choisi, sur la piste choisie
    private var pattern = 0, chain = 0...0
    private var state = tr_state()
    private var levels = [CGFloat](repeating: 0, count: 10)
    private var lastNote = [Int?](repeating: nil, count: trackCount)
    private var hover: Zone? { didSet { if hover != oldValue { redraw(captionBox); for z in [hover, oldValue] { if let z { redraw(z) } } } } }
    private var said: (String, Double)?
    private var face: CGImage?, faceScale: CGFloat = 0, legends = Face.legends(), timer: Timer?, frameCount = 0
    private var laneClip: Lane?, patternClip: Pattern?

    // le geste en cours
    private var grabbed: Zone?, grabY: CGFloat = 0, startValue: Float = 0, moved = false, painting = false, erase = false
    private var sounding: [String: (Int, Int)] = [:]                // ce qui tient une note : la souris, une touche → (piste, note)

    init(store: Store) {
        self.store = store
        super.init(frame: CGRect(origin: .zero, size: Self.design))
        addSubview(braid)
        for t in 0..<trackCount { let r = Face.box[.level(t)]!; meters.append(Meter(r) { [weak self] in self?.drawLevel(t, r) }) }
        meters.append(Meter(Face.vu) { [weak self] in self?.drawVU() })
        meters.forEach(addSubview)
        braid.pick = { [weak self] in self?.track = $0 }
        braid.choose = { [weak self] in self?.loadSound($0) }
        braid.step = { [weak self] in self?.nextSound($0) }
        braid.keep = { [weak self] in self?.keepSound() }
        braid.chooseMotif = { [weak self] in self?.loadMotif($0) }
        braid.keepMotif = { [weak self] in self?.keepMotif() }
        braid.keepPart = { [weak self] in self?.keepPart() }
        braid.dropMotif = { n in do { try Motifs.drop(n) } catch { NSAlert(error: error).runModal() } }
        braid.dropMacro = { n in do { try Macros.drop(n) } catch { NSAlert(error: error).runModal() } }
        braid.dropMine = { n in do { try Presets.drop(n) } catch { NSAlert(error: error).runModal() } }
        recorder.onProblem = { [weak self] in self?.problem = $0 }
        recorder.onTake = { [weak self] u in
            guard let self else { return }
            self.braid.freshTake = u
            self.takes.reload(except: nil)
            self.tell("Prise rangée sur l'étagère : \(u.deletingPathExtension().lastPathComponent)")
        }
        braid.takes = takes
        if !Self.trial { braid.withKit = UserDefaults.standard.object(forKey: "motifs-avec-sons") as? Bool ?? true; braid.onKit = { UserDefaults.standard.set($0, forKey: "motifs-avec-sons") } }
        braid.arp.arp = { [weak self] in self.map { $0.store.project.arps[$0.track] } ?? Arp() }
        braid.arp.change = { [weak self] n, f in self?.editArp(n, f) }
        braid.arp.live = { [weak self] f in if let s = self { let t = s.track; s.store.edit { f(&$0.arps[t]) } } }
        braid.arp.hold = { [weak self] on in if on { self?.store.begin() } else { self?.store.end("Arpège") } }
        braid.arp.pick = { [weak self] in
            guard let self else { return }
            let k = self.braid.bounds.width / BraidView.size.width
            self.arpMenu().popUp(positioning: nil, at: CGPoint(x: 594 * k, y: 212 * k), in: self.braid)
        }
        remote.read = { [weak self] in self?.reading($0) ?? (P.all[0], 0) }
        remote.write = { [weak self] in self?.turned($0, $1) }
        remote.press = { [weak self] in self?.pressed($0, $1) }
        remote.name = { [weak self] in self?.name($0) ?? "" }
        remote.tell = { [weak self] in if !$0.isEmpty { self?.tell($0) } }
        remote.onChange = { [weak self] in self?.needsDisplay = true }
        remote.load()
        braid.vary.project = { [weak self] in self?.store.project ?? Project() }
        braid.vary.pattern = { [weak self] in self?.pattern ?? 0 }
        braid.vary.tell = { [weak self] in self?.tell($0) }
        braid.vary.put = { [weak self] v in
            guard let self else { return }
            let q = self.pattern; self.store.change("Variation") { $0.patterns[q] = v }; self.chosen = nil; self.needsDisplay = true
        }
        braid.vary.aside = { [weak self] v, base in self?.layAside(v, base) ?? false }
        braid.vary.add = { [weak self] v, base in self?.addToSong(v, base) }
        braid.vary.build = { [weak self] base, t in self?.build(base, t) }
        braid.vary.go = { [weak self] in self?.goPart($0) }
        braid.vary.openSong = { [weak self] in self?.show(.song) }
        store.closing = { [weak self] in self?.letGoOfKnobs() }
        braid.chord.project = { [weak self] in self?.store.project ?? Project() }
        braid.chord.track = { [weak self] in self?.track ?? 0 }
        braid.chord.chosen = { [weak self] in self?.chosen }
        braid.chord.lane = { [weak self] in self?.lane ?? Lane() }
        braid.chord.choose = { [weak self] in self?.chooseChord($0) }
        braid.chord.follow = { [weak self] in self?.followChord() }
        braid.chord.propose = { [weak self] in self?.propose() }
        braid.chord.octave = { [weak self] in self?.octave ?? 3 }
        braid.chord.openScale = { [weak self] in self?.show(.scale) }
        braid.chord.guess = { [weak self] in self?.guessChordScale() }
        braid.chord.hold = { [weak self] on in if on { self?.store.begin() } else { self?.endStrum() } }
        braid.chord.set = { [weak self] p, v in self?.setChord(p, v) }
        braid.chord.play = { [weak self] n in
            guard let self else { return }
            if let n = n { self.play(n - Int(self.sound[P.tune]), 100, "accord") } else { self.release("accord") }
        }
        braid.cross.project = { [weak self] in self?.store.project ?? Project() }
        braid.cross.track = { [weak self] in self?.track ?? 0 }
        braid.cross.hold = { [weak self] on in if on { self?.settle(); self?.store.begin() } else { self?.store.end("Croiser") } }
        braid.cross.write = { [weak self] s, w, n, twin, only in
            guard let self else { return }
            let t = self.track
            if only { self.grip(t, P.blend); self.store.edit { $0.sounds[t][P.blend] = s[P.blend] }; self.needsDisplay = true; return }
            self.store.edit { p in p.twins[t] = twin; p.sounds[t] = Preset(name: n, root: 48, sound: s).applied(to: p.sounds[t]); p.labels[t] = n; if !w.isEmpty { p.waves[t] = w } }
            self.needsDisplay = true
        }
        braid.cross.listen = { [weak self] in guard let self else { return }; if !self.state.playing || self.lane.isEmpty { self.taste(self.engine(self.track) == Waves.engine ? self.plainNote : self.freshNote(self.track), 0.4) } }
        braid.cross.writing = { [weak self] in guard let self else { return false }; return self.store.aiming || (self.state.rec && self.state.playing) }
        braid.cross.used = { [weak self] in
            guard let self else { return false }; let p = self.store.project, t = self.track
            return p.macro.aims[Aim(t: t, p: P.blend)] != nil || p.patterns.contains { $0.lanes[t].motion[P.blend] != nil }
        }
        braid.cross.now = { [weak self] in guard let self, self.store.project.twins[self.track] != nil else { return nil }; return self.shown(.param(P.blend)) }
        braid.cross.keep = { [weak self] in guard let self else { return }; self.braid.cross.b == nil ? self.tell("Choisis d'abord l'autre son") : self.keepSound() }
        braid.cross.toMacro = { [weak self] in self?.crossToMacro() }
        braid.stage.project = { [weak self] in self?.store.project ?? Project() }
        braid.stage.state = { [weak self] in self?.state ?? tr_state() }
        braid.stage.quiet = { [weak self] in guard let self else { return [] }; return Set((0..<trackCount).filter(self.store.silent)) }
        braid.stage.waiting = { [weak self] in guard let self else { return (nil, nil) }; return (self.plan?.pattern ?? (self.state.queued >= 0 ? Int(self.state.queued) : nil), self.plan?.mutes) }
        braid.stage.launch = { [weak self] in self?.launch($0, $1) }
        braid.stage.record = { [weak self] in self?.recordScene() }
        braid.stage.recording = { [weak self] in guard let self, self.performing else { return nil }; return self.performance?.count ?? 0 }
        braid.stage.keep = { [weak self] i, s in
            guard let self else { return }
            self.store.change(s == nil ? "Effacer la scène" : "Garder la scène") { $0.scenes[i] = s }; let n = String(UnicodeScalar(UInt8(65 + i)))
            self.tell(s.map { "Scène \(n) : motif \($0.pattern + 1), " + ($0.mutes.isEmpty ? "toutes les pistes" : "\($0.mutes.count) piste\($0.mutes.count > 1 ? "s" : "") coupée\($0.mutes.count > 1 ? "s" : "")") } ?? "Scène \(n) effacée")
        }
        braid.groove.listen = { [weak self] in
            guard let self else { return }
            let b = GroovePanel.box(.listen), k = self.braid.bounds.width / BraidView.size.width
            self.grooveMenu().popUp(positioning: nil, at: CGPoint(x: b.minX * k, y: b.maxY * k), in: self.braid)
        }
        braid.recall.track = { [weak self] in self?.track ?? 0 }
        braid.recall.pattern = { [weak self] in self?.pattern ?? 0 }
        braid.recall.put = { [weak self] in self?.recall(shown: true) }
        braid.melt.project = { [weak self] in self?.store.project ?? Project() }
        braid.melt.track = { [weak self] in self?.track ?? 0 }
        braid.melt.pattern = { [weak self] in self?.pattern ?? 0 }
        braid.melt.go = { [weak self] in self?.melt($0) }
        braid.groove.project = { [weak self] in self?.store.project ?? Project() }
        braid.groove.track = { [weak self] in self?.track ?? 0 }
        braid.groove.pick = { [weak self] t in if let s = self, s.track != t { s.track(t) } }
        braid.groove.hold = { [weak self] on in if on { self?.store.begin() } else { self?.store.end("Groove"); self?.redraw(.groove) } }
        braid.groove.set = { [weak self] t, p, v in self?.store.edit { $0.sounds[t][p] = v } }
        braid.groove.wear = { [weak self] i in
            guard let self else { return }
            self.store.change("Groove") { Groove.wear(i, &$0) }
            self.tell(Groove.all[i].name + " : " + Groove.all[i].what); self.redraw(.groove)
        }
        braid.moves.lane = { [weak self] in self?.lane ?? Lane() }
        braid.moves.base = { [weak self] in self?.sound[$0] ?? 0 }
        braid.moves.hold = { [weak self] on in if on { self?.store.begin() } else { self?.store.end("Dessiner le mouvement") } }
        braid.moves.edit = { [weak self] n, f in
            guard let self else { return }
            let q = self.pattern, t = self.track
            if self.store.open { self.store.edit { f(&$0.patterns[q].lanes[t]) } } else { self.store.change(n) { f(&$0.patterns[q].lanes[t]) } }
            self.redraw(.moves); P.moves.forEach { self.redraw(.dial(.param($0))) }
        }
        braid.macro.project = { [weak self] in self?.store.project ?? Project() }
        braid.macro.pattern = { [weak self] in self?.pattern ?? 0 }
        braid.macro.now = { [weak self] in self?.macroNow ?? 0 }
        braid.macro.aiming = { [weak self] in self?.store.aiming ?? false }
        braid.macro.toggleAim = { [weak self] in self?.toggleAiming() }
        braid.macro.pick = { [weak self] in self?.loadMacro($0) }
        braid.macro.take = { [weak self] in self?.loadMacro($0) }
        braid.macro.keep = { [weak self] in self?.keepMacro() }
        braid.macro.hold = { [weak self] on in if on { self?.settle(); self?.store.begin() } else { self?.store.end("MACRO") } }
        braid.macro.edit = { [weak self] n, f in
            guard let self else { return }
            if self.store.open { self.store.edit(f) } else { self.store.change(n, f) }
            self.needsDisplay = true
        }
        braid.lfo.sound = { [weak self] in self?.sound ?? P.all.map(\.start) }
        braid.lfo.set = { [weak self] p, v in self?.setLfo(p, v) }
        braid.lfo.live = { [weak self] p, v in self?.set(.param(p), v) }
        braid.lfo.hold = { [weak self] on in if on { self?.store.begin() } else { self?.store.end("Force du LFO") } }
        braid.scale.project = { [weak self] in self?.store.project ?? Project() }
        braid.scale.edit = { [weak self] n, f in self?.editScale(n, f) }
        braid.scale.guess = { [weak self] in self?.guessScale() }
        braid.song.project = { [weak self] in self?.store.project ?? Project() }
        braid.song.edit = { [weak self] n, f in self?.editSong(n, f) }
        braid.song.pop = { [weak self] m, q in guard let b = self?.braid else { return }; let k = b.bounds.width / BraidView.size.width; m.popUp(positioning: nil, at: CGPoint(x: q.x * k, y: q.y * k), in: b) }
        braid.song.go = { [weak self] in self?.goPart($0) }
        braid.song.record = { [weak self] in self?.recordSong() }
        braid.song.recording = { [weak self] in self?.recorder.busy == true }
        takes.onChange = { [weak self] in self?.braid.needsDisplay = true }
        braid.playTake = { [weak self] in self?.listen($0) }
        braid.takeMenu = { [weak self] in self?.takeMenu($0) ?? NSMenu() }
        registerForDraggedTypes([.fileURL])
        braid.wav.intake.done = { [weak self] in self?.took($0, $1) }
        braid.wav.intake.failed = { [weak self] in self?.tell($0); self?.braid.needsDisplay = true }
        braid.wav.track = { [weak self] in self?.track ?? 0 }
        braid.wav.project = { [weak self] in self?.store.project ?? Project() }
        braid.wav.lost = { [weak self] in self?.store.missing.contains($0) ?? false }
        braid.wav.step = { [weak self] in self?.step }
        braid.wav.playing = { [weak self] in self?.pattern ?? 0 }
        braid.wav.act = { [weak self] in self?.wavSpot($0) }
        braid.wav.hold = { [weak self] on in if on { self?.settle(); self?.store.begin() } else { self?.store.end("Tranche") } }
        braid.wav.aim = { [weak self] v in
            guard let self, self.engine(self.track) == Waves.engine else { return }
            if let i = self.chosen { self.editStep(i) { $0.lock[P.morph] = v }; self.redraw(.pad(self.track, i % 16)) } else { let t = self.track; self.store.edit { $0.sounds[t][P.morph] = v } }
            self.redraw(.dial(.param(P.morph)))
        }
        braid.wav.listen = { [weak self] in guard let self, self.chosen == nil else { return }; self.taste(self.plainNote, 0.35) }
        braid.openFolder = { [weak self] in guard let self else { return }; self.folderMenu().popUp(positioning: nil, at: self.braid.folderCorner, in: self.braid) }
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NotificationCenter.default.addObserver(self, selector: #selector(layoutChanged), name: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var needsDisplay: Bool { didSet { if needsDisplay { meters.forEach { $0.needsDisplay = true } } } }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var undoManager: UndoManager? { store.undo }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    @objc private func layoutChanged() { legends = Face.legends(); needsDisplay = true }

    // MARK: géométrie

    private var scale: CGFloat { min(bounds.width / Self.design.width, bounds.height / Self.design.height) }
    private var origin: CGPoint {
        CGPoint(x: (bounds.width - Self.design.width * scale) / 2 + Self.margin * scale, y: (bounds.height - Self.design.height * scale) / 2 + Self.margin * scale)
    }
    private func area(_ r: CGRect) -> CGRect { CGRect(x: origin.x + r.minX * scale, y: origin.y + r.minY * scale, width: r.width * scale, height: r.height * scale) }
    private func point(_ e: NSEvent) -> CGPoint { let p = convert(e.locationInWindow, from: nil); return CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale) }
    private let captionBox = CGRect(x: 0, y: Face.size.height + 4, width: Face.size.width, height: 34)
    private func redraw(_ r: CGRect) { setNeedsDisplay(area(r).insetBy(dx: -2, dy: -2)) }
    private func redraw(_ z: Zone) { if case .level(let t) = z { meters[t].needsDisplay = true } else if let b = Face.box[z] { if case .dial = z { redraw(b.insetBy(dx: -22, dy: -20)); if z == .dial(.param(P.crush)) || z == .dial(.param(P.stutter)) { redraw(Face.broken) } } else { redraw(b.insetBy(dx: -4, dy: -5)) } } }
    override func layout() { super.layout(); braid.frame = area(Face.screen); for m in meters { m.frame = area(m.design) }; needsDisplay = true }

    // MARK: la musique

    private var sound: [Float] { store.project.sounds[track] }
    /// Les boutons règlent le second oscillateur d'un fondu quand c'est lui qu'on entend le plus.
    private var far: Bool { store.project.twins[track] != nil && sound[P.blend] >= 0.5 }
    private func far(_ p: Int, _ t: Int? = nil) -> Bool { let t = t ?? track; return P.voiced.contains(p) && store.project.twins[t] != nil && store.project.sounds[t][P.blend] >= 0.5 }
    private var facing: Int { far ? Int(store.project.twins[track]!.to[P.engine]) : engine(track) }
    private func engine(_ t: Int) -> Int { Int(store.project.sounds[t][P.engine]) }
    private var lane: Lane { store.project.patterns[pattern].lanes[track] }
    private var step: Step? { chosen.map { lane.steps[$0] } }
    private func editStep(_ i: Int, _ f: (inout Step) -> Void) { store.edit { f(&$0.patterns[pattern].lanes[track].steps[i]) } }
    var saying: String? { said?.0 }
    func tell(_ s: String) { said = (s, CACurrentMediaTime() + 4); redraw(captionBox) }

    /// La note que prendra un nouveau pas.
    private func freshNote(_ t: Int) -> Int {
        lastNote[t] ?? store.project.patterns[pattern].lanes[t].steps.first { $0.on }?.note ?? store.project.patterns.lazy.flatMap { $0.lanes[t].steps }.first { $0.on }?.note
            ?? [21: 31, 22: 54, 23: 76][engine(t)] ?? 48
    }
    func reset() { springing = false; if store.aiming { toggleAiming() }; loaded = nil; lastNote = lastNote.map { _ in nil }; chosen = nil; page = 0; braid.recall.fresh(); braid.melt.fresh(); braid.stage.fresh(); performing = false; performance = nil; if plan != nil { plan = nil; _ = tr_plan(0, 0, -1, 0) }; choosePattern(0, 0); if store.project.song.on { goPart(0) }; needsDisplay = true }

    /// Muette par sa touche, par un solo, ou par la partie du morceau qui joue.
    private func silent(_ t: Int) -> Bool {
        let i = Int(state.song), p = store.project.song.parts
        return store.silent(t) || (p.indices.contains(i) && p[i].mutes.contains(t))
    }

    // MARK: le morceau

    @objc func toggleSongPanel() { show(.song) }
    /// Change le morceau. `f` rend, pour chaque partie, la place qu'elle avait : celle qui joue continue, où qu'elle soit passée.
    private func editSong(_ n: String, _ f: (inout Song) -> [Int]?) {
        let s = tr_state(), was = store.project.song.on; var from: [Int]?
        store.change(n) { from = f(&$0.song); if $0.song.parts.isEmpty { $0.song.on = false } }
        if let from, !from.isEmpty {
            let top = from.count - 1
            func now(_ i: Int32) -> Int32 { Int32(from.firstIndex(of: Int(i)) ?? min(top, max(0, Int(i)))) }
            _ = tr_song_moved(now(max(0, s.song)), now(s.songFrom))
        }
        let on = store.project.song.on
        if was != on { chain = pattern...pattern; tell(on ? (state.playing ? "Le morceau part à la prochaine mesure" : "Espace joue le morceau") : "Le morceau est arrêté : les motifs se jouent comme avant") }
        redraw(.song); needsDisplay = true
    }
    private func goPart(_ i: Int) {
        guard store.project.song.parts.indices.contains(i), tr_song_go(Int32(i)) else { return }
        chain = store.project.song.parts[i].pattern...store.project.song.parts[i].pattern; needsDisplay = true
    }
    /// Joue le morceau du début à la fin et l'enregistre.
    @objc func recordSong() {
        if recorder.busy { return toggleTake() }
        let n = (store.project.songSteps + 15) / 16
        guard n > 0 else { return tell("Le morceau est vide : pose d'abord des parties") }
        guard n <= 999 else { return tell("Le morceau dépasse 999 mesures : trop long pour une seule prise") }
        if !store.project.song.on { editSong("Morceau") { $0.on = true; return nil } }
        takes.stop(); closing = false
        if tr_state().playing { _ = tr_play(false) }
        goPart(0)
        recorder.start(store.project.name.isEmpty ? "Morceau" : store.project.name, bars: n, halt: true, tracks: split ? stemNames : [])
        if recorder.busy { _ = tr_play(true); tell("Le morceau s'enregistre : \(n) mesure\(n > 1 ? "s" : "")") }
        redraw(.take)
    }

    // MARK: les variations

    @objc func toggleVaryPanel() { show(.vary) }
    /// La variation va dans le prochain motif vide, et l'original revient à sa place.
    private func layAside(_ v: Pattern, _ base: Pattern) -> Bool {
        let q = pattern
        guard let to = spare(store.project).first else { tell("Les seize motifs sont pris : vides-en un, clic droit sur sa touche"); return false }
        store.change("Poser la variation") { $0.patterns[to] = v; $0.patterns[q] = base }
        chosen = nil; needsDisplay = true
        tell("La variation est dans le motif \(to + 1), l'original est revenu dans le motif \(q + 1)")
        return true
    }

    /// Les motifs libres, à partir de celui qu'on voit : vides, et que le morceau ne joue pas.
    private func spare(_ p: Project) -> [Int] { let used = Set(p.song.parts.map(\.pattern)); return (1..<patternCount).map { (pattern + $0) % patternCount }.filter { p.patterns[$0].isFree && !used.contains($0) } }
    /// L'original, là où il est ; s'il n'est plus nulle part, il reprend sa place dans le motif affiché.
    private func home(_ base: Pattern, _ p: inout Project) -> Int {
        if p.patterns[pattern] == base { return pattern }
        if let i = p.patterns.firstIndex(of: base) { return i }
        p.patterns[pattern] = base; return pattern
    }
    /// Une version à la suite du morceau. Elle a son propre motif, pour que l'essai d'une autre carte ne la change pas.
    private func addToSong(_ v: Pattern, _ base: Pattern) {
        var p = store.project; let q = pattern, to: Int
        guard p.song.parts.count < Int(TR_SONG) else { return tell("Le morceau a déjà ses \(TR_SONG) parties") }
        if v == base { to = home(base, &p) }
        else if let i = p.patterns.indices.first(where: { p.patterns[$0] == v && ($0 != q || p.patterns.contains(base)) }) { to = i }
        else if let i = spare(p).first { to = i; p.patterns[i] = v; if p.patterns[q] == v { _ = home(base, &p) } }
        else { return tell("Les seize motifs sont pris : vides-en un, clic droit sur sa touche") }
        let turns = max(1, 64 / v.longest)
        p.song.parts.append(SongPart(pattern: to, turns: turns))
        store.change("Poser dans le morceau") { $0 = p }
        chosen = nil; redraw(.song); needsDisplay = true
        tell("Partie \(p.song.parts.count) du morceau : motif \(to + 1), ×\(turns)")
    }

    /// Ce que BÂTIR a posé : tant que le morceau est resté tel quel, le redemander le remplace.
    private struct Built { var parts: [SongPart], kept: Int, slots: [Int: Pattern] }
    private var built: [Built] = []
    var builds = Int.random(in: 0..<1000)
    @objc func buildSong() { build(braid.vary.cards[0], braid.vary.tracks) }
    private func build(_ base: Pattern, _ tracks: Set<Int>) {
        guard !base.isEmpty else { return tell("Le motif \(pattern + 1) est vide : il faut un motif pour bâtir un morceau") }
        var p = store.project
        if let b = built.last(where: { $0.parts == p.song.parts }) {
            p.song.parts.removeSubrange(b.kept...)
            let used = Set(p.song.parts.map(\.pattern))
            for (i, v) in b.slots where p.patterns[i] == v && v != base && !used.contains(i) { p.patterns[i] = i == pattern && !p.patterns.contains(base) ? base : Pattern() }
        }
        let kept = p.song.parts.count, a = home(base, &p), free = spare(p).filter { $0 != a }
        let (versions, parts) = Build.make(p, a, room: free.count, tracks: tracks, silent: Set((0..<trackCount).filter(store.silent)), seed: builds); builds += 1
        guard kept + parts.count <= Int(TR_SONG) else { return tell("Le morceau a déjà \(kept) parties : il n'y a plus la place d'en bâtir un à la suite") }
        let place = [a] + free.prefix(versions.count - 1)
        for (k, i) in place.enumerated() { p.patterns[i] = versions[k] }
        p.song.parts += parts.map { var x = $0; x.pattern = place[$0.pattern]; return x }
        p.song.on = true
        store.change("Bâtir le morceau") { $0 = p }
        built.append(Built(parts: p.song.parts, kept: kept, slots: Dictionary(uniqueKeysWithValues: place.dropFirst().map { ($0, p.patterns[$0]) })))
        braid.vary.adopt(versions.dropFirst(), base)
        if pattern != a { choosePattern(a, a) }
        chosen = nil; goPart(kept)
        let bars = (parts.indices.reduce(0) { $0 + p.steps(p.song.parts[kept + $1]) } + 15) / 16
        tell((kept > 0 ? "À la suite du morceau : " : "Morceau bâti : ") + "\(parts.count) parties, \(bars) mesures · " + (versions.count < 4 ? "peu de motifs libres, \(versions.count - 1) variation\(versions.count > 2 ? "s" : "")" : state.playing ? "il part à la mesure suivante" : "Espace le joue"))
        redraw(.song); needsDisplay = true
    }

    // MARK: les accords

    @objc func toggleChordPanel() { show(.chord) }
    /// Le moteur sait quel accord jouent les doigts : celui du pas choisi, s'il en a un.
    private var hand = (0, 0, 0)
    private func pushHand() {
        let w = step?.worn ?? (0, 0), now = (track, w.0, w.1); guard now != hand else { return }
        if hand.0 != now.0, hand.1 + hand.2 != 0 { _ = tr_hand(Int32(hand.0), 0, 0) }
        if tr_hand(Int32(now.0), Int32(now.1), Int32(now.2)) { hand = now }
    }
    private func chooseChord(_ i: Int) {
        chosen = chosen == i ? nil : i; page = i / 16; pushHand()
        if let s = step, s.on, !state.playing { taste(s.note, 0.5) }
        redraw(.chord); needsDisplay = true
    }
    private func followChord() {
        guard let i = chosen else { return }
        let t = track, q = pattern; store.change("Accord du pas") { $0.patterns[q].lanes[t].steps[i].chord = -1; $0.patterns[q].lanes[t].steps[i].spread = -1; $0.patterns[q].lanes[t].steps[i].strum = -1 }
        pushHand(); tell("Pas \(i + 1) : comme la piste"); redraw(.pad(t, i % 16))
    }
    /// Les pistes que PROPOSER a écrites, et ce qu'elles jouaient avant : d'un clic à l'autre, on repart du même rythme.
    private var proposed: [Int: (q: Int, from: Lane, out: Lane)] = [:], idea = Int.random(in: 0..<1_000_000)
    @objc func propose() {
        let t = track, q = pattern, panel = braid.chord
        guard Propose.can(store.project, t) else { return tell("Piste \(t + 1) : choisis un son qui joue des notes pour lui proposer des accords") }
        func source(_ k: Int) -> Lane { let l = store.project.patterns[q].lanes[k]; if let m = proposed[k], m.q == q, m.out == l { return m.from }; return l }
        func was(_ k: Int) -> Bool { proposed[k].map { $0.q == q && $0.out == store.project.patterns[q].lanes[k] } ?? false }
        var p = store.project, l = source(t), b: Int?
        if p.scale == Scale(), !was(t), let g = p.guessScale() { p.scale.root = g.root; p.scale.mode = g.mode }       // comme au premier accord d'un projet
        let from = l, old = lane
        if let i = chosen { l = old; l.steps[i] = Propose.one(p, t, old, at: i, mood: panel.mood, seed: idea); idea += 1; l.length = max(l.length, i + 1) } else {
            for _ in 0..<20 { l = Propose.make(p, t, from: from, mood: panel.mood, seed: idea); idea += 1; if l != old { break } }
        }
        if panel.bass { b = Propose.bass(p, q, besides: t) }
        let low = b.map(source), deep = b.map { Propose.follow(p, $0, from: low!, chords: l, of: t) }
        store.change("Suite d'accords") { $0.scale.root = p.scale.root; $0.scale.mode = p.scale.mode; $0.patterns[q].lanes[t] = l; if let b = b { $0.patterns[q].lanes[b] = deep! } }
        if chosen == nil { proposed[t] = (q, from, l) }
        if let b = b { proposed[b] = (q, low!, deep!) }
        pushHand()
        let tail = !panel.bass ? "" : b.map { " · basse : piste \($0 + 1)" } ?? " · aucune basse à faire suivre"
        if let i = chosen { tell("Pas \(i + 1) : " + Chord.name(l.steps[i].chord, chordOf(l.steps[i], t)) + tail); if !state.playing { taste(l.steps[i].note, 0.6) } } else { tell(Propose.spelled(store.project, t, l) + tail) }
        redraw(.chord); needsDisplay = true
    }
    private func endStrum() {
        store.end("Égrené"); pushHand()
        if let i = chosen, let s = step, s.strum >= 0 { tell("Pas \(i + 1) : " + (s.strum == 0 ? "plaqué" : "égrené, \(Int((Double(s.strum) * 0.8).rounded())) ms d'une note à l'autre")); if s.on, !state.playing { taste(s.note, 0.6) } }
    }
    private func setChord(_ p: Int, _ v: Float, track whole: Bool = false) {
        let t = track, q = pattern
        if !whole, p == P.strum, let i = chosen, !EngineInfo.drums.contains(Int(sound[P.engine])) {       // l'égrené de ce pas seul ; négatif : celui de la piste
            let n = v < 0 ? -1 : Int((min(1, v) * 100).rounded())
            if store.open { store.edit { $0.patterns[q].lanes[t].steps[i].strum = n } } else { store.change("Égrené du pas") { $0.patterns[q].lanes[t].steps[i].strum = n }; if n < 0 { tell("Pas \(i + 1) : l'égrené de la piste") } }
            pushHand(); redraw(.pad(t, i % 16)); return redraw(.chord)
        }
        if !whole, p != P.strum, let i = chosen, !EngineInfo.drums.contains(Int(sound[P.engine])) {
            let g = p == P.chord && v > 0 && store.project.scale == Scale() ? store.project.guessScale() : nil, base = Int(sound[P.chord])
            store.change("Accord du pas") {
                if p == P.chord { $0.patterns[q].lanes[t].steps[i].chord = Int(v) }
                else { if $0.patterns[q].lanes[t].steps[i].chord < 0 { $0.patterns[q].lanes[t].steps[i].chord = max(1, base) }; $0.patterns[q].lanes[t].steps[i].spread = Int(v) }
                if let g = g { $0.scale.root = g.root; $0.scale.mode = g.mode }
            }
            pushHand(); let s = lane.steps[i]
            tell("Pas \(i + 1) : " + Say.param(p, v, engine: 0) + (s.on ? "" : ", encore vide : clique un degré"))
            if s.on, !state.playing { taste(s.note, 0.5) }
            redraw(.pad(t, i % 16)); redraw(.chord); return redraw(Face.piano)
        }
        guard !EngineInfo.drums.contains(Int(sound[P.engine])) else { return tell("Piste \(t + 1) : une percussion ne joue pas d'accord") }
        if store.open { store.edit { $0.sounds[t][p] = v } } else {
            // au premier accord d'un projet sans gamme, ils se bâtissent dans celle de ses notes ; rien d'autre ne change
            let g = p == P.chord && v > 0 && store.project.scale == Scale() ? store.project.guessScale() : nil
            store.change("Accord") { $0.sounds[t][p] = v; if let g = g { $0.scale.root = g.root; $0.scale.mode = g.mode } }
            if let g = g { tell("\(Say.param(p, v, engine: 0)) en \(g.name), d'après tes notes") } else { tell(P.all[p].name + " : " + Say.param(p, v, engine: 0)) }
        }
        redraw(.chord); redraw(Face.piano)
    }
    private func guessChordScale() {
        guard let g = store.project.guessScale() else { return tell("Aucune note à écouter : pose d'abord une mélodie") }
        store.change("Gamme des accords") { $0.scale.root = g.root; $0.scale.mode = g.mode }
        tell("D'après tes pas : \(g.name)"); needsDisplay = true
    }
    /// Les touches qui sonnent avec celle-ci.
    private func chordKeys(_ n: Int) -> [Int] {
        let s = Chord.worn(sound, withUnsafeBytes(of: state.form) { Int($0.bindMemory(to: Int32.self)[track]) })
        guard s[P.chord] > 0 else { return [n] }
        let up = Int(sound[P.tune]), all = Chord.notes(s, store.project.scale, on: store.project.heard(track, n) + up)
        return [n] + all.dropFirst().map { $0 - up }
    }

    // MARK: les mouvements

    // MARK: rattraper, refondre

    @objc func toggleRecall() { braid.recall.fresh(); show(.recall) }
    /// Sans passer par l'écran : la dernière phrase, telle qu'elle se présente.
    @objc func recallNow() { if braid.open != .recall { braid.recall.fresh() }; recall(shown: braid.open == .recall) }
    private func recall(shown: Bool) {
        listenBack()
        let r = braid.recall
        guard let f = r.phrase else { return tell("Rien à rattraper : joue d'abord quelque chose") }
        let w = shown ? r.window : f.window, only = shown && !r.all ? track : nil, over = shown && r.over, q = pattern, here = f.inside(w.bar, w.bars).filter { only == nil || $0.track == only }
        guard !here.isEmpty else { return tell("Aucune note dans ces mesures") }
        settle(); store.change("Rattraper") { Recall.write(f, w.bar, w.bars, only: only, over: over, &$0, q) }
        let t = Set(here.map(\.track)).sorted(); if !t.contains(track) { track = t[0] }
        chosen = nil; page = 0; needsDisplay = true; braid.needsDisplay = true
        tell("Rattrapé : \(here.count) note\(here.count > 1 ? "s" : ""), \(w.bars) mesure\(w.bars > 1 ? "s" : ""), piste\(t.count > 1 ? "s" : "") \(t.map { "\($0 + 1)" }.joined(separator: ", ")) du motif \(q + 1)")
    }
    private func listenBack() {
        var w = tr_played(), any = false
        while tr_take_played(&w) { braid.recall.memory.absorb(w); any = true }
        if any, braid.open == .recall { braid.recall.fresh(); braid.needsDisplay = true }
    }
    @objc func toggleMelt() { if !braid.melt.busy { braid.melt.fresh() }; show(.melt) }
    private func melt(_ o: Melt.Order) {
        guard !braid.melt.busy else { return }
        let p = store.project; braid.melt.busy = true; braid.needsDisplay = true
        Melt.start(p, o) { [weak self] r in
            guard let self else { return }
            self.braid.melt.busy = false; self.braid.needsDisplay = true; self.needsDisplay = true
            do {
                let v = try r.get(), w = try Waves.keep(Melt.name(p, o), v, o.bars * 4), top = { (x: [Float]) in x.reduce(0) { max($0, abs($1)) } }
                let gain = top(w.data) / top(v); self.settle()
                self.store.change("Refondre") { x in Melt.lay(w, gain: gain, o, &x); x.waves[o.to] = w.id; x.labels[o.to] = Waves.title(w.id) }
                self.lastNote[o.to] = Int(TR_WAV_ROOT); self.braid.melt.fresh(); self.track = o.to; self.chosen = nil
                if self.braid.open == .melt { self.show(.wav) }
                self.tell("Fondu sur la piste \(o.to + 1) : \(o.bars) mesure\(o.bars > 1 ? "s" : "") · TRANCHES ou GRAIN pour le casser · ⌘Z pour revenir")
            } catch { self.tell("Rien n'a fondu : " + error.localizedDescription) }
        }
    }
    @objc func toggleGroove() { show(.groove) }

    // MARK: croiser, la scène, le groove d'un WAV

    @objc func toggleCross() { braid.cross.sync(); show(.cross) }
    /// Le départ reste sur la piste, et MACRO fait le chemin. Ce qu'il tournait sur les autres pistes ne change pas.
    private func crossToMacro() {
        let c = braid.cross, t = track; c.sync()
        guard let b = c.b else { return tell("Choisis d'abord l'autre son") }
        if store.aiming { toggleAiming() }; settle()
        let a = Cross.aims(c.a, b, level: sound[P.level], on: t); guard !a.isEmpty else { return tell("Ces deux sons sont les mêmes") }
        store.begin(); if !Cross.apart(c.a, b) { c.put(0) }
        store.edit { p in
            if p.macro.aims.keys.allSatisfy({ $0.t == t }) { p.macro = Macro(name: "CROISER", aims: [:], spring: p.macro.spring) } else { p.macro.aims = p.macro.aims.filter { $0.key.t != t }; p.macro.touch() }
            p.macro.aims.merge(a) { $1 }; p.global[G.macro] = 0
        }
        if Cross.apart(c.a, b) { c.put(0) }          // ses deux sons restent sur la piste, même arrivé au bout
        store.end("Croiser avec MACRO")
        tell("MACRO va de \(c.a.name.isEmpty ? "ce son" : c.a.name) à \(b.name) · son TRACÉ peut le faire tout seul"); needsDisplay = true; braid.needsDisplay = true
    }

    @objc func toggleScene() { braid.stage.fresh(); show(.scene) }
    /// Ce qui attend la mesure, et son numéro.
    private var plan: (pattern: Int?, mutes: Set<Int>, id: Int)?, planId = 0
    func launch(_ to: Int?, _ mutes: Set<Int>) {
        if to != nil, store.project.song.on, state.playing { editSong("Morceau") { $0.on = false; return nil } }
        store.push(); planId = planId % 32_000 + 1
        let bits = mutes.reduce(0) { $0 | 1 << $1 }
        guard tr_plan(255, Int32(bits), Int32(to ?? -1), Int32(planId)) else { return }
        if let q = to { chain = q...q }
        plan = (to == pattern ? nil : to ?? plan?.pattern, mutes, planId); needsDisplay = true; braid.needsDisplay = true
    }
    /// Le moteur l'a fait : le projet le note. Un geste en cours, MACRO par exemple, n'est pas interrompu.
    private func landed(_ s: tr_state_t) {
        guard let p = plan, Int(s.planned) == p.id else { return }
        plan = nil; needsDisplay = true; braid.needsDisplay = true
        guard Set((0..<trackCount).filter(store.silent)) != p.mutes || !store.solo.isEmpty else { return }
        func put(_ x: inout Project) { for t in 0..<trackCount { x.sounds[t][P.mute] = p.mutes.contains(t) ? 1 : 0 } }
        if store.open { store.edit(put) } else { store.change("Scène", put) }
        if !store.solo.isEmpty { store.solo = [] }
    }

    // MARK: LA SCÈNE ENREGISTRÉE

    private var performing = false, performance: Performance?
    func recordScene() {
        if performing {
            if performance == nil { performing = false; tell("Rien n'a été enregistré") } else { _ = tr_play(false); finishScene() }
            return braid.needsDisplay = true
        }
        if store.project.song.on { editSong("Morceau") { $0.on = false; return nil } }
        performing = true; performance = nil; braid.needsDisplay = true
        tell(state.playing ? "L'enregistrement part à la mesure suivante : joue" : "Prêt : l'enregistrement part avec la lecture")
    }
    /// Où en est la lecture, compté depuis PLAY : une mesure notée à chaque passage.
    private func perform(_ s: tr_state_t) {
        guard performing else { return }
        guard s.playing else { if performance != nil { finishScene() }; return }
        if store.project.song.on { performing = false; performance = nil; return tell("Le morceau a pris la main : la scène n'est plus enregistrée") }
        let c = tr_clock_now(), pos = c.start + s.pos
        if performance == nil { performance = Performance(first: state.playing ? Int(max(0, pos) / 16) + 1 : 0) }
        let n = performance!.count
        performance!.hear(pos: pos, start: c.start, pattern: Int(s.pattern), mutes: Set((0..<trackCount).filter(store.silent)))
        if performance!.count != n { braid.needsDisplay = true }
    }
    private func finishScene() {
        guard let p = performance else { return }
        performing = false; performance = nil; braid.needsDisplay = true
        let all = p.parts(store.project), top = Int(TR_SONG), parts = Array(all.prefix(top))
        guard !parts.isEmpty else { return tell("Trop court : pas une mesure n'a été enregistrée") }
        let had = !store.project.song.parts.isEmpty
        store.change("Scène en morceau") { x in
            x.song = Song(parts: parts, on: true, loop: false)
            for t in 0..<trackCount { x.sounds[t][P.mute] = 0 }          // les coupures sont maintenant dans les parties
        }
        if !store.solo.isEmpty { store.solo = [] }
        goPart(0); let n = (store.project.songSteps + 15) / 16
        if braid.open != .song { show(.song) }
        tell("\(n) mesure\(n > 1 ? "s" : "") en \(parts.count) partie\(parts.count > 1 ? "s" : "")" + (all.count > top ? " · plein : la suite n'a pas tenu" : "") + " · Espace : réécouter" + (had ? " · ⌘Z : ton ancien morceau" : ""))
        needsDisplay = true
    }

    /// Les boucles à écouter : celles des pistes, puis un fichier. Celles livrées avec Tresse sont droites.
    private func grooveMenu() -> NSMenu {
        let p = store.project, mine = p.sampled.compactMap { t in Waves.get(p.waves[t]).map { (t, $0) } }
        return menu(mine.map { t, w in Item("Piste \(t + 1) : \(Waves.title(w.id))") { [weak self] in self?.wearGroove(of: w, beats: Waves.beats(p.sounds[t], w)) } } + (mine.isEmpty ? [] : [.separator()]) + [Item("Choisir un fichier…") { [weak self] in
                guard let self else { return }
                let o = NSOpenPanel(); o.allowedContentTypes = [.audio]; o.message = "De quelle boucle prendre le groove ? Elle doit commencer sur un temps, et finir juste."; o.prompt = "Écouter"; self.releaseAll()
                guard o.runModal() == .OK, let u = o.url else { return }
                do { let w = try Waves.take(u).wave; self.wearGroove(of: w, beats: w.count) } catch { self.tell("Ce fichier ne se lit pas : " + error.localizedDescription) }
            }])
    }
    func wearGroove(of w: Wave, beats: Int) {
        guard let r = Listen.hear(w.data, beats: beats) else { return tell("\(Waves.title(w.id)) : pas assez de coups nets pour y lire un groove") }
        settle(); store.change("Groove d'un WAV") { Listen.wear(r, &$0) }
        tell("\(Waves.title(w.id)) : " + Listen.said(r, store.project)); redraw(.groove); braid.needsDisplay = true
    }
    @objc func toggleMovesPanel() { show(.moves) }
    /// Un bouton qu'une main tient : sa valeur d'avant, et jusqu'où son mouvement est écrit.
    private struct Grip { let t: Int, p: Int, before: Float; var q = -1, last = -1, wrote = false }
    private var grips: [Grip] = []
    private func grip(_ t: Int, _ p: Int) {
        if store.aiming { return take(Aim(t: t, p: p)) }
        guard P.moves.contains(p), !grips.contains(where: { $0.t == t && $0.p == p }) else { return }
        grips.append(Grip(t: t, p: p, before: store.project.sounds[t][p])); _ = tr_touch(Int32(t), Int32(p), true)
    }
    /// En enregistrant, un bouton tenu écrit sa valeur au fil des pas, qu'il bouge ou non.
    private func writeMoves(_ s: tr_state_t) {
        guard s.rec, s.playing else { return }
        let q = Int(s.pattern), at = Int(s.pos.rounded())
        if var r = ride {
            let v = store.project.global[G.macro]
            if !r.wrote { tell("MACRO : son tracé s'écrit dans le motif \(q + 1)") }
            if r.q != q || at < r.last { r.last = at - 1 }
            var m = store.project.patterns[q].ride ?? Motion(length: braid.macro.bars * 16)
            for j in min(at, max(r.last + 1, at - stepCount + 1))...at { m.points[j % m.length] = v }
            if m != store.project.patterns[q].ride { store.edit { $0.patterns[q].ride = m } }
            r.q = q; r.last = at; r.wrote = true; ride = r
        }
        for i in grips.indices {
            let (t, p) = (grips[i].t, grips[i].p), v = store.project.sounds[t][p]
            if !grips[i].wrote { braid.moves.param = p; tell("\(P.all[p].name) : son mouvement s'écrit dans le motif \(q + 1)") }
            if grips[i].q != q || at < grips[i].last { grips[i].last = at - 1 }
            let from = min(at, max(grips[i].last + 1, at - stepCount + 1)), fresh = braid.moves.fresh
            var l = store.project.patterns[q].lanes[t]
            l.move(p, length: fresh) { m in for j in from...at { m.points[j % m.length] = v } }
            if l != store.project.patterns[q].lanes[t] { store.edit { $0.patterns[q].lanes[t] = l } }
            grips[i].q = q; grips[i].last = at; grips[i].wrote = true
        }
    }
    /// La main lâche : le bouton revient où il était si son mouvement s'est écrit, et le motif le reprend.
    private func letGoOfKnobs() {
        if let r = ride {
            if r.wrote { store.edit { $0.global[G.macro] = $0.macro.spring ? 0 : r.before } }
            ride = nil; _ = tr_macro_touch(store.aiming); redraw(.dial(.global(G.macro)))
        }
        for (a, before) in taken {
            let v = a.read(store.project)
            if v != before { store.edit { a.write(before, &$0); $0.macro.aims[a] = v; $0.macro.touch() }; tell("\(a.name)\(a.t < trackCount ? ", piste \(a.t + 1)" : "") : MACRO l'amènera à \(a.say(v, engine: a.t < trackCount ? engine(a.t) : 0))") }
            if a.t < trackCount { _ = tr_touch(Int32(a.t), Int32(a.p), false) }
        }
        if !taken.isEmpty { taken = []; needsDisplay = true; braid.needsDisplay = true }
        guard !grips.isEmpty else { return }
        for g in grips {
            if g.wrote { store.edit { $0.sounds[g.t][g.p] = g.before } }
            _ = tr_touch(Int32(g.t), Int32(g.p), false); redraw(.dial(.param(g.p))); if g.p == P.level { redraw(.level(g.t)) }
        }
        grips = []; redraw(.moves)
    }
    /// Ce qu'un bouton montre : la valeur que le motif lui donne en ce moment, ou la sienne.
    private func shown(_ d: Dial) -> Float {
        let v = own(d), a: Aim
        if case .param(let p) = d, far(p) { return v }
        switch d { case .param(let p) where !(p < 4 && step != nil): a = Aim(t: track, p: p); case .global(let g): a = Aim(t: Aim.general, p: g); default: return v }
        return pulled(a, v)
    }
    /// Une valeur, là où MACRO l'amène en ce moment.
    private func pulled(_ a: Aim, _ v: Float) -> Float { guard let to = store.project.macro.aims[a] else { return v }; return v + (to - v) * macroNow }
    /// La valeur d'un bouton sans MACRO.
    private func own(_ d: Dial) -> Float {
        if d == .global(G.macro) { return macroNow }
        guard case .param(let p) = d, state.playing, !(p < 4 && step != nil), !grips.contains(where: { $0.t == track && $0.p == p }), !far(p), let m = lane.motion[p] else { return value(d) }
        return m.at(state.pos, sound[p])
    }

    // MARK: MACRO

    @objc func toggleMacroPanel() { show(.macro) }
    /// Ce que vaut MACRO en ce moment : la main, ou la ligne du motif.
    var macroNow: Float {
        if store.aiming { return 0 }
        let v = store.project.global[G.macro]
        guard ride == nil, state.playing, let r = store.project.patterns[pattern].ride else { return v }
        return r.at(state.pos, v)
    }
    private struct Ride { var before: Float, q = -1, last = -1, wrote = false }
    private var ride: Ride?, taken: [(Aim, Float)] = [], springing = false, lastMacro: Float = 0
    /// Un bouton qu'on tourne en visant : sa place d'avant.
    private func take(_ a: Aim) {
        guard !taken.contains(where: { $0.0 == a }) else { return }
        taken.append((a, a.read(store.project))); if a.t < trackCount { _ = tr_touch(Int32(a.t), Int32(a.p), true) }
    }
    @objc func toggleAiming() {
        settle(); store.end("MACRO"); letGoOfKnobs()
        let on = !store.aiming
        store.aiming = on; _ = tr_macro_touch(on)
        if on { chosen = nil; if braid.open != .macro { show(.macro) }; tell("VISER : tourne un bouton jusqu'où MACRO doit l'amener · il reviendra à sa place") } else {
            let n = store.project.macro.aims.count; tell(n == 0 ? "MACRO ne vise aucun bouton" : "MACRO tourne \(n) bouton\(n > 1 ? "s" : "") : essaie-le")
        }
        needsDisplay = true; braid.needsDisplay = true
    }
    func loadMacro(_ r: Recipe) {
        if store.aiming { toggleAiming() }; settle()
        let a = r.aims(store.project)
        store.change("Macro") { $0.macro = Macro(name: r.name, aims: a, spring: $0.macro.spring); $0.global[G.macro] = 0 }
        tell("\(r.name) : tourne le gros bouton · \(r.hint)"); needsDisplay = true; braid.needsDisplay = true
    }
    /// Une macro à toi : telle que gardée, REVIENT compris.
    func loadMacro(_ m: Macro) {
        if store.aiming { toggleAiming() }; settle()
        store.change("Macro") { $0.macro = m; $0.global[G.macro] = 0 }
        tell("\(m.name) : tourne le gros bouton"); needsDisplay = true; braid.needsDisplay = true
    }
    /// Lâché, MACRO peut revenir tout seul : il retombe en un tiers de seconde, et le geste finit avec lui.
    private func fall() {
        guard springing else { return }
        let v = store.project.global[G.macro] * 0.8
        set(.global(G.macro), v < 0.01 ? 0 : v)
        if v < 0.01 { springing = false; store.end("MACRO") }
    }
    /// Un autre geste commence : MACRO finit de retomber tout de suite.
    private func settle() { if springing { springing = false; store.edit { $0.global[G.macro] = 0 }; store.end("MACRO") } }

    @objc func wipeMoves() {
        guard !lane.motion.isEmpty else { return tell("La piste \(track + 1) n'a pas de mouvement dans ce motif") }
        editLane("Effacer les mouvements") { $0.motion = [:] }
    }
    private func moveMenu(_ p: Int) -> NSMenu {
        menu([Item("Voir le mouvement") { [weak self] in guard let s = self else { return }; s.braid.moves.param = p; if s.braid.open != .moves { s.show(.moves) } },
              Item("Effacer le mouvement de \(P.all[p].name)") { [weak self] in self?.editLane("Effacer le mouvement") { $0.motion[p] = nil } }])
    }

    // MARK: les LFO

    @objc func toggleLfoPanel() { show(.lfo) }
    private func setLfo(_ p: Int, _ v: Float) {
        store.begin(); set(.param(p), v); store.end(P.all[p].name)
        let n = P.lfos.firstIndex { $0.rate == p || $0.dest == p || $0.shape == p } ?? 0
        if sound[P.lfos[n].amt] == 0 { tell("Le LFO \(n + 1) a sa FORCE à zéro : monte-la pour l'entendre") }
        redraw(.lfo)
    }

    // MARK: la gamme

    @objc func toggleScalePanel() { show(.scale) }
    private func editScale(_ n: String, _ f: (inout Scale) -> Void) {
        store.change(n) { f(&$0.scale) }
        let s = store.project.scale
        tell(s.on ? "Gamme : \(s.name)" : "Gamme arrêtée : chaque piste rejoue ses notes telles quelles")
        needsDisplay = true; braid.needsDisplay = true
    }
    private func guessScale() {
        guard let g = store.project.guessScale() else { return tell("Aucune note à écouter : pose d'abord une mélodie") }
        editScale("Gamme d'après les pas") { $0 = g }
        tell("D'après tes pas : \(g.name)")
    }

    // MARK: le contrôleur MIDI

    var currentTrack: Int { track }
    func hushCaption() { said = nil; redraw(captionBox) }
    @objc func toggleLearning() {
        releaseAll(); said = nil
        remote.learning.toggle()
    }
    private func dial(_ l: Link) -> Dial? { switch l.zone { case .dial(let d): return d; case .tempo: return .global(G.tempo); default: return nil } }
    private func name(_ l: Link) -> String {
        let whose = l.track.map { ", piste \($0 + 1)" } ?? ""
        switch l.zone {
        case .dial(let d): return spec(d).name + whose
        case .tempo: return "TEMPO"
        case .play: return "LECTURE"
        case .rec: return "REC"
        case .take: return "PRISE"
        case .arp: return "ARP" + whose
        case .scale: return "GAMME"
        case .level(let t): return "NIVEAU, piste \(t + 1)"
        case .mute(let t): return "MUET, piste \(t + 1)"
        case .solo(let t): return "SOLO, piste \(t + 1)"
        case .track(let t): return "PISTE \(t + 1)"
        case .pattern(let p): return "MOTIF \(p + 1)"
        case .hold(let i): return Self.holdNames[i]
        default: return ""
        }
    }
    private func reading(_ l: Link) -> (Knob, Float) {
        if case .level(let t) = l.zone { return (P.all[P.level], store.project.sounds[t][P.level]) }
        guard let d = dial(l) else { return (P.all[0], 0) }
        if case .param(let p) = d, let t = l.track, t != track { return (spec(d), far(p, t) ? store.project.twins[t]!.to[p] : store.project.sounds[t][p]) }
        return (spec(d), value(d))
    }
    /// Un bouton du contrôleur a tourné. Tant qu'il tourne, c'est un seul geste à annuler.
    private func turned(_ l: Link, _ v: Float) {
        settle()
        if l.zone == .tempo, state.sync == 1 || state.sync == 2 { return tell("Le tempo vient de l'horloge MIDI reçue") }
        store.begin()
        if case .level(let t) = l.zone { turnParam(t, P.level, v) }
        else if case .dial(.param(let p)) = l.zone, let t = l.track, t != track { turnParam(t, p, v) }
        else if let d = dial(l) { set(d, v); tell("\(name(l)) \(say(d))") }
        endSoon(name(l))
    }
    /// Un réglage d'une piste précise, choisie ou non.
    func turnParam(_ t: Int, _ p: Int, _ v: Float) {
        let v = P.all[p].clamp(v)
        if store.aiming, !P.moves.contains(p) { return tell("\(P.all[p].name) ne se vise pas") }
        tell("\(P.all[p].name), piste \(t + 1) : \(Say.param(p, v, engine: far(p, t) ? Int(store.project.twins[t]!.to[P.engine]) : engine(t)))")
        if far(p, t) { if !store.aiming { store.edit { $0.twins[t]!.to[p] = v }; if t == track { redraw(.dial(.param(p))) } }; return }
        guard v != store.project.sounds[t][p] else { return }
        grip(t, p); store.edit { $0.sounds[t][p] = v }
        if p == P.level { redraw(.level(t)) }
        if t == track { redraw(.dial(.param(p))) }
    }
    private func endSoon(_ n: String) {
        wheelEnd?.cancel()
        let w = DispatchWorkItem { [weak self] in if self?.grabbed == nil { self?.store.end(n) } }
        wheelEnd = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }
    /// Une touche du contrôleur. Une touche à bascule dit l'état voulu ; les autres changent celui qui est là.
    private func pressed(_ l: Link, _ on: Bool) {
        if case .hold(let i) = l.zone { return on ? hold(i, "cc\(l.key)", stick: false) : letGo("cc\(l.key)") }
        let s = tr_state(), sounds = store.project.sounds, t = l.track ?? track
        func go(_ now: Bool) -> Bool { l.other ? now != on : on }
        switch l.zone {
        case .play: if go(s.playing) { state = s; togglePlay() }
        case .rec: if go(s.rec) { state = s; toggleRec() }
        case .take: if on { toggleTake() }
        case .arp: if go(store.project.arps[t].on) { toggleArp(t) }
        case .scale: if go(store.project.scale.on) { editScale("Gamme") { $0.on.toggle() } }
        case .mute(let k): if go(sounds[k][P.mute] > 0.5) { mute(k); tell(name(l) + (store.project.sounds[k][P.mute] > 0.5 ? " : oui" : " : non")) }
        case .solo(let k): if go(store.solo.contains(k)) { store.solo.formSymmetricDifference([k]); needsDisplay = true }
        case .dial(.param(P.hold)): if go(sounds[t][P.hold] > 0.5) { store.change("TENUE") { $0.sounds[t][P.hold] = $0.sounds[t][P.hold] > 0.5 ? 0 : 1 }; redraw(.dial(.param(P.hold))) }
        case .track(let k): if on { track = k }
        case .pattern(let p): if on { pick(p, chain: false) }
        default: break
        }
    }
    private func mute(_ t: Int) { store.change("Muet") { $0.sounds[t][P.mute] = $0.sounds[t][P.mute] > 0.5 ? 0 : 1 }
        // des coupures attendent la mesure : celle-ci ne doit pas être défaite
        if let p = plan { launch(nil, store.project.sounds[t][P.mute] > 0.5 ? p.mutes.union([t]) : p.mutes.subtracting([t])) }
        needsDisplay = true
    }
    private func pick(_ p: Int, chain far: Bool) {
        if store.project.song.on, state.playing { editSong("Morceau") { $0.on = false; return nil } }     // la main reprend le dessus
        if far { let a = Int(state.queued) >= 0 ? Int(state.queued) : pattern; choosePattern(min(a, p), max(a, p)) } else { choosePattern(p, p) }
    }
    /// Clic droit sur un réglage, pendant qu'on relie.
    private func linkMenu(_ z: Zone) -> NSMenu? {
        guard let l = remote.link(z) else { return nil }
        func option(_ t: String, _ on: Bool, _ f: @escaping (inout Link) -> Void) -> NSMenuItem { let i = Item(t) { [weak self] in self?.remote.change(z, f) }; i.state = on ? .on : .off; return i }
        var all: [NSMenuItem] = [Item("CC \(l.cc), canal \(l.channel + 1)", false) {}]
        var owned = z == .arp; if case .dial(.param) = z { owned = true }
        if owned {
            let t = l.track ?? track
            all += [.separator(), option("Suit la piste choisie", l.track == nil) { $0.track = nil }, option("Toujours la piste \(t + 1)", l.track != nil) { $0.track = t }]
        }
        if Remote.isKnob(z) { all += [.separator(), option("Bouton sans fin (envoie des crans)", l.other) { $0.other.toggle() }] }
        else if Remote.isLatch(z) { all += [.separator(), option("La touche du contrôleur fait la bascule", l.other) { $0.other.toggle() }] }
        return menu(all + [.separator(), Item("Oublier cette liaison") { [weak self] in self?.remote.forget(z) }])
    }
    /// Pendant qu'on relie : le numéro de chaque liaison, et le réglage qui attend.
    private func drawLink(_ z: Zone, _ r: CGRect) {
        let l = remote.link(z), waits = remote.target == z
        if waits { Ink.orange.setStroke(); let o = Ink.round(r.insetBy(dx: -3, dy: -3), 8); o.lineWidth = 3; o.stroke() }
        guard l != nil || waits else { Ink.c(0xF97316, 0.75).setStroke(); let o = Ink.round(r.insetBy(dx: -1, dy: -1), 7); o.lineWidth = 1; o.setLineDash([2, 3], count: 2, phase: 0); o.stroke(); return }
        let t = Ink.text(waits ? "?" : l!.tag + (l!.track.map { " P\($0 + 1)" } ?? ""), 9, waits ? Ink.black : Ink.orange, bold: true), w = max(18, t.size().width + 8)
        var named = false                                       // une touche qui porte un nom garde son nom lisible
        switch z { case .hold, .track, .pattern, .take, .arp, .scale, .tempo: named = true; default: break }
        let b = CGRect(x: named ? r.maxX - w + 3 : r.midX - w / 2, y: named ? r.minY - 4 : r.midY - 7, width: w, height: 14)
        (waits ? Ink.orange : Ink.black).setFill(); Ink.round(b, 4).fill()
        Ink.orange.setStroke(); let o = Ink.round(b, 4); o.lineWidth = 1; o.stroke()
        Ink.center(t, b.midX, b.midY)
    }

    private func choosePattern(_ p: Int, _ last: Int) {
        guard tr_pattern(Int32(p), Int32(last)) else { return }
        chain = p...max(p, last)
        needsDisplay = true
    }

    private var lastBlend: Float = -1
    func tick() {
        onTick?()
        store.push(); pushHand()
        listenBack()
        var w = tr_written()
        while tr_take_written(&w) { store.absorb(w); redraw(.pad(Int(w.track), Int(w.step) % 16)); if w.arp != 0, braid.open == .arp { braid.needsDisplay = true } }
        let s = tr_state(), now = CACurrentMediaTime()
        landed(s); perform(s); store.follow(s); fall(); braid.wav.intake.tick(); if braid.open != .wav, braid.wav.intake.phase == .open { braid.wav.intake.close() }
        if !store.open { letGoOfKnobs() } else { writeMoves(s) }
        if s.tempo != state.tempo || s.sync != state.sync { redraw(.tempo) }
        if Int(s.pattern) != pattern { pattern = Int(s.pattern); chosen = nil; needsDisplay = true }
        let steps = positions(s), old = positions(state)
        if follow, s.playing, chosen == nil, grabbed == nil, steps[track] / 16 != page { page = steps[track] / 16; needsDisplay = true }
        if s.playing != state.playing { needsDisplay = true }
        if s.playing { for t in 0..<trackCount where steps[t] != old[t] { redraw(.pad(t, old[t] % 16)); redraw(.pad(t, steps[t] % 16)) } }
        if s.rec != state.rec { redraw(.rec) }
        if s.song != state.song { needsDisplay = true }
        if s.queued != state.queued || (s.queued >= 0 && frameCount % 15 == 0) { for i in 0..<patternCount { redraw(.pattern(i)) } }
        if heard(s) != heard(state) { redraw(Face.piano) }
        state = s
        if let t = said, t.1 < now { said = nil; redraw(captionBox) }
        frameCount += 1
        guard frameCount % 2 == 0 else { return }
        var p = [Float](repeating: 0, count: 10)
        tr_peaks(&p)
        for i in 0..<10 {                               // montée immédiate, retombée douce, de -48 à 0 dB
            let db = p[i] > 0 ? 20 * log10(CGFloat(p[i])) : -99, v = max(0, min(1, (db + 48) / 48), levels[i] - 0.035)
            if v != levels[i] { levels[i] = v; meters[min(i, 8)].needsDisplay = true }
        }
        if s.playing { for p in lane.motion.keys { redraw(.dial(.param(p))) } }
        if braid.open == .cross, store.project.twins[track] != nil, case let v = shown(.param(P.blend)), v != lastBlend { lastBlend = v; braid.needsDisplay = true }
        if macroNow != lastMacro {                      // les boutons qu'il tourne se voient tourner
            lastMacro = macroNow; redraw(.dial(.global(G.macro))); redraw(.macro)
            for a in store.project.macro.aims.keys { if a.t == Aim.general { redraw(.dial(.global(a.p))) } else { if a.t == track { redraw(.dial(.param(a.p))) }; if a.p == P.level { redraw(.level(a.t)) } } }
        }
        if recorder.busy || taking { taking = recorder.busy; redraw(.take) }
        braid.scene = .init(lanes: store.project.patterns[pattern].lanes, engines: (0..<trackCount).map(engine), silent: (0..<trackCount).map(silent), track: track, page: page,
                            pattern: pattern, state: s, name: store.project.name, values: (0..<3).map { value(.param($0)) }, sound: soundName(track), preset: store.project.labels[track], motif: motifName)
        braid.refresh()
    }
    /// La note que l'arpège joue sur la piste choisie, ou -1.
    private func heard(_ s: tr_state_t) -> Int { withUnsafeBytes(of: s.note) { Int($0.bindMemory(to: Int32.self)[track]) } }
    private var taking = false, meters: [Meter] = []
    private func positions(_ s: tr_state_t) -> [Int] { withUnsafeBytes(of: s.step) { $0.bindMemory(to: Int32.self).map(Int.init) } }

    // MARK: les boutons

    static let stepNames = ["FORCE", "DURÉE", "CHANCE", "COUPS", "LIÉ"]
    private static let stepHints = ["la force du pas", "sa durée, en pas", "sa chance de sonner à chaque tour", "les répétitions dans le pas", "glisse depuis la note d'avant, sans nouvelle attaque"]
    private func spec(_ d: Dial) -> Knob {
        switch d {
        case .param(let p): return P.all[p]
        case .global(let g): return G.all[g]
        case .step(let i):
            let r: (Float, Float, Float) = [(1, 127, 100), (1, 128, 4), (0, 100, 100), (1, 4, 1), (0, 1, 0)][i]
            return Knob(i, "", Self.stepNames[i], r.0, r.1, r.2, steps: Int(r.1 - r.0) + 1, Self.stepHints[i])
        }
    }
    private func locked(_ d: Dial) -> Bool { if case .param(let p) = d, p < 4, let s = step { return s.lock[p] >= 0 }; return false }
    private func value(_ d: Dial) -> Float {
        switch d {
        case .param(let p): if p < 4, let s = step, s.lock[p] >= 0 { return s.lock[p] }; return far(p) ? store.project.twins[track]!.to[p] : sound[p]
        case .global(let g): return store.project.global[g]
        case .step(let i):
            guard let s = step else { return spec(d).start }
            return [Float(s.vel), Float(s.len), Float(s.prob), Float(s.ratchet), s.slide ? 1 : 0][i]
        }
    }
    private func set(_ d: Dial, _ v: Float) {
        let v = spec(d).clamp(v)
        guard v != value(d) else { return }
        if store.aiming {                               // on vise : seuls comptent les boutons que MACRO sait tourner
            switch d {
            case .param(let p) where !P.moves.contains(p): return tell("\(spec(d).name) ne se vise pas")
            case .global(G.macro): toggleAiming(); store.begin()
            case .global(let g): if !Aim.globals.contains(g) { return tell("\(spec(d).name) ne se vise pas") }; take(Aim(t: Aim.general, p: g))
            default: break
            }
        }
        if d == .global(G.macro), ride == nil { ride = Ride(before: value(d)); _ = tr_macro_touch(true) }
        switch d {
        case .param(let p):
            if p < 4, let i = chosen { editStep(i) { $0.lock[p] = v }; break }
            let t = track
            if far(p) {
                if store.aiming { return tell("\(spec(d).name) : MACRO ne vise que le premier son d'un fondu") }
                store.edit { $0.twins[t]!.to[p] = v }; break
            }
            grip(t, p); store.edit { $0.sounds[t][p] = v }
            if p == P.level { redraw(.level(t)) }
        case .global(let g): store.edit { $0.global[g] = v }
        case .step(let k):
            guard let i = chosen else { return }
            editStep(i) { s in
                switch k { case 0: s.vel = Int(v); case 1: s.len = Int(v); case 2: s.prob = Int(v); case 3: s.ratchet = Int(v); default: s.slide = v > 0.5 }
            }
        }
        redraw(.dial(d)); redraw(captionBox)
        if d == .param(P.lfoAmt) || d == .param(P.lfo2Amt) { redraw(.lfo) }
        if d == .global(G.tempo) { redraw(.tempo) }
        if let i = chosen { redraw(.pad(track, i % 16)) }
    }
    private func say(_ d: Dial, _ at: Float? = nil) -> String {
        let v = at ?? value(d)
        switch d {
        case .param(P.morph) where facing == Speech.engine: return Speech.word(value(.param(P.harm)), v)
        case .param(P.harm) where facing == Waves.engine && value(.param(P.grain)) > 0.5: return Say.percent(v)
        case .param(P.timbre) where facing == Waves.engine && value(.param(P.grain)) > 0.5: return "\(Waves.grain(v)) MS"
        case .param(P.morph) where facing == Waves.engine: let n = Waves.cuts(far ? store.project.twins[track]!.to : sound, lock: value(.param(P.harm))); return n > 1 ? "TRANCHE \(Waves.slice(v, of: n) + 1)" : Say.percent(v)
        case .param(let p): return Say.param(p, v, engine: facing)
        case .global(let g): return Say.global(g, v)
        case .step(let i):
            guard step != nil else { return "—" }
            return i == 1 ? String(format: v.truncatingRemainder(dividingBy: 8) == 0 ? "%.0f" : "%.2f", v / 8) : i == 2 ? "\(Int(v)) %" : i == 4 ? (v > 0.5 ? "OUI" : "NON") : "\(Int(v))"
        }
    }
    /// Une course entière demande 160 points, dix fois plus fin avec Majuscule.
    private func turn(_ d: Dial, from: Float, by px: CGFloat, fine: Bool) {
        let k = spec(d), curve: CGFloat = d == .step(1) ? 0.35 : 1
        set(d, from + Float(px / 160 * (fine ? 0.1 : 1) * curve) * (k.high - k.low))
    }

    // MARK: les sons

    func track(_ t: Int) { track = t }
    /// Le preset de la piste, avec une étoile s'il a été retouché.
    func soundName(_ t: Int) -> String {
        let n = store.project.labels[t]
        guard !n.isEmpty else { return "SON LIBRE" }; if n.contains(" × ") { return n }
        return Presets.all.contains { $0.presets.contains { $0.name == n && $0.same(as: store.project.sounds[t]) && ($0.wave.isEmpty || $0.wave == store.project.waves[t]) && $0.twin == store.project.twins[t] } } ? n : n + " *"
    }
    @objc func toggleSounds() { show(.sounds) }
    @objc func toggleMotifs() {
        show(.motifs)
    }
    private func show(_ c: BraidView.Catalog) {
        braid.open = braid.open == c ? nil : c
        if braid.open == .wav { braid.wav.refresh() } else if !braid.wav.intake.busy { braid.wav.intake.close() }      // l'écran fermé, l'entrée aussi
        if store.aiming, braid.open != .macro { toggleAiming() }         // l'écran fermé, on ne vise plus
        showPlace()
        redraw(.sounds); redraw(.motifs); redraw(.shelf); redraw(.split); redraw(.arp)
        redraw(.song); redraw(.scale); redraw(.lfo); redraw(.vary); redraw(.moves); redraw(.groove); redraw(.chord); redraw(.macro); redraw(.wav); redraw(.recall); redraw(.melt); redraw(.cross); redraw(.scene)
        if braid.open == .takes { takes.reload(except: recorder.writing) }
    }
    /// Ouvre le catalogue là où la piste a son son ; sinon à la famille qui ressemble à son moteur.
    private func showPlace() {
        guard braid.open == .sounds else { return }
        if let (f, i) = place(track) { braid.family = f; braid.reveal(i) } else { braid.family = guess }
    }
    private var guess: Int { [21: 0, 22: 1, 23: 2, 20: 3, 18: 3, 0: 4, 2: 4, 14: 7, 6: 8, 15: 9, 16: 10, 17: 10, Waves.engine: Presets.families.count - 1][engine(track)] ?? 5 }
    /// Où se trouve le son d'une piste dans le catalogue.
    private func place(_ t: Int) -> (Int, Int)? {
        let n = store.project.labels[t], e = store.project.sounds[t][P.engine]
        for (f, x) in Presets.all.enumerated() { if let i = x.presets.firstIndex(where: { $0.name == n && $0.sound[P.engine] == e }) { return (f, i) } }
        return nil
    }
    private func loadSound(_ p: Preset) {
        let t = track, empty = !store.project.patterns.contains { !$0.lanes[t].isEmpty }
        store.change("Son") { $0.put(p, on: t) }
        if empty { lastNote[t] = p.root }
        needsDisplay = true
        // en lecture, le motif le fait déjà entendre
        if !state.playing || lane.isEmpty { taste(empty ? p.root : freshNote(t), 0.35) }
    }
    func nextSound(_ d: Int) {
        let all = Presets.all, (f, i) = place(track) ?? (braid.open == .sounds ? braid.family : guess, d > 0 ? -1 : 0), n = all[f].presets.count
        guard n > 0 else { return }
        let k = (i + d + n) % n
        if braid.open == .sounds { if braid.family != f { braid.family = f }; braid.reveal(k) }
        loadSound(all[f].presets[k])
    }
    /// Suivant, précédent : dans le catalogue ouvert, celui des sons par défaut.
    func next(_ d: Int) { if braid.open == .chord { let n = Chord.kinds.count; setChord(P.chord, Float((Int(Chord.worn(sound, step)[P.chord]) + d + n) % n)); braid.needsDisplay = true } else if braid.open == .vary { braid.vary.step(d) } else if braid.open == .scale { let n = Scale.modes.count; editScale("Mode") { $0.mode = ($0.mode + d + n) % n } } else if braid.open == .song { let n = store.project.song.parts.count; if n > 0 { goPart((Int(tr_state().songFrom) + d + n) % n) } } else if braid.open == .takes { nextTake(d) } else if braid.open == .arp { braid.arp.next(d); braid.needsDisplay = true } else if braid.open == .motifs { nextMotif(d) } else { nextSound(d) } }

    // MARK: les motifs

    /// Le dernier motif chargé, et ce qu'il a écrit : le catalogue le montre tant qu'il n'est pas retouché.
    private var loaded: (family: Int, name: String, pattern: Int, track: Int?, lanes: [Lane])?
    private var motifName: String {
        guard braid.open == .motifs, let l = loaded, l.pattern == pattern, l.family < Motifs.all.count else { return "" }
        let now = store.project.patterns[pattern].lanes
        return (l.track.map { $0 == track && [now[$0]] == l.lanes } ?? (now == l.lanes)) ? Motifs.all[l.family].name + l.name : ""
    }
    /// La note où frappe une piste : celle qu'elle joue déjà, sinon celle de son preset, sinon celle de son moteur.
    private func home(_ t: Int) -> Int {
        let played = Set(store.project.patterns[pattern].lanes[t].steps.filter(\.on).map(\.note))
        if played.count == 1 { return played.first! }
        if let (f, i) = place(t), f < Presets.families.count { return Presets.families[f].presets[i].root }
        return [21: 31, 22: 54, 23: 76][engine(t)] ?? played.min() ?? lastNote[t] ?? 60
    }
    func loadMotif(_ m: Motif) {
        let kit = braid.withKit ? m.kit : nil, q = pattern, t = track
        let roots = (0..<trackCount).map { i in m.whole ? kit?[i].root ?? home(i) : i == t ? kit?[0].root ?? home(i) : 0 }
        store.change("Motif") { p in
            if let k = kit, !m.whole { p.put(k[0], on: t); if let a = m.arps { p.arps[t] = a[0] } }
            else if let k = kit {
                for i in 0..<trackCount { p.put(k[i], on: i, mixed: true) }
                if let a = m.arps { p.arps = a }; if let s = m.scale { p.scale = s }; if let t = m.tone, !p.scale.on { p.scale.root = t.root; p.scale.mode = t.mode }
                if tr_link_peers() == 0 { p.global[G.tempo] = G.all[G.tempo].clamp(m.tempo) }; p.global[G.swing] = G.all[G.swing].clamp(m.swing)
            }
            if kit != nil, m.whole { if let a = m.macro { p.macro = a }; p.global[G.macro] = 0 }
            if m.whole { p.patterns[q].ride = kit == nil ? nil : m.ride }
            func lane(_ x: Part?, _ i: Int) -> Lane { x?.fitted(engine: Int(p.sounds[i][P.engine]), root: roots[i]) ?? Lane() }
            if m.whole { for i in 0..<trackCount {
                p.patterns[q].lanes[i] = lane(m.parts[i], i)
                // sur d'autres sons que les siens, seuls gardent un sens le filtre, la casse, la place et les envois
                if kit == nil, m.tone != nil { p.patterns[q].lanes[i].motion = p.patterns[q].lanes[i].motion.filter { [P.filter, P.pan, P.delay, P.reverb, P.crush, P.stutter].contains($0.key) } }
            } } else { p.patterns[q].lanes[t] = lane(m.parts[0], t) }
        }
        if kit != nil { if m.whole { lastNote = lastNote.map { _ in nil } } else { lastNote[t] = nil } }
        let now = store.project.patterns[q].lanes
        loaded = (braid.family, m.name, q, m.whole ? nil : t, m.whole ? now : [now[t]])
        if page * 16 >= lane.length { page = 0 }
        chosen = nil; needsDisplay = true
        if !state.playing { tell("\(m.name), dans le motif \(q + 1) — espace pour l'écouter") }
    }
    func nextMotif(_ d: Int) {
        let list = Motifs.all[braid.family].motifs, n = list.count
        guard n > 0 else { return }
        let at = loaded.flatMap { l in l.family == braid.family ? list.firstIndex { $0.name == l.name } : nil } ?? (d > 0 ? -1 : 0), k = (at + d + n) % n
        braid.reveal(k); loadMotif(list[k])
    }
    /// Le motif en cours, ses huit pistes, ses sons et son tempo.
    @objc func keepMotif() { keep(pattern, nil) }
    /// Les notes de la piste choisie, seules.
    @objc func keepPart() { keep(pattern, track) }
    private func keep(_ q: Int, _ t: Int?) {
        let p = store.project.patterns[q]
        guard !(t.map { p.lanes[$0].isEmpty } ?? p.isEmpty) else { return tell(t == nil ? "Le motif \(q + 1) est vide : rien à garder" : "La piste \(t! + 1) est vide dans ce motif : rien à garder") }
        let taken = Set(Motifs.mine.map(\.name))
        // un motif à toi, rechargé ou déjà gardé, se remplace sous son nom
        let own = loaded.flatMap { l in l.family == Motifs.families.count && l.pattern == q && l.track == t && taken.contains(l.name) ? l.name : nil }
        guard let n = askName(t == nil ? "Garder le motif \(q + 1)" : "Garder les notes de la piste \(t! + 1)",
                              t == nil ? "Il rejoindra LES TIENS, avec ses sons, leur mélange, ses arpégiateurs, sa gamme et son tempo." : "Elles rejoindront LES TIENS, et se poseront sur la piste de ton choix.",
                              own ?? free(t == nil ? "MON MOTIF" : "MA PISTE", taken), taken) else { return }
        do {
            try Motifs.keep(n, store.project, q, track: t)
            loaded = (Motifs.families.count, n, q, t, t.map { [p.lanes[$0]] } ?? p.lanes)
            if braid.open == .motifs { braid.family = Motifs.families.count }
            tell("Gardé dans MOTIFS, LES TIENS : \(n)")
        } catch { NSAlert(error: error).runModal() }
    }

    // MARK: garder un son

    @objc func keepSound() {
        let t = track, taken = Set(Presets.mine.map(\.name)), now = store.project.labels[t]
        // un son à toi se remplace sous son nom ; un son du catalogue retouché en prend un nouveau
        let idea = taken.contains(now) ? now : free(now.isEmpty ? "MON SON" : now, taken.union(Presets.families.flatMap { $0.presets.map(\.name) }))
        guard let n = askName("Garder le son de la piste \(t + 1)", "Il rejoindra LES TIENS.", idea, taken) else { return }
        do {
            try Presets.keep(Preset(name: n, root: freshNote(t), sound: store.project.sounds[t], wave: engine(t) == Waves.engine ? store.project.waves[t] : "", twin: store.project.twins[t]))
            store.change("Nom du son") { $0.labels[t] = n }
            if braid.open == .sounds { braid.family = Presets.families.count }
            tell("Gardé dans SONS, LES TIENS : \(n)")
        } catch { NSAlert(error: error).runModal() }
    }
    // MARK: les WAV

    /// La note où un WAV joue à sa vitesse, TON compris.
    private var plainNote: Int { max(0, min(127, Int(TR_WAV_ROOT) - Int(sound[P.tune]))) }
    @objc func toggleWavPanel() {
        let t = track
        if braid.open != .wav, engine(t) != Waves.engine, store.project.twins[t] == nil, !store.project.waves[t].isEmpty, !store.missing.contains(t) { layWave(store.project.waves[t], on: t) }
        show(.wav); needsDisplay = true
    }
    @objc func chooseWav() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.audio]; p.message = "Quel son poser sur la piste \(track + 1) ?"; p.prompt = "Poser"
        releaseAll()
        if p.runModal() == .OK, let u = p.url { lay(u, on: track) }
    }
    /// Copie un fichier dans la bibliothèque et le pose sur une piste.
    @discardableResult func lay(_ u: URL, on t: Int) -> Bool {
        do {
            let (w, short) = try Waves.take(u)
            layWave(w.id, on: t); track = t; chosen = nil
            if braid.open != .wav { show(.wav) }
            braid.needsDisplay = true; needsDisplay = true
            tell("\(Waves.title(w.id)) est sur la piste \(t + 1)" + (short ? " · trop long : seules ses trois premières minutes" : " · CALÉ pour suivre le tempo, TRANCHES pour découper"))
            if !state.playing || lane.isEmpty { taste(plainNote, 0.35) }
            return true
        } catch { let a = NSAlert(); a.messageText = "« \(u.lastPathComponent) » ne peut pas aller sur une piste."; a.informativeText = error.localizedDescription; a.runModal(); return false }
    }
    /// Un autre WAV sur une piste WAV garde tous les réglages ; sinon il arrive entier, à sa vitesse.
    private func layWave(_ id: String, on t: Int, then: (inout Project) -> Void = { _ in }) {
        guard let w = Waves.get(id) else { return }
        let was = engine(t); settle()
        store.change("WAV") { p in
            defer { then(&p) }
            p.waves[t] = id; p.twins[t] = nil; p.sounds[t][P.blend] = 0; p.sounds[t][P.trim] = w.trim; p.labels[t] = Waves.title(id)
            guard was != Waves.engine else { if p.sounds[t][P.beats] > 0 { p.sounds[t][P.beats] = Float(w.count) }; return }
            var s = P.all.map(\.start); s[P.engine] = Float(Waves.engine); s[P.harm] = Waves.harm(1); s[P.timbre] = 1; s[P.morph] = 0; s[P.decay] = 1; s[P.trim] = w.trim
            for k in [P.filter, P.drive, P.delay, P.reverb, P.pan, P.level, P.mute, P.glide] { s[k] = p.sounds[t][k] }
            p.sounds[t] = s
            // les notes d'une percussion n'étaient pas des hauteurs, ni ses verrous des tranches
            let drum = EngineInfo.drums.contains(was)
            for q in p.patterns.indices { for i in p.patterns[q].lanes[t].steps.indices {
                if drum, p.patterns[q].lanes[t].steps[i].on { p.patterns[q].lanes[t].steps[i].note = Int(TR_WAV_ROOT) }
                p.patterns[q].lanes[t].steps[i].lock = SIMD4(repeating: -1)
            }; for k in [P.harm, P.timbre, P.morph, P.decay] { p.patterns[q].lanes[t].motion[k] = nil } }
        }
        lastNote[t] = Int(TR_WAV_ROOT)
    }
    /// Les entrées son, et leurs voies.
    private func inputMenu() -> NSMenu {
        let m = NSMenu(title: "Entrée"), all = Device.inputs(), now = braid.wav.intake.pick
        braid.wav.refresh()
        for d in all {
            let n = min(32, d.voices), top = NSMenuItem(title: d.name, action: nil, keyEquivalent: ""), sub = NSMenu(title: d.name)
            for v in (n > 1 ? 0 : 1)...max(1, n) {
                let i = NSMenuItem(title: v == 0 ? "Voies 1 et 2 ensemble" : "Voie \(v)", action: #selector(chooseInput), keyEquivalent: ""); i.target = self; i.tag = v; i.representedObject = d.uid
                i.state = now == .init(uid: d.uid, voice: v) ? .on : .off; sub.addItem(i)
            }
            top.submenu = sub; top.state = now?.uid == d.uid ? .on : .off; m.addItem(top)
        }
        if all.isEmpty { m.addItem(NSMenuItem(title: "Aucune entrée son", action: nil, keyEquivalent: "")) }
        return m
    }
    @objc private func chooseInput(_ i: NSMenuItem) {
        guard let u = i.representedObject as? String else { return }
        let n = braid.wav.intake; n.close(); n.pick = .init(uid: u, voice: i.tag); n.listen(); braid.needsDisplay = true
    }
    private var takeTrack = 0
    /// Une prise de l'entrée : elle devient le WAV de la piste, calé, avec un pas pour le jouer.
    func took(_ v: [Float], _ beats: Int) {
        let t = takeTrack
        do {
            let w = try Waves.keep("PRISE PISTE \(t + 1)", v, beats), q = pattern, had = engine(t) == Waves.engine && store.project.patterns[q].lanes[t].steps.contains(where: \.on)
            layWave(w.id, on: t) { p in
                if beats > 0 { p.sounds[t][P.beats] = Float(beats) }
                guard !had else { return }              // un WAV déjà posé sur des pas : les pas restent, le son change
                var l = Lane(); l.length = beats > 0 ? min(stepCount, beats * 4) : 16; l.steps[0] = Step(on: true, note: max(0, min(127, Int(TR_WAV_ROOT) - Int(p.sounds[t][P.tune])))); l.steps[0].len = min(254, l.length * 8)
                p.patterns[q].lanes[t] = l
            }
            tell("Sur la piste \(t + 1)" + (beats > 0 ? " : \(beats / 4) mesure\(beats > 4 ? "s" : ""), calée\(beats > 4 ? "s" : "")" : "") + (had ? " · tes pas n'ont pas bougé" : " · TRANCHES pour découper"))
            if !state.playing, t == track { taste(plainNote, 0.5) }
        } catch { tell("La prise n'a pas pu être gardée : \(error.localizedDescription)") }
        needsDisplay = true; braid.needsDisplay = true
    }
    private func wavSpot(_ s: WavPanel.Spot) {
        let t = track
        switch s {
        case .choose: chooseWav()
        case .catalog: show(.sounds); braid.family = Presets.families.count - 1
        case .wave: break
        case .tempo:
            guard let w = Waves.get(store.project.waves[t]) else { return }
            if state.sync == 1 || state.sync == 2 { return tell("Le tempo vient de l'horloge MIDI reçue") }
            let v = G.all[G.tempo].clamp(Float(Double(Waves.beats(sound, w)) * 60 / w.seconds)); store.change("Tempo du WAV") { $0.global[G.tempo] = v }
        case .sync, .half, .twice:
            guard let w = Waves.get(store.project.waves[t]) else { return }
            let fine = NSApp.currentEvent?.modifierFlags.contains(.shift) == true, was = Waves.beats(sound, w), on = sound[P.beats] > 0.5
            let n = s == .sync ? (on ? 0 : was) : max(1, min(Int(P.all[P.beats].high), s == .half ? fine ? was - 1 : was / 2 : fine ? was + 1 : was * 2))
            settle(); store.change(s == .sync ? "Calé" : "Temps du WAV") { $0.sounds[t][P.beats] = Float(n) }
            tell(n == 0 ? "\(Waves.title(w.id)) joue à sa vitesse" : "\(Waves.title(w.id)) dure \(n) temps, à tous les tempos")
        case .grain:
            settle(); store.change("Grain") { p in
                if p.sounds[t][P.grain] > 0.5 { p.sounds[t][P.grain] = 0; p.sounds[t][P.harm] = Waves.harm(1); p.sounds[t][P.timbre] = 1; p.sounds[t][P.morph] = 0; return }
                let m = Waves.cuts(p.sounds[t]) > 1 || p.sounds[t][P.morph] > 0.001 ? p.sounds[t][P.morph] : 0.25
                p.sounds[t][P.grain] = 2; p.sounds[t][P.harm] = 0.12; p.sounds[t][P.timbre] = 0.6; p.sounds[t][P.morph] = m; p.sounds[t][P.hold] = 1; p.sounds[t][P.decay] = 0.6
            }
            if sound[P.grain] > 0.5 { taste(plainNote, 1.2) }
        case .flow, .freeze: settle(); store.change("Le temps du grain") { $0.sounds[t][P.grain] = s == .flow ? 1 : 2; if s == .flow { $0.sounds[t][P.morph] = 0 } }
        case .input: let m = inputMenu(); let r = WavPanel.box(.input), k = braid.bounds.width / BraidView.size.width; m.popUp(positioning: nil, at: CGPoint(x: r.minX * k, y: r.maxY * k), in: braid)
        case .level: if braid.wav.intake.phase == .closed { braid.wav.intake.listen() } else { braid.wav.intake.close() }
        case .bars: if !braid.wav.intake.busy { let c = Intake.choices; braid.wav.intake.bars = c[((c.firstIndex(of: braid.wav.intake.bars) ?? 0) + 1) % c.count] }
        case .sooner, .later: braid.wav.intake.shift += (s == .later ? 1 : -1) * (NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? 10 : 1)
        case .record: takeTrack = t; braid.wav.intake.press()
        case .cut(let i): settle(); store.change("Tranches") { let was = Waves.cuts($0.sounds[t]), n = Waves.pieces[i]; if $0.sounds[t][P.grain] > 0 { $0.sounds[t][P.grain] = 0; $0.sounds[t][P.timbre] = 1 }; $0.sounds[t][P.harm] = Waves.harm(n); if n == 1 || was == 1 { $0.sounds[t][P.morph] = 0 } }
        case .back: settle(); store.change("Envers") { $0.sounds[t][P.aux] = $0.sounds[t][P.aux] > 0.5 ? 0 : 1 }
        case .loop: settle(); store.change("Tenue") { $0.sounds[t][P.hold] = $0.sounds[t][P.hold] > 0.5 ? 0 : 1 }
        case .sow(let how):
            guard let w = Waves.get(store.project.waves[t]) else { return }
            let q = pattern, note = plainNote; settle()
            store.change("Poser les tranches") { p in
                if Waves.cuts(p.sounds[t]) == 1 { p.sounds[t][P.harm] = Waves.harm(16); p.sounds[t][P.morph] = 0 }
                var l = Waves.sown(w, Waves.cuts(p.sounds[t]), how, note: note, beats: Waves.beats(p.sounds[t], w)); l.motion = p.patterns[q].lanes[t].motion; l.motion[P.morph] = nil; l.motion[P.harm] = nil
                p.patterns[q].lanes[t] = l
            }
            chosen = nil; if page * 16 >= lane.length { page = 0 }
            tell("Les tranches sont sur les pas, dans le motif \(q + 1)" + (state.playing ? "" : " — espace pour les entendre"))
        }
        needsDisplay = true; braid.needsDisplay = true
    }
    private func dropped(_ i: NSDraggingInfo) -> (URL, Int)? {
        guard let u = (i.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first, UTType(filenameExtension: u.pathExtension)?.conforms(to: .audio) == true else { return nil }
        let p = convert(i.draggingLocation, from: nil), q = CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale)
        switch Face.hit(q) { case .track(let t), .level(let t), .mute(let t), .solo(let t), .pad(let t, _): return (u, t); default: return (u, track) }
    }
    override func draggingEntered(_ i: NSDraggingInfo) -> NSDragOperation { draggingUpdated(i) }
    override func draggingUpdated(_ i: NSDraggingInfo) -> NSDragOperation {
        guard let (_, t) = dropped(i) else { return [] }
        tell("Lâche : le son ira sur la piste \(t + 1)"); return .copy
    }
    override func performDragOperation(_ i: NSDraggingInfo) -> Bool { guard let (u, t) = dropped(i) else { return false }; DispatchQueue.main.async { self.lay(u, on: t) }; return true }

    @objc func keepMacro() {
        if store.aiming { toggleAiming() }; settle()
        let m = store.project.macro, taken = Set(Macros.mine.map(\.name)), now = m.name.hasSuffix(" *") ? String(m.name.dropLast(2)) : m.name
        guard !m.aims.isEmpty else { return tell("MACRO ne vise aucun bouton : rien à garder") }
        // une macro à toi se remplace sous son nom ; une des douze en prend un nouveau
        let idea = taken.contains(now) ? now : free(now.isEmpty ? "MA MACRO" : now, taken.union(Recipe.all.map(\.name)))
        guard let n = askName("Garder la macro", "Elle rejoindra LES TIENNES, sans son tracé. Elle visera toujours les mêmes pistes.", idea, taken) else { return }
        do {
            try Macros.keep(n, m)
            if m.name != n { store.change("Nom de la macro") { $0.macro.name = n } }
            braid.macro.show(n); braid.needsDisplay = true; tell("Gardée dans MACRO, LES TIENNES : \(n)")
        } catch { NSAlert(error: error).runModal() }
    }
    private func free(_ base: String, _ taken: Set<String>) -> String {
        if !taken.contains(base), !base.hasPrefix("MON "), !base.hasPrefix("MA ") { return base }
        return (1...).lazy.map { "\(base) \($0)" }.first { !taken.contains($0) }!
    }
    /// Demande un nom ; vide, c'est celui proposé. Un nom déjà pris n'est remplacé qu'après confirmation.
    private func askName(_ title: String, _ info: String, _ idea: String, _ taken: Set<String>, yes: String = "Garder", free: Bool = false) -> String? {
        let a = NSAlert(), f = NSTextField(frame: CGRect(x: 0, y: 0, width: 260, height: 24))
        a.messageText = title; a.informativeText = info
        f.stringValue = idea; f.placeholderString = idea
        a.accessoryView = f; a.addButton(withTitle: yes); a.addButton(withTitle: "Annuler"); a.window.initialFirstResponder = f
        releaseAll()
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let typed = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var n = Recorder.clean(free ? typed : typed.uppercased())
        while n.hasPrefix(".") { n.removeFirst() }
        n = String(n.prefix(free ? 120 : 24)).trimmingCharacters(in: .whitespaces)
        if n.isEmpty { n = idea }
        guard taken.contains(n) else { return n }
        let b = NSAlert()
        b.messageText = "Remplacer « \(n) » ?"; b.informativeText = "Ce nom est déjà pris par l'un des tiens."
        b.addButton(withTitle: "Remplacer"); b.addButton(withTitle: "Annuler")
        return b.runModal() == .alertFirstButtonReturn ? n : nil
    }
    /// Fait entendre une note brève.
    private func taste(_ n: Int, _ s: Double) {
        let t = Int32(track)
        _ = tr_taste(t, Int32(n), 100)
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { _ = tr_taste(t, Int32(n), 0) }
    }

    // MARK: jouer

    private func play(_ note: Int, _ vel: Int, _ source: String) {
        guard (0...127).contains(note), sounding[source] == nil else { return }
        lastNote[track] = note
        if let i = chosen { store.change("Note du pas") { $0.patterns[pattern].lanes[track].steps[i].note = note; $0.patterns[pattern].lanes[track].steps[i].on = true }; redraw(.pad(track, i % 16)) }
        sounding[source] = (track, note)
        _ = tr_note(Int32(track), Int32(note), Int32(vel))
        redraw(Face.piano)
    }
    private func release(_ source: String) {
        guard let (t, n) = sounding.removeValue(forKey: source) else { return }
        _ = tr_note(Int32(t), Int32(n), 0)
        redraw(Face.piano)
    }
    func releaseAll() { for s in Array(sounding.keys) { release(s) }; for s in Array(holding.keys) { letGo(s) } }

    /// Les touches à tenir : qui tient quoi, et celles que Majuscule a verrouillées.
    private var holding: [String: Int] = [:], stuck: Set<Int> = []
    func holds(_ i: Int) -> Bool { stuck.contains(i) || holding.values.contains(i) }
    private func hold(_ i: Int, _ source: String, stick: Bool) {
        guard holding[source] == nil else { return }
        let was = holds(i)
        if stuck.contains(i) { stuck.remove(i) } else if stick { stuck.insert(i) } else { holding[source] = i }
        if was != holds(i) { _ = tr_hold(Int32(i), holds(i)) }
        redraw(.hold(i))
    }
    private func letGo(_ source: String) {
        guard let i = holding.removeValue(forKey: source) else { return }
        if !holds(i) { _ = tr_hold(Int32(i), false) }
        redraw(.hold(i))
    }
    @objc func togglePlay() { if !state.playing { takes.stop() }; _ = tr_play(!state.playing) }
    @objc func toggleRec() { _ = tr_rec(!state.rec) }

    // MARK: l'arpégiateur

    /// Sur une percussion, un arpégiateur neuf laisse les pas tels quels : un kick ne doit pas se mettre à rouler.
    private func editArp(_ n: String, on k: Int? = nil, _ f: (inout Arp) -> Void) {
        let t = k ?? track, drum = EngineInfo.drums.contains(engine(t))
        store.change(n) { p in
            let new = p.arps[t] == Arp()
            f(&p.arps[t])
            if new, drum, p.arps[t][A.on] == 1, p.arps[t] == { var a = Arp(); a[A.on] = 1; return a }() { p.arps[t][A.steps] = 0 }
        }
        redraw(.arp); braid.needsDisplay = true }
    @objc func toggleArpPanel() { show(.arp) }
    @objc func toggleArp() { toggleArp(track) }
    private func toggleArp(_ track: Int) {
        editArp("Arpège", on: track) { $0[A.on] = 1 - $0[A.on] }
        let a = store.project.arps[track]
        tell(a.on ? a[A.steps] == 1 ? "Arpégiateur en marche, piste \(track + 1) : ses pas s'égrènent, et les accords que tu tiens" : "Arpégiateur en marche, piste \(track + 1) : tiens un accord" : "Arpégiateur arrêté, piste \(track + 1)")
    }
    private func arpMenu() -> NSMenu {
        let now = store.project.arps[track].motif
        func one(_ title: String, _ id: String) -> NSMenuItem { let i = Item(title) { [weak self] in self?.editArp("Motif d'arpège") { $0.load(id) } }; i.state = id == now ? .on : .off; return i }
        return menu([one("Tout droit : une note par pas", ""), .separator()] + arpLibrary.map { s in
            let i = NSMenuItem(title: s.style, action: nil, keyEquivalent: "")
            i.submenu = menu(s.motifs.map { one($0.name, s.style + "/" + $0.name) })
            i.state = now.hasPrefix(s.style + "/") ? .on : .off
            return i
        })
    }

    // MARK: les prises

    /// Le nombre de mesures d'une prise ; 0 : libre, jusqu'au second clic.
    var bars = ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] == nil ? (UserDefaults.standard.object(forKey: "mesures") as? Int).map { max(0, min(Machine.mostBars, $0)) } ?? 4 : 4 {
        didSet {
            bars = max(0, min(Self.mostBars, bars))
            if ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] == nil { UserDefaults.standard.set(bars, forKey: "mesures") }
            redraw(.bars)
        }
    }
    static let mostBars = 256
    /// La prise garde aussi chaque piste dans son propre fichier.
    var split = !Machine.trial && UserDefaults.standard.bool(forKey: "pistes-separees") {
        didSet { if !Self.trial { UserDefaults.standard.set(split, forKey: "pistes-separees") }; redraw(.split); redraw(.take) }
    }
    @objc func toggleSplit() {
        split.toggle()
        tell(split ? "La prise gardera le mélange, et un fichier par piste" + (recorder.busy ? ", à partir de la prochaine" : "") : "La prise ne gardera que le mélange" + (recorder.busy ? ", à partir de la prochaine" : ""))
    }
    /// Le nom des fichiers d'une prise séparée : le numéro de la piste et son son.
    private var stemNames: [String] {
        (0..<trackCount).map { let n = store.project.labels[$0]; return "\($0 + 1) " + (n.isEmpty ? "PISTE" : n) } + ["9 ÉCHO ET RÉVERB"]
    }
    /// Un essai ne touche pas aux réglages gardés.
    private static let trial = ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] != nil || CommandLine.arguments.contains { $0.hasPrefix("--") }
    private static func say(bars n: Int) -> String { n == 0 ? "LIBRE" : "\(n) MES" }
    /// À l'arrêt, la prise lance la lecture et l'arrête ; en lecture, elle part à la mesure suivante.
    /// Pendant la prise : finit la mesure, puis, au clic suivant, coupe net.
    private var closing = false
    @objc func toggleTake() {
        let phase = tr_take_state().phase
        if recorder.busy {
            recorder.end(now: phase == 2 && closing)
            if phase == 2, !closing { tell("La prise s'arrête à la fin de la mesure ; un clic de plus la coupe net") }
            closing = phase == 2
        } else {
            takes.stop(); closing = false
            let from = !tr_state().playing
            recorder.start(store.project.name, bars: bars, halt: from, tracks: split ? stemNames : [])
            if from, recorder.busy { _ = tr_play(true) }
        }
        redraw(.take)
    }
    @objc func toggleShelf() { show(.takes) }
    private func folderMenu() -> NSMenu {
        let here = NSMenuItem(title: (Recorder.folder.path as NSString).abbreviatingWithTildeInPath, action: nil, keyEquivalent: "")
        return menu([here, .separator(), Item("Choisir un autre dossier…") { [weak self] in self?.chooseFolder() }, Item("Ouvrir dans le Finder") { [weak self] in self?.openFolder() }]
                    + (Recorder.folder == Recorder.home ? [] : [.separator(), Item("Revenir à Musique/Tresse") { [weak self] in self?.settle(nil) }]))
    }
    @objc func openFolder() {
        if Recorder.folder == Recorder.home { try? FileManager.default.createDirectory(at: Recorder.home, withIntermediateDirectories: true) }
        if !NSWorkspace.shared.open(Recorder.folder) { tell("Le dossier des prises est introuvable : son disque est-il branché ?") }
    }
    @objc func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true; p.allowsMultipleSelection = false
        p.message = "Où ranger les prises WAV ? Celles déjà faites restent où elles sont."; p.prompt = "Ranger ici"
        if FileManager.default.fileExists(atPath: Recorder.folder.path) { p.directoryURL = Recorder.folder }
        releaseAll()
        if p.runModal() == .OK, let u = p.url { settle(u) }
    }
    /// L'étagère montre toujours le dossier où iront les prochaines prises.
    func settle(_ u: URL?) {
        do { try Recorder.settle(u) } catch { let a = NSAlert(); a.messageText = "Les prises ne peuvent pas aller dans ce dossier."; a.informativeText = error.localizedDescription; a.runModal(); return }
        takes.stop(); takes.reload(except: recorder.writing); braid.needsDisplay = true
        tell("Les prochaines prises iront dans \((Recorder.folder.path as NSString).abbreviatingWithTildeInPath)")
    }
    private func barsMenu() -> NSMenu {
        func one(_ n: Int, _ t: String) -> NSMenuItem { let i = Item(t) { [weak self] in self?.bars = n }; i.state = bars == n ? .on : .off; return i }
        let other = Item("Autre nombre…") { [weak self] in self?.askBars() }
        if ![0, 1, 2, 4, 8, 12, 16, 24, 32, 64].contains(bars) { other.title = "Autre nombre… (\(bars))"; other.state = .on }
        return menu([1, 2, 4, 8, 12, 16, 24, 32, 64].map { one($0, "\($0) mesure\($0 > 1 ? "s" : "")") } + [other, .separator(), one(0, "Libre : jusqu'au second clic")])
    }
    private func askBars() {
        guard let t = askName("Combien de mesures ?", "De 1 à \(Self.mostBars). Une mesure fait seize pas.", "\(max(1, bars))", [], yes: "Choisir") else { return }
        if let n = Int(t), (1...Self.mostBars).contains(n) { bars = n } else { tell("« \(t) » n'est pas un nombre de 1 à \(Self.mostBars)") }
    }
    private func listen(_ t: Take) {
        guard !recorder.busy else { return tell("Une prise est en cours : l'écoute attendra") }
        if state.playing { _ = tr_play(false) }
        braid.freshTake = nil
        do { try takes.toggle(t) } catch { tell("Cette prise ne peut pas être lue : \(t.name)") }
        braid.needsDisplay = true
    }
    private func nextTake(_ d: Int) {
        let n = takes.all.count
        guard n > 0 else { return }
        let at = takes.all.firstIndex { $0.url == takes.playing } ?? (d > 0 ? -1 : 0), k = (at + d + n) % n
        braid.revealTake(k)
        if takes.all[k].url != takes.playing { listen(takes.all[k]) }
    }
    private func takeMenu(_ t: Take) -> NSMenu {
        func attempt(_ f: () throws -> Void) { do { try f() } catch { NSAlert(error: error).runModal() }; takes.reload(except: recorder.writing) }
        return menu([Item(takes.playing == t.url ? "Arrêter" : "Écouter") { [weak self] in self?.listen(t) },
                     Item("Poser sur la piste \(track + 1)") { [weak self] in guard let self else { return }; self.takes.stop(); self.lay(t.url, on: self.track) }, .separator(),
                     Item("Renommer…") { [weak self] in
                         guard let self, let n = self.askName("Renommer la prise", t.name, t.name, [], yes: "Renommer", free: true), n != t.name else { return }
                         attempt { _ = try self.takes.rename(t, n) }
                     },
                    ] + (t.stems.isEmpty ? [] : [Item(t.stems.count > 1 ? "Montrer les \(t.stems.count) pistes dans le Finder" : "Montrer la piste dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting(t.stems) }]) + [
                     Item("Montrer dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([t.url]) }, .separator(),
                     Item("Mettre à la corbeille") { [weak self] in attempt { try self?.takes.trash(t) } }])
    }

    // MARK: la souris

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self); settle()
        if e.modifierFlags.contains(.control) { return rightMouseDown(with: e) }
        for (b, m) in [(outputBox, outputMenu), (midiBox, midiMenu), (clockBox, clockMenu)] where b.contains(point(e)) {
            m?().popUp(positioning: nil, at: CGPoint(x: area(b).minX, y: area(b).minY), in: self); return
        }
        guard let z = Face.hit(point(e)) else { return }
        if remote.learning {
            if Remote.linkable.contains(z) { said = nil; remote.target = remote.target == z ? nil : z } else { tell("Ceci ne se relie pas · les réglages entourés de points, oui") }
            return
        }
        grabbed = z; grabY = e.locationInWindow.y; moved = false; painting = false
        let shift = e.modifierFlags.contains(.shift), opt = e.modifierFlags.contains(.option)
        switch z {
        case .play: togglePlay()
        case .rec: toggleRec()
        case .take: toggleTake()
        case .shelf: toggleShelf()
        case .split: toggleSplit()
        case .bars: startValue = Float(bars)
        case .sounds: toggleSounds()
        case .motifs: toggleMotifs()
        case .song: if shift { editSong("Morceau") { $0.on.toggle(); return nil } } else { toggleSongPanel() }
        case .arp: if shift { toggleArp() } else { toggleArpPanel() }
        case .lfo: toggleLfoPanel()
        case .vary: toggleVaryPanel()
        case .moves: toggleMovesPanel()
        case .groove: toggleGroove()
        case .wav: toggleWavPanel()
        case .recall: toggleRecall()
        case .melt: toggleMelt()
        case .cross: toggleCross()
        case .scene: toggleScene()
        case .macro: if shift { toggleAiming() } else { toggleMacroPanel() }
        case .chord: if shift { setChord(P.chord, sound[P.chord] > 0 ? 0 : 1, track: true) } else { toggleChordPanel() }
        case .scale: if shift { editScale("Gamme") { $0.on.toggle() } } else { toggleScalePanel() }
        case .tempo where state.sync == 1 || state.sync == 2: tell("Le tempo vient de l'horloge MIDI reçue · Horloge, en bas à droite, pour reprendre la main")
        case .tempo: store.begin(); startValue = store.project.global[G.tempo]
        case .dial(let d):
            store.begin()
            if Face.isSwitch(d) { set(d, value(d) > 0.5 ? 0 : 1) }
            else if e.clickCount == 2 { if locked(d) { unlock(d) } else { set(d, spec(d).start) } }
            startValue = own(d)
            if d == .global(G.macro), store.project.macro.aims.isEmpty { tell("MACRO ne tourne encore rien : clique son nom, juste au-dessus, pour choisir") }
        case .engine(let i) where far: let t = track; store.change("Moteur") { $0.twins[t]!.to[P.engine] = Float(i); $0.twins[t]!.to[P.trim] = 1; $0.twins[t]!.name = "" }; needsDisplay = true; braid.needsDisplay = true
        case .engine(let i): let t = track; store.change("Moteur") { $0.sounds[t][P.engine] = Float(i); $0.sounds[t][P.trim] = 1; $0.labels[t] = "" }; needsDisplay = true
        case .pattern(let p):
            pick(p, chain: shift)
        case .page(let p): page = p; follow = false; chosen = nil; needsDisplay = true
        case .follow: follow.toggle(); redraw(.follow)
        case .track(let t): track = t
        case .mute(let t): mute(t)
        case .solo(let t): if store.solo.contains(t) { store.solo.remove(t) } else if shift { store.solo.insert(t) } else { store.solo = [t] }; needsDisplay = true
        case .level(let t): track = t; store.begin(); drag(level: t, point(e))
        case .pad(let t, let k):
            track = t
            let i = page * 16 + k
            store.begin()
            if opt { store.edit { $0.patterns[pattern].lanes[t].length = i + 1 }; needsDisplay = true; painting = true; moved = true; return }
            if shift { chosen = chosen == i ? nil : i; moved = true; return }
            let s = lane.steps[i]
            if i >= lane.length { store.edit { $0.patterns[pattern].lanes[t].length = i + 1 }; needsDisplay = true }
            if s.on { startValue = Float(s.vel) } else { put(i); painting = true }
        case .octave(let d): octave = max(0, min(8, octave + d)); redraw(Face.piano)
        case .key(let n): play(12 * (octave + 1) + n, 100, "souris")
        case .hold(let i): hold(i, "souris", stick: shift)
        case .when: if step?.on == true, let i = chosen { store.change("Quand joue le pas") { $0.patterns[pattern].lanes[track].steps[i].when = ($0.patterns[pattern].lanes[track].steps[i].when + 1) % 3 }; redraw(Face.stepTray); redraw(.pad(track, i % 16)) }
        }
        redraw(z)
    }
    /// Pose un pas, avec la dernière note jouée sur la piste.
    private func put(_ i: Int) {
        let n = freshNote(track)
        editStep(i) { $0.on = true; $0.note = n }
        if let c = chosen, c != i { chosen = nil }
        redraw(.pad(track, i % 16))
        if !state.playing { taste(n, 0.15) }
    }
    private func unlock(_ d: Dial) {
        guard case .param(let p) = d, p < 4, let i = chosen else { return }
        editStep(i) { $0.lock[p] = -1 }
        redraw(.dial(d)); redraw(.pad(track, i % 16))
    }
    private func drag(level t: Int, _ p: CGPoint) {
        let r = Face.box[.level(t)]!, v = Float(max(0, min(1, (p.x - r.minX - 4) / (r.width - 8))))
        if v != store.project.sounds[t][P.level] { grip(t, P.level) }
        store.edit { $0.sounds[t][P.level] = v }
        redraw(.level(t)); redraw(.dial(.param(P.level)))
    }

    override func mouseDragged(with e: NSEvent) {
        guard let z = grabbed else { return }
        let dy = (e.locationInWindow.y - grabY) / scale, fine = e.modifierFlags.contains(.shift)
        switch z {
        case .bars:
            let n = Int((startValue + Float(dy) / (fine ? 16 : 6)).rounded())
            if abs(dy) > 3 { moved = true }
            if moved { bars = n }
        case .tempo where state.sync == 1 || state.sync == 2: break
        case .tempo: set(.global(G.tempo), ((startValue + Float(dy) * (fine ? 0.1 : 0.5)) * 10).rounded() / 10); redraw(.tempo)
        case .dial(let d) where !Face.isSwitch(d): turn(d, from: startValue, by: dy, fine: fine)
        case .level(let t): drag(level: t, point(e))
        case .pad(let t, let k):
            if painting {                               // on étale des pas le long de la piste
                if !moved, case .pad(let u, let j)? = Face.hit(point(e)), u == t, page * 16 + j < lane.length, !lane.steps[page * 16 + j].on { put(page * 16 + j) }
            } else if !moved || startValue >= 0, abs(dy) > 3 || moved, !fine || moved {
                guard lane.steps[page * 16 + k].on else { return }
                moved = true
                editStep(page * 16 + k) { $0.vel = max(1, min(127, Int(startValue) + Int(dy))) }
                redraw(z); tell("Force du pas : \(lane.steps[page * 16 + k].vel)")
            }
        case .key: if case .key(let n)? = Face.hit(point(e)), .key(n) != z { release("souris"); grabbed = .key(n); play(12 * (octave + 1) + n, 100, "souris") }
        default: break
        }
    }
    override func mouseUp(with e: NSEvent) {
        guard let z = grabbed else { return }
        grabbed = nil
        release("souris"); letGo("souris")
        switch z { case .hold, .when: redraw(z); return; default: break }
        if case .pad(let t, let k) = z {
            if !moved, !painting { let i = page * 16 + k; editStep(i) { $0 = Step(note: $0.note) }; if chosen == i { chosen = nil }; redraw(.pad(t, k)) }
            store.end("Pas")
        } else if case .dial(let d) = z {
            if d == .global(G.macro), store.project.macro.spring, store.project.global[G.macro] > 0 { springing = true } else { store.end(spec(d).name) }
        } else if z == .bars {
            if !moved { let b = area(Face.box[.bars]!); barsMenu().popUp(positioning: nil, at: CGPoint(x: b.minX, y: b.maxY + 4), in: self) }
        } else { store.end(z == .tempo ? "Tempo" : "Niveau") }
        redraw(z)
    }
    override func rightMouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        guard let z = Face.hit(point(e)), grabbed == nil else { return }
        if remote.learning { if let m = linkMenu(z) { NSMenu.popUpContextMenu(m, with: e, for: self) }; return }
        switch z {
        case .pad(let t, let k): track = t; let i = page * 16 + k; chosen = chosen == i ? nil : i
        case .arp: toggleArp()
        case .scale: editScale("Gamme") { $0.on.toggle() }
        case .dial(let d): if locked(d) { store.begin(); unlock(d); store.end("Verrou") } else if case .param(let p) = d, lane.motion[p] != nil { NSMenu.popUpContextMenu(moveMenu(p), with: e, for: self) }
        case .track(let t), .level(let t): track = t; NSMenu.popUpContextMenu(trackMenu(), with: e, for: self)
        case .pattern(let p): NSMenu.popUpContextMenu(patternMenu(p), with: e, for: self)
        default: break
        }
    }
    private var wheel: (Zone?, CGFloat) = (nil, 0), wheelEnd: DispatchWorkItem?
    override func scrollWheel(with e: NSEvent) {
        guard e.momentumPhase == [], grabbed == nil, let z = Face.hit(point(e)) else { return }
        let d: Dial
        switch z { case .dial(let x) where !Face.isSwitch(x): d = x; case .tempo: if state.sync == 1 || state.sync == 2 { return }; d = .global(G.tempo); default: return }
        let raw = e.isDirectionInvertedFromDevice ? -e.scrollingDeltaY : e.scrollingDeltaY, k = spec(d)
        settle(); store.begin()
        wheel = (z, (wheel.0 == z ? wheel.1 : 0) + raw * (e.hasPreciseScrollingDeltas ? 1 : 10))
        let unit = d == .global(G.tempo) ? 1 : k.steps.map { ($0 > 60 ? 2 : (k.high - k.low) / Float($0 - 1)) } ?? (k.high - k.low) / 200, px: CGFloat = k.steps != nil || z == .tempo ? 10 : 1
        let n = Int(wheel.1 / px)
        if n != 0 { wheel.1 -= CGFloat(n) * px; set(d, own(d) + Float(n) * unit) }
        wheelEnd?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.grabbed == nil else { return }
            if d == .global(G.macro), self.store.project.macro.spring, self.store.project.global[G.macro] > 0 { self.springing = true } else { self.store.end(k.name) }
        }
        wheelEnd = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with e: NSEvent) { hover = Face.hit(point(e)) }
    override func mouseExited(with e: NSEvent) { hover = nil }

    // MARK: le clavier

    override func keyDown(with e: NSEvent) {
        guard e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return super.keyDown(with: e) }
        let code = Int(e.keyCode), shift = e.modifierFlags.contains(.shift)
        if code == kVK_UpArrow || code == kVK_DownArrow {
            guard let i = chosen else { return }
            let d = (code == kVK_UpArrow ? 1 : -1) * (shift ? 12 : 1)
            let old = lane.steps[i].note
            var n = max(0, min(127, old + d))
            if store.project.scaled(track) {            // d'un degré de la gamme à l'autre
                let was = store.project.heard(track, old)
                while store.project.heard(track, n) == was, (1...126).contains(n) { n += d.signum() }
                n = max(0, min(127, store.project.heard(track, n)))
            }
            store.change("Note du pas") { $0.patterns[pattern].lanes[track].steps[i].note = n }
            lastNote[track] = lane.steps[i].note
            redraw(.pad(track, i % 16)); redraw(Face.stepTray); return
        }
        guard !e.isARepeat else { return }
        if let n = Face.piano2[code] { return play(12 * (octave + 1) + n, shift ? 127 : 100, "t\(code)") }
        if let i = Face.holdKeys.firstIndex(of: code) { return hold(i, "t\(code)", stick: shift) }
        if let t = Face.digits.firstIndex(of: code) {
            if braid.open == .scene { shift ? braid.stage.slot(t) : braid.stage.flip(t); braid.needsDisplay = true } else if shift { mute(t) } else { track = t }
            return
        }
        switch code {
        case kVK_Space: togglePlay()
        case kVK_Return: toggleRec()
        case kVK_Escape: if remote.learning { toggleLearning() } else if let c = braid.open { show(c) } else { chosen = nil }
        case kVK_ANSI_Z, kVK_ANSI_X: octave = max(0, min(8, octave + (code == kVK_ANSI_X ? 1 : -1))); redraw(Face.piano)
        case kVK_LeftArrow, kVK_RightArrow:
            let d = code == kVK_RightArrow ? 1 : -1
            if let i = chosen { let n = (i + d + lane.length) % lane.length; chosen = n; page = n / 16 } else { page = (page + d + 4) % 4; follow = false }
            needsDisplay = true
        case kVK_Delete, kVK_ForwardDelete:
            guard let i = chosen else { return }
            store.change("Effacer le pas") { $0.patterns[pattern].lanes[track].steps[i] = Step() }; needsDisplay = true
        default: super.keyDown(with: e)
        }
    }
    override func keyUp(with e: NSEvent) { release("t\(e.keyCode)"); letGo("t\(e.keyCode)") }

    // MARK: menus

    private final class Item: NSMenuItem {
        let run: () -> Void
        init(_ t: String, _ on: Bool = true, _ f: @escaping () -> Void) { run = f; super.init(title: t, action: #selector(go), keyEquivalent: ""); target = self; isEnabled = on }
        required init(coder: NSCoder) { fatalError() }
        @objc func go() { run() }
    }
    private func menu(_ i: [NSMenuItem]) -> NSMenu { let m = NSMenu(); m.autoenablesItems = false; i.forEach(m.addItem); return m }
    private func editLane(_ name: String, _ f: (inout Lane) -> Void) { let t = track; store.change(name) { f(&$0.patterns[pattern].lanes[t]) }; chosen = nil; needsDisplay = true }

    private func trackMenu() -> NSMenu {
        let sow = NSMenuItem(title: "Semer des coups réguliers", action: nil, keyEquivalent: ""), note = freshNote(track), len = lane.length
        sow.submenu = menu([2, 3, 4, 5, 6, 7, 9, 11, 13].filter { $0 <= len }.map { n in
            Item("\(n) coups sur \(len) pas") { [weak self] in self?.editLane("Semer") { l in
                for i in 0..<len { let on = i * n % len < n; l.steps[i] = on ? Step(on: true, note: note, vel: i == 0 ? 118 : 96) : Step(note: note) }
            } }
        })
        func shift(_ d: Int) { editLane("Décaler") { l in let s = l.steps, n = l.length; for i in 0..<n { l.steps[(i + d + n) % n] = s[i] } } }
        let empty = lane.isEmpty
        return menu([sow, Item("Décaler d'un pas à gauche", !empty) { shift(-1) }, Item("Décaler d'un pas à droite", !empty) { shift(1) }, .separator(),
                     Item("Garder le son…") { [weak self] in self?.keepSound() }, Item("Garder les notes…", !empty) { [weak self] in self?.keepPart() }, .separator(),
                     Item("Copier la piste", !empty) { [weak self] in self?.laneClip = self?.lane },
                     Item("Coller la piste", laneClip != nil) { [weak self] in if let c = self?.laneClip { self?.editLane("Coller") { $0 = c } } }, .separator(),
                     Item("Vider la piste", !empty) { [weak self] in self?.editLane("Vider") { $0 = Lane() } }])
    }
    private func patternMenu(_ p: Int) -> NSMenu {
        let it = store.project.patterns[p]
        func put(_ n: String, _ v: Pattern) { store.change(n) { $0.patterns[p] = v }; chosen = nil; needsDisplay = true }
        return menu([Item("Enchaîner du motif \(min(pattern, p) + 1) au motif \(max(pattern, p) + 1)", p != pattern) { [weak self] in if let s = self { s.choosePattern(min(s.pattern, p), max(s.pattern, p)) } }, .separator(),
                     Item("Garder le motif \(p + 1)…", !it.isEmpty) { [weak self] in self?.keep(p, nil) }, .separator(),
                     Item("Copier le motif \(p + 1)", !it.isEmpty) { [weak self] in self?.patternClip = it },
                     Item("Coller ici", patternClip != nil) { [weak self] in if let c = self?.patternClip { put("Coller", c) } }, .separator(),
                     Item("Vider le motif \(p + 1)", !it.isEmpty) { put("Vider", Pattern()) }])
    }

    // MARK: dessin

    override func viewDidChangeBackingProperties() { face = nil; needsDisplay = true }

    override func draw(_ dirty: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        Ink.black.setFill(); dirty.fill()
        g.saveGState()
        g.translateBy(x: origin.x, y: origin.y); g.scaleBy(x: scale, y: scale)
        let px = scale * (window?.backingScaleFactor ?? 2)
        if face == nil || faceScale != px { face = drawFace(px); faceScale = px }
        if let f = face { Ink.image(f, CGRect(origin: .zero, size: Face.size), g, smooth: true) }
        for (z, r) in Face.zones.reversed() where needsToDraw(area(r.insetBy(dx: -20, dy: -20))) { draw(z, r, g) }
        if remote.learning { for z in Remote.linkable { if case .level = z { continue }; let r = Face.box[z]!; if needsToDraw(area(r.insetBy(dx: -20, dy: -20))) { drawLink(z, r) } } }
        if needsToDraw(area(Face.stepTray)) { drawStepTitle() }
        if needsToDraw(area(Face.broken)) { drawBroken() }
        if needsToDraw(area(captionBox)) { drawCaption() }
        g.restoreGState()
    }

    private func drawFace(_ px: CGFloat) -> CGImage? {
        let w = Int((Face.size.width * px).rounded(.up)), h = Int((Face.size.height * px).rounded(.up))
        guard w > 0, h > 0, let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.translateBy(x: 0, y: CGFloat(h)); g.scaleBy(x: CGFloat(w) / Face.size.width, y: -CGFloat(h) / Face.size.height)
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
        let body = CGRect(origin: .zero, size: Face.size).insetBy(dx: 1, dy: 1)
        g.saveGState()
        Ink.round(body, 26).addClip()
        Ink.paper.setFill(); body.fill()
        if let d = Ink.dither(Face.size, 0xCBC5BA, { u, v in let s = (u - 0.5) * 2; return v * v * 0.38 + s * s * s * s * 0.3 - 0.04 }) { Ink.image(d, body, g, smooth: false) }
        g.restoreGState()
        Ink.c(0xFFFDF8, 0.8).setStroke(); let rim = Ink.round(body.insetBy(dx: 2, dy: 2), 24); rim.lineWidth = 2; rim.stroke()
        Ink.tray(Face.screen.insetBy(dx: -14, dy: -12), 16)
        for r in [Face.grid, Face.stepTray, Face.piano, Face.holds] { Ink.tray(r, 14) }
        Ink.tray(Face.box[.tempo]!, 9); Ink.tray(Face.vu, 6)
        // le nom, et trois brins qui se tressent
        Ink.text("TRESSE", 30, Ink.black, bold: true, kern: 5).draw(at: CGPoint(x: 28, y: 18))
        for over in [false, true] { for k in 0..<3 {
            var run: [CGPoint] = []
            func lay() {
                if run.count > 1 { for (w, c) in [(CGFloat(6), Ink.paper), (2.6, k == 1 ? Ink.orange : Ink.black)] { g.setStrokeColor(c.cgColor); g.setLineWidth(w); g.addLines(between: run); g.strokePath() } }
                run = []
            }
            for i in 0...150 {
                let a = Double(i) / 150 * 5 * .pi + Double(k) * 2 * .pi / 3
                if (sin(2 * a) >= 0) == over { run.append(CGPoint(x: 30 + CGFloat(i) * 1.02, y: 61 + CGFloat(sin(a)) * 6)) } else { lay() }
            }
            lay()
        } }
        for (t, x, w) in [("MÉLANGE", Face.mix.minX, Face.mix.width)] {
            Ink.text(t, 10, Ink.black, bold: true, kern: 2).draw(at: CGPoint(x: x + 6, y: 376))
            Ink.black.setFill(); CGRect(x: x + 6, y: 392, width: w - 12, height: 1.5).fill()
        }
        for i in 0..<16 { Ink.center(Ink.text("\(i % 4 == 0 ? "" : "")\(i + 1)", 9, i % 4 == 0 ? Ink.orange : Ink.c(0xE8E4DC, 0.45), bold: i % 4 == 0), Face.pad(0, i).midX, 386) }
        return g.makeImage()
    }

    private func draw(_ z: Zone, _ r: CGRect, _ g: CGContext) {
        let down = grabbed == z
        switch z {
        case .play:
            let on = state.playing, t = Ink.key(r, 9, down: down, on ? Ink.orange : Ink.cap), p = NSBezierPath()
            (on ? Ink.black : Ink.paper).setFill()
            if on { CGRect(x: t.midX - 7, y: t.midY - 7, width: 14, height: 14).fill() } else { p.move(to: CGPoint(x: t.midX - 7, y: t.midY - 9)); p.line(to: CGPoint(x: t.midX + 10, y: t.midY)); p.line(to: CGPoint(x: t.midX - 7, y: t.midY + 9)); p.close(); p.fill() }
        case .rec:
            let t = Ink.key(r, 9, down: down, state.rec ? Ink.orange : Ink.cap)
            (state.rec ? Ink.black : Ink.orange).setFill(); NSBezierPath(ovalIn: CGRect(x: t.midX - 8, y: t.midY - 8, width: 16, height: 16)).fill()
        case .take:
            let i = tr_take_state(), on = recorder.busy && i.phase == 2, wait = recorder.busy && i.phase == 1
            let t = Ink.key(r, 9, down: down, on ? Ink.orange : wait && Int(CACurrentMediaTime() * 4) % 2 == 0 ? Ink.c(0x9A4A12) : Ink.cap), c = on ? Ink.black : Ink.paper
            Ink.center(Ink.text("PRISE", 10.5, c, bold: true, kern: 1), t.midX, t.midY - 7)
            Ink.center(Ink.text(on ? "\(Int(i.at) + 1)" + (i.bars > 0 ? "/\(i.bars)" : "") : wait ? "ATTEND" : split ? "MIX + 8" : "WAV", 11, on ? c : Ink.c(0xE8E4DC, wait ? 1 : 0.5), bold: on), t.midX, t.midY + 9)
        case .bars:
            (bars == 0 ? Ink.cap2 : Ink.slot).setFill(); Ink.round(r, 6).fill()
            Ink.edge.setStroke(); let o = Ink.round(r.insetBy(dx: 0.5, dy: 0.5), 6); o.lineWidth = 1; o.stroke()
            Ink.center(Ink.text(Self.say(bars: bars), 10.5, Ink.orange, bold: true, kern: 0.5), r.midX, r.midY)
        case .arp:
            let on = store.project.arps[track].on, open = braid.open == .arp, t = Ink.key(r, 9, down: down || open, open ? Ink.orange : Ink.cap)
            Ink.center(Ink.text("ARP", 11, open ? Ink.black : Ink.paper, bold: true, kern: 1), t.midX, t.midY - 6)
            (on ? (open ? Ink.black : Ink.orange) : Ink.c(0x4A4540)).setFill(); NSBezierPath(ovalIn: CGRect(x: t.midX - 3, y: t.midY + 6, width: 6, height: 6)).fill()
        case .split:
            (split ? Ink.orange : Ink.slot).setFill(); Ink.round(r, 4).fill()
            Ink.edge.setStroke(); let o = Ink.round(r.insetBy(dx: 0.5, dy: 0.5), 4); o.lineWidth = 1; o.stroke()
            Ink.center(Ink.text(split ? "+ PISTES" : "MIX SEUL", 9, split ? Ink.black : Ink.c(0xE8E4DC, 0.7), bold: true, kern: 0.3), r.midX, r.midY)
        case .shelf:
            let on = braid.open == .takes, t = Ink.key(r, 6, down: down || on, on ? Ink.orange : Ink.cap)
            Ink.center(Ink.text("ÉTAGÈRE", 9.5, on ? Ink.black : Ink.paper, bold: true, kern: 0.5), t.midX, t.midY)
        case .song:
            let open = braid.open == .song, t = Ink.key(r, 5, down: down || open, open ? Ink.orange : Ink.cap)
            Ink.center(Ink.text("MORCEAU", 9.5, open ? Ink.black : store.project.song.on ? Ink.orange : Ink.paper, bold: true, kern: 0.5), t.midX, t.midY)
        case .sounds, .motifs:
            let on = braid.open == (z == .sounds ? .sounds : .motifs), t = Ink.key(r, 5, down: down || on, on ? Ink.orange : Ink.cap)
            Ink.center(Ink.text(z == .sounds ? "SONS" : "MOTIFS", 9.5, on ? Ink.black : Ink.paper, bold: true, kern: 1), t.midX, t.midY)
        case .tempo:
            let sync = state.sync
            Ink.center(Ink.text(Say.global(G.tempo, sync == 2 ? state.tempo : store.project.global[G.tempo]), 25, Ink.orange, bold: true), r.midX, r.midY - 5)
            Ink.center(Ink.text(["BPM", "ATTEND LE MIDI", "SUIT LE MIDI", "LINK"][Int(sync)], 8.5, Ink.c(0xE8E4DC, sync == 0 ? 0.55 : 0.95), kern: sync == 0 || sync == 3 ? 2 : 0.5), r.midX, r.maxY - 8)
        case .engine(let i):
            let on = i == facing, t = Ink.key(r, 6, down: down || on, on ? Ink.orange : Ink.cap)
            Ink.center(Ink.text(EngineInfo.all[i].short, 10.5, on ? Ink.black : Ink.paper, bold: on), t.midX, t.midY)
        case .pattern(let i):
            let on = i == pattern, wait = Int(state.queued) == i && Int(CACurrentMediaTime() * 4) % 2 == 0, linked = chain.count > 1 && chain.contains(i)
            let t = Ink.key(r, 7, down: down, on ? Ink.orange : wait ? Ink.c(0x9A4A12) : Ink.cap), full = !store.project.patterns[i].isEmpty
            Ink.center(Ink.text("\(i + 1)", 12, on ? Ink.black : full ? Ink.paper : Ink.c(0xE8E4DC, 0.35), bold: full), t.midX, t.midY - 5)
            if full { (on ? Ink.black : Ink.paper).setFill(); CGRect(x: t.midX - 2.5, y: t.midY + 8, width: 5, height: 5).fill() }
            if linked { Ink.orange.setFill(); CGRect(x: r.minX - (i > chain.lowerBound ? 5 : 0), y: r.maxY + 5, width: r.width + (i > chain.lowerBound ? 5 : 0), height: 3).fill() }
        case .page(let i):
            let on = i == page, used = i * 16 < lane.length
            (on ? Ink.orange : Ink.cap).setFill(); Ink.round(r, 4).fill()
            Ink.center(Ink.text("\(i + 1)", 10, on ? Ink.black : used ? Ink.paper : Ink.c(0xE8E4DC, 0.3), bold: on), r.midX, r.midY)
            if i == 0 { Ink.text("PAGE", 9, Ink.c(0xE8E4DC, 0.55), kern: 1).draw(at: CGPoint(x: 40, y: 380)) }
        case .follow:
            (follow ? Ink.orange : Ink.cap).setFill(); Ink.round(r, 4).fill()
            Ink.center(Ink.text("SUIVRE", 9.5, follow ? Ink.black : Ink.paper, bold: follow, kern: 0.5), r.midX, r.midY)
        case .vary:
            let on = braid.open == .vary
            (on ? Ink.orange : Ink.cap).setFill(); Ink.round(r, 4).fill()
            Ink.center(Ink.text("VARIER", 9.5, on ? Ink.black : Ink.paper, bold: on, kern: 0.5), r.midX, r.midY)
        case .track(let t):
            let on = t == track, q = silent(t)
            (on ? Ink.orange : Ink.cap).setFill(); Ink.round(r, 7).fill()
            Ink.text("\(t + 1)", 14, on ? Ink.black : Ink.orange, bold: true).draw(at: CGPoint(x: r.minX + 9, y: r.midY - 9))
            Ink.text(EngineInfo.all[engine(t)].short, 11.5, on ? Ink.black : Ink.c(0xE8E4DC, q ? 0.35 : 1), bold: on).draw(at: CGPoint(x: r.minX + 30, y: r.midY - 7))
        case .level: break                              // sur son calque
        case .mute(let t):
            let on = store.project.sounds[t][P.mute] > 0.5, k = Ink.key(r, 5, down: on, on ? Ink.paper : Ink.cap)
            Ink.center(Ink.text("M", 11, on ? Ink.black : Ink.c(0xE8E4DC, 0.7), bold: true), k.midX, k.midY)
        case .solo(let t):
            let on = store.solo.contains(t), k = Ink.key(r, 5, down: on, on ? Ink.orange : Ink.cap)
            Ink.center(Ink.text("S", 11, on ? Ink.black : Ink.c(0xE8E4DC, 0.7), bold: true), k.midX, k.midY)
        case .pad(let t, let k): drawPad(t, k, r)
        case .scale:
            let open = braid.open == .scale, s = store.project.scale, k = Ink.key(r, 6, down: down || open, open ? Ink.orange : Ink.cap)
            Ink.center(Ink.text(s.on ? Say.notes[s.root] : "GAMME", s.on ? 11 : 8.5, open ? Ink.black : s.on ? Ink.orange : Ink.paper, bold: true), k.midX, k.midY)
        case .lfo:
            let open = braid.open == .lfo, k = Ink.key(r, 6, down: down || open, open ? Ink.orange : Ink.cap)
            Ink.text("LFO", 9, open ? Ink.black : Ink.paper, bold: true).draw(at: CGPoint(x: k.minX + 8, y: k.midY - 6))
            for l in 0..<2 {                                // chacun avec sa forme ; allumé quand il agit
                let c = P.lfos[l], on = sound[c.amt] > 0, x = k.minX + 31 + CGFloat(l) * 20, p = NSBezierPath(), ink = open ? Ink.black : on ? Ink.orange : Ink.c(0xE8E4DC, 0.5)
                for n in 0...24 {
                    let s = Int32(sound[c.shape]), t = Double(n) / 24 * (s > 4 ? 4 : 1.25), q = CGPoint(x: x + CGFloat(n) * 0.66, y: k.midY - CGFloat(tr_lfo(s, Int32(t), t - floor(t), 3, 0)) * 4)
                    n == 0 ? p.move(to: q) : p.line(to: q)
                }
                p.lineWidth = 1.4; ink.setStroke(); p.stroke()
            }
        case .recall, .melt, .cross, .scene:
            let open = braid.open == (z == .recall ? .recall : z == .melt ? .melt : z == .cross ? .cross : .scene), k = Ink.key(r, 6, down: down || open, open ? Ink.orange : Ink.cap)
            Ink.center(Ink.text(z == .recall ? "RATTRAPER" : z == .melt ? "REFONDRE" : z == .cross ? "CROISER" : "LA SCÈNE", 9.5, open ? Ink.black : Ink.paper, bold: open), k.midX, k.midY)
        case .groove:
            let open = braid.open == .groove, k = Ink.key(r, 5, down: down || open, open ? Ink.orange : Ink.cap)
            Ink.center(Ink.text("GROOVE", 9, open ? Ink.black : store.project.sounds.allSatisfy(Groove.straight) ? Ink.paper : Ink.orange, bold: true), k.midX, k.midY)
        case .moves:
            let open = braid.open == .moves, k = Ink.key(r, 6, down: down || open, open ? Ink.orange : Ink.cap)
            Ink.center(Ink.text("MOUVEMENTS", 9, open ? Ink.black : lane.motion.isEmpty ? Ink.paper : Ink.orange, bold: true), k.midX, k.midY)
        case .wav:
            let on = facing == Waves.engine, k = Ink.key(r, 6, down: down || on, on ? Ink.orange : Ink.cap), ink = on ? Ink.black : Ink.paper, id = far ? store.project.twins[track]!.wave : store.project.waves[track], w = id.isEmpty ? nil : Waves.get(id)
            Ink.text("WAV", 10.5, ink, bold: on).draw(at: CGPoint(x: k.minX + 12, y: k.midY - 6.5))
            if let w = w {                              // son onde en petit, et son nom
                var n = Waves.title(id)
                while n.count > 1, Ink.text(n, 9, ink).size().width > 72 { n = String(n.dropLast(n.hasSuffix("…") ? 2 : 1)) + "…" }
                Ink.text(n, 9, ink).draw(at: CGPoint(x: k.minX + 48, y: k.midY - 5.5))
                for i in 0..<34 { let m = w.shape.count, v = w.shape[(i * m / 34)..<((i + 1) * m / 34)].map { max($0.high, -$0.low) }.max() ?? 0, h = max(1, CGFloat(v) * 16); ink.withAlphaComponent(on ? 1 : 0.55).setFill(); CGRect(x: k.maxX - 76 + CGFloat(i) * 2, y: k.midY - h / 2, width: 1.2, height: h).fill() }
            } else { Ink.text("glisse un son ici", 9, ink.withAlphaComponent(0.6)).draw(at: CGPoint(x: k.minX + 48, y: k.midY - 5.5)) }
        case .macro:
            let open = braid.open == .macro, on = store.aiming, live = [grabbed, hover].contains(.dial(.global(G.macro))) || macroNow > 0, k = Ink.key(r, 6, down: down || open, open ? Ink.orange : Ink.cap)
            Ink.center(Ink.text(on ? "VISER" : live ? "\(Int((macroNow * 100).rounded())) %" : "MACRO", 10.5, open ? Ink.black : store.project.macro.aims.isEmpty ? Ink.paper : Ink.orange, bold: true, kern: 1), k.midX, k.midY)
        case .chord:
            let open = braid.open == .chord, k = Ink.key(r, 6, down: down || open, open ? Ink.orange : Ink.cap)
            Ink.center(Ink.text("ACCORD", 8.5, open ? Ink.black : sound[P.chord] > 0 && !EngineInfo.drums.contains(Int(sound[P.engine])) ? Ink.orange : Ink.paper, bold: true), k.midX, k.midY)
        case .octave(let d):
            let k = Ink.key(r, 6, down: down, Ink.cap)
            Ink.center(Ink.text(d > 0 ? "+" : "−", 15, Ink.paper, bold: true), k.midX, k.midY)
        case .key(let n): drawKey(n, r)
        case .hold(let i): drawHold(i, r)
        case .when:
            guard let s = step, s.on else { break }
            (s.when == 0 ? Ink.slot : Ink.orange).setFill(); Ink.round(r, 4).fill()
            Ink.center(Ink.text(["TOUJOURS", "QUE EN FILL", "SAUF EN FILL"][s.when], 8.5, s.when == 0 ? Ink.c(0xE8E4DC, 0.7) : Ink.black, bold: true), r.midX, r.midY)
        case .dial(let d): drawDial(d, r)
        }
    }

    private func drawLevel(_ t: Int, _ r: CGRect) {
        Ink.slot.setFill(); Ink.round(r, 5).fill()
        let n = 21, w = (r.width - 8) / CGFloat(n), at = CGFloat(pulled(Aim(t: t, p: P.level), store.project.sounds[t][P.level]))
        for i in 0..<n {                            // le vumètre, sous le curseur de niveau
            let on = CGFloat(i) < levels[t] * CGFloat(n) - 0.01
            (on ? (i > 17 ? Ink.orange : Ink.paper) : Ink.cap).setFill()
            CGRect(x: r.minX + 4 + CGFloat(i) * w, y: r.minY + 7, width: w - 1.3, height: r.height - 14).fill()
        }
        Ink.orange.setFill(); Ink.round(CGRect(x: r.minX + 4 + at * (r.width - 8) - 2, y: r.minY + 2, width: 4, height: r.height - 4), 2).fill()
        if remote.learning { drawLink(.level(t), r.insetBy(dx: 4, dy: 4)) }
    }
    private func chordOf(_ s: Step, _ t: Int) -> [Int] { let p = store.project; return Chord.notes(Chord.worn(p.sounds[t], s), p.scale, on: p.heard(t, s.note) + Int(p.sounds[t][P.tune])) }
    private func drawPad(_ t: Int, _ k: Int, _ r: CGRect) {
        let i = page * 16 + k, l = store.project.patterns[pattern].lanes[t], s = l.steps[i], out = i >= l.length, mine = t == track, q = silent(t)
        let here = state.playing && positions(state)[t] == i
        if out {
            Ink.cap.setStroke(); let p = Ink.round(r.insetBy(dx: 1, dy: 1), 6); p.lineWidth = 1; p.stroke()
        } else {
            Ink.key(r, 6, down: false, here ? Ink.c(0x6B645C) : k / 4 % 2 == 0 ? Ink.cap2 : Ink.cap)
        }
        if s.on {                                       // la hauteur du remplissage : la force ; sa trame : la chance
            let c = out ? Ink.edge : q ? Ink.c(0x7A746C) : mine ? Ink.orange : Ink.paper, h = (r.height - 4) * (0.3 + 0.7 * CGFloat(s.vel) / 127)
            NSGraphicsContext.saveGraphicsState()
            Ink.round(r.insetBy(dx: 2, dy: 2), 5).addClip()
            Ink.sieve(s.prob, c).setFill()
            CGRect(x: r.minX + 2, y: r.maxY - 2 - h, width: r.width - 4, height: h).fill()
            if s.prob < 100 { c.setFill(); CGRect(x: r.minX + 2, y: r.maxY - 16, width: r.width - 4, height: 14).fill() }      // la note reste lisible
            if here { Ink.c(0xFFFFFF, 0.45).setFill(); r.fill() }
            NSGraphicsContext.restoreGraphicsState()
            let ink = Ink.black
            if engine(t) == Speech.engine, s.lock[P.morph] >= 0 {               // un pas qui parle montre son mot
                let w = Speech.word(s.lock[P.harm] >= 0 ? s.lock[P.harm] : store.project.sounds[t][P.harm], s.lock[P.morph])
                Ink.center(Ink.text(String(w.prefix(8)), w.count > 6 ? 7.5 : 9.5, ink, bold: true), r.midX, r.maxY - 10)
            } else if engine(t) == Waves.engine, case let n = Waves.cuts(store.project.sounds[t], lock: s.lock[P.harm]), n > 1 {     // une tranche montre son numéro
                Ink.center(Ink.text("\(Waves.slice(s.lock[P.morph] >= 0 ? s.lock[P.morph] : store.project.sounds[t][P.morph], of: n) + 1)", 11, ink, bold: true), r.midX, r.maxY - 10)
            } else if s.chord > 0, !EngineInfo.drums.contains(engine(t)) {      // un accord à lui : son nom, et trois notes empilées
                let n = Chord.name(s.chord, chordOf(s, t)); Ink.center(Ink.text(n, n.count > 7 ? 7.5 : n.count > 5 ? 8.5 : 9.5, ink, bold: true), r.midX, r.maxY - 10)
                ink.setFill(); Chord.stack(CGPoint(x: r.maxX - 6, y: r.maxY - 21), rolled: Chord.worn(store.project.sounds[t], s)[P.strum] > 0.005)
            } else {
                Ink.center(Ink.text(Say.note(max(0, store.project.heard(t, s.note))), 9.5, ink, bold: true), r.midX, r.maxY - 10)
                if s.strum >= 0, s.chord < 0, store.project.sounds[t][P.chord] > 0, !EngineInfo.drums.contains(engine(t)) { ink.setFill(); Chord.stack(CGPoint(x: r.maxX - 6, y: r.maxY - 21), rolled: s.strum > 0) }
            }
            ink.setFill()
            if s.ratchet > 1 { for j in 0..<s.ratchet { CGRect(x: r.minX + 6 + CGFloat(j) * 6, y: r.minY + 8, width: 4, height: 4).fill() } }
            if s.locked { let p = NSBezierPath(); p.move(to: CGPoint(x: r.maxX - 12, y: r.minY + 2)); p.line(to: CGPoint(x: r.maxX - 2, y: r.minY + 2)); p.line(to: CGPoint(x: r.maxX - 2, y: r.minY + 12)); p.close(); (mine ? Ink.paper : Ink.orange).setFill(); p.fill() }
            if s.when > 0 { Ink.center(Ink.text(s.when == 1 ? "F" : "−F", 8.5, ink, bold: true), r.minX + 9, r.maxY - 21) }
            if s.slide { Ink.line(CGPoint(x: r.minX - 5, y: r.midY + 3), CGPoint(x: r.minX + 7, y: r.midY - 3), 2.5, mine ? Ink.orange : Ink.paper) }
        }
        if mine, chosen == i { Ink.c(0xFFFFFF).setStroke(); let p = Ink.round(r.insetBy(dx: -2, dy: -2), 8); p.lineWidth = 2.5; p.stroke() }
    }

    static let holdNames = ["FILL", "ROULE", "FILTRE", "ÉCHO", "BANDE"]
    private func drawHold(_ i: Int, _ r: CGRect) {
        let on = holds(i), k = Ink.key(r, i == 0 ? 9 : 6, down: on, on ? Ink.orange : Ink.cap), ink = on ? Ink.black : Ink.paper, l = legends[1000 + i] ?? ""
        Ink.center(Ink.text(Self.holdNames[i], i == 0 ? 13 : 9.5, ink, bold: true, kern: i == 0 ? 1 : 0), k.midX, k.midY - (i == 0 ? 8 : 6))
        if stuck.contains(i) { ink.setFill(); CGRect(x: k.midX - 9, y: k.maxY - 9, width: 18, height: 3).fill() }        // verrouillée
        else { Ink.center(Ink.text(l, i == 0 ? 10 : 8.5, ink.withAlphaComponent(0.55), bold: true), k.midX, k.midY + (i == 0 ? 14 : 8)) }
    }

    private func drawKey(_ n: Int, _ r: CGRect) {
        let note = 12 * (octave + 1) + n, black = Face.blackIn.contains(n % 12)
        let held = heard(state) >= 0 ? chordKeys(heard(state)).contains(note) : sounding.values.contains { $0.0 == track && chordKeys($0.1).contains(note) }, marked = step.map { $0.on && $0.note == note } ?? false
        if note > 127 { return }
        let outside = store.project.heard(track, note) != note        // hors de la gamme : la touche joue sa voisine
        let k = Ink.key(r, 4, down: held, held || marked ? Ink.orange : black ? Ink.slot : outside ? Ink.c(0x8C867C) : Ink.paper)
        let ink = held || marked ? Ink.black : black ? Ink.c(0xE8E4DC, outside ? 0.25 : 0.7) : Ink.c(0x0A0A0A, 0.6)
        if black, store.project.scaled(track), !outside { (held || marked ? Ink.black : Ink.orange).setFill(); NSBezierPath(ovalIn: CGRect(x: k.midX - 2.5, y: k.minY + 5, width: 5, height: 5)).fill() }
        if let l = legends[n] { Ink.center(Ink.text(l, 10, ink, bold: true), k.midX, k.maxY - (n % 12 == 0 ? 24 : 12)) }
        if n % 12 == 0 { Ink.center(Ink.text("DO\(octave + n / 12)", 8.5, ink), k.midX, k.maxY - 9) }
    }

    /// Le nom d'un bouton : sur un WAV, ceux qui changent de rôle le disent.
    private func title(_ d: Dial) -> String {
        guard case .param(let p) = d, facing == Waves.engine else { return spec(d).name }
        if value(.param(P.grain)) > 0.5 { return [P.harm: "DISPERSION", P.timbre: "TAILLE", P.morph: "ENDROIT", P.aux: "ENVERS"][p] ?? spec(d).name }
        return [P.harm: "DÉCOUPE", P.timbre: "LONGUEUR", P.morph: Waves.cuts(value(.param(P.harm))) > 1 ? "TRANCHE" : "DÉPART", P.aux: "ENVERS"][p] ?? spec(d).name
    }
    private func drawDial(_ d: Dial, _ r: CGRect) {
        let k = spec(d), v = shown(d), dark: Bool, small = r.width < 30
        if case .step = d { dark = true } else { dark = false }
        let dead = dark && step == nil, ink = dark ? Ink.paper : Ink.black, live = grabbed == .dial(d) || hover == .dial(d), lock = locked(d)
        let c = CGPoint(x: r.midX, y: r.midY), rad = r.width / 2
        // au repos le nom, sous la main la valeur
        let show = live && !dead, name = show ? say(d, v) : title(d)
        let size: CGFloat = small ? 8 : rad > 30 ? 11.5 : rad > 18 ? 9.5 : 8.5
        let big = d == .global(G.macro)                 // son nom et sa valeur sont sur sa touche, au-dessus
        if !big { Ink.center(Ink.text(name, show && !small ? size + 1 : size, show && !dark ? Ink.c(0xB84A00) : show ? Ink.orange : ink.withAlphaComponent(dead ? 0.3 : 1), bold: true, kern: small || rad < 30 ? 0 : 1), c.x, r.minY - (small ? 8 : rad > 30 ? 16 : 12)) }
        if Face.isSwitch(d) {
            let b = CGRect(x: c.x - 17, y: c.y - 9, width: 34, height: 18), on = v > 0.5 && !dead
            (on ? Ink.orange : dark ? Ink.slot : Ink.tray).setFill(); Ink.round(b, 9).fill()
            Ink.paper.withAlphaComponent(dead ? 0.25 : 1).setFill(); NSBezierPath(ovalIn: CGRect(x: on ? b.maxX - 16 : b.minX + 2, y: b.minY + 2, width: 14, height: 14)).fill()
            return
        }
        let f = CGFloat((v - k.low) / (k.high - k.low)), a = 135 + 270 * f, zero: CGFloat = k.bipolar ? 270 : 135
        func arc(_ from: CGFloat, _ to: CGFloat, _ color: NSColor, _ w: CGFloat) {
            let p = NSBezierPath(); p.appendArc(withCenter: c, radius: rad + (small ? 0 : 1), startAngle: min(from, to), endAngle: max(from, to)); p.lineWidth = w; color.setStroke(); p.stroke()
        }
        let w: CGFloat = small ? 2.5 : rad > 30 ? 5 : 3.5
        arc(135, 405, ink.withAlphaComponent(0.18), w)
        if !dead, abs(a - zero) > 0.5 { arc(zero, a, lock ? Ink.c(dark ? 0xFFFFFF : 0x0A0A0A) : Ink.orange, w) }
        let b = r.insetBy(dx: small ? 3.5 : 5, dy: small ? 3.5 : 5)
        Ink.c(0x0A0A0A, 0.25).setFill(); NSBezierPath(ovalIn: b.offsetBy(dx: 0, dy: 3)).fill()
        (dead ? Ink.slot : Ink.tray).setFill(); NSBezierPath(ovalIn: b).fill()
        (dead ? Ink.tray : big ? Ink.orange : Ink.cap).setFill(); NSBezierPath(ovalIn: b.insetBy(dx: b.width * 0.12, dy: b.width * 0.12)).fill()
        guard !dead else { return }
        let u = CGPoint(x: cos(a * .pi / 180), y: sin(a * .pi / 180)), o = b.width / 2
        Ink.line(CGPoint(x: c.x + u.x * o * 0.35, y: c.y + u.y * o * 0.35), CGPoint(x: c.x + u.x * o * 0.95, y: c.y + u.y * o * 0.95), small ? 2 : rad > 30 || big ? 4 : 3, lock ? Ink.paper : big ? Ink.black : Ink.orange)
        if big, store.project.patterns[pattern].ride != nil { Ink.black.setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - 3.5, y: c.y - 3.5, width: 7, height: 7)).fill() }
        // l'arrivée que MACRO lui donne : un cran sur le bord ; et pendant qu'on vise, un cercle autour de ce qui peut l'être
        var aim: Aim?
        if case .param(let p) = d { aim = Aim(t: track, p: p) } else if case .global(let g) = d { aim = Aim(t: Aim.general, p: g) }
        if let aim = aim, aim.possible {
            if let to = store.project.macro.aims[aim] {
                let z = (135 + 270 * CGFloat((to - k.low) / (k.high - k.low))) * .pi / 180, i = rad - 1, j = rad + (small ? 4 : 6)
                Ink.line(CGPoint(x: c.x + cos(z) * i, y: c.y + sin(z) * i), CGPoint(x: c.x + cos(z) * j, y: c.y + sin(z) * j), small ? 2 : 3, Ink.black)
            }
            if store.aiming { let o = NSBezierPath(ovalIn: r.insetBy(dx: -5, dy: -5)); o.lineWidth = 1.5; o.setLineDash([3, 3], count: 2, phase: 0); Ink.c(0xC2410C).setStroke(); o.stroke() }
        }
        if case .param(let p) = d, lane.motion[p] != nil { let e: CGFloat = small ? 2 : 3; Ink.orange.setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - e, y: c.y - e, width: 2 * e, height: 2 * e)).fill() }       // il bouge tout seul
    }

    /// Une onde qui s'éteint, passée dans BROYER et BÉGAYER tels qu'ils sont réglés en ce moment.
    private func drawBroken() {
        let r = Face.broken, crush = shown(.param(P.crush)), cut = Int(shown(.param(P.stutter)).rounded()), on = crush > 0.003 || cut > 0
        Ink.c(0x0A0A0A).setFill(); Ink.round(r, 6).fill()
        let a = r.insetBy(dx: 6, dy: 6), n = 88, loops = [1, 2, 3, 4, 5, 6, 8, 11][max(0, min(7, cut))]; var keep: Float = 1, levels: Float = 1; tr_crush(crush, &keep, &levels)
        let hold = crush > 0.003 ? max(1, Int((Float(n) / 88 * (1 + 11 * crush)).rounded())) : 1, rungs = CGFloat(crush > 0.003 ? max(2, 14 - 12 * crush) : 200), p = NSBezierPath(); var last: CGPoint?
        for i in 0...n {
            let j = i / hold * hold + hold / 2, x = Double(j) / Double(n), u = cut > 0 ? (x * Double(loops)).truncatingRemainder(dividingBy: 1) / Double(loops) * 1.6 : x
            let w = CGFloat(exp(-2.6 * u) * sin(u * 2 * .pi * 5)), v = (w * rungs).rounded() / rungs, q = CGPoint(x: a.minX + a.width * CGFloat(i) / CGFloat(n), y: a.midY - v * a.height / 2)
            if let l = last { if hold > 1, l.y != q.y { p.line(to: CGPoint(x: q.x, y: l.y)) }; p.line(to: q) } else { p.move(to: q) }
            last = q
        }
        p.lineWidth = 1.4; p.lineJoinStyle = .round; (on ? Ink.orange : Ink.c(0xE8E4DC, 0.35)).setStroke(); p.stroke()
        if cut > 0 { for i in 1..<loops { Ink.c(0xE8E4DC, 0.3).setFill(); CGRect(x: a.minX + a.width * CGFloat(i) / CGFloat(loops), y: a.minY, width: 0.8, height: a.height).fill() } }
    }
    private func drawStepTitle() {
        let r = Face.stepTray, s = step
        let t = chosen.map { "PAS \($0 + 1) · " + (s!.on ? Say.note(max(0, store.project.heard(track, s!.note))) + (s!.chord > 0 && !EngineInfo.drums.contains(engine(track)) ? " · " + Chord.name(s!.chord, chordOf(s!, track)) : "") : "vide") } ?? "AUCUN PAS CHOISI"
        Ink.text(t, 10, s == nil ? Ink.c(0xE8E4DC, 0.4) : Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: r.minX + 14, y: r.minY + 8))
    }
    private func drawVU() {
        let r = Face.vu.insetBy(dx: 8, dy: 6), n = 14, h = r.height / CGFloat(n), w = (r.width - 5) / 2
        for c in 0..<2 { for i in 0..<n {
            let on = CGFloat(i) < levels[8 + c] * CGFloat(n) - 0.01
            (on ? (i > 11 ? Ink.orange : Ink.paper) : Ink.cap).setFill()
            CGRect(x: r.minX + CGFloat(c) * (w + 5), y: r.maxY - CGFloat(i + 1) * h, width: w, height: h - 1.2).fill()
        } }
    }

    private func hint(_ z: Zone) -> String {
        switch z {
        case .play: return "LECTURE — espace"
        case .rec: return "REC — retour : en lecture, le clavier s'écrit dans les pas, et les boutons de piste qu'on tourne écrivent leur mouvement dans le motif"
        case .take: return bars == 0 ? "PRISE — part sur une mesure, et finit la mesure au second clic" : "PRISE — enregistre \(bars) mesure\(bars > 1 ? "s" : "") pile, en WAV ; en lecture, part à la mesure suivante"
        case .bars: return "MESURES de la prise : \(bars == 0 ? "libre" : "\(bars)") — glisser de haut en bas, ou clic pour choisir"
        case .arp: return "ARP — l'arpégiateur de la piste \(track + 1) · Majuscule-clic ou clic droit : marche, arrêt"
        case .split: return split ? "MIX + PISTES — la prise garde aussi un fichier par piste ; clic : le mélange seul" : "MIX SEUL — clic : garder aussi un fichier par piste"
        case .shelf: return "ÉTAGÈRE — les prises : écouter, renommer, tirer vers un autre logiciel"
        case .sounds: return "SONS — \(Presets.families.reduce(0) { $0 + $1.presets.count }) presets par famille, et les tiens"
        case .motifs: return "MOTIFS — \(Motifs.families.reduce(0) { $0 + $1.motifs.filter(\.whole).count }) ensembles pour les huit pistes, \(Motifs.families.reduce(0) { $0 + $1.motifs.filter { !$0.whole }.count }) parties pour la piste choisie, et les tiens"
        case .song: return "MORCEAU — poser les motifs dans l'ordre, avec leurs tours et leurs pistes muettes · Majuscule-clic : le jouer, ou non"
        case .vary: return "VARIER — des versions voisines du motif \(pattern + 1), à écouter d'un clic · l'original reste là"
        case .chord: return "ACCORD — piste \(track + 1) : " + Say.param(P.chord, sound[P.chord], engine: 0) + " · chaque note joue un accord de la gamme, chaque pas peut avoir le sien · Majuscule-clic : marche, arrêt"
        case .recall: return "RATTRAPER — ce que tu viens de jouer, même sans REC, posé dans le motif · ⌘Y : tout de suite"
        case .melt: return "REFONDRE — des pistes du motif deviennent un WAV, à découper, étirer ou mettre en GRAIN"
        case .cross: return "CROISER — glisser du son de la piste vers un autre, et s'arrêter entre les deux"
        case .scene: return "LA SCÈNE — motifs et coupures en grand : tout part ensemble, au début de la mesure"
        case .groove: return "GROOVE — chaque piste traîne, pousse ou balance à sa façon · " + (Groove.worn(store.project).map { Groove.all[$0].name } ?? "réglé à la main")
        case .moves: return "MOUVEMENTS — les boutons qui bougent dans ce motif, sur la piste \(track + 1) · REC et lecture, puis tourne un bouton"
        case .wav: return "WAV — " + (store.project.waves[track].isEmpty ? "un son à toi sur la piste \(track + 1) : glisse un fichier sur la façade, ou une prise depuis l'étagère" : Waves.title(store.project.waves[track]) + " · le découper, le retourner, poser ses tranches sur les pas")
        case .macro: return "MACRO — un seul bouton en tourne plusieurs : douze macros prêtes, ou la tienne · Majuscule-clic : viser des boutons"
        case .lfo: return "LFO — les deux LFO de la piste \(track + 1) : leur forme, leur vitesse, ce qu'ils font bouger · les trois boutons du dessus règlent le premier"
        case .scale: return "GAMME — " + (store.project.scale.on ? store.project.scale.name : "arrêtée") + " · accorde les pistes mélodiques entre elles · Majuscule-clic ou clic droit : marche, arrêt"
        case .tempo: return "TEMPO — glisser de haut en bas ; Majuscule : plus fin"
        case .engine(let i): let e = EngineInfo.all[i]; return "\(e.name) — H : \(e.h) · T : \(e.t) · M : \(e.m)"
        case .pattern(let i): return "MOTIF \(i + 1) — clic : à la mesure suivante · Majuscule-clic : enchaîner jusqu'ici · clic droit : garder, copier, coller, vider"
        case .page(let i): return "PAGE \(i + 1) — les pas \(i * 16 + 1) à \(i * 16 + 16)"
        case .follow: return "SUIVRE — la page tourne avec la lecture"
        case .track(let t): return "PISTE \(t + 1) — \(EngineInfo.all[engine(t)].name) · clic droit : garder, semer, décaler, copier, vider"
        case .mute(let t): return "MUET — piste \(t + 1) (Majuscule-\(t + 1))"
        case .solo(let t): return "SOLO — piste \(t + 1) · Majuscule-clic : en ajouter une"
        case .level(let t): return "NIVEAU — piste \(t + 1) : \(Say.percent(store.project.sounds[t][P.level]))"
        case .pad: return "PAS — clic : poser, ôter · glisser en hauteur : force · clic droit : choisir et régler · Option-clic : fin de la piste ici"
        case .octave: return "OCTAVE — \(legends.isEmpty ? "" : "les deux premières touches de la rangée du bas")"
        case .hold(let i):
            return Self.holdNames[i] + " — tenir : " + ["les pas de FILL jouent, les pas au hasard jouent tous, et les percussions remplissent les trous", "répète en boucle, de plus en plus serré", "coupe les aigus peu à peu", "jette tout dans l'écho, sauf les kicks", "ralentit la bande jusqu'à l'arrêt"][i] + " · Majuscule : verrouille"
        case .when: return step?.on == true ? "QUAND JOUE CE PAS — clic : toujours, seulement pendant FILL, ou jamais pendant FILL" : ""
        case .key(let n): return Say.note(min(127, 12 * (octave + 1) + n)) + (chosen == nil ? "" : " — devient la note du pas choisi")
        case .dial(let d):
            let k = spec(d)
            var h = k.hint
            if d == .global(G.macro) { let m = store.project.macro; h = m.aims.isEmpty ? "il ne tourne encore rien · clique son nom pour choisir" : (m.name.isEmpty ? "" : m.name + " : ") + "il tourne \(m.aims.count) bouton\(m.aims.count > 1 ? "s" : "") · REC et lecture : son tracé s'écrit" }
            if case .param(let p) = d {
                let e = EngineInfo.all[facing]
                if p < 3 { h = [e.h, e.t, e.m][p] }
                if facing == Waves.engine {
                    if [P.color, P.timbreAmt, P.morphAmt].contains(p) { h = "sans effet sur un WAV" }
                    if p == P.aux { h = "fond le son vers le même, joué à l'envers" }; if p == P.hold { h = "la part choisie tourne en boucle tant que dure la note" }; if p == P.decay { h = "à fond : le son va jusqu'à son bout ; moins : il s'éteint avant" }
                }
                if EngineInfo.enveloped(facing), p == P.decay || p == P.color || p == P.hold { h = p == P.decay ? "ce moteur a sa propre enveloppe ; DECAY règle ici celle des ENV" : "sans effet : ce moteur a sa propre enveloppe" }
                if p < 4, chosen != nil { h += locked(d) ? " · VERROU sur ce pas, clic droit : l'ôter" : " · tourner : verrouille ce pas" }
                else if store.project.macro.aims[Aim(t: track, p: p)] != nil, macroNow > 0 { h += " · MACRO le tire vers son arrivée" }
                else if lane.motion[p] != nil { h += " · il bouge dans ce motif, clic droit : voir ou effacer" }
            }
            return "\(title(d)) \(say(d)) — \(h)"
        }
    }
    private func drawCaption() {
        let y = captionBox.minY + 9, learn = !remote.learning ? nil : remote.target != nil ? "Tourne maintenant le bouton de ton contrôleur, ou appuie sur sa touche" : "LIAISONS MIDI · clique un réglage, puis tourne un bouton · clic droit : options · Échap : finir"
        let s = said?.0 ?? learn ?? hover.map(hint)
        var x = captionBox.maxX - 10
        /// Une étiquette cliquable, posée de droite à gauche.
        func tag(_ title: String, _ text: String) -> CGRect {
            var n = text
            while n.count > 1, Ink.text(n, 11.5, Ink.paper).size().width > 150 { n = String(n.dropLast(n.hasSuffix("…") ? 2 : 1)) + "…" }
            let a = Ink.text(title, 9.5, Ink.orange, bold: true, kern: 1), b = Ink.text(n + " ▾", 11.5, Ink.c(0xE8E4DC)), w = a.size().width + b.size().width + 24
            let r = CGRect(x: x - w, y: y - 4, width: w, height: 22)
            Ink.cap.setFill(); Ink.round(r, 6).fill()
            a.draw(at: CGPoint(x: r.minX + 8, y: y + 1)); b.draw(at: CGPoint(x: r.minX + 14 + a.size().width, y: y))
            x = r.minX - 8
            return r
        }
        outputBox = tag("SORTIE", ports.output); midiBox = tag("MIDI", ports.midi); clockBox = tag("HORLOGE", ports.clock)
        (midiLamp ? Ink.orange : Ink.edge).setFill(); NSBezierPath(ovalIn: CGRect(x: x - 10, y: y + 3, width: 8, height: 8)).fill()
        x -= 18
        if let p = problem { let t = Ink.text(p, 11.5, Ink.orange, bold: true); t.draw(at: CGPoint(x: x - t.size().width, y: y)); x -= t.size().width + 8 }
        var left = s ?? "Espace : lecture · 1 à 8 : pistes · rangée du milieu : piano · clic droit sur un pas : le régler"
        while left.count > 1, Ink.text(left, 11.5, Ink.paper).size().width > x - 20 { left = String(left.dropLast(left.hasSuffix("…") ? 2 : 1)) + "…" }
        Ink.text(left, 11.5, Ink.c(0xE8E4DC, s == nil ? 0.5 : 0.95)).draw(at: CGPoint(x: 10, y: y))
    }
}
