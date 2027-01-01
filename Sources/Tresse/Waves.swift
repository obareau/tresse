import AVFoundation
import CryptoKit
import CTresse

/// Un WAV prêt pour une piste : mono, 48 kHz.
struct Wave: Equatable {
    let id: String, data: [Float]
    /// Le nombre de temps qu'il dit contenir ; 0 s'il n'en dit rien.
    let beats: Int
    /// L'onde en petit : le creux et la crête de chaque trait.
    let shape: [(low: Float, high: Float)]
    /// Le gain qui le met au niveau des autres sons.
    let trim: Float
    static func == (a: Wave, b: Wave) -> Bool { a.id == b.id }
    var seconds: Double { Double(data.count) / Double(TR_RATE) }
    /// Les temps qu'il contient : ceux qu'il annonce, sinon ceux qui lui donnent un tempo entre 80 et 160.
    var count: Int { if beats > 0 { return beats }; var n = 1; while Double(n) * 60 / seconds < 80, n < 1024 { n *= 2 }; return n }
    var tempo: Double { Double(count) * 60 / seconds }
}

/// La bibliothèque : chaque WAV posé sur une piste y est copié une fois, sous son nom et son empreinte.
/// Déplacer ou jeter l'original ne change rien à la musique.
enum Waves {
    static let engine = Int(TR_WAV), ours = "tresse:", most = Int(TR_WAV_MAX)
    static let pieces = withUnsafeBytes(of: tr_wav_cuts) { $0.bindMemory(to: Int32.self).map(Int.init) }
    /// HARMONICS dit en combien de tranches.
    static func cuts(_ h: Float) -> Int { pieces[max(0, min(pieces.count - 1, Int(h * Float(pieces.count))))] }
    /// Les tranches d'un son, ou d'un pas qui a son propre verrou ; un nuage de grains n'en a pas.
    static func cuts(_ s: [Float], lock: Float = -1) -> Int { s[P.grain] > 0.5 ? 1 : cuts(lock >= 0 ? lock : s[P.harm]) }
    /// La taille d'un grain, en millisecondes.
    static func grain(_ t: Float) -> Int { Int((10 * pow(60, t)).rounded()) }
    static func harm(_ n: Int) -> Float { (Float(pieces.firstIndex(of: n) ?? 0) + 0.5) / Float(pieces.count) }
    /// La tranche que choisit MORPH, à partir de 0 ; et le MORPH qui la choisit.
    static func slice(_ m: Float, of n: Int) -> Int { max(0, min(n - 1, Int(m * Float(n)))) }
    static func morph(_ i: Int, of n: Int) -> Float { (Float(i) + 0.5) / Float(n) }
    /// Un WAV en tranches n'est pas une note : la gamme n'y touche pas.
    /// Les temps d'un WAV sur sa piste : ceux qu'on lui a donnés, sinon les siens.
    static func beats(_ s: [Float], _ w: Wave) -> Int { s[P.beats] > 0.5 ? Int(s[P.beats]) : w.count }
    static func cut(_ s: [Float]) -> Bool { Int(s[P.engine]) == engine && cuts(s) > 1 }

    static var folder: URL { Store.folder.appendingPathComponent("WAV", isDirectory: true) }
    static func isOurs(_ id: String) -> Bool { id.hasPrefix(ours) }
    /// Un nom lu dans un fichier ne doit jamais sortir de la bibliothèque.
    static func valid(_ id: String) -> Bool { !id.isEmpty && id.count < 200 && !id.contains("/") && !id.contains("\0") && !id.hasPrefix(".") }
    static func title(_ id: String) -> String { isOurs(id) ? String(id.dropFirst(ours.count)) : id.range(of: "~", options: .backwards).map { String(id[..<$0.lowerBound]) } ?? id }
    /// Les WAV livrés avec Tresse : dans l'app, ou à côté des sources.
    private static let shop: URL? = {
        if let u = Bundle.main.resourceURL?.appendingPathComponent("Sons"), FileManager.default.fileExists(atPath: u.path) { return u }
        var u = (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath()
        for _ in 0..<7 { u.deleteLastPathComponent(); let s = u.appendingPathComponent("Sons"); if FileManager.default.fileExists(atPath: s.appendingPathComponent("CHŒUR.wav").path) { return s } }
        return nil
    }()
    static func url(_ id: String) -> URL? {
        guard valid(id) else { return nil }
        return isOurs(id) ? shop?.appendingPathComponent(title(id) + ".wav") : folder.appendingPathComponent(id + ".wav")
    }
    static func data(_ id: String) -> Data? { url(id).flatMap { try? Data(contentsOf: $0) } }

    private static var known: [Wave] = []               // les derniers servis
    static func get(_ id: String) -> Wave? {
        if let i = known.firstIndex(where: { $0.id == id }) { let w = known.remove(at: i); known.append(w); return w }
        guard let u = url(id), let r = try? read(u) else { return nil }
        return remember(make(id, r.data, r.beats))
    }
    private static func remember(_ w: Wave) -> Wave { known.removeAll { $0.id == w.id }; known.append(w); if known.count > 16 { known.removeFirst() }; return w }

    struct Missing: LocalizedError { let name: String; var errorDescription: String? { "Le WAV « \(name) » n'est plus dans la bibliothèque de Tresse : le projet partirait sans lui. Repose-le sur sa piste, puis recommence." } }
    struct Silent: LocalizedError { var errorDescription: String? { "Ce fichier ne contient que du silence." } }
    struct Unreadable: LocalizedError { var errorDescription: String? { "Ce fichier ne se lit pas comme un son." } }

    /// Lit un son, le ramène à une voie et à 48 kHz. S'arrête à trois minutes.
    private static func read(_ u: URL) throws -> (data: [Float], beats: Int, short: Bool) {
        guard let f = try? AVAudioFile(forReading: u), f.length > 0 else { throw Unreadable() }
        let from = f.processingFormat, room = Int64(Double(most) / Double(TR_RATE) * from.sampleRate), n = Int(min(f.length, room)), voices = Int(from.channelCount)
        guard let b = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: 65_536) else { throw Unreadable() }
        var sum = [Float](), left = [Float](); sum.reserveCapacity(n); left.reserveCapacity(n)
        while sum.count < n {
            do { try f.read(into: b, frameCount: AVAudioFrameCount(min(65_536, n - sum.count))) } catch { if sum.isEmpty { throw Unreadable() }; break }      // un fichier coupé net garde son début
            guard b.frameLength > 0, let c = b.floatChannelData else { break }
            for i in 0..<Int(b.frameLength) { var s: Float = 0; for k in 0..<voices { s += c[k][i] }; sum.append(s / Float(voices)); left.append(c[0][i]) }
        }
        // deux voies en opposition s'annuleraient : on garde alors la gauche
        func power(_ v: [Float]) -> Double { v.reduce(0.0) { $0 + Double($1) * Double($1) } }
        var v = voices > 1 && power(sum) < 0.1 * power(left) ? left : sum
        if from.sampleRate != Double(TR_RATE) { v = try resampled(v, from.sampleRate) }
        if v.count > most { v.removeLast(v.count - most) }
        guard !v.isEmpty, v.allSatisfy(\.isFinite) else { throw Unreadable() }
        return (v, Takes.beats(of: u), f.length > room)
    }
    private static func resampled(_ v: [Float], _ rate: Double) throws -> [Float] {
        guard let a = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1), let z = AVAudioFormat(standardFormatWithSampleRate: Double(TR_RATE), channels: 1), let c = AVAudioConverter(from: a, to: z),
              let i = AVAudioPCMBuffer(pcmFormat: a, frameCapacity: AVAudioFrameCount(v.count)), let o = AVAudioPCMBuffer(pcmFormat: z, frameCapacity: 65_536) else { throw Unreadable() }
        c.sampleRateConverterQuality = AVAudioQuality.max.rawValue; c.primeMethod = .normal
        i.frameLength = AVAudioFrameCount(v.count); v.withUnsafeBufferPointer { i.floatChannelData![0].update(from: $0.baseAddress!, count: v.count) }
        let want = Int((Double(v.count) * Double(TR_RATE) / rate).rounded()); var out = [Float](), fed = false; out.reserveCapacity(want)
        while out.count < want {
            var e: NSError?
            let s = c.convert(to: o, error: &e) { _, st in if fed { st.pointee = .endOfStream; return nil }; fed = true; st.pointee = .haveData; return i }
            if s == .error { throw Unreadable() }
            if o.frameLength > 0 { out.append(contentsOf: UnsafeBufferPointer(start: o.floatChannelData![0], count: Int(o.frameLength))) }
            if s == .endOfStream || o.frameLength == 0 { break }
        }
        if out.count > want { out.removeLast(out.count - want) }
        return out
    }
    /// Un son ramené à 48 kHz et à cette longueur exacte.
    static func at48(_ v: [Float], _ rate: Double, _ n: Int) throws -> [Float] {
        var o = rate == Double(TR_RATE) ? v : try resampled(v, rate)
        if o.count > n { o.removeLast(o.count - n) } else { o += [Float](repeating: 0, count: n - o.count) }
        return o
    }
    /// Range un son fait ici.
    static func keep(_ name: String, _ v: [Float], _ beats: Int) throws -> Wave {
        let top = v.reduce(0) { max($0, abs($1)) }, g = top > 0.97 || top < 0.5 ? 0.97 / max(1e-6, top) : 1, d = filed(v.map { $0 * g }, beats)
        let id = name + "~" + SHA256.hash(data: d).prefix(5).map { String(format: "%02x", $0) }.joined()
        try shelve(id, d)
        guard let w = get(id) else { throw Unreadable() }
        return w
    }
    private static func make(_ id: String, _ v: [Float], _ beats: Int) -> Wave {
        let n = 1376; var shape = [(low: Float, high: Float)](); shape.reserveCapacity(n)
        for i in 0..<n { let a = i * v.count / n, b = max(a + 1, (i + 1) * v.count / n); var l: Float = 0, h: Float = 0; for j in a..<min(b, v.count) { l = min(l, v[j]); h = max(h, v[j]) }; shape.append((l, h)) }
        // le passage le plus fort donne le niveau, sans que la crête dépasse
        var body: Float = 1e-4, top: Float = 1e-4; let w = 3840
        for a in stride(from: 0, to: v.count, by: w) { var s: Float = 0; let z = min(v.count, a + w); for j in a..<z { s += v[j] * v[j]; top = max(top, abs(v[j])) }; body = max(body, (s / Float(w)).squareRoot()) }
        return Wave(id: id, data: v, beats: beats, shape: shape, trim: max(0.05, min(4, min(0.16 / body, 0.75 / top))))
    }

    /// Copie un fichier dans la bibliothèque. `short` : il était trop long, la fin n'y est pas.
    static func take(_ u: URL) throws -> (wave: Wave, short: Bool) {
        var r = try read(u); let top = r.data.reduce(0) { max($0, abs($1)) }
        guard top > 1e-4 else { throw Silent() }
        if top > 0.97 || top < 0.5 { let g = 0.97 / top; for i in r.data.indices { r.data[i] *= g } }
        if r.short { r.beats = 0 }
        let d = filed(r.data, r.beats), print = SHA256.hash(data: d).prefix(5).map { String(format: "%02x", $0) }.joined()
        let name = Recorder.clean(String(u.deletingPathExtension().lastPathComponent.replacingOccurrences(of: #" - \d+ mes [\d.]+ BPM"#, with: "", options: .regularExpression).replacingOccurrences(of: "~", with: "-").prefix(60)))
        let id = (name.isEmpty || name.hasPrefix(".") || isOurs(name) ? "SON" : name) + "~" + print
        try shelve(id, d)
        guard let w = get(id) else { throw Unreadable() }
        return (w, r.short)
    }
    private static func shelve(_ id: String, _ d: Data) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let to = folder.appendingPathComponent(id + ".wav")
        if !FileManager.default.fileExists(atPath: to.path) { try d.write(to: to, options: .atomic) }
    }
    /// Range les WAV qu'un projet apporte ; ceux qu'on a déjà restent.
    static func unpack(_ f: [String: Data]) throws { for (id, d) in f where valid(id) && !isOurs(id) { try shelve(id, d) } }

    /// Un WAV d'une voie, 48 kHz, 16 bits, avec ses temps.
    static func filed(_ v: [Float], _ beats: Int) -> Data {
        var d = Data(capacity: v.count * 2 + 76); let r = Int(TR_RATE)
        func s(_ t: String) { d.append(contentsOf: Array(t.utf8)) }
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        s("RIFF"); u32(68 + v.count * 2); s("WAVEfmt "); u32(16); u16(1); u16(1); u32(r); u32(r * 2); u16(2); u16(16)
        s("acid"); u32(24); u32(beats > 0 ? 0 : 1); u16(60); u16(0x8000); u32(0); u32(beats); u16(4); u16(4)
        withUnsafeBytes(of: Float(beats > 0 ? Double(beats) * 60 * Double(r) / Double(v.count) : 0).bitPattern.littleEndian) { d.append(contentsOf: $0) }
        s("data"); u32(v.count * 2)
        v.map { Int16(max(-32767, min(32767, ($0 * 32767).rounded()))).littleEndian }.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }

    /// Les tranches posées sur les pas. `how` : 0 dans l'ordre, 1 à l'envers, 2 mélangées (les temps gardent les leurs une fois sur deux).
    static func sown(_ w: Wave, _ n: Int, _ how: Int, note: Int, beats: Int? = nil) -> Lane {
        var l = Lane(); let every = max(1, (beats ?? w.count) * 4 / n)
        l.length = min(stepCount, max(1, n * every))
        for i in 0..<n where i * every < l.length {
            let k = how == 0 ? i : how == 1 ? n - 1 - i : Bool.random() && i % 4 == 0 ? i : Int.random(in: 0..<n)
            var s = Step(on: true, note: note); s.len = min(254, every * 8); s.lock[P.morph] = morph(k, of: n)
            if how == 2, i % 4 != 0, Int.random(in: 0..<8) == 0 { s.ratchet = 2 }
            l.steps[i * every] = s
        }
        return l
    }
}
