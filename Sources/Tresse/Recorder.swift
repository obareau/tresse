import CTresse
import Foundation

/// Un WAV stéréo à 48 kHz, en 24 bits, ou en 32 bits flottants pour une piste seule, qui peut dépasser 0 dB sans s'écraser. L'en-tête est remis à jour chaque seconde,
/// donc un fichier interrompu reste lisible.
final class WavFile {
    static let rate = 48_000
    let url: URL, float: Bool
    private(set) var peak: Float = 0
    private let handle: FileHandle
    private(set) var frames = 0
    private var headed = 0

    init(_ url: URL, float: Bool = false) throws {
        self.url = url; self.float = float
        try WavFile.header(0, float: float).write(to: url, options: .withoutOverwriting)
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }
    /// `beats` : le nombre de temps, écrit dans le bloc « acid » que lisent les logiciels de boucles ; 0 s'il n'est pas rond.
    private static func header(_ frames: Int, beats: Int = 0, float: Bool) -> Data {
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        func f32(_ v: Float) { withUnsafeBytes(of: v.bitPattern.littleEndian) { d.append(contentsOf: $0) } }
        let frameBytes = float ? 8 : 6, bytes = frames * frameBytes
        d.append(contentsOf: Array("RIFF".utf8)); u32((float ? 80 : 68) + bytes); d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(float ? 3 : 1); u16(2); u32(rate); u32(rate * frameBytes); u16(frameBytes); u16(float ? 32 : 24)
        if float { d.append(contentsOf: Array("fact".utf8)); u32(4); u32(frames) }
        d.append(contentsOf: Array("acid".utf8)); u32(24); u32(beats > 0 ? 0 : 1); u16(60); u16(0x8000); f32(0); u32(beats); u16(4); u16(4)
        f32(beats > 0 && frames > 0 ? Float(Double(beats) * 60 * Double(rate) / Double(frames)) : 0)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        return d
    }
    func write(_ samples: UnsafeBufferPointer<Float>) throws {
        for v in samples { peak = max(peak, abs(v)) }
        var d = float ? Data(buffer: samples) : Data(count: samples.count * 3)
        if !float { d.withUnsafeMutableBytes { (o: UnsafeMutableRawBufferPointer) in
            for (i, v) in samples.enumerated() {
                let s = max(-8_388_608, min(8_388_607, Int32((v * 8_388_608).rounded())))
                o[3 * i] = UInt8(truncatingIfNeeded: s); o[3 * i + 1] = UInt8(truncatingIfNeeded: s >> 8); o[3 * i + 2] = UInt8(truncatingIfNeeded: s >> 16)
            }
        } }
        try handle.write(contentsOf: d)
        frames += samples.count / 2
        if frames - headed >= WavFile.rate { try stamp() }
    }
    private func stamp(_ beats: Int = 0) throws {
        headed = frames
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: WavFile.header(frames, beats: beats, float: float))
        try handle.seekToEnd()
    }
    func close(beats: Int = 0) throws { try stamp(beats); try handle.close() }
}

/// L'enregistreur : le moteur découpe la prise sur les mesures, lui la vide sur le disque pendant que la musique joue.
final class Recorder {
    /// Le dossier d'origine : Musique/Tresse.
    static let home: URL = {
        if let p = ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] { return URL(fileURLWithPath: p, isDirectory: true).appendingPathComponent("Prises", isDirectory: true) }
        return FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0].appendingPathComponent("Tresse", isDirectory: true)
    }()
    private static let trial = ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] != nil || CommandLine.arguments.contains { $0.hasPrefix("--") }
    /// Où vont les prises ; à changer du fil principal.
    private(set) static var folder: URL = trial ? home : UserDefaults.standard.string(forKey: "dossier-des-prises").map { URL(fileURLWithPath: $0, isDirectory: true) } ?? home
    /// Choisit un dossier, après y avoir vraiment écrit ; nil : celui d'origine.
    static func settle(_ u: URL?) throws {
        let to = u ?? home
        if u == nil { try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true) }
        let probe = to.appendingPathComponent(".tresse-\(UUID().uuidString)")
        try Data().write(to: probe); try? FileManager.default.removeItem(at: probe)
        folder = to
        if !trial { if u == nil { UserDefaults.standard.removeObject(forKey: "dossier-des-prises") } else { UserDefaults.standard.set(to.path, forKey: "dossier-des-prises") } }
    }
    /// Crée celui d'origine au besoin ; un dossier choisi qui a disparu (disque débranché) est une erreur, pas un dossier à recréer.
    private static func ready(_ u: URL) throws {
        if u == home { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
        else if !FileManager.default.fileExists(atPath: u.path) { throw Lost(errorDescription: "le dossier « \(u.lastPathComponent) » est introuvable. Son disque est-il branché ?") }
    }
    private struct Lost: LocalizedError { let errorDescription: String? }
    /// Une prise vient d'être rangée, ou a échoué (fil principal).
    var onTake: ((URL) -> Void)?, onProblem: ((String) -> Void)?

    private let queue = DispatchQueue(label: "tresse.prises", qos: .userInitiated), lock = NSLock()
    private var timer: DispatchSourceTimer?, file: WavFile?, title = "", current: URL?
    private var buffer = [Float](repeating: 0, count: 2 * 16_384)
    private var longest: Int { (stems.isEmpty ? 4 : 3) * 3600 * WavFile.rate }      // 4 h, ou 3 h en flottants : sous la limite de 4 Go d'un WAV
    private var stems: [WavFile] = [], split = [Float](repeating: 0, count: Int(TR_STEMS) * 2 * 4096), pair = [Float](repeating: 0, count: 2 * 4096)
    /// Le dossier des pistes d'une prise, à côté d'elle.
    static func stems(of u: URL) -> URL { u.deletingLastPathComponent().appendingPathComponent(u.deletingPathExtension().lastPathComponent + " - pistes", isDirectory: true) }

    /// Le fichier en cours d'écriture : il n'est pas encore sur l'étagère.
    var writing: URL? { lock.lock(); defer { lock.unlock() }; return current }
    private(set) var busy = false           // fil principal

    /// Arme la prise ; elle partira sur une mesure. À appeler du fil principal, comme tout ce qui parle au moteur.
    func start(_ name: String, bars: Int, halt: Bool, tracks: [String] = []) {
        guard !busy, tr_take(Int32(bars), halt, !tracks.isEmpty) else { return }
        busy = true
        let folder = Recorder.folder            // celui du départ, même s'il change pendant la prise
        queue.async { [self] in
            title = Recorder.clean(name.isEmpty ? "Tresse" : name)
            do {
                try Recorder.ready(folder)
                file = try WavFile(Recorder.free(title + " (prise en cours)", in: folder))
                lock.lock(); current = file?.url; lock.unlock()
                if !tracks.isEmpty, let u = file?.url {
                    let d = Recorder.stems(of: u)
                    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: false)
                    for n in tracks { stems.append(try WavFile(d.appendingPathComponent(Recorder.clean(n) + ".wav"), float: true)) }
                }
            } catch { return close("PRISE IMPOSSIBLE : " + error.localizedDescription) }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: .milliseconds(40))
            t.setEventHandler { [weak self] in self?.drain() }
            timer = t
            t.resume()
        }
    }
    /// Termine à la fin de la mesure ; `now` : tout de suite. Une prise qui attend encore est annulée.
    func end(now: Bool = false) { if busy { _ = tr_take_end(now) } }
    /// Avant de quitter : termine et attend que tout soit écrit.
    func stop() {
        guard busy else { return }
        _ = tr_take_end(true)
        for _ in 0..<30 where tr_take_state().phase != 0 { Thread.sleep(forTimeInterval: 0.01) }
        queue.sync { if file != nil { drain(); if timer != nil { close(nil) } } }
    }
    private func drain() {
        guard let f = file else { return }
        let over = tr_take_state().phase == 0           // lu avant de vider : rien n'arrivera plus après
        while case let n = Int(tr_record_read(&buffer, UInt32(buffer.count / 2))), n > 0 {
            do { try buffer.withUnsafeBufferPointer { try f.write(UnsafeBufferPointer(rebasing: $0[0..<(2 * n)])) } } catch {
                return close("PRISE ARRÊTÉE : " + error.localizedDescription)
            }
        }
        while !stems.isEmpty, case let n = Int(tr_stems_read(&split, 4096)), n > 0 {
            do {
                for (k, s) in stems.enumerated() {
                    for i in 0..<n { let at = (i * stems.count + k) * 2; pair[2 * i] = split[at]; pair[2 * i + 1] = split[at + 1] }
                    try pair.withUnsafeBufferPointer { try s.write(UnsafeBufferPointer(rebasing: $0[0..<(2 * n)])) }
                }
            } catch { return close("PRISE ARRÊTÉE : " + error.localizedDescription) }
        }
        if tr_record_lost() { return close("PRISE ARRÊTÉE : LE DISQUE NE SUIT PAS") }
        if over || f.frames >= longest { close(nil) }
    }
    private func close(_ problem: String?) {
        timer?.cancel(); timer = nil
        var p = problem, kept: URL?
        let i = tr_take_state()
        if let f = file {
            let whole = i.phase == 0 && !i.cut && i.bars > 0 && p == nil
            do { try f.close(beats: whole ? Int(i.bars) * 4 : 0) } catch { p = p ?? "PRISE INCOMPLÈTE : " + error.localizedDescription }
            // une piste restée muette n'a pas de fichier
            for s in stems {
                do { try s.close(beats: whole ? Int(i.bars) * 4 : 0) } catch { p = p ?? "PRISE INCOMPLÈTE : " + error.localizedDescription }
                if s.peak < 1e-5 { try? FileManager.default.removeItem(at: s.url) }
            }
            let apart = Recorder.stems(of: f.url), any = stems.contains { $0.peak >= 1e-5 }
            if !stems.isEmpty, !any { rmdir(apart.path) }
            if f.frames == 0 { try? FileManager.default.removeItem(at: f.url) } else {
                // le nom dit ce que c'est : les mesures et le tempo, ou la durée si elle a été coupée
                let s = Double(f.frames) / Double(WavFile.rate)
                let what = whole ? "\(i.bars) mes \(Takes.tempo(Double(i.bars) * 240 / s)) BPM" : "coupée à \(Takes.clock(s).replacingOccurrences(of: ":", with: "m"))"
                let to = Recorder.free("\(title) - \(what)", in: f.url.deletingLastPathComponent())
                kept = (try? FileManager.default.moveItem(at: f.url, to: to)) == nil ? f.url : to
                if any, kept == to, (try? FileManager.default.moveItem(at: apart, to: Recorder.stems(of: to))) == nil { p = p ?? "LES PISTES SONT RESTÉES DANS « \(apart.lastPathComponent) »" }
            }
        }
        file = nil; stems = []
        lock.lock(); current = nil; lock.unlock()
        DispatchQueue.main.async { [self] in
            if tr_take_state().phase != 0 { _ = tr_take_end(true) }      // le disque a lâché avant la fin
            busy = false
            if let u = kept { onTake?(u) }
            if let p { onProblem?(p) }
        }
    }
    static func clean(_ n: String) -> String { n.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") }
    static func free(_ base: String, in folder: URL) -> URL {
        var u = folder.appendingPathComponent(base + ".wav"), n = 2
        while FileManager.default.fileExists(atPath: u.path) || FileManager.default.fileExists(atPath: stems(of: u).path) { u = folder.appendingPathComponent("\(base) (\(n)).wav"); n += 1 }
        return u
    }
}
