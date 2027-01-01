import CTresse
import Foundation

/// Un morceau tiré d'un seul motif : il entre piste par piste, respire au milieu, revient plus fourni et s'éteint.
enum Build {
    /// Qui joue : quelques pistes, la plupart, toutes sauf le kick, toutes, ou l'air seul (ni batterie ni basse).
    enum Level { case few, most, lift, all, air }
    /// Mesures, version (0 : l'original ; 1, 2, 3 : de plus en plus loin), et qui joue.
    static let plans: [[(bars: Int, version: Int, level: Level)]] = [
        [(4, 0, .few), (4, 0, .most), (8, 0, .all), (4, 1, .all), (4, 0, .all), (4, 2, .air), (4, 2, .lift), (8, 3, .all), (4, 1, .all), (4, 0, .all), (4, 0, .lift), (4, 0, .few)],
        [(4, 0, .few), (4, 0, .most), (4, 1, .lift), (8, 0, .all), (8, 1, .all), (8, 2, .air), (4, 3, .all), (4, 0, .all), (4, 3, .all), (4, 1, .all), (4, 0, .air)],
        [(4, 0, .air), (4, 1, .most), (8, 0, .all), (4, 2, .lift), (8, 2, .all), (4, 3, .air), (4, 3, .most), (8, 3, .all), (8, 0, .all), (4, 0, .few)],
    ]

    /// Les pistes qui se taisent à ce niveau. Il en reste toujours au moins une qui joue.
    static func mutes(_ p: Project, _ it: Pattern, _ level: Level, silent: Set<Int>) -> Set<Int> {
        let heard = (0..<trackCount).filter { !it.lanes[$0].isEmpty && !silent.contains($0) }
        func engine(_ t: Int) -> Int { Int(p.sounds[t][P.engine]) }
        func pitch(_ t: Int) -> Double { let n = it.lanes[t].steps.filter(\.on).map(\.note); return Double(n.reduce(0, +)) / Double(max(1, n.count)) + Double(p.sounds[t][P.tune]) }
        let kick = heard.filter { engine($0) == 21 }, snare = heard.filter { engine($0) == 22 }, perc = heard.filter { [17, 18, 23].contains(engine($0)) }
        var tune = heard.filter { !EngineInfo.drums.contains(engine($0)) }
        var bass: [Int] = []
        if tune.count > 1, let low = tune.min(by: { pitch($0) < pitch($1) }), pitch(low) < 52 { bass = [low]; tune.removeAll { $0 == low } }
        // dans l'ordre où elles entrent
        let order: [Int] = Array(tune.prefix(1)) + perc + bass + Array(tune.dropFirst()) + snare + kick, n = order.count
        var on: Set<Int>
        switch level {
        case .all: on = Set(order)
        case .few: on = Set(order.prefix((n * 35 + 99) / 100))
        case .most: on = Set(order.prefix((n * 65 + 99) / 100))
        case .lift: on = Set(order).subtracting(kick.isEmpty ? order.suffix(n > 1 ? 1 : 0) : kick)
        case .air: on = Set(tune); if on.isEmpty || on.count == n { on = Set(order.suffix((n + 1) / 2)).subtracting(kick) }
        }
        if on.isEmpty { on = Set(order) }
        return Set(heard).subtracting(on)
    }

    /// Comment passer d'un niveau au suivant (nil : c'est la fin), avec ce que le motif a pour le jouer.
    static func leave(_ from: Level, _ to: Level?, kick: Bool, perc: Bool, _ n: Int) -> Int {
        let pick: [Int]
        switch (from, to) {
        case (_, nil): pick = [TR_EXIT_ECHO, TR_EXIT_TAPE, TR_EXIT_CLOSE]
        case (.all, .all?): pick = [TR_EXIT_FILL, TR_EXIT_KICK, TR_EXIT_NONE]
        case (_, .all?): pick = [TR_EXIT_SNARE, TR_EXIT_HUSH, TR_EXIT_ROLL]        // le kick arrive
        case (.all, .air?): pick = [TR_EXIT_ECHO, TR_EXIT_CLOSE, TR_EXIT_TAPE]
        case (.all, _), (.lift, .few?), (.lift, .air?): pick = [TR_EXIT_ECHO, TR_EXIT_CLOSE]
        default: pick = [TR_EXIT_OPEN, TR_EXIT_NONE, TR_EXIT_ECHO]
        }
        let fits = pick.filter { !($0 == TR_EXIT_KICK && !kick) && !([TR_EXIT_FILL, TR_EXIT_SNARE].contains($0) && !perc) }
        return fits[n % fits.count]
    }

    /// Les versions dont le morceau a besoin (l'original en tête, trois autres au plus), et ses parties ; `pattern` y est le rang d'une version.
    static func make(_ p: Project, _ q: Int, room: Int, tracks: Set<Int>, silent: Set<Int>, seed: Int) -> (versions: [Pattern], parts: [SongPart]) {
        let base = p.patterns[q], long = base.longest
        var versions = [base]
        let doses = [[], [1], [0, 2], [0, 1, 2]][max(0, min(3, room))]
        for d in doses {
            for k in 0..<20 { let v = Vary.make(p, q, dose: d, tracks: tracks, seed: 500_000 + seed * 100 + k); if !versions.contains(v) { versions.append(v); break } }
        }
        let plan = plans[((seed % plans.count) + plans.count) % plans.count]
        func plays(_ e: Set<Int>) -> Bool { (0..<trackCount).contains { !base.lanes[$0].isEmpty && !silent.contains($0) && e.contains(Int(p.sounds[$0][P.engine])) } }
        let kick = plays([21]), perc = plays([17, 18, 22, 23])
        let parts = plan.enumerated().map { i, s -> SongPart in
            // moins de place, moins de versions : la plus proche de celle qu'il fallait
            let v = versions.count < 2 ? 0 : s.version == 0 ? 0 : max(1, (s.version * (versions.count - 1) + 1) / 3)
            return SongPart(pattern: min(v, versions.count - 1), turns: max(1, min(64, Int((Double(s.bars * 16) / Double(long)).rounded()))), mutes: mutes(p, versions[min(v, versions.count - 1)], s.level, silent: silent),
                            leave: leave(s.level, i + 1 < plan.count ? plan[i + 1].level : nil, kick: kick, perc: perc, seed / plans.count + i))
        }
        return (versions, parts)
    }
}
