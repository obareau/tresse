import AVFoundation
import CTresse

/// Ce qui entre par la carte son, pour en faire un WAV sur une piste. Chaque bloc arrive avec son heure : la prise se découpe après coup,
/// exactement entre deux débuts de mesure tels qu'on les a entendus.
final class Intake {
    /// L'entrée choisie : la carte, et la voie (0 : les deux premières ensemble).
    struct Pick: Equatable { var uid: String, voice: Int }
    enum Phase: Equatable { case closed, open, armed, taking, ending }
    private(set) var phase = Phase.closed
    private(set) var level: Float = 0
    var pick: Pick? {
        didSet { if let p = pick { UserDefaults.standard.set(["carte": p.uid, "voie": p.voice] as [String: Any], forKey: "entree") }; shift = UserDefaults.standard.integer(forKey: key) }
    }
    /// Combien de mesures ; 0 : libre.
    var bars = 1
    static let choices = [1, 2, 4, 0]
    /// Ce qu'il faut ajouter au retard annoncé par la carte, en millisecondes.
    var shift = 0 { didSet { shift = max(-200, min(200, shift)); if pick != nil { UserDefaults.standard.set(shift, forKey: key) } } }
    private var key: String { "entree-calage " + (pick?.uid ?? "") }
    /// La prise finie, à 48 kHz, et ses temps (0 : aucun). Rien : elle n'a pas abouti, et pourquoi.
    var done: ([Float], Int) -> Void = { _, _ in }, failed: (String) -> Void = { _ in }
    /// Une seconde, dans l'unité des heures reçues.
    var second = Audio.second

    init() { if let d = UserDefaults.standard.dictionary(forKey: "entree"), let u = d["carte"] as? String { pick = Pick(uid: u, voice: d["voie"] as? Int ?? 0); shift = UserDefaults.standard.integer(forKey: key) } }
    deinit { close() }

    // MARK: la carte

    /// Ce dont le fil audio a besoin, hors de portée de Swift.
    private struct Line { var unit: AudioUnit?, list: UnsafeMutableAudioBufferListPointer, mono: UnsafeMutablePointer<Float>, room: UInt32, a: Int, b: Int, late: Double }
    private var line: UnsafeMutablePointer<Line>?, rate = 48_000.0, card: Device?, fed = 0.0, looked = 0.0
    private static let listen: AURenderCallback = { ref, flags, time, _, frames, _ in
        let l = ref.assumingMemoryBound(to: Line.self)
        guard let u = l.pointee.unit, frames <= l.pointee.room else { return noErr }
        for i in 0..<l.pointee.list.count { l.pointee.list[i].mDataByteSize = frames * 4 }
        let e = AudioUnitRender(u, flags, time, 1, frames, l.pointee.list.unsafeMutablePointer)
        guard e == noErr, let a = l.pointee.list[l.pointee.a].mData?.assumingMemoryBound(to: Float.self), let b = l.pointee.list[l.pointee.b].mData?.assumingMemoryBound(to: Float.self) else { return e }
        for i in 0..<Int(frames) { l.pointee.mono[i] = (a[i] + b[i]) * 0.5 }
        let t = time.pointee.mFlags.contains(.hostTimeValid) ? time.pointee.mHostTime : mach_absolute_time()
        _ = tr_in_push(l.pointee.mono, frames, Double(t) - l.pointee.late)
        return noErr
    }
    /// Demande l'accès si besoin, puis ouvre.
    func listen(then f: @escaping () -> Void = {}) {
        guard phase == .closed else { return f() }
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else { return failed("L'entrée ne s'ouvre que dans l'app") }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: if open() { f() }
        case .notDetermined: AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { if ok { if self.phase != .closed || self.open() { f() } } else { self.failed("Sans accès au micro, Tresse n'entend rien") } } }
        default: failed("Entrée refusée par macOS : Réglages Système → Confidentialité et sécurité → Micro → Tresse")
        }
    }
    private func open() -> Bool {
        let all = Device.inputs()
        guard let d = pick.flatMap({ p in all.first { $0.uid == p.uid } }) ?? (pick == nil ? Device.standardInput() ?? all.first : nil) else { failed(pick == nil ? "Aucune entrée son sur ce Mac" : "L'entrée choisie est débranchée"); return false }
        if pick == nil { pick = Pick(uid: d.uid, voice: 0) }
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0), made: AudioUnit?
        guard let c = AudioComponentFindNext(nil, &desc), AudioComponentInstanceNew(c, &made) == noErr, let u = made else { failed("L'entrée ne s'ouvre pas"); return false }
        func set<T>(_ p: AudioUnitPropertyID, _ s: AudioUnitScope, _ bus: UInt32, _ v: T) -> Bool { var v = v; return AudioUnitSetProperty(u, p, s, bus, &v, UInt32(MemoryLayout<T>.size)) == noErr }
        func fail() -> Bool { AudioComponentInstanceDispose(u); failed("« \(d.name) » ne s'ouvre pas"); return false }
        var f = AudioStreamBasicDescription(), n = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, UInt32(1)), set(kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, UInt32(0)), set(kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, d.id),
              AudioUnitGetProperty(u, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, &f, &n) == noErr, f.mSampleRate > 0, f.mChannelsPerFrame > 0 else { return fail() }
        let voices = Int(f.mChannelsPerFrame), room: UInt32 = 8192
        rate = f.mSampleRate
        let mine = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved, mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: UInt32(voices), mBitsPerChannel: 32, mReserved: 0)
        guard set(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, mine), set(kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, room) else { return fail() }
        let list = AudioBufferList.allocate(maximumBuffers: voices)
        for i in 0..<voices { list[i] = AudioBuffer(mNumberChannels: 1, mDataByteSize: room * 4, mData: calloc(Int(room), 4)) }
        let v = min(pick?.voice ?? 0, voices), l = UnsafeMutablePointer<Line>.allocate(capacity: 1)
        l.initialize(to: Line(unit: u, list: list, mono: .allocate(capacity: Int(room)), room: room, a: max(0, v - 1), b: v == 0 ? min(1, voices - 1) : v - 1, late: Double(d.delay()) / rate * second))
        line = l
        guard set(kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, AURenderCallbackStruct(inputProc: Self.listen, inputProcRefCon: UnsafeMutableRawPointer(l))), AudioUnitInitialize(u) == noErr, AudioOutputUnitStart(u) == noErr else {
            free(l); line = nil; failed("« \(d.name) » ne s'ouvre pas"); return false
        }
        tr_in_clear(); forget(); card = d; fed = CACurrentMediaTime(); looked = fed; phase = .open
        return true
    }
    private func free(_ l: UnsafeMutablePointer<Line>) {
        if let u = l.pointee.unit { AudioOutputUnitStop(u); AudioUnitUninitialize(u); AudioComponentInstanceDispose(u) }
        for b in l.pointee.list { Darwin.free(b.mData) }
        Darwin.free(l.pointee.list.unsafeMutablePointer); l.pointee.mono.deallocate(); l.deinitialize(count: 1); l.deallocate()
    }
    func close() {
        if let l = line { free(l) }
        line = nil; card = nil; phase = .closed; level = 0; tr_in_clear(); forget()
    }
    /// Pour les essais : tout sauf la carte.
    func pretend(rate r: Double, second s: Double) { close(); rate = r; second = s; phase = .open }

    // MARK: ce qu'on a entendu

    private var heard: [Float] = [], marks: [(at: Int, host: Double)] = [], chunk = [Float](repeating: 0, count: 8192), scanned = 0
    private func forget() { heard = []; marks = []; scanned = 0 }
    private func pull() {
        var h = 0.0, top: Float = 0
        while case let n = Int(tr_in_pull(&chunk, UInt32(chunk.count), &h)), n > 0 {
            fed = CACurrentMediaTime()
            if h >= 0 { marks.append((heard.count, h)) }
            for i in 0..<n { top = max(top, abs(chunk[i])) }
            heard.append(contentsOf: chunk[0..<n])
        }
        level = max(top, level * 0.9)
        // au repos, trois secondes suffisent
        let room = Int(rate * 3)
        if phase == .open || phase == .armed, heard.count > room * 2 { let cut = heard.count - room; heard.removeFirst(cut); marks = marks.compactMap { $0.at >= cut ? ($0.at - cut, $0.host) : nil }; scanned = max(0, scanned - cut) }
    }
    /// L'échantillon entendu à cette heure.
    private func index(_ host: Double) -> Int? { (marks.last { $0.host <= host } ?? marks.first).map { $0.at + Int(((host - $0.host) / second * rate).rounded()) } }
    private func host(_ i: Int) -> Double? { (marks.last { $0.at <= i } ?? marks.first).map { $0.host + Double(i - $0.at) / rate * second } }

    // MARK: la prise

    private var target: Double?, from = 0.0, to: Double?, beats = 0, synced = false, last = tr_clock(), want = 1, stopping = false
    /// Mesures écoulées, et prévues.
    private(set) var at = 0.0
    var aimed: Int { want }
    var busy: Bool { phase == .armed || phase == .taking || phase == .ending }
    /// La touche PRENDRE : arme, puis termine ou annule.
    func press() {
        switch phase {
        case .closed: listen { [weak self] in if self?.phase == .open { self?.arm() } }
        case .open: arm()
        case .armed: cancel()
        case .taking: if synced, want == 0 { stopping = true } else if want == 0 { to = host(heard.count) ; phase = .ending } else { cancel() }
        case .ending: break
        }
    }
    func cancel() { if busy { phase = .open; target = nil; to = nil } }
    private func arm() { pull(); phase = .armed; target = nil; to = nil; at = 0; want = bars; beats = 0; stopping = false; scanned = heard.count; last = tr_clock_now() }

    func tick() {
        guard phase != .closed else { return }
        pull()
        if let d = card, case let now = CACurrentMediaTime(), now - looked > 0.5 {
            looked = now
            if now - fed > 2 { close(); return failed("« \(d.name) » n'envoie plus rien : l'entrée est fermée") }
            if case let r = d.rate, r > 0, abs(r - rate) > 1 { let was = busy; close(); if open(), was { failed("« \(d.name) » a changé de fréquence : recommence la prise") }; return }
        }
        guard busy else { return }
        let c = tr_clock_now(); defer { last = c }
        if phase == .armed {
            if c.playing {
                if target == nil || c.pos < last.pos || !last.playing { let bar = (c.pos - c.start) / 16; target = c.start + 16 * (!last.playing && bar < 0.25 ? 0 : bar.rounded(.up)) }
                if let t = target, c.pos >= t { from = c.host - (c.pos - t) * c.step; synced = true; phase = .taking }
            } else {
                // Tresse est à l'arrêt : le premier son qui arrive donne le départ
                target = nil
                if let i = heard[scanned...].firstIndex(where: { abs($0) > 0.02 }), let h = host(max(0, i - Int(rate * 0.004))) {
                    from = h; synced = false; phase = .taking; beats = want * 4
                    if want > 0 { to = from + Double(want * 16) * c.step }
                }
                scanned = heard.count
            }
        }
        if phase == .taking {
            if synced, let t = target {
                if !c.playing || c.pos < last.pos {     // arrêtée en route : les mesures finies restent
                    let n = Int((last.pos - t) / 16); if n < 1 { cancel(); return failed("Arrêté avant la fin de la première mesure : rien n'est gardé") }
                    beats = n * 4; to = from + Double(n * 16) * last.step; phase = .ending
                } else {
                    at = (c.pos - t) / 16
                    if want == 0, stopping { want = max(1, Int(at.rounded(.up))) }
                    let most = Int(Double(TR_WAV_MAX) / Double(TR_RATE) / (16 * c.step / second)), n = want > 0 ? min(want, max(1, most)) : max(1, most)
                    if at >= Double(n) { beats = n * 4; to = c.host - (c.pos - t - Double(n * 16)) * c.step; phase = .ending }
                }
            } else {
                let now = host(heard.count) ?? from; at = (now - from) / (16 * c.step)
                if let e = to, now >= e { phase = .ending } else if now - from > 179 * second { to = now; beats = 0; phase = .ending }
            }
        }
        if phase == .ending, let e = to {
            let push = Double(shift) / 1000 * second
            guard let a = index(from + push), let b = index(e + push) else { cancel(); return failed("L'entrée n'a rien envoyé") }
            guard b <= heard.count else { if (c.host - e) / second > 2 { cancel(); failed("L'entrée s'est arrêtée en route") }; return }
            guard a >= 0, b - a > 480 else { cancel(); return failed("La prise est trop courte") }
            let v = Array(heard[a..<b]), long = Int(((e - from) / second * Double(TR_RATE)).rounded()), b4 = beats
            cancel()
            guard v.contains(where: { abs($0) > 0.003 }) else { return failed("Rien entendu : vérifie l'entrée et la voie") }
            guard let out = try? Waves.at48(v, rate, long) else { return failed("La prise ne se lit pas") }
            done(out, b4)
        }
    }
}
