import CTresse
import Foundation

let trackCount = Int(TR_TRACKS), patternCount = Int(TR_PATTERNS), stepCount = Int(TR_STEPS)

/// Un pas. `lock` : HARMONICS, TIMBRE, MORPH, DECAY propres à ce pas ; -1 = ceux de la piste.
struct Step: Equatable {
    var on = false, note = 48, vel = 100, prob = 100, ratchet = 1, slide = false, len = 4
    /// 0 : toujours ; 1 : seulement pendant FILL ; 2 : jamais pendant FILL.
    var when = 0
    var lock = SIMD4<Float>(repeating: -1)
    /// L'accord propre au pas et son étalement ; -1 : ceux de la piste.
    var chord = -1, spread = -1
    /// Son égrené, de 0 à 100 ; -1 : celui de la piste.
    var strum = -1
    /// L'accord et l'égrené, comme le moteur les prend pour les doigts.
    var worn: (chord: Int, strum: Int) { (Chord.packed(chord, spread), 1 + max(-1, min(100, strum))) }

    var locked: Bool { lock.max() >= 0 }
    var c: tr_step {
        tr_step(on: on ? 1 : 0, note: UInt8(clamping: note), vel: UInt8(clamping: vel), prob: UInt8(clamping: prob), ratchet: UInt8(clamping: ratchet),
                slide: slide ? 1 : 0, len: UInt8(clamping: len), spare: UInt8(clamping: when), lock: (lock[0], lock[1], lock[2], lock[3]), chord: UInt8(worn.chord), strum: UInt8(worn.strum))
    }
    init(on: Bool = false, note: Int = 48, vel: Int = 100) { self.on = on; self.note = note; self.vel = vel }
    init(_ s: tr_step) {
        on = s.on != 0; note = Int(s.note); vel = Int(s.vel); prob = Int(s.prob); ratchet = Int(s.ratchet); slide = s.slide != 0; len = Int(s.len); when = min(2, Int(s.spare))
        lock = SIMD4(s.lock.0, s.lock.1, s.lock.2, s.lock.3); (chord, spread) = Chord.unpacked(Int(s.chord)); strum = min(100, Int(s.strum) - 1)
    }
}

struct Lane: Equatable {
    var steps = [Step](repeating: Step(), count: stepCount), length = 16
    /// Les boutons qui bougent, par numéro de réglage.
    var motion: [Int: Motion] = [:]
    var isEmpty: Bool { !steps.contains { $0.on } }
}
struct Pattern: Equatable {
    var lanes = [Lane](repeating: Lane(), count: trackCount)
    /// La ligne que MACRO suit dans ce motif.
    var ride: Motion?
    var isEmpty: Bool { lanes.allSatisfy(\.isEmpty) }
    /// Ni note, ni mouvement : on peut écrire dessus.
    var isFree: Bool { ride == nil && lanes.allSatisfy { $0.isEmpty && $0.motion.isEmpty } }
    var longest: Int { lanes.map(\.length).max() ?? 16 }
}

/// Un réglage : son nom dans le fichier, son nom sur la façade, ses bornes.
struct Knob {
    let id: Int, key: String, name: String, low: Float, high: Float, start: Float, steps: Int?, hint: String
    var bipolar: Bool { low < 0 && low == -high }
    init(_ id: Int, _ key: String, _ name: String, _ low: Float, _ high: Float, _ start: Float, steps: Int? = nil, _ hint: String) {
        self.id = id; self.key = key; self.name = name; self.low = low; self.high = high; self.start = start; self.steps = steps; self.hint = hint
    }
    func clamp(_ v: Float) -> Float { let x = v.isFinite ? min(high, max(low, v)) : start; return steps == nil ? x : x.rounded() }
}
enum P {
    static let harm = 0, timbre = 1, morph = 2, decay = 3, color = 4, fmAmt = 5, timbreAmt = 6, morphAmt = 7, engine = 8, tune = 9, aux = 10, hold = 11,
               glide = 12, filter = 13, drive = 14, delay = 15, reverb = 16, pan = 17, level = 18, mute = 19, lfoRate = 20, lfoAmt = 21, lfoDest = 22, trim = 23,
               lfoShape = 24, lfo2Rate = 25, lfo2Amt = 26, lfo2Dest = 27, lfo2Shape = 28, chord = 29, voicing = 30, strum = 31, crush = 32, stutter = 33, beats = 34, grain = 35, push = 36, sway = 37, human = 38, blend = 39
    /// Ce que chaque oscillateur d'un fondu a en propre ; le reste est à la piste.
    static let voiced: Set<Int> = [harm, timbre, morph, decay, color, fmAmt, timbreAmt, morphAmt, engine, tune, aux, hold, trim, beats, grain]
    /// Les réglages de chaque LFO.
    static let lfos = [(rate: lfoRate, amt: lfoAmt, dest: lfoDest, shape: lfoShape), (rate: lfo2Rate, amt: lfo2Amt, dest: lfo2Dest, shape: lfo2Shape)]
    private static let slow = -Float(TR_LFO_LONG), fast = Float(TR_LFO_RATES - 1 - TR_LFO_LONG)
    static let all: [Knob] = [
        Knob(0, "harmonics", "HARMONICS", 0, 1, 0.5, ""),
        Knob(1, "timbre", "TIMBRE", 0, 1, 0.5, ""),
        Knob(2, "morph", "MORPH", 0, 1, 0.5, ""),
        Knob(3, "decay", "DECAY", 0, 1, 0.5, "la durée de l'enveloppe, et sa queue"),
        Knob(4, "couleur", "COULEUR", 0, 1, 0.5, "la porte passe-bas : du filtre vers le simple volume"),
        Knob(5, "env-hauteur", "ENV > HAUT.", -1, 1, 0, "l'enveloppe pousse la hauteur"),
        Knob(6, "env-timbre", "ENV > TIMB.", -1, 1, 0, "l'enveloppe pousse TIMBRE"),
        Knob(7, "env-morph", "ENV > MORPH", -1, 1, 0, "l'enveloppe pousse MORPH"),
        Knob(8, "moteur", "MOTEUR", 0, Float(TR_WAV), 8, steps: Int(TR_WAV) + 1, "l'oscillateur Plaits de la piste, ou son WAV"),
        Knob(9, "accord", "TON", -24, 24, 0, steps: 49, "transpose la piste, en demi-tons"),
        Knob(10, "aux", "OUT > AUX", 0, 1, 0, "fond la sortie OUT de Plaits vers sa variante AUX"),
        Knob(11, "tenue", "TENUE", 0, 1, 0, steps: 2, "la note dure tant que le pas dure"),
        Knob(12, "glisse", "GLISSÉ", 0, 1, 0.4, "la vitesse des pas liés, de 5 ms à une demi-seconde"),
        Knob(13, "filtre", "FILTRE", -1, 1, 0, "à gauche coupe les aigus, à droite les graves"),
        Knob(14, "disto", "DISTO", 0, 1, 0, "la saturation de la piste"),
        Knob(15, "echo", "ÉCHO", 0, 1, 0, "l'envoi vers l'écho"),
        Knob(16, "reverb", "RÉVERB", 0, 1, 0, "l'envoi vers la réverbération"),
        Knob(17, "pan", "PAN", -1, 1, 0, "la place dans la stéréo"),
        Knob(18, "niveau", "NIVEAU", 0, 1, 0.7, "le volume de la piste"),
        Knob(19, "muet", "MUET", 0, 1, 0, steps: 2, ""),
        Knob(20, "lfo-vitesse", "LFO 1", slow, fast, 4, steps: Int(TR_LFO_RATES), "la durée d'un tour du premier LFO, calée sur le tempo"),
        Knob(21, "lfo-force", "FORCE", 0, 1, 0, "la force du premier LFO"),
        Knob(22, "lfo-but", "VERS", 0, Float(TR_LFO_DESTS - 1), 0, steps: Int(TR_LFO_DESTS), "ce que le premier LFO fait bouger"),
        Knob(23, "calibre", "CALIBRE", 0, 8, 1, ""),
        Knob(24, "lfo-forme", "FORME", 0, Float(TR_LFO_SHAPES - 1), 0, steps: Int(TR_LFO_SHAPES), "la forme du premier LFO"),
        Knob(25, "lfo2-vitesse", "LFO 2", slow, fast, 6, steps: Int(TR_LFO_RATES), "la durée d'un tour du second LFO, calée sur le tempo"),
        Knob(26, "lfo2-force", "FORCE 2", 0, 1, 0, "la force du second LFO"),
        Knob(27, "lfo2-but", "VERS 2", 0, Float(TR_LFO_DESTS - 1), 4, steps: Int(TR_LFO_DESTS), "ce que le second LFO fait bouger"),
        Knob(28, "lfo2-forme", "FORME 2", 0, Float(TR_LFO_SHAPES - 1), 0, steps: Int(TR_LFO_SHAPES), "la forme du second LFO"),
        Knob(29, "harmonie", "ACCORD", 0, Float(TR_CHORDS - 1), 0, steps: Int(TR_CHORDS), "l'accord que joue chaque note de la piste"),
        Knob(30, "position", "POSITION", 0, Float(TR_VOICINGS - 1), 0, steps: Int(TR_VOICINGS), "comment s'étalent les notes de l'accord"),
        Knob(31, "egrene", "ÉGRENÉ", 0, 1, 0, "les notes de l'accord partent l'une après l'autre"),
        Knob(32, "broyer", "BROYER", 0, 1, 0, "moins de bits, moins d'échantillons : du grain de vieux sampler à la bouillie numérique"),
        Knob(33, "begayer", "BÉGAYER", 0, Float(TR_STUTTERS - 1), 0, steps: Int(TR_STUTTERS), "à chaque temps, attrape un morceau du son et le répète ; plus loin, plus serré"),
        Knob(34, "cale", "CALÉ", 0, 1024, 0, steps: 1025, "le WAV entier dure ce nombre de temps, à tous les tempos ; 0 : il joue à sa vitesse"),
        Knob(35, "grain", "GRAIN", 0, 2, 0, steps: 3, "le WAV en nuage de petits morceaux : le temps avance, ou il est figé"),
        Knob(36, "decalage", "DÉCALAGE", -1, 1, 0, "toute la piste pousse, ou traîne"),
        Knob(37, "balancement", "BALANCEMENT", -1, 1, 0, "un pas sur deux plus tard, en plus du SWING"),
        Knob(38, "humain", "HUMAIN", 0, 1, 0, "de petits écarts de place et de force"),
        Knob(39, "fondu", "FONDU", 0, 1, 0, "du son de la piste à l'autre, choisi dans CROISER"),
    ]
}
enum G {
    static let tempo = 0, swing = 1, dlyTime = 2, dlyFeed = 3, room = 4, pump = 5, satur = 6, volume = 7, macro = 8
    static let all: [Knob] = [
        Knob(0, "tempo", "TEMPO", 40, 240, 120, "les battements par minute"),
        Knob(1, "swing", "SWING", 0, 1, 0, "retarde un pas sur deux"),
        Knob(2, "echo-temps", "TEMPS", 0, Float(TR_DLY_TIMES - 1), 7, steps: Int(TR_DLY_TIMES), "la durée de l'écho ; la tourner en jouant tord la bande"),
        Knob(3, "echo-retour", "RETOUR", 0, 1, 0.4, "les répétitions de l'écho ; au bout il ne s'éteint plus"),
        Knob(4, "salle", "SALLE", 0, 1, 0.5, "la taille de la réverbération"),
        Knob(5, "pompe", "POMPE", 0, 1, 0, "à chaque coup de la piste 1, les autres s'effacent"),
        Knob(6, "chauffe", "CHAUFFE", 0, 1, 0, "la saturation de tout le mix"),
        Knob(7, "volume", "VOLUME", 0, 1, 0.8, "le volume général"),
        Knob(8, "macro", "MACRO", 0, 1, 0, "un seul bouton en tourne plusieurs"),
    ]
}

/// Une partie du morceau : un motif, ses tours, et les pistes qui s'y taisent.
/// `bars` : sa durée en mesures, à la place des tours, quand elle entre ou sort au milieu du motif ; `from` : la mesure du motif où elle entre.
struct SongPart: Equatable { var pattern = 0, turns = 1, mutes: Set<Int> = [], leave = 0, bars = 0, from = 0 }
/// Comment une partie passe à la suivante. L'ordre est celui du moteur ; `key` est le nom gardé dans le fichier.
struct Passage {
    let key: String, name: String, hint: String
    static let all: [Passage] = [
        .init(key: "sec", name: "SEC", hint: "la partie suivante arrive d'un coup"),
        .init(key: "fill", name: "FILL", hint: "les percussions remplissent la dernière mesure"),
        .init(key: "roulement", name: "ROULEMENT", hint: "la caisse roule sur la dernière mesure, de plus en plus serré et fort, même si la partie la fait taire"),
        .init(key: "sans-kick", name: "SANS KICK", hint: "la grosse caisse se tait la dernière mesure, et revient avec la suite"),
        .init(key: "filtre-ouvre", name: "FILTRE ↗", hint: "tout s'assourdit, puis s'éclaircit sur deux mesures"),
        .init(key: "filtre-ferme", name: "FILTRE ↘", hint: "tout s'assombrit sur deux mesures, et la suite éclate"),
        .init(key: "echo", name: "ÉCHO", hint: "les deux derniers temps partent dans l'écho, qui déborde sur la suite"),
        .init(key: "roule", name: "ROULE", hint: "la dernière mesure bégaie, de plus en plus serré"),
        .init(key: "bande", name: "BANDE", hint: "la bande ralentit et s'arrête sur les deux derniers temps"),
        .init(key: "silence", name: "SILENCE", hint: "un temps de vide avant la suite ; les échos restent"),
    ]
}
struct Song: Equatable { var parts: [SongPart] = [], on = false, loop = false }

struct Project: Equatable {
    var name = ""
    /// Le nom du preset chargé sur chaque piste, s'il y en a un.
    var labels = [String](repeating: "", count: trackCount)
    var sounds = [[Float]](repeating: P.all.map(\.start), count: trackCount)
    var global = G.all.map(\.start)
    var patterns = [Pattern](repeating: Pattern(), count: patternCount)
    var arps = [Arp](repeating: Arp(), count: trackCount)
    var song = Song(), scale = Scale(), macro = Macro()
    /// Le WAV de chaque piste, par son nom dans la bibliothèque ; vide : aucun.
    var waves = [String](repeating: "", count: trackCount)
    /// Le second son de chaque piste, quand elle en a un.
    var twins = [Twin?](repeating: nil, count: trackCount)
    /// Les scènes gardées, de A à H.
    var scenes = [Scene?](repeating: nil, count: ScenePanel.slots)
    /// Pose un son sur une piste, avec son WAV s'il en a un. `mixed` : avec son niveau et sa place.
    mutating func put(_ p: Preset, on t: Int, mixed: Bool = false) {
        let feel = Groove.keys.map { sounds[t][$0] }                 // le groove est au projet, pas au son
        sounds[t] = mixed ? p.mixed(to: sounds[t]) : p.applied(to: sounds[t]); for (k, v) in zip(Groove.keys, feel) { sounds[t][k] = v }; labels[t] = p.name; if !p.wave.isEmpty { waves[t] = p.wave }
        twins[t] = p.twin; if p.twin == nil { sounds[t][P.blend] = 0 }
    }
    /// Les pistes qui jouent un WAV.
    var sampled: [Int] { (0..<trackCount).filter { Int(sounds[$0][P.engine]) == Waves.engine && !waves[$0].isEmpty } }
    /// La durée d'une partie, en pas.
    func steps(_ p: SongPart) -> Int { p.bars > 0 ? p.bars * 16 : patterns[p.pattern].longest * p.turns }
    var songSteps: Int { song.parts.reduce(0) { $0 + steps($1) } }
}

// MARK: le fichier .tresse : du JSON, où chaque réglage porte son nom et où seuls les pas utiles sont écrits.

private struct FileStep: Codable {
    var pas: Int, note: Int, force: Int?, chance: Int?, coups: Int?, lie: Bool?, duree: Int?, eteint: Bool?, quand: String?, verrous: [String: Float]?, accord: String?, etalement: String?, egrene: Int?
}
/// Un point par pas ; null : pas de point.
private struct FileMotion: Codable { var longueur: Int, points: [Float?] }
private struct FileLane: Codable { var piste: Int, longueur: Int, pas: [FileStep], mouvements: [String: FileMotion]? }
private struct FilePattern: Codable { var motif: Int, pistes: [FileLane], macro: FileMotion? }
private struct FileAim: Codable { var piste: Int?, reglage: String, arrivee: Float }        // sans piste : un bouton général
private struct FileMacro: Codable { var nom: String?, revient: Bool?, vise: [FileAim] }
private struct FileArp: Codable { var piste: Int, motif: String, reglages: [String: Float] }
private struct FilePart: Codable { var motif: Int, tours: Int?, muettes: [Int]?, passage: String?, mesures: Int?, depuis: Int? }
private struct FileSong: Codable { var joue: Bool?, boucle: Bool?, parties: [FilePart] }
private struct FileScene: Codable { var scene: Int, motif: Int, muettes: [Int]? }
private struct FileScale: Codable { var joue: Bool?, tonique: String, mode: String, libres: [Int]? }
private struct FileProject: Codable {
    var format = "tresse", version = 1, nom: String, sons: [String]?, general: [String: Float], pistes: [[String: Float]], motifs: [FilePattern], arpeges: [FileArp]?, morceau: FileSong?, gamme: FileScale?, macro: FileMacro?, scenes: [FileScene]?
    /// Le WAV de chaque piste ; et, dans un projet enregistré, les fichiers eux-mêmes.
    var wav: [String]?, fichiers: [String: Data]?, fondus: [FileTwin]?
}

extension Project {
    struct Unreadable: LocalizedError { var errorDescription: String? { "Ce fichier n'est pas un projet Tresse." } }
    struct TooNew: LocalizedError { var errorDescription: String? { "Ce projet vient d'une version plus récente de Tresse." } }

    /// `carrying` : avec les WAV dedans, pour un projet qui voyage.
    func encoded(carrying: Bool = false) throws -> Data {
        func filed(_ m: Motion) -> FileMotion { FileMotion(longueur: m.length, points: m.points.prefix(1 + (m.points.lastIndex { $0 > Motion.none / 2 } ?? 0)).map { $0 > Motion.none / 2 ? $0 : nil }) }
        func named(_ v: [Float], _ k: [Knob]) -> [String: Float] { Dictionary(uniqueKeysWithValues: zip(k.map(\.key), v)) }
        let motifs = patterns.enumerated().compactMap { q, p -> FilePattern? in
            let lanes = p.lanes.enumerated().compactMap { t, l -> FileLane? in
                guard l != Lane() else { return nil }
                return FileLane(piste: t + 1, longueur: l.length, pas: l.steps.enumerated().compactMap { i, s in
                    guard s != Step() else { return nil }
                    let locks = (0..<4).filter { s.lock[$0] >= 0 }.map { (P.all[$0].key, s.lock[$0]) }
                    return FileStep(pas: i + 1, note: s.note, force: s.vel == 100 ? nil : s.vel, chance: s.prob == 100 ? nil : s.prob, coups: s.ratchet == 1 ? nil : s.ratchet,
                                    lie: s.slide ? true : nil, duree: s.len == 4 ? nil : s.len, eteint: s.on ? nil : true, quand: [nil, "fill", "sauf-fill"][s.when], verrous: locks.isEmpty ? nil : Dictionary(uniqueKeysWithValues: locks),
                                    accord: s.chord < 0 ? nil : Chord.kinds[s.chord].name, etalement: s.chord < 0 || s.spread < 0 ? nil : Chord.voicings[s.spread].name, egrene: s.strum < 0 ? nil : s.strum)
                }, mouvements: l.motion.isEmpty ? nil : Dictionary(uniqueKeysWithValues: l.motion.map { k, m in
                    (P.all[k].key, filed(m))
                }))
            }
            return lanes.isEmpty && p.ride == nil ? nil : FilePattern(motif: q + 1, pistes: lanes, macro: p.ride.map(filed))
        }
        let arpeges = arps.enumerated().filter { $0.1 != Arp() }.map { FileArp(piste: $0 + 1, motif: $1.motif, reglages: named($1.v, A.all)) }
        var morceau: FileSong?
        if song != Song() {
            let parties = song.parts.map { p -> FilePart in FilePart(motif: p.pattern + 1, tours: p.bars > 0 ? nil : p.turns, muettes: p.mutes.isEmpty ? nil : p.mutes.map { $0 + 1 }.sorted(), passage: p.leave == 0 ? nil : Passage.all[p.leave].key, mesures: p.bars > 0 ? p.bars : nil, depuis: p.bars > 0 && p.from > 0 ? p.from + 1 : nil) }
            morceau = FileSong(joue: song.on, boucle: song.loop, parties: parties)
        }
        let gamme = scale == Scale() ? nil : FileScale(joue: scale.on, tonique: Say.notes[scale.root], mode: Scale.modes[scale.mode].name, libres: scale.free.isEmpty ? nil : scale.free.map { $0 + 1 }.sorted())
        let vise = macro == Macro() ? nil : FileMacro(nom: macro.name.isEmpty ? nil : macro.name, revient: macro.spring ? true : nil,
                                                      vise: macro.aims.sorted { ($0.key.t, $0.key.p) < ($1.key.t, $1.key.p) }.map { FileAim(piste: $0.t == Aim.general ? nil : $0.t + 1, reglage: $0.knob.key, arrivee: $1) })
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        var files: [String: Data] = [:]
        if carrying { for n in sampled.map({ waves[$0] }) + twins.compactMap({ $0?.wave }) where !n.isEmpty && !Waves.isOurs(n) { guard let d = Waves.data(n) else { throw Waves.Missing(name: Waves.title(n)) }; files[n] = d } }
        // une version d'avant les WAV refuse ce projet, plutôt que de le jouer faux
        return try e.encode(FileProject(version: twins.contains { $0 != nil } || song.parts.contains { $0.bars > 0 } ? 8 : !sounds.allSatisfy(Groove.straight) ? 7 : patterns.contains { $0.lanes.contains { $0.steps.contains { $0.strum >= 0 } } } ? 6 : patterns.contains { $0.lanes.contains { $0.steps.contains { $0.chord >= 0 } } } ? 5 : sounds.filter { Int($0[P.engine]) == Waves.engine }.map { $0[P.grain] > 0 ? 4 : $0[P.beats] > 0 ? 3 : 2 }.max() ?? 1, nom: name, sons: labels, general: named(global, G.all), pistes: sounds.map { named($0, P.all) }, motifs: motifs, arpeges: arpeges.isEmpty ? nil : arpeges, morceau: morceau, gamme: gamme, macro: vise, scenes: scenes.allSatisfy { $0 == nil } ? nil : scenes.enumerated().compactMap { i, s in s.map { FileScene(scene: i + 1, motif: $0.pattern + 1, muettes: $0.mutes.isEmpty ? nil : $0.mutes.map { $0 + 1 }.sorted()) } }, wav: waves.allSatisfy(\.isEmpty) ? nil : waves, fichiers: files.isEmpty ? nil : files, fondus: twins.allSatisfy { $0 == nil } ? nil : twins.enumerated().compactMap { t, w in w.map { FileTwin($0, t) } }))
    }

    /// Les WAV qu'un fichier apporte, à ranger dans la bibliothèque avant de l'ouvrir.
    static func cargo(_ data: Data) -> [String: Data] { (try? JSONDecoder().decode(FileProject.self, from: data))?.fichiers ?? [:] }
    init(data: Data) throws {
        guard let f = try? JSONDecoder().decode(FileProject.self, from: data), f.format == "tresse" else { throw Unreadable() }
        guard f.version <= 8 else { throw TooNew() }
        self.init()
        func read(_ d: [String: Float], _ k: [Knob]) -> [Float] { k.map { $0.clamp(d[$0.key] ?? $0.start) } }
        name = f.nom
        for (t, n) in (f.sons ?? []).prefix(trackCount).enumerated() { labels[t] = n }
        for (t, n) in (f.wav ?? []).prefix(trackCount).enumerated() where Waves.valid(n) { waves[t] = n }
        global = read(f.general, G.all)
        for (t, d) in f.pistes.prefix(trackCount).enumerated() { sounds[t] = read(d, P.all) }
        for x in f.fondus ?? [] where (1...trackCount).contains(x.piste ?? 0) { twins[x.piste! - 1] = x.twin }
        for t in 0..<trackCount where twins[t] == nil { sounds[t][P.blend] = 0 }
        for a in f.arpeges ?? [] where (1...trackCount).contains(a.piste) { arps[a.piste - 1].v = read(a.reglages, A.all); arps[a.piste - 1].motif = ArpMotif.named[a.motif] == nil ? "" : a.motif }
        func fit(_ v: Int?, _ or: Int, _ r: ClosedRange<Int>) -> Int { min(r.upperBound, max(r.lowerBound, v ?? or)) }
        if let m = f.morceau {
            for p in m.parties.prefix(Int(TR_SONG)) where (1...patternCount).contains(p.motif) {
                let quiet = (p.muettes ?? []).filter { (1...trackCount).contains($0) }.map { $0 - 1 }
                song.parts.append(SongPart(pattern: p.motif - 1, turns: fit(p.tours, 1, 1...64), mutes: Set(quiet), leave: Passage.all.firstIndex { $0.key == p.passage } ?? 0, bars: fit(p.mesures, 0, 0...999), from: p.mesures == nil ? 0 : fit(p.depuis, 1, 1...999) - 1))
            }
            song.on = m.joue == true && !song.parts.isEmpty; song.loop = m.boucle == true
        }
        for s in f.scenes ?? [] where scenes.indices.contains(s.scene - 1) && (1...patternCount).contains(s.motif) { scenes[s.scene - 1] = Scene(pattern: s.motif - 1, mutes: Set((s.muettes ?? []).filter { (1...trackCount).contains($0) }.map { $0 - 1 })) }
        if let g = f.gamme, let r = Say.notes.firstIndex(of: g.tonique), let m = Scale.modes.firstIndex(where: { $0.name == g.mode }) {       // un mode inconnu ne s'invente pas
            scale = Scale(on: g.joue == true, root: r, mode: m, free: Set((g.libres ?? []).filter { (1...trackCount).contains($0) }.map { $0 - 1 }))
        }
        func motion(_ f: FileMotion, _ k: Knob) -> Motion? {
            var m = Motion(length: fit(f.longueur, stepCount, 1...stepCount))
            for (i, v) in f.points.prefix(stepCount).enumerated() { if let v = v, v.isFinite { m.points[i] = k.clamp(v) } }
            return m.isEmpty ? nil : m
        }
        if let m = f.macro {
            macro.name = String((m.nom ?? "").prefix(40)); macro.spring = m.revient == true
            for x in m.vise {
                guard let k = (x.piste == nil ? G.all : P.all).first(where: { $0.key == x.reglage }) else { continue }
                let a = Aim(t: x.piste.map { $0 - 1 } ?? Aim.general, p: k.id)
                if a.possible, x.piste != Aim.general + 1 { macro.aims[a] = k.clamp(x.arrivee) }
            }
        }
        for p in f.motifs where patterns.indices.contains(p.motif - 1) {
            patterns[p.motif - 1].ride = p.macro.flatMap { motion($0, G.all[G.macro]) }
            for l in p.pistes where (1...trackCount).contains(l.piste) {
                var lane = Lane()
                lane.length = fit(l.longueur, 16, 1...stepCount)
                for s in l.pas where (1...stepCount).contains(s.pas) {
                    var x = Step(on: s.eteint != true, note: fit(s.note, 48, 0...127), vel: fit(s.force, 100, 1...127))
                    x.prob = fit(s.chance, 100, 0...100); x.ratchet = fit(s.coups, 1, 1...4); x.slide = s.lie == true; x.len = fit(s.duree, 4, 1...255)
                    x.when = s.quand == "fill" ? 1 : s.quand == "sauf-fill" ? 2 : 0
                    for i in 0..<4 { if let v = s.verrous?[P.all[i].key], v.isFinite { x.lock[i] = min(1, max(0, v)) } }
                    if let k = Chord.kinds.firstIndex(where: { $0.name == s.accord }) { x.chord = k; x.spread = Chord.voicings.firstIndex { $0.name == s.etalement } ?? -1 }
                    if let v = s.egrene { x.strum = min(100, max(0, v)) }
                    lane.steps[s.pas - 1] = x
                }
                for k in P.moves {
                    guard let f = l.mouvements?[P.all[k].key] else { continue }
                    lane.motion[k] = motion(f, P.all[k])
                }
                patterns[p.motif - 1].lanes[l.piste - 1] = lane
            }
        }
    }
}

// MARK: les 24 oscillateurs, et les WAV

struct EngineInfo {
    let short: String, name: String, h: String, t: String, m: String
    static let all: [EngineInfo] = [
        .init(short: "VCF", name: "ANALOGIQUE + FILTRE", h: "résonance et caractère du filtre", t: "coupure du filtre", m: "forme d'onde et sous-octave"),
        .init(short: "PHASE", name: "DISTORSION DE PHASE", h: "fréquence de la distorsion", t: "quantité de distorsion", m: "asymétrie"),
        .init(short: "DX 1", name: "FM 6 OPÉRATEURS, BANQUE 1", h: "le son, parmi 32", t: "brillance (modulateurs)", m: "durée des enveloppes"),
        .init(short: "DX 2", name: "FM 6 OPÉRATEURS, BANQUE 2", h: "le son, parmi 32", t: "brillance (modulateurs)", m: "durée des enveloppes"),
        .init(short: "DX 3", name: "FM 6 OPÉRATEURS, BANQUE 3", h: "le son, parmi 32", t: "brillance (modulateurs)", m: "durée des enveloppes"),
        .init(short: "RELIEF", name: "TERRAIN D'ONDES", h: "le relief parcouru", t: "rayon du tracé", m: "décalage du tracé"),
        .init(short: "CORDES", name: "MACHINE À CORDES", h: "l'accord", t: "filtre et chorus", m: "registres"),
        .init(short: "PUCE", name: "PUCE 8 BITS", h: "l'accord", t: "arpège ou renversement", m: "largeur d'impulsion"),
        .init(short: "ANALOG", name: "ANALOGIQUE VIRTUEL", h: "désaccord des deux ondes", t: "carré variable", m: "dent de scie variable"),
        .init(short: "PLI", name: "REPLI D'ONDE", h: "forme du repli", t: "quantité de repli", m: "asymétrie"),
        .init(short: "FM", name: "FM 2 OPÉRATEURS", h: "rapport de fréquences", t: "index de modulation", m: "réinjection"),
        .init(short: "FORMANT", name: "FORMANTS GRANULAIRES", h: "écart des deux formants", t: "fréquence du formant", m: "largeur du formant"),
        .init(short: "HARMO", name: "HARMONIQUES", h: "nombre de bosses du spectre", t: "harmonique dominante", m: "largeur de la bosse"),
        .init(short: "TABLE", name: "TABLES D'ONDES", h: "la banque", t: "la rangée", m: "la colonne"),
        .init(short: "ACCORD", name: "ACCORDS", h: "l'accord", t: "renversement", m: "forme d'onde"),
        .init(short: "VOIX", name: "PAROLE", h: "de la voyelle au mot", t: "taille du gosier", m: "le phonème ou le mot"),
        .init(short: "ESSAIM", name: "ESSAIM", h: "dispersion des hauteurs", t: "densité des grains", m: "durée des grains"),
        .init(short: "BRUIT", name: "BRUIT FILTRÉ", h: "type de filtre", t: "horloge du bruit", m: "résonance"),
        .init(short: "PLUIE", name: "PARTICULES", h: "dispersion des hauteurs", t: "densité des gouttes", m: "filtre, puis réverbération"),
        .init(short: "CORDE", name: "CORDE PINCÉE", h: "inharmonicité", t: "brillance de l'excitation", m: "durée de la corde"),
        .init(short: "MODAL", name: "RÉSONATEUR MODAL", h: "la matière", t: "brillance de l'excitation", m: "durée de la résonance"),
        .init(short: "KICK", name: "GROSSE CAISSE", h: "mordant et saturation", t: "brillance", m: "durée"),
        .init(short: "CAISSE", name: "CAISSE CLAIRE", h: "de la peau au timbre", t: "équilibre des modes", m: "durée"),
        .init(short: "HAT", name: "CHARLESTON", h: "du métal au bruit", t: "coupure du passe-haut", m: "durée"),
        .init(short: "WAV", name: "TON WAV", h: "en combien de tranches", t: "la part jouée de la tranche", m: "la tranche, ou le départ s'il est entier"),
    ]
    /// Bruit, particules et percussions : leur hauteur n'est pas une note.
    static let drums: Set<Int> = [17, 18, 21, 22, 23]
    /// Ceux qui ont leur propre enveloppe : DECAY et COULEUR n'y règlent que les ENV.
    static func enveloped(_ e: Int) -> Bool { (2...4).contains(e) || (19..<Waves.engine).contains(e) }
    static let chords = ["OCTAVE", "QUINTE", "SUS4", "MIN", "MIN7", "MIN9", "MIN11", "69", "MAJ9", "MAJ7", "MAJ"]
    /// Ce que vaut HARMONICS quand il choisit dans une liste.
    static func choice(_ e: Int, _ v: Float) -> String? {
        switch e {
        case 6, 7, 14: return chords[min(10, Int(v * 11))]
        case Waves.engine: let n = Waves.cuts(v); return n == 1 ? "ENTIER" : "\(n) TRANCHES"
        case 2, 3, 4: return "SON \(min(31, Int(v * 1.02 * 32)) + 1)"
        default: return nil
        }
    }
}

enum Say {
    static let notes = ["DO", "DO#", "RÉ", "RÉ#", "MI", "FA", "FA#", "SOL", "SOL#", "LA", "LA#", "SI"]
    static func note(_ n: Int) -> String { notes[n % 12] + "\(n / 12 - 1)" }
    static let lfoRates = ["16 MES", "8 MES", "4 MES", "2 MES", "1 MES", "3/4", "1/2", "3/8", "1/4", "3/16", "1/8", "1/16", "1/32"]
    static let lfoShapes = ["SINUS", "TRIANGLE", "RAMPE QUI MONTE", "RAMPE QUI TOMBE", "CARRÉ", "HASARD PAR PALIERS", "HASARD LISSE"]
    static let dests = ["TIMBRE", "MORPH", "HARMO", "HAUTEUR", "FILTRE", "NIVEAU", "PAN", "BROYER", "BÉGAYER"]
    static let stutters = ["—", "1/8", "1/16", "1/16T", "1/32", "1/32T", "1/64", "1/128"]
    static let echoes = ["1/32", "1/16T", "1/16", "1/8T", "1/16.", "1/8", "1/4T", "1/8.", "1/4", "1/4.", "1/2"]
    static func percent(_ v: Float) -> String { "\(Int((v * 100).rounded()))" }
    static func param(_ p: Int, _ v: Float, engine: Int) -> String {
        switch p {
        case P.harm: return engine == Speech.engine ? Speech.place(v) : EngineInfo.choice(engine, v) ?? percent(v)
        case P.tune: return String(format: "%+d", Int(v))
        case P.lfoRate, P.lfo2Rate: return lfoRates[Int(v) + Int(TR_LFO_LONG)]
        case P.lfoDest, P.lfo2Dest: return dests[Int(v)]
        case P.lfoShape, P.lfo2Shape: return lfoShapes[Int(v)]
        case P.engine: return EngineInfo.all[Int(v)].short
        case P.stutter: return stutters[max(0, min(stutters.count - 1, Int(v.rounded())))]
        case P.beats: return v < 0.5 ? "—" : "\(Int(v)) TEMPS"
        case P.grain: return ["—", "AVANCE", "FIGÉ"][max(0, min(2, Int(v)))]
        case P.chord: return Chord.kinds[Int(v)].name
        case P.voicing: return Chord.voicings[Int(v)].name
        case P.pan: return abs(v) < 0.01 ? "C" : (v < 0 ? "G" : "D") + percent(abs(v))
        case P.filter: return abs(v) < 0.03 ? "—" : (v < 0 ? "PB " : "PH ") + percent(abs(v))
        case P.fmAmt, P.timbreAmt, P.morphAmt: return String(format: "%+d", Int((v * 100).rounded()))
        default: return percent(v)
        }
    }
    static func global(_ g: Int, _ v: Float) -> String {
        switch g {
        case G.tempo: return String(format: "%.1f", v)
        case G.swing: return "\(Int((50 + v * 25).rounded())) %"
        case G.dlyTime: return echoes[Int(v)]
        default: return percent(v)
        }
    }
}
