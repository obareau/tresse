import CTresse
import Foundation

/// La musique en cours. Chaque changement part vers le moteur, réduit à ce qui a bougé.
final class Store {
    static let folder: URL = {
        if let p = ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] { return URL(fileURLWithPath: p, isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Tresse", isDirectory: true)
    }()
    static let current = folder.appendingPathComponent("en-cours.tresse")

    private(set) var project = Project()
    /// Ce que le moteur a reçu : la différence avec `project` est ce qu'il reste à lui dire.
    private var sent = Project(), sentMute = [Bool](repeating: false, count: trackCount), fresh = true
    var solo: Set<Int> = [] { didSet { push() } }
    private(set) var dirty = false
    /// Les pistes dont le WAV n'est plus dans la bibliothèque.
    private(set) var missing: Set<Int> = []
    var problem: String?
    /// Un geste, un pas d'annulation : jamais deux gestes proches réunis.
    let undo: UndoManager = { let u = UndoManager(); u.groupsByEvent = false; return u }()
    private var gesture: Project?
    /// Pendant qu'on vise, MACRO est à zéro pour le moteur : les boutons s'entendent là où on les met.
    var aiming = false { didSet { push() } }

    // MARK: modifier

    func edit(_ f: (inout Project) -> Void) { f(&project); dirty = true; push() }
    /// Un geste entier (un glisser, un tour de bouton) s'annule d'un coup.
    func begin() { if gesture == nil { gesture = project } }
    var open: Bool { gesture != nil }
    /// Juste avant qu'un geste se referme : de quoi y ajouter un dernier changement.
    var closing: () -> Void = {}
    func end(_ name: String) {
        guard let before = gesture else { return }
        closing()
        gesture = nil
        if before != project { register(before, name) }
    }
    func change(_ name: String, _ f: (inout Project) -> Void) { begin(); edit(f); end(name) }
    private func register(_ before: Project, _ name: String) {
        undo.beginUndoGrouping()
        defer { undo.endUndoGrouping() }
        undo.registerUndo(withTarget: self) { s in
            let now = s.project
            s.edit { $0 = before }
            s.register(now, name)
        }
        undo.setActionName(name)
    }
    /// Un projet qu'on ouvre ne change pas le tempo d'une session partagée.
    func replace(_ p: Project) { let t = project.global[G.tempo]; gesture = nil; solo = []; undo.removeAllActions(); edit { $0 = p; if tr_link_peers() > 0 { $0.global[G.tempo] = t } } }

    private var heardTempo: Float = 0
    /// Le tempo qu'un autre a donné à la session Link.
    func follow(_ s: tr_state_t) {
        guard s.sync == 3, s.tempo != heardTempo else { return }
        heardTempo = s.tempo
        guard gesture == nil, abs(project.global[G.tempo] - s.tempo) > 0.005, sent.global[G.tempo] == project.global[G.tempo] else { return }
        project.global[G.tempo] = s.tempo; sent.global[G.tempo] = s.tempo; dirty = true
    }

    /// Un pas que le moteur a déjà écrit lui-même en enregistrant.
    func absorb(_ w: tr_written) {
        let s = Step(w.s), q = Int(w.pattern), t = Int(w.track), i = Int(w.step)
        project.patterns[q].lanes[t].steps[i] = s
        sent.patterns[q].lanes[t].steps[i] = s
        if w.arp != 0 { project.arps[t][A.steps] = 0 }       // l'arpège est écrit : ses pas se jouent tels quels
        dirty = true
    }

    func silent(_ t: Int) -> Bool { project.sounds[t][P.mute] > 0.5 || (!solo.isEmpty && !solo.contains(t)) }

    // MARK: vers le moteur

    /// Si la file est pleine, ce qui manque repartira au prochain appel.
    func push() {
        for g in 0..<Int(TR_GLOBALS) {
            let v = g == G.macro && aiming ? 0 : project.global[g]
            guard fresh || sent.global[g] != v else { continue }
            guard tr_set_global(Int32(g), v) else { return }
            sent.global[g] = v
        }
        for t in 0..<trackCount {
            if fresh || sent.twins[t] != project.twins[t] {          // le second son arrive avant le fondu, et son oscillateur en dernier
                let to = project.twins[t], was = sent.twins[t]
                if let to = to {
                    if fresh || was?.wave != to.wave { let w = to.wave.isEmpty ? nil : Waves.get(to.wave); guard w?.data.withUnsafeBufferPointer({ tr_twin_wav(Int32(t), $0.baseAddress, UInt32($0.count)) }) ?? tr_twin_wav(Int32(t), nil, 0) else { return } }
                    for k in P.voiced.sorted(by: { $1 == P.engine && $0 != P.engine }) where fresh || was?.to[k] != to.to[k] { guard tr_twin(Int32(t), Int32(k), to.to[k]) else { return } }
                } else { guard tr_twin(Int32(t), Int32(P.engine), -1), was?.wave.isEmpty ?? true || tr_twin_wav(Int32(t), nil, 0) else { return } }
                sent.twins[t] = to
            }
            for k in 0..<Int(TR_PARAMS) where k != P.mute && (fresh || sent.sounds[t][k] != project.sounds[t][k]) {
                guard tr_set(Int32(t), Int32(k), project.sounds[t][k]) else { return }
                sent.sounds[t][k] = project.sounds[t][k]
            }
            if fresh || sent.waves[t] != project.waves[t] {
                let n = project.waves[t], w = n.isEmpty ? nil : Waves.get(n)
                guard w?.data.withUnsafeBufferPointer({ tr_wav(Int32(t), $0.baseAddress, UInt32($0.count)) }) ?? tr_wav(Int32(t), nil, 0) else { return }
                sent.waves[t] = n; if !n.isEmpty, w == nil { missing.insert(t) } else { missing.remove(t) }
            }
            let m = silent(t)
            if fresh || m != sentMute[t] { guard tr_set(Int32(t), Int32(P.mute), m ? 1 : 0) else { return }; sentMute[t] = m }
        }
        // l'arpégiateur : le motif d'abord, la marche en dernier
        for t in 0..<trackCount where fresh || sent.arps[t] != project.arps[t] {
            let to = project.arps[t], was = sent.arps[t]
            if fresh || to.motif != was.motif {
                let r = ArpMotif.find(to.motif).read
                for i in 0..<Int(TR_ARP_STEPMAX) { guard tr_arp_step(Int32(t), Int32(i), r.steps[i]) else { return } }
                for (k, n) in ([r.length] + r.lanes).enumerated() { guard tr_arp(Int32(t), Int32(Int(TR_ARP_LENGTH) + k), Float(n)) else { return } }
                sent.arps[t].motif = to.motif
            }
            for k in A.all.indices.reversed() where fresh || was.v[k] != to.v[k] { guard tr_arp(Int32(t), Int32(k), to.v[k]) else { return }; sent.arps[t].v[k] = to.v[k] }
        }
        if fresh || sent.scale != project.scale {
            let s = project.scale
            guard tr_scale(s.on ? Int32(s.pitches) : 0, Int32(s.free.reduce(0) { $0 | 1 << $1 })) else { return }
            guard tr_chord_scale(Int32(s.pitches), Int32(s.root)) else { return }
            sent.scale = s
        }
        fresh = false                   // les pas du moteur partent du même vide que Project()
        if sent.macro != project.macro {
            let to = project.macro.aims
            for a in Set(sent.macro.aims.keys).union(to.keys) where sent.macro.aims[a] != to[a] {
                guard tr_macro_aim(Int32(a.t), Int32(a.p), to[a] ?? Motion.none) else { return }
                sent.macro.aims[a] = to[a]
            }
            sent.macro = project.macro
        }
        for q in 0..<patternCount where sent.patterns[q] != project.patterns[q] {
            if sent.patterns[q].ride != project.patterns[q].ride {
                let was = sent.patterns[q].ride ?? Motion(), m = project.patterns[q].ride ?? Motion()
                if was.length != m.length { guard tr_macro_length(Int32(q), Int32(m.length)) else { return } }
                for i in 0..<stepCount where was.points[i] != m.points[i] { guard tr_macro_ride(Int32(q), Int32(i), m.points[i]) else { return } }
                sent.patterns[q].ride = project.patterns[q].ride
            }
            for t in 0..<trackCount where sent.patterns[q].lanes[t] != project.patterns[q].lanes[t] {
                let to = project.patterns[q].lanes[t]
                if sent.patterns[q].lanes[t].length != to.length {
                    guard tr_set_length(Int32(q), Int32(t), Int32(to.length)) else { return }
                    sent.patterns[q].lanes[t].length = to.length
                }
                for i in 0..<stepCount where sent.patterns[q].lanes[t].steps[i] != to.steps[i] {
                    guard tr_set_step(Int32(q), Int32(t), Int32(i), to.steps[i].c) else { return }
                    sent.patterns[q].lanes[t].steps[i] = to.steps[i]
                }
                for k in P.moves where sent.patterns[q].lanes[t].motion[k] != to.motion[k] {
                    let was = sent.patterns[q].lanes[t].motion[k] ?? Motion(), m = to.motion[k] ?? Motion()
                    if was.length != m.length { guard tr_motion_length(Int32(q), Int32(t), Int32(k), Int32(m.length)) else { return } }
                    for i in 0..<stepCount where was.points[i] != m.points[i] { guard tr_motion(Int32(q), Int32(t), Int32(k), Int32(i), m.points[i]) else { return } }
                    sent.patterns[q].lanes[t].motion[k] = to.motion[k]
                }
            }
        }
        let song = project.song
        guard sent.song != song else { return }
        for (i, p) in song.parts.enumerated() where i >= sent.song.parts.count || sent.song.parts[i] != p {
            guard tr_song_part(Int32(i), Int32(p.pattern), Int32(p.turns), Int32(p.mutes.reduce(0) { $0 | 1 << $1 }), Int32(p.leave)), p.bars == 0 || tr_song_span(Int32(i), Int32(p.bars), Int32(p.from)) else { return }
            if i < sent.song.parts.count { sent.song.parts[i] = p }
        }
        if tr_song(Int32(song.parts.count), song.on, song.loop) { sent.song = song }
    }

    // MARK: le disque

    func load() {
        Presets.load(); Motifs.load(); Macros.load()
        defer { undo.removeAllActions() }
        let f = Store.current
        guard FileManager.default.fileExists(atPath: f.path) else { return edit { $0 = Factory.project } }
        do { let p = try Project(data: Data(contentsOf: f)); edit { $0 = p }; dirty = false } catch {
            // un fichier illisible n'est jamais écrasé : il est mis de côté
            let aside = Store.folder.appendingPathComponent("en-cours-illisible-\(Int(Date().timeIntervalSince1970)).tresse")
            try? FileManager.default.moveItem(at: f, to: aside)
            problem = "PROJET ILLISIBLE, MIS DE CÔTÉ"
            edit { $0 = Factory.project }
        }
    }
    @discardableResult func save() -> Bool {
        guard dirty else { return true }
        do {
            try FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true)
            try project.encoded().write(to: Store.current, options: .atomic)
            dirty = false; problem = nil
        } catch { problem = "ÉCRITURE IMPOSSIBLE : " + error.localizedDescription }
        return !dirty
    }
}
