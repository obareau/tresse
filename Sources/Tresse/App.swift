import AppKit
import CTresse
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, NSMenuDelegate {
    private let store = Store(), audio = Audio(), midi = MIDI()
    private var window: NSWindow!, machine: Machine!
    private var lastSave = 0.0, lampUntil = 0.0, midiSeen = 0, waiting: URL?

    func applicationDidFinishLaunching(_ n: Notification) {
        tr_boot()
        store.load()
        machine = Machine(store: store)
        machine.onTick = { [weak self] in self?.housekeeping() }
        machine.outputMenu = { [weak self] in let m = NSMenu(title: "Sortie"); self?.menuNeedsUpdate(m); return m }
        machine.midiMenu = { [weak self] in let m = NSMenu(title: "MIDI"); self?.menuNeedsUpdate(m); return m }
        machine.clockMenu = { [weak self] in let m = NSMenu(title: "Horloge"); self?.menuNeedsUpdate(m); return m }
        midi.onControl = { [weak self] in self?.machine.remote.receive($0, $1, $2) }
        midi.tempo = { [weak self] in self?.store.project.global[G.tempo] ?? 120 }
        machine.takes.output = { [weak self] in self?.audio.device?.uid }
        machine.onTrack = { [weak self] in self?.midi.selected = $0 }
        let room = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900), d = Machine.design
        let s = min(1, room.width * 0.96 / d.width, (room.height - 40) * 0.98 / d.height)
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: d.width * s, height: d.height * s), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Tresse"
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = Ink.black
        window.titlebarAppearsTransparent = true
        window.contentAspectRatio = d
        window.contentMinSize = CGSize(width: d.width * 0.5, height: d.height * 0.5)
        window.contentView = machine
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("machine")
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(machine)
        NSApp.activate(ignoringOtherApps: true)
        audio.start()
        midi.start()
        if let u = waiting { open(u) }
        if audio.muted, ProcessInfo.processInfo.environment["TRESSE_PLAY"] == "1" { _ = tr_pattern(2, 3); _ = tr_play(true) }     // essai muet
    }
    private func housekeeping() {
        let now = CACurrentMediaTime(), c = midi.count
        if c != midiSeen { midiSeen = c; lampUntil = now + 0.08 }
        machine.midiLamp = now < lampUntil
        machine.ports = (midi.label, audio.label, midi.clockLabel)
        guard now - lastSave > 2 else { return }
        lastSave = now
        store.save()
        if let p = store.problem ?? audio.problem ?? midi.problem { machine.problem = p } else if machine.recorder.busy { machine.problem = nil }
    }
    func windowDidResignKey(_ n: Notification) { machine.releaseAll() }
    func windowShouldClose(_ w: NSWindow) -> Bool { NSApp.terminate(nil); return false }
    func windowWillReturnUndoManager(_ w: NSWindow) -> UndoManager? { store.undo }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }

    /// La musique en cours est gardée sans rien demander, sauf si le disque refuse.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        machine.releaseAll()
        machine.recorder.stop()
        if !store.save() {
            let a = NSAlert()
            a.messageText = "La musique en cours n'a pas pu être écrite sur le disque."
            a.informativeText = store.problem ?? ""
            a.addButton(withTitle: "Rester"); a.addButton(withTitle: "Quitter quand même")
            if a.runModal() == .alertFirstButtonReturn { return .terminateCancel }
        }
        audio.stop(); midi.stop()
        return .terminateNow
    }

    // MARK: projets

    private static let type = UTType(filenameExtension: "tresse") ?? .json
    private static let attic = Store.folder.appendingPathComponent("Anciens", isDirectory: true)
    /// Avant d'en ouvrir un autre, le projet en cours part au grenier : rien ne se perd.
    private func swap(_ p: Project) {
        let old = store.project
        if old != Factory.project, old != Project(), old != p {
            do {
                let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH'h'mm ss"
                try FileManager.default.createDirectory(at: Self.attic, withIntermediateDirectories: true)
                let name = Recorder.clean(old.name.isEmpty ? "Sans nom" : old.name)
                try old.encoded().write(to: Self.attic.appendingPathComponent("\(name) \(f.string(from: Date())).tresse"), options: .atomic)
            } catch {
                let a = NSAlert(); a.messageText = "Le projet en cours n'a pas pu être mis de côté."; a.informativeText = error.localizedDescription + "\nIl reste ouvert."
                a.runModal(); return
            }
        }
        _ = tr_play(false)
        store.replace(p)
        machine.reset()
    }
    private func open(_ u: URL) {
        do { let d = try Data(contentsOf: u), p = try Project(data: d); try Waves.unpack(Project.cargo(d)); swap(p); NSDocumentController.shared.noteNewRecentDocumentURL(u) } catch {
            let a = NSAlert(); a.messageText = "Impossible d'ouvrir « \(u.lastPathComponent) »."; a.informativeText = error.localizedDescription; a.runModal()
        }
    }
    func application(_ a: NSApplication, open urls: [URL]) { guard let u = urls.first else { return }; if machine == nil { waiting = u } else { open(u) } }
    @objc func newProject() { swap(Project()) }
    @objc func firstProject() { swap(Factory.project) }
    @objc func openProject() {
        let p = NSOpenPanel(); p.allowedContentTypes = [Self.type]
        p.beginSheetModal(for: window) { [weak self] r in if r == .OK, let u = p.url { self?.open(u) } }
    }
    @objc func saveProject() {
        let p = NSSavePanel(); p.allowedContentTypes = [Self.type]
        p.nameFieldStringValue = store.project.name.isEmpty ? "Sans nom" : Recorder.clean(store.project.name)
        p.beginSheetModal(for: window) { [weak self] r in
            guard let self, r == .OK, let u = p.url else { return }
            self.store.edit { $0.name = u.deletingPathExtension().lastPathComponent }
            do { try self.store.project.encoded(carrying: true).write(to: u, options: .atomic); self.machine.tell("Projet enregistré : \(u.lastPathComponent)") } catch {
                let a = NSAlert(); a.messageText = "Le projet n'a pas pu être enregistré."; a.informativeText = error.localizedDescription; a.runModal()
            }
        }
    }
    @objc func showAttic() { try? FileManager.default.createDirectory(at: Self.attic, withIntermediateDirectories: true); NSWorkspace.shared.open(Self.attic) }
    @objc func showTakes() { machine.openFolder() }
    @objc func chooseTakes() { machine.chooseFolder() }
    @objc func undoIt() { store.undo.undo(); machine.needsDisplay = true }
    @objc func redoIt() { store.undo.redo(); machine.needsDisplay = true }
    @objc func shelf() { machine.toggleShelf() }
    @objc func take() { machine.toggleTake() }
    @objc func split() { machine.toggleSplit() }
    @objc func sounds() { machine.toggleSounds() }
    @objc func soundAfter() { machine.next(1) }
    @objc func soundBefore() { machine.next(-1) }
    @objc func arp() { machine.toggleArpPanel() }
    @objc func arpOn() { machine.toggleArp() }
    @objc func motifs() { machine.toggleMotifs() }
    @objc func buildSong() { machine.buildSong() }
    @objc func propose() { machine.propose() }
    @objc func chords() { machine.toggleChordPanel() }
    @objc func recallNow() { machine.recallNow() }
    @objc func recallPanel() { machine.toggleRecall() }
    @objc func meltPanel() { machine.toggleMelt() }
    @objc func cross() { machine.toggleCross() }
    @objc func stage() { machine.toggleScene() }
    @objc func groove() { machine.toggleGroove() }
    @objc func moves() { machine.toggleMovesPanel() }
    @objc func wav() { machine.toggleWavPanel() }
    @objc func chooseWav() { machine.chooseWav() }
    @objc func macro() { machine.toggleMacroPanel() }
    @objc func keepMacro() { machine.keepMacro() }
    @objc func aim() { machine.toggleAiming() }
    @objc func wipeMoves() { machine.wipeMoves() }
    @objc func vary() { machine.toggleVaryPanel() }
    @objc func lfo() { machine.toggleLfoPanel() }
    @objc func scale() { machine.toggleScalePanel() }
    @objc func song() { machine.toggleSongPanel() }
    @objc func songTake() { machine.recordSong() }
    @objc func keepPart() { machine.keepPart() }
    @objc func showMine() { try? FileManager.default.createDirectory(at: Motifs.folder, withIntermediateDirectories: true); NSWorkspace.shared.open(Store.folder) }
    @objc func keepMotif() { machine.keepMotif() }
    @objc func keepSound() { machine.keepSound() }

    // MARK: menus

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ title: String, _ a: Selector?, _ on: Bool, _ what: Any?) {
            let i = NSMenuItem(title: title, action: a, keyEquivalent: ""); i.target = self; i.representedObject = what; i.state = on ? .on : .off; m.addItem(i)
        }
        if m.title == "Sortie" {
            let all = Device.all()
            add("Suivre la sortie du Mac" + (Device.standard().map { " (\($0.name))" } ?? ""), #selector(chooseOutput), audio.chosen == nil, nil)
            m.addItem(.separator())
            for d in all { add(d.name, #selector(chooseOutput), audio.chosen == d.uid, d.uid) }
            if let c = audio.chosen, !all.contains(where: { $0.uid == c }) { add("Sortie choisie, débranchée", #selector(chooseOutput), true, c) }
        } else if m.title == "Horloge" {
            add("Interne : le tempo de Tresse", #selector(chooseSync), midi.sync == .own, MIDI.Sync.own.rawValue)
            add("Suivre l'horloge MIDI reçue", #selector(chooseSync), midi.sync == .midi, MIDI.Sync.midi.rawValue)
            let n = Int(tr_link_peers())
            add("Ableton Link" + (midi.sync != .link ? "" : n == 0 ? " (personne d'autre)" : n == 1 ? " (1 autre app)" : " (\(n) autres apps)"), #selector(chooseSync), midi.sync == .link, MIDI.Sync.link.rawValue)
            m.addItem(.separator())
            add("Link : partager le départ et l'arrêt", #selector(toggleStart), midi.shareStart, nil)
            add("Envoyer l'horloge MIDI", #selector(toggleClock), midi.sendClock, nil)
            m.addItem(.separator())
            add(midi.sync == .midi ? "L'horloge suivie n'est pas renvoyée" : "L'horloge part vers la sortie MIDI, avec départ et arrêt", nil, false, nil)
        } else {
            let all = midi.sources(), r = machine.remote
            add(r.learning ? "Finir de relier" : "Relier un contrôleur…", #selector(learn), r.learning, nil)
            add("Les boutons attendent la valeur affichée", #selector(soften), r.soft, nil)
            if !r.links.isEmpty { add(r.links.count == 1 ? "Oublier la liaison…" : "Oublier les \(r.links.count) liaisons…", #selector(forgetLinks), false, nil) }
            m.addItem(.separator())
            add("ENTRÉE", nil, false, nil)
            var id: Int32?
            if case .one(let i, let n) = midi.choice { id = i; if !all.contains(where: { $0.id == i }) { add(n + " (débranchée)", #selector(chooseInput), true, midi.choice) } }
            add("Toutes les entrées", #selector(chooseInput), midi.choice == .all, MIDI.Choice.all)
            add("Aucune entrée", #selector(chooseInput), midi.choice == .none, MIDI.Choice.none)
            m.addItem(.separator())
            for s in all { add(s.name, #selector(chooseInput), s.id == id, MIDI.Choice.one(s.id, s.name)) }
            m.addItem(.separator())
            add("SORTIE", nil, false, nil)
            let outs = midi.destinations()
            var to: Int32?
            if case .one(let i, let n) = midi.out { to = i; if !outs.contains(where: { $0.id == i }) { add(n + " (débranchée)", #selector(chooseExit), true, midi.out) } }
            add("Port « Tresse » seul, pour les autres apps", #selector(chooseExit), midi.out == .all, MIDI.Choice.all)
            add("Aucune sortie", #selector(chooseExit), midi.out == .none, MIDI.Choice.none)
            for s in outs { add(s.name, #selector(chooseExit), s.id == to, MIDI.Choice.one(s.id, s.name)) }
            add("Envoyer l'horloge MIDI", #selector(toggleClock), midi.sendClock, nil)
            m.addItem(.separator())
            add("Canaux 1 à 8 : pistes 1 à 8 ; les autres : la piste choisie", nil, false, nil)
            add("NIVEAU à zéro : la piste ne joue que dehors ; muette, elle n'envoie rien", nil, false, nil)
        }
    }
    @objc func learn() { machine.toggleLearning() }
    @objc func soften() { machine.remote.soft.toggle() }
    @objc func forgetLinks() {
        let a = NSAlert(), n = machine.remote.links.count
        a.messageText = n == 1 ? "Oublier la liaison MIDI ?" : "Oublier les \(n) liaisons MIDI ?"
        a.informativeText = "Les boutons de ton contrôleur ne régleront plus rien. Cela ne s'annule pas."
        a.addButton(withTitle: "Oublier"); a.addButton(withTitle: "Garder")
        if a.runModal() == .alertFirstButtonReturn { machine.remote.forgetAll() }
    }
    @objc func chooseOutput(_ i: NSMenuItem) { audio.chosen = i.representedObject as? String; lastSave = 0 }
    @objc func chooseInput(_ i: NSMenuItem) { if let c = i.representedObject as? MIDI.Choice { midi.choice = c; lastSave = 0 } }

    @objc func chooseExit(_ i: NSMenuItem) { if let c = i.representedObject as? MIDI.Choice { midi.out = c; lastSave = 0 } }
    @objc func chooseSync(_ i: NSMenuItem) { if let r = i.representedObject as? String, let s = MIDI.Sync(rawValue: r), s != midi.sync { midi.sync = s } }
    @objc func toggleClock() { midi.sendClock.toggle() }
    @objc func toggleStart() { midi.shareStart.toggle() }

    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        switch i.action {
        case #selector(undoIt): i.title = store.undo.undoMenuItemTitle; return store.undo.canUndo
        case #selector(redoIt): i.title = store.undo.redoMenuItemTitle; return store.undo.canRedo
        case #selector(sounds): i.title = machine.braid.open == .sounds ? "Revenir à la tresse" : "Parcourir les sons"
        case #selector(motifs): i.title = machine.braid.open == .motifs ? "Revenir à la tresse" : "Parcourir les motifs"
        case #selector(split): i.state = machine.split ? .on : .off
        case #selector(take): i.title = !machine.recorder.busy ? "Enregistrer une prise" : "Arrêter la prise"
        default: break
        }
        return true
    }
    @objc func about() {
        let t = "Groovebox à huit voix. Les oscillateurs sont ceux de Plaits, d'Emilie Gillet (Mutable Instruments), sous licence MIT ; la réverbération vient de Rings. Synchronisation par Ableton Link, sous GPL. Sans lien avec Mutable Instruments ni Ableton.\nLogiciel libre : code de Tresse sous licence MIT, app complète sous GPL v2 ou plus récente."
        NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])])
    }

    static func menu(_ target: AppDelegate) -> NSMenu {
        let bar = NSMenu()
        @discardableResult func sub(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: title), i = NSMenuItem(); items.forEach(m.addItem); i.submenu = m; bar.addItem(i); return m
        }
        func item(_ t: String, _ a: Selector, _ k: String = "", mine: Bool = true) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); if mine { i.target = target }; return i }
        sub("Tresse", [item("À propos de Tresse", #selector(about)), .separator(), item("Masquer Tresse", #selector(NSApplication.hide(_:)), "h", mine: false), .separator(),
                       item("Quitter Tresse", #selector(NSApplication.terminate(_:)), "q", mine: false)])
        sub("Projet", [item("Nouveau", #selector(newProject), "n"), item("Ouvrir…", #selector(openProject), "o"), item("Enregistrer sous…", #selector(saveProject), "s"), .separator(),
                       item("Reprendre le projet de départ", #selector(firstProject)), item("Montrer les projets remplacés", #selector(showAttic)), .separator(),
                       item("Enregistrer une prise", #selector(take), "r"), item("Garder aussi chaque piste", #selector(split)), item("Étagère des prises", #selector(shelf), "R"), item("Ouvrir le dossier des prises", #selector(showTakes)), item("Choisir le dossier des prises…", #selector(chooseTakes))])
        sub("Édition", [item("Annuler", #selector(undoIt), "z"), item("Rétablir", #selector(redoIt), "Z")])
        let after = item("Suivant", #selector(soundAfter), String(UnicodeScalar(NSDownArrowFunctionKey)!)), before = item("Précédent", #selector(soundBefore), String(UnicodeScalar(NSUpArrowFunctionKey)!))
        sub("Son", [item("Parcourir les sons", #selector(sounds), "b"), after, before, .separator(), item("Régler les deux LFO", #selector(lfo), "L"), item("Croiser avec un autre son", #selector(cross), "X"), .separator(), item("Poser un WAV sur la piste…", #selector(chooseWav), "i"), item("Découper le WAV de la piste", #selector(wav), "I"), .separator(), item("Garder le son de la piste…", #selector(keepSound), "g")])
        sub("Arpège", [item("Régler l'arpégiateur", #selector(arp), "E"), item("Marche, arrêt sur cette piste", #selector(arpOn), "e")])
        sub("Gamme", [item("Choisir la gamme commune", #selector(scale), "K"), item("Accords de la piste", #selector(chords), "H"), item("Proposer une suite d'accords", #selector(propose), "P")])
        sub("Morceau", [item("Composer le morceau", #selector(song), "M"), item("Bâtir un morceau depuis le motif", #selector(buildSong)), item("Enregistrer le morceau entier", #selector(songTake))])
        sub("Motif", [item("Parcourir les motifs", #selector(motifs), "B"), item("Varier le motif en cours", #selector(vary), "V"), item("Régler le groove", #selector(groove), "T"), item("Jouer sur la scène", #selector(stage), "S"), .separator(), item("Rattraper ce que je viens de jouer", #selector(recallNow), "y"), item("Choisir la phrase à rattraper", #selector(recallPanel), "Y"), item("Refondre des pistes en WAV", #selector(meltPanel), "D"), .separator(), item("Voir les mouvements des boutons", #selector(moves), "A"), item("Effacer les mouvements de la piste", #selector(wipeMoves)), .separator(), item("Choisir ce que MACRO tourne", #selector(macro), "J"), item("Viser des boutons pour MACRO", #selector(aim), "j"), item("Garder la macro…", #selector(keepMacro)), .separator(), item("Garder le motif en cours…", #selector(keepMotif), "G"), item("Garder les notes de la piste…", #selector(keepPart)), .separator(), item("Ouvrir le dossier de mes sons et motifs", #selector(showMine))])
        sub("MIDI", []).delegate = target
        sub("Horloge", []).delegate = target
        sub("Sortie", []).delegate = target
        NSApp.windowsMenu = sub("Fenêtre", [item("Réduire", #selector(NSWindow.performMiniaturize(_:)), "m", mine: false), item("Fermer", #selector(NSWindow.performClose(_:)), "w", mine: false)])
        return bar
    }
}
