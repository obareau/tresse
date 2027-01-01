import AppKit
import CTresse

/// Un bouton que MACRO fait tourner : celui d'une piste, ou un bouton général quand `t` vaut huit.
struct Aim: Hashable {
    let t: Int, p: Int
    static let general = trackCount, globals = [G.dlyFeed, G.room, G.pump, G.satur]
    var knob: Knob { t == Aim.general ? G.all[p] : P.all[p] }
    var possible: Bool { t == Aim.general ? Aim.globals.contains(p) : (0..<trackCount).contains(t) && P.moves.contains(p) }
    var name: String { t < Aim.general && (p == P.lfoAmt || p == P.lfo2Amt) ? (p == P.lfoAmt ? "FORCE LFO 1" : "FORCE LFO 2") : knob.name }
    func say(_ v: Float, engine: Int) -> String { t == Aim.general ? Say.global(p, v) : Say.param(p, v, engine: engine) }
    func read(_ p: Project) -> Float { t == Aim.general ? p.global[self.p] : p.sounds[t][self.p] }
    func write(_ v: Float, _ p: inout Project) { if t == Aim.general { p.global[self.p] = v } else { p.sounds[t][self.p] = v } }
}
/// Ce que MACRO fait bouger : l'arrivée de chaque bouton visé. Le départ est le bouton lui-même.
struct Macro: Equatable {
    var name = "", aims: [Aim: Float] = [:]
    /// Lâché, il revient à zéro.
    var spring = false
    /// Retouché à la main, il garde le nom de son modèle, avec une étoile.
    mutating func touch() { if !name.isEmpty, !name.hasSuffix(" *") { name += " *" }; if aims.isEmpty { name = "" } }
}

/// Une macro prête à jouer. Elle s'adapte aux pistes : un kick, une basse et une nappe n'y font pas la même chose.
struct Recipe {
    enum Role { case kick, snare, perc, bass, tune }
    enum To { case at(Float), up(Float), times(Float), least(Float), most(Float) }      // là ; plus loin ; multiplié ; au moins ; au plus
    let name: String, hint: String, general: [Int: To], make: (Role, Int) -> [Int: To]

    static func roles(_ p: Project) -> [Role] {
        func pitch(_ t: Int) -> Float? {
            let n = p.patterns.flatMap { $0.lanes[t].steps.filter(\.on).map(\.note) }
            return n.isEmpty ? nil : Float(n.reduce(0, +)) / Float(n.count) + p.sounds[t][P.tune]
        }
        let e = p.sounds.map { Int($0[P.engine]) }, tunes = (0..<trackCount).filter { !EngineInfo.drums.contains(e[$0]) }
        let low = tunes.compactMap { t in pitch(t).map { (t, $0) } }.min { $0.1 < $1.1 }
        return (0..<trackCount).map { t in e[t] == 21 ? .kick : e[t] == 22 ? .snare : EngineInfo.drums.contains(e[t]) ? .perc : low?.0 == t && low!.1 < 52 ? .bass : .tune }
    }
    /// Seules les pistes qui jouent quelque part sont visées ; si tout est vide, toutes le sont.
    func aims(_ p: Project) -> [Aim: Float] {
        let r = Self.roles(p), used = (0..<trackCount).filter { t in p.patterns.contains { !$0.lanes[t].isEmpty } }
        var out: [Aim: Float] = [:]
        func put(_ a: Aim, _ to: To) {
            let now = a.read(p); var v: Float
            switch to { case .at(let x): v = x; case .up(let x): v = now + x; case .times(let x): v = now * x; case .least(let x): v = max(now, x); case .most(let x): v = min(now, x) }
            v = a.knob.clamp(v); if a.possible, v != now { out[a] = v }
        }
        for t in used.isEmpty ? Array(0..<trackCount) : used { for (k, to) in make(r[t], t) { put(Aim(t: t, p: k), to) } }
        for (g, to) in general { put(Aim(t: Aim.general, p: g), to) }
        return out
    }

    static let all: [Recipe] = [
        Recipe(name: "MONTÉE", hint: "les graves partent, la réverbération gonfle, le kick s'efface : lâche tout sur le premier temps", general: [G.room: .least(0.85), G.dlyFeed: .least(0.6)]) { r, _ in
            switch r {
            case .kick: return [P.level: .at(0)]
            case .snare: return [P.reverb: .least(0.6), P.filter: .least(0.3)]
            case .perc: return [P.filter: .least(0.25), P.reverb: .least(0.35)]
            case .bass: return [P.filter: .least(0.5)]
            case .tune: return [P.filter: .least(0.35), P.reverb: .least(0.7), P.delay: .least(0.45)]
            } },
        Recipe(name: "NOYADE", hint: "tout coule dans l'écho et la réverbération", general: [G.room: .at(1), G.dlyFeed: .least(0.75)]) { r, _ in
            switch r {
            case .kick: return [P.filter: .most(-0.45), P.reverb: .least(0.3)]
            case .snare, .perc: return [P.filter: .most(-0.3), P.reverb: .least(0.75), P.delay: .least(0.5)]
            case .bass: return [P.filter: .most(-0.45), P.reverb: .least(0.3)]
            case .tune: return [P.filter: .most(-0.4), P.reverb: .at(1), P.delay: .least(0.7)]
            } },
        Recipe(name: "SOUS L'EAU", hint: "les aigus disparaissent partout, comme derrière une porte", general: [:]) { r, _ in
            [P.filter: .most(r == .kick ? -0.6 : r == .bass ? -0.65 : -0.8)] },
        Recipe(name: "EFFONDREMENT", hint: "chaque piste se broie, la caisse et l'air d'abord", general: [G.satur: .least(0.35)]) { r, _ in
            switch r {
            case .kick: return [P.crush: .least(0.65)]
            case .snare: return [P.crush: .at(1), P.reverb: .least(0.3)]
            case .perc: return [P.crush: .least(0.85)]
            case .bass: return [P.crush: .least(0.85), P.drive: .least(0.3)]
            case .tune: return [P.crush: .least(0.95), P.drive: .least(0.4)]
            } },
        Recipe(name: "SURCHAUFFE", hint: "tout sature, la basse et l'air s'ouvrent", general: [G.satur: .least(0.7)]) { r, _ in
            switch r {
            case .kick: return [P.drive: .least(0.5)]
            case .snare, .perc: return [P.drive: .least(0.6), P.decay: .up(0.15)]
            case .bass: return [P.drive: .least(0.7), P.timbre: .up(0.35), P.filter: .least(0)]
            case .tune: return [P.drive: .least(0.65), P.timbre: .up(0.3)]
            } },
        Recipe(name: "RAYURE", hint: "tout bégaie, de plus en plus serré ; le kick et la basse tiennent bon", general: [:]) { r, _ in
            switch r {
            case .kick, .bass: return [:]
            case .snare: return [P.stutter: .at(4)]
            case .perc: return [P.stutter: .at(6)]
            case .tune: return [P.stutter: .at(5)]
            } },
        Recipe(name: "TRANSISTOR", hint: "un vieux poste de radio : plus de graves, du grain, et rien autour", general: [G.room: .most(0.2)]) { r, _ in
            [P.filter: .at(r == .kick || r == .bass ? 0.4 : 0.45), P.crush: .least(0.35), P.drive: .least(0.35), P.reverb: .most(0.05)] },
        Recipe(name: "DÉSERT", hint: "la batterie et la basse s'en vont, l'air reste seul dans une grande salle", general: [G.room: .least(0.9)]) { r, _ in
            switch r {
            case .kick, .snare, .bass: return [P.level: .at(0)]
            case .perc: return [P.level: .times(0.35), P.reverb: .least(0.6)]
            case .tune: return [P.reverb: .least(0.85), P.delay: .least(0.5)]
            } },
        Recipe(name: "OUVERTURE", hint: "les sons s'éclairent et s'allongent", general: [G.dlyFeed: .least(0.5)]) { r, _ in
            switch r {
            case .kick: return [:]
            case .snare: return [P.decay: .up(0.2)]
            case .perc: return [P.morph: .up(0.3)]
            case .bass: return [P.timbre: .up(0.3), P.filter: .least(0), P.decay: .up(0.2)]
            case .tune: return [P.timbre: .up(0.35), P.filter: .least(0), P.decay: .up(0.3), P.color: .up(0.35)]
            } },
        Recipe(name: "À SEC", hint: "les sons raccourcissent, l'écho et la salle s'éteignent", general: [G.room: .at(0.05), G.dlyFeed: .at(0)]) { r, _ in
            switch r {
            case .kick, .snare, .perc: return [P.reverb: .at(0), P.delay: .at(0), P.morph: .times(0.5)]
            case .bass, .tune: return [P.reverb: .at(0), P.delay: .at(0), P.decay: .times(0.4), P.color: .times(0.6)]
            } },
        Recipe(name: "VERTIGE", hint: "les pistes s'écartent et tanguent au rythme de leurs LFO", general: [:]) { r, t in
            r == .kick || r == .bass ? [P.lfoAmt: .least(0.35)] : [P.pan: .at(t % 2 == 0 ? -0.85 : 0.85), P.lfoAmt: .least(0.85), P.lfo2Amt: .least(0.6)] },
        Recipe(name: "POMPE", hint: "le kick écrase tout le reste à chaque coup", general: [G.pump: .at(1), G.satur: .least(0.4)]) { r, _ in
            switch r {
            case .kick: return [P.drive: .least(0.35)]
            case .bass: return [P.drive: .least(0.3)]
            case .snare, .perc: return [:]
            case .tune: return [P.reverb: .least(0.55), P.filter: .least(-0.05)]
            } },
    ]
}

/// L'écran de MACRO : douze macros prêtes, ce que fait chaque piste, et la ligne que MACRO suit dans le motif.
final class MacroPanel {
    enum Spot: Hashable { case aim, spring, clear, keep, shelf, span, wipe, recipe(Int), mine(Int), bar(Int, Int), ride }
    var project: () -> Project = { Project() }, pattern: () -> Int = { 0 }, now: () -> Float = { 0 }, aiming: () -> Bool = { false }
    var edit: (String, (inout Project) -> Void) -> Void = { _, _ in }, hold: (Bool) -> Void = { _ in }, toggleAim: () -> Void = {}, pick: (Recipe) -> Void = { _ in }, take: (Macro) -> Void = { _ in }, keep: () -> Void = {}
    var hovered: Spot?
    /// La durée d'un nouveau tracé, en mesures.
    private(set) var bars = 4
    /// Ce que montre le tableau : 0, les douze prêtes ; ensuite les tiennes, douze par page.
    private(set) var page = 0
    private var pages: Int { max(1, (Macros.mine.count + 11) / 12) }
    private var leaf: Int { min(page, pages) }
    private var shown: Range<Int> { leaf == 0 ? 0..<0 : (leaf - 1) * 12..<min(Macros.mine.count, leaf * 12) }
    func show(_ name: String) { if let i = Macros.mine.firstIndex(where: { $0.name == name }) { page = i / 12 + 1 } }
    var fresh: Int { ride?.length ?? bars * 16 }
    private var ride: Motion? { project().patterns[pattern()].ride }
    private var held: Spot?, last: (i: Int, v: Float)?, erasing = false

    static let strip = CGRect(x: 102, y: 219, width: 602, height: 22)
    /// Les boutons visés sur une piste, dans l'ordre de l'écran.
    func row(_ t: Int) -> [Aim] { let a = project().macro.aims; return (t == Aim.general ? Aim.globals : P.moves).map { Aim(t: t, p: $0) }.filter { a[$0] != nil } }
    func box(_ s: Spot) -> CGRect {
        switch s {
        case .aim: return CGRect(x: 308, y: 5, width: 52, height: 18)
        case .spring: return CGRect(x: 364, y: 5, width: 58, height: 18)
        case .clear: return CGRect(x: 426, y: 5, width: 46, height: 18)
        case .keep: return CGRect(x: 476, y: 5, width: 52, height: 18)
        case .wipe: return CGRect(x: 532, y: 5, width: 88, height: 18)
        case .shelf: return CGRect(x: 624, y: 5, width: 80, height: 18)
        case .span: return CGRect(x: 52, y: 221, width: 46, height: 18)
        case .mine(let i): return box(.recipe(i % 12))
        case .recipe(let i): return CGRect(x: 12 + CGFloat(i % 6) * 115.6, y: 29 + CGFloat(i / 6) * 17.5, width: 113, height: 15)
        case .bar(let t, let i): let w = min(119, (602 - 2) / CGFloat(max(1, row(t).count))); return CGRect(x: 102 + CGFloat(i) * w, y: 67 + CGFloat(t) * 16.7, width: w - 2, height: 14.7)
        case .ride: return Self.strip
        }
    }
    var spots: [Spot] { [.aim, .spring, .clear, .keep, .shelf, .span, .wipe, .ride] + (leaf == 0 ? Recipe.all.indices.map { .recipe($0) } : shown.map { .mine($0) }) + (0...trackCount).flatMap { t in row(t).indices.map { .bar(t, $0) } } }
    func at(_ q: CGPoint) -> Spot? { spots.first { box($0).insetBy(dx: -1, dy: -0.8).contains(q) } }

    func down(_ q: CGPoint, erase: Bool) {
        held = nil
        switch at(q) {
        case .aim: toggleAim()
        case .spring: edit("MACRO revient") { $0.macro.spring.toggle() }
        case .clear: edit("Vider MACRO") { let s = $0.macro.spring; $0.macro = Macro(); $0.macro.spring = s; $0.global[G.macro] = 0 }
        case .span:
            let n = [1: 2, 2: 4, 4: 1][(ride?.length).map { max(1, $0 / 16) } ?? bars] ?? 4, k = pattern(); bars = n
            if ride != nil { edit("Durée du tracé") { $0.patterns[k].ride?.length = n * 16 } }
        case .wipe: let k = pattern(); if ride != nil { edit("Effacer le tracé") { $0.patterns[k].ride = nil } }
        case .recipe(let i): pick(Recipe.all[i])
        case .mine(let i): take(Macros.mine[i])
        case .keep: keep()
        case .shelf: page = leaf >= pages ? 0 : leaf + 1
        case .bar(let t, let i):
            let a = row(t)[i]
            if erase { edit("Ne plus viser") { $0.macro.aims[a] = nil; $0.macro.touch() } } else { held = .bar(t, i); hold(true); drag(q) }
        case .ride: held = .ride; erasing = erase; last = nil; hold(true); drag(q)
        case nil: break
        }
    }
    func drag(_ q: CGPoint) {
        switch held {
        case .bar(let t, let i):
            let r = row(t); guard r.indices.contains(i) else { return }
            let a = r[i], b = box(.bar(t, i)).insetBy(dx: 3, dy: 0), k = a.knob; var v = k.low + Float(max(0, min(1, (q.x - b.minX) / b.width))) * (k.high - k.low)
            if k.bipolar, abs(v) < 0.04 { v = 0 }; v = k.clamp(v)
            if project().macro.aims[a] != v { edit("Arrivée") { $0.macro.aims[a] = v; $0.macro.touch() } }
        case .ride:
            let r = Self.strip, n = fresh, i = max(0, min(n - 1, Int((q.x - r.minX) / r.width * CGFloat(n)))), v = Float(max(0, min(1, (r.maxY - 3 - q.y) / (r.height - 6))))
            let from = last ?? (i, v), off = erasing, k = pattern()
            edit("Tracé de MACRO") { p in
                var m = p.patterns[k].ride ?? Motion(length: n)
                for j in min(i, from.i)...max(i, from.i) { m.points[j] = off ? Motion.none : i == from.i ? v : from.v + (v - from.v) * Float(j - from.i) / Float(i - from.i) }
                p.patterns[k].ride = m.isEmpty ? nil : m
            }
            last = (i, v)
        default: break
        }
    }
    func up() { if held != nil { held = nil; last = nil; hold(false) } }
    /// Clic droit : ne plus viser ce bouton.
    func drop(_ q: CGPoint) { if case .bar? = at(q) { down(q, erase: true) } }

    /// La macro à toi sous la souris.
    func own(_ q: CGPoint) -> String? { if case .mine(let i)? = at(q) { return Macros.mine[i].name }; return nil }

    private func hint() -> String {
        let p = project()
        switch hovered {
        case .aim: return aiming() ? "Clic : fini de viser" : "VISER, puis tourne un bouton jusqu'où MACRO doit l'amener : il revient ensuite à sa place"
        case .spring: return p.macro.spring ? "Lâché, MACRO revient à zéro · clic : il reste où il est" : "Lâché, MACRO reste où il est · clic : il revient à zéro"
        case .clear: return "MACRO ne fait plus rien bouger · ⌘Z : revenir"
        case .span: return "La durée du tracé, puis il recommence : 1, 2 ou 4 mesures"
        case .wipe: return ride == nil ? "Pas de tracé dans ce motif" : "MACRO ne bouge plus tout seul dans ce motif"
        case .keep: return p.macro.aims.isEmpty ? "Rien à garder : MACRO ne vise aucun bouton" : "Garder cette macro dans LES TIENNES, pour tous tes projets"
        case .shelf: return leaf == 0 ? "Les macros que tu as gardées" : leaf < pages ? "La suite de tes macros" : "Revenir aux douze macros prêtes"
        case .mine(let i): return Macros.mine.indices.contains(i) ? "\(Macros.mine[i].name) : \(Macros.mine[i].aims.count) boutons, sur les mêmes pistes que quand tu l'as gardée · clic droit : l'effacer" : ""
        case .recipe(let i): return Recipe.all[i].name + " : " + Recipe.all[i].hint
        case .bar(let t, let i):
            let r = row(t); guard r.indices.contains(i), let to = p.macro.aims[r[i]] else { return "" }
            let a = r[i], e = t < trackCount ? Int(p.sounds[t][P.engine]) : 0
            return "\(a.name) va de \(a.say(a.read(p), engine: e)) à \(a.say(to, engine: e)) · glisser : son arrivée · clic droit : ne plus le viser"
        case .ride: return "Ce que fait MACRO dans le motif \(pattern() + 1) : dessine-le, ou REC, lecture, et tourne-le · Option : effacer"
        case nil: return aiming() ? "Tourne les boutons de la façade, sur toutes les pistes que tu veux · VISER de nouveau : fini" : "Choisis une macro prête, ou VISER pour faire la tienne · puis tourne le gros bouton"
        }
    }

    func draw(_ st: tr_state_t) {
        let p = project(), m = p.macro, ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5), x = CGFloat(now()), aim = aiming()
        Ink.text("MACRO · " + (m.aims.isEmpty ? "VIDE" : m.name.isEmpty ? "LA TIENNE" : String(m.name.prefix(26))) + " · \(Int((x * 100).rounded())) %", 11, Ink.orange, bold: true, kern: 0.6).draw(at: CGPoint(x: 14, y: 7))
        func chip(_ s: Spot, _ t: String, _ on: Bool, _ dim: Bool = false, _ size: CGFloat = 9.5) {
            let b = box(s); (on ? Ink.orange : hovered == s ? Ink.c(0x3A3A3A) : Ink.c(0x2E2E2E)).setFill(); Ink.round(b, 4).fill()
            Ink.center(Ink.text(t, size, on ? Ink.black : dim ? soft : ink, bold: true), b.midX, b.midY)
        }
        let r = ride
        chip(.aim, aim ? "FINI" : "VISER", aim); chip(.spring, "REVIENT", m.spring); chip(.clear, "VIDER", false, m.aims.isEmpty); chip(.keep, "GARDER", false, m.aims.isEmpty)
        chip(.shelf, "LES TIENNES" + (leaf > 0 && pages > 1 ? " \(leaf)" : ""), leaf > 0)
        chip(.span, "\(max(1, (r?.length ?? bars * 16) / 16)) MES", false); chip(.wipe, "EFFACER TRACÉ", false, r == nil)
        if leaf == 0 { for (i, c) in Recipe.all.enumerated() { chip(.recipe(i), c.name, m.name == c.name, false, 9) } }
        for i in shown { let n = Macros.mine[i].name; chip(.mine(i), n.count > 19 ? n.prefix(18) + "…" : n, m.name == n, false, 9) }
        if leaf > 0, Macros.mine.isEmpty { Ink.center(Ink.text("AUCUNE POUR L'INSTANT · GARDER RANGE ICI CELLE QUE TU VIENS DE RÉGLER", 9, soft, bold: true), 358, 45) }

        for t in 0...trackCount {
            let y = 67 + CGFloat(t) * 16.7, all = row(t), e = t < trackCount ? Int(p.sounds[t][P.engine]) : 0
            let n = t < trackCount ? "\(t + 1) " + EngineInfo.all[e].short : "GÉNÉRAL"
            Ink.text(n, 9.5, all.isEmpty ? Ink.c(0xF2F2F2, 0.35) : ink, bold: !all.isEmpty).draw(at: CGPoint(x: 14, y: y + 1.5))
            if all.isEmpty { Ink.c(0x242424).setFill(); CGRect(x: 102, y: y + 7, width: 602, height: 1).fill() }
            for (i, a) in all.enumerated() {
                let b = box(.bar(t, i)), k = a.knob, s = b.insetBy(dx: 3, dy: 2.5), from = a.read(p), to = m.aims[a]!
                func at(_ v: Float) -> CGFloat { s.minX + CGFloat((v - k.low) / (k.high - k.low)) * s.width }
                (hovered == .bar(t, i) ? Ink.c(0x333333) : Ink.c(0x1F1F1F)).setFill(); Ink.round(b, 3).fill()
                let f = at(from), g = at(to), here = f + (g - f) * x
                Ink.c(0x7A3A0E).setFill(); CGRect(x: min(f, g), y: s.minY, width: abs(g - f), height: s.height).fill()                   // le chemin
                Ink.orange.setFill(); CGRect(x: min(f, here), y: s.minY, width: abs(here - f), height: s.height).fill()                // ce qui est parcouru
                Ink.c(0xE8E4DC, 0.6).setFill(); CGRect(x: f - 0.5, y: b.minY + 1, width: 1, height: b.height - 2).fill()
                ink.setFill(); CGRect(x: g - 1, y: b.minY + 1, width: 2, height: b.height - 2).fill()
                let room = Int((b.width - 8) / 5.2), w = a.name.count <= room ? a.name : String(a.name.prefix(max(0, room)))
                if room > 2 { Ink.center(Ink.text(w, 8.5, Ink.black, bold: true), b.midX + 0.8, b.midY + 0.8); Ink.center(Ink.text(w, 8.5, ink, bold: true), b.midX, b.midY) }
            }
        }

        let s = Self.strip, n = r?.length ?? bars * 16, w = s.width / CGFloat(n), home = p.global[G.macro]
        Ink.text("TRACÉ", 9.5, r == nil ? Ink.c(0xF2F2F2, 0.35) : Ink.orange, bold: true).draw(at: CGPoint(x: 14, y: s.minY + 5))
        Ink.c(0x141414).setFill(); Ink.round(s, 4).fill()
        for i in stride(from: 4, to: n, by: 4) { Ink.c(i % 16 == 0 ? 0x3A3A3A : 0x202020).setFill(); CGRect(x: s.minX + CGFloat(i) * w, y: s.minY, width: 1, height: s.height).fill() }
        func h(_ v: Float) -> CGFloat { s.maxY - 3 - CGFloat(v) * (s.height - 6) }
        if let r = r {
            let under = NSBezierPath(), line = NSBezierPath(); under.move(to: CGPoint(x: s.minX, y: s.maxY - 1))
            for i in 0...n { let q = CGPoint(x: s.minX + CGFloat(i) * w, y: h(r.point(i) ?? home)); i == 0 ? line.move(to: q) : line.line(to: q); under.line(to: q) }
            under.line(to: CGPoint(x: s.maxX, y: s.maxY - 1)); under.close(); Ink.sieve(42, Ink.orange).setFill(); under.fill(); line.lineWidth = 1.5; Ink.orange.setStroke(); line.stroke()
        } else { Ink.center(Ink.text("PAS DE TRACÉ DANS CE MOTIF", 8.5, Ink.c(0xF2F2F2, 0.28), bold: true, kern: 1), s.midX, s.midY) }
        if st.playing { ink.setFill(); CGRect(x: s.minX + CGFloat(max(0, st.pos).truncatingRemainder(dividingBy: Double(n))) * w - 0.5, y: s.minY, width: 1.5, height: s.height).fill() }
        Ink.text(hint(), 9.5, aim && hovered == nil ? Ink.orange : soft).draw(at: CGPoint(x: 14, y: 247))
    }
}
