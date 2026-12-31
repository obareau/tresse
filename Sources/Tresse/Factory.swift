import Foundation

/// Le projet de départ : quatre motifs qui s'enchaînent, en la mineur.
enum Factory {
    private static func sound(_ engine: Int, _ v: [Int: Float]) -> [Float] {
        var s = P.all.map(\.start)
        s[P.engine] = Float(engine)
        for (k, x) in v { s[k] = x }
        return s
    }
    /// « x...x... » : un pas par signe ; X accentué, x normal, o léger.
    private static func beat(_ s: String, _ note: Int, _ edit: (Int, inout Step) -> Void = { _, _ in }) -> Lane {
        var l = Lane()
        let c = Array(s.filter { $0 != " " })
        l.length = c.count
        for (i, ch) in c.enumerated() where ch != "." {
            l.steps[i] = Step(on: true, note: note, vel: ch == "X" ? 122 : ch == "x" ? 96 : 62)
            edit(i, &l.steps[i])
        }
        return l
    }
    /// Des notes : [pas, note, force, durée en huitièmes].
    private static func line(_ n: [(Int, Int, Int, Int)], length: Int = 16, slides: Set<Int> = []) -> Lane {
        var l = Lane()
        l.length = length
        for (i, note, vel, len) in n { l.steps[i] = Step(on: true, note: note, vel: vel); l.steps[i].len = len; l.steps[i].slide = slides.contains(i) }
        return l
    }
    private static func chord(_ i: Int) -> Float { (Float(i) + 0.5) / 11 }

    static let project: Project = {
        var p = Project()
        p.name = "Première tresse"
        p.global[G.tempo] = 116; p.global[G.swing] = 0.16; p.global[G.dlyTime] = 7; p.global[G.dlyFeed] = 0.45
        p.global[G.room] = 0.55; p.global[G.pump] = 0.4; p.global[G.satur] = 0.2
        p.sounds = [
            sound(21, [P.harm: 0.22, P.timbre: 0.42, P.morph: 0.42, P.level: 0.86]),
            sound(22, [P.harm: 0.55, P.timbre: 0.45, P.morph: 0.38, P.reverb: 0.35, P.level: 0.66]),
            sound(23, [P.harm: 0.35, P.timbre: 0.62, P.morph: 0.22, P.pan: 0.2, P.level: 0.55]),
            sound(20, [P.harm: 0.32, P.timbre: 0.45, P.morph: 0.35, P.pan: -0.35, P.delay: 0.5, P.reverb: 0.4, P.level: 0.55]),
            sound(0, [P.harm: 0.38, P.timbre: 0.3, P.morph: 0.62, P.decay: 0.42, P.color: 0.6, P.timbreAmt: 0.5, P.glide: 0.45, P.drive: 0.25, P.level: 0.74]),
            sound(10, [P.harm: 0.5, P.timbre: 0.28, P.morph: 0.45, P.decay: 0.45, P.color: 0.35, P.timbreAmt: 0.35, P.delay: 0.62, P.reverb: 0.4, P.pan: 0.3, P.level: 0.66]),
            sound(14, [P.harm: chord(5), P.timbre: 0.3, P.morph: 0.35, P.decay: 0.6, P.color: 0.25, P.delay: 0.4, P.reverb: 0.6, P.filter: -0.18, P.level: 0.62, P.lfoRate: 1, P.lfoAmt: 0.3, P.lfoDest: 1]),
            sound(15, [P.harm: 0.24, P.timbre: 0.5, P.morph: 0.3, P.decay: 0.5, P.delay: 0.5, P.reverb: 0.5, P.pan: -0.15, P.level: 0.74]),
        ]
        let hats = beat("o.x.o.xo o.x.o.xx", 76) { i, s in if i == 14 { s.lock[P.morph] = 0.62 }; if i == 7 { s.prob = 60 } }
        let four = beat("X... X... X... X...", 31), broken = beat("X... ..x. ..X. .o..", 31)
        let clap = beat(".... X... .... X..o", 54) { i, s in if i == 15 { s.prob = 50 } }
        let wood = beat("..x..x..x.o.", 64) { i, s in s.note = [64, 69, 76, 71][(i / 3) % 4]; if i == 10 { s.ratchet = 2 } }      // douze pas contre seize
        let bass = line([(0, 33, 118, 6), (3, 33, 84, 3), (6, 45, 100, 4), (7, 40, 92, 6), (10, 33, 110, 4), (12, 36, 96, 6), (13, 38, 96, 5)], slides: [7, 13])
        let bass2 = line([(0, 29, 118, 6), (3, 29, 84, 3), (6, 41, 100, 4), (7, 36, 92, 6), (10, 31, 110, 4), (12, 31, 96, 6), (14, 43, 96, 5)], slides: [7, 14])
        var stabs = line([(2, 57, 104, 6), (9, 57, 88, 8)], length: 32)
        for (i, note, c) in [(18, 53, 9), (25, 55, 7)] { stabs.steps[i] = Step(on: true, note: note, vel: 100); stabs.steps[i].len = 8; stabs.steps[i].lock[P.harm] = chord(c) }
        let lead = line([(0, 69, 90, 4), (3, 72, 80, 4), (6, 76, 100, 4), (11, 74, 84, 4), (14, 67, 76, 4)])
        var talk = line([(4, 45, 104, 6), (11, 45, 90, 6), (20, 48, 100, 6), (27, 40, 96, 8)], length: 32)
        for (i, m) in [(4, Float(0.15)), (11, 0.42), (20, 0.68), (27, 0.9)] { talk.steps[i].lock[P.morph] = m }

        p.patterns[0].lanes[0] = four; p.patterns[0].lanes[2] = hats; p.patterns[0].lanes[3] = wood; p.patterns[0].lanes[4] = bass
        p.patterns[1].lanes = [four, clap, hats, wood, bass, Lane(), stabs, Lane()]
        p.patterns[2].lanes = [four, clap, hats, wood, bass2, lead, stabs, talk]
        p.patterns[3].lanes = [broken, clap, hats, Lane(), Lane(), lead, stabs, talk]
        return p
    }()
}
