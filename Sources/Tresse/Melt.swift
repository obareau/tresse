import AppKit
import CTresse

/// REFONDRE : des pistes du motif deviennent un WAV, effets compris. Une seconde Tresse, sans fenêtre, le calcule pendant que la musique continue.
enum Melt {
    struct Order: Equatable { var from: Set<Int>, to: Int, bars: Int, pattern: Int, empty = true }
    struct Failed: LocalizedError { let errorDescription: String? }

    /// Les pistes qui jouent dans ce motif.
    static func heard(_ p: Project, _ q: Int) -> [Int] { (0..<trackCount).filter { t in let l = p.patterns[q].lanes[t]; return l.steps.prefix(l.length).contains(where: \.on) } }
    /// Une piste dont aucun motif ne se sert.
    static func free(_ p: Project) -> Int? { (0..<trackCount).first { t in p.patterns.allSatisfy { $0.lanes[t].isEmpty } } }
    static func bars(_ p: Project, _ from: Set<Int>, _ q: Int) -> Int { let n = from.map { p.patterns[q].lanes[$0].length }; return n.contains { $0 > 32 } || Set(n.filter { 16 % $0 != 0 }).count > 1 ? 4 : n.contains { $0 != 32 && 16 % $0 != 0 } ? 4 : n.contains(32) ? 2 : 1 }

    /// Le projet tel que la seconde Tresse doit le jouer.
    static func prepared(_ p: Project, _ o: Order) -> Project {
        var x = p; x.song = Song(); x.global[G.volume] = 1
        for t in 0..<trackCount { x.sounds[t][P.mute] = o.from.contains(t) ? 0 : 1 }
        // la piste 1 reste dehors : la pompe creusera le WAV en direct, pas deux fois
        if !o.from.contains(0) { x.global[G.pump] = 0; x.macro.aims[Aim(t: Aim.general, p: G.pump)] = nil }
        return x
    }
    /// Dans la seconde Tresse : joue le motif en boucle, et garde un tour une fois les échos installés. Une voie, sans limiteur.
    static func cook(_ a: [String]) -> Int32 {
        guard a.count == 5, let d = try? Data(contentsOf: URL(fileURLWithPath: a[0])), let p = try? Project(data: d), let q = Int32(a[1]), let bars = Int(a[2]), let mask = Int(a[3]) else { return 2 }
        guard let v = played(p, q, bars, mask) else { return 3 }
        return (try? v.withUnsafeBufferPointer { try Data(buffer: $0).write(to: URL(fileURLWithPath: a[4]), options: .atomic) }) == nil ? 4 : 0
    }
    private static func played(_ p: Project, _ q: Int32, _ bars: Int, _ mask: Int) -> [Float]? {
        tr_boot()
        let st = Store(); st.edit { $0 = p }
        var l = [Float](repeating: 0, count: 480), r = l
        func run(_ s: Double) { for _ in 0..<max(1, Int(s * 100)) { tr_render(&l, &r, 480) } }
        for _ in 0..<40 { st.push(); run(0.01) }
        guard st.missing.isEmpty, p.twins.allSatisfy({ $0.map { $0.wave.isEmpty || Waves.get($0.wave) != nil } ?? true }) else { return nil }
        _ = tr_pattern(q, q); run(0.05); _ = tr_play(true)
        // assez de tours d'avance pour que les queues de l'écho et de la réverbération soient déjà là
        let bar = 240 / Double(p.global[G.tempo]), ahead = max(bars, (4 + bars - 1) / bars * bars)
        run(bar * (Double(ahead) - 0.5)); guard tr_take(Int32(bars), true, true) else { return nil }
        let c = Int(TR_STEMS) * 2; var out: [Float] = [], buf = [Float](repeating: 0, count: c * 2048), mix = [Float](repeating: 0, count: 4096)
        for _ in 0..<Int((Double(bars) + 2) * bar * 100) {
            tr_render(&l, &r, 480); let over = tr_take_state().phase == 0
            while tr_record_read(&mix, 2048) > 0 {}
            while case let n = Int(tr_stems_read(&buf, 2048)), n > 0 {
                for i in 0..<n { var s: Float = 0; for k in 0..<Int(TR_STEMS) where k == trackCount || mask >> k & 1 == 1 { s += buf[i * c + 2 * k] + buf[i * c + 2 * k + 1] }; out.append(s / 2) }
            }
            if over { break }
        }
        return tr_take_state().phase == 0 && !tr_record_lost() && out.count > 1000 && out.allSatisfy(\.isFinite) ? out : nil
    }
    /// Lance la seconde Tresse, et rend le son sur le fil principal.
    static func start(_ p: Project, _ o: Order, then: @escaping (Result<[Float], Error>) -> Void) {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("tresse-\(UUID().uuidString)", isDirectory: true), file = d.appendingPathComponent("projet.tresse"), to = d.appendingPathComponent("son.f32")
        func end(_ r: Result<[Float], Error>) { try? FileManager.default.removeItem(at: d); DispatchQueue.main.async { then(r) } }
        do {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try prepared(p, o).encoded().write(to: file)
            let x = Process(); x.executableURL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
            x.arguments = ["--fondre", file.path, "\(o.pattern)", "\(o.bars)", "\(o.from.reduce(0) { $0 | 1 << $1 })", to.path]
            x.standardOutput = FileHandle.nullDevice; x.standardError = FileHandle.nullDevice
            x.terminationHandler = { x in
                guard x.terminationStatus == 0, let b = try? Data(contentsOf: to) else { return end(.failure(Failed(errorDescription: x.terminationStatus == 3 ? "ce motif ne se laisse pas jouer. Un WAV manque peut-être sur une piste" : "le calcul s'est interrompu (\(x.terminationStatus))"))) }
                let v = b.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
                end(v.contains { abs($0) > 1e-4 } ? .success(v) : .failure(Failed(errorDescription: "ces pistes ne jouent rien dans ce motif")))
            }
            try x.run()
        } catch { end(.failure(error)) }
    }
    /// Le son de la piste qui reçoit le WAV : à lui seul, il sort aussi fort que les pistes qu'il remplace. `gain` : ce que le rangement du fichier lui a donné.
    static func sound(_ w: Wave, gain: Float, pan: Float, bars: Int) -> [Float] {
        var s = P.all.map(\.start); let a = (pan + 1) * .pi / 4, want = 1 / (gain * 1.6 * 1.7 * 1.2 * (cos(a) + sin(a)) / 2)
        s[P.engine] = Float(Waves.engine); s[P.harm] = Waves.harm(1); s[P.timbre] = 1; s[P.morph] = 0; s[P.decay] = 1; s[P.beats] = Float(bars * 4); s[P.pan] = pan
        s[P.hold] = bars <= 2 ? 1 : 0                                   // tenu, le tour suivant prend la suite sans creux ; un pas ne dure pas plus de deux mesures
        s[P.level] = want / 0.49 > 8 ? 1 : 0.7; s[P.trim] = min(8, want / (s[P.level] * s[P.level]))
        return s
    }
    static func name(_ p: Project, _ o: Order) -> String {
        guard o.from.count == 1, let t = o.from.first else { return "FONTE MOTIF \(o.pattern + 1)" }
        let n = p.labels[t].isEmpty ? EngineInfo.all[Int(p.sounds[t][P.engine])].short : p.labels[t]
        return "FONTE " + Recorder.clean(n.replacingOccurrences(of: "~", with: "-").replacingOccurrences(of: "FONTE ", with: ""))
    }
    /// Pose le WAV : un seul pas le joue, et les pistes fondues se taisent dans ce motif.
    static func lay(_ w: Wave, gain: Float, _ o: Order, _ p: inout Project) {
        let pan = o.from.count == 1 && p.patterns[o.pattern].lanes[o.from.first!].motion[P.pan] == nil ? p.sounds[o.from.first!][P.pan] : 0
        if o.empty { for t in o.from { p.patterns[o.pattern].lanes[t].steps = Lane().steps; p.patterns[o.pattern].lanes[t].motion = [:] } }
        p.sounds[o.to] = sound(w, gain: gain, pan: pan, bars: o.bars); p.twins[o.to] = nil; p.arps[o.to] = Arp()
        for a in p.macro.aims.keys where a.t == o.to { p.macro.aims[a] = nil }
        if p.scale.on { p.scale.free.insert(o.to) }                     // un mélange n'est pas une note : la gamme ne le transpose pas
        var l = Lane(); l.length = o.bars * 16; l.steps[0] = Step(on: true, note: Int(TR_WAV_ROOT), vel: 127); l.steps[0].len = min(254, l.length * 8 + 2)
        p.patterns[o.pattern].lanes[o.to] = l
    }
}

/// L'écran REFONDRE : à gauche ce qui fond, à droite la piste qui reçoit.
final class MeltPanel {
    enum Spot: Hashable { case from(Int), to(Int), all, bars(Int), empty, go }
    var project: () -> Project = { Project() }, track: () -> Int = { 0 }, pattern: () -> Int = { 0 }, go: (Melt.Order) -> Void = { _ in }
    var hovered: Spot?, busy = false, empty = true
    private var from: Set<Int>?, to: Int?, bars: Int?
    private static let sizes = [1, 2, 4]
    private static func row(_ t: Int) -> CGFloat { 30 + CGFloat(t) * 22 }
    static func box(_ s: Spot) -> CGRect {
        switch s {
        case .from(let t): return CGRect(x: 12, y: row(t), width: 150, height: 20)
        case .to(let t): return CGRect(x: 554, y: row(t), width: 150, height: 20)
        case .all: return CGRect(x: 12, y: 213, width: 150, height: 24)
        case .bars(let i): return CGRect(x: 172 + CGFloat(i) * 56, y: 213, width: 52, height: 24)
        case .empty: return CGRect(x: 346, y: 213, width: 200, height: 24)
        case .go: return CGRect(x: 554, y: 213, width: 150, height: 24)
        }
    }
    static let spots: [Spot] = (0..<trackCount).flatMap { [.from($0), .to($0)] } + [.all, .empty, .go] + sizes.indices.map { .bars($0) }
    func at(_ q: CGPoint) -> Spot? { Self.spots.first { Self.box($0).insetBy(dx: 0, dy: -1).contains(q) } }
    func fresh() { from = nil; to = nil; bars = nil }

    private var heard: [Int] { Melt.heard(project(), pattern()) }
    private var live: [Int] { heard.filter { project().sounds[$0][P.mute] < 0.5 } }
    var order: Melt.Order {
        let p = project(), q = pattern(), h = Set(heard), f = (from ?? [track()]).intersection(h)
        return Melt.Order(from: f, to: to ?? Melt.free(p) ?? (f.contains(track()) || f.isEmpty ? track() : f.min()!), bars: bars ?? Melt.bars(p, f, q), pattern: q, empty: empty)
    }
    func down(_ q: CGPoint) {
        guard !busy, let s = at(q) else { return }
        switch s {
        case .from(let t): guard heard.contains(t) else { return }; var f = order.from; if f.contains(t) { f.remove(t) } else { f.insert(t) }; from = f
        case .to(let t): to = t
        case .all: from = order.from == Set(live) ? [] : Set(live)
        case .bars(let i): bars = Self.sizes[i]
        case .empty: empty.toggle()
        case .go: let o = order; if !o.from.isEmpty { go(o) }
        }
    }
    private func chip(_ s: Spot, _ t: String, _ on: Bool, _ alive: Bool = true) {
        let r = Self.box(s); (on ? Ink.orange : hovered == s && alive ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(r, 4).fill()
        Ink.center(Ink.text(t, 9.5, !alive ? Ink.c(0xF2F2F2, 0.3) : on ? Ink.black : Ink.c(0xF2F2F2), bold: true), r.midX, r.midY)
    }
    /// Les autres motifs où joue la piste qui reçoit : leur son changerait aussi.
    func elsewhere(_ t: Int) -> [Int] { let p = project(); return p.patterns.indices.filter { $0 != pattern() && !p.patterns[$0].lanes[t].isEmpty } }
    func draw(_ st: tr_state_t) {
        let p = project(), o = order, ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5), h = heard, time = CGFloat(busy ? CACurrentMediaTime().truncatingRemainder(dividingBy: 100) * 9 : st.playing ? st.pos * 0.8 : 0)
        Ink.text("REFONDRE · MOTIF \(o.pattern + 1)", 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        let side = Ink.text("VERS LA PISTE", 9, soft, bold: true); side.draw(at: CGPoint(x: 704 - side.size().width, y: 9))
        // les brins choisis se rejoignent au milieu, et repartent en un seul
        let knot = CGPoint(x: 372, y: 117), goal = CGPoint(x: 554, y: Self.box(.to(o.to)).midY)
        func strand(_ a: CGPoint, _ b: CGPoint, _ swing: CGFloat, _ phase: CGFloat, _ wide: CGFloat, _ c: NSColor) {
            let l = NSBezierPath()
            for i in 0...90 { let u = CGFloat(i) / 90, e = u * u * (3 - 2 * u), q = CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * e + sin(u * 22 + phase + time) * swing * sin(u * .pi)); i == 0 ? l.move(to: q) : l.line(to: q) }
            l.lineWidth = wide; l.lineCapStyle = .round; c.setStroke(); l.stroke()
        }
        for t in 0..<trackCount where o.from.contains(t) { strand(CGPoint(x: 164, y: Self.box(.from(t)).midY), knot, 5, CGFloat(t) * 1.7, 2.5, Ink.c(0xF97316, 0.85)) }
        if !o.from.isEmpty {
            strand(knot, goal, 7, 0, 4 + CGFloat(o.from.count), Ink.orange)
            Ink.orange.setFill(); let r = 11 + CGFloat(o.from.count) * 1.5 + (busy ? sin(time) * 3 : 0); NSBezierPath(ovalIn: CGRect(x: knot.x - r, y: knot.y - r, width: 2 * r, height: 2 * r)).fill()
            Ink.sieve(50, Ink.black).setFill(); NSBezierPath(ovalIn: CGRect(x: knot.x - r * 0.55, y: knot.y - r * 0.55, width: 1.1 * r, height: 1.1 * r)).fill()
        }
        func name(_ t: Int) -> String { String((p.labels[t].isEmpty ? EngineInfo.all[Int(p.sounds[t][P.engine])].short : p.labels[t]).prefix(17)) }
        for t in 0..<trackCount { for (s, on, alive) in [(Spot.from(t), o.from.contains(t), h.contains(t)), (.to(t), o.to == t, true)] {
            let r = Self.box(s); (on ? Ink.orange : hovered == s && alive ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(r, 4).fill()
            Ink.text("\(t + 1)", 10, on ? Ink.black : alive ? Ink.orange : soft, bold: true).draw(at: CGPoint(x: r.minX + 7, y: r.midY - 6.5)); Ink.text(name(t), 9, on ? Ink.black : alive ? ink : Ink.c(0xF2F2F2, 0.3), bold: true).draw(at: CGPoint(x: r.minX + 22, y: r.midY - 6))
        } }
        chip(.all, "TOUT LE MOTIF", !live.isEmpty && o.from == Set(live)); for (i, n) in Self.sizes.enumerated() { chip(.bars(i), "\(n) MES", n == o.bars) }
        chip(.empty, empty ? "PUIS VIDER CES PISTES" : "GARDER LEURS PAS", false); chip(.go, busy ? "ÇA FOND…" : "REFONDRE", true, busy || !o.from.isEmpty)
        let other = elsewhere(o.to), many = other.prefix(6).map { "\($0 + 1)" }.joined(separator: ", ") + (other.count > 6 ? "…" : ""), hint: String
        switch hovered {
        case .from(let t): hint = h.contains(t) ? "Clic : la piste \(t + 1) fond avec les autres, ou non" : "La piste \(t + 1) ne joue pas dans ce motif"
        case .to(let t): let e = elsewhere(t); hint = e.isEmpty ? "Le WAV ira sur la piste \(t + 1)" : "La piste \(t + 1) joue aussi dans \(e.count > 1 ? "les motifs" : "le motif") \(e.prefix(6).map { "\($0 + 1)" }.joined(separator: ", ")) : son son y changerait"
        case .all: hint = "Toutes les pistes qui jouent, sauf les muettes"
        case .bars: hint = "La longueur du WAV · une piste plus longue serait coupée"
        case .empty: hint = empty ? "Dans ce motif, les pistes fondues se vident : tu entends la même chose, en WAV · clic : les garder" : "Les pistes fondues continuent de jouer, le WAV s'ajoute · clic : les vider"
        case .go: hint = "Le son, l'écho et la réverb passent dans le WAV, en mono · la musique ne s'arrête pas"
        case nil: hint = o.from.isEmpty ? "Choisis à gauche les pistes à fondre" : other.isEmpty ? "Le WAV se découpe, s'étire ou passe en GRAIN ensuite, dans l'écran WAV" : "Attention : la piste \(o.to + 1) joue aussi dans \(other.count > 1 ? "les motifs" : "le motif") \(many), son son y changera"
        }
        Ink.text(hint, 9.5, hovered == nil && !o.from.isEmpty && !other.isEmpty ? Ink.orange : soft).draw(at: CGPoint(x: 14, y: 248))
    }
}
