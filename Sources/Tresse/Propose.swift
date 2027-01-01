import CTresse

/// Écrit une suite d'accords dans la gamme du projet. Le rythme de la piste est gardé ; une piste vide reçoit quatre accords tenus.
enum Propose {
    static let moods: [(name: String, what: String)] = [
        ("SAGE", "des enchaînements connus, des accords simples"), ("MÉLANCOLIQUE", "des septièmes et des neuvièmes, doucement roulées"),
        ("TENDU", "des accords qui attendent et qui frottent, plaqués"), ("FLOTTANT", "sans direction, ouvert, longuement égrené"),
    ]
    // en degrés de la gamme, depuis zéro : d'abord pour une gamme mineure, puis majeure
    private static let paths: [[[[Int]]]] = [
        [[[0, 5, 2, 6], [0, 3, 5, 6], [0, 6, 5, 6], [0, 2, 5, 6], [0, 5, 3, 6], [2, 6, 0, 5], [0, 3, 0, 6]], [[0, 4, 5, 3], [0, 3, 0, 4], [0, 5, 3, 4], [3, 4, 0, 5], [0, 2, 3, 4], [0, 3, 5, 4], [5, 3, 0, 4]]],
        [[[0, 5, 3, 4], [0, 3, 5, 4], [5, 6, 0, 2], [3, 0, 5, 4], [0, 6, 5, 4], [5, 4, 3, 0], [0, 2, 3, 5]], [[5, 3, 0, 4], [0, 5, 1, 4], [3, 0, 1, 5], [0, 2, 5, 3], [5, 2, 3, 0], [1, 5, 3, 0], [3, 2, 1, 5]]],
        [[[0, 1, 0, 4], [0, 4, 1, 4], [3, 4, 5, 4], [0, 6, 1, 4], [5, 4, 0, 1], [0, 1, 3, 4], [0, 3, 1, 4]], [[0, 6, 5, 4], [1, 4, 1, 2], [3, 2, 1, 4], [5, 4, 3, 2], [0, 6, 2, 4], [5, 2, 3, 4], [1, 2, 3, 4]]],
        [[[5, 0, 6, 3], [0, 3, 0, 6], [5, 2, 5, 0], [3, 5, 0, 2], [0, 6, 3, 5], [5, 6, 5, 2], [2, 0, 5, 3]], [[3, 0, 3, 1], [3, 4, 5, 2], [0, 3, 1, 3], [0, 1, 3, 0], [3, 5, 0, 1], [0, 2, 0, 3], [3, 2, 3, 5]]],
    ]
    // des formes, répétées selon leur fréquence
    private static let forms = [[1, 1, 1, 1, 4, 2, 5], [2, 2, 2, 3, 3, 1, 5], [6, 6, 2, 9, 10, 7, 1], [3, 3, 5, 5, 9, 2, 4]]

    /// Une piste qui peut porter des accords : ni percussion, ni boucle découpée.
    static func can(_ p: Project, _ t: Int) -> Bool { !EngineInfo.drums.contains(Int(p.sounds[t][P.engine])) && !Waves.cut(p.sounds[t]) }

    /// Certains sons jouent déjà un accord avec HARMONICS : sur ces pas-là, ils ne gardent qu'une note et ses octaves.
    private static func quiet(_ s: inout Step, _ sound: [Float]) {
        switch Int(sound[P.engine]) {
        case 6, 14: s.lock[P.harm] = 0.5 / 11
        case 7 where sound[P.harm] >= 1 / 11 || s.lock[P.harm] >= 1 / 11: s.lock[P.harm] = 0.02
        default: break
        }
    }
    /// La quinte d'un accord sur ce degré est-elle diminuée ?
    private static func limp(_ g: Scale, _ d: Int) -> Bool { let m = Scale.modes[g.mode].steps, n = m[d % m.count]; func has(_ k: Int) -> Bool { m.contains((n + k) % 12) }; return !has(7) && has(6) }
    /// La hauteur d'un degré, au plus près du milieu de la piste.
    private static func place(_ pitch: Int, near c: Int) -> Int { var n = pitch % 12; while n < c - 6 { n += 12 }; return n }

    private static func path(_ g: Scale, _ mood: Int, _ n: Int, _ d: inout Dice) -> [Int] {
        let m = Scale.modes[g.mode].steps
        guard m.count == 7 else {                       // une gamme sans ses sept degrés : on part de la tonique, et jamais deux fois le même de suite
            var o = [0]; while o.count < n { let k = d.below(m.count); if k != o.last! || m.count == 1 { o.append(k) } }
            return o
        }
        var o = d.pick(paths[mood][m.contains(4) && !m.contains(3) ? 1 : 0])!
        if n == 3 { o.remove(at: 1 + d.below(2)) }
        // hors de TENDU, un accord bancal laisse la place à un voisin qui tient debout
        if mood != 2 { for i in o.indices where o[i] != 0 && limp(g, o[i]) {
            let near = [o[(i + 1) % o.count], i > 0 ? o[i - 1] : o[o.count - 1]]
            o[i] = [2, 5, 4, 3, 1, 6].map { (o[i] + $0) % 7 }.first { !limp(g, $0) && !near.contains($0) } ?? 0
        } }
        return o
    }
    private static func center(_ l: Lane, _ up: Int) -> Int {
        let on = l.steps.prefix(l.length).filter(\.on).map { $0.note + up }.sorted()
        return on.isEmpty ? 57 : max(52, min(66, on[on.count / 2]))
    }

    static func make(_ p: Project, _ t: Int, from l: Lane, mood: Int, seed: Int) -> Lane {
        var d = Dice(s: UInt64(truncatingIfNeeded: seed &* 7919 &+ mood)), o = l
        let sound = p.sounds[t], up = Int(sound[P.tune]), g = p.scale, steps = Scale.modes[g.mode].steps, mid = center(l, up), blank = l.isEmpty
        if blank { o.length = stepCount; for i in 0..<4 { o.steps[i * 16] = Step(on: true, note: 57, vel: i % 2 == 0 ? 104 : 92); o.steps[i * 16].len = 126 } }
        else if l.length <= stepCount / 4 { o.length = l.length * 4; for i in l.length..<o.length { o.steps[i] = l.steps[i % l.length] } }
        let n = o.length == 48 && l.length == 48 ? 3 : 4, way = path(g, mood, n, &d)
        var kinds = way.map { _ in d.pick(forms[mood])! }
        if kinds.allSatisfy({ $0 == kinds[0] }), d.chance(0.6) { kinds[n - 1] = d.pick(forms[mood].filter { $0 != kinds[0] })! }
        let roll = [d.chance(0.7) ? 0 : 15, [25, 40, 55][d.below(3)], 0, [60, 80, 100][d.below(3)]][mood], wide = mood == 3 && d.chance(0.4) ? 3 : 4
        // le dernier accord attend, puis se résout
        let waits = steps.count == 7 && (mood == 2 || d.chance(0.35)) && !limp(g, way[n - 1]) && (mood == 2 || steps.contains((steps[way[n - 1]] + 5) % 12))
        func slot(_ i: Int) -> Int { min(n - 1, i * n / o.length) }
        if blank, waits { o.steps[48].len = 62; o.steps[56] = o.steps[48]; o.steps[56].vel = 86 }
        var last = -1
        for i in 0..<o.length where o.steps[i].on {
            let k = slot(i), late = i * n * 2 / o.length % 2 == 1
            o.steps[i].note = max(0, min(127, place(g.root + steps[way[k]], near: mid) - up))
            o.steps[i].chord = waits && k == n - 1 ? (late ? (mood == 2 ? 2 : 1) : 6) : kinds[k]
            o.steps[i].spread = wide; o.steps[i].strum = k != last ? roll : roll / 3
            quiet(&o.steps[i], sound); last = k
        }
        return o
    }
    /// Une autre idée pour un seul pas : ni l'accord qu'il avait, ni celui de ses voisins.
    static func one(_ p: Project, _ t: Int, _ l: Lane, at i: Int, mood: Int, seed: Int) -> Step {
        var d = Dice(s: UInt64(truncatingIfNeeded: seed &* 7919 &+ mood)), s = l.steps[i]
        let sound = p.sounds[t], up = Int(sound[P.tune]), g = p.scale, steps = Scale.modes[g.mode].steps, on = (0..<l.length).filter { l.steps[$0].on && $0 != i }
        func tone(_ n: Int) -> Int { ((p.heard(t, n) + up) % 12 + 12) % 12 }
        var taken: Set<Int> = s.on ? [tone(s.note)] : []
        if let a = on.last(where: { $0 < i }) ?? on.last { taken.insert(tone(l.steps[a].note)) }
        if let b = on.first(where: { $0 > i }) ?? on.first { taken.insert(tone(l.steps[b].note)) }
        let free = steps.indices.filter { !taken.contains((g.root + steps[$0]) % 12) && (mood == 2 || steps.count != 7 || !limp(g, $0)) }
        let degree = d.pick(free) ?? d.pick(Array(steps.indices))!
        if !s.on { s = Step(on: true); s.vel = 92; s.len = max(4, min(126, ((on.first { $0 > i } ?? l.length) - i) * 8 - 2)) }
        s.note = max(0, min(127, place(g.root + steps[degree], near: center(l, up)) - up)); s.chord = d.pick(forms[mood])!; s.spread = 4
        s.strum = [0, 40, 0, 80][mood]; quiet(&s, sound)
        return s
    }

    /// La piste de basse : la plus grave de celles qui jouent des notes.
    static func bass(_ p: Project, _ q: Int, besides t: Int) -> Int? {
        (0..<trackCount).compactMap { k -> (Int, Int)? in
            guard k != t, can(p, k), Int(p.sounds[k][P.engine]) != 15 else { return nil }
            let l = p.patterns[q].lanes[k], on = l.steps.prefix(l.length).filter(\.on).map { $0.note + Int(p.sounds[k][P.tune]) }.sorted()
            return on.isEmpty || on[on.count / 2] >= 52 ? nil : (on[on.count / 2], k)
        }.min { $0 < $1 }?.1
    }
    /// La basse garde son rythme et son dessin, et se pose sur les accords de `chords`.
    static func follow(_ p: Project, _ b: Int, from l: Lane, chords c: Lane, of t: Int) -> Lane {
        let heads = (0..<c.length).filter { c.steps[$0].on }, up = Int(p.sounds[b][P.tune]), over = Int(p.sounds[t][P.tune])
        guard let first = l.steps.prefix(l.length).first(where: \.on), !heads.isEmpty else { return l }
        var o = l; if l.length < c.length { o.length = c.length; for i in l.length..<o.length { o.steps[i] = l.steps[i % l.length] } }
        let home = first.note + up; var was = -1
        for i in 0..<o.length where o.steps[i].on {
            let at = i % c.length, s = c.steps[heads.last { $0 <= at } ?? heads.last!]
            let all = Chord.notes(Chord.worn(p.sounds[t], s), p.scale, on: p.heard(t, s.note) + over), root = place(all[0], near: max(24, home)), d = o.steps[i].note + up - home
            var n = root + (d % 12 == 0 ? max(-12, min(12, d)) : 0)
            if root != was { n = root } else if d % 12 != 0 {         // la note du même accord la plus proche de son dessin
                let want = root + max(-12, min(12, d)), tones = Set(all.map { $0 % 12 })
                n = (want - 11...want + 11).filter { tones.contains(($0 % 12 + 12) % 12) }.min { (abs($0 - want), $0) < (abs($1 - want), $1) } ?? root
            }
            was = root; o.steps[i].note = max(0, min(127, n - up))
        }
        return o
    }
    /// La suite en toutes lettres : LAm9 · FA maj7 · DO.
    static func spelled(_ p: Project, _ t: Int, _ l: Lane) -> String {
        var o: [String] = []
        for s in l.steps.prefix(l.length) where s.on {
            let x = Chord.worn(p.sounds[t], s), n = Chord.name(Int(x[P.chord]), Chord.notes(x, p.scale, on: p.heard(t, s.note) + Int(p.sounds[t][P.tune])))
            if n != o.last { o.append(n) }
        }
        return o.joined(separator: " · ")
    }
}
