import AppKit
import AVFoundation
import CTresse

/// Une prise sur l'étagère.
struct Take: Equatable {
    let url: URL, date: Date, seconds: Double, beats: Int, wave: [Float]
    var stems: [URL] = []                   // ses pistes séparées, s'il y en a
    var name: String { url.deletingPathExtension().lastPathComponent }
    /// Le nom sans les mesures et le tempo : la cassette les écrit déjà dessous.
    var title: String { bars == nil ? name : name.replacingOccurrences(of: #" - \d+ mes [\d.]+ BPM"#, with: "", options: .regularExpression) }
    var bars: Int? { beats > 0 && beats % 4 == 0 ? beats / 4 : nil }
    /// Ce qu'on lit sous la fenêtre de la cassette.
    var label: String { (bars.map { "\($0) MES · \(Takes.tempo(Double(beats) * 60 / seconds)) BPM · " } ?? "") + Takes.clock(seconds) }
}

/// L'étagère : les WAV du dossier des prises, le plus récent d'abord, et de quoi les réécouter.
final class Takes: NSObject, AVAudioPlayerDelegate {
    static func tempo(_ b: Double) -> String { let r = (b * 10).rounded() / 10; return r == r.rounded() ? "\(Int(r))" : String(format: "%.1f", r) }
    static func clock(_ s: Double) -> String { String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }

    private(set) var all: [Take] = []
    var onChange: (() -> Void)?, output: (() -> String?)?
    var loop = false { didSet { player?.numberOfLoops = loop ? -1 : 0 } }
    private let queue = DispatchQueue(label: "tresse.etagere", qos: .utility)
    private var known: [String: Take] = [:]             // sur la file : une prise déjà lue n'est pas relue
    private var player: AVAudioPlayer?
    private(set) var playing: URL?
    /// Où en est l'écoute, de 0 à 1.
    var progress: Double { player.map { $0.duration > 0 ? $0.currentTime / $0.duration : 0 } ?? 0 }

    func reload(except writing: URL?, then done: (() -> Void)? = nil) {
        let folder = Recorder.folder
        queue.async { [self] in
            let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
            let f = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)) ?? []
            var next: [String: Take] = [:]
            for u in f where u.pathExtension.lowercased() == "wav" && u.lastPathComponent != writing?.lastPathComponent {
                let v = try? u.resourceValues(forKeys: Set(keys)), d = v?.contentModificationDate ?? .distantPast, k = "\(u.path) \(d.timeIntervalSince1970) \(v?.fileSize ?? 0)"
                next[k] = known[k] ?? Takes.read(u, d)
                let apart = (try? FileManager.default.contentsOfDirectory(at: Recorder.stems(of: u), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
                next[k]?.stems = apart.filter { $0.pathExtension.lowercased() == "wav" }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            }
            known = next
            let list = next.values.sorted { $0.date == $1.date ? $0.name < $1.name : $0.date > $1.date }
            DispatchQueue.main.async { self.all = list; self.onChange?(); done?() }
        }
    }
    /// La durée, le nombre de temps, et l'allure de l'onde en 64 traits.
    private static func read(_ u: URL, _ d: Date) -> Take? {
        guard let f = try? AVAudioFile(forReading: u), f.length > 0, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 2048) else { return nil }
        var w = [Float](repeating: 0, count: 64)
        for i in 0..<64 {
            f.framePosition = f.length * Int64(i) / 64
            guard (try? f.read(into: b, frameCount: 2048)) != nil, let c = b.floatChannelData else { break }
            for n in 0..<Int(b.frameLength) { w[i] = max(w[i], abs(c[0][n])) }
        }
        let beats = beats(of: u)
        let top = max(0.05, w.max() ?? 1)
        return Take(url: u, date: d, seconds: Double(f.length) / f.fileFormat.sampleRate, beats: beats, wave: w.map { $0 / top })
    }
    /// Le nombre de temps que le fichier dit contenir ; 0 s'il n'en dit rien.
    static func beats(of u: URL) -> Int {
        var beats = 0
        if let h = try? FileHandle(forReadingFrom: u) {
            let head = (try? h.read(upToCount: 4096)) ?? Data(); try? h.close()
            if let r = head.range(of: Data("acid".utf8)), r.lowerBound + 24 <= head.count { beats = (0..<4).reduce(0) { $0 | Int(head[r.lowerBound + 20 + $1]) << (8 * $1) } }
        }
        return beats > 100_000 ? 0 : beats
    }

    /// Écoute une prise, sur la sortie choisie dans Tresse ; la même : l'arrête.
    func toggle(_ t: Take) throws {
        let same = playing == t.url
        stop()
        if same { return }
        let p = try AVAudioPlayer(contentsOf: t.url)
        p.delegate = self; p.numberOfLoops = loop ? -1 : 0
        if let d = output?() { p.currentDevice = d }
        if ProcessInfo.processInfo.environment["TRESSE_MUTE"] == "1" { p.volume = 0 }
        guard p.play() else { throw CocoaError(.fileReadUnknown) }
        player = p; playing = t.url
    }
    func stop() { player?.stop(); player = nil; playing = nil }
    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully: Bool) { if p === player { stop(); onChange?() } }

    /// Renomme sans jamais en écraser une autre.
    func rename(_ t: Take, _ n: String) throws -> URL {
        let to = Recorder.free(Recorder.clean(n), in: t.url.deletingLastPathComponent())
        if playing == t.url { stop() }
        try FileManager.default.moveItem(at: t.url, to: to)
        if !t.stems.isEmpty { try FileManager.default.moveItem(at: Recorder.stems(of: t.url), to: Recorder.stems(of: to)) }
        return to
    }
    func trash(_ t: Take) throws { if playing == t.url { stop() }; try FileManager.default.trashItem(at: t.url, resultingItemURL: nil)
        if !t.stems.isEmpty { try FileManager.default.trashItem(at: Recorder.stems(of: t.url), resultingItemURL: nil) } }
}
