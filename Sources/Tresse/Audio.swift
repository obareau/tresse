import AVFoundation
import CTresse

/// La sortie son. C'est aussi l'horloge du séquenceur : sans elle, une minuterie prend le relais.
final class Audio {
    private var engine = AVAudioEngine()
    private var fallback: Timer?, observer: NSObjectProtocol?, restart: DispatchWorkItem?
    private var watching = false
    private let lateness = UnsafeMutablePointer<Double>.allocate(capacity: 1)
    /// Une seconde, dans l'unité de mach_absolute_time.
    static let second: Double = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return 1e9 * Double(t.denom) / Double(t.numer) }()
    let muted = ProcessInfo.processInfo.environment["TRESSE_MUTE"] == "1"
    private(set) var problem: String?, detail = ""
    /// La carte qui joue en ce moment.
    private(set) var device: Device?
    /// La carte choisie ; rien : on suit la sortie du Mac. Débranchée, elle reste choisie et reprend à son retour.
    var chosen: String? = UserDefaults.standard.string(forKey: "sortie") {
        didSet { UserDefaults.standard.set(chosen, forKey: "sortie"); start() }
    }
    var label: String {
        if muted { return "MUET (ESSAI)" }
        return problem ?? device?.name ?? "—"
    }

    func start() {
        stop()
        if !watching {
            watching = true
            Device.watch { [weak self] in
                guard let self else { return }
                let next = self.wanted()
                if next != self.device || !self.engine.isRunning { self.startSoon() }
            }
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        engine = AVAudioEngine()
        let late = lateness, perFrame = Self.second / 48_000
        late.pointee = 0
        let source = AVAudioSourceNode(format: format) { _, time, frames, list in
            let b = UnsafeMutableAudioBufferListPointer(list)
            guard let l = b[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let t = time.pointee.mFlags.contains(.hostTimeValid) ? time.pointee.mHostTime : mach_absolute_time()
            tr_render_at(l, b.count > 1 ? b[1].mData?.assumingMemoryBound(to: Float.self) : nil, frames, Double(t) + late.pointee, perFrame)
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = muted ? 0 : 1
        do {
            guard let d = wanted(), let unit = engine.outputNode.audioUnit else { throw CocoaError(.featureUnsupported) }
            var id = d.id, frames: UInt32 = 256         // un petit bloc : les touches répondent tout de suite
            let e = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            guard e == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(e)) }
            AudioUnitSetProperty(unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &frames, 4)
            // Toujours en stéréo, sur les voies 1 et 2 : une interface à 18 sorties ne brouille rien.
            let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48_000, channels: 2))
            engine.prepare()
            try engine.start()
            late.pointee = engine.outputNode.presentationLatency * Self.second      // ce que la carte ajoute : le MIDI et Link tombent avec ce qu'on entend
            device = d
            problem = nil
        } catch {
            device = nil
            detail = "\(error)"
            problem = "PAS DE SORTIE SON"
            runSilently()
        }
        // La carte change de réglage en route : le moteur s'arrête, on le relance.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, !self.engine.isRunning else { return }
            self.startSoon()
        }
    }

    private func wanted() -> Device? {
        if let c = chosen, let d = Device.all().first(where: { $0.uid == c }) { return d }
        return Device.standard() ?? Device.all().first
    }

    /// Un branchement envoie plusieurs avis d'affilée : on ne relance qu'une fois.
    private func startSoon() {
        restart?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.start() }
        restart = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    func stop() {
        restart?.cancel()
        if let o = observer { NotificationCenter.default.removeObserver(o) }
        observer = nil
        fallback?.invalidate()
        fallback = nil
        engine.stop()
    }

    private func runSilently() {
        var last = CACurrentMediaTime(), waited = 0.0
        var l = [Float](repeating: 0, count: 4800), r = l
        let t = Timer(timeInterval: 0.015, repeats: true) { [weak self] _ in
            let now = CACurrentMediaTime(), n = min(4800, Int((now - last) * 48_000))
            waited += now - last
            last = now
            tr_render_at(&l, &r, UInt32(n), Double(mach_absolute_time()), Self.second / 48_000)
            if waited > 3 { self?.start() }             // une sortie est peut-être revenue
        }
        RunLoop.main.add(t, forMode: .common)
        fallback = t
    }
}
