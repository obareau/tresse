import AppKit
import Carbon.HIToolbox

/// Ce qui se règle : un bouton de piste, un bouton général, ou une qualité du pas choisi.
enum Dial: Hashable { case param(Int), global(Int), step(Int) }
enum Zone: Hashable {
    case play, rec, take, bars, split, shelf, hold(Int), when, tempo, sounds, motifs, song, scale, arp, lfo, vary, moves, groove, chord, macro, wav, recall, melt, cross, scene, dial(Dial), engine(Int), pattern(Int), page(Int), follow
    case track(Int), mute(Int), solo(Int), level(Int), pad(Int, Int), octave(Int), key(Int)
}

/// La géométrie de la façade.
enum Face {
    static let size = CGSize(width: 1360, height: 850)
    static let screen = CGRect(x: 40, y: 84, width: 716, height: 270)
    static let grid = CGRect(x: 26, y: 372, width: 1112, height: 352), mix = CGRect(x: 1152, y: 372, width: 182, height: 352)
    static let stepTray = CGRect(x: 26, y: 738, width: 282, height: 94), piano = CGRect(x: 322, y: 738, width: 394, height: 94), holds = CGRect(x: 836, y: 738, width: 186, height: 94), master = CGRect(x: 1036, y: 738, width: 298, height: 94)
    /// Ce que CASSE fait au son, à côté de ses deux boutons.
    static let broken = CGRect(x: 1273, y: 486, width: 56, height: 44)
    static let vu = CGRect(x: 1263, y: 754, width: 60, height: 62)
    static let whites = 15, keyCount = 25                         // deux octaves, d'un do à l'autre
    static let blackIn: Set<Int> = [1, 3, 6, 8, 10]

    static func pad(_ t: Int, _ i: Int) -> CGRect { CGRect(x: 322 + CGFloat(i) * 49.5 + CGFloat(i / 4) * 7, y: 400 + CGFloat(t) * 40, width: 45, height: 33) }
    static func row(_ t: Int) -> CGFloat { 400 + CGFloat(t) * 40 }

    static let dials: [(Dial, CGPoint, CGFloat)] = {
        var d: [(Dial, CGPoint, CGFloat)] = []
        for (i, p) in [P.harm, P.timbre, P.morph].enumerated() { d.append((.param(p), CGPoint(x: 828 + CGFloat(i) * 106, y: 238), 33)) }
        for (i, p) in [P.fmAmt, P.timbreAmt, P.morphAmt].enumerated() { d.append((.param(p), CGPoint(x: 828 + CGFloat(i) * 106, y: 327), 17)) }
        for (i, p) in [P.decay, P.color, P.tune].enumerated() { d.append((.param(p), CGPoint(x: 1142 + CGFloat(i) * 74, y: 238), 22)) }
        for (i, p) in [P.aux, P.glide, P.hold].enumerated() { d.append((.param(p), CGPoint(x: 1142 + CGFloat(i) * 74, y: 327), 17)) }
        for (i, p) in [P.filter, P.drive, P.pan, P.crush, P.stutter, nil, P.delay, P.reverb, P.level, P.lfoRate, P.lfoAmt, P.lfoDest].enumerated() {
            if let p = p { d.append((.param(p), CGPoint(x: 1185 + CGFloat(i % 3) * 58, y: 438 + CGFloat(i / 3) * 71), 18)) }
        }
        for i in 0..<5 { d.append((.step(i), CGPoint(x: 58 + CGFloat(i) * 54.5, y: 797), 17)) }
        for (i, p) in [G.swing, G.dlyTime, G.dlyFeed, G.room, G.pump, G.satur, G.volume].enumerated() {
            d.append((.global(p), CGPoint(x: 1066 + CGFloat(i % 4) * 58 + (i > 3 ? 0 : 0), y: i < 4 ? 766 : 812), 12))
        }
        d.append((.global(G.macro), CGPoint(x: 776, y: 798), 29))
        return d
    }()

    static let zones: [(Zone, CGRect)] = {
        var z: [(Zone, CGRect)] = [(.play, CGRect(x: 262, y: 22, width: 52, height: 44)), (.rec, CGRect(x: 320, y: 22, width: 46, height: 44)), (.arp, CGRect(x: 372, y: 22, width: 46, height: 44)),
                                   (.sounds, CGRect(x: 194, y: 19, width: 60, height: 14)), (.motifs, CGRect(x: 194, y: 36.5, width: 60, height: 14)), (.song, CGRect(x: 194, y: 54, width: 60, height: 14)),
                                   (.tempo, CGRect(x: 428, y: 20, width: 112, height: 48)), (.take, CGRect(x: 1202, y: 22, width: 62, height: 44)),
                                   (.bars, CGRect(x: 1270, y: 20, width: 66, height: 15)), (.split, CGRect(x: 1270, y: 37, width: 66, height: 14)), (.shelf, CGRect(x: 1270, y: 53, width: 66, height: 15))]
        z.append((.lfo, CGRect(x: 1164, y: 694, width: 74, height: 19))); z.append((.moves, CGRect(x: 1246, y: 694, width: 76, height: 19)))
        z.append((.groove, CGRect(x: 1254, y: 372, width: 68, height: 15)))
        z.append((.macro, CGRect(x: 734, y: 738, width: 84, height: 18)))
        z.append((.hold(0), CGRect(x: 844, y: 746, width: 54, height: 78)))
        for i in 0..<4 { z.append((.hold(i + 1), CGRect(x: 904 + CGFloat(i % 2) * 56, y: 746 + CGFloat(i / 2) * 41, width: 52, height: 37))) }
        z.append((.when, CGRect(x: 206, y: 743, width: 94, height: 15)))
        for i in 0..<16 { z.append((.pattern(i), CGRect(x: 554 + CGFloat(i) * 40, y: 22, width: 35, height: 44))) }
        for i in 0..<24 { z.append((.engine(i), CGRect(x: 776 + CGFloat(i % 8) * 70, y: 82 + CGFloat(i / 8) * 28, width: 66, height: 23))) }
        z.append((.recall, CGRect(x: 776, y: 352, width: 136, height: 15))); z.append((.melt, CGRect(x: 918, y: 352, width: 136, height: 15)))
        z.append((.cross, CGRect(x: 1060, y: 352, width: 134, height: 15))); z.append((.scene, CGRect(x: 1200, y: 352, width: 134, height: 15)))
        z.append((.wav, CGRect(x: 1126, y: 166, width: 206, height: 23)))
        for (d, c, r) in dials { z.append((.dial(d), CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))) }
        for i in 0..<4 { z.append((.page(i), CGRect(x: 76 + CGFloat(i) * 26, y: 377, width: 23, height: 17))) }
        z.append((.follow, CGRect(x: 184, y: 377, width: 58, height: 17)))
        z.append((.vary, CGRect(x: 247, y: 377, width: 59, height: 17)))
        for t in 0..<trackCount {
            let y = row(t)
            z += [(.track(t), CGRect(x: 34, y: y, width: 110, height: 33)), (.level(t), CGRect(x: 150, y: y + 4, width: 92, height: 25)),
                  (.mute(t), CGRect(x: 249, y: y + 3, width: 27, height: 26)), (.solo(t), CGRect(x: 280, y: y + 3, width: 27, height: 26))]
            for i in 0..<16 { z.append((.pad(t, i), pad(t, i))) }
        }
        for (i, k) in [Zone.scale, .chord, .octave(1), .octave(-1)].enumerated() { z.append((k, CGRect(x: 328, y: 745 + CGFloat(i) * 20.3, width: 39, height: 17.5))) }
        let w = (piano.width - 60) / CGFloat(whites)
        var white = 0, blacks: [(Zone, CGRect)] = [], ivory: [(Zone, CGRect)] = []
        for n in 0..<keyCount where white <= whites {
            let x = piano.minX + 50 + CGFloat(white) * w
            if blackIn.contains(n % 12) { if white < whites { blacks.append((.key(n), CGRect(x: x - w * 0.3, y: 746, width: w * 0.6, height: 46))) } }
            else if white < whites { ivory.append((.key(n), CGRect(x: x, y: 746, width: w - 2.5, height: 78))); white += 1 }
        }
        return z + blacks + ivory                                    // les noires d'abord : elles sont dessus
    }()
    static let box = Dictionary(uniqueKeysWithValues: zones)

    static func hit(_ p: CGPoint) -> Zone? {
        zones.first { z, r in
            if case .dial(let d) = z, !isSwitch(d) { return hypot(p.x - r.midX, p.y - r.midY) <= r.width / 2 + 5 }
            if case .pad = z { return r.insetBy(dx: -2, dy: -3).contains(p) }
            return r.contains(p)
        }?.0
    }
    static func isSwitch(_ d: Dial) -> Bool { d == .param(P.hold) || d == .step(4) }

    /// Le piano de l'ordinateur, par place de touche : la rangée du milieu fait les blanches.
    static let piano2: [Int: Int] = {
        let k = [kVK_ANSI_A, kVK_ANSI_W, kVK_ANSI_S, kVK_ANSI_E, kVK_ANSI_D, kVK_ANSI_F, kVK_ANSI_T, kVK_ANSI_G, kVK_ANSI_Y, kVK_ANSI_H, kVK_ANSI_U, kVK_ANSI_J,
                 kVK_ANSI_K, kVK_ANSI_O, kVK_ANSI_L, kVK_ANSI_P, kVK_ANSI_Semicolon, kVK_ANSI_Quote]
        return Dictionary(uniqueKeysWithValues: k.enumerated().map { ($1, $0) })
    }()
    /// FILL et les effets à tenir, sur la rangée du bas, après les deux touches d'octave.
    static let holdKeys = [kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_B, kVK_ANSI_N, kVK_ANSI_M]
    static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8]

    /// Le caractère gravé sur chaque touche, selon la disposition du clavier (AZERTY, QWERTY…).
    static func legends() -> [Int: String] {
        var out: [Int: String] = [:]
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(), let p = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return out }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        data.withUnsafeBytes { raw in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return }
            for (code, n) in piano2.map({ ($0.key, $0.value) }) + holdKeys.enumerated().map({ ($1, 1000 + $0) }) {
                var dead: UInt32 = 0, count = 0, chars = [UniChar](repeating: 0, count: 4)
                if UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &count, &chars) == noErr, count > 0 {
                    out[n] = String(utf16CodeUnits: chars, count: count).uppercased()
                }
            }
        }
        return out
    }
}
