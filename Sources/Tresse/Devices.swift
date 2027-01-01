import CoreAudio
import Foundation

/// Les cartes son qui ont une sortie.
struct Device: Equatable {
    let id: AudioDeviceID, uid: String, name: String

    private static func addr(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func text(_ id: AudioDeviceID, _ s: AudioObjectPropertySelector) -> String? {
        var a = addr(s), v: Unmanaged<CFString>?, n = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == noErr else { return nil }
        return v?.takeRetainedValue() as String?
    }
    private static func channels(_ id: AudioDeviceID, _ side: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> Int {
        var a = addr(kAudioDevicePropertyStreamConfiguration, side), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n) == noErr, n > 0 else { return 0 }
        let p = UnsafeMutableRawPointer.allocate(byteCount: Int(n), alignment: 16); defer { p.deallocate() }
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, p) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(p.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) }
    }
    static func all() -> [Device] { list(kAudioDevicePropertyScopeOutput) }
    static func inputs() -> [Device] { list(kAudioDevicePropertyScopeInput) }
    var voices: Int { Self.channels(id, kAudioDevicePropertyScopeInput) }
    var rate: Double { var a = Self.addr(kAudioDevicePropertyNominalSampleRate), v = 0.0, n: UInt32 = 8; return AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == noErr ? v : 0 }
    /// Le retard de l'entrée, en échantillons : celui de la carte et celui de son premier flux.
    func delay() -> Int {
        func number(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> Int { var a = Self.addr(s, scope), v: UInt32 = 0, n: UInt32 = 4; return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v) == noErr ? Int(v) : 0 }
        var a = Self.addr(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeInput), s = AudioStreamID(0), n: UInt32 = 4
        let first = AudioObjectGetPropertyData(id, &a, 0, nil, &n, &s) == noErr ? number(s, kAudioStreamPropertyLatency, kAudioObjectPropertyScopeGlobal) : 0
        return number(id, kAudioDevicePropertyLatency, kAudioDevicePropertyScopeInput) + first
    }
    static func standardInput() -> Device? {
        var a = addr(kAudioHardwarePropertyDefaultInputDevice), id = AudioDeviceID(0), n = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &n, &id) == noErr else { return nil }
        return inputs().first { $0.id == id }
    }
    private static func list(_ side: AudioObjectPropertyScope) -> [Device] {
        var a = addr(kAudioHardwarePropertyDevices), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &n) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(n) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &n, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard channels(id, side) > 0, let u = text(id, kAudioDevicePropertyDeviceUID), let s = text(id, kAudioObjectPropertyName), !u.hasPrefix("CADefaultDeviceAggregate") else { return nil }
            return Device(id: id, uid: u, name: s)
        }
    }
    static func standard() -> Device? {
        var a = addr(kAudioHardwarePropertyDefaultOutputDevice), id = AudioDeviceID(0), n = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &n, &id) == noErr else { return nil }
        return all().first { $0.id == id }
    }
    /// Prévient quand on branche, débranche, ou change la sortie du Mac.
    static func watch(_ f: @escaping () -> Void) {
        for s in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] { var a = addr(s); AudioObjectAddPropertyListenerBlock(system, &a, .main) { _, _ in f() } }
    }
}
