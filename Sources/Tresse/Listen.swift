import CTresse
import Foundation

/// GROOVE D'UN WAV : où tombent les coups d'une boucle, et ce que ça donne en DÉCALAGE, BALANCEMENT et HUMAIN.
enum Listen {
    /// En pas : le décalage sur le temps, la place du pas d'après, l'écart moyen autour.
    struct Feel: Equatable { var push = 0.0, weak: Double?, loose = 0.0, count = 0 }
    struct Result { var low = Feel(), mid = Feel(), high = Feel(), all = Feel() }

    private static func median(_ v: [Double]) -> Double { let s = v.sorted(); return s.isEmpty ? 0 : s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2 }
    /// Un passe-bande du second ordre, aller simple.
    private static func band(_ v: ArraySlice<Float>, low: Double, high: Double) -> [Float] {
        let r = Double(TR_RATE), a = Float(exp(-2 * .pi * low / r)), b = Float(1 - exp(-2 * .pi * high / r)); var h1: Float = 0, h2: Float = 0, x1: Float = 0, x2: Float = 0, l1: Float = 0, l2: Float = 0
        return v.map { x in h1 = a * (h1 + x - x1); x1 = x; h2 = a * (h2 + h1 - x2); x2 = h1; l1 += b * (h2 - l1); l2 += b * (l1 - l2); return l2 }
    }
    static let hop = 48
    /// Les coups d'une bande, en millisecondes ; leur force, sur le plus fort d'entre eux.
    static func hits(_ v: [Float]) -> [(at: Double, force: Double)] {
        let n = v.count / hop, wide = 30; guard n > 40 else { return [] }
        var e = (0..<n).map { i -> Double in var s: Float = 0; for j in i * hop..<(i + 1) * hop { s = max(s, abs(v[j])) }; return Double(s) }
        // la crête, retenue quelques millisecondes : une onde grave n'est pas une suite de coups
        for i in 1..<n { e[i] = max(e[i], e[i - 1] * 0.94) }
        let top = e.max() ?? 0; guard top > 1e-4 else { return [] }
        var out: [(at: Double, force: Double)] = [], i = 0
        while i < n {
            // avant le fichier, le silence ; une queue qui grésille ne dépasse pas ce qu'elle vient d'être
            let base = i < 10 ? 0 : e[max(0, i - 45)...(i - 10)].max()!
            guard e[i] - base > 0.12 * top else { i += 1; continue }
            // l'attaque est là où le son monte pour de bon : un charley juste avant la caisse n'est pas la caisse
            let peak = e[i..<min(n, i + wide)].max()!; var j = i; while j + 1 < n, e[j] < base + 0.35 * (peak - base) { j += 1 }
            out.append((Double(j), (peak - base) / top)); i = j + wide + 5
        }
        return out
    }
    private static func feel(_ h: [(at: Double, force: Double)], step: Double, shift: Double) -> Feel {
        var strong: [Double] = [], weak: [Double] = []; let floor = (h.map(\.force).max() ?? 0) * 0.3
        for x in h where x.force > floor { let u = (x.at - shift) / step, pair = (u / 2 + 0.1).rounded(.down), r = u - 2 * pair; if r < 0.55 { strong.append(r) } else if r < 1.75 { weak.append(r - 1) } }
        // les fioritures, loin de la foule, ne comptent pas
        func core(_ v: [Double]) -> [Double] { let m = median(v); return v.filter { abs($0 - m) < 0.22 } }
        let s = core(strong), w = core(weak), ms = median(s), mw = median(w), off = s.map { $0 - ms } + w.map { $0 - mw }
        let loose = off.count < 6 ? 0 : (off.reduce(0) { $0 + $1 * $1 } / Double(off.count)).squareRoot()
        return Feel(push: s.count >= 2 ? ms : 0, weak: w.count >= 2 ? mw : nil, loose: loose, count: s.count + w.count)
    }
    /// `beats` : ce que dure le fichier, en temps. Rien si les coups n'y sont pas nets.
    static func hear(_ v: [Float], beats: Int) -> Result? {
        guard beats > 0, v.count > Int(TR_RATE) / 2 else { return nil }
        let step = Double(v.count) / Double(hop) / Double(beats * 4); guard step > 40, step < 400 else { return nil }
        let some = v.prefix(Int(step * Double(hop) * 4) * 64), low = hits(band(some, low: 30, high: 140)), mid = hits(band(some, low: 250, high: 2500)), high = hits(band(some, low: 7000, high: 18000))
        // le fichier peut commencer un peu avant la musique : la grosse caisse, sur les temps, dit où est la grille
        func early(_ h: [(at: Double, force: Double)]) -> [Double] { let big = (h.map(\.force).max() ?? 0) * 0.5; return h.filter { $0.force > big }.compactMap { let b = $0.at / step / 4, d = (b - b.rounded()) * 4; return abs(d) < 0.45 ? d * step : nil } }
        let anchor = early(low).count >= 2 ? early(low) : early(mid + high); guard !anchor.isEmpty else { return nil }
        let shift = median(anchor)
        var r = Result(low: feel(low, step: step, shift: shift), mid: feel(mid, step: step, shift: shift), high: feel(high, step: step, shift: shift), all: feel(low + mid + high, step: step, shift: shift))
        guard r.all.count >= 6 else { return nil }
        for k in [\Result.low, \.mid, \.high] { if r[keyPath: k].count < 3 { r[keyPath: k] = r.all; r[keyPath: k].push = 0 }; if r[keyPath: k].weak == nil { r[keyPath: k].weak = r.all.weak } }
        return r
    }
    /// Grosse caisse et basse suivent le bas du spectre, la caisse le milieu, charleys et percussions le haut, le reste un peu de tout.
    static func wear(_ r: Result, _ p: inout Project) {
        let ms = 15_000 / Double(p.global[G.tempo]), swing = Double(p.global[G.swing])
        for t in 0..<trackCount {
            let f: Feel
            switch Groove.part(p, t) { case 0, 4: f = r.low; case 1: f = r.mid; case 2, 3: f = r.high; default: f = Feel(push: r.all.push, weak: r.all.weak, loose: r.all.loose, count: r.all.count) }
            let push = abs(f.push * ms) < 6 ? 0 : f.push
            p.sounds[t][P.push] = Float(max(-1, min(1, push / Double(TR_LEAN))))
            let own = f.weak.map { max(0, min(1, ($0 - push) * 2)) } ?? swing, sway = own - swing
            p.sounds[t][P.sway] = Float(abs(sway) < 0.05 ? 0 : max(-1, min(1, sway)))
            // l'écart d'une main de Tresse vaut 0,41 fois son plus grand ; en dessous de deux millisecondes, c'est la mesure qui tremble
            p.sounds[t][P.human] = f.loose * ms < 2 ? 0 : Float(min(1, f.loose / (0.41 * Double(TR_WOBBLE))))
        }
    }
    static func said(_ r: Result, _ p: Project) -> String {
        let ms = 15_000 / Double(p.global[G.tempo]); func late(_ f: Feel) -> String { let n = Int((f.push * ms).rounded()); return abs(n) < 6 ? "pile" : (n > 0 ? "+" : "−") + "\(abs(n)) ms" }
        return "caisse \(late(r.mid)), charleys \(late(r.high)), balancement \(Int((50 + max(0, (r.all.weak ?? 0) - r.all.push) * 50).rounded())) %"
    }
}
