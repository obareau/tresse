import AppKit
import AVFoundation
import CTresse

/// Un fichier qu'on lâche sur la façade.
private final class Fall: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard, draggingLocation: NSPoint
    init(_ b: NSPasteboard, _ p: NSPoint) { draggingPasteboard = b; draggingLocation = p }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to p: NSPoint) {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for v: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using f: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}

/// Les vérifications, sans carte son : le moteur calcule aussi vite qu'il peut.
enum SelfTest {
    static var bad = 0
    static func check(_ ok: Bool, _ what: String) { print((ok ? "✓ " : "✗ ") + what); if !ok { bad += 1 } }
    private static func render(_ seconds: Double) -> ([Float], [Float]) {
        let n = Int(seconds * 48_000)
        var l = [Float](repeating: 0, count: n), r = l
        var i = 0
        while i < n {                                   // des blocs biscornus, comme une vraie carte
            let k = min([64, 256, 173, 512][i % 4], n - i)
            l.withUnsafeMutableBufferPointer { a in r.withUnsafeMutableBufferPointer { b in tr_render(a.baseAddress! + i, b.baseAddress! + i, UInt32(k)) } }
            i += k
        }
        return (l, r)
    }
    private static func set(_ t: Int, _ v: [Int: Float]) { for (k, x) in v { _ = tr_set(Int32(t), Int32(k), x) } }
    private static func peak(_ v: ArraySlice<Float>) -> Float { v.reduce(0) { max($0, abs($1)) } }
    private static func rms(_ v: ArraySlice<Float>) -> Float { (v.reduce(0) { $0 + $1 * $1 } / Float(max(1, v.count))).squareRoot() }
    /// La hauteur, par autocorrélation affinée.
    private static func pitch(_ v: ArraySlice<Float>, near f: Double) -> Double {
        let a = Array(v), p = 48_000 / f, n = a.count / 2
        // plusieurs périodes d'écart : l'erreur d'un échantillon s'y divise
        let m = 20.0, c = Int(p * m)
        func r(_ lag: Int) -> Double { var s = 0.0; for i in 0..<n { s += Double(a[i] * a[i + lag]) }; return s }
        let range = Array((c - Int(p * 0.4))...(c + Int(p * 0.4))), v = range.map(r), k = v.indices.max { v[$0] < v[$1] }!
        guard k > 0, k < v.count - 1 else { return 0 }
        let d = (v[k - 1] - v[k + 1]) / (2 * (v[k - 1] - 2 * v[k] + v[k + 1]))
        return 48_000 * m / (Double(range[k]) + d)
    }
    private static func onsets(_ v: [Float], _ level: Float, gap: Int = 2000) -> [Int] {
        var out: [Int] = []
        for i in v.indices where abs(v[i]) > level && (out.isEmpty || i - out.last! > gap) { out.append(i) }
        return out
    }
    private static func hits(_ t: Int) -> Int { let h = tr_state().hits; return withUnsafeBytes(of: h) { Int($0.bindMemory(to: UInt32.self)[t]) } }

    static func run() -> Int32 {
        engines(); timing(); sequence(); live(); files(); wavs(); synced(); grains(); intake(); demo()
        print(bad == 0 ? "\nTOUT EST BON" : "\n\(bad) ÉCHEC(S)")
        return bad == 0 ? 0 : 1
    }

    /// Un fichier de plusieurs voies, pour les essais.
    private static func sound(_ name: String, _ voices: [[Float]], rate: Double = 48_000) -> URL {
        let u = Store.folder.appendingPathComponent(name), f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: AVAudioChannelCount(voices.count))!, b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(voices[0].count))!
        try? FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true); try? FileManager.default.removeItem(at: u)
        b.frameLength = AVAudioFrameCount(voices[0].count); for (c, v) in voices.enumerated() { for i in v.indices { b.floatChannelData![c][i] = v[i] } }
        try! AVAudioFile(forWriting: u, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: voices.count, AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false]).write(from: b)
        return u
    }
    private static func sine(_ f: Double, _ n: Int, rate: Double = 48_000, _ a: Double = 0.8) -> [Float] { (0..<n).map { Float(a * sin(2 * .pi * f * Double($0) / rate)) } }

    /// La fréquence d'une onde courte et simple, par ses passages à zéro.
    private static func rate(_ v: ArraySlice<Float>) -> Double {
        let a = Array(v); var z: [Double] = []
        for i in 1..<a.count where a[i - 1] <= 0 && a[i] > 0 { z.append(Double(i - 1) + Double(-a[i - 1] / (a[i] - a[i - 1]))) }
        return z.count < 3 ? 0 : 48_000 * Double(z.count - 1) / (z.last! - z[0])
    }
    private static func wavs() {
        print("— les WAV")
        func put(_ w: Wave, _ more: [Int: Float] = [:]) { tr_boot(); _ = tr_wav(0, w.data, UInt32(w.data.count)); set(0, [P.engine: 24, P.harm: 0, P.timbre: 1, P.morph: 0, P.decay: 1, P.trim: w.trim].merging(more) { $1 }); _ = render(0.1) }
        func play(_ n: Int, _ s: Double, hold: Double? = nil) -> [Float] { _ = tr_note(0, Int32(n), 110); var v = render(hold ?? s).0; _ = tr_note(0, Int32(n), 0); if let h = hold { v += render(s - h).0 }; return v }
        do {
            let u = sound("la stéréo.wav", [sine(220, 88_200, rate: 44_100), sine(220, 88_200, rate: 44_100)], rate: 44_100), w = try Waves.take(u).wave
            check(abs(w.data.count - 96_000) < 2 && Waves.title(w.id) == "la stéréo", "44,1 kHz stéréo : ramené à 48 kHz et une voie, \(w.data.count) échantillons")
            var ok = true, line = ""
            for (n, f) in [(60, 220.0), (72, 440), (48, 110), (67, 329.63)] { put(w); let v = play(n, 0.8), p = pitch(v[4800..<36_000], near: f); line += String(format: " %.2f", p); ok = ok && abs(1200 * log2(p / f)) < 2 }
            put(w, [P.tune: -12]); let down = pitch(play(60, 0.8)[4800..<36_000], near: 110); ok = ok && abs(down - 110) < 0.2
            check(ok, "à DO4 il joue à sa vitesse, et suit les notes et TON :" + line)
            put(w); var v = play(60, 2.5); let end = v.lastIndex { abs($0) > 1e-3 } ?? 0; check(abs(end - 96_000) < 400, "il va jusqu'à son bout, puis se tait (\(end))")
            check(v[(end + 9600)...].allSatisfy { abs($0) < 1e-5 }, "rien après")
            put(w, [P.decay: 0.3]); v = play(60, 1.5); check(rms(v[40_000..<48_000]) < 0.02 * rms(v[0..<4800]), "DECAY l'éteint avant")
            func jump(_ v: [Float]) -> Float { zip(v, v.dropFirst()).reduce(0) { max($0, abs($1.1 - $1.0)) } }
            put(w); let calm = jump(play(60, 1)); var worst: Float = 0
            for (t, n) in [(Float(0.13), 60), (0.371, 64), (0.05, 55), (0.02, 72)] { put(w, [P.hold: 1, P.timbre: t, P.decay: 0.3]); let x = play(n, 2.5, hold: 2); worst = max(worst, jump(x) * 130.81 / Float(440 * pow(2, Double(n - 69) / 12)) * 2); ok = ok && rms(x[72_000..<96_000]) > 0.5 * rms(x[4800..<24_000]) && rms(x[110_000...]) < 0.01 }
            check(ok && worst < calm * 3, String(format: "TENUE : il boucle sans claquer, et s'arrête avec la note (saut %.4f pour %.4f)", worst, calm))
            try FileManager.default.removeItem(at: u); let st = Store(); st.edit { $0.waves[0] = w.id; $0.sounds[0][P.engine] = 24 }; check(st.missing.isEmpty && Waves.data(w.id) != nil, "l'original jeté, la copie reste")

            // seize morceaux, seize hauteurs
            var steps = [Float](); let tones = (0..<16).map { 200.0 * pow(2, Double($0) / 8) }; for f in tones { steps += sine(f, 6000) }
            let g = try Waves.take(sound("gamme.wav", [steps])).wave; var wrong: [Int] = []
            for cuts in [4, 8, 16] { for i in 0..<cuts { put(g, [P.harm: Waves.harm(cuts), P.morph: Waves.morph(i, of: cuts)]); let v = play(60, 0.25), f = tones[i * 16 / cuts], p = rate(v[600..<5000]), l = v.lastIndex { abs($0) > 1e-3 } ?? 0; if abs(p / f - 1) > 0.02 || abs(l - 96_000 / cuts) > 2500 && l < 11_900 { wrong.append(cuts * 100 + i); print("   \(cuts)/\(i) : \(p) pour \(f), fin \(l)") } } }
            check(wrong.isEmpty, "en 4, 8 et 16 tranches : la bonne, et rien de la suivante \(wrong)")
            // le séquenceur : chaque pas sa tranche, à l'échantillon près
            put(g, [P.harm: Waves.harm(16)]); for i in 0..<16 { var s = Step(on: true, note: 60); s.lock[P.morph] = Waves.morph(15 - i, of: 16); _ = tr_set_step(0, 0, Int32(i), s.c) }
            _ = tr_set_global(Int32(G.tempo), 120); _ = tr_play(true); v = render(2.1).0; wrong = []
            for i in 0..<16 { let a = i * 6000 + 700; if abs(rate(v[a..<(a + 4400)]) / tones[15 - i] - 1) > 0.01 { wrong.append(i + 1) } }
            check(wrong.isEmpty, "seize pas, seize tranches dans l'ordre demandé \(wrong)")
            // l'envers est l'endroit retourné
            let noise = try Waves.take(sound("bruit.wav", [{ var seed: UInt32 = 2027; let n = (0..<48_024).map { _ -> Float in seed = seed &* 1_664_525 &+ 1_013_904_223; return Float(seed >> 8) / 16_777_216 * 1.4 - 0.7 };      // toujours le même bruit
                return (0..<48_000).map { n[$0..<($0 + 24)].reduce(0, +) / 6 } }()])).wave
            put(noise, [P.harm: Waves.harm(4), P.morph: 0.4]); let a = play(60, 0.3); put(noise, [P.harm: Waves.harm(4), P.morph: 0.4, P.aux: 1]); _ = render(0.5); let b = play(60, 0.3)
            let fa = a.firstIndex { abs($0) > 1e-4 } ?? 0, fb = b.firstIndex { abs($0) > 1e-4 } ?? 0; var best = 0.0
            for d in -60...60 { var xy = 0.0, xx = 0.0, yy = 0.0; for i in 2000..<10_000 { let x = Double(a[fa + i]), y = Double(b[fb + 11_999 - i + d]); xy += x * y; xx += x * x; yy += y * y }; best = max(best, xy / (xx * yy).squareRoot()) }
            check(best > 0.9, String(format: "ENVERS joue la même tranche retournée (%.3f)", best))
            // l'accord, la gamme, l'arpège
            put(w, [P.chord: 1]); let many = play(60, 0.5); put(w); let one = play(60, 0.5); check(rms(many[9600...]) > 0.3 * rms(one[9600...]) && zip(many, one).contains { abs($0 - $1) > 0.05 }, "un accord joue plusieurs fois le WAV")
            var p = Project(); p.scale = Scale(on: true, root: 9, mode: 0); p.sounds[0][P.engine] = 24; p.sounds[0][P.harm] = 0; let whole = p.scaled(0); p.sounds[0][P.harm] = Waves.harm(8); check(whole && !p.scaled(0), "la gamme accorde un WAV entier, pas un WAV découpé")
            put(w); _ = tr_arp(0, 0, 1); let h = hits(0); _ = tr_note(0, 60, 100); _ = render(1); _ = tr_note(0, 60, 0); check(hits(0) > h + 3, "l'arpégiateur l'égrène (\(hits(0) - h) notes)")
            // changer de WAV en jouant
            put(w, [P.hold: 1]); _ = tr_note(0, 60, 100); ok = true; for i in 0..<60 { let x = [w, g, noise][i % 3]; ok = ok && tr_wav(0, i % 7 == 6 ? nil : x.data, i % 7 == 6 ? 0 : UInt32(x.data.count)); ok = ok && render(0.02).0.allSatisfy { $0.isFinite && abs($0) < 1 } }; check(ok && !tr_wav(0, w.data, UInt32(TR_WAV_MAX) + 1), "soixante changements en jouant : rien ne casse")
            put(w); _ = tr_note(0, 60, 100); _ = render(0.5); let at = tr_wav_head(0); set(0, [P.engine: 8]); _ = render(0.1); check(abs(at - 0.25) < 0.02 && tr_wav_head(0) < 0, String(format: "la tête de lecture dit où il en est (%.2f)", at))

            // les fichiers
            func fails(_ u: URL) -> Bool { (try? Waves.take(u)) == nil }
            let junk = Store.folder.appendingPathComponent("faux.wav"); try Data("RIFF pas un son".utf8).write(to: junk)
            check(fails(junk) && fails(sound("muet.wav", [[Float](repeating: 0, count: 9000)])) && fails(Store.folder.appendingPathComponent("absent.wav")), "illisible, muet, absent : refusés")
            let anti = try Waves.take(sound("opposé.wav", [sine(300, 20_000), sine(300, 20_000).map { -$0 }])).wave; check(rms(anti.data[...]) > 0.2, "deux voies en opposition ne s'annulent pas")
            let long = try Waves.take(sound("long.wav", [[Float](repeating: 0.5, count: 185 * 48_000)])); check(long.short && long.wave.data.count == Int(TR_WAV_MAX), "plus de trois minutes : coupé, et dit"); try? FileManager.default.removeItem(at: Waves.url(long.wave.id)!)
            let n = try FileManager.default.contentsOfDirectory(atPath: Waves.folder.path).count; _ = try Waves.take(sound("gamme.wav", [steps])); let n2 = try FileManager.default.contentsOfDirectory(atPath: Waves.folder.path).count; check(n2 == n, "le même son deux fois : une seule copie")
            check(!Waves.valid("../../x") && !Waves.valid(".x") && !Waves.valid("") && Waves.url("../x") == nil, "un nom ne sort pas de la bibliothèque")
            p = Project(); p.put(Preset(name: "GAMME", root: 60, sound: { var s = P.all.map(\.start); s[P.engine] = 24; return s }(), wave: g.id), on: 2); p.patterns[0].lanes[2] = Waves.sown(g, 16, 0, note: 60)
            let light = try p.encoded(), full = try p.encoded(carrying: true); let r1 = try Project(data: light), r2 = try Project(data: full); check(r1 == p && r2 == p && Project.cargo(light).isEmpty && full.count > 192_000, "le projet se relit ; enregistré, il emporte ses WAV (\(full.count / 1024) Ko)")
            let was = Waves.data(g.id)!; try FileManager.default.removeItem(at: Waves.url(g.id)!); check((try? p.encoded(carrying: true)) == nil, "un WAV perdu : enregistrer le dit, au lieu de partir sans lui")
            try Waves.unpack(Project.cargo(full)); check(Waves.data(g.id) == was, "ouvert ailleurs, il range ses WAV")
            let bare = String(decoding: try Project().encoded(), as: UTF8.self); check(bare.contains("\"version\" : 1") && !bare.contains("wav") && String(decoding: light, as: UTF8.self).contains("\"version\" : 2"), "sans WAV, le fichier s'écrit comme avant")
            let lost = Store(); lost.edit { $0.sounds[1][P.engine] = 24; $0.waves[1] = "parti~00" }; check(lost.missing == [1] && render(0.1).0.allSatisfy(\.isFinite), "un WAV introuvable : la piste se tait, et c'est dit"); lost.edit { $0.waves[1] = g.id }; check(lost.missing.isEmpty, "reposé, il revient")
            check(Waves.sown(g, 16, 0, note: 60).steps.prefix(16).enumerated().allSatisfy { Waves.slice($1.lock[P.morph], of: 16) == $0 }, "DANS L'ORDRE : une tranche par pas")
            let bar = try Waves.take(URL(fileURLWithPath: Waves.url("tresse:MORCEAU ENTIER")!.path)).wave; let l = Waves.sown(bar, 16, 1, note: 60); check(bar.beats == 8 && l.length == 32 && l.steps[2].on && !l.steps[1].on && Waves.slice(l.steps[0].lock[P.morph], of: 16) == 15, "deux mesures en 16 : un pas sur deux, à rebours ; ses temps sont relus")
            let ours = Presets.families.last!.presets; check(ours.allSatisfy { Waves.get($0.wave) != nil } && Set(ours.map(\.wave)).count == 11, "les \(ours.count) sons WAV de Tresse trouvent leurs onze fichiers")
            ok = true; for (x, f) in [("CORDE", 261.63), ("CLOCHE", 261.63), ("BASSE", 65.41)] { let c = Waves.get("tresse:" + x)!.data, p = pitch(c[4800..<(4800 + (f < 100 ? 60_000 : 40_000))], near: f); ok = ok && abs(1200 * log2(p / f)) < 25; print(String(format: "   %@ : %.2f Hz", x, p)) }; check(ok, "ses notes seules sont des DO justes")
            tr_boot(); set(0, [P.engine: 8]); _ = render(0.1); var pk = [Float](repeating: 0, count: 10); tr_peaks(&pk); var levels: [Float] = []
            for id in ["CHŒUR", "BASSE", "MORCEAU ENTIER"] { let x = Waves.get("tresse:" + id)!; put(x); let v = play(60, 1.5), b = stride(from: 0, to: v.count - 3840, by: 1920).map { rms(v[$0..<($0 + 3840)]) }.max()!; levels.append(b); print(String(format: "   niveau de %@ posé tel quel : %.3f", id, b)) }
        } catch { check(false, "les WAV : \(error)") }
    }

    /// Les attaques d'un son : là où il devient quatre fois plus fort qu'avant.
    private static func strikes(_ v: [Float], _ least: Float = 0.12, _ rise: Float = 2.5) -> [Int] {
        let w = 96, e = stride(from: 0, to: v.count - w, by: w).map { rms(v[$0..<($0 + w)]) }, top = e.max() ?? 1; var at: [Int] = []
        for i in 12..<e.count where e[i] > least * top && e[i] > rise * (e[(i - 10)..<(i - 1)].max() ?? 0) && (at.last.map { i * w - $0 > 2400 } ?? true) { at.append(i * w) }
        return at
    }
    private static func synced() {
        print("— les WAV calés sur le tempo")
        func put(_ w: Wave, _ beats: Int, _ bpm: Float, _ more: [Int: Float] = [:]) { tr_boot(); _ = tr_wav(0, w.data, UInt32(w.data.count)); _ = tr_set_global(Int32(G.tempo), bpm); set(0, [P.engine: 24, P.harm: 0, P.timbre: 1, P.morph: 0, P.decay: 1, P.trim: w.trim, P.beats: Float(beats)].merging(more) { $1 }); _ = render(0.1) }
        func play(_ n: Int, _ s: Double, hold: Double? = nil) -> [Float] { _ = tr_note(0, Int32(n), 110); var v = render(hold ?? s).0; _ = tr_note(0, Int32(n), 0); if let h = hold { v += render(s - h).0 }; return v }
        func jump(_ v: ArraySlice<Float>) -> Float { zip(v, v.dropFirst()).reduce(0) { max($0, abs($1.1 - $1.0)) } }
        do {
            // une note tenue, deux secondes, quatre temps : 120 BPM est sa vitesse
            let tone = try Waves.take(sound("note.wav", [sine(220, 96_000)])).wave; var ok = true, line = ""
            put(tone, 0, 120); let plain = play(60, 2.3), calm = jump(plain[4800..<90_000]), loud = rms(plain[4800..<90_000])
            for bpm in [40, 75, 100, 119, 120, 140, 200, 240] as [Float] { for n in [60, 67, 48] {
                put(tone, 4, bpm); let long = 240 / Double(bpm), v = play(n, long + 0.5), end = Double(v.lastIndex { abs($0) > 1e-3 } ?? 0) / 48_000, f = 220 * pow(2, Double(n - 60) / 12), a = v[4800..<Int(long * 48_000 - 4800)], p = pitch(a.prefix(48_000), near: f)
                let parts = stride(from: a.startIndex, to: a.endIndex - 2400, by: 2400).map { rms(a[$0..<($0 + 2400)]) }, low = parts.min()! / loud, high = parts.max()! / loud, j = jump(a) / calm / Float(f / 220), cents = 1200 * log2(p / f)
                if end < long - 0.01 || end > long + 0.07 || abs(cents) > 4 || low < 0.9 || high > 1.1 || j > 1.6 { ok = false; line += String(format: "\n   %.0f BPM, note %d : fin %.3f pour %.3f, %.1f centièmes, niveau %.2f à %.2f, saut %.2f", bpm, n, end, long, cents, low, high, j) }
            } }
            check(ok, "de 40 à 240 BPM, sur trois notes : la durée suit, la hauteur ne bouge pas, rien ne claque" + line)
            // à son propre tempo, c'est le même son
            for id in ["BOUCLE BRISÉE", "PIANO", "PHRASE DE ROBOT"] {
                let w = Waves.get("tresse:" + id)!; put(w, 0, Float(w.tempo)); let a = play(60, w.seconds); put(w, w.count, Float(w.tempo)); let b = play(60, w.seconds)
                var xy = 0.0, xx = 0.0, yy = 0.0; for i in 0..<(a.count - 4800) { xy += Double(a[i] * b[i]); xx += Double(a[i] * a[i]); yy += Double(b[i] * b[i]) }; let c = xy / (xx * yy).squareRoot(); check(c > 0.98, String(format: "%@ à son tempo : inchangé (%.4f)", id, c))
            }
            // les coups d'une batterie tombent à leur place, une seule fois
            for (id, tempos) in [("BOUCLE BRISÉE", [90, 120, 140, 174, 210]), ("BOUCLE DROITE", [70, 100, 122, 150])] as [(String, [Float])] {
                let w = Waves.get("tresse:" + id)!; put(w, 0, 120); let raw = play(60, w.seconds), base = strikes(raw), real = strikes(raw, 0.03, 1.5)
                for bpm in tempos {
                    put(w, w.count, bpm); let k = w.tempo / Double(bpm), v = play(60, w.seconds * k), got = strikes(v), lead = 72.0
                    let late = base.map { b in got.map { abs(Double($0) - lead - (Double(b) - lead) * k) }.min() ?? 9999 }, most = late.max() ?? 9999
                    let extra = got.filter { g in !real.contains { abs(Double(g) - lead - (Double($0) - lead) * k) < 480 } }.count
                    check(extra == 0 && most < 200, String(format: "%@ à %.0f BPM : les %d coups à leur place (%.1f ms), %d de trop", id, bpm, base.count, most / 48, extra))
                }
            }
            // dans le séquenceur : huit mesures en boucle, sans dériver, même si le tempo change
            let b = Waves.get("tresse:BOUCLE DROITE")!; put(b, 4, 97, [P.hold: 1]); var s = Step(on: true, note: 60); s.len = 254; _ = tr_set_step(0, 0, 0, s.c); _ = tr_set_length(0, 0, 64); for t in 1..<8 { _ = tr_set_length(0, Int32(t), 64) }
            _ = tr_play(true); let bar = 240.0 / 97 * 48_000; var v = render(bar * 2 / 48_000 * 0.97).0
            put(b, 4, 97, [P.hold: 1]); for i in 0..<4 { var s = Step(on: true, note: 60); s.len = 128; _ = tr_set_step(0, 0, Int32(i * 16), s.c) }; _ = tr_set_length(0, 0, 64); set(1, [P.engine: 21, P.level: 0]); _ = tr_play(true); v = render(bar * 8 / 48_000).0
            let all = strikes(v), first = all.filter { Double($0) < bar - 2000 }; let drift = (1..<8).map { m in first.map { f in all.map { abs(Double($0) - Double(f) - Double(m) * bar) }.min()! }.max()! }.max()!; check(drift < 300 && !first.isEmpty, String(format: "huit mesures à 97 BPM : chaque coup retombe à sa place (%.1f ms)", drift / 48))
            put(tone, 4, 120, [P.hold: 1]); _ = tr_note(0, 60, 110); v = []; for i in 0..<60 { _ = tr_set_global(Int32(G.tempo), [60, 240, 90, 133, 40][i % 5]); v += render(0.05).0 }; check(jump(v[4800...]) < 2.5 * calm && v[4800...].allSatisfy(\.isFinite), String(format: "changer de tempo en jouant ne claque pas (%.2f)", jump(v[4800...]) / calm))
            v = []; for i in 0..<20 { set(0, [P.beats: i % 2 == 0 ? 0 : 4]); v += render(0.07).0 }; check(jump(v[...]) < 4 * calm, String(format: "CALÉ se met et s'ôte en jouant (%.2f)", jump(v[...]) / calm))
            // très étiré, à l'envers, en tranches, en accord
            let choir = Waves.get("tresse:CHŒUR")!; put(choir, 64, 60, [P.hold: 1]); v = play(60, 24, hold: 24); let parts = stride(from: 48_000, to: v.count - 24_000, by: 24_000).map { rms(v[$0..<($0 + 24_000)]) }; check(parts.min()! > 0.15 * parts.max()! && peak(v[...]) < 1, String(format: "quatre secondes de chœur en une minute : il tient (%.2f)", parts.min()! / parts.max()!))
            put(tone, 4, 90, [P.aux: 1, P.hold: 1]); v = play(60, 4, hold: 4); check(abs(pitch(v[9600..<57_600], near: 220) - 220) < 0.6 && jump(v[4800...]) < 2.5 * calm, "ENVERS, calé : la hauteur tient, rien ne claque")
            var steps = [Float](); let tones = (0..<16).map { 200.0 * pow(2, Double($0) / 8) }; for f in tones { steps += sine(f, 6000) }; let g = try Waves.take(sound("gamme.wav", [steps])).wave; var wrong: [Int] = []
            for bpm in [80, 170] as [Float] { put(g, 4, bpm, [P.harm: Waves.harm(16)]); for i in 0..<16 { var s = Step(on: true, note: 60); s.lock[P.morph] = Waves.morph(i, of: 16); _ = tr_set_step(0, 0, Int32(i), s.c) }; let n = 15 / Double(bpm) * 48_000; _ = tr_play(true); v = render(n * 16.2 / 48_000).0
                for i in 0..<16 { let a = Int(Double(i) * n) + 600, z = Int(Double(i + 1) * n) - 500; if abs(rate(v[a..<z]) / tones[i] - 1) > 0.03 || rms(v[(z - 800)..<z]) < 0.3 * rms(v[a..<z]) { wrong.append(Int(bpm) * 100 + i + 1) } } }
            check(wrong.isEmpty, "en tranches, chacune remplit son pas, plus lent ou plus vite \(wrong)")
            put(tone, 4, 75, [P.chord: 1]); v = play(60, 3); check(rms(v[9600..<100_000]) > 0.3 * loud && jump(v[9600..<100_000]) < 6 * calm, "en accord")
            put(tone, 1024, 240); _ = play(60, 0.5); put(try Waves.take(sound("court.wav", [sine(300, 700)])).wave, 1, 40, [P.hold: 1]); v = play(60, 1, hold: 0.9); put(tone, 1, 240, [P.tune: 24]); v += play(100, 0.5); check(v.allSatisfy { $0.isFinite && abs($0) < 1 }, "aux extrêmes, rien ne casse")
            // le fichier
            var p = Project(); p.sounds[2][P.engine] = 24; p.waves[2] = "tresse:PIANO"; p.sounds[2][P.beats] = 12; let d = try p.encoded(), back = try Project(data: d); check(back == p && String(decoding: d, as: UTF8.self).contains("\"version\" : 3"), "gardé dans le projet, qu'une version d'avant refuse")
            check(Waves.sown(Waves.get("tresse:PIANO")!, 8, 0, note: 60, beats: 4).length == 16, "POSER LES PAS suit les temps donnés")
            // le prix : trente-deux voix calées
            tr_boot(); for t in 0..<8 { _ = tr_wav(Int32(t), choir.data, UInt32(choir.data.count)); set(t, [P.engine: 24, P.harm: 0, P.timbre: 1, P.morph: 0, P.decay: 1, P.hold: 1, P.chord: 2, P.beats: 16]) }; _ = render(0.1); for t in 0..<8 { _ = tr_note(Int32(t), 60, 100) }; _ = render(0.5)
            var worst = 0.0, sum = 0.0; for _ in 0..<400 { let t = CACurrentMediaTime(); _ = render(512.0 / 48_000); let x = CACurrentMediaTime() - t; worst = max(worst, x); sum += x }; check(sum / 400 < 0.0053, String(format: "trente-deux voix calées : %.0f %% du temps en moyenne, %.0f %% au pire", sum / 400 / 0.010667 * 100, worst / 0.010667 * 100))
        } catch { check(false, "les WAV calés : \(error)") }
    }

    private static func grains() {
        print("— le grain")
        func put(_ w: Wave, _ more: [Int: Float] = [:]) { tr_boot(); _ = tr_wav(0, w.data, UInt32(w.data.count)); set(0, [P.engine: 24, P.harm: 0.05, P.timbre: 0.6, P.morph: 0.3, P.decay: 0.5, P.hold: 1, P.grain: 2, P.trim: w.trim].merging(more) { $1 }); _ = render(0.1) }
        func hold(_ n: Int, _ s: Double) -> [Float] { _ = tr_note(0, Int32(n), 110); let v = render(s).0; _ = tr_note(0, Int32(n), 0); return v }
        func jump(_ v: ArraySlice<Float>) -> Float { zip(v, v.dropFirst()).reduce(0) { max($0, abs($1.1 - $1.0)) } }
        do {
            var steps = [Float](); let tones = (0..<4).map { 220.0 * pow(2, Double($0) * 7 / 12) }; for f in tones { steps += sine(f, 24_000) }; let g = try Waves.take(sound("quatre.wav", [steps])).wave
            var ok = true, line = ""; put(g, [P.grain: 0, P.timbre: 1, P.morph: 0]); let plain = hold(60, 0.4), loud = rms(plain[4800...]), calm = jump(plain[4800...])
            for (i, f) in tones.enumerated() { put(g, [P.morph: (Float(i) + 0.5) / 4, P.harm: 0]); let v = hold(60, 4), a = v[9600...]
                // les grains ne sont pas en phase : on compte les passages à zéro
                let p = rate(a), parts = stride(from: 9600, to: v.count - 9600, by: 9600).map { rms(v[$0..<($0 + 9600)]) }; line += String(format: " %.0f", p); ok = ok && abs(p / f - 1) < 0.06 && parts.min()! > 0.25 * loud && parts.max()! < 2 * loud && jump(a) < 8 * calm }
            check(ok, "figé, il tient la note de l'endroit choisi, aussi longtemps qu'on veut :" + line)
            put(g, [P.morph: 0.12, P.harm: 0]); _ = tr_note(0, 60, 110); _ = render(0.5); set(0, [P.morph: 0.9]); _ = render(0.8); let late = rate(render(1).0[...]); check(abs(late / tones[3] - 1) < 0.06, String(format: "MORPH promène le nuage pendant la note (%.0f Hz)", late))
            put(g, [P.harm: 0, P.morph: 0.1]); let up = rate(hold(72, 2)[9600...]); check(abs(up / 440 - 1) < 0.06, String(format: "la note le transpose (%.0f Hz)", up))
            // le temps avance : au rythme du fichier, ou CALÉ
            for (beats, long) in [(Float(0), 2.0), (8, 4)] { put(g, [P.grain: 1, P.morph: 0, P.harm: 0, P.timbre: 0.3, P.hold: 0, P.decay: 1, P.beats: beats]); let v = hold(60, 5), end = Double(v.lastIndex { abs($0) > 2e-3 } ?? 0) / 48_000; let n = Int(long * 48_000 / 4); ok = true
                for i in 0..<4 { ok = ok && abs(rate(v[(i * n + n / 3)..<(i * n + n * 3 / 4)]) / tones[i] - 1) < 0.08 }; check(ok && abs(end - long) < 0.1, String(format: beats == 0 ? "AVANCE : il traverse le fichier en deux secondes (%.2f)" : "CALÉ sur huit temps : en quatre secondes, à la même hauteur (%.2f)", end)) }
            // dispersion, envers, tailles
            put(g, [P.harm: 1, P.timbre: 0.2]); let wide = hold(60, 3); put(g, [P.harm: 0, P.timbre: 0.2]); let tight = hold(60, 3)
            func spread(_ v: [Float]) -> Int { Set(stride(from: 9600, to: v.count - 2400, by: 2400).map { Int(12 * log2(max(50, rate(v[$0..<($0 + 2400)])) / 220)) }).count }; check(spread(wide) > spread(tight) + 3, "DISPERSION : il pioche partout (\(spread(tight)) hauteurs, puis \(spread(wide)))")
            line = ""; ok = true; for t in [Float(0), 0.25, 0.5, 0.75, 1] { for a in [Float(0), 1] { put(g, [P.timbre: t, P.aux: a, P.harm: 0.3]); let v = hold(60, 2), b = rms(v[9600...]); line += String(format: " %.2f", b / loud); ok = ok && b > 0.25 * loud && b < 2.2 * loud && v.allSatisfy { $0.isFinite && abs($0) < 1 } } }; check(ok, "de 10 à 600 ms, à l'endroit et à l'envers :" + line)
            put(g); _ = hold(60, 1); _ = render(2); check(rms(render(0.5).0[...]) < 1e-3, "la note lâchée, il se tait")
            put(g, [P.hold: 0]); let v = hold(60, 3); check(rms(v[0..<4800]) > 5 * rms(v[120_000...]) && peak(v[0..<720]) > 0.1 * peak(v[...]), "sans TENUE, il part franc et s'éteint")
            put(g); _ = tr_play(true); func lap() -> [Float] { tr_boot(); _ = tr_wav(0, g.data, UInt32(g.data.count)); set(0, [P.engine: 24, P.harm: 0.5, P.timbre: 0.4, P.morph: 0.3, P.grain: 2, P.hold: 1]); var s = Step(on: true, note: 60); s.len = 32; _ = tr_set_step(0, 0, 0, s.c); _ = tr_set_step(0, 0, 8, s.c); _ = render(0.1); _ = tr_play(true); return render(3).0 }; let one = lap(); check(one == lap() && one[..<40_000] != one[48_000..<88_000], "le hasard est le même à chaque PLAY, mais pas d'une note à l'autre")
            put(try Waves.take(sound("longue note.wav", [sine(220, 192_000)])).wave); _ = tr_note(0, 60, 110); var all = [Float]();   // une note continue : le fichier n'a aucun clic à lui
             for i in 0..<30 { set(0, [P.grain: Float(i % 3), P.beats: i % 2 == 0 ? 0 : 4]); all += render(0.06).0 }; check(all.allSatisfy { $0.isFinite && abs($0) < 1 } && jump(all[...]) < 12 * calm, String(format: "passer de l'un à l'autre en jouant ne claque pas (%.1f)", jump(all[...]) / calm))
            put(try Waves.take(sound("court.wav", [sine(300, 700)])).wave, [P.timbre: 1, P.harm: 1, P.tune: 24]); check(hold(100, 1).allSatisfy { $0.isFinite && abs($0) < 1 }, "un WAV minuscule ne casse rien")
            var p = Project(); p.sounds[1][P.engine] = 24; p.sounds[1][P.harm] = 0.9; p.sounds[1][P.grain] = 2; p.scale = Scale(on: true, root: 9, mode: 0); let d = try p.encoded(); check(try Project(data: d).sounds == p.sounds && String(decoding: d, as: UTF8.self).contains("\"version\" : 4") && p.scaled(1) && Waves.cuts(p.sounds[1]) == 1, "gardé dans le projet ; la gamme l'accorde, et il n'a pas de tranches")
            let choir = Waves.get("tresse:CHŒUR")!; tr_boot(); for t in 0..<8 { _ = tr_wav(Int32(t), choir.data, UInt32(choir.data.count)); set(t, [P.engine: 24, P.harm: 0.3, P.timbre: 0.7, P.morph: 0.3, P.hold: 1, P.chord: 2, P.grain: 2]) }; _ = render(0.1); for t in 0..<8 { _ = tr_note(Int32(t), 60, 100) }; _ = render(0.5)
            let t0 = CACurrentMediaTime(); _ = render(4); let cost = (CACurrentMediaTime() - t0) / 4; check(cost < 0.5, String(format: "trente-deux nuages : %.0f %% du temps", cost * 100))
        } catch { check(false, "le grain : \(error)") }
    }

    private static func intake() {
        print("— l'entrée")
        for d in Device.inputs() { check(d.voices > 0 && d.rate > 0 && d.delay() >= 0, "\(d.name) : \(d.voices) voie(s), \(Int(d.rate)) Hz, \(d.delay()) échantillons de retard") }
        // ce que joue Tresse revient par l'entrée, à l'heure où on l'entend : la prise doit tomber sur la mesure
        func run(rate: Double, late: Double = 0, bars: Int, shift: Int = 0, setup: () -> Void, _ script: (Intake, Int) -> Void, ticks: Int, play: Bool = true) -> ([Float], Int, [String]) {
            let n = Intake(); var got: ([Float], Int) = ([], -1), said: [String] = []
            tr_boot(); setup(); _ = render(0.1); n.pretend(rate: rate, second: 48_000); n.pick = .init(uid: "essai", voice: 1); n.shift = shift; n.bars = bars; n.done = { got = ($0, $1) }; n.failed = { said.append($0) }
            var host = 4800.0, wait = [Float](), sent = 0.0
            for i in 0..<ticks {
                script(n, i); var v = [Float](repeating: 0, count: 800), r = v; tr_render(&v, &r, 800)
                if rate == 48_000 { _ = tr_in_push(v, 800, host + late) } else { wait += v; let want = Int((Double(i + 1) * 800 * rate / 48_000).rounded(.down)) - Int(sent); let x = (0..<want).map { k -> Float in let q = (sent + Double(k)) * 48_000 / rate, j = Int(q), f = Float(q - Double(j)); return j + 1 < wait.count ? wait[j] * (1 - f) + wait[j + 1] * f : wait.last! }; _ = tr_in_push(x, UInt32(x.count), 4800 + sent * 48_000 / rate + late); sent += Double(want) }
                host += 800; n.tick()
            }
            n.shift = 0; UserDefaults.standard.removeObject(forKey: "entree"); UserDefaults.standard.removeObject(forKey: "entree-calage essai"); return (got.0, got.1, said)
        }
        let was = UserDefaults.standard.dictionary(forKey: "entree")
        func kicks() { set(0, [P.engine: 21, P.decay: 0.3]); for i in 0..<4 { _ = tr_set_step(0, 0, Int32(i * 4), Step(on: true, note: 36).c) }; _ = tr_set_global(Int32(G.tempo), 117) }
        func first(_ v: [Float]) -> Int { v.firstIndex { abs($0) > 0.02 } ?? -1 }
        let bar = Int((240.0 / 117 * 48_000).rounded())
        for (r, b) in [(48_000.0, 1), (44_100, 2), (96_000, 1)] {
            let g = run(rate: r, bars: b, setup: kicks, { n, i in if i == 5 { _ = tr_play(true) }; if i == 40 { n.press() } }, ticks: 520)
            check(abs(g.0.count - bar * b) <= 1 && g.1 == b * 4 && (0..<120).contains(first(g.0)) && strikes(g.0).count >= 4 * b - 1, "\(Int(r)) Hz, \(b) mesure(s) : \(g.0.count) échantillons pour \(bar * b), le premier coup à \(first(g.0)) \(g.2)")
        }
        let moved = run(rate: 48_000, late: 960, bars: 1, shift: 20, setup: kicks, { n, i in if i == 5 { _ = tr_play(true) }; if i == 40 { n.press() } }, ticks: 400); check((0..<120).contains(first(moved.0)), "une carte en retard de 20 ms : le calage la rattrape (\(first(moved.0)))")
        let free = run(rate: 48_000, bars: 0, setup: kicks, { n, i in if i == 5 { _ = tr_play(true) }; if i == 40 || i == 300 { n.press() } }, ticks: 600); check(free.1 == 8 && abs(free.0.count - 2 * bar) <= 1, "LIBRE : le second clic finit la mesure en cours (\(free.1) temps)")
        let still = run(rate: 48_000, bars: 1, setup: kicks, { n, i in if i == 5 { n.press() }; if i == 60 { _ = tr_note(0, 36, 110) } }, ticks: 300); check(still.1 == 4 && abs(still.0.count - bar) <= 1 && (100..<400).contains(first(still.0)), "à l'arrêt : il attend le premier son (\(first(still.0)))")
        let early = run(rate: 48_000, bars: 1, setup: kicks, { n, i in if i == 5 { n.press() }; if i == 30 { _ = tr_play(true) } }, ticks: 300); check(early.1 == 4 && (0..<120).contains(first(early.0)), "PRENDRE puis PLAY : dès la première mesure")
        let cut = run(rate: 48_000, bars: 4, setup: kicks, { n, i in if i == 5 { _ = tr_play(true); n.press() }; if i == 320 { _ = tr_play(false) } }, ticks: 500); check(cut.1 == 8 && abs(cut.0.count - 2 * bar) <= 1, "STOP en route : les mesures finies restent (\(cut.1) temps)")
        let none = run(rate: 48_000, bars: 1, setup: {}, { n, i in if i == 5 { _ = tr_play(true); n.press() } }, ticks: 400); check(none.1 == -1 && none.2.count == 1, "une entrée muette : il le dit, et ne pose rien \(none.2)")
        let off = run(rate: 48_000, bars: 4, setup: kicks, { n, i in if i == 5 { _ = tr_play(true); n.press() }; if i == 200 { n.press() } }, ticks: 800); check(off.1 == -1 && off.2.isEmpty, "un second clic annule")
        if let w = was { UserDefaults.standard.set(w, forKey: "entree") }
    }

    private static func engines() {
        print("— les 24 oscillateurs")
        for hold in [Float(0), 1] {
            tr_boot(); set(0, [P.engine: 8, P.hold: hold, P.decay: 0.9, P.timbre: 0.5, P.harm: 0.5, P.morph: 0])
            _ = render(0.05); _ = tr_note(0, 57, 110)
            let v = render(1.2).0, f = pitch(v[12_000..<48_000], near: 220)
            check(abs(1200 * log2(f / 220)) < 2, String(format: "LA2 joué à %.2f Hz (%@)", f, hold == 0 ? "percuté" : "tenu"))
        }
        for e in 0..<24 {
            tr_boot(); set(0, [P.engine: Float(e)])
            _ = render(0.05); _ = tr_note(0, 48, 110); _ = render(0.15); _ = tr_note(0, 48, 0)
            var v = render(0.01).0
            tr_boot(); set(0, [P.engine: Float(e)]); _ = render(0.05); _ = tr_note(0, 48, 110)
            v = render(0.2).0; _ = tr_note(0, 48, 0); v += render(2).0
            let p = peak(v[...]), tail = rms(v[(v.count - 4800)...])
            check(v.allSatisfy(\.isFinite) && p > 0.03 && p <= 0.951 && tail < 0.1 * p, String(format: "%2d %@ crête %.2f, corps %.3f, reste %.4f", e, EngineInfo.all[e].short.padding(toLength: 8, withPad: " ", startingAt: 0), p, rms(v[0..<12_000]), tail))
        }
        // tous les réglages aux extrêmes : rien ne doit exploser
        var worst: Float = 0, sane = true
        for e in 0..<24 {
            tr_boot(); set(0, [P.engine: Float(e), P.level: 1])
            for k in 0..<32 {
                func b(_ i: Int) -> Float { k >> i & 1 == 1 ? 1 : 0 }
                set(0, [P.harm: b(0), P.timbre: b(1), P.morph: b(2), P.decay: b(3), P.hold: b(4), P.fmAmt: b(0) * 2 - 1, P.timbreAmt: b(1) * 2 - 1, P.drive: b(2), P.filter: b(3) * 2 - 1, P.delay: 1, P.reverb: 1])
                _ = tr_set_global(Int32(G.dlyFeed), 1); _ = tr_set_global(Int32(G.room), 1); _ = tr_set_global(Int32(G.volume), 1)
                _ = tr_note(0, k % 2 == 0 ? 24 : 108, 127); let v = render(0.06).0; _ = tr_note(0, k % 2 == 0 ? 24 : 108, 0)
                worst = max(worst, peak(v[...])); sane = sane && v.allSatisfy(\.isFinite)
            }
        }
        check(sane && worst <= 0.951, String(format: "réglages extrêmes : tout reste fini, crête %.3f", worst))
    }

    private static func timing() {
        print("— le temps")
        func kick(_ steps: [Int], swing: Float = 0, tempo: Float = 120, _ f: (inout tr_step) -> Void = { _ in }) -> [Int] {
            tr_boot(); set(0, [P.engine: 21, P.harm: 0, P.morph: 0.05, P.timbre: 1, P.level: 1])
            _ = tr_set_global(Int32(G.tempo), tempo); _ = tr_set_global(Int32(G.swing), swing); _ = tr_set_global(Int32(G.volume), 1)
            for i in steps { var s = Step(on: true, note: 60, vel: 127).c; f(&s); _ = tr_set_step(0, 0, Int32(i), s) }
            _ = tr_play(true)
            return onsets(render(4).0, 0.08)
        }
        let a = kick([0, 4, 8, 12]), d = zip(a.dropFirst(), a).map { $0 - $1 }
        check(a.count == 8 && d.allSatisfy { abs($0 - 24_000) <= 14 }, "noires à 120 : \(a.count) coups, écarts \(d.min() ?? 0) à \(d.max() ?? 0) (24000 voulus)")
        check(a.first.map { $0 < 480 } == true, "premier coup \(a.first ?? -1) échantillons après PLAY")
        let long = kick([0], tempo: 173)
        check(long.count > 1 && abs(Double(long.last! - long[0]) / Double(long.count - 1) - 48_000 * 240 / 173) < 14, "173 BPM : la mesure ne dérive pas")
        let w = kick([0, 1, 2, 3], swing: 1)
        check(w.count > 3 && abs(w[1] - w[0] - 9000) <= 14 && abs(w[2] - w[1] - 3000) <= 14, "swing à 75 % : \(w[1] - w[0]) puis \(w[2] - w[1])")
        let r = { () -> [Int] in tr_boot(); set(0, [P.engine: 21, P.morph: 0]); _ = tr_set_step(0, 0, 0, { var s = Step(on: true, note: 60).c; s.ratchet = 4; return s }()); _ = tr_play(true); let h = hits(0); _ = render(1); return [hits(0) - h] }()
        check(r == [4], "quatre coups dans un pas : \(r[0])")
    }

    private static func sequence() {
        print("— le séquenceur")
        tr_boot()
        var never = Step(on: true).c; never.prob = 0
        var half = Step(on: true).c; half.prob = 50
        for i in 0..<16 { _ = tr_set_step(0, 0, Int32(i), never); _ = tr_set_step(0, 1, Int32(i), half) }
        _ = tr_set_step(0, 2, 0, Step(on: true).c); _ = tr_set_length(0, 2, 12)
        _ = tr_set_global(Int32(G.tempo), 240); _ = tr_play(true); _ = render(12)         // douze mesures
        check(hits(0) == 0, "chance 0 % : jamais")
        check((70...122).contains(hits(1)), "chance 50 % : \(hits(1)) sur 192")
        check(hits(2) == 16 || hits(2) == 17, "piste de 12 pas : \(hits(2)) tours en 192 pas")
        // liaison : la hauteur glisse, sans nouvelle attaque ni trou
        tr_boot(); set(0, [P.engine: 8, P.hold: 1, P.glide: 0])
        var s0 = Step(on: true, note: 45).c, s1 = Step(on: true, note: 57).c
        s0.len = 6; s1.len = 16; s1.slide = 1
        _ = tr_set_step(0, 0, 0, s0); _ = tr_set_step(0, 0, 1, s1); _ = tr_play(true)
        let v = render(0.3).0, windows = stride(from: 2400, to: 12_000, by: 600).map { rms(v[$0..<($0 + 600)]) }
        check(windows.min()! > 0.4 * windows.max()!, String(format: "pas lié : le son ne retombe pas (%.3f à %.3f)", windows.min()!, windows.max()!))
        // verrou : ce pas seulement
        tr_boot(); set(0, [P.engine: 10, P.timbre: 0, P.morph: 0.5])
        var lk = Step(on: true, note: 60).c; lk.lock.1 = 1
        _ = tr_set_step(0, 0, 0, Step(on: true, note: 60).c); _ = tr_set_step(0, 0, 8, lk); _ = tr_play(true)
        let q = render(2.2).0
        func rough(_ a: Int) -> Float { var s: Float = 0; for i in a..<(a + 3000) { s += abs(q[i + 1] - q[i]) }; return s / rms(q[a..<(a + 3000)]) }
        check(rough(48_300) > 1.5 * rough(300), String(format: "TIMBRE verrouillé sur un pas : %.0f contre %.0f", rough(48_300), rough(300)))
        check(abs(rough(96_300) / rough(300) - 1) < 0.5, "le pas suivant retrouve le réglage de la piste")
        // file d'attente et chaîne
        tr_boot(); _ = tr_play(true); _ = render(0.5); _ = tr_pattern(3, 3); _ = render(0.1)
        check(tr_state().pattern == 0 && tr_state().queued == 3, "un motif demandé attend la mesure")
        _ = render(1.5); check(tr_state().pattern == 3 && tr_state().queued == -1, "puis il joue")
        tr_boot(); _ = tr_pattern(1, 2); _ = tr_play(true)
        let seen = (0..<4).map { _ -> Int32 in _ = render(2); return tr_state().pattern }
        check(seen == [2, 1, 2, 1] || seen == [1, 2, 1, 2], "chaîne 2 à 3 : \(seen.map { $0 + 1 })")
        // la pompe
        func pumped(_ p: Float) -> Float {
            tr_boot(); set(0, [P.engine: 21, P.level: 0]); set(1, [P.engine: 8, P.hold: 1]); _ = tr_set_global(Int32(G.pump), p)
            _ = tr_note(1, 57, 100); _ = render(0.5); _ = tr_note(0, 40, 127); _ = render(0.02)
            return rms(render(0.02).0[...])
        }
        check(pumped(1) < 0.35 * pumped(0), "la pompe creuse les autres pistes")
    }

    private static func live() {
        print("— le groove")
        do {
            /// Quand part chaque coup de la piste 1, en pas, bloc par bloc ; `all` : tous les pas, sinon ceux donnés.
            var l = [Float](repeating: 0, count: 12), r = l
            func go(_ v: [Int: Float], swing: Float = 0, on: [Int] = Array(0..<16), steps: Double = 15.9, _ more: () -> Void = {}) -> [Double] {
                tr_boot(); set(0, v.merging([P.engine: 21]) { $1 }); set(1, [P.engine: 22]); _ = tr_set_global(Int32(G.swing), swing); _ = tr_set_global(Int32(G.tempo), 120)
                for i in on { _ = tr_set_step(0, 0, Int32(i), Step(on: true).c) }; more(); _ = tr_play(true); return watch(steps)
            }
            func watch(_ steps: Double) -> [Double] {
                var out: [Double] = [], was = hits(0)
                for b in 0..<Int(steps * 500) { tr_render(&l, &r, 12); let h = hits(0); if h != was { out.append(Double(b) / 500); was = h } }
                return out
            }
            func near(_ a: [Double], _ b: [Double]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 0.006 } }
            let grid = (0..<16).map(Double.init), lean = Double(TR_LEAN)
            check(near(go([:]), grid), "sans groove : seize coups, pile")
            check(near(go([P.push: 1]), grid.map { $0 + lean }), "DÉCALAGE à fond : tout arrive \(Int(lean * 125)) ms plus tard")
            check(near(go([P.push: -1]), (grid + [16]).map { $0 == 0 ? 0 : $0 - lean }), "à l'envers : tout arrive avant la grille, sauf le premier coup")
            check(near(go([P.sway: 0.5]), grid.map { Int($0) % 2 == 1 ? $0 + 0.25 : $0 }), "BALANCEMENT : un pas sur deux, plus tard")
            check(near(go([P.sway: -1], swing: 0.6), grid), "et à l'envers, il annule le SWING général")
            check(near(go([P.push: 0.5, P.sway: 0.2], swing: 0.4), grid.map { $0 + lean / 2 + (Int($0) % 2 == 1 ? 0.3 : 0) }), "les trois s'ajoutent")
            let h = go([P.human: 1]), off = zip(h, grid).map { $0 - $1 }
            check(h.count == 16 && off.allSatisfy { abs($0) <= Double(TR_WOBBLE) + 0.004 } && Set(off.map { Int($0 * 500) }).count > 8, "HUMAIN : seize coups, jamais à plus de \(Int(TR_WOBBLE * 125)) ms, et pas deux pareils")
            check(h == go([P.human: 1]), "à chaque PLAY, la même main")
            var lost: [String] = []
            for push in [-1, -0.5, 0, 0.5, 1] as [Float] { for sway in [-1, 0, 1] as [Float] { for swing in [0, 0.5, 1] as [Float] { for human in [0, 1] as [Float] {
                let e = go([P.push: push, P.sway: sway, P.human: human], swing: swing, steps: 47.95); let full = push < 0 && e.count == 49 ? 49 : 48; if e.count != full || zip(e.dropFirst(), e).contains(where: { $0 - $1 < 0.2 }) { lost.append("\(push) \(sway) \(swing) \(human) : \(e.count)") }
            } } } }
            check(lost.isEmpty, "90 réglages extrêmes, trois mesures : aucun coup perdu, doublé ni passé devant un autre " + lost.prefix(5).joined(separator: " ; "))
            // l'autre piste n'en sait rien
            func other(_ v: [Int: Float]) -> Int { _ = go(v, steps: 0) { for i in 0..<16 { _ = tr_set_step(0, 1, Int32(i), Step(on: true).c) } }; for _ in 0..<2000 { tr_render(&l, &r, 12) }; return hits(1) }
            check(other([:]) == other([P.push: 1, P.human: 1]), "la piste voisine reste droite")
            // à la frontière de deux motifs, rien ne se perd
            for p in [-1, 1] as [Float] {
                let e = go([P.push: p], on: [0, 15], steps: 47.9) { _ = tr_set_step(1, 0, 0, Step(on: true).c); _ = tr_set_step(1, 0, 15, Step(on: true).c); _ = tr_pattern(0, 1) }
                check(e.count == 6, "\(p < 0 ? "en avance" : "en retard"), d'un motif à l'autre : \(e.count) coups sur 6")
            }
            let song = go([P.push: -1], steps: 70) { for i in 0..<2 { _ = tr_song_part(Int32(i), 0, 2, 0, i == 0 ? 2 : 0) }; _ = tr_song(2, true, false) }
            check(!tr_state().playing && (60...64).contains(song.count), "en avance dans un morceau de quatre mesures : il finit, et \(song.count) coups sur 64")
            // répétitions, arpège, prise
            let many = go([P.push: 0.5], on: [4]) { var s = Step(on: true).c; s.ratchet = 4; _ = tr_set_step(0, 0, 4, s) }; check(near(many, (0..<4).map { 4 + lean / 2 + Double($0) / 4 }), "quatre coups dans un pas : ils suivent ensemble")
            let arp = go([P.push: -0.5], on: [2]) { _ = tr_arp(0, Int32(TR_ARP_ON), 1); _ = tr_arp(0, Int32(TR_ARP_CHORD), 4); _ = tr_arp(0, Int32(TR_ARP_STEPS), 1) }; check(near(arp, (2...16).map { Double($0) - lean / 2 }), "l'arpégiateur aussi : \(arp.count) notes")
            _ = go([P.push: 1, P.human: 1], steps: 0) { _ = tr_take(2, false, false) }; var n = 0; for _ in 0..<60 { _ = render(0.1); n += took().count / 2 }; check(n == 2 * 96_000, "une prise garde sa durée exacte")
            // l'écriture en direct reste sur la grille
            _ = go([P.push: 1], on: [], steps: 3.1) { _ = tr_rec(true) }; _ = tr_note(0, 50, 100); _ = watch(0.5); _ = tr_note(0, 50, 0); let back = watch(31); check(near(back.map { $0 + 3.6 }, [19 + lean]), "REC écrit sur la grille, et le groove se pose dessus : \(back.map { $0 + 3.6 })")
            // la force
            func loud(_ v: Float) -> [Float] { tr_boot(); set(0, [P.engine: 21, P.human: v, P.decay: 0.2, P.morph: 0.1]); for i in stride(from: 0, to: 16, by: 2) { _ = tr_set_step(0, 0, Int32(i), Step(on: true).c) }; _ = tr_play(true); let x = render(2).0; return (0..<8).map { peak(x[($0 * 12_000)..<($0 * 12_000 + 10_000)]) } }
            let flat = loud(0), alive = loud(1); check(alive.max()! / alive.min()! > 1.15 * flat.max()! / flat.min()!, String(format: "et la force varie : × %.2f du plus faible au plus fort, contre × %.2f", alive.max()! / alive.min()!, flat.max()! / flat.min()!))
            // le projet
            var p = Project(); for i in Groove.all.indices { Groove.wear(i, &p); check(Groove.worn(p) == i, "\(Groove.all[i].name) se reconnaît") }
            Groove.wear(2, &p); let feel = (0..<trackCount).map { t in Groove.keys.map { p.sounds[t][$0] } }, d = try? p.encoded()
            check(d.flatMap { try? Project(data: $0) } == p && d.map { String(decoding: $0, as: UTF8.self).contains("\"version\" : 7") } == true, "gardé dans le fichier, en version 7")
            for k in Motifs.families.flatMap(\.motifs).filter({ $0.whole && $0.kit != nil }) { for t in 0..<trackCount { p.put(k.kit![t], on: t, mixed: true) } }; for f in Presets.families { p.put(f.presets[0], on: 3) }
            check((0..<trackCount).map { t in Groove.keys.map { p.sounds[t][$0] } } == feel, "changer de son ou d'ensemble garde le groove")
            Groove.wear(0, &p); check((try? p.encoded()).map { String(decoding: $0, as: UTF8.self).contains("\"version\" : 7") } == false, "remis droit, les versions d'avant relisent le fichier")
        }
        print("— croiser")
        do {
            let all = Presets.all.flatMap(\.presets), va = all.filter { $0.sound[P.engine] == 8 }, a = va[0], b = va[3], z = all.first { $0.sound[P.engine] == 10 }!
            check(Cross.mix(a, b, 0) == a.sound && Cross.mix(a, b, 1) == b.sound, "aux deux bouts, les deux sons exacts")
            let m = Cross.mix(a, b, 0.5); check(abs(m[P.timbre] - (a.sound[P.timbre] + b.sound[P.timbre]) / 2) < 1e-5 && m[P.engine] == 8, "au milieu, les boutons sont à mi-chemin")
            check((0...100).allSatisfy { i in let s = Cross.mix(a, z, Float(i) / 100); return P.all.allSatisfy { $0.clamp(s[$0.id]) == s[$0.id] } }, "entre tous, des réglages permis")
            check(Cross.apart(a, z) && Cross.mix(a, z, 0.49)[P.engine] == 8 && Cross.mix(a, z, 0.51)[P.engine] == 10 && Cross.aims(a, z, level: 0.7, on: 1)[Aim(t: 1, p: P.blend)] == 1, "deux oscillateurs : MACRO vise le fondu")
            var l = a, r = a; l.sound[P.lfoAmt] = 0.8; l.sound[P.lfoDest] = 0; r.sound[P.lfoAmt] = 0.6; r.sound[P.lfoDest] = 4
            check(Cross.mix(l, r, 0.5)[P.lfoAmt] < 0.001 && abs(Cross.mix(l, r, 0.25)[P.lfoAmt] - 0.4) < 1e-4, "un LFO qui change de but s'éteint entre les deux")
            // glisser d'un bout à l'autre pendant une note tenue : aucun claquement
            tr_boot(); set(2, [P.hold: 1]); func wear(_ x: Float) { for (k, v) in Cross.mix(a, b, x).enumerated() where !Preset.kept.contains(k) && k != P.hold { _ = tr_set(2, Int32(k), v) } }
            wear(0); _ = tr_note(2, 48, 100); _ = render(0.5); var jump: Float = 0, old = render(0.01).0.last!; let calm = { (v: [Float]) in zip(v, v.dropFirst()).reduce(Float(0)) { max($0, abs($1.1 - $1.0)) } }, before = calm(render(0.3).0)
            old = render(0.01).0.last!; for i in 0...100 { wear(Float(i) / 100); let v = render(0.01).0; jump = max(jump, max(abs(v[0] - old), calm(v))); old = v.last! }; let after = calm(render(0.3).0)
            check(jump < 2.5 * max(before, after) + 0.05, String(format: "glissé pendant une note : aucun claquement (%.3f, contre %.3f et %.3f)", jump, before, after)); tr_boot()
        }
        print("— le fondu")
        do {
            let all = Presets.all.flatMap(\.presets).filter { $0.sound[P.lfoAmt] == 0 && $0.sound[P.lfo2Amt] == 0 && $0.sound[P.stutter] == 0 }
            func first(_ e: Int) -> Preset? { all.first { Int($0.sound[P.engine]) == e } }
            /// Une piste seule avec deux sons, à `x` du chemin.
            func put(_ a: Preset, _ b: Preset?, _ x: Float, _ t: Int = 2) {
                let s = b.map { Cross.blend(a, $0, x) } ?? a.sound
                if let b = b { for k in P.voiced { _ = tr_twin(Int32(t), Int32(k), b.sound[k]) }; if let w = Waves.get(b.wave) { _ = tr_twin_wav(Int32(t), w.data, UInt32(w.data.count)) } }
                if let w = Waves.get(a.wave) { _ = tr_wav(Int32(t), w.data, UInt32(w.data.count)) }
                for (k, v) in s.enumerated() where !Preset.kept.contains(k) { _ = tr_set(Int32(t), Int32(k), v) }
            }
            func note(_ a: Preset, _ b: Preset?, _ x: Float, _ n: Int32 = 48) -> [Float] { tr_boot(); put(a, b, x); _ = render(0.3); _ = tr_note(2, n, 100); let v = render(0.6).0; _ = tr_note(2, n, 0); return v + render(0.3).0 }
            func apart(_ u: [Float], _ v: [Float]) -> Float { rms(zip(u, v).map { $0 - $1 }[...]) / max(1e-6, rms(v[...])) }
            let kick = first(21)!, bell = first(20)!, bass = first(8)!, voice = first(15)!, organ = first(4) ?? first(12)!
            check(note(kick, bell, 0) == note(kick, nil, 0) && note(bass, voice, 0) == note(bass, nil, 0), "au départ, le premier son seul, à l'échantillon près")
            var far = ""; for (a, b) in [(kick, bass), (bass, organ), (organ, kick), (bass, first(Waves.engine)!), (bass, first(7)!)] { let e = apart(note(a, b, 1), note(b, nil, 0)); if e > 0.05 { far += " \(a.name)→\(b.name) \(e)" } }
            check(far.isEmpty, "à l'arrivée, le second seul\(far)")
            // au milieu, les deux s'entendent
            var odd = "", lost = ""; let kinds = (0...Waves.engine).compactMap(first)
            for (i, a) in kinds.enumerated() { let b = kinds[(i + 7) % kinds.count], u = note(a, nil, 0), v = note(b, nil, 0), m = note(a, b, 0.5), lu = rms(u[...]), lv = rms(v[...]), lm = rms(m[...])
                if !m.allSatisfy(\.isFinite) || lm > 1.6 * max(lu, lv) || lm < 0.4 * min(lu, lv) { odd += String(format: " %@+%@ %.3f (%.3f, %.3f)", a.name, b.name, lm, lu, lv) }
                if apart(m, u) < 0.1 || apart(m, v) < 0.1 { lost += " \(a.name)+\(b.name)" } }
            check(odd.isEmpty, "les \(kinds.count) oscillateurs, mêlés deux à deux : un niveau entre les deux\(odd)"); check(lost.isEmpty, "au milieu, aucun des deux ne disparaît\(lost)")
            func calm(_ v: [Float]) -> Float { zip(v, v.dropFirst()).reduce(0) { max($0, abs($1.1 - $1.0)) } }
            var h = bass, g = organ; h.sound[P.hold] = 1; g.sound[P.hold] = 1
            tr_boot(); put(h, g, 0); _ = render(0.2); _ = tr_note(2, 48, 100); _ = render(0.5); let c0 = calm(render(0.3).0); var v: [Float] = []
            for i in 0...60 { _ = tr_set(2, Int32(P.blend), Float(i) / 60); v += render(0.02).0 }; let c1 = calm(render(0.3).0); for i in 0...5 { _ = tr_set(2, Int32(P.blend), i % 2 == 0 ? 0 : 1); v += render(0.15).0 }
            check(calm(v) < 2 * max(c0, c1) + 0.05, String(format: "glissé, puis jeté d'un bout à l'autre, sur une note tenue : aucun claquement (%.3f, contre %.3f et %.3f)", calm(v), c0, c1))
            // le mouvement et MACRO l'emmènent
            func half(_ set: () -> Void) -> ([Float], [Float]) { tr_boot(); put(kick, organ, 0); _ = tr_set_global(Int32(G.tempo), 120); for i in 0..<16 { _ = tr_set_step(0, 2, Int32(i), Step(on: i % 4 == 0, note: 48).c) }; set(); _ = tr_play(true); let v = render(2).0; return (Array(v[0..<48_000]), Array(v[48_000...])) }
            let still = half {}, moved = half { for i in 8..<16 { _ = tr_motion(0, 2, Int32(P.blend), Int32(i), 1) } }
            check(apart(moved.0, still.0) < 0.02 && apart(moved.1, still.1) > 0.3, String(format: "un mouvement passe d'un son à l'autre à mi-mesure (%.3f, puis %.3f)", apart(moved.0, still.0), apart(moved.1, still.1)))
            let led = half { _ = tr_macro_aim(2, Int32(P.blend), 1); _ = tr_set_global(Int32(G.macro), 1) }; check(apart(led.0, still.0) > 0.3, "MACRO au bout : l'autre son")
            // un accord, et un second son qui frappe
            tr_boot(); put(organ, bass, 0.5); _ = tr_set(2, Int32(P.chord), 1); _ = render(0.1); _ = tr_note(2, 57, 100); check(render(1).0.allSatisfy(\.isFinite) && peak(render(0.5).0[...]) > 0.005, "un accord se fond aussi")
            // la charge : huit pistes, deux oscillateurs chacune, tout tenu
            func load(_ two: Bool) -> Double { tr_boot(); for t in 0..<8 { put(h, two ? voice : nil, 0.5, t); _ = tr_set(Int32(t), Int32(P.hold), 1) }; _ = render(0.1); for t in 0..<8 { _ = tr_note(Int32(t), 48, 100) }; let t0 = Date(); _ = render(5); return 5 / Date().timeIntervalSince(t0) }
            let one = load(false), both = load(true); check(both > 8, String(format: "huit fondus à la fois : %.0f× le temps réel, contre %.0f× sans", both, one))
            // le fichier
            var p = Project(); let n = try! p.encoded(); check(!String(decoding: n, as: UTF8.self).contains("fondus"), "un projet sans fondu s'écrit comme avant")
            p.twins[3] = Cross.twin(bass, organ); p.sounds[3] = Cross.blend(bass, organ, 0.4); let d = try! p.encoded(); check((try? Project(data: d)) == p && String(decoding: d, as: UTF8.self).contains("\"version\" : 8"), "gardé dans le fichier, en version 8")
            tr_boot()
        }
        print("— la scène enregistrée")
        do {
            var p = Project(); p.patterns[1].lanes[0].length = 32; p.patterns[1].lanes[0].steps[0] = Step(on: true); p.patterns[2].lanes[0].length = 12; p.patterns[2].lanes[0].steps[0] = Step(on: true)
            /// Chaque mesure : le motif, la mesure où il a commencé, les pistes coupées ; `late` : ce qui change après la moitié.
            func play(_ b: [(Int, Int, Set<Int>)], first: Int = 0, late: [Int: Set<Int>] = [:], end: Double = 0.99) -> [SongPart] {
                var f = Performance(first: first)
                for (i, x) in b.enumerated() { for q in stride(from: 0.02, to: i == b.count - 1 ? end : 1, by: 0.1) { f.hear(pos: (Double(i) + q) * 16, start: Double(x.1) * 16, pattern: x.0, mutes: q >= 0.5 ? late[i] ?? x.2 : x.2) } }
                return f.parts(p)
            }
            check(play([(0, 0, []), (0, 0, []), (0, 0, [1]), (3, 3, [1])]) == [SongPart(turns: 2), SongPart(mutes: [1]), SongPart(pattern: 3, mutes: [1])], "trois parties, avec leurs coupures")
            check(play([(0, 0, []), (0, 0, [2])], late: [0: [2]]) == [SongPart(), SongPart(mutes: [2])], "une coupure en fin de mesure compte pour la suivante")
            check(play([(1, 0, []), (1, 0, [0]), (1, 0, [0])]) == [SongPart(pattern: 1, bars: 1), SongPart(pattern: 1, mutes: [0], bars: 2, from: 1)], "coupé au milieu d'un motif de deux mesures : la suite reprend où il en était")
            check(play([(2, 0, []), (2, 0, []), (2, 0, [])]) == [SongPart(pattern: 2, bars: 3)] || play([(2, 0, []), (2, 0, []), (2, 0, [])]).first?.pattern == 2, "une piste de douze pas")
            check(play([(0, 0, []), (0, 0, []), (5, 2, [])], end: 0.3) == [SongPart(turns: 2)] && play([(0, 0, []), (5, 1, [])], first: 1) == [SongPart(pattern: 5)], "une mesure à peine entamée ne compte pas ; avant le départ non plus")
            p.song = Song(parts: [SongPart(pattern: 1, mutes: [0], bars: 2, from: 1)]); let d = try! p.encoded(); check((try? Project(data: d)) == p && p.songSteps == 32 && String(decoding: d, as: UTF8.self).contains("\"version\" : 8"), "ces parties se gardent dans le fichier")
            // le moteur : un motif de deux mesures, un kick au premier temps, quatre caisses dans la seconde
            tr_boot(); set(0, [P.engine: 21]); set(1, [P.engine: 22]); step(0, 0); _ = tr_set_length(0, 0, 32); _ = tr_set_length(0, 1, 32); for i in 16..<20 { _ = tr_set_step(0, 1, Int32(i), Step(on: true).c) }
            _ = tr_song_part(0, 0, 1, 0, 0); _ = tr_song_span(0, 1, 1); _ = tr_song_part(1, 0, 1, 0, 2); _ = tr_song_span(1, 3, 0); _ = tr_song_part(2, 0, 1, 1 << 1, 0); _ = tr_song_span(2, 1, 1); _ = tr_song(3, true, false); _ = render(0.1)
            var way: [Int32] = [], count: [[Int]] = [], k0 = hits(0), s0 = hits(1), long = 0; let k1 = k0; _ = tr_play(true)
            for _ in 0..<120 { _ = render(0.1); let s = tr_state(); if s.playing { long += 1 }; if s.playing, way.last != s.song { way.append(s.song); count.append([hits(0) - k0, hits(1) - s0]); k0 = hits(0); s0 = hits(1) } }
            check(way == [0, 1, 2] && abs(long - 100) <= 1 && !tr_state().playing && hits(0) - k1 == 2, "des parties d'une, trois et une mesures, prises à la bonne place du motif : \(way), \(long) dixièmes, \(hits(0) - k1) kicks, \(count)"); tr_boot()
        }
        print("— le groove d'un WAV")
        do {
            /// Une boucle de batterie fabriquée : grosse caisse, caisse, charleys, décalés comme on veut (en millisecondes).
            func loop(_ bpm: Double, _ bars: Int, kick: Double = 0, snare: Double = 0, hat: Double = 0, weak: Double = 0, loose: Double = 0, head: Double = 0) -> [Float] {
                let st = 15_000 / bpm, n = Int(Double(bars * 16) * st * 48); var v = [Float](repeating: 0, count: n), g = SystemRandomNumberGenerator(); var seed: UInt32 = 7
                func noise() -> Float { seed = seed &* 1664525 &+ 1013904223; return Float(seed >> 8) / 8388608 - 1 }
                func hit(_ ms: Double, _ len: Int, _ f: (Int) -> Float) { let at = Int((ms + head + (loose > 0 ? Double.random(in: -loose...loose, using: &g) : 0)) * 48); for i in 0..<len where at + i >= 0 { v[(at + i) % n] += f(i) } }
                for i in 0..<bars * 16 {
                    let t = Double(i) * st + (i % 2 == 1 ? weak : 0)
                    if i % 16 == 0 || i % 16 == 8 || i % 16 == 7 { hit(t + kick, 9600) { 0.8 * exp(-Float($0) / 2400) * sin(2 * .pi * 55 * Float($0) / 48000) } }
                    if i % 8 == 4 || i % 16 == 15 { hit(t + snare, 4800) { exp(-Float($0) / 900) * (0.35 * sin(2 * .pi * 420 * Float($0) / 48000) + 0.25 * noise()) } }
                    var last: Float = 0; hit(t + hat, 1400) { let x = noise(), y = x - last; last = x; return 0.16 * y * exp(-Float($0) / 260) }
                }
                return v
            }
            func worn(_ v: [Float], _ beats: Int, swing: Float = 0) -> Project? { guard let r = Listen.hear(v, beats: beats) else { return nil }; var p = Project(); p.global[G.tempo] = 100; p.global[G.swing] = swing; for (t, e) in [21, 22, 23].enumerated() { p.sounds[t][P.engine] = Float(e) }; Listen.wear(r, &p); return p }
            func late(_ p: Project, _ t: Int) -> Double { Double(p.sounds[t][P.push]) * Double(TR_LEAN) * 150 }
            if let p = worn(loop(100, 2), 8) { check(abs(late(p, 1)) < 5 && abs(late(p, 2)) < 5 && (0..<3).allSatisfy { p.sounds[$0][P.sway] < 0.1 && p.sounds[$0][P.human] == 0 }, String(format: "une boucle droite reste droite (%.1f ms, %.1f ms)", late(p, 1), late(p, 2))) } else { check(false, "une boucle droite s'écoute") }
            if let p = worn(loop(100, 2, snare: 18, hat: -14), 8) { check(abs(late(p, 0)) < 5 && abs(late(p, 1) - 18) < 6 && abs(late(p, 2) + 14) < 6, String(format: "caisse 18 ms en retard, charleys 14 en avance : %.1f et %.1f", late(p, 1), late(p, 2))) } else { check(false, "une boucle décalée s'écoute") }
            if let p = worn(loop(100, 2, weak: 50), 8) { let s = p.sounds[2][P.sway]; check(abs(s - 0.667) < 0.08, String(format: "un swing de triolet : %.2f sur 0,67", s)) } else { check(false, "une boucle swinguée s'écoute") }
            if let p = worn(loop(100, 2, weak: 50), 8, swing: 0.4) { check(abs(p.sounds[2][P.sway] + 0.4 - 0.667) < 0.08, "le SWING général est déduit") }
            if let p = worn(loop(100, 4, loose: 9), 16) { check(p.sounds[2][P.human] > 0.3, String(format: "une main qui tremble de 9 ms : HUMAIN %.2f", p.sounds[2][P.human])) } else { check(false, "une boucle humaine s'écoute") }
            if let p = worn(loop(100, 2, snare: 18, head: 25), 8) { check(abs(late(p, 0)) < 5 && abs(late(p, 1) - 18) < 6, String(format: "25 ms de vide au début du fichier n'y changent rien (%.1f)", late(p, 1))) } else { check(false, "un fichier mal coupé s'écoute") }
            check(Listen.hear([Float](repeating: 0, count: 200_000), beats: 8) == nil && Listen.hear((0..<200_000).map { 0.3 * sin(Float($0) * 0.02) }, beats: 8) == nil && Listen.hear([], beats: 8) == nil, "du silence, une note tenue, rien : pas de groove inventé")
            for n in ["BOUCLE DROITE", "BOUCLE BRISÉE", "BOUCLE D'USINE"] { if let w = Waves.get(Waves.ours + n), let r = Listen.hear(w.data, beats: w.count) { var p = Project(); p.global[G.tempo] = Float(w.tempo); print("  \(n) : \(Listen.said(r, p))") } else { check(false, "\(n) s'écoute") } }
        }
        print("— la scène")
        do {
            func gate(_ t: Int32, _ a: Double, _ b: Double) -> Float { rms(render(b - a).0[...]) }
            tr_boot(); set(2, [P.engine: 8, P.hold: 1, P.decay: 1]); set(3, [P.engine: 10, P.hold: 1, P.mute: 1]); _ = tr_set_global(Int32(G.pump), 0)
            for i in 0..<16 { var s = Step(on: true, note: 48); s.len = 8; _ = tr_set_step(0, 2, Int32(i), s.c) }; _ = tr_play(true); _ = render(1)
            check(tr_plan(4, 4, -1, 1), "une coupure attend"); let on = render(0.9).0; check(tr_state().planned == 0 && rms(on[20_000...]) > 0.01, "jusqu'à la mesure, rien ne change")
            _ = render(0.15); let off = render(0.3).0; check(tr_state().planned == 1 && rms(off[...]) < 1e-4, "à la mesure, la piste se tait")
            tr_boot(); set(2, [P.engine: 8, P.mute: 1, P.hold: 1]); for i in 0..<16 { _ = tr_set_step(0, 2, Int32(i), Step(on: true, note: 48).c) }; _ = tr_play(true); _ = render(1); _ = tr_plan(4, 0, -1, 2)
            let v = render(1.5).0, first = v.firstIndex { abs($0) > 0.003 } ?? 0; check(abs(Double(first) / 48 - 1000) < 8, "une piste revient pile sur le premier temps (\(Double(first) / 48 - 1000) ms)")
            // une piste qui pousse ne perd pas son premier coup
            tr_boot(); set(2, [P.engine: 21, P.mute: 1, P.push: -1]); _ = tr_set_step(0, 2, 0, Step(on: true, note: 31).c); _ = tr_play(true); _ = render(1); _ = tr_plan(4, 0, -1, 3); _ = render(0.95); check(rms(render(0.3).0[...]) > 0.02, "une piste qui pousse garde son premier coup")
            tr_boot(); _ = tr_play(true); _ = render(0.5); _ = tr_plan(255, 7, 5, 4); _ = render(1.4); let w = tr_state(); _ = render(0.2); let x = tr_state(); check(w.pattern == 0 && w.planned == 0 && x.pattern == 5 && x.planned == 4, "motif et coupures partent ensemble")
            _ = tr_plan(255, 0, 2, 5); _ = render(0.1); _ = tr_play(false); _ = render(0.05); check(tr_state().pattern == 2 && tr_state().planned == 5, "STOP : ce qui attendait se fait"); _ = tr_plan(255, 0, 1, 6); _ = render(0.02); check(tr_state().planned == 6 && tr_state().pattern == 1, "à l'arrêt, tout de suite")
            check(!tr_plan(256, 0, 0, 1) && !tr_plan(1, 0, 16, 1) && !tr_plan(1, 0, -2, 1), "un ordre impossible est refusé")
            var p = Project(); p.scenes[2] = Scene(pattern: 4, mutes: [0, 7]); check((try? Project(data: p.encoded())) == p, "une scène traverse le fichier"); tr_boot()
        }
        print("— rattraper")
        do {
            let mem = Recall(); var p = Project()
            func drain() { var w = tr_played(); while tr_take_played(&w) { mem.absorb(w) } }
            /// Joue des notes : (instant en pas, hauteur, durée en pas), à ce tempo-là pour une machine à 120.
            func jam(_ n: [(Double, Int, Double)], _ t: Int32 = 2, tempo: Double = 120) {
                let k = 120 / tempo, ev = n.flatMap { [($0.0 * k, $0.1, 100), (($0.0 + $0.2) * k, $0.1, 0)] }.sorted { ($0.0, $0.2) < ($1.0, $1.2) }; var at = 0.0
                for e in ev { if e.0 > at { _ = render((e.0 - at) / 8); at = e.0 }; _ = tr_note(t, Int32(e.1), Int32(e.2)) }; _ = render(0.05); drain()
            }
            func steps(_ t: Int, _ q: Int = 0) -> [Int: Int] { let l = p.patterns[q].lanes[t]; return Dictionary(uniqueKeysWithValues: (0..<l.length).filter { l.steps[$0].on }.map { ($0, l.steps[$0].note) }) }
            func grab(only: Int? = nil, over: Bool = false) -> Int { guard let f = mem.phrases.last else { return 0 }; let w = f.window; return Recall.write(f, w.bar, w.bars, only: only, over: over, &p, 0) }
            tr_boot(); set(2, [P.engine: 8]); _ = tr_play(true); _ = render(2 + 0.125 * 0.2)           // deux mesures plus loin, un peu en retard
            jam([(0, 60, 1), (3, 63, 2), (6, 67, 1), (11, 58, 3)])
            check(mem.phrases.count == 1 && grab() == 4 && steps(2) == [0: 60, 3: 63, 6: 67, 11: 58] && p.patterns[0].lanes[2].length == 16, "jouées sans REC pendant la lecture : quatre notes, à leur place \(steps(2))")
            check([0, 3, 6, 11].map { p.patterns[0].lanes[2].steps[$0].len } == [8, 16, 8, 24], "et leurs durées")
            check({ var w = tr_written(); return !tr_take_written(&w) }(), "REC éteint n'a rien écrit")
            p.patterns[0].lanes[2].steps[1] = Step(on: true, note: 40); _ = grab(over: true); check(steps(2)[1] == 40 && steps(2).count == 5, "PAR-DESSUS garde ce qui y était"); _ = grab(); check(steps(2)[1] == nil, "REMPLACER l'efface")
            // à la frontière d'une mesure, une note un peu en avance appartient à la suivante
            tr_boot(); mem.forget(); _ = tr_play(true); _ = render(2 - 0.125 * 0.3); jam([(0, 62, 1), (4.3, 65, 1)]); check(grab() == 2 && steps(2) == [0: 62, 4: 65], "jouée un peu avant la mesure : elle tombe sur le premier temps \(steps(2))")
            // une longue improvisation : les quatre dernières mesures, là où on les a entendues
            tr_boot(); mem.forget(); _ = tr_play(true); _ = render(0.01); jam((0..<24).map { (Double($0) * 4, 48 + $0, 2) })
            let w = mem.phrases.last!.window; check(w == (2, 4) && grab() == 16 && p.patterns[0].lanes[2].length == 64 && steps(2)[32] == 56 && steps(2)[0] == 64, "six mesures jouées : les quatre dernières, calées sur la boucle de quatre \(w)")
            // à l'arrêt : le tempo des doigts
            for tempo in [104, 120, 137] as [Double] {
                tr_boot(); mem.forget(); _ = render(0.3); let off = [0, 0.1, -0.08, 0.06, 0.1, -0.1, 0.05, -0.06, 0.02, 0.09]
                let at = [0, 2, 3, 6, 8, 12, 14, 19, 22, 28]; jam(at.enumerated().map { (Double($1) + off[$0], 60 + $0, 1) }, tempo: tempo); _ = grab()
                check(Set(steps(2).keys) == Set(at) && p.patterns[0].lanes[2].length == 32, "à l'arrêt, joué à \(Int(tempo)) pour une machine à 120 : deux mesures justes, \(steps(2).keys.sorted())")
            }
            // des silences, des arrêts, plusieurs pistes
            tr_boot(); mem.forget(); _ = render(0.1); jam([(0, 60, 1)]); _ = render(3); jam([(0, 62, 1), (2, 64, 1)]); _ = tr_play(true); _ = render(0.5); jam([(0, 65, 1)], 3); check(mem.phrases.map(\.notes.count) == [1, 2, 1], "un silence, puis PLAY : trois phrases \(mem.phrases.map(\.notes.count))")
            tr_boot(); mem.forget(); p = Project(); _ = tr_play(true); _ = render(0.02); jam([(0, 60, 1)], 2); jam([(2, 40, 1)], 5); let n = mem.phrases.last!.notes.count; check(n == 2 && grab(only: 5) == 1 && steps(2).isEmpty && steps(5).count == 1 && grab() == 2 && steps(2) == [0: 60], "deux pistes : une seule, ou les deux")
            tr_boot(); mem.forget(); p = Project(); set(2, [P.engine: 8]); _ = tr_arp(2, Int32(TR_ARP_ON), 1); _ = tr_arp(2, Int32(TR_ARP_CHORD), 4); _ = tr_play(true); _ = render(1.9); jam([(1, 60, 15.5)]); _ = grab()
            check(steps(2).count >= 14 && Set(steps(2).values) == [60, 63, 67] && p.arps[2][A.steps] == 0, "un arpège : ses notes, prêtes à jouer telles quelles (\(steps(2).count))")
            tr_boot(); mem.forget(); for i in 0..<5000 { mem.absorb({ var w = tr_played(); w.at = Double(i); w.s = Step(on: true).c; return w }()) }; check(mem.hits.count == Recall.most, "la mémoire a une fin")
        }
        print("— refondre")
        do {
            let d = FileManager.default.temporaryDirectory.appendingPathComponent("fonte-\(ProcessInfo.processInfo.processIdentifier)"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: d) }
            func cook(_ p: Project, _ o: Melt.Order) -> [Float] {
                let a = d.appendingPathComponent("p"), b = d.appendingPathComponent("s"); try? Melt.prepared(p, o).encoded().write(to: a); try? FileManager.default.removeItem(at: b)
                return Melt.cook([a.path, "\(o.pattern)", "\(o.bars)", "\(o.from.reduce(0) { $0 | 1 << $1 })", b.path]) == 0 ? (try? Data(contentsOf: b))?.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } ?? [] : []
            }
            /// La ressemblance de deux sons, au meilleur décalage d'un bloc ou deux.
            func like(_ a: [Float], _ b: [Float]) -> Float {
                let n = min(a.count, b.count) - 100; var best: Float = 0
                for o in -48...48 { var x: Float = 0, u: Float = 1e-9, v: Float = 1e-9; for i in stride(from: 50, to: n, by: 3) { let s = a[i], t = b[i + o]; x += s * t; u += s * s; v += t * t }; best = max(best, x / (u * v).squareRoot()) }
                return best
            }
            var base = Project(); base.global[G.tempo] = 117; base.global[G.pump] = 0.6; base.global[G.swing] = 0.3
            func lane(_ t: Int, _ e: Int, _ n: [(Int, Int)], _ more: [Int: Float] = [:], len: Int = 16) { base.sounds[t][P.engine] = Float(e); for (k, v) in more { base.sounds[t][k] = v }; base.patterns[2].lanes[t].length = len; for (i, x) in n { base.patterns[2].lanes[t].steps[i] = Step(on: true, note: x) } }
            lane(0, 21, [(0, 40), (4, 40), (8, 40), (12, 40)]); lane(4, 8, [(0, 36), (3, 48), (10, 43)], [P.pan: -0.5, P.filter: -0.2]); lane(5, 10, [(2, 60), (6, 64), (20, 67)], [P.delay: 0.6, P.reverb: 0.7, P.decay: 0.7], len: 32)
            check(Melt.heard(base, 2) == [0, 4, 5] && Melt.free(base) == 1 && Melt.bars(base, [4], 2) == 1 && Melt.bars(base, [4, 5], 2) == 2, "il sait qui joue, quelle piste est libre, et combien de mesures il faut")
            for (o, what) in [(Melt.Order(from: [4], to: 1, bars: 1, pattern: 2), "une basse"), (.init(from: [5], to: 1, bars: 2, pattern: 2), "un son noyé d'écho"), (.init(from: [0, 4, 5], to: 1, bars: 2, pattern: 2), "trois pistes, pompe comprise"), (.init(from: [4, 5], to: 4, bars: 4, pattern: 2), "deux pistes sur l'une d'elles, quatre mesures")] {
                let v = cook(base, o), want = Int((Double(o.bars) * 240 / 117 * 48_000).rounded()); check(abs(v.count - want) <= 1 && v.count > 1000, "\(what) : la durée exacte, \(v.count) sur \(want)"); guard v.count > 1000, let w = try? Waves.keep("FONTE ESSAI", v, o.bars * 4) else { continue }
                var x = base; Melt.lay(w, gain: peak(w.data[...]) / peak(v[...]), o, &x); x.waves[o.to] = w.id
                check(Melt.heard(x, 2) == Set(Melt.heard(base, 2)).subtracting(o.from).union([o.to]).sorted() && x.patterns[2].lanes[o.to].steps.filter(\.on).count == 1, "\(what) : un seul pas la joue, et les pistes fondues se taisent")
                let back = cook(x, .init(from: [o.to], to: 7, bars: o.bars, pattern: 2)), db = 20 * log10(rms(back[...]) / rms(v[...])), same = like(v, back)
                check(abs(db) < 0.5 && same > 0.97, String(format: "%@ : rejouée, elle sonne pareil (%+.2f dB, ressemblance %.3f)", what, db, same))
            }
            // la boucle se referme : la queue de l'écho est déjà au début
            let wet = cook(base, .init(from: [5], to: 1, bars: 2, pattern: 2)); check(rms(wet[0..<4000]) > 0.1 * rms(wet[...]), "la fin de l'écho revient au début de la boucle")
            var calm = base; for t in 0..<trackCount { calm.patterns[2].lanes[t] = Lane() }; check(cook(calm, .init(from: [4], to: 1, bars: 1, pattern: 2)).allSatisfy { abs($0) < 1e-4 }, "un motif vide reste muet")
            var gone = base; gone.sounds[4][P.engine] = Float(Waves.engine); gone.waves[4] = "ABSENT~0000000000"; check(cook(gone, .init(from: [4], to: 1, bars: 1, pattern: 2)).isEmpty, "un WAV absent : refusé, et non joué en silence")
            check(Melt.cook(["rien"]) != 0 && Melt.cook(["/nulle/part", "0", "1", "1", "/tmp/x"]) != 0, "un ordre mal écrit est refusé"); tr_boot()
        }
        print("— l'enregistrement en direct")
        tr_boot(); _ = tr_rec(true); _ = tr_play(true); _ = render(0.49)             // presque au 5e pas
        _ = tr_note(4, 62, 90); let before = hits(4); _ = render(0.25); _ = tr_note(4, 62, 0); _ = render(0.1)
        var w = tr_written(), got: [tr_written] = []
        while tr_take_written(&w) { got.append(w) }
        check(got.count == 2 && got.allSatisfy { $0.track == 4 && $0.step == 4 && $0.s.note == 62 }, "la note s'écrit au pas le plus proche (\(got.first.map { $0.step + 1 } ?? 0))")
        check(got.last.map { $0.s.len == 16 } == true, "avec sa durée : \(got.last?.s.len ?? 0) huitièmes")
        check(hits(4) == before + 1, "sans jouer deux fois")
        _ = render(1.8); check(hits(4) == before + 2, "et revient au tour suivant")
        let store = Store()
        store.absorb(got[1]); check(store.project.patterns[0].lanes[4].steps[4].on, "le projet la reçoit")
        // la prise
        func took() -> [Float] {
            var b = [Float](repeating: 0, count: 2048), o: [Float] = []
            while case let k = Int(tr_record_read(&b, 1024)), k > 0 { o += b[0..<(2 * k)] }
            return o
        }
        func exact(_ bars: Double, _ bpm: Double) -> Int { Int((bars * 240 * 48_000 / bpm).rounded()) }
        for (bpm, bars) in [(120.0, 2), (116, 3), (133.7, 5)] {
            tr_boot(); set(0, [P.engine: 21]); for k in 0..<4 { var s = tr_step(on: 1, note: 36, vel: 120, prob: 100, ratchet: 1, slide: 0, len: 4, spare: 0, lock: (-1, -1, -1, -1), chord: 0, strum: 0); s.note = 36; _ = tr_set_step(0, 0, Int32(4 * k), s) }
            _ = tr_set_global(Int32(G.tempo), Float(bpm)); _ = render(0.1)
            _ = tr_take(Int32(bars), true, false); _ = tr_play(true)
            let out = render(Double(bars) * 240 / bpm + 1).0, t = took(), n = t.count / 2, at = (0..<(out.count - n)).first { k in (0..<400).allSatisfy { out[k + $0] == t[2 * $0] } && out[k + 200] != 0 } ?? -1
            check(n == exact(Double(bars), bpm), "\(bars) mesures à \(bpm) BPM : \(n) échantillons, au compte près")
            check(at >= 0 && (0..<n).allSatisfy { out[at + $0] == t[2 * $0] } && !tr_state().playing && tr_take_state().phase == 0, "identique à ce qui sort ; la lecture s'arrête avec elle")
            check((t.firstIndex { abs($0) > 0.001 } ?? 9999) < 200, "elle commence sur l'attaque")
        }
        tr_boot(); _ = tr_play(true); _ = render(1.3); _ = tr_take(1, false, false); _ = render(0.3)
        check(tr_take_state().phase == 1 && took().isEmpty, "en lecture : elle attend la mesure"); _ = render(2.6)
        check(took().count / 2 == 96_000 && tr_state().playing && !tr_take_state().cut, "puis prend une mesure pile, et la lecture continue")
        _ = tr_take(0, false, false); _ = render(0.1); _ = render(5); _ = tr_take_end(false); _ = render(2.2)
        let free = took().count / 2; check(free % 96_000 == 0 && free > 0 && tr_take_state().bars == free / 96_000, "libre : le second clic finit la mesure (\(free / 96_000) mesures)")
        _ = tr_take(4, false, false); _ = render(0.1); _ = tr_take_end(false); _ = render(0.1); check(tr_take_state().phase == 0 && took().isEmpty, "annulée avant de partir : rien")
        _ = tr_take(4, false, false); _ = render(3); _ = tr_play(false); _ = render(0.1); check(tr_take_state().cut && tr_take_state().phase == 0 && !took().isEmpty, "lecture arrêtée en route : ce qui est pris reste")
        // les pistes séparées : leur somme redonne le mélange, tant que ni la chauffe ni le limiteur n'y touchent
        func apart() -> [Float] {
            let c = 2 * Int(TR_STEMS); var b = [Float](repeating: 0, count: 512 * c), o: [Float] = []
            while case let k = Int(tr_stems_read(&b, 512)), k > 0 { o += b[0..<(k * c)] }
            return o
        }
        for loud in [false, true] {
            tr_boot(); var p = Factory.project; p.global[G.satur] = 0; p.sounds[2][P.mute] = 1; p.sounds[4][P.delay] = 0.6; p.sounds[4][P.reverb] = 0.6
            for t in 0..<8 where !loud { p.sounds[t][P.level] *= 0.6 }
            let st = Store(); st.replace(p); for _ in 0..<50 { st.push(); _ = render(0.00025) }
            _ = render(0.2); _ = tr_take(2, true, true); _ = tr_play(true)
            var mix: [Float] = [], parts: [Float] = []
            for _ in 0..<60 { _ = render(0.1); mix += took(); parts += apart() }
            let c = 2 * Int(TR_STEMS), n = mix.count / 2; var off: Float = 0, top = [Float](repeating: 0, count: c / 2), high: Float = 0
            guard n > 0, parts.count == n * c else { check(false, "pistes séparées : \(parts.count / c) échantillons pour \(n)"); continue }
            for i in 0..<n { for s in 0..<2 {
                var sum: Float = 0
                for k in 0..<(c / 2) { let v = parts[i * c + 2 * k + s]; sum += v; top[k] = max(top[k], abs(v)) }
                off = max(off, abs(sum - mix[2 * i + s])); high = max(high, abs(mix[2 * i + s]))
            } }
            if loud { check(top.allSatisfy(\.isFinite), String(format: "pistes séparées à plein niveau : crête %.2f, gardée telle quelle", top.max() ?? 0)) } else {
                check(off < 1e-5, String(format: "pistes séparées : même longueur, et leur somme redonne le mélange (écart %.7f, crête %.2f)", off, high))
                check(top[2] < 1e-5 && top[0] > 0.01 && top[4] > 0.01 && top[8] > 0.001, "chacune à sa place ; la piste muette est vide, l'écho et la réverbération sont à part")
            }
        }
        print("— FILL et les effets à tenir")
        func hit(_ t: Int) -> Int { withUnsafeBytes(of: tr_state().hits) { Int($0.bindMemory(to: UInt32.self)[t]) } }
        /// Les coups de chaque piste en huit mesures.
        func bars(_ fill: Bool) -> [Int] {
            let a = (0..<8).map(hit); _ = tr_hold(Int32(TR_FILL), fill); _ = render(16); _ = tr_hold(Int32(TR_FILL), false)
            return (0..<8).map { hit($0) - a[$0] }
        }
        func step(_ t: Int32, _ i: Int32, when: UInt8 = 0, prob: UInt8 = 100, note: UInt8 = 48) { _ = tr_set_step(0, t, i, tr_step(on: 1, note: note, vel: 100, prob: prob, ratchet: 1, slide: 0, len: 4, spare: when, lock: (-1, -1, -1, -1), chord: 0, strum: 0)) }
        tr_boot(); for (t, e) in [21, 22, 23, 8, 8, 22].enumerated() { set(t, [P.engine: Float(e)]) }
        for i in [0, 4, 8, 12] as [Int32] { step(0, i) }; step(1, 4); step(1, 12); step(2, 2); step(2, 6); step(3, 0, when: 1); step(3, 3, when: 2); step(3, 5); step(4, 7, prob: 1); step(5, 4); step(5, 14, when: 1)
        _ = tr_play(true); _ = render(0.01); let calm = bars(false), full = bars(true), after = bars(false)
        check(full[0] == calm[0] && calm[0] == 32, "FILL : le kick ne change pas (\(calm[0]) coups en huit mesures, \(full[0]) avec)")
        check(full[1] > calm[1] + 8 && full[2] > calm[2] + 8, "la caisse et le charley remplissent les trous : \(calm[1]) → \(full[1]), \(calm[2]) → \(full[2])")
        check(calm[3] == 16 && full[3] == 16, "un pas de FILL remplace un pas ordinaire")
        check(calm[4] < 4 && full[4] == 8, "un pas au hasard joue à coup sûr : \(calm[4]) → \(full[4])")
        check(calm[5] == 8 && full[5] == 16, "une piste qui a ses pas de FILL joue ceux-là, et rien d'autre")
        check(Array(after[0...3]) == Array(calm[0...3]), "lâchée, tout redevient comme avant")
        /// Un kick dont chaque pas a sa hauteur, avec une touche tenue de `a` à `b` secondes ; 120 BPM, un pas = 6000 échantillons.
        func pass(_ h: Int32, _ a: Double, _ b: Double, _ len: Double, bright: Bool = false) -> [Float] {
            tr_boot(); set(0, [P.engine: bright ? 8 : 21, P.level: 0.5]); _ = tr_set_global(Int32(G.pump), 0); _ = tr_set_global(Int32(G.satur), 0)
            for i in 0..<16 { step(0, Int32(i), note: UInt8(30 + i * (bright ? 2 : 1))) }
            _ = render(0.3); _ = tr_play(true); var o = render(a).0
            if h >= 0 { _ = tr_hold(h, true) }; o += render(b - a).0
            if h >= 0 { _ = tr_hold(h, false) }; return o + render(len - b).0
        }
        func gap(_ x: [Float], _ y: [Float], _ r: Range<Int>) -> Float { r.reduce(0) { max($0, abs(x[$1] - y[$1])) } }
        func level(_ x: [Float], _ r: Range<Int>) -> Float { rms(x[r]) }
        let clear = pass(-1, 1, 3.5, 6), roll = pass(Int32(TR_ROLL), 1, 3.5, 6), sec = 48_000
        check(clear.allSatisfy(\.isFinite) && roll.allSatisfy(\.isFinite) && gap(clear, roll, 0..<sec) == 0, "ROULE : rien ne change avant")
        let two = (sec * 5 / 4 + 9000)..<(sec * 7 / 4), loop = two.reduce(Float(0)) { max($0, abs(roll[$1] - roll[$1 + 12_000])) }, own = two.reduce(Float(0)) { max($0, abs(clear[$1] - clear[$1 + 12_000])) }
        check(loop < own * 0.05 && own > 0.05, String(format: "puis les deux mêmes pas tournent en boucle (écart %.4f, sans elle %.2f)", loop, own))
        let late = (sec * 3 + 12_000)..<(sec * 3 + 18_000), tight = late.reduce(Float(0)) { max($0, abs(roll[$1] - roll[$1 + 3000])) }
        check(tight < own * 0.05 && level(roll, late) > 0.01, String(format: "de plus en plus serré : un demi-pas au bout d'une mesure et demie (écart %.4f)", tight))
        check(gap(clear, roll, (sec * 7 / 2 + 400)..<(sec * 6)) < 1e-4, "lâchée, la musique reprend là où elle en serait")
        let tape = pass(Int32(TR_TAPE), 1, 3, 5)
        check(level(tape, (sec + 2400)..<(sec * 3 / 2)) > 0.01 && level(tape, (sec * 21 / 10)..<(sec * 3)) < 1e-5 && gap(clear, tape, (sec * 3 + 600)..<(sec * 5)) < 1e-4, "BANDE : ralentit, s'arrête, et repart à sa place")
        let plain = pass(-1, 1, 3, 5, bright: true), dark = pass(Int32(TR_SWEEP), 1, 3, 5, bright: true)
        func edge(_ x: [Float], _ r: Range<Int>) -> Float { rms(r.map { i -> Float in let a = x[i + 3] - x[i], b = x[i + 2] - x[i + 1]; return a - 3 * b }[...]) }
        let end = (sec * 5 / 2)..<(sec * 3), back = (sec * 7 / 2)..<(sec * 4)
        check(edge(dark, end) < edge(plain, end) * 0.05 && abs(edge(dark, back) / edge(plain, back) - 1) < 0.02, String(format: "FILTRE : les aigus tombent à %.0f %%, puis reviennent à %.0f %%", 100 * edge(dark, end) / edge(plain, end), 100 * edge(dark, back) / edge(plain, back)))
        let thrown = pass(Int32(TR_THROW), 1, 2, 4, bright: true), dub = pass(Int32(TR_THROW), 1, 2, 4)
        check(gap(plain, thrown, (sec * 2)..<(sec * 4)) > 0.02 && gap(clear, dub, 0..<(sec * 4)) < 1e-4, "ÉCHO : les notes y partent, pas le kick")
        print("— les deux LFO")
        do {
            let all = (0..<Int(TR_LFO_SHAPES)).map { i in (0..<4000).map { tr_lfo(Int32(i), Int32($0 / 100), Double($0 % 100) / 100, 2, 1) } }
            check(all.allSatisfy { $0.allSatisfy { abs($0) <= 1 } && $0.max()! > 0.9 && $0.min()! < -0.9 }, "sept formes, toutes de -1 à 1")
            check([0, 1, 2, 3, 4].allSatisfy { abs(all[$0].reduce(0, +) / 4000) < 0.02 } && [5, 6].allSatisfy { abs(all[$0].reduce(0, +) / 4000) < 0.3 }, "et centrées")
            check(zip(all[6], all[6].dropFirst()).allSatisfy { abs($0 - $1) < 0.06 }, "HASARD LISSE : sans marche")
            check((0..<40).map { tr_lfo(5, Int32($0), 0, 2, 0) } != (0..<40).map { tr_lfo(5, Int32($0), 0, 2, 1) } && (0..<40).map { tr_lfo(5, Int32($0), 0, 2, 0) } != (0..<40).map { tr_lfo(5, Int32($0), 0, 3, 0) }, "chaque LFO, chaque piste a son hasard")
            func turns() -> [Double] { withUnsafeBytes(of: tr_state().lfo) { $0.bindMemory(to: Double.self).map { $0 } } }
            var p = Project(); p.global[G.tempo] = 120
            for t in 1..<trackCount { p.sounds[t][P.mute] = 1 }
            p.sounds[0][P.engine] = 15; p.sounds[0][P.harm] = 0; p.sounds[0][P.hold] = 1; p.sounds[0][P.lfoRate] = -2; p.sounds[0][P.lfo2Rate] = 6
            p.patterns[0].lanes[0].steps[0] = Step(on: true, note: 45); p.patterns[0].lanes[0].steps[0].len = 128
            func play(_ s: Double, _ f: (inout Project) -> Void) -> [Float] {
                var q = p; f(&q); tr_boot(); let st = Store(); st.replace(q); _ = render(0.2); _ = tr_pattern(0, 0); _ = tr_play(true); return render(s).0
            }
            _ = play(4, { _ in }); let n = turns()
            check(abs(n[0] - 2.0 / 16) < 0.002 && abs(n[1] - 8) < 0.02, String(format: "en deux mesures : 16 MES fait un huitième de tour, 1/4 en fait huit (%.3f, %.2f)", n[0], n[1]))
            let plain = play(2) { _ in }
            // des mots : le bruit des consonnes change à chaque rendu ; des voyelles, non
            let word = { (q: inout Project) in q.sounds[0][P.harm] = 0.5; q.sounds[0][P.morph] = 0.3 }
            print("  (un mot rendu deux fois diffère de \(apart(play(2, word), play(2, word))))")
            func apart(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).reduce(0) { max($0, abs($1.0 - $1.1)) } }
            for (i, d) in Say.dests.enumerated() {
                let a = play(2) { $0.sounds[0][P.lfo2Amt] = 0.8; $0.sounds[0][P.lfo2Dest] = Float(i) }, b = play(2) { $0.sounds[0][P.lfoRate] = 6; $0.sounds[0][P.lfoAmt] = 0.8; $0.sounds[0][P.lfoDest] = Float(i) }
                check(apart(a, plain) > 0.01 && apart(a, b) == 0, "le second LFO vers \(d) : exactement comme le premier")
            }
            let dice = { (q: inout Project) in q.sounds[0][P.lfo2Amt] = 1; q.sounds[0][P.lfo2Dest] = 1; q.sounds[0][P.lfo2Shape] = 5 }
            check(apart(play(3, dice), play(3, dice)) == 0, "le hasard se rejoue pareil à chaque PLAY")
            let both = play(2) { $0.sounds[0][P.lfoRate] = 6; $0.sounds[0][P.lfoAmt] = 0.3; $0.sounds[0][P.lfoDest] = 1; $0.sounds[0][P.lfo2Amt] = 0.3; $0.sounds[0][P.lfo2Dest] = 1 }
            let one = play(2) { $0.sounds[0][P.lfo2Amt] = 0.6; $0.sounds[0][P.lfo2Dest] = 1 }
            check(apart(both, one) < 0.02, "deux LFO pareils sur MORPH s'ajoutent")
            let hard = play(4) { for k in P.lfos { $0.sounds[0][k.amt] = 1; $0.sounds[0][k.shape] = 4; $0.sounds[0][k.rate] = 10 }; $0.sounds[0][P.lfoDest] = 5; $0.sounds[0][P.lfo2Dest] = 3 }
            check(hard.allSatisfy { $0.isFinite && abs($0) < 1.5 }, "deux carrés à fond, au plus vite : le son tient")
            var k = Project(); for l in P.lfos { k.sounds[3][l.rate] = -2; k.sounds[3][l.amt] = 0.4; k.sounds[3][l.shape] = 6; k.sounds[3][l.dest] = 2 }
            check((try? Project(data: k.encoded())) == k, "gardés dans le fichier")
            var old = try! JSONSerialization.jsonObject(with: k.encoded()) as! [String: Any], tracks = old["pistes"] as! [[String: Any]]
            for i in tracks.indices { for n in ["lfo-forme", "lfo2-vitesse", "lfo2-force", "lfo2-but", "lfo2-forme"] { tracks[i][n] = nil }; tracks[i]["lfo-vitesse"] = 1 }; old["pistes"] = tracks
            let back = try? Project(data: JSONSerialization.data(withJSONObject: old))
            check(back?.sounds[3][P.lfoShape] == 0 && back?.sounds[3][P.lfo2Amt] == 0 && back.map { Say.param(P.lfoRate, $0.sounds[3][P.lfoRate], engine: 8) } == "2 MES", "un projet d'avant : un sinus, un second LFO muet, et 2 MES reste 2 MES")
            check(P.all.enumerated().allSatisfy { $0 == $1.id } && P.all.count == Int(TR_PARAMS) && !P.all[P.lfoRate].bipolar && P.all[P.tune].bipolar, "les réglages sont dans l'ordre du moteur")
            tr_boot(); _ = render(0.1)
        }
        print("— la gamme")
        do {
            let la = Scale(on: true, root: 9, mode: 1), mask = Int32(la.pitches)
            check((48..<60).map { Int(tr_snap(mask, Int32($0))) } == [48, 48, 50, 50, 52, 53, 53, 55, 55, 57, 57, 59], "LA MINEUR : chaque note va à la plus proche, celle du dessous à égalité")
            check(Scale.modes.allSatisfy { m in m.steps.first == 0 && Set(m.steps).count == m.steps.count } && (0..<12).allSatisfy { r in Scale.modes.indices.allSatisfy { k in let s = Scale(on: true, root: r, mode: k); return (0...127).allSatisfy { let n = Int(tr_snap(Int32(s.pitches), Int32($0))); return (0...127).contains(n) && s.pitches >> (n % 12) & 1 == 1 } } }, "les 18 modes, sur 12 toniques : jamais une note dehors")
            func heard(_ t: Int) -> Int { let s = tr_state(); return withUnsafeBytes(of: s.heard) { Int($0.bindMemory(to: Int32.self)[t]) } }
            func play(_ t: Int32, _ n: Int32) -> Int { _ = tr_note(t, n, 100); _ = render(0.05); let h = heard(Int(t)); _ = tr_note(t, n, 0); _ = render(0.05); return h }
            tr_boot(); set(0, [P.engine: 21]); set(1, [P.engine: 8]); set(2, [P.engine: 8, P.tune: 3]); set(3, [P.engine: 8]); _ = render(0.05)
            check(play(1, 61) == 61, "sans gamme : DO# reste DO#"); _ = tr_scale(mask, 1 << 3); _ = render(0.05)
            check(play(1, 61) == 60 && play(1, 64) == 64, "avec : DO# devient DO, MI reste MI"); check(play(0, 61) == 61, "une grosse caisse n'y va pas"); check(play(3, 61) == 61, "une piste libre non plus")
            check(play(2, 60) == 62, "TON compris : DO + 3 tombe sur RÉ, pas sur RÉ#")
            _ = tr_set_step(0, 1, 0, Step(on: true, note: 66).c); _ = tr_play(true); _ = render(0.1); check(heard(1) == 65, "les pas aussi"); _ = tr_play(false)
            _ = tr_scale(0, 0); _ = tr_play(true); _ = render(0.1); check(heard(1) == 66, "gamme arrêtée : le pas retrouve sa note"); _ = tr_play(false); _ = render(0.1)
            var a = Arp(); a[A.on] = 1; a[A.chord] = 3; a[A.octaves] = 1; for (k, v) in a.v.enumerated() { _ = tr_arp(5, Int32(k), v) }; set(5, [P.engine: 8]); _ = tr_scale(mask, 0)
            _ = tr_note(5, 57, 100); var set1 = Set<Int>(); for _ in 0..<40 { _ = render(0.05); set1.insert(heard(5)) }; _ = tr_note(5, 57, 0)
            check(set1.subtracting([-1]) == [57, 60, 64], "l'arpège d'un accord MAJ de LA se plie : \(set1.sorted())")
            var p = Project(); for t in 0..<8 { p.sounds[t][P.engine] = 8 }; p.sounds[0][P.engine] = 21
            check(p.guessScale() == nil, "rien à deviner sans notes")
            for (i, n) in [38, 38, 41, 45, 43, 38, 36, 40].enumerated() { p.patterns[0].lanes[1].steps[i * 2] = Step(on: true, note: n) }; for (i, n) in [62, 65, 69, 70, 67].enumerated() { p.patterns[0].lanes[2].steps[i * 3] = Step(on: true, note: n) }; p.patterns[0].lanes[0].steps[0] = Step(on: true, note: 37)
            let g = p.guessScale(); check(g?.name == "RÉ MINEUR", "une ligne en RÉ mineur est reconnue : \(g?.name ?? "—")")
            p.scale = Scale(on: true, root: 2, mode: 12, free: [3]); check((try? Project(data: p.encoded())) == p, "gardée dans le fichier")
            check((try? Project(data: Project().encoded())) == Project() && !String(data: (try? Project().encoded()) ?? Data(), encoding: .utf8)!.contains("gamme"), "un projet sans gamme s'écrit comme avant")
            if let f = Optional(Factory.project) { print("  (projet de départ : \(f.guessScale()?.name ?? "—"))") }
        }
        print("— le morceau")
        do {
            /// Motif 1 : 4 kicks et 2 caisses en une mesure. Motif 2 : 1 kick, deux mesures. À 120 BPM, une mesure dure deux secondes.
            func compose(_ parts: [(Int32, Int32, Int32)], loop: Bool = false, on: Bool = true) {
                tr_boot(); set(0, [P.engine: 21]); set(1, [P.engine: 22])
                for i in [0, 4, 8, 12] as [Int32] { step(0, i) }; step(1, 4); step(1, 12)
                _ = tr_set_step(1, 0, 0, tr_step(on: 1, note: 40, vel: 100, prob: 100, ratchet: 1, slide: 0, len: 4, spare: 0, lock: (-1, -1, -1, -1), chord: 0, strum: 0)); _ = tr_set_length(1, 0, 32)
                for (i, p) in parts.enumerated() { _ = tr_song_part(Int32(i), p.0, p.1, p.2, 0) }
                _ = tr_song(Int32(parts.count), on, loop); _ = render(0.1)
            }
            let list: [(Int32, Int32, Int32)] = [(0, 2, 2), (1, 1, 0), (0, 1, 0)]
            compose(list); let a = hit(0); _ = tr_take(0, false, true); _ = tr_play(true)
            var way: [Int32] = [], parts: [Float] = [], n = 0
            for _ in 0..<110 { _ = render(0.1); let s = tr_state(); if s.song >= 0, way.last != s.song { way.append(s.song) }; n += took().count / 2; parts += apart() }
            check(way == [0, 1, 2] && hit(0) - a == 8 + 1 + 4 && !tr_state().playing, "trois parties dans l'ordre, chacune avec ses tours, puis la lecture s'arrête : \(way), \(hit(0) - a) kicks")
            check(n == 5 * 96_000 && tr_take_state().bars == 5 && !tr_take_state().cut, "une prise libre finit pile avec lui : \(n) échantillons, cinq mesures")
            let c = 2 * Int(TR_STEMS); func top(_ r: Range<Int>) -> Float { parts.count < n * c ? 9 : r.reduce(0) { max($0, abs(parts[$1 * c + 2])) } }
            check(top(0..<(4 * 48_000)) < 1e-4 && top((8 * 48_000)..<(10 * 48_000)) > 0.01, String(format: "la caisse se tait dans la première partie (%.6f), et joue dans la dernière (%.3f) ; \(parts.count / c) échantillons", top(0..<(4 * 48_000)), top((8 * 48_000)..<(10 * 48_000))))
            compose(list, loop: true); _ = tr_play(true); _ = render(10.5); check(tr_state().playing && tr_state().song == 0, "en boucle : il reprend au début")
            _ = tr_song_go(2); _ = render(0.1); check(tr_state().songNext == 2 && tr_state().song == 0, "aller à une partie : elle attend la mesure"); _ = render(2); check(tr_state().song == 2 && tr_state().songNext == -1, "puis elle joue")
            _ = tr_song_moved(0, 0); _ = render(0.1); check(tr_state().song == 0 && tr_state().pattern == 0, "déplacée dans la liste, elle continue")
            _ = tr_song(3, false, true); _ = render(6); check(tr_state().song == -1 && tr_state().pattern == 0 && tr_state().playing, "coupé en route : le motif en cours tourne seul")
            _ = tr_song_go(1); _ = tr_song(3, true, true); _ = render(2.2); check(tr_state().song == 1, "remis en marche : il part à la mesure, d'où on l'a laissé")
            _ = tr_play(false); _ = render(0.1); _ = tr_song_go(1); _ = tr_play(true); _ = render(0.1); check(tr_state().song == 1 && tr_state().pattern == 1, "à l'arrêt, PLAY part de la partie choisie")
            compose(list, on: false); _ = tr_play(true); _ = render(9); check(tr_state().song == -1 && tr_state().pattern == 0, "morceau arrêté : les motifs se jouent comme avant")
            // une machine qui mène envoie la position : mesure 4, second tour du motif 2… la deuxième partie
            compose(list); _ = tr_midi_mode(false, false, true); _ = tr_midi_realtime(0xF2, 40, 0); _ = tr_midi_realtime(0xFB, 0, 0)
            var ll = [Float](repeating: 0, count: 1000), rr = ll
            for k in 0..<12 { _ = tr_midi_realtime(0xF8, 0, Double(k * 1000)); tr_render_at(&ll, &rr, 1000, Double(k * 1000), 1) }
            check(tr_state().song == 1 && tr_state().pattern == 1, "l'horloge MIDI donne une position : le bon endroit du morceau (partie \(tr_state().song + 1))")
        }
        print("— les accords")
        do {
            let minor = Scale(on: true, root: 9, mode: 1)
            func spell(_ k: Int, _ v: Int, _ s: Scale, _ n: Int) -> [Int] { var x = P.all.map(\.start); x[P.engine] = 10; x[P.chord] = Float(k); x[P.voicing] = Float(v); return Chord.notes(x, s, on: n) }
            check(spell(1, 0, minor, 57) == [57, 60, 64] && spell(1, 0, minor, 55) == [55, 59, 62] && spell(1, 0, minor, 59) == [59, 62, 65], "LA mineur : LA DO MI, SOL SI RÉ, SI RÉ FA")
            check((0..<7).map { Chord.name(1, spell(1, 0, minor, 57 + Scale.modes[1].steps[$0])) } == ["LAm", "SI°", "DO", "RÉm", "MIm", "FA", "SOL"], "et leurs noms")
            check((0..<7).map { Chord.name(2, spell(2, 0, minor, 57 + Scale.modes[1].steps[$0])) } == ["LAm7", "SIm7b5", "DO maj7", "RÉm7", "MIm7", "FA maj7", "SOL7"], "les septièmes aussi")
            check(spell(3, 0, minor, 57) == [57, 60, 67, 71] && spell(6, 0, minor, 57) == [57, 62, 64] && spell(7, 0, minor, 57) == [57, 64, 69] && spell(8, 0, minor, 57) == [57, 69, 81] && spell(9, 0, minor, 57) == [57, 62, 67], "neuvième, sus 4, quinte, octaves, quartes")
            check(spell(1, 1, minor, 57) == [57, 48, 52] && spell(1, 2, minor, 57) == [57, 52, 60] && spell(1, 3, minor, 57) == [57, 64, 72], "deux renversements, et l'accord ouvert")
            let near = [57, 62, 64, 65].map { spell(1, 4, minor, $0).sorted() }; check(near == [[57, 60, 64], [57, 62, 65], [59, 64, 67], [57, 60, 65]], "au plus près : LAm, RÉm, MIm, FA sans sauter")
            var bad = 0
            for m in Scale.modes.indices { for r in 0..<12 { let g = Scale(on: true, root: r, mode: m); for k in 0..<Chord.kinds.count { for v in 0..<5 { for n in stride(from: 0, to: 128, by: 5) {
                let base = Int(tr_snap(Int32(g.pitches), Int32(n))), c = spell(k, v, g, base)
                if c[0] != base || Set(c).count != c.count || !c.allSatisfy({ (0...127).contains($0) && g.pitches >> ($0 % 12) & 1 == 1 }) || (k > 0 && m != 17 && (24...96).contains(n) && c.count < 3) { bad += 1 }
            } } } } }
            check(bad == 0, "18 gammes, 12 toniques, 10 formes, 5 dispositions : jamais une note hors de la gamme, ni deux fois la même (\(bad))")
            /// La force d'une note dans le son.
            func tone(_ v: [Float], _ n: Int, _ a: Double, _ b: Double) -> Float {
                let x = stride(from: Int(a * 48_000), to: min(v.count, Int(b * 48_000)), by: 1).map { v[$0] }, w = 2 * Double.pi * 440 * pow(2, Double(n - 69) / 12) / 48_000
                var c = 0.0, s = 0.0; for (i, y) in x.enumerated() { let h = 0.5 - 0.5 * cos(2 * .pi * Double(i) / Double(x.count)); c += Double(y) * h * cos(w * Double(i)); s += Double(y) * h * sin(w * Double(i)) }
                return Float(2 * (c * c + s * s).squareRoot() / Double(x.count) * 2)
            }
            func play(_ more: [Int: Float], _ note: Int = 57, _ seconds: Double = 0.8) -> [Float] {
                tr_boot(); _ = tr_chord_scale(Int32(minor.pitches), 9); set(0, [P.engine: 10, P.hold: 1, P.harm: 0.5, P.timbre: 0, P.morph: 0.5, P.level: 0.6].merging(more) { $1 }); _ = render(0.05); _ = tr_note(0, Int32(note), 110); return render(seconds).0
            }
            let one = play([:]), three = play([P.chord: 1]), a = [57, 60, 64].map { tone(three, $0, 0.3, 0.8) }
            check(a.min()! > 0.5 * a.max()! && tone(three, 62, 0.3, 0.8) < 0.1 * a[0] && tone(one, 60, 0.3, 0.8) < 0.05 * tone(one, 57, 0.3, 0.8), String(format: "on entend bien LA, DO et MI : %.3f %.3f %.3f", a[0], a[1], a[2]))
            let loud = rms(three[20_000...]) / rms(one[20_000...]); check((0.7...1.4).contains(loud), String(format: "un accord n'est pas plus fort qu'une note : × %.2f", loud))
            let up = play([P.chord: 1, P.tune: 2]), b = [59, 62, 65].map { tone(up, $0, 0.3, 0.8) }; check(b.min()! > 0.5 * b.max()!, "TON + 2 : SI RÉ FA, encore dans la gamme")
            let slow = play([P.chord: 1, P.strum: 1]); check(tone(slow, 64, 0.02, 0.12) < 0.15 * tone(slow, 57, 0.02, 0.12) && tone(slow, 64, 0.3, 0.8) > 0.5 * tone(slow, 57, 0.3, 0.8), "égrené : le MI arrive après")
            /// Ce qui reste une seconde puis deux après avoir lâché la touche.
            func tail(_ more: [Int: Float]) -> (Float, Float) { _ = play(more); _ = tr_note(0, 57, 0); _ = render(1); let a = rms(render(0.3).0[...]); _ = render(0.7); return (a, rms(render(0.3).0[...])) }
            let t1 = tail([:]), t3 = tail([P.chord: 1]), t4 = tail([P.chord: 1, P.strum: 1])
            check(t3.0 < 1.5 * t1.0 + 1e-4 && t4.0 < 2.5 * t1.0 + 1e-4 && t3.1 < 1.5 * t1.1 + 1e-4, "relâché, l'accord s'éteint comme une note seule")
            // d'un accord à l'autre, et sans : pas de claquement, et plus rien après
            _ = play([P.chord: 2]); _ = tr_set(0, Int32(P.chord), 0); let gone = render(0.5).0; check(tone(gone, 60, 0.2, 0.5) < 0.02 && tone(gone, 57, 0.2, 0.5) > 0.05, "SEUL pendant une note tenue : les autres s'effacent")
            tr_boot(); set(0, [P.engine: 21, P.chord: 2]); _ = tr_note(0, 40, 110); let k1 = render(0.5).0; tr_boot(); set(0, [P.engine: 21]); _ = tr_note(0, 40, 110); check(render(0.5).0 == k1, "un kick reste seul, au bit près")
            // le MIDI qui sort
            tr_boot(); _ = tr_chord_scale(Int32(minor.pitches), 9); set(0, [P.engine: 10, P.hold: 1, P.chord: 2, P.strum: 0.4]); _ = tr_midi_mode(true, false, false); _ = render(0.05)
            var on: [Int: Int] = [:], order: [Int] = [], wrong = 0, heap: [(at: Double, on: Bool, n: Int)] = []
            func listen() { var m = tr_midi(); while tr_midi_next(&m) { let c = Int(m.data.0) & 0xF0; if c == 0x90 || c == 0x80 { heap.append((m.host, c == 0x90, Int(m.data.1))) } } }
            /// Dans l'ordre où un synthé les reçoit.
            func sort() { for e in heap.enumerated().sorted(by: { ($0.1.at, $0.0) < ($1.1.at, $1.0) }).map(\.1) { on[e.n, default: 0] += e.on ? 1 : -1; if e.on { order.append(e.n) }; if !(0...1).contains(on[e.n]!) { wrong += 1 } }; heap = [] }
            _ = tr_note(0, 57, 100); for _ in 0..<20 { _ = render(0.02); listen() }; sort(); check(order == [57, 60, 64, 67] && on.values.allSatisfy { $0 == 1 }, "vers un synthé, les quatre notes partent : \(order)")
            for n in [60, 57, 64, 53, 57] { _ = tr_note(0, Int32(n), 100); for _ in 0..<5 { _ = render(0.01); listen() } }
            for n in [60, 57, 64, 53] { _ = tr_note(0, Int32(n), 0) }; for _ in 0..<40 { _ = render(0.02); listen() }; sort(); check(wrong == 0 && on.values.allSatisfy { $0 == 0 }, "cinq accords à la suite : aucune note coincée ni coupée par une autre (\(wrong))"); _ = tr_midi_mode(false, false, false); wrong = 0
            // la charge : huit pistes de quatre voix, toutes tenues
            tr_boot(); for t in 0..<8 { set(t, [P.engine: Float([8, 2, 6, 14, 20, 13, 0, 16][t]), P.hold: 1, P.chord: 2, P.level: 0.3]); _ = tr_note(Int32(t), Int32(45 + t), 100) }; _ = render(0.2)
            let from = CFAbsoluteTimeGetCurrent(), all = render(3).0, load = (CFAbsoluteTimeGetCurrent() - from) / 3; check(load < 0.5 && all.allSatisfy(\.isFinite) && peak(all[...]) <= 0.96, String(format: "32 voix à la fois : %.0f %% d'un cœur", load * 100))
            tr_boot(); for e in 0..<24 { set(0, [P.engine: Float(e), P.chord: 2, P.strum: 0.2, P.hold: Float(e % 2)]); _ = tr_note(0, 50, 120); let v = render(0.25).0; _ = tr_note(0, 50, 0); if !v.allSatisfy(\.isFinite) || peak(v[...]) > 0.96 || peak(v[...]) < 0.005 { wrong += 1 } }; check(wrong == 0, "les 24 oscillateurs en accords")
            // un accord par pas
            func run(_ base: [Int: Float], _ own: [Int], _ seconds: Double = 2.2, arp: Bool = false) -> [Float] {
                tr_boot(); _ = tr_chord_scale(Int32(minor.pitches), 9); set(0, [P.engine: 10, P.hold: 1, P.harm: 0.5, P.timbre: 0, P.morph: 0.5, P.level: 0.6].merging(base) { $1 })
                for (i, c) in own.enumerated() { var s = Step(on: true, note: 57); s.len = 28; (s.chord, s.spread) = Chord.unpacked(c); _ = tr_set_step(0, 0, Int32(i * 4), s.c) }
                if arp { _ = tr_arp(0, Int32(A.on), 1); _ = tr_arp(0, Int32(A.steps), 1) }; _ = render(0.05); _ = tr_play(true); return render(seconds).0
            }
            let chain = run([:], [Chord.packed(1, -1), Chord.packed(6, -1), 0, Chord.packed(9, 0)]), beat = 0.5
            func has(_ v: [Float], _ i: Int, _ yes: [Int], _ no: [Int]) -> Bool { let a = Double(i) * beat + 0.15, top = tone(v, 57, a, a + 0.27); return yes.allSatisfy { tone(v, $0, a, a + 0.27) > 0.4 * top } && no.allSatisfy { tone(v, $0, a, a + 0.27) < 0.12 * top } }
            check(has(chain, 0, [60, 64], [62, 67]) && has(chain, 1, [62, 64], [60]) && has(chain, 2, [], [60, 62, 64, 67]) && has(chain, 3, [62, 67], [60, 64]), "quatre pas, quatre formes : LA mineur, LA sus4, LA seul, LA en quartes")
            let back = run([P.chord: 2], [Chord.packed(0, -1), 0]); check(has(back, 0, [], [60, 64, 67]) && has(back, 1, [60, 64, 67], []), "un pas SEUL dans une piste en SEPTIÈME, puis l'accord de la piste revient")
            let turn = run([P.chord: 1, P.voicing: 0], [Chord.packed(1, 1), Chord.packed(1, -1)]); check(has(turn, 1, [60, 64], [48, 52]) && turn[10_000...] != run([P.chord: 1], [Chord.packed(1, -1), Chord.packed(1, -1)])[10_000...], "l'étalement aussi est propre au pas")
            check(run([P.chord: 1], [0, 0, 0, 0]) == run([P.chord: 1], [Chord.packed(1, -1), Chord.packed(1, 0), Chord.packed(1, -1), Chord.packed(1, 0)]), "le même accord, par la piste ou par le pas : au bit près")
            tr_boot(); _ = tr_chord_scale(Int32(minor.pitches), 9); set(0, [P.engine: 10, P.hold: 1, P.harm: 0.5, P.timbre: 0, P.morph: 0.5, P.level: 0.6]); _ = tr_hand(0, Int32(Chord.packed(1, -1)), 0); _ = render(0.05); _ = tr_note(0, 57, 110); let hand = render(0.8).0; check(hand == three && withUnsafeBytes(of: tr_state().form) { $0.bindMemory(to: Int32.self)[0] } == Int32(Chord.packed(1, -1)), "les doigts jouent l'accord du pas choisi, et l'écran le sait")
            tr_boot(); set(0, [P.engine: 21]); var drumStep = Step(on: true, note: 36); _ = tr_set_step(0, 0, 0, drumStep.c); _ = tr_play(true); let k2 = render(0.5).0; tr_boot(); set(0, [P.engine: 21]); drumStep.chord = 2; _ = tr_set_step(0, 0, 0, drumStep.c); _ = tr_play(true); check(render(0.5).0 == k2, "un kick n'en fait rien")
            let egg = run([:], [Chord.packed(2, 4), Chord.packed(10, 2), 0, 66], 3, arp: true); check(egg.allSatisfy(\.isFinite) && peak(egg[...]) < 0.96, "avec l'arpégiateur")
            // l'égrené par pas
            func rolled(_ base: [Int: Float], _ own: [(Int, Int)], tied: Bool = false) -> [Float] {
                tr_boot(); _ = tr_chord_scale(Int32(minor.pitches), 9); set(0, [P.engine: 10, P.hold: 1, P.harm: 0.5, P.timbre: 0, P.morph: 0.5, P.level: 0.6].merging(base) { $1 })
                for (i, c) in own.enumerated() { var s = Step(on: true, note: 57); s.len = 20; (s.chord, s.spread) = Chord.unpacked(c.0); s.strum = c.1; _ = tr_set_step(0, 0, Int32(i * 8), s.c) }
                _ = tr_set_length(0, 0, 64); _ = render(0.05); _ = tr_play(true); return render(Double(own.count) * 2 * beat).0
            }
            func late(_ v: [Float], _ i: Int) -> Bool { let a = Double(i) * 2 * beat; return tone(v, 64, a + 0.03, a + 0.13) < 0.2 * tone(v, 57, a + 0.03, a + 0.13) && tone(v, 64, a + 0.2, a + 0.31) > 0.4 * tone(v, 57, a + 0.2, a + 0.31) }
            func flat(_ v: [Float], _ i: Int) -> Bool { let a = Double(i) * 2 * beat; return tone(v, 64, a + 0.03, a + 0.13) > 0.4 * tone(v, 57, a + 0.03, a + 0.13) }
            let tri = Chord.packed(1, 0), mixed = rolled([P.chord: 1], [(0, -1), (0, 100), (0, -1), (tri, 100)])
            check(flat(mixed, 0) && late(mixed, 1) && flat(mixed, 2) && late(mixed, 3), "piste plaquée : deux pas égrenés, et eux seuls")
            let other = rolled([P.chord: 1, P.strum: 1], [(0, -1), (0, 0), (0, -1)]); check(late(other, 0) && flat(other, 1) && late(other, 2), "piste égrenée : un pas plaqué, puis l'égrené revient")
            check(rolled([P.chord: 1, P.strum: 0.4], [(0, -1), (0, -1)]) == rolled([P.chord: 1], [(0, 40), (tri, 40)]), "le même égrené, par la piste ou par le pas : au bit près")
            check(rolled([P.chord: 0], [(0, 100), (0, -1)]) == rolled([P.chord: 0], [(0, -1), (0, -1)]), "une note seule n'en fait rien")
            tr_boot(); _ = tr_chord_scale(Int32(minor.pitches), 9); set(0, [P.engine: 10, P.hold: 1, P.harm: 0.5, P.timbre: 0, P.morph: 0.5, P.level: 0.6, P.chord: 1]); _ = tr_hand(0, 0, 101); _ = render(0.05); _ = tr_note(0, 57, 110); check(late(render(0.5).0, 0), "les doigts prennent l'égrené du pas choisi")
            check((-1...100).allSatisfy { n in var s = Step(on: true, note: 57); s.chord = 10; s.spread = 4; s.strum = n; return Step(s.c) == s }, "tous les égrenés passent au moteur et en reviennent, avec l'accord le plus lointain")
            do { var q = Project(); q.patterns[2].lanes[4].steps[3] = Step(on: true, note: 57); q.patterns[2].lanes[4].steps[3].strum = 0; q.patterns[2].lanes[4].steps[6].strum = 63; q.patterns[2].lanes[4].steps[6].chord = 2
                let filed = try! q.encoded(); check((try? Project(data: filed)) == q && String(decoding: filed, as: UTF8.self).contains("\"version\" : 6"), "l'égrené est gardé dans le fichier, avec ou sans accord") }
            check((-1..<Chord.kinds.count).allSatisfy { k in (-1..<Chord.voicings.count).allSatisfy { v in let u = Chord.unpacked(Chord.packed(k, v)); return u.0 == k && (k < 0 || u.1 == v) } } && Chord.unpacked(200) == (-1, -1), "toutes les formes passent au moteur et en reviennent")
            var q = Project(); q.patterns[2].lanes[4].steps[3] = Step(on: true, note: 57); q.patterns[2].lanes[4].steps[3].chord = 6; q.patterns[2].lanes[4].steps[3].spread = 2; q.patterns[2].lanes[4].steps[7].chord = 0
            let filed = try! q.encoded(); check((try? Project(data: filed)) == q && String(decoding: filed, as: UTF8.self).contains("\"version\" : 5") && String(decoding: try! Project().encoded(), as: UTF8.self).contains("\"version\" : 1"), "gardés dans le fichier, et un projet sans eux s'écrit comme avant")
            var p = Project(); p.sounds[3][P.chord] = 9; p.sounds[3][P.voicing] = 4; p.sounds[3][P.strum] = 0.25; check((try? Project(data: p.encoded())) == p, "gardés dans le fichier")
        }
        print("— les mouvements")
        do {
            /// Une note tenue d'un bout à l'autre d'une mesure qui tourne, à 120 BPM : une mesure dure deux secondes.
            func play(_ bars: Int, _ prepare: () -> Void) -> [Float] {
                tr_boot(); set(0, [P.engine: 8, P.hold: 1, P.timbre: 0.5, P.morph: 0.9, P.level: 0.5, P.filter: 0, P.pan: 0])
                _ = tr_set_step(0, 0, 0, tr_step(on: 1, note: 76, vel: 110, prob: 100, ratchet: 1, slide: 0, len: 140, spare: 0, lock: (-1, -1, -1, -1), chord: 0, strum: 0))
                prepare(); _ = render(0.1); _ = tr_play(true); return render(Double(bars) * 2).0
            }
            func line(_ p: Int, _ n: Int, _ f: (Int) -> Float) { _ = tr_motion_length(0, 0, Int32(p), Int32(n)); for i in 0..<n { _ = tr_motion(0, 0, Int32(p), Int32(i), f(i)) } }
            func loud(_ v: [Float], _ a: Double, _ b: Double) -> Float { rms(v[Int(a * 96_000)..<Int(b * 96_000)]) }
            check((0..<Int(TR_PARAMS)).allSatisfy { tr_motion(0, 0, Int32($0), 0, Motion.none) == P.moves.contains($0) }, "vingt réglages peuvent bouger, les mêmes pour l'écran et le moteur")
            let flat = play(4) {}
            check(play(4) { line(P.filter, 64) { _ in 0.5 }; line(P.filter, 64) { _ in Motion.none } } == flat, "un mouvement effacé ne laisse rien : le son est le même au bit près")
            let up = play(4) { line(P.level, 64) { Float($0) / 63 } }
            check(loud(up, 0.1, 0.5) < 0.3 * loud(up, 1.5, 2) && loud(up, 1.5, 2) < 0.7 * loud(up, 3.4, 3.9), "quatre mesures de montée sur un motif d'une mesure")
            let short = play(3) { line(P.filter, 16) { $0 < 8 ? -0.8 : 0 } }
            check((0..<3).allSatisfy { loud(short, Double($0) + 0.1, Double($0) + 0.4) < 0.7 * loud(short, Double($0) + 0.6, Double($0) + 0.9) }, "une mesure de mouvement : elle revient à chaque tour")
            let hole = play(2) { line(P.filter, 32) { $0 < 16 ? -0.8 : Motion.none } }
            check(abs(loud(hole, 1.2, 1.8) / loud(flat, 1.2, 1.8) - 1) < 0.05 && loud(hole, 0.2, 0.8) < 0.7 * loud(flat, 0.2, 0.8), "sans point, le bouton garde la main")
            let held = play(2) { line(P.filter, 32) { _ in -0.8 }; _ = tr_touch(0, Int32(P.filter), true) }; check(abs(loud(held, 0.2, 1.8) / loud(flat, 0.2, 1.8) - 1) < 0.05, "un bouton tenu passe avant son mouvement")
            _ = tr_touch(0, Int32(P.filter), false); let freed = render(1).0; check(loud(freed, 0.1, 0.5) < 0.7 * loud(flat, 0.2, 0.8), "lâché, le mouvement reprend")
            let wild = play(4) { for (n, p) in P.moves.enumerated() where p != P.level { let k = P.all[p]; line(p, 64) { ($0 * 7 + n) % 5 < 2 ? k.low : k.high } } }; check(wild.allSatisfy(\.isFinite) && peak(wild[...]) <= 0.96, "dix-neuf réglages secoués d'un bout à l'autre : rien ne s'emballe")
            // la ligne dessinée est celle qu'on entend
            var m = Motion(length: 16); m.points[0] = 0; m.points[1] = 1; check(m.at(0.5, 0.2) == 0.5 && abs(m.at(1.5, 0.2) - 0.6) < 1e-5 && m.at(8, 0.2) == 0.2 && abs(m.at(15.5, 0.2) - 0.1) < 1e-5 && m.at(16.5, 0.2) == 0.5, "une droite d'un point au suivant, et le retour au bouton")
            // le fichier
            var p = Project(); p.patterns[3].lanes[2].motion = [P.filter: { var x = Motion(length: 32); x.points[5] = -0.25; x.points[31] = 1; return x }(), P.lfo2Amt: { var x = Motion(); x.points[0] = 0.5; return x }()]
            check((try? Project(data: p.encoded())) == p, "gardés dans le fichier"); check(!String(data: (try? Factory.project.encoded()) ?? Data(), encoding: .utf8)!.contains("mouvements"), "un projet sans mouvement s'écrit comme avant")
            p = Project(); p.patterns[0].lanes[0].steps[0] = Step(on: true); p.patterns[0].lanes[0].steps[0].len = 238; check((try? Project(data: p.encoded())) == p, "une note de trente pas garde sa durée")
        }
        print("— MACRO")
        do {
            func play(_ bars: Int, _ x: Float = 0, drum: Bool = false, _ prepare: () -> Void = {}) -> [Float] {
                tr_boot(); set(0, drum ? [P.engine: 21, P.level: 0.5] : [P.engine: 8, P.hold: 1, P.timbre: 0.5, P.morph: 0.9, P.level: 0.5, P.filter: 0, P.pan: 0])
                _ = tr_set_step(0, 0, 0, tr_step(on: 1, note: drum ? 36 : 76, vel: 110, prob: 100, ratchet: 1, slide: 0, len: 140, spare: 0, lock: (-1, -1, -1, -1), chord: 0, strum: 0))
                prepare(); _ = tr_set_global(Int32(G.macro), x); _ = render(0.1); _ = tr_play(true); return render(Double(bars) * 2).0
            }
            func aim(_ t: Int, _ p: Int, _ v: Float) { _ = tr_macro_aim(Int32(t), Int32(p), v) }
            func path(_ n: Int, _ f: (Int) -> Float) { _ = tr_macro_length(0, Int32(n)); for i in 0..<n { _ = tr_macro_ride(0, Int32(i), f(i)) } }
            func gap(_ a: [Float], _ b: [Float]) -> Float { rms(zip(a, b).map { $0 - $1 }[...]) / max(1e-6, rms(b[...])) }
            func loud(_ v: [Float], _ a: Double, _ b: Double) -> Float { rms(v[Int(a * 96_000)..<Int(b * 96_000)]) }
            check((0...trackCount).allSatisfy { t in (0..<Int(TR_PARAMS)).allSatisfy { tr_macro_aim(Int32(t), Int32($0), Motion.none) == Aim(t: t, p: $0).possible } }, "l'écran et le moteur visent les mêmes boutons")
            let flat = play(2)
            check(play(2) { aim(0, P.filter, -0.8); aim(0, P.crush, 1); aim(Aim.general, G.satur, 1) } == flat, "à zéro, MACRO ne change rien, au bit près"); check(play(2, 1) == flat, "sans bouton visé non plus")
            check(play(2, 1) { aim(0, P.filter, -0.8); aim(0, P.filter, Motion.none) } == flat, "un bouton qu'on ne vise plus reste où il est")
            let low = play(2) { _ = tr_set(0, Int32(P.filter), -0.8); _ = tr_set(0, Int32(P.drive), 0.6) }, there = play(2, 1) { aim(0, P.filter, -0.8); aim(0, P.drive, 0.6) }
            check(gap(there, low) < 0.01, "au bout, chaque bouton est à son arrivée (\(gap(there, low)))")
            let mid = play(2) { _ = tr_set(0, Int32(P.filter), -0.4) }; check(gap(play(2, 0.5) { aim(0, P.filter, -0.8) }, mid) < 0.01, "à mi-course, à mi-chemin")
            let warm = play(2) { _ = tr_set_global(Int32(G.satur), 0.8) }; check(gap(play(2, 1) { aim(Aim.general, G.satur, 0.8) }, warm) < 0.01, "les boutons généraux aussi")
            let rise = play(4) { aim(0, P.level, 0); path(64) { Float($0) / 63 } }; check(loud(rise, 3.4, 3.9) < 0.3 * loud(rise, 0.1, 0.6), "le tracé du motif le tourne tout seul")
            let freed = play(4) { aim(0, P.level, 0); path(64) { Float($0) / 63 }; _ = tr_macro_touch(true) }; check(freed.count > 0 && gap(freed, play(4)) < 1e-6, "une main sur MACRO passe avant son tracé")
            let twice = play(4) { aim(0, P.level, 0); _ = tr_motion_length(0, 0, Int32(P.level), 16); for i in 0..<16 { _ = tr_motion(0, 0, Int32(P.level), Int32(i), 0.5) } }; check(loud(twice, 0.2, 3) > 0.1 * loud(flat, 0.2, 1.8), "un mouvement garde la main quand MACRO est à zéro")
            func jumps(_ v: [Float]) -> Float { zip(v.dropFirst(), v).map { abs($0 - $1) }.max() ?? 0 }
            _ = play(1) { aim(0, P.level, 0.1); aim(0, P.filter, -0.3) }; let a = render(0.3).0; _ = tr_set_global(Int32(G.macro), 1); let b = render(0.3).0; check(jumps(b) < 1.5 * max(jumps(a), 0.001), "tourné d'un coup, il ne claque pas (\(jumps(a)) → \(jumps(b)))")
            let wild = play(4) { for t in 0..<trackCount { for p in P.moves { aim(t, p, P.all[p].high) } }; for g in Aim.globals { aim(Aim.general, g, 1) }; path(64) { $0 % 3 == 0 ? 1 : 0 } }; check(wild.allSatisfy(\.isFinite) && peak(wild[...]) <= 0.96, "tout visé à fond et secoué : rien ne s'emballe")
            // les macros prêtes
            for r in Recipe.all {
                let p = Factory.project, a = r.aims(p); check(!a.isEmpty && a.allSatisfy { k, v in k.possible && k.knob.clamp(v) == v && v != k.read(p) }, "\(r.name) : \(a.count) boutons sur le projet de départ")
                var off = Project(); off.sounds = p.sounds; if r.aims(off).isEmpty { check(false, "\(r.name) ne vise rien dans un projet vide") }
            }
            check(Recipe.roles(Factory.project) == [.kick, .snare, .perc, .tune, .bass, .tune, .tune, .tune], "elles reconnaissent le kick, la caisse, la basse et le reste")
            // le fichier
            var p = Factory.project; p.macro = Macro(name: "MONTÉE *", aims: [Aim(t: 4, p: P.filter): -0.5, Aim(t: 0, p: P.level): 0, Aim(t: Aim.general, p: G.room): 1], spring: true); p.global[G.macro] = 0.25
            p.patterns[2].ride = { var x = Motion(length: 32); x.points[3] = 0.5; x.points[31] = 1; return x }(); p.patterns[9].ride = { var x = Motion(); x.points[0] = 1; return x }()
            check((try? Project(data: p.encoded())) == p, "gardée dans le fichier, avec ses tracés, même sur un motif vide"); check(!p.patterns[9].isFree && p.patterns[10].isFree, "un motif qui n'a qu'un tracé n'est pas libre")
            check(!String(data: (try? Factory.project.encoded()) ?? Data(), encoding: .utf8)!.contains("vise"), "un projet sans macro s'écrit comme avant")
            let odd = String(data: (try? p.encoded()) ?? Data(), encoding: .utf8)!.replacingOccurrences(of: "\"reglage\" : \"filtre\"", with: "\"reglage\" : \"tempo-du-futur\""); check((try? Project(data: Data(odd.utf8)))?.macro.aims.count == 2, "un bouton inconnu est ignoré, les autres restent")
        }
        print("— la casse")
        do {
            // à 120 BPM, un pas dure 6000 échantillons, un temps 24 000
            func play(_ bars: Int, _ sound: [Int: Float] = [:], at: [Int32] = [0], len: UInt8 = 4, _ prepare: () -> Void = {}) -> [Float] {
                tr_boot(); set(0, [P.engine: 8, P.timbre: 0.5, P.morph: 0.5, P.decay: 0.2, P.level: 0.4, P.filter: 0, P.pan: 0]); set(0, sound)
                for i in at { _ = tr_set_step(0, 0, i, tr_step(on: 1, note: 60, vel: 110, prob: 100, ratchet: 1, slide: 0, len: len, spare: 0, lock: (-1, -1, -1, -1), chord: 0, strum: 0)) }
                prepare(); _ = render(0.1); _ = tr_play(true); _ = render(60.0 / 48_000); return render(Double(bars) * 2).0
            }
            func step(_ v: [Float], _ i: Int) -> Float { rms(v[(i * 6000)..<(i * 6000 + 6000)]) }
            func jump(_ v: [Float]) -> Float { zip(v, v.dropFirst()).map { abs($0 - $1) }.max()! }
            let dry = play(1)
            check(play(1) { set(0, [P.crush: 0.7, P.stutter: 4]); set(0, [P.crush: 0, P.stutter: 0]) } == dry, "à zéro, le son est le même au bit près")
            let one = play(1, [P.stutter: 2]); check((1..<4).allSatisfy { abs(step(one, $0) / step(one, 0) - 1) < 0.1 } && step(dry, 2) < 0.2 * step(dry, 0), "BÉGAYER 1/16 : le coup revient à chaque pas du temps")
            check(step(one, 5) < 0.05 * step(one, 0) && one[0..<5900] == dry[0..<5900], "l'attaque est intacte, et le temps suivant reprend un morceau neuf")
            for (k, n) in [(3, 4000), (4, 3000), (5, 2000), (6, 1500), (7, 750)] {
                let v = play(1, [P.stutter: Float(k), P.hold: 1, P.decay: 0.8], len: 32), d = rms(zip(v[n..<(20_000 - n)], v[(2 * n)..<20_000]).map { $0 - $1 }[...]) / rms(v[n..<20_000]); check(d < 0.02, "\(Say.stutters[k]) : le même morceau toutes les \(n * 1000 / 48_000) ms \(String(format: "(écart %.3f)", d))")
            }
            let late = play(1, [P.stutter: 4], at: [2]); check(step(late, 0) < 1e-4 && step(late, 2) > 0.01, "une note après le temps s'entend aussi")
            let end = play(1, at: [0, 4, 8, 12]) { for (i, k) in [(12, 2), (13, 4), (14, 6), (15, 7)] as [(Int32, Float)] { _ = tr_motion(0, 0, Int32(P.stutter), i, k) } }, plain = play(1, at: [0, 4, 8, 12])
            check(end[0..<71_900] == plain[0..<71_900] && end[72_000..<78_000 - 60] != end[78_000..<84_000 - 60] && step(end, 15) > 0.5 * step(end, 12), "un mouvement le lance sur un seul temps, de plus en plus serré, sans toucher au reste")
            let sine: [Int: Float] = [P.engine: 10, P.hold: 1, P.harm: 0, P.timbre: 0, P.morph: 0.5, P.decay: 0.9], calm = play(1, sine, len: 120)
            for k in 1..<8 { let v = play(1, sine.merging([P.stutter: Float(k)]) { $1 }, len: 120); check(jump(Array(v[5000...])) < 2.5 * jump(Array(calm[5000...])), "\(Say.stutters[k]) ne claque pas \(String(format: "(%.4f contre %.4f)", jump(Array(v[5000...])), jump(Array(calm[5000...]))))") }
            for k in 1..<8 { let v = play(1, [P.stutter: Float(k)], at: [0, 3, 6, 8, 11, 14]); check(peak(v[...]) < 1.3 * peak(play(1, at: [0, 3, 6, 8, 11, 14])[...]), "\(Say.stutters[k]) ne monte pas le niveau") }
            _ = play(1, [P.stutter: 7, P.hold: 1, P.decay: 0.3], len: 120); _ = tr_play(false); _ = render(3); check(rms(render(1).0[...]) < 1e-3, "STOP : il se tait")
            tr_boot(); set(0, [P.engine: 8, P.decay: 0.2, P.stutter: 2]); _ = render(0.33); _ = tr_note(0, 60, 110); let free = render(0.5).0; _ = tr_note(0, 60, 0); check(rms(free[18_100..<23_900]) > 0.7 * rms(free[100..<5900]), "à l'arrêt, le clavier bégaie aussi, depuis la note jouée")
            _ = tr_set_global(Int32(G.tempo), 30); _ = tr_play(true); _ = render(5); _ = tr_set_global(Int32(G.tempo), 300); let fast = render(3).0; check(fast.allSatisfy(\.isFinite) && peak(fast[...]) <= 0.96, "de 30 à 300 BPM, rien ne s'emballe")
            // BROYER
            func values(_ v: [Float]) -> Int { Set(v).count }
            let sharp = play(1, sine.merging([P.crush: 1]) { $1 }, len: 120), soft = play(1, sine.merging([P.crush: 0.25]) { $1 }, len: 120)
            func still(_ v: [Float]) -> Float { Float(zip(v[24_000..<72_000], v[24_001..<72_001]).filter { $0 == $1 }.count) / 48_000 }
            func drift(_ v: [Float]) -> Float { let a = Array(v[24_000..<72_000]), b = Array(calm[24_000..<72_000]); return rms(zip(a, b).map { $0 - $1 }[...]) / rms(b[...]) }
            check(drift(soft) > 0.02 && drift(soft) < 0.25 && drift(sharp) > 0.3, String(format: "BROYER : du grain au quart de course, la bouillie au bout (%.2f, %.2f)", drift(soft), drift(sharp)))
            var mute: [String] = []
            for e in 0..<24 { for c in [0.3, 0.6, 1] as [Float] { /* plusieurs fois : les cordes sont pincées au hasard */ let v = (0..<(EngineInfo.all[e].short == "CORDE" ? 30 : 5)).flatMap { _ in play(1, [P.engine: Float(e), P.decay: 0.6, P.crush: c], len: 16) }, w = (0..<(EngineInfo.all[e].short == "CORDE" ? 30 : 5)).flatMap { _ in play(1, [P.engine: Float(e), P.decay: 0.6], len: 16) }, g = 20 * log10(rms(v[...]) / rms(w[...])); if !(abs(g) < 5) || !v.allSatisfy(\.isFinite) { mute.append(String(format: "%@ à %.1f : %+.1f dB", EngineInfo.all[e].short, c, g)) } } }
            check(mute.isEmpty, "24 oscillateurs broyés : ni muets ni plus forts " + mute.joined(separator: ", "))
            _ = play(1, [P.crush: 1]); _ = tr_play(false); _ = render(3); check(rms(render(0.5).0[...]) < 1e-4, "broyé, le silence reste du silence")
            var p = Project(); p.sounds[2][P.crush] = 0.4; p.sounds[2][P.stutter] = 5; p.sounds[2][P.lfoDest] = 8; check((try? Project(data: p.encoded())) == p, "gardés dans le fichier")
        }
        print("— les passages")
        do {
            let c = 2 * Int(TR_STEMS), bar = 96_000
            /// Deux parties de deux mesures à 120 BPM : kick à la noire, caisse sur 2 et 4, charleston à la croche, nappe tenue. Rend les pistes séparées, et la sortie.
            func play(_ x: Int, mutes: Int32 = 0, last: Int = 0, parts: Int = 2, more: Double = 1) -> (stems: [Float], out: [Float], hits: [Int]) {
                tr_boot(); set(0, [P.engine: 21]); set(1, [P.engine: 22]); set(2, [P.engine: 23]); set(3, [P.engine: 8, P.hold: 1]); set(4, [P.engine: 8, P.delay: 0.0])
                for i in [0, 4, 8, 12] as [Int32] { step(0, i) }; step(1, 4); step(1, 12); for i in 0..<8 as Range<Int32> { step(2, i * 2) }
                _ = tr_set_step(0, 3, 0, tr_step(on: 1, note: 48, vel: 110, prob: 100, ratchet: 1, slide: 0, len: 128, spare: 0, lock: (-1, -1, -1, -1), chord: 0, strum: 0))
                _ = tr_song_part(0, 0, 2, mutes, Int32(x)); if parts > 1 { _ = tr_song_part(1, 0, 2, 0, Int32(last)) }; _ = tr_song(Int32(parts), true, false); _ = render(0.1)
                _ = tr_take(0, false, true); _ = tr_play(true); var st: [Float] = [], out: [Float] = [], h: [Int] = [hit(0), hit(1), hit(2)].map { Int($0) }; let h0 = h
                for _ in 0..<Int((Double(parts) * 4 + more) * 10) { let (l, _) = render(0.1); out += l; st += apart() }
                h = (0..<3).map { Int(hit($0)) - h0[$0] }
                return (st, out, h)
            }
            func level(_ s: [Float], _ t: Int, _ a: Double, _ b: Double) -> Float {     // en mesures
                let i = Int(a * Double(bar)), j = min(Int(b * Double(bar)), s.count / c); guard j > i else { return -1 }
                return (stride(from: i, to: j, by: 1).reduce(Float(0)) { $0 + s[$1 * c + 2 * t] * s[$1 * c + 2 * t] } / Float(j - i)).squareRoot()
            }
            /// L'éclat : la part des aigus, par différence d'un échantillon à l'autre.
            func bright(_ s: [Float], _ t: Int, _ a: Double, _ b: Double) -> Float {
                let i = Int(a * Double(bar)) + 1, j = min(Int(b * Double(bar)), s.count / c); var d: Float = 0, e: Float = 1e-9
                for k in i..<j { let x = s[k * c + 2 * t], y = s[(k - 1) * c + 2 * t]; d += (x - y) * (x - y); e += x * x }
                return (d / e).squareRoot()
            }
            check(Passage.all.count == Int(TR_EXITS) && Set(Passage.all.map(\.key)).count == Int(TR_EXITS), "dix fins de partie, dans l'ordre du moteur")
            let dry = play(0); check(dry.hits == [16, 8, 32] && dry.stems.count / c == 4 * bar, "SEC : rien ne change (\(dry.hits))")
            func same(_ s: [Float], _ a: Int, _ b: Int) -> Bool { s.count >= b * bar * c && (a * bar..<b * bar - 100).allSatisfy { k in [0, 3].allSatisfy { s[k * c + 2 * $0] == dry.stems[k * c + 2 * $0] } } }      // caisse et charleston ont leur propre hasard
            for x in [1, 2, 3, 6, 7, 8, 9] { let r = play(x); check(same(r.stems, 0, 1) && r.stems.count == dry.stems.count, "\(Passage.all[x].name) : la première mesure est intacte, et la durée aussi") }
            for x in [4, 5] { let r = play(x); check(r.stems.count == dry.stems.count && level(r.stems, 0, 2, 2.2) > 0.9 * level(dry.stems, 0, 2, 2.2), "\(Passage.all[x].name) : la suite arrive entière") }
            let fill = play(1); check(fill.hits[0] == 16 && fill.hits[1] + fill.hits[2] > 43, "FILL : les percussions remplissent (\(fill.hits))")
            let roll = play(2); check(roll.hits[0] == 16 && roll.hits[1] == 8 - 2 + 4 + 4 + 8, "ROULEMENT : croches, doubles, triples (\(roll.hits[1]) coups de caisse)")
            check(level(roll.stems, 1, 1.75, 2) > 2 * level(roll.stems, 1, 1, 1.25), "il monte")
            let hushed = play(2, mutes: 2); check(level(hushed.stems, 1, 0, 1) < 1e-4 && level(hushed.stems, 1, 1.5, 2) > 0.005, "même si la partie fait taire la caisse")
            let cut = play(3); check(level(cut.stems, 0, 1.02, 2) < 1e-3 && level(cut.stems, 0, 2, 3) > 0.01 && level(cut.stems, 2, 1, 2) > 0.5 * level(dry.stems, 2, 1, 2), "SANS KICK : la dernière mesure sans lui, et il revient")
            let open = play(4); check(bright(open.stems, 3, 0.25, 0.5) < 0.75 * bright(dry.stems, 3, 0.25, 0.5) && bright(open.stems, 3, 1.75, 2) > 0.95 * bright(dry.stems, 3, 1.75, 2), "FILTRE ↗ : sombre, puis clair")
            let close = play(5); check(level(close.stems, 2, 1.5, 2) < 0.1 * level(close.stems, 2, 0, 0.2) && level(close.stems, 2, 2.1, 3) > 0.8 * level(dry.stems, 2, 2.1, 3), "FILTRE ↘ : clair puis sombre, et la suite éclate")
            let echo = play(6); check(level(dry.stems, 8, 2, 2.5) < 1e-4 && level(echo.stems, 8, 2, 2.5) > 0.003, String(format: "ÉCHO : il déborde sur la suite (%.4f)", level(echo.stems, 8, 2, 2.5)))
            let stut = play(7); check(!same(stut.stems, 1, 2) && level(stut.stems, 0, 1.3, 1.9) > 0.005, "ROULE : la dernière mesure bégaie")
            let tape = play(8); check(level(tape.stems, 3, 1.98, 2) < 0.15 * level(dry.stems, 3, 1.98, 2) && level(tape.stems, 3, 2.1, 3) > 0.8 * level(dry.stems, 3, 2.1, 3), "BANDE : elle s'arrête, et repart")
            let gap = play(9); check((0..<4).allSatisfy { level(gap.stems, $0, 1.85, 1.99) < 1e-3 } && level(gap.stems, 0, 2, 2.2) > 0.01, "SILENCE : un temps de vide, puis tout revient")
            for x in 1..<10 { let r = play(x, last: x, more: 6); check(!tr_state().playing && r.out.allSatisfy(\.isFinite) && peak(r.out[...]) <= 0.96 && rms(r.out[(r.out.count - 20_000)...]) < 0.003, "\(Passage.all[x].name) à la fin du morceau : il s'arrête, puis le calme (\(String(format: "%.5f", rms(r.out[(r.out.count - 20_000)...]))))") }
            _ = play(8, last: 8, more: 0.5); let m0 = { () -> Float in _ = tr_note(3, 60, 110); let (l, _) = render(0.5); _ = tr_note(3, 60, 0); return rms(l[...]) }(); check(m0 > 0.01, "bande arrêtée à la fin : une note au clavier la relâche")
            _ = play(8, more: -4.2); check(tr_state().passage == 8, "l'écran sait qu'un passage joue"); _ = tr_play(false); _ = render(0.3); check(tr_state().passage == 0, "STOP au milieu : il s'arrête avec")
            _ = play(1, more: -4.5); _ = tr_hold(0, true); _ = render(0.1); _ = tr_hold(0, false); _ = render(0.1); check(tr_state().passage == 1, "une touche FILL relâchée pendant le passage ne le coupe pas")
            _ = play(5, more: -5.5); _ = tr_song_go(1); _ = render(0.1); check(tr_state().passage == 0, "aller ailleurs pendant un passage l'abandonne")
            // le fichier
            var p = Project(); p.song.parts = (0..<10).map { SongPart(pattern: $0, turns: 2, mutes: [], leave: $0) }; check((try? Project(data: p.encoded())) == p, "gardés dans le fichier, par leur nom")
            p.song.parts = [SongPart(pattern: 0, turns: 2)]; check(!String(data: (try? p.encoded()) ?? Data(), encoding: .utf8)!.contains("passage"), "un morceau sans passage s'écrit comme avant")
        }
        // toutes ensemble, sur le projet de départ : les pistes séparées suivent, et rien ne s'emballe
        do {
            tr_boot(); var p = Factory.project; p.global[G.satur] = 0; for t in 0..<8 { p.sounds[t][P.level] *= 0.5 }
            let st = Store(); st.replace(p); for _ in 0..<50 { st.push(); _ = render(0.00025) }
            _ = tr_take(4, true, true); _ = tr_play(true); var mix: [Float] = [], parts: [Float] = []
            for k in 0..<100 { if k % 7 == 3 { _ = tr_hold(Int32(k / 7 % 5), true) }; if k % 7 == 2 { _ = tr_hold(Int32((k / 7 + 3) % 5), false) }; _ = render(0.1); mix += took(); parts += apart() }
            let c = 2 * Int(TR_STEMS), n = mix.count / 2; var off: Float = 0
            if parts.count == n * c { for i in 0..<n { for s in 0..<2 { var sum: Float = 0; for k in 0..<(c / 2) { sum += parts[i * c + 2 * k + s] }; off = max(off, abs(sum - mix[2 * i + s])) } } } else { off = 9 }
            check(n > 0 && mix.allSatisfy(\.isFinite) && off < 1e-4, String(format: "toutes les touches dans une prise : les pistes séparées suivent (écart %.6f, crête %.2f)", off, mix.map(abs).max() ?? 0))
        }
    }

    private static func files() {
        print("— les fichiers")
        let p = Factory.project
        guard let d = try? p.encoded(), let q = try? Project(data: d) else { return check(false, "écriture et relecture") }
        check(p == q, "projet écrit puis relu à l'identique (\(d.count / 1024) Ko)")
        check((try? Project(data: Data("bonjour".utf8))) == nil && (try? Project(data: Data("{}".utf8))) == nil, "un fichier étranger est refusé")
        let wild = #"{"format":"tresse","version":1,"nom":"x","general":{"tempo":9999},"pistes":[{"moteur":77}],"motifs":[{"motif":1,"pistes":[{"piste":1,"longueur":900,"pas":[{"pas":1,"note":400},{"pas":99,"note":1}]}]},{"motif":40,"pistes":[]}]}"#
        let w = try? Project(data: Data(wild.utf8))
        check(w?.global[G.tempo] == 240 && w?.sounds[0][P.engine] == 24 && w?.patterns[0].lanes[0].length == 64 && w?.patterns[0].lanes[0].steps[0].note == 127, "des valeurs folles sont ramenées dans les bornes")
        let s = Store(); s.replace(p)
        s.change("a") { $0.sounds[0][0] = 0.9 }; s.change("b") { $0.patterns[0].lanes[0].steps[1].on = true }
        s.undo.undo(); s.undo.undo(); check(s.project == p, "annuler deux fois rend le projet de départ")
        s.undo.redo(); check(s.project.sounds[0][0] == 0.9, "rétablir")
        s.undo.removeAllActions()
    }

    /// Quelques prises dans le dossier d'essai, pour l'image de l'étagère.
    static func someTakes() {
        guard ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] != nil else { return print("à lancer avec TRESSE_SUPPORT") }
        try? FileManager.default.createDirectory(at: Recorder.folder, withIntermediateDirectories: true)
        for (i, bars) in [4, 8, 2, 4, 1].enumerated() {
            let s = Motifs.families[0].motifs[[0, 8, 11, 18, 22][i]]
            tr_boot(); let store = Store(), m = Machine(store: store); _ = render(0.05); m.tick(); m.toggleMotifs(); m.loadMotif(s); m.tick()
            _ = tr_take(Int32(bars), true, i % 2 == 0); _ = tr_play(true)
            guard let f = try? WavFile(Recorder.free("\(s.name.capitalized) - \(bars) mes \(Int(s.tempo)) BPM", in: Recorder.folder)) else { continue }
            var b = [Float](repeating: 0, count: 8192), c = [Float](repeating: 0, count: 2 * Int(TR_STEMS) * 512), parts: [Float] = []
            repeat { _ = render(0.1); while case let k = Int(tr_record_read(&b, 4096)), k > 0 { b.withUnsafeBufferPointer { try? f.write(UnsafeBufferPointer(rebasing: $0[0..<(2 * k)])) } }
                while case let k = Int(tr_stems_read(&c, 512)), k > 0 { parts += c[0..<(k * 2 * Int(TR_STEMS))] } } while tr_take_state().phase != 0
            try? f.close(beats: bars * 4)
            guard !parts.isEmpty else { continue }
            let d = Recorder.stems(of: f.url), w = 2 * Int(TR_STEMS); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            for k in 0..<Int(TR_STEMS) {
                let one = stride(from: 2 * k, to: parts.count, by: w).flatMap { [parts[$0], parts[$0 + 1]] }
                guard one.contains(where: { abs($0) > 1e-5 }), let g = try? WavFile(d.appendingPathComponent("\(k + 1) PISTE.wav"), float: true) else { continue }
                one.withUnsafeBufferPointer { try? g.write($0) }; try? g.close(beats: bars * 4)
            }
        }
    }

    static func demo(to path: String? = nil) {
        print("— le projet de départ")
        var all: ([Float], [Float]) = ([], [])
        for q in 0..<4 {
            tr_boot(); let s = Store(); s.replace(Factory.project)
            _ = render(0.2)
            _ = tr_pattern(Int32(q), Int32(q)); _ = tr_play(true)
            var pk = [Float](repeating: 0, count: 10); tr_peaks(&pk)
            let bars = 4.0 * 240 / 116, t = CACurrentMediaTime(), v = render(bars), took = CACurrentMediaTime() - t
            tr_peaks(&pk)
            all.0 += v.0; all.1 += v.1
            check(v.0.allSatisfy(\.isFinite) && pk[8] <= 0.6101 * 1.001 && pk[8] > 0.2, String(format: "motif %d : crête %.2f, niveau %.1f dB, %.0f× le temps réel", q + 1, pk[8], 20 * log10(rms(v.0[...])), bars / took))
            print("   pistes : " + pk[0..<8].map { String(format: "%.2f", $0) }.joined(separator: "  "))
        }
        if let p = path {
            try? FileManager.default.removeItem(atPath: p)
            if let f = try? WavFile(URL(fileURLWithPath: p)) {
                let inter = zip(all.0, all.1).flatMap { [$0, $1] }
                inter.withUnsafeBufferPointer { try? f.write($0) }
                try? f.close()
            }
        }
    }

    /// La façade filmée image par image : quatre mesures, soit un tour de tresse, qui bouclent. FILL est tenu pendant la dernière.
    static func film(_ folder: String, _ count: Int = 96) -> Int32 {
        tr_boot()
        let store = Store(); store.replace(Factory.project); store.edit { $0.global[G.tempo] = 120 }
        let m = Machine(store: store), bar = 2.0, step = 4 * bar / Double(count)
        m.ports = ("toutes", "Sortie du Mac", "interne")
        func key(_ t: NSEvent.EventType) { if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "c", charactersIgnoringModifiers: "c", isARepeat: false, keyCode: UInt16(Face.holdKeys[0])) { t == .keyDown ? m.keyDown(with: e) : m.keyUp(with: e) } }
        m.layoutSubtreeIfNeeded(); m.tick()
        _ = render(0.1); _ = tr_pattern(2, 3); _ = tr_play(true); _ = render(4 * bar)        // un tour à vide : les échos sont installés
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for i in 0..<count {
            if i == count * 3 / 4 { key(.keyDown) }
            _ = render(step); m.tick(); m.tick()
            guard let b = m.bitmapImageRepForCachingDisplay(in: m.bounds) else { return 1 }
            m.cacheDisplay(in: m.bounds, to: b)
            guard let d = b.representation(using: .png, properties: [:]), (try? d.write(to: URL(fileURLWithPath: folder + String(format: "/%03d.png", i)))) != nil else { return 1 }
        }
        key(.keyUp)
        return 0
    }

    /// La façade en image, en pleine lecture, sans ouvrir de fenêtre ni jouer de son.
    static func snapshot(_ path: String, _ sounds: Bool = false, _ motifs: Bool = false, shelf: Bool = false) -> Int32 {
        tr_boot()
        let arp = CommandLine.arguments.contains("--arp")
        let store = Store(); store.replace(Factory.project)
        _ = render(0.1); _ = tr_pattern(2, 3); _ = tr_play(true); _ = render(2.9)
        let m = Machine(store: store)
        m.ports = ("toutes", "Sortie du Mac", "interne")
        if motifs { m.tick(); m.toggleMotifs(); if CommandLine.arguments.contains("--tiens") { try? Motifs.keep("MON MOTIF 1", store.project, 2); try? Motifs.keep("MA PISTE 1", store.project, 2, track: 4); m.track(4); m.braid.family = Motifs.families.count }; if CommandLine.arguments.contains("--partie") { m.track(5); m.braid.family = 6 }; if CommandLine.arguments.contains("--voix") { m.track(7); m.braid.family = Motifs.families.firstIndex { $0.name == "VOIX" }! }; if m.track == 7 { for _ in 0..<19 { m.nextMotif(1) } } else { m.nextMotif(1) } }
        if sounds { m.track(4); m.toggleSounds(); m.nextSound(1) }
        if motifs, CommandLine.arguments.contains("--casses") { m.braid.family = Motifs.families.count - 2; m.loadMotif(Motifs.broken[14]); m.track(4); m.tick() }
        if arp { m.track(5); m.toggleArpPanel(); store.edit { $0.arps[5][A.on] = 1; $0.arps[5][A.order] = 2; $0.arps[5][A.chord] = 8; if CommandLine.arguments.contains("--transpose") { $0.arps[5][A.mode] = 1; $0.arps[5].load("École de Berlin/" + arpLibrary[3].motifs[1].name) } }; _ = tr_note(5, 57, 100); _ = render(0.4) }
        if motifs, CommandLine.arguments.contains("--fin") { m.braid.family = 0; m.braid.reveal(Motifs.families[0].motifs.count - 1) }
        if motifs, CommandLine.arguments.contains("--vivants") { m.braid.family = Motifs.families.count - 3; m.loadMotif(Motifs.living[11]); m.track(6); m.tick() }
        if sounds, let i = CommandLine.arguments.firstIndex(of: "--famille"), let f = Int(CommandLine.arguments[i + 1]) { m.braid.family = f; m.braid.reveal(Presets.families[f].presets.count - 1) }
        if CommandLine.arguments.contains("--accords") {
            store.edit { $0.sounds[4][P.engine] = 1; $0.sounds[4][P.chord] = 2; $0.sounds[4][P.hold] = 1; $0.scale = Scale(on: false, root: 9, mode: 1); for q in 0..<4 { $0.patterns[q].lanes[4] = Lane(); for (i, n) in [57, 53, 60, 55].enumerated() { var x = Step(on: true, note: n); x.len = 16; x.chord = [3, 2, 1, 6][i]; x.spread = 4; x.strum = [0, 50, -1, 100][i]; $0.patterns[q].lanes[4].steps[i * 4] = x } } }
            m.track(4); m.toggleChordPanel(); for _ in 0..<12 { _ = render(0.1); m.tick() }; m.braid.chord.choose(4); m.tick()
        }
        if CommandLine.arguments.contains("--mouvements") {
            store.edit { p in
                func line(_ t: Int, _ k: Int, _ n: Int, _ f: (Double) -> Double?) { for q in 0..<4 { p.patterns[q].lanes[t].move(k, length: n) { m in for i in 0..<n { if let v = f(Double(i) / Double(n)) { m.points[i] = Float(v) } } } } }
                line(4, P.filter, 64) { x in x < 0.5 ? -0.75 + 1.3 * x : x < 0.75 ? -0.1 - 0.5 * abs(sin(x * 50)) : x < 0.9 ? 0.5 * (x - 0.75) / 0.15 : nil }
                line(4, P.timbre, 32) { 0.5 + 0.3 * sin($0 * 6.283) }; line(4, P.reverb, 64) { $0 > 0.7 ? ($0 - 0.7) * 2 : nil }; line(4, P.pan, 16) { $0 < 0.5 ? -0.6 : 0.6 }
            }
            do { _ = tr_play(false); _ = render(0.05); _ = tr_pattern(2, 2); _ = tr_play(true) }; m.track(4); m.toggleMovesPanel(); _ = render(5.2); m.tick(); m.tick()
        }
        if CommandLine.arguments.contains("--macros") { _ = tr_play(false); _ = tr_pattern(2, 2); _ = render(0.05); m.tick(); m.braid.family = Motifs.families.count - 1; m.loadMotif(Motifs.ridden[3]); m.track(6); m.tick(); _ = render(0.05); _ = tr_play(true); _ = render(5.7); m.tick(); m.tick() }
        if CommandLine.arguments.contains("--macro") {
            _ = tr_play(false); _ = tr_pattern(2, 2); _ = render(0.05); m.tick(); m.loadMotif(Motifs.ridden[0]); m.track(6); m.tick(); m.toggleMacroPanel(); _ = render(0.05); _ = tr_play(true); _ = render(6.6); m.tick(); m.tick()
            if CommandLine.arguments.contains("--tiennes") { for n in ["MA MONTÉE", "GRANDE VAGUE", "TUNNEL", "FIN DE NUIT"] { try? Macros.keep(n, store.project.macro) }; m.loadMacro(Macros.mine[1]); m.braid.macro.show("TUNNEL"); store.edit { $0.global[G.macro] = 0.6 }; m.tick(); m.tick() }
            if CommandLine.arguments.contains("--viser") { m.toggleAiming(); m.tick(); m.tick() }
        }
        if CommandLine.arguments.contains("--variations") { m.tick(); m.toggleVaryPanel(); store.edit { $0.song = Song() }; m.builds = 0; m.buildSong(); m.braid.vary.choose(3); m.tick(); m.tick() }
        if CommandLine.arguments.contains("--rattraper") {
            m.track(5); _ = render(0.3); m.tick(); m.toggleRecall()
            for (i, (n, l, g)) in [(69, 0.2, 0.05), (72, 0.2, 0.06), (76, 0.32, 0.2), (74, 0.1, 0.02), (72, 0.22, 0.17), (67, 0.4, 0.13), (69, 0.1, 0.04), (72, 0.12, 0.27), (76, 0.2, 0.05), (79, 0.45, 0.33), (77, 0.12, 0.0), (76, 0.12, 0.03), (72, 0.3, 0.08), (69, 0.6, 0.2)].enumerated() {
                let t: Int32 = i % 5 == 4 ? 4 : 5; _ = tr_note(t, Int32(t == 4 ? n - 36 : n), 100); _ = render(l); _ = tr_note(t, Int32(t == 4 ? n - 36 : n), 0); _ = render(g)
            }
            m.tick(); m.tick()
        }
        if CommandLine.arguments.contains("--refondre") { m.tick(); m.track(4); m.toggleMelt(); let b = m.braid; for t in [3, 5, 6] { b.tap(MeltPanel.box(.from(t))) }; b.tap(MeltPanel.box(.to(6))); _ = render(0.7); m.tick(); m.tick() }
        if CommandLine.arguments.contains("--croiser") { m.track(4); m.toggleCross(); m.braid.tap(CrossPanel.box(.pick(5))); m.braid.cross.put(0.62); _ = render(0.3); m.tick(); m.tick() }
        if CommandLine.arguments.contains("--fondu") {
            m.track(4); store.edit { $0.put(Presets.all.flatMap(\.presets).first { $0.name == "ACIDE" && $0.sound[P.engine] == 0 }!, on: 4) }; m.toggleCross(); m.braid.cross.b = Presets.all.flatMap(\.presets).first { $0.sound[P.engine] == 20 && $0.name.contains("CLOCHE") } ?? Presets.all.flatMap(\.presets).first { $0.sound[P.engine] == 20 }
            m.braid.cross.put(0.35); _ = render(0.3); m.tick(); m.tick()
        }
        if CommandLine.arguments.contains("--ecrire") {         // la scène qui s'enregistre ; avec --morceau-joue, ce qu'elle devient
            store.edit { $0.song = Song() }; _ = tr_play(false); _ = render(0.1); m.tick(); m.toggleScene(); m.recordScene(); _ = tr_play(true); let bar = 240 / Double(store.project.global[G.tempo])
            func bars(_ n: Double) { for _ in 0..<Int(n * bar / 0.05) { _ = render(0.05); m.tick() } }
            bars(2.2); m.launch(1, [2]); bars(1); m.launch(1, [2, 3]); bars(1); m.launch(0, []); bars(2.2)
            if CommandLine.arguments.contains("--morceau-joue") { m.recordScene(); _ = render(0.1); m.tick(); m.tick() }
        }
        if CommandLine.arguments.contains("--scene") {
            store.edit { $0.scenes[0] = Scene(pattern: 0, mutes: [0, 1, 4]); $0.scenes[1] = Scene(pattern: 1); $0.scenes[2] = Scene(pattern: 2, mutes: [0]); $0.scenes[3] = Scene(pattern: 3, mutes: [5, 6, 7]) }
            m.toggleScene(); _ = render(0.3); m.tick(); m.launch(3, [0, 7]); _ = render(0.2); m.tick(); m.tick()
        }
        if CommandLine.arguments.contains("--groove") { m.track(1); store.edit { Groove.wear(2, &$0) }; m.tick(); m.toggleGroove(); _ = render(1.1); m.tick(); m.tick() }
        if CommandLine.arguments.contains("--lfo") {
            m.track(7)
            store.edit { p in
                let e = p.sounds[7][P.level]; p.sounds[7] = Presets.families.flatMap(\.presets).first { $0.name == "VOYELLES" }!.sound; p.sounds[7][P.level] = e; p.sounds[7][P.morph] = 0.5; p.labels[7] = "VOYELLES"
                p.sounds[7][P.lfoRate] = 1; p.sounds[7][P.lfoAmt] = 0.9; p.sounds[7][P.lfoDest] = 1; p.sounds[7][P.lfo2Rate] = 6; p.sounds[7][P.lfo2Amt] = 0.55; p.sounds[7][P.lfo2Dest] = 4; p.sounds[7][P.lfo2Shape] = 5
            }
            m.tick(); _ = render(1.1); m.toggleLfoPanel(); m.tick(); m.tick()
        }
        if CommandLine.arguments.contains("--wav") {
            _ = tr_play(false); _ = tr_pattern(2, 2); _ = render(0.05); m.tick(); m.loadMotif(Motifs.sampled[CommandLine.arguments.contains("--vide") ? 1 : CommandLine.arguments.contains("--cale") ? 11 : CommandLine.arguments.contains("--grain") ? 18 : 2]); m.track(CommandLine.arguments.contains("--vide") ? 4 : CommandLine.arguments.contains("--grain") ? 6 : 3); m.tick(); m.toggleWavPanel(); _ = render(0.05); _ = tr_play(true); _ = render(1.02); m.tick(); m.tick()
        }
        if CommandLine.arguments.contains("--gamme") { m.track(5); store.edit { $0.scale = Scale(on: true, root: 9, mode: 9, free: [7]) }; m.tick(); _ = render(0.1); m.toggleScalePanel(); m.tick(); _ = render(0.08); m.tick(); m.tick() }
        if CommandLine.arguments.contains("--liaisons") {
            m.toggleLearning()
            var n = 20
            for z in [Zone.dial(.param(P.harm)), .dial(.param(P.timbre)), .dial(.param(P.morph)), .dial(.param(P.decay)), .dial(.param(P.filter)), .dial(.param(P.delay)), .dial(.param(P.reverb)), .play, .hold(0), .hold(1), .dial(.global(G.volume))] + (0..<8).flatMap({ [Zone.level($0), .mute($0)] }) {
                m.remote.target = z; m.remote.receive(0, n, 64, at: Double(n) * 10); n += 1
            }
            m.remote.target = .dial(.param(P.drive)); m.tell(""); m.hushCaption()
        }
        if CommandLine.arguments.contains("--morceau") {
            store.edit { $0.song = Song(parts: [SongPart(pattern: 0, turns: 4, mutes: [1, 4, 5], leave: 2), SongPart(pattern: 1, turns: 4, mutes: [5], leave: 0), SongPart(pattern: 2, turns: 8, leave: 6), SongPart(pattern: 3, turns: 2, mutes: [0, 1, 2], leave: 4), SongPart(pattern: 2, turns: 8, leave: 3), SongPart(pattern: 1, turns: 4, mutes: [1], leave: 1), SongPart(pattern: 0, turns: 4, mutes: [1, 2, 3], leave: 8)], on: true) }
            _ = tr_play(false); _ = render(0.1); _ = tr_song_go(2); _ = tr_play(true); _ = render(5.5); m.tick(); m.toggleSongPanel()
        }
        if shelf {
            var done = false
            m.toggleShelf(); m.takes.reload(except: nil) { done = true }
            while !done { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
            m.braid.freshTake = m.takes.all.first?.url
        }
        m.layoutSubtreeIfNeeded(); m.tick(); m.tick()
        guard let b = m.bitmapImageRepForCachingDisplay(in: m.bounds) else { return 1 }
        m.cacheDisplay(in: m.bounds, to: b)
        return (try? b.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))) == nil ? 1 : 0
    }

    /// De vrais événements de souris et de clavier, envoyés à la façade.
    static func gestures() -> Int32 {
        tr_boot()
        let store = Store(), m = Machine(store: store)
        let w = NSWindow(contentRect: m.frame, styleMask: [.titled], backing: .buffered, defer: true)
        w.contentView = m; m.layoutSubtreeIfNeeded()
        let k = min(m.bounds.width / Machine.design.width, m.bounds.height / Machine.design.height)
        func at(_ z: Zone, _ dx: CGFloat = 0, _ dy: CGFloat = 0) -> CGPoint {
            let r = Face.box[z]!
            return m.convert(CGPoint(x: (r.midX + Machine.margin + dx) * k, y: (r.midY + Machine.margin + dy) * k), to: nil)
        }
        func ev(_ t: NSEvent.EventType, _ p: CGPoint, _ f: NSEvent.ModifierFlags = [], _ n: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: p, modifierFlags: f, timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1)!
        }
        func click(_ z: Zone, _ f: NSEvent.ModifierFlags = [], _ n: Int = 1) { m.mouseDown(with: ev(.leftMouseDown, at(z), f, n)); m.mouseUp(with: ev(.leftMouseUp, at(z), f, n)) }
        func right(_ z: Zone) { m.rightMouseDown(with: ev(.rightMouseDown, at(z))) }
        func drag(_ z: Zone, _ dy: CGFloat) { m.mouseDown(with: ev(.leftMouseDown, at(z))); m.mouseDragged(with: ev(.leftMouseDragged, at(z, 0, -dy))); m.mouseUp(with: ev(.leftMouseUp, at(z, 0, -dy))) }
        func key(_ c: Int, _ f: NSEvent.ModifierFlags = []) { for t in [NSEvent.EventType.keyDown, .keyUp] {
            let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(c))!
            t == .keyDown ? m.keyDown(with: e) : m.keyUp(with: e) } }
        func go() { _ = render(0.02); m.tick() }
        func lane(_ t: Int, _ p: Int = 0) -> Lane { store.project.patterns[p].lanes[t] }
        // une zone cachée par une autre ne répondrait jamais
        let hidden = Face.zones.filter { z, r in
            if case .key = z { return Face.hit(CGPoint(x: r.midX, y: r.maxY - 6)) != z }
            return Face.hit(CGPoint(x: r.midX, y: r.midY)) != z
        }
        check(hidden.isEmpty, "les \(Face.zones.count) zones répondent chacune à leur place \(hidden.map(\.0))")
        click(.pad(2, 4)); check(lane(2).steps[4].on, "clic : un pas se pose")
        drag(.pad(2, 4), 20); check(lane(2).steps[4].on && lane(2).steps[4].vel > 110, "glisser : sa force passe à \(lane(2).steps[4].vel)")
        click(.pad(2, 4)); check(!lane(2).steps[4].on, "re-clic : il s'enlève")
        m.mouseDown(with: ev(.leftMouseDown, at(.pad(1, 0)))); for i in 1..<5 { m.mouseDragged(with: ev(.leftMouseDragged, at(.pad(1, i)))) }; m.mouseUp(with: ev(.leftMouseUp, at(.pad(1, 4))))
        check((0..<5).allSatisfy { lane(1).steps[$0].on }, "glisser de côté : cinq pas d'un trait")
        store.undo.undo(); check(lane(1).isEmpty, "annuler : ils partent ensemble"); store.undo.redo()
        right(.pad(1, 2)); drag(.dial(.param(P.timbre)), 40)
        check(lane(1).steps[2].lock[1] > 0.6 && store.project.sounds[1][P.timbre] == 0.5, "pas choisi + TIMBRE : verrou sur ce pas seulement")
        drag(.dial(.step(3)), 60); check(lane(1).steps[2].ratchet == 2, "COUPS : \(lane(1).steps[2].ratchet)")
        click(.dial(.step(4))); check(lane(1).steps[2].slide, "LIÉ")
        key(1); check(lane(1).steps[2].note == 50, "le clavier change sa note (\(Say.note(lane(1).steps[2].note)))")
        right(.dial(.param(P.timbre))); check(!lane(1).steps[2].locked, "clic droit sur le bouton : verrou ôté")
        key(53); drag(.dial(.param(P.timbre)), -40); check(store.project.sounds[1][P.timbre] < 0.4, "sans pas choisi : le son de la piste")
        click(.dial(.param(P.timbre)), [], 2); check(store.project.sounds[1][P.timbre] == 0.5, "double-clic : retour au milieu")
        click(.pad(1, 11), .option); check(lane(1).length == 12, "Option-clic : piste de 12 pas")
        click(.engine(20)); check(store.project.sounds[1][P.engine] == 20, "changer d'oscillateur")
        click(.mute(3)); click(.solo(5)); go(); check(store.silent(3) && store.silent(0) && !store.silent(5), "muet et solo"); click(.solo(5)); click(.mute(3))
        drag(.tempo, 20); check(store.project.global[G.tempo] == 130, "tempo : \(store.project.global[G.tempo])")
        key(49); go(); check(tr_state().playing, "espace : lecture")
        click(.pattern(4)); go(); check(tr_state().queued == 4, "le motif 5 attend"); _ = render(2); m.tick(); check(tr_state().pattern == 4, "puis il joue")
        click(.play); go(); m.track(0)
        // les sons
        let level = store.project.sounds[0][P.level], steps = lane(0, 4)
        click(.sounds); go(); check(m.braid.browsing, "SONS : l'écran devient le catalogue")
        m.braid.family = 0; m.braid.tap(m.braid.cell(3)); check(store.project.labels[0] == Presets.families[0].presets[3].name && store.project.sounds[0][P.engine] == 21, "un clic charge « \(store.project.labels[0]) »")
        check(store.project.sounds[0][P.level] == level && lane(0, 4) == steps, "sans toucher au niveau ni aux pas")
        m.nextSound(1); check(store.project.labels[0] == Presets.families[0].presets[4].name, "le suivant : \(store.project.labels[0])")
        store.undo.undo(); check(store.project.labels[0] == Presets.families[0].presets[3].name, "annuler rend le précédent")
        drag(.dial(.param(P.timbre)), 30); check(m.soundName(0).hasSuffix("*"), "retouché, il est marqué : \(m.soundName(0))")
        let mineBefore = Presets.mine.count, me = Preset(name: "ESSAI", root: 31, sound: store.project.sounds[0])
        if ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] != nil {
            check((try? Presets.keep(me)) != nil, "garder un son"); Presets.load()
            check(Presets.mine.contains { $0.name == "ESSAI" && $0.same(as: store.project.sounds[0]) }, "il se relit à l'identique")
            check((try? Presets.drop("ESSAI")) != nil && Presets.mine.count == mineBefore, "et s'efface")
        }
        click(.sounds); check(!m.braid.browsing, "SONS de nouveau : la tresse revient")
        // les prises
        drag(.bars, 24); check(m.bars == 8, "glisser sur MESURES : \(m.bars)"); m.bars = 2
        func settle(_ s: Double = 0.25) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)); m.tick() }
        func shelf() { var done = false; m.takes.reload(except: m.recorder.writing) { done = true }; while !done { settle(0.02) } }
        if ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] != nil {
            store.edit { $0.global[G.tempo] = 120; $0.name = "Essai" }
            click(.take); settle(); _ = render(1); m.tick(); check(tr_take_state().phase == 2 && tr_state().playing, "PRISE à l'arrêt : lance la lecture et enregistre")
            _ = render(4); settle(0.4); check(!m.recorder.busy && !tr_state().playing, "deux mesures plus tard, tout s'arrête")
            click(.shelf); shelf()
            check(m.takes.all.count == 1 && m.takes.all[0].name == "Essai - 2 mes 120 BPM" && m.takes.all[0].seconds == 4 && m.takes.all[0].bars == 2, "sur l'étagère : \(m.takes.all.first?.name ?? "rien"), \(m.takes.all.first?.label ?? "")")
            click(.take); settle(); _ = render(2.5); m.tick(); click(.take); _ = render(0.05); click(.take); _ = render(0.2); settle(0.4); shelf()
            check(m.takes.all.count == 2 && m.takes.all.contains { $0.bars == nil && $0.name.contains("coupée") }, "deux clics pendant la prise : coupée net, et c'est écrit dessus")
            if tr_state().playing { click(.play); go() }
            let k = m.takes.all.firstIndex { $0.bars == 2 }!, c = m.braid.cassette(k), box = CGPoint(x: c.midX, y: c.midY)
            func tape(_ t: NSEvent.EventType) -> NSEvent { ev(t, m.braid.convert(CGPoint(x: box.x * m.braid.bounds.width / BraidView.size.width, y: box.y * m.braid.bounds.width / BraidView.size.width), to: nil)) }
            m.braid.mouseDown(with: tape(.leftMouseDown)); m.braid.mouseUp(with: tape(.leftMouseUp)); settle(0.5)
            check(m.takes.playing == m.takes.all[k].url && m.takes.progress > 0.02, "clic sur la cassette : elle s'écoute")
            m.braid.mouseDown(with: tape(.leftMouseDown)); m.braid.mouseUp(with: tape(.leftMouseUp)); check(m.takes.playing == nil, "re-clic : elle s'arrête")
            let to = try? m.takes.rename(m.takes.all[k], "Essai - coupée à 0m02"); shelf()
            check(to != nil && m.takes.all.count == 2, "renommer ne remplace jamais une autre prise : \(to?.lastPathComponent ?? "échec")")
            let away = Recorder.home.deletingLastPathComponent().appendingPathComponent("Ailleurs", isDirectory: true)
            try? FileManager.default.createDirectory(at: away, withIntermediateDirectories: true)
            m.settle(away); shelf(); check(Recorder.folder == away && m.takes.all.isEmpty, "autre dossier : l'étagère le montre, vide")
            click(.take); settle(); _ = render(2); m.settle(nil); _ = render(3); settle(0.4)
            let there = (try? FileManager.default.contentsOfDirectory(atPath: away.path)) ?? []
            check(there.count == 1 && there[0].hasPrefix("Essai - 2 mes 120 BPM"), "la prise va dans le dossier choisi à son départ : \(there)")
            m.settle(away); try? FileManager.default.removeItem(at: away); click(.take); settle(0.3); _ = render(0.3); settle(0.2)
            check(!m.recorder.busy && !FileManager.default.fileExists(atPath: away.path), "dossier disparu : la prise s'annule et le dit, sans le recréer")
            if tr_state().playing { click(.play); go() }
            m.settle(nil); shelf(); check(m.takes.all.count == 2, "retour au dossier d'origine : les prises y sont toujours")
            click(.split); check(m.split, "+ PISTES : la prise gardera aussi chaque piste")
            let before = store.project, q = Int(tr_state().pattern)
            store.edit { p in for t in [0, 1, 3] { p.patterns[q].lanes[t].steps[0].on = true; p.sounds[t][P.level] = 0.7; p.sounds[t][P.mute] = t == 3 ? 1 : 0 }; p.labels[0] = "CLUB/1" }; go(); click(.take); settle(); _ = render(5); settle(0.5); shelf()
            if let t = m.takes.all.first(where: { !$0.stems.isEmpty }) {
                let names = t.stems.map(\.lastPathComponent); print("   ", t.name, names)
                check(names.contains("1 CLUB-1.wav") && names.contains { $0.hasPrefix("2 ") } && !names.contains { $0.hasPrefix("4 ") }, "un dossier de pistes à côté du mélange, sans la piste muette")
                let f = t.stems.compactMap { try? AVAudioFile(forReading: $0) }
                check(f.count == t.stems.count && f.allSatisfy { $0.length == 192_000 && $0.fileFormat.sampleRate == 48_000 }, "chaque piste se lit, et dure pile deux mesures")
                let to = try? m.takes.rename(t, "Renommée"); shelf()
                check(m.takes.all.first { $0.url == to }?.stems.count == names.count, "renommer la prise renomme ses pistes")
            } else { check(false, "aucune piste séparée : \((try? FileManager.default.contentsOfDirectory(atPath: Recorder.folder.path)) ?? [])") }
            click(.split); check(!m.split, "MIX SEUL de nouveau")
            // FILL et les effets
            m.mouseDown(with: ev(.leftMouseDown, at(.hold(0)))); let down = m.holds(0); m.mouseUp(with: ev(.leftMouseUp, at(.hold(0)))); check(down && !m.holds(0), "FILL : tenue sous la souris, lâchée avec elle")
            click(.hold(2), .shift); check(m.holds(2), "Majuscule-clic : FILTRE reste enfoncé"); click(.hold(2)); check(!m.holds(2), "un clic le relâche")
            key(Face.holdKeys[4], .shift); check(m.holds(4), "au clavier aussi"); key(Face.holdKeys[4]); check(!m.holds(4), "et pareil pour le lâcher")
            m.mouseDown(with: ev(.leftMouseDown, at(.hold(1)))); m.releaseAll(); check(!m.holds(1), "la fenêtre perd la main : tout est lâché"); m.mouseUp(with: ev(.leftMouseUp, at(.hold(1))))
            // la gamme
            do {
                let was = store.project, b = m.braid, k = b.bounds.width / BraidView.size.width
                func tap(_ s: ScalePanel.Spot) { let r = ScalePanel.box(s), q = b.convert(CGPoint(x: r.midX * k, y: r.midY * k), to: nil); b.mouseDown(with: ev(.leftMouseDown, q)); b.mouseUp(with: ev(.leftMouseUp, q)); go() }
                check(ScalePanel.spots.allSatisfy { s in let r = ScalePanel.box(s); return b.scale.at(CGPoint(x: r.midX, y: r.midY)) == s }, "chaque note, mode et piste de l'écran répond")
                if b.browsing { key(53) }; click(.scale); check(b.open == .scale, "GAMME : l'écran des douze notes")
                store.edit { $0.sounds[4][P.engine] = 8; $0.sounds[0][P.engine] = 21; $0.sounds[4][P.tune] = 0 }
                tap(.note(4)); tap(.mode(4)); check(store.project.scale == Scale(on: true, root: 4, mode: 4), "MI, PHRYGIEN : et elle est en marche")
                check(store.project.heard(4, 54) == 53 && store.project.heard(0, 54) == 54, "FA# s'affiche FA ; le kick garde sa note")
                tap(.track(4)); tap(.track(0)); check(store.project.scale.free == [4] && store.project.heard(4, 54) == 54, "piste 5 libre ; une percussion ne se coche pas"); tap(.track(4))
                m.track(4); store.edit { $0.patterns[0].lanes[4].steps[0] = Step(on: true, note: 52) }; click(.pattern(0)); go(); click(.page(0)); right(.pad(4, 0)); key(126); check(lane(4).steps[0].note == 53, "flèche du haut : le degré suivant, FA"); key(126); check(lane(4).steps[0].note == 55, "puis SOL"); key(125); check(lane(4).steps[0].note == 53, "et retour"); key(53); if b.open == nil { click(.scale) }
                click(.scale, .shift); check(!store.project.scale.on && b.open == .scale, "Majuscule-clic : arrêtée"); right(.scale); check(store.project.scale.on, "clic droit : en marche"); tap(.on); check(!store.project.scale.on, "le bouton de l'écran aussi")
                tap(.guess); check(store.project.scale.on, "D'APRÈS MES PAS : \(store.project.scale.name)"); store.undo.undo(); check(!store.project.scale.on, "et ça s'annule")
                if b.open == .scale { click(.scale) }; check(!b.browsing, "GAMME de nouveau : la tresse revient"); store.edit { $0 = was }; m.track(0); go()
            }
            // les variations
            do {
                let was = store.project, b = m.braid, k = b.bounds.width / BraidView.size.width, v = b.vary
                func tap(_ s: VaryPanel.Spot) { let r = VaryPanel.box(s), q = b.convert(CGPoint(x: r.midX * k, y: r.midY * k), to: nil); b.mouseDown(with: ev(.leftMouseDown, q)); b.mouseUp(with: ev(.leftMouseUp, q)); go() }
                check(VaryPanel.spots.allSatisfy { s in let r = VaryPanel.box(s); return v.at(CGPoint(x: r.midX, y: r.midY)) == s }, "chaque carte, dose et piste de l'écran répond")
                if b.browsing { key(53) }; store.edit { $0.patterns[0] = Factory.project.patterns[2]; $0.patterns[1] = Factory.project.patterns[0]; $0.patterns[6] = Pattern(); for q in 2..<6 { $0.patterns[q] = Factory.project.patterns[1] } }
                click(.pattern(0)); go(); click(.vary); check(b.open == .vary && v.cards.count == 8 && v.now == 0, "VARIER : l'original et sept voisins")
                let base = store.project.patterns[0], first = v.cards
                tap(.card(3)); check(store.project.patterns[0] == first[3] && v.now == 3 && v.cards == first, "un clic met la variation 3 en place, l'original reste sur sa carte")
                tap(.card(0)); check(store.project.patterns[0] == base && v.now == 0, "un clic sur L'ORIGINAL le ramène")
                tap(.card(5)); tap(.fresh); check(v.cards[0] == base && v.cards[1...] != first[1...] && v.now == -1 && store.project.patterns[0] == first[5], "EN TIRER D'AUTRES : sept nouvelles, même original, et celle qui joue continue")
                tap(.dose(0)); tap(.track(0)); tap(.track(1)); check(v.cards.dropFirst().allSatisfy { $0.lanes[0] == base.lanes[0] && $0.lanes[1] == base.lanes[1] }, "pistes 1 et 2 décochées : elles ne bougent plus"); tap(.track(0)); tap(.track(1)); tap(.dose(1))
                tap(.card(0)); tap(.aside); check(store.project.patterns[6].isEmpty, "POSER À CÔTÉ demande d'abord une variation")
                tap(.card(2)); let two = store.project.patterns[0]; tap(.aside); check(store.project.patterns[6] == two && store.project.patterns[0] == base && v.now == 0, "POSER À CÔTÉ : la variation dans le motif 7, l'original revenu")
                store.undo.undo(); check(store.project.patterns[6].isEmpty && store.project.patterns[0] == two && v.cards[0] == base, "⌘Z défait les deux d'un coup")
                click(.pattern(1)); go(); check(v.cards[0] == store.project.patterns[1], "un autre motif a ses propres variations"); click(.pattern(0)); go(); check(v.cards[0] == base, "et le premier retrouve son original")
                store.edit { $0.patterns[0].lanes[5].steps[1] = Step(on: true, note: 60) }; check(v.cards[0] == store.project.patterns[0] && v.now == 0, "retouché à la main : il devient le nouvel original")
                m.next(1); check(v.now == 1, "⌘↓ : la suivante")
                // le morceau par les variations
                store.edit { $0 = was; $0.song = Song(); $0.patterns = [Pattern](repeating: Pattern(), count: patternCount); $0.patterns[0] = base; $0.patterns[1] = Factory.project.patterns[0] }; store.undo.removeAllActions(); click(.pattern(0)); go()
                let deck = v.cards; func parts() -> [SongPart] { store.project.song.parts }
                tap(.plus(0)); tap(.plus(3)); check(parts().map(\.pattern) == [0, 2] && store.project.patterns[2] == deck[3] && store.project.patterns[0] == base, "+ : l'original puis la variation 3 dans le morceau, chacun son motif")
                tap(.card(5)); tap(.plus(5)); check(parts().map(\.pattern) == [0, 2, 3] && store.project.patterns[3] == deck[5] && store.project.patterns[0] == base, "+ sur la variation à l'essai : elle part à côté, l'original revient")
                tap(.plus(3)); check(parts().map(\.pattern) == [0, 2, 3, 2] && store.project.patterns[4].isEmpty, "+ une deuxième fois : le même motif ressert")
                store.undo.undo(); check(parts().count == 3, "⌘Z retire la partie posée")
                check(v.part(CGPoint(x: VaryPanel.box(.part(1)).midX, y: 220)) == 1 && v.part(CGPoint(x: VaryPanel.box(.part(3)).midX, y: 220)) == nil, "les tickets du bas sont les parties du morceau")
                do {
                    let menu = b.song.leaves(1); check(menu.items.filter { !$0.isSeparatorItem }.count == 10 && menu.items[0].state == .on, "le menu d'un passage : dix choix, SEC au départ")
                    let it = menu.items.first { $0.title.hasPrefix("ROULEMENT") }!; _ = it.target?.perform(it.action!); check(parts()[1].leave == 2, "choisir ROULEMENT le pose sur la partie")
                    store.undo.undo(); check(parts()[1].leave == 0, "⌘Z le retire")
                    check(b.song.menu(part: 0).items.contains { $0.title == "Finir par" && $0.submenu != nil }, "et le clic droit l'offre aussi")
                    var shown: NSMenu?; let real = b.song.pop; b.song.pop = { m, _ in shown = m }
                    let r = b.song.box(.leave(0)); check(b.song.at(CGPoint(x: r.midX, y: r.midY)) == .leave(0), "la ligne du passage répond, sur le ticket"); b.song.down(CGPoint(x: r.midX, y: r.midY), false); check(shown != nil, "un clic ouvre le menu"); b.song.pop = real
                    for s in [SongPanel.Spot.less(0), .more(0), .mute(0, 0), .mute(0, 7)] { let r = b.song.box(s); check(b.song.at(CGPoint(x: r.midX, y: r.midY)) == s && !r.intersects(b.song.box(.leave(0))), "\(s) garde sa place") }
                }
                m.builds = 0; tap(.build); let one = store.project
                check(parts().count == 3 + Build.plans[0].count && Array(parts().prefix(3)).map(\.pattern) == [0, 2, 3] && one.song.on, "BÂTIR sur un morceau commencé : à la suite, sans rien perdre")
                tap(.build); check(parts().count == 3 + Build.plans[1].count && store.project.patterns.filter { !$0.isEmpty }.count == one.patterns.filter { !$0.isEmpty }.count, "BÂTIR encore : un autre morceau à la place, et les motifs d'avant rendus")
                store.undo.undo(); check(store.project == one, "⌘Z ramène le précédent, en entier"); store.undo.undo(); check(parts().count == 3 && !store.project.song.on, "et encore : le morceau d'avant")
                store.edit { $0.song = Song() }; tap(.build); let made = parts().map(\.pattern).first { $0 != 0 }!
                click(.pattern(made)); go(); if tr_state().pattern == made { check(v.cards[0] == base, "le motif d'une variation bâtie garde l'original sur sa carte") }
                tap(.build); check(store.project.patterns[0] == base && parts().contains { $0.pattern == 0 } && m.braid.vary.cards[0] == base, "BÂTIR depuis une variation part de l'original")
                check(parts().allSatisfy { !store.project.patterns[$0.pattern].isEmpty }, "aucune partie sur un motif vide")
                store.edit { p in p.song = Song(); for q in 0..<patternCount where p.patterns[q].isEmpty { p.patterns[q] = Factory.project.patterns[q % 2] } }; click(.pattern(0)); go()
                tap(.plus(6)); check(parts().isEmpty, "seize motifs pris : + ne pose rien"); tap(.build); check(!parts().isEmpty && parts().allSatisfy { $0.pattern == 0 }, "et BÂTIR se contente de l'original")
                store.edit { $0.song = Song() }; click(.pattern(0)); go()
                store.edit { $0.patterns[0] = Pattern() }; go(); check(v.cards.count == 1, "motif vide : rien à varier"); tap(.card(0)); tap(.card(4)); check(store.project.patterns[0].isEmpty, "et rien ne se pose")
                click(.vary); check(!b.browsing, "VARIER de nouveau : la tresse revient"); store.edit { $0 = was }; m.track(0); go()
            }
            // les ensembles vivants
            do {
                let was = store.project; if m.braid.browsing { key(53) }; store.edit { $0.scale = Scale() }; click(.pattern(0)); go(); store.undo.removeAllActions(); let before = store.project
                click(.motifs); let f = Motifs.families.count - 3; m.braid.family = f; m.braid.withKit = true; m.braid.tap(m.braid.cell(0)); go(); let s = Motifs.living[0], q = m.braid.family
                check(q == f && store.project.sounds[6][P.chord] == s.kit![6].sound[P.chord] && lane(6).motion == s.parts[6]!.lane.motion && store.project.scale == Scale(on: false, root: 9, mode: 4), "VIVANTS : un clic amène accords, mouvements et la gamme des accords, sans allumer GAMME")
                store.undo.undo(); check(store.project == before, "⌘Z rend tout"); let mine = Scale(on: true, root: 2, mode: 0)
                store.edit { $0.scale = mine }; m.braid.tap(m.braid.cell(1)); check(store.project.scale == mine, "GAMME en marche : la tienne reste")
                store.edit { $0.sounds = before.sounds }; m.braid.withKit = false; m.braid.tap(m.braid.cell(3)); check(store.project.sounds == before.sounds && !lane(6).motion.isEmpty && lane(6).motion[P.timbre] == nil && lane(6).motion[P.filter] != nil, "NOTES SEULES : tes sons restent, le filtre bouge, TIMBRE non")
                // les ensembles cassés, et leurs deux boutons
                store.edit { $0.patterns = before.patterns }; m.braid.family = f + 1; m.braid.withKit = true; m.braid.tap(m.braid.cell(0)); check(store.project.sounds[2][P.crush] == 0.4 && lane(6).motion[P.crush] != nil, "CASSÉS : un clic amène les sons broyés")
                store.edit { $0.sounds = before.sounds }; m.braid.withKit = false; m.braid.tap(m.braid.cell(6)); check(store.project.sounds == before.sounds && lane(6).motion[P.stutter] != nil, "NOTES SEULES : tes sons bégaient")
                m.braid.withKit = true; click(.motifs); store.edit { $0 = was; $0.patterns[0].lanes[6].motion = [:]; $0.sounds[6][P.crush] = 0; $0.sounds[6][P.stutter] = 0 }; m.track(6); go()
                for (p, top) in [(P.crush, Float(0.15)), (P.stutter, 1)] {
                    let b = Face.box[.dial(.param(p))]!, c = CGPoint(x: b.midX, y: b.midY); check(Face.hit(c) == .dial(.param(p)) && !b.intersects(Face.broken), "\(P.all[p].name) répond à sa place")
                    m.turnParam(6, p, top); let v = store.project.sounds[6][p]; check(v == top, "il tourne")
                }
                let mv = m.braid.moves; mv.param = P.stutter; let a = MovesPanel.area; mv.down(CGPoint(x: a.minX + 3, y: a.midY + 7), erase: false); mv.up(); let o = lane(6).motion[P.stutter]?.points[0] ?? -1; check(o >= 1 && o == o.rounded(), "dessiné, BÉGAYER va de cran en cran (\(o))")
                store.edit { $0 = was }; m.track(0); go()
            }
            // les accords
            do {
                let was = store.project, b = m.braid, k = b.bounds.width / BraidView.size.width, v = b.chord
                func q(_ s: ChordPanel.Spot, _ dx: CGFloat = 0.5) -> CGPoint { let r = v.box(s); var y = r.midY; if case .key(let n) = s { y = r.maxY - 6; _ = n }; return b.convert(CGPoint(x: (r.minX + r.width * dx) * k, y: y * k), to: nil) }
                func tap(_ s: ChordPanel.Spot) { b.mouseDown(with: ev(.leftMouseDown, q(s))); b.mouseUp(with: ev(.leftMouseUp, q(s))); go() }
                if b.browsing { key(53) }; if tr_state().playing { click(.play); go() }; if tr_state().rec { click(.rec); go() }
                store.edit { $0 = Project(); $0.sounds[4][P.engine] = 10; $0.sounds[0][P.engine] = 21; for (i, n) in [62, 65, 69, 67, 70, 62].enumerated() { $0.patterns[0].lanes[4].steps[i * 2] = Step(on: true, note: n) } }
                click(.pattern(0)); m.track(4); go(); store.undo.removeAllActions()
                click(.chord); check(b.open == .chord, "ACCORD : l'écran des accords")
                check(v.spots.allSatisfy { s in let r = v.box(s); var c = CGPoint(x: r.midX, y: r.midY); if case .key = s { c.y = r.maxY - 6 }; return v.at(c) == s && CGRect(origin: .zero, size: BraidView.size).contains(r) }, "ses \(v.spots.count) touches répondent")
                tap(.kind(1)); let s = store.project; check(s.sounds[4][P.chord] == 1 && !s.scale.on && s.scale.root == 2 && s.scale.mode == 1, "TRIADE : en RÉ MINEUR, d'après les notes, sans allumer la gamme des autres pistes")
                store.undo.undo(); check(store.project.sounds[4][P.chord] == 0 && store.project.scale == Scale(), "annuler rend les deux"); store.undo.redo()
                tap(.voicing(4)); b.mouseDown(with: ev(.leftMouseDown, q(.strum, 0.4))); b.mouseDragged(with: ev(.leftMouseDragged, q(.strum, 0.99))); b.mouseUp(with: ev(.leftMouseUp, q(.strum, 0.99))); go()
                check(store.project.sounds[4][P.voicing] == 4 && store.project.sounds[4][P.strum] == 1 && !store.open, "AU PLUS PRÈS, et l'égrené jusqu'au bout"); store.undo.undo(); check(store.project.sounds[4][P.strum] == 0 && store.project.sounds[4][P.voicing] == 4, "l'égrené s'annule d'un coup")
                func heardNow() -> Int { Int(withUnsafeBytes(of: tr_state().heard) { $0.bindMemory(to: Int32.self)[4] }) }
                b.mouseDown(with: ev(.leftMouseDown, q(.degree(3)))); go(); let h = heardNow(); b.mouseDragged(with: ev(.leftMouseDragged, q(.degree(4)))); go(); let h2 = heardNow(); b.mouseUp(with: ev(.leftMouseUp, q(.degree(4)))); go(); check(h % 12 == 7 && h2 % 12 == 9, "le quatrième degré joue SOL mineur, puis LA mineur en glissant"); tap(.key(65)); check(heardNow() == 65, "le clavier de l'écran joue")
                right(.pad(4, 2)); tap(.degree(5)); check(lane(4).steps[2].note % 12 == 10, "pas choisi : le degré devient sa note"); key(53)
                // PROPOSER
                do {
                    if b.open != .chord { click(.chord) }; if let c = v.chosen() { tap(.step(c)) }; let before = store.project, l0 = lane(4), rhythm = l0.steps.prefix(l0.length).map(\.on)
                    tap(.propose); let a = lane(4); check(a != l0 && a.length == (l0.length <= 16 ? l0.length * 4 : l0.length) && (0..<a.length).allSatisfy { a.steps[$0].on == rhythm[$0 % l0.length] } && a.steps.contains { $0.chord > 0 }, "PROPOSER écrit une suite sur le rythme de la piste")
                    check((0..<trackCount).allSatisfy { $0 == 4 || lane($0) == before.patterns[0].lanes[$0] } && store.project.sounds == before.sounds, "les autres pistes et les sons ne bougent pas")
                    let g = store.project.scale; tap(.propose); check(lane(4) != a && lane(4).length == a.length && store.project.scale == g, "un second clic en donne une autre, dans la même gamme"); store.undo.undo(); check(lane(4) == a, "⌘Z rend la première"); store.undo.undo(); check(store.project == before, "et encore : tout comme avant")
                    let first = v.mood; for _ in 0..<Propose.moods.count { tap(.mood) }; check(v.mood == first && store.project == before, "le caractère tourne sans rien écrire"); tap(.bass); check(v.bass, "+ BASSE s'allume"); store.edit { $0.sounds[5][P.engine] = 8; $0.patterns[0].lanes[5] = Motifs.notes("", "A1! . . A1 . . A2 . A1 . . C2 . . E2 .").lane }; go(); let bass0 = lane(5)
                    tap(.propose); let c = lane(4), k = lane(5); check(Propose.bass(store.project, 0, besides: 4) == 5 && k != bass0 && k.length >= c.length, "+ BASSE : la basse suit"); tap(.propose); check((0..<16).allSatisfy { lane(5).steps[$0].on == bass0.steps[$0].on } && lane(5).length == k.length, "et garde son rythme d'un clic à l'autre"); tap(.bass); check(!v.bass, "et s'éteint")
                    let kept = lane(4), i = (0..<kept.length).first { kept.steps[$0].on }!; tap(.step(i)); tap(.propose); let one = lane(4); check((0..<stepCount).filter { one.steps[$0] != kept.steps[$0] } == [i], "un pas choisi : lui seul change"); tap(.step(i))
                    store.edit { $0.patterns[0].lanes[4] = Lane() }; go(); tap(.propose); check(lane(4).length == 64 && (4...5).contains(lane(4).steps.filter(\.on).count), "une piste vide reçoit quatre accords")
                    let e = store.project.sounds[4][P.engine]; store.edit { $0.sounds[4][P.engine] = 21 }; go(); let still = store.project; tap(.propose); check(store.project == still, "un kick refuse"); store.edit { $0.sounds[4][P.engine] = e }
                    store.edit { $0 = before }; go()
                }
                // un accord par pas
                do {
                    if b.open != .chord { click(.chord) }; let trackChord = store.project.sounds[4][P.chord], n = lane(4).steps[4].note
                    tap(.step(4)); check(v.chosen() == 4 && v.hovered != .step(5), "un clic dans la suite choisit son pas"); tap(.kind(6)); check(lane(4).steps[4].chord == 6 && store.project.sounds[4][P.chord] == trackChord && lane(4).steps[6].chord < 0, "SUS 4 pour ce pas, et pour lui seul")
                    tap(.voicing(3)); check(lane(4).steps[4].spread == 3 && store.project.sounds[4][P.voicing] == 4, "son étalement aussi"); check(v.spots.contains(.follow) && !v.spots.contains(.guess), "COMME LA PISTE apparaît")
                    tap(.degree(4)); check(lane(4).steps[4].note % 12 == 9 && lane(4).steps[4].chord == 6, "un degré change sa note et garde sa forme"); store.undo.undo(); check(lane(4).steps[4].note == n, "et s'annule")
                    tap(.follow); check(lane(4).steps[4].chord < 0 && lane(4).steps[4].spread < 0 && lane(4).steps[4].on, "COMME LA PISTE le rend"); store.undo.undo(); check(lane(4).steps[4].chord == 6, "et s'annule")
                    // l'égrené de ce pas
                    tap(.follow); let base = store.project.sounds[4][P.strum]
                    b.mouseDown(with: ev(.leftMouseDown, q(.strum, 0.5))); b.mouseDragged(with: ev(.leftMouseDragged, q(.strum, 0.99))); b.mouseUp(with: ev(.leftMouseUp, q(.strum, 0.99))); go()
                    check(lane(4).steps[4].strum == 100 && lane(4).steps[4].chord < 0 && lane(4).steps[6].strum < 0 && store.project.sounds[4][P.strum] == base && !store.open, "l'égrené de ce pas seul, sans lui donner d'accord"); check(v.spots.contains(.follow), "COMME LA PISTE aussi")
                    store.undo.undo(); check(lane(4).steps[4].strum == -1, "il s'annule d'un coup"); store.undo.redo(); check(lane(4).steps[4].strum == 100, "et revient")
                    b.mouseDown(with: ev(.leftMouseDown, q(.strum, 0.1))); b.mouseUp(with: ev(.leftMouseUp, q(.strum, 0.1))); go(); check(lane(4).steps[4].strum == -1 && store.project.sounds[4][P.strum] == base && !store.open, "clic sur le mot : il suit de nouveau la piste")
                    store.undo.undo(); check(lane(4).steps[4].strum == 100, "et revient"); tap(.follow); check(lane(4).steps[4].strum == -1 && !v.spots.contains(.follow), "COMME LA PISTE rend aussi l'égrené"); tap(.kind(6)); tap(.voicing(3))
                    tap(.step(4)); check(v.chosen() == nil, "un second clic : de nouveau toute la piste")
                    // un pas vide, au milieu d'un accord
                    let r4 = v.box(.step(4)), at = b.convert(CGPoint(x: (r4.minX + r4.width * 0.75) * k, y: r4.midY * k), to: nil); b.mouseDown(with: ev(.leftMouseDown, at, .shift)); b.mouseUp(with: ev(.leftMouseUp, at, .shift)); go(); check(v.chosen() == 5, "Majuscule-clic : le pas exact, même vide")
                    tap(.kind(2)); tap(.degree(0)); check(lane(4).steps[5].on && lane(4).steps[5].chord == 2 && lane(4).steps[5].note % 12 == 2, "une forme, un degré : l'accord est posé"); key(53); if b.open != .chord { click(.chord) }; if v.chosen() != nil { tap(.step(5)) }; store.edit { $0.patterns[0].lanes[4].steps[5] = Step(); $0.patterns[0].lanes[4].steps[4].chord = -1; $0.patterns[0].lanes[4].steps[4].spread = -1 }; go()
                }
                // en enregistrant
                if b.open != .chord { click(.chord) }; click(.rec); go(); click(.play); go(); _ = render(0.9); m.tick(); let n0 = lane(4).steps.filter(\.on).count; b.mouseDown(with: ev(.leftMouseDown, q(.degree(0)))); go(); _ = render(0.2); m.tick(); b.mouseUp(with: ev(.leftMouseUp, q(.degree(0)))); go(); _ = render(0.2); m.tick(); check(lane(4).steps.filter(\.on).count == n0 + 1, "REC : le degré joué s'écrit dans un pas"); click(.play); go(); click(.rec); go()
                let kept = store.project.sounds[4]; m.nextSound(1); if b.open != .chord { click(.chord) }; check(store.project.sounds[4][P.chord] == kept[P.chord] && store.project.sounds[4][P.voicing] == 4, "changer de son garde l'accord")
                m.track(0); tap(.kind(2)); check(store.project.sounds[0][P.chord] == 0, "un kick refuse les accords"); m.track(4)
                click(.chord, .shift); check(store.project.sounds[4][P.chord] == 0, "Majuscule-clic : arrêt"); click(.chord, .shift); check(store.project.sounds[4][P.chord] == 1, "et marche")
                click(.chord); check(!b.browsing, "ACCORD de nouveau : la tresse revient"); store.edit { $0 = was }; m.track(0); go()
            }
            // MACRO
            do {
                let was = store.project, b = m.braid, k = b.bounds.width / BraidView.size.width, v = b.macro, big = Zone.dial(.global(G.macro))
                func q(_ s: MacroPanel.Spot, _ dx: CGFloat = 0.5, _ dy: CGFloat = 0.5) -> CGPoint { let r = v.box(s); return b.convert(CGPoint(x: (r.minX + r.width * dx) * k, y: (r.minY + r.height * dy) * k), to: nil) }
                func tap(_ s: MacroPanel.Spot) { b.mouseDown(with: ev(.leftMouseDown, q(s))); b.mouseUp(with: ev(.leftMouseUp, q(s))); go() }
                func macro() -> Macro { store.project.macro }
                if b.browsing { key(53) }; if tr_state().playing { click(.play); go() }; if tr_state().rec { click(.rec); go() }
                store.edit { $0 = Factory.project; $0.global[G.tempo] = 120 }; click(.pattern(2)); go(); m.track(4); store.undo.removeAllActions()
                click(.macro); check(b.open == .macro && !store.open, "MACRO : son écran"); tap(.recipe(0)); let first = macro()
                check(first.name == "MONTÉE" && first.aims[Aim(t: 0, p: P.level)] == 0 && first.aims == Recipe.all[0].aims(Factory.project), "MONTÉE, d'un clic : \(first.aims.count) boutons")
                check(v.spots.allSatisfy { s in let r = v.box(s); return v.at(CGPoint(x: r.midX, y: r.midY)) == s && CGRect(origin: .zero, size: BraidView.size).contains(r) }, "ses \(v.spots.count) touches répondent")
                let c = Face.box[big]!; check(Face.hit(CGPoint(x: c.midX, y: c.midY)) == big && Face.hit(CGPoint(x: Face.box[.macro]!.midX, y: Face.box[.macro]!.midY)) == .macro && !c.intersects(Face.piano) && !c.intersects(Face.holds), "le gros bouton et son nom répondent")
                let base = store.project.sounds; drag(big, 80); go(); check(abs(store.project.global[G.macro] - 0.5) < 0.02 && store.project.sounds == base, "tourné à moitié, les boutons gardent leur place dans le projet"); store.undo.undo(); check(store.project.global[G.macro] == 0 && macro() == first, "⌘Z : le geste seul"); store.undo.undo(); check(macro().aims.isEmpty, "puis la macro"); store.undo.redo(); go()
                // REVIENT
                tap(.spring); drag(big, 160); check(store.project.global[G.macro] == 1, "REVIENT : tenu, il tient"); for _ in 0..<40 { go() }; check(store.project.global[G.macro] == 0 && !store.open, "lâché, il retombe à zéro"); tap(.spring)
                // VISER
                tap(.clear); check(macro().aims.isEmpty, "VIDER"); store.edit { $0.global[G.macro] = 0.7 }; tap(.aim); check(store.aiming && m.macroNow == 0, "VISER : MACRO s'efface le temps de viser")
                let f0 = store.project.sounds[4][P.filter]; drag(.dial(.param(P.filter)), -60); go(); check(store.project.sounds[4][P.filter] == f0 && (macro().aims[Aim(t: 4, p: P.filter)] ?? 0) < -0.5, "un bouton tourné est visé, et revient à sa place")
                m.track(6); drag(.dial(.param(P.reverb)), 50); go(); let r0 = store.project.global[G.room]; drag(.dial(.global(G.room)), 60); go(); check(macro().aims.count == 3 && store.project.global[G.room] == r0 && (macro().aims[Aim(t: Aim.general, p: G.room)] ?? 0) > r0, "sur une autre piste, et un bouton général")
                let t0 = store.project.sounds[6][P.tune]; drag(.dial(.param(P.tune)), 50); drag(.dial(.global(G.swing)), 50); go(); check(store.project.sounds[6][P.tune] == t0 && macro().aims.count == 3, "TON et SWING ne se visent pas")
                store.undo.undo(); check(macro().aims.count == 2, "⌘Z retire le dernier visé"); store.undo.redo(); tap(.aim); check(!store.aiming && abs(m.macroNow - 0.7) < 1e-6, "FINI : MACRO reprend sa place"); click(.macro); check(!b.browsing, "MACRO de nouveau : la tresse revient"); click(.macro, .shift); check(store.aiming && b.open == .macro, "Majuscule-clic : viser"); key(53); check(!store.aiming, "Échap ferme l'écran, et on ne vise plus"); click(.macro)
                // les barres
                let a0 = v.row(4)[0]; b.mouseDown(with: ev(.leftMouseDown, q(.bar(4, 0), 0.5))); b.mouseDragged(with: ev(.leftMouseDragged, q(.bar(4, 0), 0.97))); b.mouseUp(with: ev(.leftMouseUp, q(.bar(4, 0), 0.97))); go(); check((macro().aims[a0] ?? 0) > 0.9 && !store.open, "une barre glissée change l'arrivée"); b.rightMouseDown(with: ev(.rightMouseDown, q(.bar(4, 0)))); go(); check(macro().aims[a0] == nil && macro().aims.count == 2, "clic droit : plus visé")
                // le tracé
                store.edit { $0.global[G.macro] = 0 }; tap(.recipe(3)); store.undo.removeAllActions(); let steps = store.project.patterns[2].lanes
                click(.rec); go(); click(.play); go(); m.mouseDown(with: ev(.leftMouseDown, at(big))); for i in 1...120 { m.mouseDragged(with: ev(.leftMouseDragged, at(big, 0, -CGFloat(i)))); go() }; m.mouseUp(with: ev(.leftMouseUp, at(big, 0, -120))); go()
                let ride = store.project.patterns[2].ride ?? Motion(), n = (0..<stepCount).filter { ride.point($0) != nil }.count; check(n > 10 && ride.points.max()! > 0.6 && store.project.global[G.macro] == 0 && store.project.patterns[2].lanes == steps, "REC, lecture, et MACRO tourné : \(n) points, le bouton revient, les pas n'ont pas bougé")
                store.undo.undo(); check(store.project.patterns[2].ride == nil, "⌘Z efface le tracé d'un coup"); store.undo.redo(); check(store.project.patterns[2].ride == ride, "et le rend"); click(.rec); click(.play); go()
                b.mouseDown(with: ev(.leftMouseDown, q(.ride, 0.01, 0.95))); b.mouseDragged(with: ev(.leftMouseDragged, q(.ride, 0.99, 0.05))); b.mouseUp(with: ev(.leftMouseUp, q(.ride, 0.99, 0.05))); go(); let drawn = store.project.patterns[2].ride ?? Motion(); check((1..<64).allSatisfy { drawn.points[$0] >= drawn.points[$0 - 1] } && drawn.points[0] < 0.1 && drawn.points[63] > 0.9, "dessiné d'un trait, du bas en haut")
                tap(.span); check(store.project.patterns[2].ride?.length == 16, "la durée du tracé"); tap(.wipe); check(store.project.patterns[2].ride == nil, "EFFACER TRACÉ")
                // au contrôleur, et les ensembles
                store.edit { $0.global[G.macro] = 0 }; check(Remote.linkable.contains(big), "il se relie à un contrôleur MIDI")
                click(.motifs); b.family = Motifs.families.count - 1; b.withKit = true; b.tap(b.cell(0)); go(); check(macro() == Motifs.ridden[0].macro && store.project.patterns[2].ride == Motifs.ridden[0].ride, "MACROS : un clic amène la macro et son tracé")
                let mine = macro(); store.edit { $0.sounds = base }; b.withKit = false; b.tap(b.cell(1)); check(macro() == mine && store.project.patterns[2].ride == nil && store.project.sounds == base, "NOTES SEULES : tes sons et ta macro restent, sans tracé")
                b.withKit = true; b.tap(b.cell(2)); if ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] != nil {
                    let p = store.project; check((try? Motifs.keep("À MACRO", p, 2)) != nil, "un motif à macro se garde"); store.edit { $0 = Factory.project }; m.loadMotif(Motifs.mine.first { $0.name == "À MACRO" }!); check(macro() == p.macro && store.project.patterns[2].ride == p.patterns[2].ride, "et revient avec elle"); try? Motifs.drop("À MACRO")
                }
                if b.browsing { click(.motifs) }; store.edit { $0 = was }; click(.pattern(0)); m.track(0); go()
            }
            // les mouvements
            do {
                let was = store.project, b = m.braid, k = b.bounds.width / BraidView.size.width, v = b.moves
                func q(_ s: MovesPanel.Spot, _ dx: CGFloat = 0.5, _ dy: CGFloat = 0.5) -> CGPoint { let r = MovesPanel.box(s); return b.convert(CGPoint(x: (r.minX + r.width * dx) * k, y: (r.minY + r.height * dy) * k), to: nil) }
                func tap(_ s: MovesPanel.Spot) { b.mouseDown(with: ev(.leftMouseDown, q(s))); b.mouseUp(with: ev(.leftMouseUp, q(s))); go() }
                check(MovesPanel.spots.allSatisfy { s in let r = MovesPanel.box(s); return v.at(CGPoint(x: r.midX, y: r.midY)) == s && CGRect(origin: .zero, size: BraidView.size).contains(r) }, "chaque bouton et réglage de l'écran des mouvements répond")
                if b.browsing { key(53) }; if tr_state().playing { click(.play); go() }
                store.edit { $0.song = Song(); $0.global[G.tempo] = 120; $0.patterns[0] = Factory.project.patterns[0]; $0.sounds[4][P.filter] = 0; $0.sounds[4][P.timbre] = 0.5 }; click(.pattern(0)); go(); m.track(4); store.undo.removeAllActions()
                let steps = lane(4).steps
                // au bouton, en enregistrant : on le tient deux mesures
                if !tr_state().rec { click(.rec) }; go(); click(.play); go()
                m.mouseDown(with: ev(.leftMouseDown, at(.dial(.param(P.filter)))))
                for i in 1...200 { m.mouseDragged(with: ev(.leftMouseDragged, at(.dial(.param(P.filter)), 0, CGFloat(i) * 0.35))); go() }
                m.mouseUp(with: ev(.leftMouseUp, at(.dial(.param(P.filter)), 0, 70))); go()
                var l = lane(4); var mo = l.motion[P.filter] ?? Motion()
                let had = (0..<stepCount).filter { mo.point($0) != nil }
                check(mo.length == 64 && (30...34).contains(had.count), "REC, et un bouton tourné pendant deux mesures : \(had.count) points")
                check(had.dropFirst(2).allSatisfy { mo.points[$0] < mo.points[$0 - 1] + 1e-4 } && mo.points[had.last ?? 0] < -0.5, "la ligne descend comme la main")
                check(store.project.sounds[4][P.filter] == 0 && l.steps == steps, "le bouton revient où il était, les pas n'ont pas bougé")
                store.undo.undo(); check(lane(4).motion.isEmpty, "⌘Z efface le geste d'un coup"); store.undo.redo(); check(lane(4).motion[P.filter] == mo, "et le rend")
                // un réglage des premiers : lui aussi fait une ligne, et plus des verrous
                m.mouseDown(with: ev(.leftMouseDown, at(.dial(.param(P.timbre))))); for i in 1...50 { m.mouseDragged(with: ev(.leftMouseDragged, at(.dial(.param(P.timbre)), 0, -CGFloat(i)))); go() }; m.mouseUp(with: ev(.leftMouseUp, at(.dial(.param(P.timbre))))); go()
                check(lane(4).motion[P.timbre] != nil && lane(4).steps == steps && lane(4).motion[P.filter] == mo, "TIMBRE aussi, sans toucher aux pas ni au FILTRE")
                m.mouseDown(with: ev(.leftMouseDown, at(.level(2), -20))); for i in 1...20 { m.mouseDragged(with: ev(.leftMouseDragged, at(.level(2), CGFloat(i)))); go() }; m.mouseUp(with: ev(.leftMouseUp, at(.level(2), 20))); go(); check(lane(2).motion[P.level] != nil, "un niveau glissé s'écrit sur sa piste"); m.track(4)
                // sans REC, rien ne s'écrit
                click(.rec); go(); l = lane(4); let t0 = store.project.sounds[4][P.drive]; drag(.dial(.param(P.drive)), 30); go(); check(lane(4) == l && store.project.sounds[4][P.drive] > t0, "sans REC, un bouton reste un bouton")
                click(.play); go(); click(.rec); go(); drag(.dial(.param(P.drive)), 30); go(); check(lane(4) == l, "REC à l'arrêt : rien ne s'écrit"); click(.rec); go()
                // à la souris
                click(.moves); check(b.open == .moves, "MOUVEMENTS : l'écran des lignes"); tap(.knob(P.moves.firstIndex(of: P.reverb)!)); check(v.param == P.reverb && lane(4).motion[P.reverb] == nil, "on y choisit RÉVERB")
                tap(.span(1)); b.mouseDown(with: ev(.leftMouseDown, q(.curve, 0.01, 0.88))); b.mouseDragged(with: ev(.leftMouseDragged, q(.curve, 0.5, 0.5))); b.mouseDragged(with: ev(.leftMouseDragged, q(.curve, 0.99, 0.17))); b.mouseUp(with: ev(.leftMouseUp, q(.curve, 0.99, 0.17))); go()
                mo = lane(4).motion[P.reverb] ?? Motion(); check(mo.length == 32 && (0..<32).allSatisfy { mo.point($0) != nil } && (1..<32).allSatisfy { mo.points[$0] > mo.points[$0 - 1] } && mo.points[31] > 0.9 && mo.points[0] < 0.1, "deux mesures dessinées d'un trait, du bas en haut")
                check(!store.open, "souris relâchée : le dessin est fini"); store.undo.undo(); check(lane(4).motion[P.reverb] == nil && lane(4).motion[P.filter] != nil, "⌘Z l'efface seul"); store.undo.redo()
                b.mouseDown(with: ev(.leftMouseDown, q(.curve, 0.3), .option)); b.mouseUp(with: ev(.leftMouseUp, q(.curve, 0.3), .option)); go(); check(lane(4).motion[P.reverb]?.point(9) == nil && lane(4).motion[P.reverb]?.point(10) != nil, "Option : un point s'efface")
                tap(.span(0)); check(lane(4).motion[P.reverb]?.length == 16, "1 MES : la ligne se raccourcit"); tap(.span(1)); check(lane(4).motion[P.reverb]?.point(31) != nil, "2 MES : la suite était gardée")
                tap(.wipe); check(lane(4).motion[P.reverb] == nil && lane(4).motion[P.filter] != nil, "EFFACER : celui-là seulement")
                // le motif gardé, varié, rechargé
                let moving = lane(4).motion; check(Vary.make(store.project, 0, dose: 2, tracks: Set(0..<trackCount), seed: 1).lanes[4].motion == moving, "une variation garde les mouvements")
                if ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] != nil {
                    check((try? Motifs.keep("QUI BOUGE", store.project, 0)) != nil && Motifs.mine.first { $0.name == "QUI BOUGE" } != nil, "un motif qui bouge se garde")
                    store.edit { $0.patterns[0] = Pattern() }; m.loadMotif(Motifs.mine.first { $0.name == "QUI BOUGE" }!); check(lane(4).motion == moving, "et revient avec ses mouvements"); try? Motifs.drop("QUI BOUGE")
                }
                tap(.wipeAll); check(lane(4).motion.isEmpty && lane(2).motion[P.level] != nil, "TOUT EFFACER : la piste, pas les autres")
                click(.moves); check(!b.browsing, "MOUVEMENTS de nouveau : la tresse revient"); store.edit { $0 = was }; m.track(0); go()
            }
            // croiser, la scène, le groove d'un WAV
            do {
                let was = store.project, b = m.braid, k = b.bounds.width / BraidView.size.width, whole = CGRect(origin: .zero, size: BraidView.size)
                func hit(_ r: CGRect, _ fx: CGFloat = 0.5, to gx: CGFloat? = nil, _ f: NSEvent.ModifierFlags = []) { let q = { (f: CGFloat) in b.convert(CGPoint(x: (r.minX + r.width * f) * k, y: r.midY * k), to: nil) }; b.mouseDown(with: ev(.leftMouseDown, q(fx), f)); if let g = gx { b.mouseDragged(with: ev(.leftMouseDragged, q(g))) }; b.mouseUp(with: ev(.leftMouseUp, q(gx ?? fx))); go() }
                check(CrossPanel.spots.allSatisfy { let r = CrossPanel.box($0); return whole.contains(r) && b.cross.at(CGPoint(x: r.midX, y: r.midY)) == $0 } && ScenePanel.spots.allSatisfy { let r = ScenePanel.box($0); return whole.contains(r) && b.stage.at(CGPoint(x: r.midX, y: r.midY)) == $0 }, "CROISER et LA SCÈNE : chaque touche répond")
                if b.browsing { key(53) }; if tr_state().playing { _ = tr_play(false); go() }; m.track(4); let pv = Presets.all.flatMap(\.presets).filter { $0.sound[P.engine] == 8 }; store.edit { $0.put(pv[0], on: 4); $0.macro = Macro() }; go(); let from = store.project
                click(.cross); check(b.open == .cross && b.cross.b == nil && b.cross.a.name == pv[0].name, "le départ est le son de la piste"); hit(CrossPanel.box(.pick(2))); check(b.cross.b?.name == pv[2].name && b.cross.x == 0.5 && store.project.labels[4] == "\(pv[0].name) × \(pv[2].name)", "l'autre choisi, on est à mi-chemin : \(store.project.labels[4])")
                hit(CrossPanel.box(.path), 0.5, to: 1); check(b.cross.x == 1 && pv[2].same(as: store.project.sounds[4]) && store.project.labels[4] == pv[2].name, "au bout, c'est l'autre son, exactement"); hit(CrossPanel.box(.path), 0.9, to: 0.3); check(b.cross.x > 0.2 && b.cross.x < 0.4 && store.project.sounds[4][P.level] == from.sounds[4][P.level], "et l'étoile revient en arrière")
                let held = store.project.sounds[4]; hit(CrossPanel.box(.swap)); check(zip(held, store.project.sounds[4]).allSatisfy { abs($0 - $1) < 1e-4 } && b.cross.a.name == pv[2].name, "ÉCHANGER : rien ne saute")
                hit(CrossPanel.box(.swap)); hit(CrossPanel.box(.macro)); let g = store.project; check(pv[0].same(as: g.sounds[4]) && !g.macro.aims.isEmpty && g.macro.aims.keys.allSatisfy { $0.t == 4 } && g.macro.aims.allSatisfy { a, v in a.p == P.level || v == pv[2].sound[a.p] || v == 0 }, "CONFIER À MACRO : \(g.macro.aims.count) boutons font le chemin")
                while store.project != from, store.undo.canUndo { store.undo.undo() }; check(store.project == from, "⌘Z jusqu'au départ"); b.cross.sync(); check(b.cross.x == 0 && b.cross.b != nil, "et l'étoile aussi")
                // LE FONDU : un autre oscillateur
                let other = Presets.all.flatMap(\.presets).first { $0.sound[P.engine] == 15 && $0.twin == nil }!; b.cross.b = other; hit(CrossPanel.box(.path), 0.1, to: 0.3)
                check(store.project.twins[4]?.to == other.sound && abs(store.project.sounds[4][P.blend] - b.cross.x) < 1e-5 && store.project.sounds[4][P.engine] == 8 && b.cross.x < 0.5, "deux oscillateurs sur la piste : \(store.project.labels[4])")
                m.turnParam(4, P.timbre, 0.77); let near = store.project; check(store.project.sounds[4][P.timbre] == 0.77 && store.project.twins[4]?.to[P.timbre] == other.sound[P.timbre], "TIMBRE règle le plus proche, le premier")
                hit(CrossPanel.box(.path), 0.3, to: 0.7); m.turnParam(4, P.timbre, 0.11); check(store.project.sounds[4][P.timbre] == 0.77 && store.project.twins[4]?.to[P.timbre] == 0.11, "puis le second, passé le milieu")
                m.turnParam(4, P.reverb, 0.6); b.cross.sync(); let rv = b.cross.x; hit(CrossPanel.box(.path), 0.7, to: 0.71); check(abs(store.project.sounds[4][P.reverb] - 0.6) < 0.05 && rv > 0.5, "un effet tourné en route tient quand l'étoile repart")
                hit(CrossPanel.box(.path), 0.7, to: 1); check(store.project.twins[4] == nil && store.project.sounds[4][P.engine] == 15 && store.project.sounds[4][P.blend] == 0 && store.project.sounds[4][P.timbre] == 0.11, "au bout : l'autre son seul, sans second oscillateur")
                while store.project != near, store.undo.canUndo { store.undo.undo() }; check(store.project == near, "⌘Z rend le fondu"); b.cross.sync(); check(b.cross.b?.name == other.name, "et l'écran aussi")
                hit(CrossPanel.box(.macro)); check(store.project.macro.aims[Aim(t: 4, p: P.blend)] == 1 && store.project.twins[4] != nil && store.project.sounds[4][P.blend] == 0, "CONFIER À MACRO : le fondu, et les deux sons restent")
                hit(CrossPanel.box(.path), 0.1, to: 1); check(store.project.twins[4] != nil, "même au bout, tant que MACRO s'en sert"); store.edit { $0.macro = Macro() }; hit(CrossPanel.box(.path), 0.9, to: 0.4)
                // en REC, le geste s'écrit
                store.edit { $0.song.on = false }; _ = tr_pattern(0, 0); _ = tr_rec(true); _ = tr_play(true); _ = render(0.2); go()
                let r = CrossPanel.box(.path), at = { (f: CGFloat) in b.convert(CGPoint(x: (r.minX + r.width * f) * k, y: r.midY * k), to: nil) }; b.mouseDown(with: ev(.leftMouseDown, at(0.4)))
                for i in 0..<10 { b.mouseDragged(with: ev(.leftMouseDragged, at(0.4 + CGFloat(i) * 0.05))); _ = render(0.1); go() }; b.mouseUp(with: ev(.leftMouseUp, at(0.85))); _ = render(0.2); go(); _ = tr_play(false); _ = tr_rec(false); _ = render(0.1); go()
                check(store.project.patterns[0].lanes[4].motion[P.blend]?.isEmpty == false && store.project.twins[4] != nil, "REC : glisser l'étoile écrit un mouvement de FONDU")
                store.change("Son") { $0.put(pv[1], on: 4) }; check(store.project.twins[4] == nil && store.project.sounds[4][P.blend] == 0, "un autre son sur la piste : le fondu s'en va"); store.edit { $0 = from }; click(.cross)
                // la scène
                store.edit { p in for t in 0..<trackCount { p.sounds[t][P.mute] = 0 }; p.song.on = false; p.scenes = [Scene?](repeating: nil, count: ScenePanel.slots) }; store.solo = []; _ = tr_pattern(0, 0); _ = tr_play(true); _ = render(0.3); go(); let bar = 240 / Double(store.project.global[G.tempo])
                click(.scene); hit(ScenePanel.box(.track(1))); hit(ScenePanel.box(.track(2))); check(store.project.sounds[1][P.mute] == 0 && b.stage.waiting().mutes == [1, 2], "deux pistes attendent la mesure"); _ = render(bar); go(); go()
                check(store.project.sounds.map { $0[P.mute] } == [0, 1, 1, 0, 0, 0, 0, 0] && b.stage.waiting().mutes == nil, "à la mesure, elles sont coupées, et le projet le sait")
                hit(ScenePanel.box(.slot(0))); check(store.project.scenes[0] == Scene(pattern: 0, mutes: [1, 2]), "une case vide garde la scène"); hit(ScenePanel.box(.all)); _ = render(bar); go(); go(); check(store.project.sounds.allSatisfy { $0[P.mute] == 0 }, "TOUT REMETTRE")
                hit(ScenePanel.box(.ready)); hit(ScenePanel.box(.pattern(1))); hit(ScenePanel.box(.track(0))); _ = render(bar); go(); check(tr_state().pattern == 0 && store.project.sounds[0][P.mute] == 0, "PRÉPARER : rien ne part"); hit(ScenePanel.box(.go)); _ = render(bar); go(); go(); check(tr_state().pattern == 1 && store.project.sounds[0][P.mute] == 1, "ENVOYER : le motif et la coupure")
                key(Face.digits[0], .shift); _ = render(bar); go(); go(); check(tr_state().pattern == 0 && store.project.sounds.map { $0[P.mute] } == [0, 1, 1, 0, 0, 0, 0, 0], "⇧1 : la scène A revient"); key(Face.digits[1]); check(b.stage.waiting().mutes == [2], "la touche 2 remet la piste 2"); hit(ScenePanel.box(.cancel)); _ = render(bar); go(); go(); check(store.project.sounds[1][P.mute] == 1, "ANNULER : elle reste coupée")
                hit(ScenePanel.box(.track(6))); key(Face.digits[0], .shift); hit(ScenePanel.box(.cancel)); hit(ScenePanel.box(.track(6))); click(.mute(0)); _ = render(bar); go(); go(); check(store.project.sounds[6][P.mute] == 1 && store.project.sounds[0][P.mute] == 1, "M pendant l'attente : les deux coupures tiennent"); click(.mute(0)); hit(ScenePanel.box(.track(6))); _ = render(bar); go(); go()
                // pendant qu'une main tient un bouton, la coupure n'interrompt pas son geste
                store.begin(); hit(ScenePanel.box(.track(5))); _ = render(bar); go(); go(); check(store.open && store.project.sounds[5][P.mute] == 1, "un bouton tenu reste tenu"); store.end("essai")
                store.solo = [3]; hit(ScenePanel.box(.track(4))); _ = render(bar); go(); go(); check(store.solo.isEmpty && (0..<trackCount).filter { store.project.sounds[$0][P.mute] < 0.5 } == [3, 4], "parti d'un solo : on entend les mêmes pistes, et celle qu'on ajoute")
                hit(ScenePanel.box(.slot(0)), 0.5, to: nil, .option); check(store.project.scenes[0] == nil, "⌥-clic : la scène s'efface"); _ = tr_play(false); go(); hit(ScenePanel.box(.track(0))); go(); check(store.project.sounds[0][P.mute] == 0, "à l'arrêt, tout de suite"); click(.scene)
                let w = Waves.get("tresse:BOUCLE BRISÉE")!, p0 = store.project; m.wearGroove(of: w, beats: w.count); check(store.project.patterns == p0.patterns && zip(store.project.sounds, p0.sounds).allSatisfy { a, b in a.indices.allSatisfy { Groove.keys.contains($0) || a[$0] == b[$0] } }, "le groove d'un WAV ne touche qu'au groove : \(m.saying ?? "")")
                // la scène enregistrée
                store.edit { p in p = was; p.song = Song(); for t in 0..<trackCount { p.sounds[t][P.mute] = 0 } }; store.solo = []; _ = tr_pattern(0, 0); go(); let first = store.project
                click(.scene); hit(ScenePanel.box(.record)); check(b.stage.recording() == 0 && !tr_state().playing, "prêt, l'enregistrement attend la lecture"); _ = tr_play(true)
                /// Une mesure, image par image, comme l'écran.
                func bars(_ n: Double) { let to = tr_clock_now().start + tr_state().pos + n * 16; while tr_clock_now().start + tr_state().pos < to { _ = render(0.02); go() } }
                bars(1.3); hit(ScenePanel.box(.track(1))); bars(1); hit(ScenePanel.box(.pattern(1))); bars(1); hit(ScenePanel.box(.all)); bars(1.4); check(b.stage.recording() == 5, "cinq mesures comptées : \(b.stage.recording() ?? -1)")
                hit(ScenePanel.box(.record)); go(); let song = store.project.song, heard = song.parts.flatMap { q in (0..<(q.bars > 0 ? q.bars : q.turns * store.project.patterns[q.pattern].longest / 16)).map { _ in "\(q.pattern)\(q.mutes.sorted())" } }
                check(Array(heard.prefix(4)) == ["0[]", "0[]", "0[1]", "1[1]"] && heard.last == "1[]" && song.on && !tr_state().playing && b.open == .song, "jouée, arrêtée, rangée dans MORCEAU : \(heard)")
                check(store.project.sounds[1][P.mute] == 0, "les coupures sont dans les parties, plus sur les pistes"); store.undo.undo(); check(store.project.song == first.song, "⌘Z : l'ancien morceau"); if b.browsing { key(53) }
                store.edit { $0 = was }; store.solo = []; m.track(0); _ = tr_pattern(0, 0); go()
            }
            // rattraper, refondre
            do {
                let was = store.project, b = m.braid, k = b.bounds.width / BraidView.size.width
                func hit(_ r: CGRect, _ fx: CGFloat = 0.5, to gx: CGFloat? = nil) { let q = { (f: CGFloat) in b.convert(CGPoint(x: (r.minX + r.width * f) * k, y: r.midY * k), to: nil) }; b.mouseDown(with: ev(.leftMouseDown, q(fx))); if let g = gx { b.mouseDragged(with: ev(.leftMouseDragged, q(g))) }; b.mouseUp(with: ev(.leftMouseUp, q(gx ?? fx))); go() }
                func wide(_ r: CGRect) -> Bool { CGRect(origin: .zero, size: BraidView.size).contains(r) }
                check(RecallPanel.spots.allSatisfy { let r = RecallPanel.box($0); return wide(r) && b.recall.at(CGPoint(x: r.midX, y: r.midY)) == $0 } && MeltPanel.spots.allSatisfy { let r = MeltPanel.box($0); return wide(r) && b.melt.at(CGPoint(x: r.midX, y: r.midY)) == $0 }, "RATTRAPER et REFONDRE : chaque touche des deux écrans répond")
                if b.browsing { key(53) }; if tr_state().playing { _ = tr_play(false); go() }; _ = render(3); go(); b.recall.memory.forget(); m.recallNow(); check(store.project == was, "rien joué : rien ne change"); let q = Int(tr_state().pattern)
                func play(_ n: [Int], _ t: Int32) { for x in n { _ = tr_note(t, Int32(x), 90); _ = render(0.1); _ = tr_note(t, Int32(x), 0); _ = render(0.15); go() } }
                m.track(5); play([60, 62, 64, 65, 67, 69], 5); m.recallNow(); let l = store.project.patterns[q].lanes[5]; check(l.steps.filter(\.on).map(\.note) == [60, 62, 64, 65, 67, 69] && !b.browsing, "⌘Y : la phrase est dans le motif, sans écran"); store.undo.undo(); check(store.project == was, "et ça s'annule")
                _ = render(3); play([50, 52], 6); click(.recall); check(b.open == .recall && b.recall.phrase?.notes.count == 2, "l'écran montre la dernière phrase"); hit(RecallPanel.box(.before)); check(b.recall.phrase?.notes.count == 6, "◀ : celle d'avant")
                hit(RecallPanel.box(.bars(2))); check(b.recall.window.bars == 4, "quatre mesures"); hit(RecallPanel.box(.put)); check(store.project.patterns[q].lanes[5].length == 64 && m.track == 5, "POSER : sur sa piste, qui devient la piste choisie"); store.undo.undo()
                click(.recall); check(!b.browsing, "RATTRAPER de nouveau : la tresse revient")
                // refondre, pour de vrai : une seconde Tresse
                store.edit { p in p.patterns[q].lanes[5] = Lane(); for i in [0, 3, 6, 10] { p.patterns[q].lanes[5].steps[i] = Step(on: true, note: 57 + i) }; p.sounds[5][P.mute] = 0 }; go(); let before = store.project
                click(.melt); check(b.open == .melt && b.melt.order.from == [5], "REFONDRE : la piste choisie est prête à fondre"); hit(MeltPanel.box(.to(6))); hit(MeltPanel.box(.bars(0))); check(b.melt.order == Melt.Order(from: [5], to: 6, bars: 1, pattern: q), "vers la piste 7, une mesure")
                hit(MeltPanel.box(.go)); check(b.melt.busy, "ça fond"); let end = Date(timeIntervalSinceNow: 30); while b.melt.busy, Date() < end { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.02)) }; go()
                let p = store.project; check(!b.melt.busy && Int(p.sounds[6][P.engine]) == Waves.engine && p.waves[6].hasPrefix("FONTE") && p.patterns[q].lanes[5].isEmpty && p.patterns[q].lanes[6].steps[0].on && b.open == .wav && m.track == 6, "le WAV est sur la piste 7, l'écran WAV s'ouvre : \(p.waves[6])")
                store.undo.undo(); check(store.project == before, "⌘Z : tout revient"); if b.browsing { click(.wav) }; store.edit { $0 = was }; m.track(0); go()
            }
            // le groove
            do {
                let was = store.project, b = m.braid, k = b.bounds.width / BraidView.size.width
                func q(_ s: GroovePanel.Spot, _ dx: CGFloat = 0) -> CGPoint { let r = GroovePanel.box(s); return b.convert(CGPoint(x: (r.midX + dx) * k, y: r.midY * k), to: nil) }
                func pull(_ s: GroovePanel.Spot, _ dx: CGFloat, _ f: NSEvent.ModifierFlags = []) { b.mouseDown(with: ev(.leftMouseDown, q(s), f)); if dx != 0 { b.mouseDragged(with: ev(.leftMouseDragged, q(s, dx), f)) }; b.mouseUp(with: ev(.leftMouseUp, q(s, dx), f)); go() }
                check(GroovePanel.spots.allSatisfy { s in let r = GroovePanel.box(s); return b.groove.at(CGPoint(x: r.midX, y: r.midY)) == s && CGRect(origin: .zero, size: BraidView.size).contains(r) }, "GROOVE : chaque réglette répond")
                if b.browsing { key(53) }; click(.groove); check(b.open == .groove, "la touche ouvre l'écran")
                store.edit { Groove.wear(0, &$0) }; pull(.strong(3), 25); var s = store.project.sounds[3]; check(abs(s[P.push] - Float(25 / 126 / CGFloat(TR_LEAN))) < 0.02 && m.track == 3 && s[P.sway] == 0, String(format: "tirer la première pastille : toute la piste traîne (%.2f)", s[P.push]))
                pull(.weak(3), 400); s = store.project.sounds[3]; check(s[P.sway] == 1, "la seconde : un pas sur deux, et elle s'arrête au bout"); pull(.human(3), 200); check(store.project.sounds[3][P.human] == 1, "la main humaine, à fond")
                check(Groove.keys.allSatisfy { store.project.sounds[2][$0] == 0 }, "la piste d'à côté n'a pas bougé")
                store.undo.undo(); check(store.project.sounds[3][P.human] == 0, "ça s'annule"); pull(.weak(3), 0, .option); check(store.project.sounds[3][P.sway] == 0, "⌥-clic : retour à zéro")
                let plain = store.project.patterns; for i in Groove.all.indices.reversed() { pull(.ready(i), 0); check(Groove.worn(store.project) == i, Groove.all[i].name) }; check(store.project.patterns == plain, "aucun motif n'a changé")
                click(.groove); check(!b.browsing, "GROOVE de nouveau : la tresse revient"); store.edit { $0 = was }; m.track(0); go()
            }
            // les LFO
            do {
                let was = store.project, b = m.braid, k = b.bounds.width / BraidView.size.width
                func q(_ s: LfoPanel.Spot, _ dx: CGFloat = 0.5, _ dy: CGFloat = 0.5) -> CGPoint { let r = LfoPanel.box(s); return b.convert(CGPoint(x: (r.minX + r.width * dx) * k, y: (r.minY + r.height * dy) * k), to: nil) }
                func tap(_ s: LfoPanel.Spot) { b.mouseDown(with: ev(.leftMouseDown, q(s))); b.mouseUp(with: ev(.leftMouseUp, q(s))); go() }
                check(LfoPanel.spots.allSatisfy { s in let r = LfoPanel.box(s); return b.lfo.at(CGPoint(x: r.midX, y: r.midY)) == s && CGRect(origin: .zero, size: BraidView.size).contains(r) }, "chaque forme, but et vitesse de l'écran répond")
                if b.browsing { key(53) }; m.track(5); click(.lfo); check(b.open == .lfo, "LFO : l'écran des deux courbes")
                for l in 0..<2 {
                    let c = P.lfos[l]; tap(.shape(l, 5)); tap(.dest(l, 6)); tap(.rate(l, 0)); var s = store.project.sounds[5]
                    check(s[c.shape] == 5 && s[c.dest] == 6 && Say.param(c.rate, s[c.rate], engine: 8) == "16 MES", "LFO \(l + 1) : hasard par paliers, PAN, 16 mesures"); tap(.rate(l, 12)); s = store.project.sounds[5]; check(Say.param(c.rate, s[c.rate], engine: 8) == "1/32", "jusqu'à 1/32")
                    store.edit { $0.sounds[5][c.amt] = 0 }; b.mouseDown(with: ev(.leftMouseDown, q(.curve(l), 0.5, 0.8))); b.mouseDragged(with: ev(.leftMouseDragged, q(.curve(l), 0.5, 0.35))); b.mouseUp(with: ev(.leftMouseUp, q(.curve(l), 0.5, 0.35)))
                    let f = store.project.sounds[5][c.amt]; check(f > 0.4 && f < 0.6, String(format: "tirer la courbe règle la force : %.2f", f))
                    b.mouseDown(with: ev(.leftMouseDown, q(.force(l), 0.6))); b.mouseDragged(with: ev(.leftMouseDragged, q(.force(l), 1))); b.mouseUp(with: ev(.leftMouseUp, q(.force(l), 1))); check(store.project.sounds[5][c.amt] == 1, "la glissière va jusqu'au bout")
                }
                store.undo.undo(); check(store.project.sounds[5][P.lfo2Amt] != 1, "et ça s'annule")
                click(.lfo); check(!b.browsing, "LFO de nouveau : la tresse revient"); store.edit { $0 = was }; m.track(0); go()
            }
            // le contrôleur MIDI
            do {
                let was = store.project, r = m.remote
                func cc(_ n: Int, _ v: Int, _ c: Int = 0) { r.receive(c, n, v) }
                func rest() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6)) }
                func sound(_ t: Int, _ p: Int) -> Float { store.project.sounds[t][p] }
                var now = 1000.0
                func link(_ z: Zone, _ n: Int, _ c: Int = 0) { click(z); now += 1; r.receive(c, n, 64, at: now) }
                if tr_state().playing { click(.play); go() }
                m.track(0); store.edit { for t in 0..<8 { $0.sounds[t][P.timbre] = 0.3; $0.sounds[t][P.level] = 0.5; $0.sounds[t][P.filter] = 0; $0.sounds[t][P.mute] = 0; $0.sounds[t][P.hold] = 0 }; $0.global[G.tempo] = 120 }
                let before = store.project
                m.toggleLearning(); check(r.learning && r.links.isEmpty, "relier un contrôleur : la façade attend")
                click(.dial(.param(P.timbre))); r.receive(0, 74, 10, at: now); click(.dial(.param(P.morph))); r.receive(0, 74, 12, at: now + 0.1)
                check(r.links == [Link(channel: 0, cc: 74, zone: .dial(.param(P.timbre)))] && r.target == .dial(.param(P.morph)), "cliquer TIMBRE, tourner : relié ; le bouton qui finit sa course ne prend pas le suivant")
                r.receive(0, 75, 12, at: now + 0.2)
                link(.level(2), 7, 2); link(.mute(3), 20); link(.hold(0), 64); link(.play, 21); link(.tempo, 22); link(.dial(.param(P.filter)), 76); link(.pattern(2), 23); link(.track(5), 24); link(.dial(.param(P.hold)), 25)
                click(.engine(3)); check(r.target == nil && store.project == before, "relier ne change rien à la musique, et un moteur ne se relie pas")
                key(53); check(!r.learning && r.links.count == 11, "Échap : fini, onze liaisons")
                cc(74, 127); check(sound(0, P.timbre) == 0.3, "loin de la valeur : le bouton attend, rien ne saute")
                cc(74, 60); cc(74, 30); check(abs(sound(0, P.timbre) - 30 / 127) < 0.001, "il passe par la valeur : il la prend"); cc(74, 90); check(abs(sound(0, P.timbre) - 90 / 127) < 0.001, "et la garde, même tourné vite")
                m.track(1); cc(74, 91); check(sound(1, P.timbre) == 0.3 && abs(sound(0, P.timbre) - 90 / 127) < 0.001, "autre piste : il attend de nouveau"); cc(74, 20); check(abs(sound(1, P.timbre) - 20 / 127) < 0.001, "puis règle celle-là")
                rest(); let t1 = sound(1, P.timbre); store.undo.undo(); check(sound(1, P.timbre) == 0.3 && t1 != 0.3, "tout le geste s'annule d'un coup"); store.undo.redo()
                cc(7, 64, 2); check(abs(sound(2, P.level) - 64 / 127) < 0.001 && m.currentTrack == 1, "niveau de la piste 3, sans la choisir"); cc(7, 127); check(abs(sound(2, P.level) - 64 / 127) < 0.001, "le même numéro sur un autre canal ne fait rien")
                cc(76, 64); check(sound(1, P.filter) == 0, "64 : le milieu juste d'un FILTRE"); cc(76, 0); check(sound(1, P.filter) == -1, "0 : tout à gauche")
                cc(22, 51); check(store.project.global[G.tempo] == 120, "TEMPO, au battement près : \(store.project.global[G.tempo])"); cc(22, 52); check(store.project.global[G.tempo] == 122, "puis il suit")
                cc(20, 127); cc(20, 0); check(sound(3, P.mute) == 1, "une touche : MUET, une pression"); cc(20, 127); cc(20, 0); check(sound(3, P.mute) == 0, "une autre : il joue")
                r.change(.mute(3)) { $0.other = true }; cc(20, 127); cc(20, 127); check(sound(3, P.mute) == 1, "touche à bascule : 127, muet"); cc(20, 0); check(sound(3, P.mute) == 0, "0, il joue")
                cc(64, 127); check(m.holds(0), "FILL tenu au pied"); cc(64, 0); check(!m.holds(0), "et lâché")
                cc(25, 127); cc(25, 0); check(sound(1, P.hold) == 1, "TENUE")
                cc(21, 127); go(); check(tr_state().playing, "LECTURE"); cc(21, 0); go(); check(tr_state().playing, "relâcher ne l'arrête pas"); cc(21, 127); go(); check(!tr_state().playing, "de nouveau : arrêt"); cc(21, 0)
                cc(23, 127); cc(23, 0); go(); check(tr_state().pattern == 2, "MOTIF 3"); cc(24, 127); cc(24, 0); check(m.currentTrack == 5, "PISTE 6")
                r.change(.dial(.param(P.timbre))) { $0.track = 0; $0.other = true }
                let t0 = sound(0, P.timbre); cc(74, 3); cc(74, 127); check(abs(sound(0, P.timbre) - t0 - 2 / 128) < 0.001 && sound(5, P.timbre) == 0.3, "bouton sans fin, toujours la piste 1 : trois crans, puis un en arrière")
                r.soft = false; cc(75, 127); check(sound(5, P.morph) == 1, "sans attente : il saute tout de suite")
                let again = Remote(); again.load(); check(again.links == r.links && !again.soft, "les liaisons se relisent sur le disque")
                m.toggleLearning(); link(.dial(.param(P.decay)), 75); check(r.links.count == 11 && r.link(.dial(.param(P.morph))) == nil && r.link(.dial(.param(P.decay)))?.cc == 75, "un bouton ne règle qu'une chose : la dernière"); m.toggleLearning()
                r.forgetAll(); r.soft = true; rest(); store.edit { $0 = was }; m.track(0); click(.pattern(0)); go()
            }
            // le morceau
            do {
                let was = store.project, b = m.braid, k = b.bounds.width / BraidView.size.width
                func tape(_ t: NSEvent.EventType, _ q: CGPoint) -> NSEvent { ev(t, b.convert(CGPoint(x: q.x * k, y: q.y * k), to: nil)) }
                func tap(_ s: SongPanel.Spot) { let r = b.song.box(s), q = CGPoint(x: r.midX, y: s == .part(0) || s == .part(1) || s == .part(2) ? r.minY + 45 : r.midY); b.mouseDown(with: tape(.leftMouseDown, q)); b.mouseUp(with: tape(.leftMouseUp, q)); go() }
                func see() { m.tick(); m.tick(); b.layoutSubtreeIfNeeded(); if let i = b.bitmapImageRepForCachingDisplay(in: b.bounds) { b.cacheDisplay(in: b.bounds, to: i) } }
                if tr_state().playing { click(.play); go() }
                store.edit { $0.song = Song(); $0.global[G.tempo] = 120 }; click(.pattern(0)); go(); click(.song); see(); check(b.open == .song, "MORCEAU : l'écran des parties")
                tap(.add); click(.pattern(1)); go(); see(); tap(.add); tap(.add)
                check(store.project.song.parts.map(\.pattern) == [0, 1, 1], "+ : ajoute le motif affiché")
                let t0 = store.project.song.parts[0].turns; tap(.more(0)); tap(.less(1)); tap(.mute(0, 3))
                check(store.project.song.parts[0].turns == t0 + 1 && store.project.song.parts[1].turns == max(1, store.project.song.parts[1].turns) && store.project.song.parts[0].mutes == [3], "tours et pistes muettes, partie par partie")
                let from = b.song.card(0), to = b.song.card(2), q = CGPoint(x: from.midX, y: from.minY + 45), z = CGPoint(x: to.maxX + 2, y: to.midY)
                b.mouseDown(with: tape(.leftMouseDown, q)); b.mouseDragged(with: tape(.leftMouseDragged, z)); see(); b.mouseUp(with: tape(.leftMouseUp, z)); go()
                check(store.project.song.parts.map(\.pattern) == [1, 1, 0] && store.project.song.parts[2].mutes == [3], "tirer une partie la déplace, avec ses réglages")
                store.undo.undo(); check(store.project.song.parts.map(\.pattern) == [0, 1, 1], "et ça s'annule")
                store.edit { $0.song.parts = [SongPart(pattern: 0, turns: 1, mutes: [3]), SongPart(pattern: 1, turns: 1)] }; tap(.on)
                check((try? Project(data: store.project.encoded())) == store.project && store.project.song.on, "gardé dans le fichier")
                let had = Set(((try? FileManager.default.contentsOfDirectory(atPath: Recorder.folder.path)) ?? []))
                tap(.record); settle(); _ = render(1); m.tick(); check(tr_state().song == 0 && m.recorder.busy, "PRISE DU MORCEAU : il part du début et s'enregistre"); see()
                let bars = (store.project.songSteps + 15) / 16; _ = render(Double(bars) * 2 + 1); settle(0.5)
                let new = Set(((try? FileManager.default.contentsOfDirectory(atPath: Recorder.folder.path)) ?? [])).subtracting(had)
                check(!m.recorder.busy && !tr_state().playing && new.count == 1 && new.first!.contains("\(bars) mes"), "et la prise fait tout le morceau : \(new)")
                click(.play); go(); click(.pattern(3)); go(); check(!store.project.song.on && tr_state().playing, "un motif choisi en pleine lecture reprend la main"); click(.play); go()
                click(.song); check(!b.browsing, "MORCEAU de nouveau : la tresse revient"); store.edit { $0 = was }; click(.pattern(0)); go(); click(.shelf)
            }
            m.track(0); store.edit { $0.patterns[Int(tr_state().pattern)].lanes[0].steps[1].on = true }; go(); right(.pad(0, 1)); click(.when)
            let kept = (try? store.project.encoded()).flatMap { try? Project(data: $0) }
            check(store.project.patterns[Int(tr_state().pattern)].lanes[0].steps[1].when == 1 && kept == store.project, "QUE EN FILL : réglé sur le pas choisi, et gardé dans le fichier"); right(.pad(0, 1))
            store.edit { $0 = before }; go()
            click(.shelf); check(!m.braid.browsing, "ÉTAGÈRE de nouveau : la tresse revient")
            store.edit { $0.global[G.tempo] = 130 }; click(.pattern(4)); go()
        }
        // l'arpégiateur
        do {
            let was = store.project
            m.track(5); click(.arp); check(m.braid.open == .arp, "ARP : ses réglages s'ouvrent")
            func at(_ s: ArpPanel.Spot) { let b = (ArpPanel.fixed + ArpPanel.orders + ArpPanel.chords + ArpPanel.dirs).first { $0.0 == s }!.1; m.braid.tap(CGRect(x: b.midX, y: b.midY, width: 0, height: 0)) }
            at(.on); at(.order(2)); at(.chord(8)); at(.rate(5)); at(.octave(3)); at(.latch)
            let a = store.project.arps[5]; check(a.on && a[A.order] == 2 && a[A.chord] == 8 && a[A.rate] == 5 && a[A.octaves] == 3 && a[A.latch] == 1 && (0..<8).allSatisfy { $0 == 5 || store.project.arps[$0] == Arp() }, "chaque touche règle la piste choisie, et elle seule")
            m.track(0); click(.arp, .shift); check(store.project.arps[0].on && store.project.arps[0][A.steps] == 0, "ARP allumé sur le kick : ses pas restent tels quels")
            m.track(5)
            at(.after); check(store.project.arps[5].name == "Montée", "› : le premier motif d'Arpège"); at(.before); check(store.project.arps[5].motif.isEmpty, "‹ : retour à TOUT DROIT")
            at(.mode(1)); at(.dir(2)); check(store.project.arps[5][A.dir] == 2, "TRANSPOSÉ : le sens"); at(.mode(0))
            go(); click(.key(9)); go(); _ = render(1); go(); check(withUnsafeBytes(of: tr_state().note) { $0.bindMemory(to: Int32.self)[5] } >= 0, "une touche, et l'arpège tourne")
            click(.arp); for _ in 0..<40 where store.project.arps != was.arps { store.undo.undo() }
            check(store.project.arps == was.arps, "annuler rend tout"); go(); store.edit { $0 = was }; go()
        }
        // les motifs
        let before = store.project
        click(.motifs); go(); check(m.braid.open == .motifs && m.braid.withKit, "MOTIFS : le catalogue s'ouvre, avec les sons")
        m.braid.tap(CGRect(x: 480, y: 14, width: 0, height: 0)); check(!m.braid.withKit, "le bouton : NOTES SEULES")
        m.braid.family = 0; m.braid.tap(m.braid.cell(0)); go()
        let house = Motifs.families[0].motifs[0]
        check(store.project.patterns[4].lanes[0].steps[0].on && !store.project.patterns[4].lanes[4].isEmpty && store.project.sounds == before.sounds && store.project.global == before.global, "un ensemble écrit les huit pistes sans toucher aux sons")
        check((0..<patternCount).allSatisfy { $0 == 4 || store.project.patterns[$0] == before.patterns[$0] }, "et sans toucher aux autres motifs")
        store.undo.undo(); check(store.project == before, "annuler rend tout")
        m.braid.tap(CGRect(x: 480, y: 14, width: 0, height: 0)); check(m.braid.withKit, "le bouton : AVEC SONS ET TEMPO")
        m.braid.tap(m.braid.cell(0)); check(store.project.global[G.tempo] == house.tempo && store.project.labels == house.kit!.map(\.name), "les sons et le tempo suivent (\(Int(store.project.global[G.tempo])) BPM)")
        check((0..<trackCount).allSatisfy { store.project.sounds[$0][P.level] == house.kit![$0].sound[P.level] && store.project.sounds[$0][P.mute] == before.sounds[$0][P.mute] }, "et l'équilibre aussi, sans toucher aux muets")
        m.track(4); m.braid.family = 5; let others = store.project.patterns[4].lanes; m.braid.tap(m.braid.cell(0))
        check(lane(4, 4) == Motifs.families[5].motifs[0].parts[0]!.fitted(engine: Int(store.project.sounds[4][P.engine]), root: 0) && (0..<8).allSatisfy { $0 == 4 || lane($0, 4) == others[$0] }, "une partie ne change que sa piste")
        check(store.project.labels[4] == Motifs.families[5].motifs[0].kit![0].name && (0..<8).allSatisfy { $0 == 4 || store.project.sounds[$0] == house.kit![$0].mixed(to: store.project.sounds[$0]) }, "avec le son de son style, \(store.project.labels[4]), sans toucher aux sept autres")
        m.next(1); check(lane(4, 4).steps[1].note == Motifs.families[5].motifs[1].parts[0]!.lane.steps[1].note, "⌘↓ : la partie suivante")
        m.track(3); m.braid.family = 4; let percs = Motifs.families[4].motifs.count; m.braid.tap(m.braid.cell(0)); let root = Presets.families[3].presets.first { $0.name == store.project.labels[3] }!.root
        for _ in 0..<(percs * 3) { m.next(1) }
        m.braid.tap(m.braid.cell(0)); check(lane(3, 4).steps[0].note == root, "trois tours de percussions : la hauteur ne dérive pas")
        if ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] != nil {
            check((try? Motifs.keep("ESSAI/1", store.project, 4)) != nil && Motifs.mine.count == 1, "garder un motif")
            let was = store.project; m.braid.family = Motifs.families.count
            store.change("vide") { $0.patterns[4] = Pattern() }; m.braid.tap(m.braid.cell(0))
            check(store.project.patterns[4] == was.patterns[4] && store.project.sounds == was.sounds, "il revient à l'identique, sons compris")
            check((try? Motifs.drop(Motifs.mine[0].name)) != nil && Motifs.mine.isEmpty, "et s'efface")
        }
        if ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] != nil {
            // la vraie fenêtre de nom : on y tape, puis on clique
            func dialog(_ typed: String?, _ clicks: [String], _ f: () -> Void) -> Int {
                var left = clicks, seen = 0
                let t = Timer(timeInterval: 0.05, repeats: true) { _ in
                    guard let w = NSApp.modalWindow, let c = w.contentView, let title = left.first else { return }
                    func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
                    if seen == 0, let x = typed, let field = all(c).compactMap({ $0 as? NSTextField }).first(where: \.isEditable) { field.stringValue = x }
                    guard let b = all(c).compactMap({ $0 as? NSButton }).first(where: { $0.title == title }) else { return }
                    left.removeFirst(); seen += 1; b.performClick(nil)
                }
                RunLoop.main.add(t, forMode: .common); f(); t.invalidate()
                return seen
            }
            m.track(2); store.change("libre") { $0.labels[2] = ""; $0.sounds[2][P.timbre] = 0.77 }
            check(dialog("", ["Garder"]) { m.keepSound() } == 1 && Presets.mine.map(\.name) == ["MON SON 1"] && store.project.labels[2] == "MON SON 1", "garder un son libre sans rien taper : il s'appelle MON SON 1")
            _ = dialog("basse à moi", ["Garder"]) { m.keepSound() }; check(Presets.mine.map(\.name) == ["MON SON 1", "BASSE À MOI"], "avec un nom : BASSE À MOI")
            store.change("t") { $0.sounds[2][P.timbre] = 0.11 }
            _ = dialog("BASSE À MOI", ["Garder", "Annuler"]) { m.keepSound() }; check(Presets.mine[1].sound[P.timbre] == 0.77, "nom déjà pris, Annuler : l'ancien reste")
            _ = dialog("BASSE À MOI", ["Garder", "Remplacer"]) { m.keepSound() }; check(Presets.mine.count == 2 && Presets.mine[1].sound[P.timbre] == 0.11, "Remplacer : il change")
            _ = dialog(nil, ["Annuler"]) { m.keepMotif() }; check(Motifs.mine.isEmpty, "Annuler ne garde rien")
            _ = dialog(nil, ["Garder"]) { m.keepMotif() }; check(Motifs.mine.map(\.name) == ["MON MOTIF 1"] && Motifs.mine[0].whole, "garder le motif : MON MOTIF 1")
            m.track(4); let tune = lane(4, 4)
            m.braid.family = 5; _ = dialog("", ["Garder"]) { m.braid.tap(CGRect(x: 323, y: 14, width: 0, height: 0)) }
            check(Motifs.mine.map(\.name) == ["MON MOTIF 1", "MA PISTE 1"] && !Motifs.mine[1].whole && m.braid.family == Motifs.families.count, "le bouton GARDER LA PISTE : MA PISTE 1, et le catalogue montre LES TIENS")
            do {        // un motif revient entier : arpégiateurs et gamme compris
                store.edit { $0.arps[4][A.on] = 1; $0.arps[4][A.order] = 3; $0.arps[6][A.on] = 1; $0.scale = Scale(on: true, root: 1, mode: 14); $0.song = Song(parts: [SongPart()]) }
                let full = store.project, q = Int(tr_state().pattern); m.braid.family = 5
                _ = dialog("ENTIER", ["Garder"]) { m.braid.tap(CGRect(x: 630, y: 14, width: 0, height: 0)) }; check(Motifs.mine.contains { $0.name == "ENTIER" && $0.whole }, "GARDER LE MOTIF, depuis n'importe quel onglet")
                store.edit { $0.arps = Project().arps; $0.scale = Scale(); $0.patterns[q] = Pattern(); $0.sounds[4][P.timbre] = 0.02 }
                m.braid.withKit = true; m.loadMotif(Motifs.mine.first { $0.name == "ENTIER" }!)
                check(store.project == full, "il revient à l'identique : notes, sons, arpégiateurs, gamme")
                store.edit { $0.patterns[q].lanes[4].steps[3] = Step(on: true, note: 50) }
                _ = dialog(nil, ["Garder", "Remplacer"]) { m.keepMotif() }; check(Motifs.mine.filter { $0.name.hasPrefix("ENTIER") }.count == 1 && Motifs.mine.first { $0.name == "ENTIER" }!.parts[4]!.lane.steps[3].note == 50, "le garder de nouveau propose son nom, et le met à jour")
                store.edit { $0.arps = Project().arps; $0.scale = Scale(); $0.song = Song() }; try? Motifs.drop("ENTIER")
            }
            Presets.load(); Motifs.load(); check(Presets.mine.count == 2 && Motifs.mine.count == 2, "tout se relit du disque")
            m.track(6); m.braid.tap(m.braid.cell(1)); check(lane(6, 4) == tune, "la piste gardée se pose sur une autre")
            // garder une macro
            do {
                let b = m.braid, v = b.macro, k = b.bounds.width / BraidView.size.width, was = store.project
                func tap(_ s: MacroPanel.Spot) { let r = v.box(s), q = b.convert(CGPoint(x: r.midX * k, y: r.midY * k), to: nil); b.mouseDown(with: ev(.leftMouseDown, q)); b.mouseUp(with: ev(.leftMouseUp, q)); go() }
                check(Macros.mine.isEmpty, "aucune macro à toi au départ"); if b.open != .macro || !b.browsing { click(.macro) }
                tap(.clear); tap(.keep); check(Macros.mine.isEmpty && NSApp.modalWindow == nil, "GARDER sans rien de visé : rien"); tap(.recipe(1)); tap(.spring)
                _ = dialog(nil, ["Annuler"]) { tap(.keep) }; check(Macros.mine.isEmpty, "Annuler ne garde rien")
                _ = dialog(nil, ["Garder"]) { tap(.keep) }; let first = store.project.macro; check(Macros.mine == [first] && first.name == "NOYADE 1" && first.spring, "GARDER : NOYADE 1, avec REVIENT, et l'écran montre LES TIENNES"); check(v.spots.contains(.mine(0)) && !v.spots.contains(.recipe(0)), "à la place des douze")
                let a = (0...trackCount).flatMap { v.row($0) }.first ?? Aim(t: 0, p: 0); store.edit { $0.macro.aims[a] = nil; $0.macro.touch() }; check(store.project.macro.name == "NOYADE 1 *", "retouchée, elle prend une étoile")
                tap(.mine(0)); check(store.project.macro == first, "un clic la rend telle que gardée")
                store.edit { $0.macro.aims[a] = nil; $0.macro.touch() }; _ = dialog(nil, ["Garder", "Remplacer"]) { tap(.keep) }; check(Macros.mine.count == 1 && Macros.mine[0].aims[a] == nil && Macros.mine[0].name == "NOYADE 1", "regardée sous son nom, elle se met à jour")
                store.edit { $0 = Factory.project }; tap(.mine(0)); check(store.project.macro == Macros.mine[0], "elle sert dans un autre projet"); store.undo.undo(); check(store.project.macro.aims.isEmpty, "et ⌘Z la retire"); tap(.mine(0))
                for i in 1...12 { try? Macros.keep("VAGUE \(i)", first) }; Macros.load(); check(Macros.mine.count == 13 && Macros.mine.last?.name == "VAGUE 12", "treize, relues du disque")
                tap(.shelf); check(v.spots.contains(.mine(12)) && !v.spots.contains(.mine(0)), "la treizième est en page 2"); check(v.spots.allSatisfy { let r = v.box($0); return v.at(CGPoint(x: r.midX, y: r.midY)) == $0 }, "chaque touche répond"); tap(.shelf); check(v.spots.contains(.recipe(0)), "puis retour aux douze")
                for n in Macros.mine.map(\.name) { try? Macros.drop(n) }; check(Macros.mine.isEmpty && store.project.macro.name == "NOYADE 1" && !store.project.macro.aims.isEmpty, "effacées du disque, celle du projet reste")
                click(.macro); store.edit { $0 = was }; go()
            }
            for n in Motifs.mine.map(\.name) { try? Motifs.drop(n) }; for n in Presets.mine.map(\.name) { try? Presets.drop(n) }
            check(Motifs.mine.isEmpty && Presets.mine.isEmpty, "et tout s'efface")
        }
        key(53); check(!m.braid.browsing, "Échap : la tresse revient")
        m.track(1); click(.play); go()
        click(.rec); go(); click(.key(4)); go(); go(); check(!lane(1, 4).isEmpty, "REC : la note jouée s'écrit dans le motif 5")
        click(.play); go(); check(!tr_state().playing, "arrêt")
        do {
            print("— les WAV, à la souris")
            tr_boot(); store.replace(Project()); m.reset(); if let c = m.braid.open { _ = c; m.braid.open = nil }; go(); m.track(2)
            let b = m.braid, s = b.bounds.width / BraidView.size.width
            func spot(_ p: WavPanel.Spot, _ fx: CGFloat = 0.5) -> CGPoint { let r = WavPanel.box(p); return b.convert(CGPoint(x: (r.minX + r.width * fx) * s, y: r.midY * s), to: nil) }
            func tap(_ p: WavPanel.Spot, _ fx: CGFloat = 0.5) { b.mouseDown(with: ev(.leftMouseDown, spot(p, fx))); b.mouseUp(with: ev(.leftMouseUp, spot(p, fx))); go() }
            func sound(_ t: Int = 2) -> [Float] { store.project.sounds[t] }
            click(.wav); go(); check(b.open == .wav && b.wav.at(CGPoint(x: 300, y: 80)) == .choose && b.wav.at(CGPoint(x: 120, y: 175)) == nil, "la touche WAV ouvre son écran, vide : un clic y choisit un fichier")
            // du Finder, sur une autre piste
            let file = Store.folder.appendingPathComponent("gamme.wav"), board = NSPasteboard(name: .init("tresse-essai")); var steps = [Float](); for i in 0..<16 { steps += sine(200 * pow(2, Double(i) / 8), 6000) }; _ = Self.sound("gamme.wav", [steps])
            board.clearContents(); board.writeObjects([file as NSURL]); store.edit { $0.sounds[4][P.engine] = 21; $0.patterns[0].lanes[4].steps[0] = Step(on: true, note: 31); $0.sounds[4][P.level] = 0.33 }
            let fall = Fall(board, at(.pad(4, 3))); check(m.draggingEntered(fall) == .copy && m.performDragOperation(fall), "un fichier au-dessus de la piste 5 est accepté"); RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)); go()
            check(sound(4)[P.engine] == 24 && Waves.title(store.project.waves[4]) == "gamme" && m.currentTrack == 4 && sound(4)[P.level] == 0.33 && lane(4).steps[0].note == 60, "lâché : il est sur la piste 5, à sa vitesse, le niveau n'a pas bougé")
            let row = (0..<trackCount).filter { t in for (dx, dy) in [(-20.0, -14.0), (20, 14)] { _ = m.draggingUpdated(Fall(board, at(.pad(t, 15), dx, dy))); if m.saying?.hasSuffix("piste \(t + 1)") != true { return true } }; return false }; check(row.isEmpty, "chaque rangée reçoit pour sa piste, bords compris \(row)")
            board.clearContents(); board.writeObjects([URL(fileURLWithPath: "/tmp/x.txt") as NSURL]); check(m.draggingEntered(fall) == [], "un texte est refusé")
            tap(.cut(3)); check(Waves.cuts(sound(4)[P.harm]) == 8, "TRANCHES : 8"); tap(.wave, 0.45); check(Waves.slice(sound(4)[P.morph], of: 8) == 3, "clic sur l'onde : la tranche 4")
            let h = hits(4); tap(.wave, 0.8); check(hits(4) > h, "et on l'entend")
            right(.pad(4, 0)); let keep = sound(4)[P.morph]; tap(.wave, 0.1); check(Waves.slice(lane(4).steps[0].lock[P.morph], of: 8) == 0 && lane(4).steps[0].lock[P.morph] >= 0 && sound(4)[P.morph] == keep, "un pas choisi : la tranche cliquée est pour lui"); right(.pad(4, 0))
            tap(.back); tap(.loop); check(sound(4)[P.aux] == 1 && sound(4)[P.hold] == 1, "ENVERS, TENUE"); tap(.back); tap(.loop)
            tap(.sow(0)); check(lane(4).length == 16 && (0..<8).allSatisfy { lane(4).steps[$0 * 2].on && Waves.slice(lane(4).steps[$0 * 2].lock[P.morph], of: 8) == $0 }, "DANS L'ORDRE : huit tranches sur seize pas")
            store.undo.undo(); check(lane(4).steps[2].on == false && lane(4).steps[0].on, "⌘Z les ôte d'un coup"); store.undo.redo()
            tap(.sow(2)); let one = lane(4); tap(.sow(2)); check(one != lane(4), "MÉLANGÉES : un autre tirage à chaque clic")
            tap(.tempo); check(abs(store.project.global[G.tempo] - 120) < 0.01, "TEMPO : celui du WAV, 120")
            tap(.cut(0)); b.mouseDown(with: ev(.leftMouseDown, spot(.wave, 0.1))); b.mouseDragged(with: ev(.leftMouseDragged, spot(.wave, 0.5))); b.mouseUp(with: ev(.leftMouseUp, spot(.wave, 0.5))); check(abs(sound(4)[P.morph] - 0.5) < 0.01, "ENTIER : glisser choisit le départ")
            click(.engine(8)); go(); check(sound(4)[P.engine] == 8 && !store.project.waves[4].isEmpty, "un autre oscillateur : le WAV attend"); click(.wav); go(); if b.open != .wav { click(.wav); go() }; check(sound(4)[P.engine] == 24 && b.open == .wav, "la touche WAV le reprend")
            // CALÉ
            tap(.sync); check(sound(4)[P.beats] == 4, "CALÉ : quatre temps"); store.edit { $0.global[G.tempo] = 90 }; tap(.twice); check(sound(4)[P.beats] == 8 && Waves.cuts(sound(4)[P.harm]) == 1, "×2 : huit"); tap(.tempo); check(abs(store.project.global[G.tempo] - 240) < 0.01, "TEMPO en tient compte")
            tap(.half); tap(.half); tap(.half); tap(.half); check(sound(4)[P.beats] == 1, "÷2 s'arrête à un temps"); store.undo.undo(); check(sound(4)[P.beats] == 2, "⌘Z"); tap(.sync); check(sound(4)[P.beats] == 0, "CALÉ de nouveau : à sa vitesse"); tap(.half); check(sound(4)[P.beats] == 2, "÷2 cale aussi")
            m.lay(Waves.url("tresse:PIANO")!, on: 4); go(); check(sound(4)[P.beats] == 8, "un autre WAV sur une piste calée : calé, sur ses temps à lui"); m.lay(file, on: 4); go(); tap(.sync); tap(.tempo)
            check(Set(WavPanel.spots).count == WavPanel.spots.count && !WavPanel.spots.contains { a in WavPanel.spots.contains { $0 != a && WavPanel.box($0).intersects(WavPanel.box(a)) } }, "aucune touche de l'écran n'en recouvre une autre")
            // GRAIN
            tap(.grain); check(sound(4)[P.grain] == 2 && sound(4)[P.hold] == 1 && b.wav.shown.contains(.freeze) && !b.wav.shown.contains(.sow(0)), "GRAIN : un nuage figé, et ses deux touches"); tap(.flow); check(sound(4)[P.grain] == 1, "AVANCE"); tap(.freeze); tap(.wave, 0.6); check(abs(sound(4)[P.morph] - 0.6) < 0.01, "FIGÉ : l'endroit suit la souris")
            check(Set(b.wav.shown).count == b.wav.shown.count && !b.wav.shown.contains { a in b.wav.shown.contains { $0 != a && WavPanel.box($0).intersects(WavPanel.box(a)) } }, "là non plus, rien ne se recouvre"); tap(.cut(3)); check(sound(4)[P.grain] == 0 && Waves.cuts(sound(4)) == 8 && sound(4)[P.timbre] == 1, "TRANCHES en sort"); tap(.grain); tap(.grain); check(sound(4)[P.grain] == 0 && Waves.cuts(sound(4)) == 1, "GRAIN de nouveau : le WAV entier")
            // l'entrée, sans la carte
            let i = b.wav.intake, kept = i.pick, span = i.bars; i.pretend(rate: 48_000, second: 48_000); i.bars = 1; tap(.bars); check(i.bars == 2, "le nombre de mesures"); let s0 = i.shift; tap(.later); check(i.shift == s0 + 1, "le calage"); tap(.sooner)
            m.track(5); store.edit { $0.patterns[0].lanes[5] = Lane(); $0.sounds[5][P.engine] = 8 }; tap(.record); check(i.phase == .armed, "PRENDRE attend"); m.took(sine(220, 192_000), 8); go(); check(sound(5)[P.engine] == 24 && sound(5)[P.beats] == 8 && lane(5).length == 32 && lane(5).steps[0].on && lane(5).steps.filter(\.on).count == 1, "la prise est sur la piste, calée, avec son pas"); store.undo.undo(); check(sound(5)[P.engine] == 8 && !lane(5).steps[0].on, "⌘Z l'ôte d'un coup")
            store.undo.redo(); tap(.cut(4)); tap(.sow(0)); let sown = lane(5); m.took(sine(330, 192_000), 8); check(lane(5) == sown && Waves.cuts(sound(5)) == 16, "reprise par-dessus : les tranches et les pas restent")
            tap(.record); i.close(); i.pick = kept; i.bars = span; go()
            // garder le son, l'étagère, le catalogue
            try? Presets.keep(Preset(name: "MA GAMME", root: 60, sound: sound(4), wave: store.project.waves[4])); Presets.load(); store.edit { $0.put(Presets.mine.last!, on: 6) }; check(store.project.waves[6] == store.project.waves[4] && store.missing.isEmpty, "un son gardé revient avec son WAV"); try? Presets.drop("MA GAMME")
            try? Motifs.keep("À WAV", store.project, 0); let p = store.project; store.edit { $0 = Project() }; m.toggleMotifs(); m.loadMotif(Motifs.mine.first { $0.name == "À WAV" }!); check(store.project.waves[4] == p.waves[4] && lane(4) == p.patterns[0].lanes[4], "un motif gardé aussi"); try? Motifs.drop("À WAV")
            m.track(1); if b.open != .wav { m.toggleWavPanel() }; tap(.catalog); check(b.open == .sounds && b.family == Presets.families.count - 1, "SONS WAV ouvre la famille"); b.tap(b.cell(1)); go(); check(store.project.waves[1] == "tresse:BOUCLE BRISÉE" && m.soundName(1) == "BOUCLE BRISÉE", "un clic charge un son et son WAV")
            b.open = .motifs; b.family = Motifs.families.firstIndex { $0.name == "WAV" }!; b.withKit = true; b.tap(b.cell(0)); go(); check(store.project.waves[3] == "tresse:BOUCLE DROITE" && lane(3).steps[5].lock[P.morph] > 0, "un ensemble à WAV aussi"); b.open = nil
        }
        print(bad == 0 ? "\nTOUT EST BON" : "\n\(bad) ÉCHEC(S)")
        return bad == 0 ? 0 : 1
    }

    /// Ouvre chaque sortie du Mac tour à tour, muette, et regarde si le moteur y avance.
    static func outputs() -> Int32 {
        guard ProcessInfo.processInfo.environment["TRESSE_MUTE"] == "1" else { print("à lancer avec TRESSE_MUTE=1"); return 2 }
        tr_boot(); _ = tr_play(true)
        let a = Audio(), before = a.chosen
        func wait(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }
        for d in Device.all() {
            a.chosen = d.uid; wait(0.3)
            // une grosse carte USB peut mettre un moment à partir
            let x = tr_state().pos, t = CACurrentMediaTime()
            while tr_state().pos == x, CACurrentMediaTime() - t < 4 { wait(0.05) }
            let late = CACurrentMediaTime() - t
            let ok = a.device == d && a.problem == nil && tr_state().pos != x
            check(ok, d.name + (ok ? String(format: " (partie en %.1f s)", 0.3 + late) : " — ouverte : \(a.device?.name ?? "non"), problème : \(a.problem ?? "aucun") \(a.detail), avance : \(tr_state().pos != x)"))
        }
        a.chosen = nil; wait(0.6); check(a.device == Device.standard(), "suivre le Mac : \(a.device?.name ?? "—")")
        a.chosen = "appareil-absent"; wait(0.6); check(a.device == Device.standard() && a.chosen == "appareil-absent", "sortie débranchée : repli sur celle du Mac, choix gardé")
        a.chosen = before; a.stop()
        return bad == 0 ? 0 : 1
    }

    // MARK: presets


    /// Joue un preset comme le séquenceur le ferait ; rend sa crête, son corps le plus fort, et ce qui reste longtemps après.
    private static func listen(_ p: Preset, trim: Float? = nil) -> (peak: Float, body: Float, rest: Float, sane: Bool) {
        tr_boot()
        if let w = p.wave.isEmpty ? nil : Waves.get(p.wave) { _ = tr_wav(0, w.data, UInt32(w.data.count)) }
        for (k, v) in p.sound.enumerated() where !Preset.kept.contains(k) && k != P.delay && k != P.reverb { _ = tr_set(0, Int32(k), k == P.trim ? trim ?? v : v) }
        _ = tr_set_global(Int32(G.volume), 0.5)          // loin du limiteur
        _ = render(0.1); var pk = [Float](repeating: 0, count: 10); tr_peaks(&pk)
        _ = tr_note(0, Int32(p.root), 100)
        var v = render(p.sound[P.hold] > 0.5 ? 1.5 : 0.35).0
        _ = tr_note(0, Int32(p.root), 0); v += render(2.65).0
        tr_peaks(&pk)
        let g = pk[0] / max(1e-9, peak(v[...])), w = 3840
        let body = stride(from: 0, to: v.count - w, by: w / 2).map { rms(v[$0..<($0 + w)]) }.max()! * g
        _ = render(5); tr_peaks(&pk); _ = render(0.5); tr_peaks(&pk)
        return (pk[0].isFinite ? peak(v[...]) * g : 99, body, pk[0], v.allSatisfy(\.isFinite))
    }
    /// CORDE se pince avec un bruit tiré au hasard : son niveau change d'une note à l'autre. On prend alors la médiane de sept notes.
    private static func typical(_ p: Preset, trim: Float? = nil) -> (peak: Float, body: Float, rest: Float, sane: Bool) {
        guard Int(p.sound[P.engine]) == 19 else { return listen(p, trim: trim) }
        let r = (0..<7).map { _ in listen(p, trim: trim) }
        func mid(_ f: (Int) -> Float) -> Float { r.indices.map(f).sorted()[3] }
        return (mid { r[$0].peak }, mid { r[$0].body }, mid { r[$0].rest }, r.allSatisfy(\.sane))
    }
    /// Enregistre les WAV livrés avec Tresse, joués par elle-même.
    static func engrave(_ dir: String) -> Int32 {
        func whole(_ n: String) -> Motif { Motifs.families.flatMap(\.motifs).first { $0.whole && $0.name == n }! }
        func sound(_ n: String) -> Preset { Presets.families.flatMap(\.presets).first { $0.name == n }! }
        func save(_ name: String, _ v: [Float], _ beats: Int) {
            let top = peak(v[...]); var w = v.map { $0 * 0.9 / top }
            if beats == 0 { let n = min(w.count, 9600); for i in 0..<n { w[w.count - 1 - i] *= Float(i) / Float(n) } }
            try! Waves.filed(w, beats).write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".wav")); print(name, w.count, beats)
        }
        // une boucle : son second tour, où les queues du premier sont déjà là
        func loop(_ name: String, _ m: Motif, _ tracks: Set<Int>, bars: Int, _ f: (inout Project) -> Void = { _ in }) {
            tr_boot(); let st = Store(), x = Machine(store: st); _ = render(0.05); x.tick(); x.toggleMotifs(); x.loadMotif(m)
            st.edit { p in for t in 0..<trackCount where !tracks.contains(t) { p.patterns[0].lanes[t] = Lane() }; p.global[G.swing] = 0; f(&p) }; x.tick()
            let n = Int((Double(bars) * 240 / Double(st.project.global[G.tempo]) * 48_000).rounded()); _ = tr_play(true)
            let (l, r) = render(Double(2 * n + 4800) / 48_000), lead = 72; save(name, (0..<n).map { (l[n + lead + $0] + r[n + lead + $0]) / 2 }, bars * 4)
        }
        func note(_ name: String, _ p: Preset, _ n: Int, hold: Double, long: Double, _ more: [Int: Float] = [:]) {
            tr_boot(); for (k, v) in p.sound.enumerated() { _ = tr_set(0, Int32(k), more[k] ?? v) }; _ = tr_set(0, Int32(P.pan), 0); _ = render(0.1)
            _ = tr_note(0, Int32(n), 110); let a = render(hold); _ = tr_note(0, Int32(n), 0); let b = render(long - hold), v = zip(a.0 + b.0, a.1 + b.1).map { $0 + $1 }
            save(name, Array(v[(v.firstIndex { abs($0) > 0.0005 } ?? 0)...]), 0)
        }
        loop("BOUCLE DROITE", whole("HOUSE"), [0, 1, 2, 3], bars: 1)
        loop("BOUCLE BRISÉE", whole("DRUM AND BASS"), [0, 1, 2], bars: 1)
        loop("BOUCLE D'USINE", whole("PRESSE À BITS"), [0, 1, 2, 3, 4], bars: 1)
        loop("MORCEAU ENTIER", whole("ROUTE DE NUIT"), Set(0..<trackCount), bars: 2)
        loop("PHRASE DE ROBOT", whole("VOIX COINCÉE"), [7], bars: 2) { p in
            p.put(sound("SPEAKER"), on: 7); p.patterns[0].lanes[7] = Motifs.notes("", "A2!=machine - - - - - - - A2=control - - - - - - - A2!=digital - - - - - - - A2=zero - - - A2=one - - -").lane; p.sounds[7][P.stutter] = 0 }
        loop("PIANO", whole("HOUSE AU PIANO"), [6], bars: 2) { p in
            p.put(sound("PIANO ÉLEC"), on: 6); p.sounds[6][P.chord] = 4; p.scale = Scale(on: true, root: 9, mode: 1); p.patterns[0].lanes[6] = Motifs.notes("", "A3! - - - E4 - C4 - D4! - - - A3 - - - F3! - - - C4 - A3 - G3! - - - D4 - E4 -").lane }
        note("CHŒUR", sound("CHŒUR GRAVE"), 60, hold: 3.6, long: 4.4, [P.hold: 1, P.reverb: 0.3])
        note("CORDE", sound("LUTH"), 60, hold: 1.5, long: 2.6); note("CLOCHE", sound("GLOCKEN"), 60, hold: 0.5, long: 3, [P.delay: 0])
        note("PLUIE DE TÔLE", sound("GRENAILLE"), 60, hold: 4, long: 4.6, [P.hold: 1]); note("BASSE", sound("FRANCHE"), 36, hold: 2, long: 2.4, [P.hold: 1, P.reverb: 0])
        return 0
    }
    static func calibrate(_ path: String) -> Int32 {
        var out = "// Fabriqué par `Tresse --calibrer` : le gain qui met chaque preset au niveau de sa famille.\nlet trims: [String: Float] = [\n"
        for f in Presets.families { let t = Presets.target(f.name); for p in f.presets {
            let r = typical(p, trim: 1)
            // le corps vise la cible, sans que la crête passe 0,75
            let k = t.peak.map { $0 / r.peak } ?? min(t.body / r.body, 0.75 / r.peak)
            if k > 8 || k < 0.1 { print("à revoir : \(f.name) \(p.name) crête \(r.peak) corps \(r.body)") }
            out += String(format: "    \"%d %@\": %.2f,\n", Int(p.sound[P.engine]), p.name, max(0.05, min(8, k)))
        } }
        return (try? (out + "]\n").write(toFile: path, atomically: true, encoding: .utf8)) == nil ? 1 : 0
    }
    /// Chaque texte se lit, chaque ensemble joue quatre mesures avec ses sons.
    static func motifs() -> Int32 {
        let all = Motifs.families, parts = all.flatMap(\.motifs).filter { !$0.whole }, wholes = all.flatMap(\.motifs).filter(\.whole)
        check(Motifs.faults.isEmpty, "tout se lit \(Motifs.faults.joined(separator: ", "))")
        for f in all { check(Set(f.motifs.map(\.name)).count == f.motifs.count && !f.motifs.isEmpty, "\(f.name) : \(f.motifs.count), aucun nom en double") }
        check(parts.allSatisfy { !$0.parts[0]!.lane.isEmpty && ![15, 17, 31, 33].contains($0.parts[0]!.lane.length) }, "\(parts.count) parties, aucune vide, aucune mesure d'un pas de trop ou de moins")
        let scale: Set<Int> = [9, 11, 0, 2, 4, 5, 7]
        // chaque mot sonne, et le même qu'on vienne d'une banque plus basse ou plus haute
        var dumb: [String] = [], words = 0
        func speak(_ w: String, after: String) -> [Float] {
            tr_boot(); _ = tr_set(0, Int32(P.engine), 15); _ = render(0.05)
            for x in [after, w] {
                let a = Speech.find(x)!; _ = tr_set(0, Int32(P.harm), a.harm); _ = tr_set(0, Int32(P.morph), a.morph); _ = render(0.1)
                if x == w { _ = tr_note(0, 45, 110); let o = render(1.2).0; _ = tr_note(0, 45, 0); return o }
                _ = tr_note(0, 45, 110); _ = render(0.3); _ = tr_note(0, 45, 0); _ = render(1)
            }
            return []
        }
        func length(_ v: [Float]) -> Int { stride(from: 0, to: v.count - 480, by: 480).filter { rms(v[$0..<($0 + 480)]) > 0.004 }.count }
        for (b, bank) in Speech.banks.enumerated() {
            for w in bank.words {
                words += 1
                let a = speak(w, after: "red"), z = speak(w, after: "waveform"), f = Speech.find(w)!
                if length(a) < 8 || abs(length(a) - length(z)) > 2 || Speech.word(f.harm, f.morph) != w.uppercased() || Speech.place(f.harm) != Speech.banks[b].name { dumb.append("\(w) \(length(a))/\(length(z))") }
            }
        }
        check(dumb.isEmpty, "\(words) mots, tous dits \(dumb.joined(separator: ", "))")
        for (i, s) in wholes.enumerated() {
            tr_boot(); let fresh = Store(), f = Machine(store: fresh)
            _ = render(0.05); f.tick(); f.toggleMotifs(); f.loadMotif(s); f.tick(); _ = tr_play(true)
            let (l, r) = render(Double(s.parts.compactMap { $0?.lane.length }.max() ?? 16) * 2 * 15 / Double(s.tempo) + 1), v = l + r
            // rejoué quatre fois moins fort, loin du limiteur : la crête d'origine s'en déduit
            tr_boot(); let calm = Store(), g = Machine(store: calm); _ = render(0.05); g.tick(); g.toggleMotifs(); g.loadMotif(s); calm.edit { for t in 0..<trackCount { $0.sounds[t][P.level] *= 0.5; if let o = $0.patterns[0].lanes[t].motion[P.level] { $0.patterns[0].lanes[t].motion[P.level]!.points = o.points.map { $0 > Motion.none / 2 ? $0 * 0.5 : $0 } } } }; g.tick(); _ = tr_play(true)
            let c = render(s.ride == nil ? 8 : 960 / Double(s.tempo) + 0.5), over = 20 * log10(peak((c.0 + c.1)[...]) * 4 / 0.608)
            let odd = [4, 5, 6, 7].flatMap { t in s.parts[t].map { p in p.drum ? [] : p.lane.steps.filter { $0.on && !scale.contains($0.note % 12) }.map(\.note) } ?? [] }
            let mute = (0..<8).filter { s.parts[$0] != nil && hits($0) == 0 }
            check(v.allSatisfy(\.isFinite) && peak(v[...]) <= 0.96 && rms(v[...]) > 0.03 && over < 5 && mute.isEmpty, String(format: "%2d %@ : %.0f BPM, corps %.3f, limiteur %.1f dB", i + 1, s.name, s.tempo, rms(v[...]), max(0, over)) + (odd.isEmpty ? "" : ", \(odd.count) notes de passage") + (mute.isEmpty ? "" : ", muettes : \(mute)"))
        }
        print("— les ensembles vivants")
        do {
            var deaf: [String] = [], dull: [String] = [], off: [String] = []
            let random: Set<Int> = [15, 16, 17, 18, 19, 20, 22, 23]                 // leur hasard change à chaque écoute : rien à comparer
            for s in Motifs.living + Motifs.broken + Motifs.ridden {
                func solo(_ t: Int, still: Bool = false) -> [Float] {
                    tr_boot(); let st = Store(), m = Machine(store: st); _ = render(0.05); m.tick(); m.toggleMotifs(); m.loadMotif(s)
                    st.edit { for i in 0..<trackCount where i != t { $0.patterns[0].lanes[i] = Lane() }; if still { $0.patterns[0].lanes[t].motion = [:] } }; m.tick(); _ = tr_play(true); let v = render(64 * 15 / Double(s.tempo)); return zip(v.0, v.1).map { $0 + $1 }
                }
                var line = ""
                for t in 0..<trackCount where s.parts[t] != nil {
                    let v = solo(t); line += String(format: " %d:%.0f/%.0f", t + 1, 20 * log10(max(1e-5, rms(v[...]))), 20 * log10(max(1e-5, peak(v[...]))))
                    if rms(v[...]) < 0.002 { dull.append("\(s.name) piste \(t + 1)") }
                    let l = s.parts[t]!.lane, e = Int(s.kit![t].sound[P.engine])
                    if !l.motion.isEmpty, !random.contains(e), !l.steps.contains(where: { $0.on && $0.prob < 100 }) { let w = solo(t, still: true), d = rms(zip(v, w).map { $0 - $1 }[...]) / max(1e-5, rms(v[...])); if d < 0.05 { deaf.append("\(s.name) piste \(t + 1)") } }
                    let c = s.kit![t].sound[P.chord]; if c > 0 { let g = Scale(on: true, root: 9, mode: s.tone!.mode); for x in l.steps where x.on { if !Chord.notes(Chord.worn(s.kit![t].sound, x), g, on: x.note).allSatisfy({ g.pitches >> ($0 % 12) & 1 == 1 }) { off.append("\(s.name) piste \(t + 1)") } } }
                }
                if CommandLine.arguments.contains("--niveaux") { print("   \(s.name) (corps/crête, dB) :" + line) }
            }
            let moving = Motifs.living.allSatisfy { $0.parts.contains { !($0?.lane.motion.isEmpty ?? true) } }, chords = Motifs.living.allSatisfy { $0.kit!.contains { $0.sound[P.chord] > 0 } }
            check(moving && Motifs.living.filter { $0.kit!.contains { $0.sound[P.chord] > 0 } }.count >= Motifs.living.count - 1, "\(Motifs.living.count) ensembles : des mouvements dans tous, des accords \(chords ? "aussi" : "dans tous sauf un")")
            var calm: [String] = []
            for s in Motifs.ridden {
                func whole(_ on: Bool) -> [Float] { tr_boot(); let st = Store(), m = Machine(store: st); _ = render(0.05); m.tick(); m.toggleMotifs(); m.loadMotif(s); if !on { st.edit { $0.patterns[0].ride = nil } }; m.tick(); _ = tr_play(true); return render(64 * 15 / Double(s.tempo)).0 }
                let a = whole(true), b = whole(false), d = rms(zip(a, b).map { $0 - $1 }[...]) / max(1e-5, rms(b[...])); print(String(format: "      %@ : %@, %d boutons, écart %.2f", s.name, s.macro?.name ?? "?", s.macro?.aims.count ?? 0, d)); if d < 0.25 { calm.append(s.name) }
            }
            check(calm.isEmpty && Set(Motifs.ridden.map { $0.macro?.name }) == Set(Recipe.all.map(\.name)), "MACROS : les douze macros y sont, et leur tracé s'entend \(calm.joined(separator: ", "))")
            check(Motifs.broken.allSatisfy { s in (0..<trackCount).contains { t in [P.crush, P.stutter].contains { s.parts[t]?.lane.motion[$0] != nil || s.kit![t].sound[$0] > 0 } || P.lfos.contains { s.kit![t].sound[$0.amt] > 0 && s.kit![t].sound[$0.dest] > 6 } } }, "\(Motifs.broken.count) ensembles cassés : BROYER ou BÉGAYER dans tous")
            check(deaf.isEmpty, "chaque piste qui bouge s'entend bouger \(deaf.joined(separator: ", "))"); check(dull.isEmpty, "aucune piste inaudible \(dull.joined(separator: ", "))"); check(off.isEmpty, "chaque accord est dans sa gamme \(Set(off).sorted().joined(separator: ", "))")
        }
        print("— PROPOSER")
        do {
            var bad: [String] = [], total = 0, seen = Set<String>(), dull = 0
            let shapes: [(String, Lane)] = [("vide", Lane()), ("une mesure", Motifs.notes("", "A3! . . A3, . . A3 . . . A3 . . . . .").lane), ("douze pas", Motifs.notes("", "A3! . . A3 . . A3, . . A3 . .").lane),
                                            ("deux mesures", Motifs.notes("", "A4! - - - . . A4 - . . C5 - . . . . A4! - - - . . G4 - . . E4 - . . . .").lane), ("quatre mesures", Motifs.families.first { $0.name == "SUITES" }!.motifs.first { $0.name == "FEU DE CAMP" }!.parts[0]!.lane)]
            let riff = Motifs.notes("", "A1! . . A1 . . A2 . A1 . . C2 . . E2 .").lane
            for mode in Scale.modes.indices { for root in [0, 5, 9] { for mood in Propose.moods.indices { for (name, l) in shapes { for seed in 0..<12 {
                var p = Project(); p.sounds[5][P.engine] = 10; p.sounds[4][P.engine] = 8; p.sounds[5][P.tune] = seed % 3 == 0 ? 5 : 0; p.scale = Scale(on: seed % 2 == 0, root: root, mode: mode)
                let o = Propose.make(p, 5, from: l, mood: mood, seed: seed), tag = "\(Scale.modes[mode].name) \(Propose.moods[mood].name) \(name) \(seed)", heads = (0..<o.length).filter { o.steps[$0].on }, up = Int(p.sounds[5][P.tune]), g = p.scale
                total += 1; if o != Propose.make(p, 5, from: l, mood: mood, seed: seed) { bad.append(tag + " : pas reproductible") }
                if !l.isEmpty { let k = l.length <= 16 ? l.length * 4 : l.length; if o.length != k || !(0..<k).allSatisfy({ let a = o.steps[$0], b = l.steps[$0 % l.length]; return a.on == b.on && a.vel == b.vel && a.len == b.len && a.ratchet == b.ratchet }) { bad.append(tag + " : rythme changé") } }
                else if o.length != 64 || !(4...5).contains(heads.count) { bad.append(tag + " : \(heads.count) accords") }
                for i in heads {
                    let x = o.steps[i], n = Chord.notes(Chord.worn(p.sounds[5], x), g, on: p.heard(5, x.note) + up)
                    if !n.allSatisfy({ g.pitches >> ($0 % 12) & 1 == 1 && (36...96).contains($0) }) { bad.append(tag + " : pas \(i + 1) hors gamme ou hors du clavier \(n)") }
                    if x.chord < 1 || x.strum < 0 || mood != 2 && Chord.name(x.chord, n).contains("sus#4") { bad.append(tag + " : pas \(i + 1) sans accord, ou une quarte qui grince") }
                    if mood != 2, Scale.modes[mode].steps.count == 7, mode != 8, x.chord < 3, Set(n.map { ($0 - n[0] + 120) % 12 }).isSuperset(of: [3, 6]) { bad.append(tag + " : accord diminué") }
                }
                if Set(heads.map { o.steps[$0].note }).count < 2, name != "deux mesures" { dull += 1 }; seen.insert(Propose.spelled(p, 5, o))
                // la basse
                p.patterns[0].lanes[4] = riff; p.patterns[0].lanes[5] = o; let b = Propose.follow(p, 4, from: riff, chords: o, of: 5); var was = -1
                if Propose.bass(p, 0, besides: 5) != 4 { bad.append(tag + " : basse introuvable") }
                for i in 0..<b.length where b.steps[i].on {
                    let x = o.steps[heads.last { $0 <= i % o.length } ?? heads.last!], n = Chord.notes(Chord.worn(p.sounds[5], x), g, on: p.heard(5, x.note) + up), low = n[0] % 12
                    if low != was, b.steps[i].note % 12 != low { bad.append(tag + " : la basse n'est pas sur la fondamentale au pas \(i + 1)") }; was = low
                    if !n.contains(where: { $0 % 12 == b.steps[i].note % 12 }) || b.steps[i].note > 60 || b.steps[i].note < 21 { bad.append(tag + " : la basse joue \(b.steps[i].note)") }
                }
                if b.length != max(16, o.length) || !(0..<b.length).allSatisfy({ b.steps[$0].on == riff.steps[$0 % 16].on }) { bad.append(tag + " : rythme de la basse") }
                // un seul pas
                let i = heads[seed % heads.count], one = Propose.one(p, 5, o, at: i, mood: mood, seed: seed); if Scale.modes[mode].steps.count > 3, one.note % 12 == o.steps[i].note % 12 { bad.append(tag + " : le même accord") }
                if one.len != o.steps[i].len || one.vel != o.steps[i].vel { bad.append(tag + " : le pas a changé de rythme") }
            } } } } }
            check(bad.isEmpty, "\(total) suites, \(seen.count) différentes : gamme, rythme, basse \(bad.prefix(5).joined(separator: ", "))\(bad.count > 5 ? " et \(bad.count - 5) autres" : "")")
            check(dull == 0, "aucune ne reste sur un seul accord (\(dull))")
            var p = Project(); p.sounds[5][P.engine] = 14; let lone = Propose.make(p, 5, from: Lane(), mood: 0, seed: 1); check(lone.steps[0].lock[P.harm] >= 0 && lone.steps[0].lock[P.harm] < 1 / 11, "un son qui jouait déjà des accords ne les double pas")
            for s in Propose.moods.indices { print("      \(Propose.moods[s].name) : " + (0..<3).map { Propose.spelled(p, 5, Propose.make(p, 5, from: Lane(), mood: s, seed: $0)) }.joined(separator: "  |  ")) }
            // elles sonnent
            var mute: [String] = []; let sounds = ["VANGELIS", "RHODES", "HARPE", "CORDES 2", "PIANO DX", "GUITARE"]
            for (i, name) in sounds.enumerated() {
                tr_boot(); let st = Store(), m = Machine(store: st); _ = render(0.05); let f = Presets.families.flatMap(\.presets).first { $0.name == name }!
                st.edit { $0.put(f, on: 5); $0.patterns[0] = Pattern(); $0.patterns[0].lanes[5] = Propose.make($0, 5, from: Lane(), mood: i % 4, seed: i) }; m.tick(); _ = tr_play(true); let v = render(8).0
                if !v.allSatisfy(\.isFinite) || peak(v[...]) > 0.96 || (0..<4).contains(where: { rms(v[($0 * 96_000 + 4800)..<($0 * 96_000 + 48_000)]) < 0.003 }) { mute.append(name) }
            }
            check(mute.isEmpty, "elles sonnent sur \(sounds.count) sons, à chaque accord \(mute.joined(separator: ", "))")
        }
        print("— les variations")
        var faults: [String] = [], moved = [0, 0, 0], total = 0, thin = 0
        for s in wholes {
            let st = Store(), m = Machine(store: st); m.tick(); m.toggleMotifs(); m.loadMotif(s)
            let p = st.project, base = p.patterns[0], scale = p.guessScale()?.pitches ?? 4095
            for dose in 0..<3 {
                var seen: [Pattern] = []
                for seed in 0..<12 {
                    let v = Vary.make(p, 0, dose: dose, tracks: Set(0..<trackCount), seed: seed); total += 1
                    if v != Vary.make(p, 0, dose: dose, tracks: Set(0..<trackCount), seed: seed) { faults.append("\(s.name) : pas reproductible") }
                    if v == base { thin += 1 }; if !seen.contains(v) { seen.append(v) }
                    for t in 0..<trackCount {
                        let a = base.lanes[t], b = v.lanes[t], n = a.length, first = a.steps.firstIndex(where: \.on)
                        if b.length != n || a.steps[n...] != b.steps[n...] || a.isEmpty != b.isEmpty { faults.append("\(s.name) piste \(t + 1) : longueur ou silence") }
                        if let f = first, !b.steps[f].on || b.steps[f].note != a.steps[f].note { faults.append("\(s.name) piste \(t + 1) : le premier coup a bougé") }
                        if Int(p.sounds[t][P.engine]) == 21, (0..<n).contains(where: { $0 % 4 == 0 && a.steps[$0].on && !b.steps[$0].on }) { faults.append("\(s.name) : un temps du kick est parti") }
                        let mine = Set(a.steps.filter(\.on).map { $0.note % 12 }), up = Int(p.sounds[t][P.tune])
                        if b.steps.prefix(n).contains(where: { $0.on && !mine.contains($0.note % 12) && scale >> (($0.note + up) % 12) & 1 == 0 }) { faults.append("\(s.name) piste \(t + 1) : hors de la gamme") }
                        if b.steps.contains(where: { $0.on && !(12...115).contains($0.note) || !(1...127).contains($0.vel) || !(1...255).contains($0.len) || !(1...4).contains($0.ratchet) }) { faults.append("\(s.name) piste \(t + 1) : pas hors bornes") }
                        moved[dose] += zip(a.steps, b.steps).filter { $0 != $1 }.count
                    }
                }
                if seen.count < 8 { faults.append("\(s.name), \(Vary.doses[dose]) : \(seen.count) variations seulement") }
            }
            let one = Vary.make(p, 0, dose: 2, tracks: [4], seed: 3)
            if (0..<trackCount).contains(where: { $0 != 4 && one.lanes[$0] != base.lanes[$0] }) { faults.append("\(s.name) : une piste décochée a bougé") }
        }
        check(faults.isEmpty, "\(total) variations : longueurs, temps forts, gamme et bornes tiennent " + Set(faults).sorted().prefix(8).joined(separator: " ; "))
        check(thin == 0, "aucune n'est l'original (\(thin))")
        check(moved[0] * 2 < moved[1] && moved[1] * 3 < moved[2] * 2, "PEU, MOYEN, FORT : \(moved.map { String(format: "%.1f", Double($0) / Double(total / 3)) }.joined(separator: ", ")) pas changés en moyenne")
        var ill: [String] = [], bars: [Int] = []
        for s in wholes {
            let st = Store(), m = Machine(store: st); m.tick(); m.toggleMotifs(); m.loadMotif(s); let p = st.project
            let heard = Set((0..<trackCount).filter { !p.patterns[0].lanes[$0].isEmpty })
            for seed in 0..<6 {
                let (v, parts) = Build.make(p, 0, room: 15, tracks: Set(0..<trackCount), silent: [], seed: seed)
                if v.count != 4 || v[0] != p.patterns[0] { ill.append("\(s.name) : \(v.count) versions") }
                if Set(parts.map(\.pattern)) != [0, 1, 2, 3] { ill.append("\(s.name) : une version ne sert pas") }
                let kick = heard.contains { Int(p.sounds[$0][P.engine]) == 21 }, perc = heard.contains { [17, 18, 22, 23].contains(Int(p.sounds[$0][P.engine])) }
                if parts.filter({ $0.leave != 0 }).count < 5 || Set(parts.map(\.leave)).count < 4 || parts.last!.leave == 0 { ill.append("\(s.name) : trop peu de passages") }
                if parts.contains(where: { ($0.leave == 3 && !kick) || ([1, 2].contains($0.leave) && !perc) }) { ill.append("\(s.name) : un passage que le motif ne peut pas jouer") }
                if parts.contains(where: { heard.subtracting($0.mutes).isEmpty }) { ill.append("\(s.name) : une partie muette") }
                if !parts.contains(where: { $0.mutes.isEmpty }) || (heard.count > 1 && parts[0].mutes.isEmpty) { ill.append("\(s.name) : ni entrée ni thème") }
                bars.append(parts.reduce(0) { $0 + v[$1.pattern].longest * $1.turns } / 16)
            }
            for room in 0..<3 { let (v, parts) = Build.make(p, 0, room: room, tracks: Set(0..<trackCount), silent: [], seed: room); if v.count != room + 1 || Set(parts.map(\.pattern)) != Set(0...room) { ill.append("\(s.name) : \(room) motifs libres") } }
        }
        check(ill.isEmpty, "un morceau bâti sur chaque ensemble, de \(bars.min()!) à \(bars.max()!) mesures : chaque partie s'entend, les pistes entrent peu à peu " + Set(ill).sorted().prefix(6).joined(separator: " ; "))
        ill = []
        for (i, s) in wholes.enumerated() where i % 13 == 0 {
            tr_boot(); let st = Store(), m = Machine(store: st); _ = render(0.05); m.tick(); m.toggleMotifs(); m.loadMotif(s); m.builds = i; m.buildSong(); st.edit { $0.global[G.tempo] = 240 }; m.tick(); _ = render(0.05); _ = tr_play(true)
            for (k, part) in st.project.song.parts.enumerated() {
                let (l, r) = render(Double(st.project.steps(part)) / 16)
                if rms(l[...]) < 0.002 { ill.append("\(s.name), partie \(k + 1) : muette") }; if !(l + r).allSatisfy(\.isFinite) || peak((l + r)[...]) > 0.96 { ill.append("\(s.name), partie \(k + 1) : sature") }
            }
            _ = render(0.3); if tr_state().playing { ill.append("\(s.name) : ne s'arrête pas à la fin") }
        }
        check(ill.isEmpty, "joués en entier : toutes les parties sonnent, et le morceau s'arrête à sa fin " + ill.joined(separator: " ; "))
        var loud: [String] = []
        for (i, s) in wholes.enumerated() where i % 4 == 0 {
            tr_boot(); let st = Store(), m = Machine(store: st); _ = render(0.05); m.tick(); m.toggleMotifs(); m.loadMotif(s)
            let v = Vary.make(st.project, 0, dose: 2, tracks: Set(0..<trackCount), seed: i); st.edit { $0.patterns[0] = v }; m.tick(); _ = tr_play(true); let (l, r) = render(6)
            if !(l + r).allSatisfy(\.isFinite) || peak((l + r)[...]) > 0.96 || rms(l[...]) < 0.02 { loud.append(s.name) }
        }
        check(loud.isEmpty, "elles sonnent, sans saturer " + loud.joined(separator: ", "))
        print(bad == 0 ? "\nTOUT EST BON" : "\n\(bad) ÉCHEC(S)")
        return bad == 0 ? 0 : 1
    }
    /// L'arpégiateur : ce qui part, et quand, bloc par bloc.
    static func arps() -> Int32 {
        var l = [Float](repeating: 0, count: 12), r = l
        func hit() -> (UInt32, Int) { let s = tr_state(); return (s.hits.0, Int(s.note.0)) }
        /// (l'instant en doubles croches à 120 BPM, la note)
        func events(_ steps: Double) -> [(Double, Int)] {
            var out: [(Double, Int)] = [], was = hit().0
            for b in 0..<Int(steps * 500) { tr_render(&l, &r, 12); let h = hit(); if h.0 != was { out.append((Double(b) / 500, h.1)); was = h.0 } }
            return out
        }
        func notes(_ e: [(Double, Int)]) -> [Int] { e.map(\.1) }
        func near(_ e: [(Double, Int)], _ t: [Double]) -> Bool { e.count == t.count && zip(e, t).allSatisfy { abs($0.0 - $1) < 0.01 } }
        func fresh(_ f: (inout Arp) -> Void, motif: String = "") {
            tr_boot(); var a = Arp(); a[A.octaves] = 1; a[A.steps] = 0; a.load(motif); a[A.on] = 1; f(&a)
            let m = ArpMotif.find(a.motif).read
            for i in 0..<32 { _ = tr_arp_step(0, Int32(i), m.steps[i]) }
            for (k, n) in ([m.length] + m.lanes).enumerated() { _ = tr_arp(0, Int32(Int(TR_ARP_LENGTH) + k), Float(n)) }
            for k in a.v.indices { _ = tr_arp(0, Int32(k), a.v[k]) }
        }
        func chord(_ n: [Int], _ v: Int32 = 100) { for x in n { _ = tr_note(0, Int32(x), v) } }

        fresh { _ in }; chord([57, 60, 64]); var e = events(6)
        check(notes(e) == [57, 60, 64, 57, 60, 64] && near(e, (0..<6).map(Double.init)), "à l'arrêt : part tout de suite, une note par double croche")
        chord([57, 60, 64], 0); check(events(4).isEmpty, "touches lâchées : il se tait")
        for (k, d) in [4, 2, 4 / 3.0, 1, 2 / 3.0, 0.5].enumerated() {
            fresh { $0[A.rate] = k }; chord([57, 60]); e = events(7.99)
            check(near(e, Array(stride(from: 0, to: 7.99, by: d))), "débit \(A.rates[k]) : \(e.count) notes, à leur place")
        }
        fresh { _ in }; _ = tr_play(true); _ = events(2.5); chord([57, 60]); e = events(3)
        check(near(e, [0.5, 1.5, 2.5]), "en lecture : il se cale sur la grille")
        fresh { _ in }; _ = tr_set_global(Int32(G.swing), 0.5); _ = tr_play(true); chord([57, 60]); e = events(4)
        check(near(e, [0, 1.25, 2, 3.25]), "et il suit le swing")
        fresh { $0[A.octaves] = 2; $0[A.order] = 2 }; chord([57, 60]); check(notes(events(7)) == [57, 60, 69, 72, 69, 60, 57], "aller-retour sur deux octaves")
        fresh { $0[A.chord] = 8 }; chord([57]); check(notes(events(5)) == [57, 60, 64, 67, 57], "une touche, accord MIN7")
        fresh { $0[A.latch] = 1 }; chord([57, 60]); _ = events(1); chord([57, 60], 0); check(notes(events(4)).count == 4, "MAINTIEN : il continue sans les doigts")
        chord([62, 65]); check(Set(notes(events(4))) == [62, 65], "un nouvel accord remplace l'ancien")
        chord([62, 65], 0); _ = tr_arp(0, Int32(A.latch), 0); check(events(4).isEmpty, "MAINTIEN ôté : silence")
        fresh { $0[A.latch] = 1 }; _ = tr_play(true); chord([57]); _ = events(2); chord([57], 0); _ = events(2); _ = tr_play(false); check(events(4).isEmpty, "l'arrêt de la lecture arrête aussi un accord maintenu")
        fresh { $0[A.latch] = 1 }; chord([57]); _ = events(1); _ = tr_arp(0, 0, 0); chord([57], 0); check(events(4).isEmpty, "arpégiateur coupé touche enfoncée : rien ne reste")
        chord([50]); _ = tr_arp(0, 0, 1); chord([50], 0); _ = events(2); _ = render(3); check(rms(render(0.5).0[...]) < 1e-4, "mis en marche touche enfoncée : la note se relâche")

        // les pas du séquenceur
        fresh { $0[A.chord] = 4; $0[A.steps] = 1 }; var st = Step(on: true, note: 57); st.len = 30; st.lock[P.timbre] = 0.9
        _ = tr_set_step(0, 0, 4, st.c); _ = tr_play(true); e = events(16)
        check(notes(e) == (0..<12).map { [57, 60, 64][$0 % 3] } && near(e, (4..<16).map(Double.init)), "un pas s'égrène jusqu'au suivant, ici la fin du tour")
        check(notes(events(4)) == [57, 60, 64, 57], "seul dans sa piste, il continue au tour suivant")
        fresh { $0[A.chord] = 4 }; _ = tr_set_step(0, 0, 4, st.c); _ = tr_play(true); e = events(16); check(near(e, [4]), "PAS TELS QUELS : une seule")

        // une seule note, comme dans la plupart des motifs
        func line(_ on: [Int], _ note: Int = 57) { for i in on { _ = tr_set_step(0, 0, Int32(i), Step(on: true, note: note).c) } }
        func plain(_ motif: String, _ order: Int = 0) { fresh({ $0 = Arp(); $0.load(motif); $0[A.on] = 1; $0[A.order] = order }) ; let m = ArpMotif.find(motif).read
            for i in 0..<32 { _ = tr_arp_step(0, Int32(i), m.steps[i]) }; for (k, n) in ([m.length] + m.lanes).enumerated() { _ = tr_arp(0, Int32(Int(TR_ARP_LENGTH) + k), Float(n)) } }
        plain(""); line([0]); _ = tr_play(true); e = events(16)
        check(notes(e) == (0..<16).map { $0 % 2 == 0 ? 57 : 69 } && near(e, (0..<16).map(Double.init)), "un seul pas, sans rien régler : il s'égrène sur deux octaves")
        fresh { $0[A.steps] = 1 }; line([0, 4, 8, 12], 33); _ = tr_play(true); e = events(32)
        check(e.count == 8 && near(e, (0..<8).map { Double($0) * 4 }), "une octave, pas de motif : rien à égrener, le kick garde ses quatre temps")
        plain(""); line(Array(0..<16)); _ = tr_play(true); e = events(16)
        check(notes(e) == (0..<16).map { $0 % 2 == 0 ? 57 : 69 }, "des pas serrés sur la même note : l'arpège avance quand même")
        plain("Classiques/Mineur"); line([0, 4, 8, 12]); _ = tr_play(true); e = events(16)
        check(notes(e) == (0..<16).map { 57 + [0, 3, 7, 10, 12][$0 % 5] }, "une note répétée, avec un motif : ses hauteurs font l'accord")
        plain("Classiques/Mineur", 1); chord([57]); check(notes(events(5)) == [12, 10, 7, 3, 0].map { 57 + $0 }, "au clavier aussi, et l'ordre compte")
        var still: [String] = []
        for id in ArpMotif.named.keys { plain(id); line([0]); _ = tr_play(true); if Set(notes(events(32))).count < 2 { still.append(id) } }
        check(still.isEmpty, "les 304 motifs bougent sur un seul pas \(still.joined(separator: ", "))")
        _ = tr_play(true); plain(""); line([0]); _ = tr_play(true); _ = events(3); _ = tr_play(false); check(events(8).isEmpty, "arrêt : plus rien")

        // REC
        fresh { _ in }; _ = tr_play(true); _ = tr_rec(true); _ = events(0.5); chord([57, 60, 64]); _ = events(15); chord([57, 60, 64], 0)
        var w = tr_written(), got: [Int: Int] = [:]; var byArp = true; while tr_take_written(&w) { got[Int(w.step)] = Int(w.s.note); byArp = byArp && w.arp == 1 }; check(byArp, "REC signale les pas écrits par l'arpège")
        check((1...15).allSatisfy { got[$0] == [57, 60, 64][($0 - 1) % 3] }, "REC écrit l'arpège dans les pas")
        _ = tr_rec(false); _ = tr_arp(0, 0, 0); _ = events(0.5); let again = events(16).count; check(again == got.count, "et le motif le rejoue seul (\(again) notes)")

        // la bibliothèque
        var odd: [String] = [], silent: [String] = []
        for (id, m) in ArpMotif.named {
            if m.read.length != m.text.split(separator: " ").count || !m.read.steps.contains(where: { $0.on == 1 }) { odd.append(id) }
            fresh({ $0[A.mode] = 1 }, motif: id); chord([57]); let n = notes(events(64)), ok = Set(-12...48)
            if n.isEmpty || !n.allSatisfy({ ok.contains($0 - 57) }) { silent.append(id) }
        }
        check(ArpMotif.named.count == 304 && odd.isEmpty && silent.isEmpty, "les 304 motifs se lisent et jouent \((odd + silent).joined(separator: ", "))")
        fresh({ $0[A.mode] = 1 }, motif: "Classiques/Mineur"); chord([57]); check(notes(events(8)) == [0, 3, 7, 10, 12, 10, 7, 3].map { $0 + 57 }, "TRANSPOSÉ joue le motif tel qu'écrit")
        for n in ["Classiques/Mineur", "Trance/" + arpLibrary[5].motifs[2].name] { var a = Arp(); a.load(n); check(!a.motif.isEmpty && a.name == n.split(separator: "/")[1], "\(a.name) : chargé") }

        // le fichier
        var p = Project(); p.arps[3].load("Classiques/Mineur"); p.arps[3][A.on] = 1; p.arps[3][A.chord] = 5; p.arps[3].v[A.gate] = 0.3
        check((try? Project(data: p.encoded())) == p, "le projet garde l'arpégiateur")
        let old = String(decoding: try! p.encoded(), as: UTF8.self).replacingOccurrences(of: "\"egrene\" : 1", with: "\"pas\" : 0")
        check((try? Project(data: Data(old.utf8)))?.arps[3] == p.arps[3] && old.contains("\"pas\" : 0"), "un arpège réglé sous 0.4.0 égrène maintenant ses pas")
        check((try? Project(data: Project().encoded())) == Project(), "et un projet sans arpège se relit pareil")
        print(bad == 0 ? "\nTOUT EST BON" : "\n\(bad) ÉCHEC(S)")
        return bad == 0 ? 0 : 1
    }
    static func presets() -> Int32 {
        var n = 0, names = Set<String>()
        for f in Presets.families {
            let t = Presets.target(f.name)
            var low = Float.infinity, high: Float = 0, faults: [String] = []
            for p in f.presets {
                n += 1; names.insert(f.name + p.name)
                let r = typical(p), long: Float = Int(p.sound[P.engine]) == 19 ? 0.05 : 0.02, v = t.peak == nil ? r.body : r.peak
                low = min(low, v); high = max(high, v)
                if !r.sane || r.peak > 0.9 || r.rest > long || v < 0.5 * (t.peak ?? t.body) { faults.append(String(format: "%@ (crête %.2f, corps %.3f, reste %.4f)", p.name, r.peak, r.body, r.rest)) }
            }
            check(faults.isEmpty, String(format: "%@ : %d sons, de %.2f à %.2f ", f.name, f.presets.count, low, high) + faults.joined(separator: ", "))
        }
        check(names.count == n, "\(n) presets, aucun nom en double dans une famille")
        print(bad == 0 ? "\nTOUT EST BON" : "\n\(bad) ÉCHEC(S)")
        return bad == 0 ? 0 : 1
    }
}
