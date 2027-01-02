import AppKit
import CTresse

/// Le second son d'une piste. Son oscillateur joue en même temps que celui de la piste, et FONDU dose les deux.
/// `home` et `to` : les deux bouts du chemin, en entier ; les oscillateurs qui sonnent sont celui de la piste et celui de `to`.
struct Twin: Equatable { var home: [Float], to: [Float], wave = "", from = "", name = "" }
struct FileTwin: Codable {
    var piste: Int?, de: String, vers: String, depart: [String: Float], arrivee: [String: Float], wav: String?
    init(_ t: Twin, _ k: Int? = nil) { func d(_ v: [Float]) -> [String: Float] { Dictionary(uniqueKeysWithValues: zip(P.all.map(\.key), v)) }; piste = k.map { $0 + 1 }; de = t.from; vers = t.name; depart = d(t.home); arrivee = d(t.to); wav = t.wave.isEmpty ? nil : t.wave }
    var twin: Twin { func r(_ d: [String: Float]) -> [Float] { P.all.map { $0.clamp(d[$0.key] ?? $0.start) } }; return Twin(home: r(depart), to: r(arrivee), wave: wav.flatMap { Waves.valid($0) ? $0 : nil } ?? "", from: String(de.prefix(60)), name: String(vers.prefix(60))) }
}

/// CROISER : un son glisse vers un autre. Les boutons glissent ; ce qui se choisit dans une liste bascule à mi-chemin.
enum Cross {
    /// Deux oscillateurs différents, ou deux WAV : aucun bouton ne les relie, il faut les fondre.
    static func apart(_ a: Preset, _ b: Preset) -> Bool {
        let e = Int(a.sound[P.engine]); guard e == Int(b.sound[P.engine]) else { return true }
        return e == Waves.engine && (a.wave != b.wave || a.sound[P.grain] != b.sound[P.grain] || Waves.cuts(a.sound) != Waves.cuts(b.sound) || Waves.cuts(a.sound) > 1)
    }
    /// Ceux qui n'ont de sens qu'avec leur oscillateur.
    private static let own: Set<Int> = [P.harm, P.timbre, P.morph, P.fmAmt, P.timbreAmt, P.morphAmt, P.aux, P.trim]
    private static func parted(_ a: [Float], _ b: [Float], _ l: (rate: Int, amt: Int, dest: Int, shape: Int)) -> Bool { [l.rate, l.dest, l.shape].contains { a[$0] != b[$0] } }
    static func mix(_ a: Preset, _ b: Preset, _ x: Float) -> [Float] {
        if x <= 0 { return a.sound }; if x >= 1 { return b.sound }
        let jump = apart(a, b), far = x >= 0.5
        var s = P.all.map { k -> Float in
            let u = a.sound[k.id], v = b.sound[k.id]
            if k.steps != nil || (jump && own.contains(k.id)) { return far ? v : u }
            return k.id == P.trim ? exp(log(max(0.01, u)) * (1 - x) + log(max(0.01, v)) * x) : u + (v - u) * x
        }
        // un LFO qui change de but s'éteint d'abord, puis revient sur l'autre
        for l in P.lfos where parted(a.sound, b.sound, l) { s[l.amt] = far ? b.sound[l.amt] * (2 * x - 1) : a.sound[l.amt] * (1 - 2 * x) }
        return s
    }
    /// LE FONDU : l'oscillateur de la piste reste celui du départ, l'autre est à côté ; ce qui leur est commun glisse.
    static func blend(_ a: Preset, _ b: Preset, _ x: Float) -> [Float] { var s = mix(a, b, x); for k in P.voiced { s[k] = a.sound[k] }; s[P.blend] = x; return s }
    static func twin(_ a: Preset, _ b: Preset) -> Twin { Twin(home: a.sound, to: b.sound, wave: Int(b.sound[P.engine]) == Waves.engine ? b.wave : "", from: a.name, name: b.name) }
    static func wave(_ a: Preset, _ b: Preset, _ x: Float) -> String { let p = x >= 0.5 ? b : a; return Int(p.sound[P.engine]) == Waves.engine ? p.wave : "" }
    static func name(_ a: Preset, _ b: Preset, _ x: Float) -> String { x <= 0 ? a.name : x >= 1 ? b.name : "\(a.name.isEmpty ? "SON LIBRE" : a.name) × \(b.name.isEmpty ? "SON LIBRE" : b.name)" }
    /// Ce que MACRO doit atteindre pour faire le même chemin. Le calibre n'est pas à lui : NIVEAU le remplace.
    static func aims(_ a: Preset, _ b: Preset, level: Float, on t: Int) -> [Aim: Float] {
        let two = apart(a, b); var out: [Aim: Float] = two ? [Aim(t: t, p: P.blend): 1] : [:]
        for k in P.moves where !Preset.kept.contains(k) && k != P.blend && !(two && P.voiced.contains(k)) {
            let l = P.lfos.first { $0.amt == k }, to = l.map { parted(a.sound, b.sound, $0) } == true ? 0 : b.sound[k]
            if to != a.sound[k] { out[Aim(t: t, p: k)] = to }
        }
        if two { return out }
        let l = min(1, level * (b.sound[P.trim] / max(0.01, a.sound[P.trim])).squareRoot())
        if abs(l - level) > 0.005 { out[Aim(t: t, p: P.level)] = l }
        return out
    }
    /// Le portrait d'un son : une étoile, une pointe par bouton.
    static func face(_ s: [Float]) -> [CGFloat] { [P.harm, P.filter, P.timbre, P.drive, P.morph, P.crush, P.decay, P.delay, P.color, P.reverb].map { let k = P.all[$0]; return CGFloat((s[$0] - k.low) / (k.high - k.low)) } }
}

final class CrossPanel {
    enum Spot: Hashable { case path, source(Int), back, next, swap, macro, keep, pick(Int) }
    var project: () -> Project = { Project() }, track: () -> Int = { 0 }
    /// Écrit le mélange sur la piste ; `hold` ouvre et ferme le geste.
    /// Écrit le mélange : le son, son WAV, son nom, et le second son s'il y en a un. `onlyBlend` : seul le fondu bouge, il est en train de s'enregistrer.
    var write: ([Float], String, String, Twin?, Bool) -> Void = { _, _, _, _, _ in }, writing: () -> Bool = { false }, used: () -> Bool = { false }, now: () -> Float? = { nil }, hold: (Bool) -> Void = { _ in }, toMacro: () -> Void = {}, keep: () -> Void = {}, listen: () -> Void = {}
    var hovered: Spot?
    private(set) var x: Float = 0, a = Preset(name: "", root: 48, sound: P.all.map(\.start))
    var b: Preset?
    private(set) var source = 0
    private var page = 0, last: [Float] = [], whose = -1, dragging = false, trail: [(a: Preset, b: Preset?, x: Float, last: [Float])] = [], memory: [Int: (a: Preset, b: Preset?, x: Float, last: [Float])] = [:]
    static let field = CGRect(x: 14, y: 28, width: 688, height: 106), low: CGFloat = 72, high: CGFloat = 644

    static func box(_ s: Spot) -> CGRect {
        switch s {
        case .path: return field
        case .source(let i): return [CGRect(x: 14, y: 142, width: 126, height: 22), CGRect(x: 144, y: 142, width: 82, height: 22), CGRect(x: 230, y: 142, width: 50, height: 22)][i]
        case .back: return CGRect(x: 288, y: 142, width: 24, height: 22)
        case .next: return CGRect(x: 372, y: 142, width: 24, height: 22)
        case .swap: return CGRect(x: 404, y: 142, width: 78, height: 22)
        case .macro: return CGRect(x: 486, y: 142, width: 126, height: 22)
        case .keep: return CGRect(x: 616, y: 142, width: 86, height: 22)
        case .pick(let i): return CGRect(x: 14 + CGFloat(i % 4) * 173, y: 172 + CGFloat(i / 4) * 23, width: 169, height: 20)
        }
    }
    static let spots: [Spot] = [.path, .back, .next, .swap, .macro, .keep] + (0..<3).map { .source($0) } + (0..<12).map { .pick($0) }
    func at(_ q: CGPoint) -> Spot? { Self.spots.first { Self.box($0).contains(q) } }

    private func mine(_ s: [Float]) -> [Float] { s.indices.map { Preset.kept.contains($0) ? 0 : s[$0] } }
    private func heard(_ t: Int) -> Preset { let p = project(), w = Int(p.sounds[t][P.engine]) == Waves.engine; return Preset(name: p.labels[t], root: 48, sound: p.sounds[t], wave: w ? p.waves[t] : "") }
    /// Le départ est le son de la piste. S'il a changé ailleurs, on repart de lui.
    func sync() {
        let t = track()
        // un fondu en cours : le projet sait tout
        if let w = project().twins[t] {
            if whose != t { if whose >= 0 { memory[whose] = (a, b, x, last) }; whose = t; page = 0; trail = [] }
            let s = project().sounds[t]; x = s[P.blend]
            var u = Preset(name: w.from, root: 48, sound: w.home, wave: project().waves[t]), v = Preset(name: w.name, root: 48, sound: w.to, wave: w.wave)
            for k in P.voiced { u.sound[k] = s[k] }; u.sound[P.blend] = 0; v.sound[P.blend] = 0
            // un effet tourné à la main pendant le fondu : les deux bouts le suivent
            let want = Cross.mix(u, v, x)
            for k in P.all where !P.voiced.contains(k.id) && !Preset.kept.contains(k.id) && k.id != P.blend && abs(s[k.id] - want[k.id]) > 1e-4 {
                if k.steps != nil || P.lfos.contains(where: { $0.amt == k.id }) { u.sound[k.id] = s[k.id]; v.sound[k.id] = s[k.id] } else { let d = s[k.id] - want[k.id]; u.sound[k.id] = k.clamp(u.sound[k.id] + d); v.sound[k.id] = k.clamp(v.sound[k.id] + d) }
            }
            a = u; b = v; last = mine(s); return
        }
        if t != whose { if whose >= 0 { memory[whose] = (a, b, x, last) }; whose = t; page = 0; trail = []; if let m = memory[t] { (a, b, x, last) = m } else { b = nil; x = 0; last = [] } }
        let now = heard(t); if mine(now.sound) != last {
            // ⌘Z et ⇧⌘Z : l'étoile revient où elle était
            let here = mine(now.sound); if let m = trail.last(where: { $0.last == here }) { a = m.a; b = m.b ?? b; x = m.x; last = here; return }
            a = now; x = 0; last = mine(now.sound); if b.map({ mine($0.sound) == last }) == true { b = nil }; mark()
        }
    }
    private func mark() { trail.append((a, b, x, last)); if trail.count > 80 { trail.removeFirst() } }
    var list: [Preset] {
        let t = track()
        switch source {
        case 0: return Presets.all.flatMap(\.presets).filter { $0.twin == nil && $0.sound[P.engine] == a.sound[P.engine] }
        case 1: return (0..<trackCount).filter { $0 != t && project().twins[$0] == nil }.map { var p = heard($0); p.name = "\($0 + 1) " + (p.name.isEmpty ? EngineInfo.all[Int(p.sound[P.engine])].short : p.name); return p }
        default: return Presets.all.flatMap(\.presets).filter { $0.twin == nil }
        }
    }
    private var pages: Int { max(1, (list.count + 11) / 12) }
    /// `settled` : la main a lâché. Un fondu arrivé au bout n'a plus besoin de deux oscillateurs, sauf si MACRO ou un mouvement s'en sert.
    func put(_ v: Float, settled: Bool = false) {
        guard let b = b else { return }
        let two = Cross.apart(a, b) && !(settled && (v <= 0 || v >= 1) && !used()), only = two && writing() && project().twins[track()] != nil
        x = v; let s = two ? Cross.blend(a, b, v) : Cross.mix(a, b, v); last = mine(s)
        write(s, two ? Int(a.sound[P.engine]) == Waves.engine ? a.wave : "" : Cross.wave(a, b, v), Cross.name(a, b, two && used() ? 0.5 : v), two ? Cross.twin(a, b) : nil, only)
    }
    func down(_ q: CGPoint) {
        sync()
        switch at(q) {
        case .path: if b != nil { dragging = true; hold(true); drag(q) }
        case .source(let i): source = i; page = 0
        case .back: page = (page + pages - 1) % pages
        case .next: page = (page + 1) % pages
        case .swap: if let c = b { hold(true); b = a; a = c; put(1 - x, settled: true); hold(false); mark() }
        case .macro: toMacro()
        case .keep: keep()
        case .pick(let i):
            let l = list, k = page * 12 + i; guard l.indices.contains(k) else { return }
            b = l[k]; hold(true); if x == 0, !used() { x = 0.5 }; put(x, settled: true); hold(false); mark(); listen()
        case nil: break
        }
    }
    func drag(_ q: CGPoint) {
        guard dragging else { return }
        let v = Float(max(0, min(1, (q.x - Self.low) / (Self.high - Self.low)))); put(v < 0.015 ? 0 : v > 0.985 ? 1 : v)
    }
    func up() { if dragging { dragging = false; if !writing() { put(x, settled: true) }; hold(false); mark(); listen() } }

    private func chip(_ s: Spot, _ t: String, _ on: Bool, _ live: Bool = true) {
        let r = Self.box(s); (on ? Ink.orange : hovered == s && live ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(r, 4).fill()
        Ink.center(Ink.text(t, 9.5, !live ? Ink.c(0xF2F2F2, 0.3) : on ? Ink.black : Ink.c(0xF2F2F2), bold: true), r.midX, r.midY)
    }
    private func star(_ c: CGPoint, _ r: CGFloat, _ s: [Float], _ fill: NSColor, _ edge: NSColor) {
        let f = Cross.face(s), l = NSBezierPath()
        for (i, v) in f.enumerated() { let g = Double(i) / Double(f.count) * 2 * .pi - .pi / 2, d = r * (0.25 + 0.75 * v), q = CGPoint(x: c.x + cos(g) * d, y: c.y + sin(g) * d); i == 0 ? l.move(to: q) : l.line(to: q) }
        l.close(); l.lineJoinStyle = .round; fill.setFill(); l.fill(); edge.setStroke(); l.lineWidth = 2; l.stroke()
    }
    private func short(_ s: String, _ n: Int) -> String { s.isEmpty ? "SON LIBRE" : s.count > n ? s.prefix(n - 1) + "…" : s }
    func draw() {
        sync()
        let x = dragging ? self.x : now() ?? self.x
        let soft = Ink.c(0xF2F2F2, 0.5), ink = Ink.c(0xF2F2F2), f = Self.field, y = f.minY + 46, l = list
        Ink.text("CROISER · PISTE \(track() + 1)", 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        Ink.c(0x141210).setFill(); Ink.round(f, 5).fill()
        let here = Self.low + CGFloat(x) * (Self.high - Self.low)
        Ink.c(0x2E2E2E).setFill(); Ink.round(CGRect(x: Self.low, y: y - 2, width: Self.high - Self.low, height: 4), 2).fill()
        star(CGPoint(x: Self.low, y: y), 32, a.sound, Ink.c(0x2A2622), Ink.c(0xB8B2A8)); Ink.center(Ink.text(short(a.name, 20), 9, ink, bold: true), max(f.minX + 62, Self.low), f.maxY - 12)
        if let b = b {
            let apart = Cross.apart(a, b)
            star(CGPoint(x: Self.high, y: y), 32, b.sound, Ink.c(0x2A2622), Ink.c(0xB8B2A8)); Ink.center(Ink.text(short(b.name, 20), 9, ink, bold: true), min(f.maxX - 62, Self.high), f.maxY - 12)
            // les étapes du chemin, puis le son qu'on tient
            for i in 1..<8 { let u = Float(i) / 8; star(CGPoint(x: Self.low + CGFloat(u) * (Self.high - Self.low), y: y), 15, Cross.mix(a, b, u), Ink.c(0x141210), Ink.c(0xF97316, 0.35)) }
            // deux oscillateurs : ce que chacun donne, l'un descend, l'autre monte
            if apart { for (i, up) in [(0, false), (1, true)] { let l = NSBezierPath(); for j in 0...40 { let u = CGFloat(j) / 40, h = up ? sin(u * .pi / 2) : cos(u * .pi / 2), q = CGPoint(x: Self.low + u * (Self.high - Self.low), y: f.maxY - 24 - h * 74); j == 0 ? l.move(to: q) : l.line(to: q) }; l.lineWidth = 1.5; Ink.c(i == 0 ? 0xB8B2A8 : 0xF97316, 0.35).setStroke(); l.stroke() } }
            star(CGPoint(x: here, y: y), 36, Cross.mix(a, b, x), Ink.orange, Ink.c(0xF2F2F2))
            Ink.center(Ink.text("\(Int((x * 100).rounded())) %" + (apart ? " · FONDU" : ""), 9, soft, bold: true), f.midX, f.maxY - 12)
        } else { Ink.center(Ink.text("CHOISIS L'AUTRE SON, EN BAS", 15, Ink.orange, bold: true, kern: 1), f.midX + 30, y) }
        for (i, n) in ["MÊME OSCILLATEUR", "MES PISTES", "TOUS"].enumerated() { chip(.source(i), n, source == i) }
        chip(.back, "◀", false, pages > 1); chip(.next, "▶", false, pages > 1); Ink.center(Ink.text("\(page + 1)/\(pages)", 9.5, soft, bold: true), 342, 153)
        chip(.swap, "ÉCHANGER", false, b != nil); chip(.macro, "CONFIER À MACRO", false, b != nil); chip(.keep, "GARDER…", false, b != nil)
        for i in 0..<12 where page * 12 + i < l.count {
            let p = l[page * 12 + i], on = p == b, r = Self.box(.pick(i)); (on ? Ink.orange : hovered == .pick(i) ? Ink.c(0x3A3A3A) : Ink.c(0x1A1A1A)).setFill(); Ink.round(r, 4).fill()
            Ink.text(short(p.name, 17), 9.5, on ? Ink.black : ink, bold: true).draw(at: CGPoint(x: r.minX + 7, y: r.midY - 6.5))
            let e = Ink.text(EngineInfo.all[Int(p.sound[P.engine])].short, 8, on ? Ink.black : soft); e.draw(at: CGPoint(x: r.maxX - 6 - e.size().width, y: r.midY - 5))
        }
        let hint: String
        switch hovered {
        case .path: hint = b.map { !$0.wave.isEmpty && Waves.get($0.wave) == nil } == true ? "Le WAV « \(Waves.title(b!.wave)) » est introuvable : ce son ne joue pas" : b == nil ? "À gauche, le son de la piste · choisis l'autre en bas" : b.map { Cross.apart(a, $0) } == true ? "Glisser : les deux oscillateurs jouent ensemble · avec REC, en lecture, le geste s'écrit dans le motif" : "Glisser : d'un son à l'autre · le niveau, la place et le groove de la piste ne bougent pas"
        case .source(let i): hint = ["Les sons faits avec le même oscillateur : ils se transforment sans saut", "Les sons de tes autres pistes", "Tous les sons · deux oscillateurs différents se fondent, et demandent deux fois plus de calcul"][i]
        case .swap: hint = "L'arrivée devient le départ · le son ne change pas"
        case .macro: hint = "Le gros bouton fera ce chemin, et pourra le suivre tout seul avec son TRACÉ"
        case .keep: hint = "Range ce croisement dans SONS, LES TIENS"
        case .pick: hint = "Clic : croiser avec ce son"
        default: hint = b == nil ? "Deux sons, et tous ceux qui existent entre les deux" : b.map { Cross.apart(a, $0) } == true && self.x > 0 && self.x < 1 ? "HARMONICS, TIMBRE, MORPH… règlent le son le plus proche : " + short(self.x < 0.5 ? a.name : b!.name, 24) : "Glisse l'étoile orange · ⌘Z : revenir"
        }
        Ink.text(hint, 9.5, soft).draw(at: CGPoint(x: 14, y: 250))
    }
}
