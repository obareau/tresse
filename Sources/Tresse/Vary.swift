import AppKit
import CTresse

/// Un dé qui se relance à l'identique.
private struct Dice {
    var s: UInt64
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func below(_ n: Int) -> Int { n < 2 ? 0 : Int(next() % UInt64(n)) }
    mutating func chance(_ p: Double) -> Bool { Double(next() >> 11) / 9007199254740992 < p }
    mutating func pick<T>(_ a: [T]) -> T? { a.isEmpty ? nil : a[below(a.count)] }
}

/// Une version voisine d'un motif. Les temps forts tiennent, les notes restent dans la gamme, les longueurs ne changent pas.
enum Vary {
    static let doses = ["PEU", "MOYEN", "FORT"]
    private enum Role { case drum, tune, block }       // block : un accord ou une parole, qui se déplace sans changer

    private static func role(_ p: Project, _ l: Lane, _ t: Int) -> Role {
        let e = Int(p.sounds[t][P.engine]), on = l.steps.prefix(l.length).filter(\.on)
        if EngineInfo.drums.contains(e) { return .drum }
        if Waves.cut(p.sounds[t]) { return .block }
        if e == 14 || e == 6 || (e == 7 && p.sounds[t][P.harm] >= 1 / 11) || on.contains(where: { $0.lock[P.harm] >= 0 || $0.chord > 0 }) { return .block }
        return Set(on.map(\.note)).count == 1 && on.count > 3 && on[0].note >= 48 ? .drum : .tune
    }
    /// Les notes permises à une piste : la gamme commune si elle y joue, sinon celle qu'on devine dans ce motif.
    private static func allowed(_ p: Project, _ q: Int, _ t: Int) -> (Int) -> Bool {
        var one = p; one.patterns = [p.patterns[q]]
        let up = Int(p.sounds[t][P.tune]), m = p.scaled(t) ? p.scale.pitches : one.guessScale()?.pitches ?? 4095
        return { n in m >> (((n + up) % 12 + 12) % 12) & 1 == 1 }
    }

    static func make(_ p: Project, _ q: Int, dose: Int, tracks: Set<Int>, seed: Int) -> Pattern {
        var d = Dice(s: UInt64(bitPattern: Int64(seed &* 7919 &+ dose))), out = p.patterns[q]
        let full = tracks.sorted().filter { t in out.lanes[t].steps.prefix(out.lanes[t].length).contains(where: \.on) }
        var some = full.filter { _ in d.chance([0.45, 0.8, 1][dose]) }
        while some.count < min(full.count, dose + 2), let t = d.pick(full.filter { !some.contains($0) }) { some.append(t) }
        for t in some.sorted() { bend(&out.lanes[t], role(p, out.lanes[t], t), Int(p.sounds[t][P.engine]), allowed(p, q, t), dose, &d) }
        return out
    }

    private static func bend(_ l: inout Lane, _ r: Role, _ engine: Int, _ ok: (Int) -> Bool, _ dose: Int, _ d: inout Dice) {
        let n = l.length, was = l, count = l.steps.prefix(n).filter(\.on).count
        func hits() -> [Int] { (0..<n).filter { l.steps[$0].on } }
        let head = hits()[0], dense = count * 16 > 6 * n, slow = hits().map { was.steps[$0].len }.reduce(0, +) / count > 32
        // ce qui porte le rythme ne bouge ni ne tombe
        func anchor(_ i: Int) -> Bool { i == head || (r == .drum && was.steps[i].on && i % (dense && engine != 21 ? 8 : 4) == 0) }
        func free() -> [Int] { hits().filter { !anchor($0) } }
        func near(_ v: Int, _ d: inout Dice) -> Int {
            var x = v, left = 1 + d.below(2); let way = d.chance(0.5) ? 1 : -1
            for _ in 0..<12 where left > 0 { x += way; if ok(x) { left -= 1 } }
            return left == 0 && (21...100).contains(x) ? x : v
        }
        func move(_ d: inout Dice) {
            guard let i = d.pick(free()) else { return }
            let j = i + (slow ? 4 : 1) * (d.chance(0.5) ? 1 : -1)
            if (0..<n).contains(j), !l.steps[j].on { l.steps[j] = l.steps[i]; l.steps[i] = Step(note: l.steps[i].note) }
        }
        func drop(_ d: inout Dice) { if hits().count > max(1, count / 2), let i = d.pick(free()) { l.steps[i] = Step(note: l.steps[i].note) } }
        func accent(_ d: inout Dice) { if let i = d.pick(hits()) { let v = l.steps[i].vel; l.steps[i].vel = v > 88 ? v - 18 - d.below(20) : min(122, v + 18 + d.below(20)) } }
        func swap(_ d: inout Dice) {
            guard let i = d.pick(free()), let j = d.pick(free().filter { l.steps[$0] != l.steps[i] }) else { return }
            (l.steps[i].note, l.steps[j].note) = (l.steps[j].note, l.steps[i].note); (l.steps[i].lock, l.steps[j].lock) = (l.steps[j].lock, l.steps[i].lock); (l.steps[i].chord, l.steps[j].chord) = (l.steps[j].chord, l.steps[i].chord); (l.steps[i].spread, l.steps[j].spread) = (l.steps[j].spread, l.steps[i].spread); (l.steps[i].strum, l.steps[j].strum) = (l.steps[j].strum, l.steps[i].strum)
            if r == .drum { (l.steps[i].vel, l.steps[j].vel) = (l.steps[j].vel, l.steps[i].vel) }
        }
        /// Un coup de plus, plus doux, né du précédent ; de préférence en fin de phrase et hors des temps.
        func add(_ d: inout Dice) {
            guard hits().count < n * 3 / 4 else { return }
            let room = (1..<n).filter { !l.steps[$0].on && (slow ? $0 % 4 == 0 : true) }
            guard let i = d.pick(room.flatMap { i in [Int](repeating: i, count: (i % 4 == 0 ? 1 : 2) * (i * 2 >= n ? 2 : 1)) }), let b = hits().last(where: { $0 < i }) ?? hits().last else { return }
            var s = l.steps[b]; let next = hits().first { $0 > i } ?? n
            s.vel = max(30, s.vel * (r == .drum && engine != 21 ? 58 : 74) / 100); s.ratchet = 1; s.slide = false
            if slow, b < i {                                        // la note tenue se partage avec la nouvelle
                let end = min(next * 8, b * 8 + l.steps[b].len); l.steps[b].len = min(l.steps[b].len, (i - b) * 8 - 2); s.len = min(254, max(8, (end > i * 8 ? end : next * 8) - i * 8 - 2))
            } else { s.len = min(s.len, (next - i) * 8) }
            if r == .tune { s.note = near(s.note, &d) }
            l.steps[i] = s
        }
        func roll(_ d: inout Dice) { if let i = d.pick(free().isEmpty ? [hits().last!] : free()) { l.steps[i].ratchet = l.steps[i].ratchet > 1 ? 1 : 2 + d.below(2) } }
        func sing(_ d: inout Dice) {
            guard let i = d.pick(free()) else { return }
            let own = Set(hits().map { l.steps[$0].note }).subtracting([l.steps[i].note]).sorted()
            l.steps[i].note = d.chance(0.45) ? d.pick(own) ?? near(l.steps[i].note, &d) : near(l.steps[i].note, &d)
        }
        func leap(_ d: inout Dice) { if let i = d.pick(free()) { let v = l.steps[i].note, x = v + (v < 48 ? 12 : v > 72 ? -12 : d.chance(0.5) ? 12 : -12); l.steps[i].note = x } }

        var left = [1, min(6, max(1, (count + 2) / 4)), min(12, max(2, (count + 1) / 2))][dose]
        for _ in 0..<40 where left > 0 {
            let before = l, k = d.below(10)
            switch r {
            case .drum: switch k { case 0...3: add(&d); case 4, 5: move(&d); case 6: drop(&d); case 7: engine == 21 ? add(&d) : roll(&d); case 8: accent(&d); default: swap(&d) }
            case .tune: switch k { case 0...3: sing(&d); case 4: swap(&d); case 5: move(&d); case 6: drop(&d); case 7, 8: add(&d); default: leap(&d) }
            case .block: switch k { case 0...2: move(&d); case 3, 4: add(&d); case 5, 6: swap(&d); case 7: drop(&d); default: accent(&d) }
            }
            if l != before { left -= 1 }
        }
        if l == was { accent(&d) }
    }
}

/// L'écran des variations : l'original et sept voisins. Un clic met la carte à la place du motif ; l'original reste là.
final class VaryPanel {
    enum Spot: Hashable { case plus(Int), card(Int), dose(Int), track(Int), part(Int), fresh, aside, song, build }
    /// Ce qu'on sait d'un motif : d'où il vient, et tout ce qu'on en a tiré.
    private struct Nest { var base: Pattern, cards: [Pattern] = [], known: [Pattern] = [], roll = 0, now = 0 }
    var project: () -> Project = { Project() }, pattern: () -> Int = { 0 }, put: (Pattern) -> Void = { _ in }, aside: (Pattern, Pattern) -> Bool = { _, _ in false }, tell: (String) -> Void = { _ in }
    var hovered: Spot?
    private(set) var dose = 1, tracks = Set(0..<trackCount)
    private var nests: [Nest] = [], current = -1
    /// Le morceau : y poser une version, le bâtir, aller à une partie, l'ouvrir.
    var add: (Pattern, Pattern) -> Void = { _, _ in }, build: (Pattern, Set<Int>) -> Void = { _, _ in }, go: (Int) -> Void = { _ in }, openSong: () -> Void = {}
    private var playing = -1
    static let chips = 12
    /// La première partie montrée : la fin du morceau, ou celle qui joue.
    private var first: Int {
        let n = project().song.parts.count, end = max(0, n - Self.chips)
        return playing >= 0 && playing < n ? min(end, max(0, playing - Self.chips / 2)) : end
    }
    func part(_ q: CGPoint) -> Int? { if case .part(let k) = at(q), k + first < project().song.parts.count { return k + first }; return nil }

    static func box(_ s: Spot) -> CGRect {
        switch s {
        case .card(let i): return CGRect(x: 12 + CGFloat(i % 4) * 173.5, y: 30 + CGFloat(i / 4) * 76, width: 169, height: 72)
        case .plus(let i): let b = box(.card(i)); return CGRect(x: b.maxX - 23, y: b.minY + 4, width: 19, height: 14)
        case .dose(let i): return CGRect(x: 232 + CGFloat(i) * 56, y: 5, width: 53, height: 18)
        case .track(let t): return CGRect(x: 12 + CGFloat(t) * 86.8, y: 183, width: 83, height: 20)
        case .song: return CGRect(x: 12, y: 208, width: 72, height: 31)
        case .part(let k): return CGRect(x: 89 + CGFloat(k) * 40.5, y: 208, width: 37.5, height: 31)
        case .build: return CGRect(x: 578, y: 208, width: 126, height: 31)
        case .fresh: return CGRect(x: 408, y: 5, width: 146, height: 18)
        case .aside: return CGRect(x: 562, y: 5, width: 142, height: 18)
        }
    }
    static let spots: [Spot] = (0..<8).map { .plus($0) } + (0..<8).map { .card($0) } + (0..<3).map { .dose($0) } + (0..<trackCount).map { .track($0) } + (0..<chips).map { .part($0) } + [.fresh, .aside, .song, .build]
    func at(_ q: CGPoint) -> Spot? { Self.spots.first { Self.box($0).insetBy(dx: -1, dy: -1).contains(q) } }

    /// Les huit cartes, l'original en tête, et celle qui est en place ; -1 si c'est une variation d'un tirage d'avant.
    var cards: [Pattern] { let n = nest(); return [n.base] + n.cards }
    var now: Int { nest().now }

    private func draw(_ n: inout Nest) {
        var p = project(); let q = pattern()
        p.patterns[q] = n.base; n.cards = []
        guard !n.base.isEmpty, !tracks.isEmpty else { return }
        var seed = n.roll * 1000
        while n.cards.count < 7, seed < n.roll * 1000 + 60 {        // un motif très maigre n'a pas forcément sept voisins
            let v = Vary.make(p, q, dose: dose, tracks: tracks, seed: seed); seed += 1
            if v != n.base, !n.cards.contains(v) { n.cards.append(v) }
        }
        n.known += n.cards
    }
    /// La famille du motif affiché. Une variation rangée ailleurs garde la sienne ; un motif retouché à la main en fonde une.
    @discardableResult private func nest() -> Nest {
        let it = project().patterns[pattern()]
        func mine(_ n: Nest) -> Bool { it == n.base || n.known.contains(it) }
        if !nests.indices.contains(current) || !mine(nests[current]) {
            if let i = nests.lastIndex(where: { it == $0.base }) ?? nests.lastIndex(where: mine) { current = i }
            else { var n = Nest(base: it); draw(&n); nests.append(n); current = nests.count - 1 }
        }
        nests[current].now = it == nests[current].base ? 0 : nests[current].cards.firstIndex(of: it).map { $0 + 1 } ?? -1
        return nests[current]
    }
    private func again(_ f: (inout Nest) -> Void = { _ in }) { var n = nest(); f(&n); draw(&n); nests[current] = n }
    /// Des versions bâties ailleurs : elles restent de la famille quand le morceau les affiche.
    func adopt(_ v: ArraySlice<Pattern>, _ base: Pattern) { if let i = nests.lastIndex(where: { $0.base == base }) { nests[i].known += v } }
    func choose(_ i: Int) { let c = cards; if c.indices.contains(i), !c[0].isEmpty { put(c[i]); tell(i == 0 ? "L'original est revenu dans le motif \(pattern() + 1)" : "Variation \(i), dans le motif \(pattern() + 1) · ⌘Z ou L'ORIGINAL pour revenir") } }
    func step(_ d: Int) { let n = cards.count; choose((max(0, now) + d + n) % n) }

    func down(_ q: CGPoint) {
        switch at(q) {
        case .plus(let i): let c = cards; if c.indices.contains(i), !c[0].isEmpty { add(c[i], c[0]) }
        case .card(let i): choose(i)
        case .song: openSong()
        case .part: if let i = part(q) { go(i) }
        case .build: build(nest().base, tracks)
        case .dose(let i): dose = i; again()
        case .track(let t): tracks.formSymmetricDifference([t]); again()
        case .fresh: again { $0.roll += 1 }
        case .aside:
            let n = nest()
            guard n.now != 0 else { return tell("Choisis d'abord une variation : elle ira dans le prochain motif vide") }
            if aside(project().patterns[pattern()], n.base) { nest() }
        case nil: break
        }
    }

    /// Une variation à l'essai dans un motif que le morceau joue, et l'original nulle part ailleurs.
    private var onSong: Bool { let p = project(), q = pattern(); return p.song.parts.contains { $0.pattern == q } && !p.patterns.contains(nests[current].base) }
    private func hint(_ n: Nest) -> String {
        if n.base.isEmpty { return "Le motif \(pattern() + 1) est vide : pose des pas, ou charge un motif, puis reviens" }
        switch hovered {
        case .plus(let i): return i < n.cards.count + 1 ? "Pose " + (i == 0 ? "l'original" : "la variation \(i)") + " à la suite du morceau, pour quatre mesures" : ""
        case .song: return "Ouvre le morceau : les tours, les pistes muettes, l'ordre des parties"
        case .part: return "Clic : partir de cette partie, ou y aller à la mesure suivante · clic droit : finir par un passage, dupliquer, retirer"
        case .build: return "Compose un morceau entier avec l'original et trois variations : entrée, thème, pause, retour, fin · encore : un autre"
        case .card(0): return "Ton motif, tel qu'il était : il reste là tant que tu ne retouches pas les pas à la main"
        case .card(let i): return i < n.cards.count + 1 ? "Clic : l'entendre à la place du motif \(pattern() + 1) · en orange ce qui change, un point creux là où un coup est parti" : ""
        case .dose(let i): return ["Une retouche ou deux, sur quelques pistes", "La plupart des pistes bougent un peu", "Toutes les pistes, et la moitié de leurs coups : un cousin plutôt qu'un frère"][i]
        case .track(let t): return "Piste \(t + 1) : " + (tracks.contains(t) ? "elle varie · clic : la laisser telle quelle" : "elle reste telle quelle · clic : la faire varier")
        case .fresh: return "Sept autres variations du même original"
        case .aside: return "Met la variation dans le prochain motif vide, et l'original revient ici : A et A′, pour le morceau"
        case nil where n.now != 0 && onSong: return "Le morceau joue ce motif, donc cette variation · L'ORIGINAL la retire, + la pose à part"
        case nil: return "Les temps forts et la gamme tiennent ; les sons ne changent pas · ⌘↓ ⌘↑ : suivante, précédente"
        }
    }

    func draw(_ st: tr_state_t) {
        playing = Int(st.song)
        let n = nest(), p = project(), ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5), all = [n.base] + n.cards
        Ink.text("VARIATIONS · MOTIF \(pattern() + 1)", 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        func chip(_ s: Spot, _ t: String, _ on: Bool) {
            let b = Self.box(s); (on ? Ink.orange : hovered == s ? Ink.c(0x3A3A3A) : Ink.c(0x2E2E2E)).setFill(); Ink.round(b, 4).fill()
            Ink.center(Ink.text(t, 10, on ? Ink.black : ink, bold: true, kern: 0.3), b.midX, b.midY)
        }
        for i in 0..<3 { chip(.dose(i), Vary.doses[i], i == dose) }
        chip(.fresh, "EN TIRER D'AUTRES", false); chip(.aside, "POSER À CÔTÉ", n.now != 0)
        let steps = withUnsafeBytes(of: st.step) { $0.bindMemory(to: Int32.self).map(Int.init) }
        for i in 0..<8 {
            let b = Self.box(.card(i)), here = i == n.now
            (here ? Ink.c(0x24170E) : hovered == .card(i) && i < all.count ? Ink.c(0x262626) : Ink.c(0x141414)).setFill(); Ink.round(b, 5).fill()
            guard i < all.count else { continue }
            if here { Ink.orange.setStroke(); let o = Ink.round(b.insetBy(dx: 0.75, dy: 0.75), 5); o.lineWidth = 1.5; o.stroke() }
            Ink.text(i == 0 ? "L'ORIGINAL" : "VARIATION \(i)", 9, here ? Ink.orange : ink, bold: true, kern: 0.5).draw(at: CGPoint(x: b.minX + 8, y: b.minY + 5))
            let changed = (0..<trackCount).filter { all[i].lanes[$0] != n.base.lanes[$0] }
            if i > 0 { let t = Ink.text(changed.map { "\($0 + 1)" }.joined(), 8.5, soft, bold: true, kern: 1.5); t.draw(at: CGPoint(x: b.maxX - 27 - t.size().width, y: b.minY + 5)) }
            let plus = Self.box(.plus(i)), hot = hovered == .plus(i)
            (hot ? Ink.orange : Ink.c(0x2E2E2E)).setFill(); Ink.round(plus, 3.5).fill()
            Ink.center(Ink.text("+", 11, hot ? Ink.black : ink, bold: true), plus.midX, plus.midY - 0.5)
            let roll = CGRect(x: b.minX + 8, y: b.minY + 20, width: b.width - 16, height: 48), cols = CGFloat(max(16, n.base.longest)), w = roll.width / cols, h = roll.height / CGFloat(trackCount)
            for k in 1..<4 { Ink.c(0x262626).setFill(); CGRect(x: roll.minX + roll.width * CGFloat(k) / 4, y: roll.minY, width: 1, height: roll.height).fill() }
            for t in 0..<trackCount {
                let l = all[i].lanes[t], o = n.base.lanes[t], y = roll.minY + CGFloat(t) * h
                let notes = (l.steps.prefix(l.length) + o.steps.prefix(o.length)).filter(\.on).map(\.note), low = notes.min() ?? 0, span = max(1, (notes.max() ?? 0) - low)
                // une piste plus courte se répète, en retrait, comme elle s'entend
                for c in 0..<Int(cols) where l.steps[c % l.length].on || o.steps[c % l.length].on {
                    let s = c % l.length, echo: CGFloat = c < l.length ? 1 : 0.38, it = l.steps[s], new = it != o.steps[s], x = roll.minX + CGFloat(c) * w
                    guard it.on else { guard c < l.length else { continue }; Ink.c(0x8A4A1C).setStroke(); let r = NSBezierPath(rect: CGRect(x: x + 0.5, y: y + 2.5, width: max(1.5, min(3, w - 1)), height: 1.6)); r.lineWidth = 0.7; r.stroke(); continue }
                    let up = CGFloat(it.note - low) / CGFloat(span) * 2.4, lit = here && st.playing && steps[t] == c
                    (lit ? Ink.c(0xFFFFFF) : new ? Ink.c(0xF97316, echo) : Ink.c(0xE8E4DC, (0.35 + 0.5 * CGFloat(it.vel) / 127) * echo)).setFill()
                    let long = max(1, min(min(CGFloat(l.length - s), cols - CGFloat(c)), CGFloat(it.len) / 8))
                    CGRect(x: x, y: y + 3.2 - up, width: max(1.3, long * w - (w > 3 ? 1.5 : 0.5)), height: 2.4).fill()
                }
            }
        }
        for t in 0..<trackCount {
            let b = Self.box(.track(t)), on = tracks.contains(t), empty = n.base.lanes[t].isEmpty
            (hovered == .track(t) ? Ink.c(0x3A3A3A) : on ? Ink.c(0x2A2A2A) : Ink.c(0x161616)).setFill(); Ink.round(b, 4).fill()
            (on && !empty ? Ink.orange : Ink.c(0x4A4540)).setFill(); NSBezierPath(ovalIn: CGRect(x: b.minX + 7, y: b.midY - 3, width: 6, height: 6)).fill()
            Ink.text("\(t + 1) " + EngineInfo.all[Int(p.sounds[t][P.engine])].short, 9.5, Ink.c(0xF2F2F2, on && !empty ? 1 : 0.35), bold: true).draw(at: CGPoint(x: b.minX + 18, y: b.midY - 6))
        }
        // le morceau, en petits tickets
        for (s, t) in [(Spot.song, "MORCEAU"), (.build, "BÂTIR LE MORCEAU")] { let b = Self.box(s); (hovered == s ? Ink.c(0x3A3A3A) : Ink.c(0x2E2E2E)).setFill(); Ink.round(b, 4).fill(); Ink.center(Ink.text(t, 10, s == .song && p.song.on ? Ink.orange : ink, bold: true, kern: 0.3), b.midX, b.midY) }
        let parts = p.song.parts, from = first
        if parts.isEmpty { Ink.text("+ sur une carte la pose ici, à la suite des autres", 9.5, Ink.c(0xF2F2F2, 0.35)).draw(at: CGPoint(x: 96, y: 218)) }
        for k in 0..<Self.chips where k + from < parts.count {
            let i = k + from, it = parts[i], b = Self.box(.part(k)), lit = playing == i
            (lit ? Ink.orange : hovered == .part(k) ? Ink.c(0xFFFFFF) : Ink.paper).setFill(); Ink.round(b, 4).fill()
            Ink.center(Ink.text("\(it.pattern + 1)", 13, Ink.black, bold: true), b.minX + 11, b.minY + 11)
            Ink.center(Ink.text("×\(it.turns)", 8.5, Ink.black, bold: true), b.minX + 27, b.minY + 11.5)
            for t in 0..<trackCount { Ink.black.withAlphaComponent(it.mutes.contains(t) || p.patterns[it.pattern].lanes[t].isEmpty ? 0.15 : 1).setFill(); CGRect(x: b.minX + 4 + CGFloat(t) * 3.8, y: b.maxY - 9, width: 2.8, height: 5).fill() }
            if it.leave != 0 { Ink.black.setFill(); let a = NSBezierPath(), x = b.maxX - 3.6, y = b.maxY - 6.5; a.move(to: CGPoint(x: x, y: y - 2.8)); a.line(to: CGPoint(x: x + 2.8, y: y)); a.line(to: CGPoint(x: x, y: y + 2.8)); a.close(); a.fill() }       // un passage la mène à la suivante
            if i == from, from > 0 { Ink.orange.setFill(); CGRect(x: b.minX - 3.5, y: b.minY + 4, width: 1.5, height: b.height - 8).fill() }
        }
        Ink.text(hint(n), 9.5, soft).draw(at: CGPoint(x: 14, y: 246))
    }
}
