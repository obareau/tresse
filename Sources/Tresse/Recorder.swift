import CTresse
import Foundation

/// Un WAV 24 bits stéréo à 48 kHz : exactement ce que calcule la machine. L'en-tête est remis à jour chaque seconde,
/// donc un fichier interrompu reste lisible.
final class WavFile {
    static let rate = 48_000, frameBytes = 6
    let url: URL
    private let handle: FileHandle
    private(set) var frames = 0
    private var headed = 0

    init(_ url: URL) throws {
        self.url = url
        try WavFile.header(0).write(to: url, options: .withoutOverwriting)
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }
    private static func header(_ frames: Int) -> Data {
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        let bytes = frames * frameBytes
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes); d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(2); u32(rate); u32(rate * frameBytes); u16(frameBytes); u16(24)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        return d
    }
    func write(_ samples: UnsafeBufferPointer<Float>) throws {
        var d = Data(count: samples.count * 3)
        d.withUnsafeMutableBytes { (o: UnsafeMutableRawBufferPointer) in
            for (i, v) in samples.enumerated() {
                let s = max(-8_388_608, min(8_388_607, Int32((v * 8_388_608).rounded())))
                o[3 * i] = UInt8(truncatingIfNeeded: s); o[3 * i + 1] = UInt8(truncatingIfNeeded: s >> 8); o[3 * i + 2] = UInt8(truncatingIfNeeded: s >> 16)
            }
        }
        try handle.write(contentsOf: d)
        frames += samples.count / 2
        if frames - headed >= WavFile.rate { try stamp() }
    }
    private func stamp() throws {
        headed = frames
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: WavFile.header(frames))
        try handle.seekToEnd()
    }
    func close() throws { try stamp(); try handle.close() }
}

/// L'enregistreur : il vide la prise sur son propre fil, pendant que la musique joue.
final class Recorder {
    static let folder: URL = {
        if let p = ProcessInfo.processInfo.environment["TRESSE_SUPPORT"] { return URL(fileURLWithPath: p, isDirectory: true).appendingPathComponent("Prises", isDirectory: true) }
        return FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0].appendingPathComponent("Tresse", isDirectory: true)
    }()
    /// Une prise vient d'être rangée, ou a échoué (fil principal).
    var onTake: ((URL) -> Void)?, onProblem: ((String) -> Void)?

    private let queue = DispatchQueue(label: "tresse.prises", qos: .userInitiated), lock = NSLock()
    private var timer: DispatchSourceTimer?, file: WavFile?, elapsed: Double?
    private var buffer = [Float](repeating: 0, count: 2 * 16_384)
    private static let longest = 4 * 3600 * WavFile.rate        // 4 h : sous la limite de 4 Go d'un WAV

    /// La durée de la prise en cours ; rien s'il n'y en a pas.
    var seconds: Double? { lock.lock(); defer { lock.unlock() }; return elapsed }
    private func tell(_ s: Double?) { lock.lock(); elapsed = s; lock.unlock() }

    func toggle(_ name: String) { seconds == nil ? start(name) : stop() }
    private func start(_ name: String) {
        tell(0)
        queue.async { [self] in
            guard timer == nil else { return }
            do {
                try FileManager.default.createDirectory(at: Recorder.folder, withIntermediateDirectories: true)
                let f = DateFormatter()
                f.locale = Locale(identifier: "fr_FR"); f.dateFormat = "yyyy-MM-dd HH'h'mm ss"
                file = try WavFile(Recorder.free("Tresse " + Recorder.clean(name) + " " + f.string(from: Date()), in: Recorder.folder))
            } catch { return close("PRISE IMPOSSIBLE : " + error.localizedDescription) }
            tr_record(true)
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: .milliseconds(40))
            t.setEventHandler { [weak self] in self?.drain() }
            timer = t
            t.resume()
        }
    }
    /// Termine la prise ; attend qu'elle soit écrite.
    func stop() {
        queue.sync {
            guard timer != nil else { return }
            tr_record(false)
            Thread.sleep(forTimeInterval: 0.03)         // le bloc en cours finit d'arriver
            drain()
            if timer != nil { close(nil) }
        }
    }
    private func drain() {
        guard let f = file else { return }
        while case let n = Int(tr_record_read(&buffer, UInt32(buffer.count / 2))), n > 0 {
            do { try buffer.withUnsafeBufferPointer { try f.write(UnsafeBufferPointer(rebasing: $0[0..<(2 * n)])) } } catch {
                tr_record(false)
                return close("PRISE ARRÊTÉE : " + error.localizedDescription)
            }
        }
        tell(Double(f.frames) / Double(WavFile.rate))
        if tr_record_lost() { return close("PRISE ARRÊTÉE : LE DISQUE NE SUIT PAS") }
        if f.frames >= Recorder.longest { tr_record(false); close(nil) }
    }
    private func close(_ problem: String?) {
        timer?.cancel(); timer = nil
        var p = problem
        if let f = file {
            do { try f.close() } catch { p = p ?? "PRISE INCOMPLÈTE : " + error.localizedDescription }
            let u = f.url
            if f.frames == 0 { try? FileManager.default.removeItem(at: u) } else { DispatchQueue.main.async { self.onTake?(u) } }
        }
        file = nil
        tell(nil)
        if let p { DispatchQueue.main.async { self.onProblem?(p) } }
    }
    static func clean(_ n: String) -> String { n.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") }
    static func free(_ base: String, in folder: URL) -> URL {
        var u = folder.appendingPathComponent(base + ".wav"), n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = folder.appendingPathComponent("\(base) (\(n)).wav"); n += 1 }
        return u
    }
}
