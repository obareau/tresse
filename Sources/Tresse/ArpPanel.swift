import AppKit
import CTresse

/// Les réglages de l'arpégiateur, sur l'écran de la tresse.
final class ArpPanel {
    enum Spot: Hashable { case on, latch, steps, mode(Int), rate(Int), octave(Int), order(Int), dir(Int), chord(Int), before, after, pick, gate }
    var arp: () -> Arp = { Arp() }, change: (String, (inout Arp) -> Void) -> Void = { _, _ in }, live: ((inout Arp) -> Void) -> Void = { _ in }
    var pick: () -> Void = {}, hold: (Bool) -> Void = { _ in }
    var hovered: Spot?
    private var dragging = false

    private static let gate = CGRect(x: 528, y: 213, width: 176, height: 18), roll = CGRect(x: 12, y: 156, width: 502, height: 77)
    static let fixed: [(Spot, CGRect)] = {
        var z: [(Spot, CGRect)] = [(.steps, CGRect(x: 250, y: 5, width: 146, height: 18)), (.latch, CGRect(x: 404, y: 5, width: 150, height: 18)), (.on, CGRect(x: 562, y: 5, width: 142, height: 18)),
                                   (.mode(0), CGRect(x: 12, y: 30, width: 100, height: 20)), (.mode(1), CGRect(x: 115, y: 30, width: 100, height: 20)),
                                   (.before, CGRect(x: 528, y: 189, width: 30, height: 20)), (.after, CGRect(x: 561, y: 189, width: 30, height: 20)), (.pick, CGRect(x: 594, y: 189, width: 110, height: 20)), (.gate, gate)]
        for i in 0..<6 { z.append((.rate(i), CGRect(x: 268 + CGFloat(i) * 43, y: 30, width: 40, height: 20))) }
        for i in 0..<4 { z.append((.octave(i + 1), CGRect(x: 578 + CGFloat(i) * 32, y: 30, width: 30, height: 20))) }
        return z
    }()
    static let orders: [(Spot, CGRect)] = (0..<22).map { (.order($0), CGRect(x: 12 + CGFloat($0 % 8) * 86.6, y: 57 + CGFloat($0 / 8) * 23, width: 84, height: 20)) }
    static let chords: [(Spot, CGRect)] = (0..<15).map { (.chord($0), CGRect(x: 66 + CGFloat($0) * 42.6, y: 129, width: 40.5, height: 18)) }
    static let dirs: [(Spot, CGRect)] = (0..<4).map { (.dir($0), CGRect(x: 66 + CGFloat($0) * 128, y: 64, width: 124, height: 22)) }
    private func spots(_ a: Arp) -> [(Spot, CGRect)] { Self.fixed + (a[A.mode] == 0 ? Self.orders + Self.chords : Self.dirs) }
    func at(_ q: CGPoint) -> Spot? { spots(arp()).first { $0.1.insetBy(dx: -1, dy: -1).contains(q) }?.0 }

    func down(_ q: CGPoint) {
        guard let s = at(q) else { return }
        func put(_ k: Int, _ v: Int) { change("Arpège") { $0[k] = v } }
        let a = arp()
        switch s {
        case .on: put(A.on, 1 - a[A.on])
        case .latch: put(A.latch, 1 - a[A.latch])
        case .steps: change("Arpège") { $0[A.steps] = 1 - $0[A.steps]; if $0[A.steps] == 1 { $0[A.on] = 1 } }
        case .mode(let i): put(A.mode, i)
        case .rate(let i): put(A.rate, i)
        case .octave(let i): put(A.octaves, i)
        case .order(let i): put(A.order, i)
        case .dir(let i): put(A.dir, i)
        case .chord(let i): put(A.chord, i)
        case .before: next(-1)
        case .after: next(1)
        case .pick: pick()
        case .gate: dragging = true; hold(true); drag(q)
        }
    }
    func drag(_ q: CGPoint) { if dragging { let v = Float((q.x - Self.gate.minX - 52) / (Self.gate.width - 58)); live { $0.v[A.gate] = max(0, min(1, v)) } } }
    func up() { if dragging { dragging = false; hold(false) } }
    /// Le motif suivant, tous styles à la file ; TOUT DROIT est avant le premier.
    func next(_ d: Int) {
        let all = [""] + arpLibrary.flatMap { s in s.motifs.map { s.style + "/" + $0.name } }, i = all.firstIndex(of: arp().motif) ?? 0
        change("Motif d'arpège") { $0.load(all[(i + d + all.count) % all.count]) }
    }

    private func hint(_ a: Arp) -> String {
        switch hovered {
        case .on: return "Met l'arpégiateur en marche sur cette piste · Majuscule-clic sur ARP fait pareil"
        case .latch: return "MAINTIEN : l'arpège continue quand tu lâches les touches ; un nouvel accord le remplace"
        case .steps: return "Chaque pas du séquenceur s'égrène jusqu'au suivant ; TELS QUELS : seul le clavier s'égrène"
        case .mode(let i): return i == 0 ? "Égrène les notes tenues ; le motif donne le rythme" : "Joue le motif tel qu'il est écrit, à partir de la dernière touche enfoncée"
        case .rate: return "La durée d'une note de l'arpège ; T : en triolets"
        case .octave: return "L'étendue, en octaves"
        case .order(let i): return A.orders[i].0 + " : " + A.orders[i].2
        case .dir: return "Le sens de lecture du motif"
        case .chord(let i): return i == 0 ? "Les notes tenues ; une note seule prend les hauteurs du motif, sur les octaves choisies" : "Une seule touche fait tout l'accord"
        case .before, .after, .pick: return "304 motifs, venus d'Arpège ; chacun règle aussi le débit, les octaves et le sens"
        case .gate: return "Raccourcit ou allonge toutes les notes ; au milieu, celles du motif"
        case nil: return a.on ? (a[A.mode] == 1 ? "Tiens une touche" : "Tiens un accord") + " au clavier ou en MIDI · REC écrit l'arpège dans les pas" : "L'arpégiateur est arrêté sur cette piste : ARP EN MARCHE, en haut à droite, le lance"
        }
    }

    func draw(track: Int, step: Int) {
        let a = arp(), ink = Ink.c(0xF2F2F2)
        Ink.text("ARPÈGE · PISTE \(track + 1)", 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        func chip(_ s: Spot, _ r: CGRect, _ t: String, _ on: Bool, _ size: CGFloat = 9.5) {
            (on ? Ink.orange : hovered == s ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(r, 4).fill()
            Ink.center(Ink.text(t, size, on ? Ink.black : ink, bold: true), r.midX, r.midY)
        }
        for (s, r) in spots(a) {
            switch s {
            case .on: chip(s, r, a.on ? "ARP EN MARCHE" : "ARP ARRÊTÉ", a.on, 10)
            case .latch: chip(s, r, "MAINTIEN", a[A.latch] == 1, 10)
            case .steps: chip(s, r, a[A.steps] == 1 ? "PAS ÉGRENÉS" : "PAS TELS QUELS", a[A.steps] == 1, 10)
            case .mode(let i): chip(s, r, ["ACCORD", "TRANSPOSÉ"][i], a[A.mode] == i)
            case .rate(let i): chip(s, r, A.rates[i], a[A.rate] == i)
            case .octave(let i): chip(s, r, "\(i)", a[A.octaves] == i)
            case .dir(let i): chip(s, r, A.dirs[i], a[A.dir] == i)
            case .chord(let i): chip(s, r, A.chords[i], a[A.chord] == i, 9)
            case .before: chip(s, r, "‹", false, 13)
            case .after: chip(s, r, "›", false, 13)
            case .pick: chip(s, r, "CHOISIR…", false)
            case .order(let i):
                let on = a[A.order] == i, o = A.orders[i].1
                (on ? Ink.orange : hovered == s ? Ink.c(0x3A3A3A) : Ink.c(0x1F1F1F)).setFill(); Ink.round(r, 4).fill()
                Ink.text(A.orders[i].0, 8, on ? Ink.black : ink, bold: true).draw(at: CGPoint(x: r.minX + 5, y: r.midY - 5))
                (on ? Ink.black : Ink.orange).setFill()
                for (k, n) in o.enumerated() { CGRect(x: r.maxX - 4 - CGFloat(o.count - k) * 2.7, y: r.maxY - 6 - CGFloat(n) * 2.7, width: 2.2, height: 2.2).fill() }
            case .gate:
                Ink.text("DURÉE", 9, ink, bold: true).draw(at: CGPoint(x: r.minX, y: r.midY - 6))
                let b = CGRect(x: r.minX + 52, y: r.midY - 2, width: r.width - 58, height: 4), x = b.minX + b.width * CGFloat(a.v[A.gate])
                Ink.c(0x2E2E2E).setFill(); Ink.round(b, 2).fill()
                Ink.c(0x5E5851).setFill(); CGRect(x: b.midX - 0.5, y: b.minY - 3, width: 1, height: 10).fill()
                Ink.orange.setFill(); Ink.round(CGRect(x: x - 3, y: r.midY - 7, width: 6, height: 14), 2).fill()
            }
        }
        let soft = Ink.c(0xF2F2F2, 0.5)
        Ink.text("DÉBIT", 9, soft, bold: true).draw(at: CGPoint(x: 229, y: 34)); Ink.text("OCTAVES", 9, soft, bold: true).draw(at: CGPoint(x: 532, y: 34))
        if a[A.mode] == 0 { Ink.text("ACCORD", 9, soft, bold: true).draw(at: CGPoint(x: 14, y: 132)) } else {
            Ink.text("SENS", 9, soft, bold: true).draw(at: CGPoint(x: 14, y: 69))
            Ink.text("Une touche suffit : le motif se joue à partir d'elle, dans la tonalité qu'elle donne.", 10, soft).draw(at: CGPoint(x: 14, y: 104))
        }
        // le motif, un pas par colonne : la hauteur en mode transposé, la force sinon
        let m = ArpMotif.find(a.motif).read, cols = m.length * max(1, (15 + m.length) / m.length), w = (Self.roll.width - 12) / CGFloat(cols), high = a[A.mode] == 1
        Ink.c(0x141414).setFill(); Ink.round(Self.roll, 5).fill()
        if high { Ink.c(0x2E2E2E).setFill(); CGRect(x: Self.roll.minX + 6, y: Self.roll.midY, width: Self.roll.width - 12, height: 1).fill() }
        for c in 0..<cols {                     // un motif court se répète, comme il s'entend
            let i = c % m.length, s = m.steps[i], x = Self.roll.minX + 6 + CGFloat(c) * w, here = c == step && m.length > 1
            if here { Ink.c(0x3A3A3A).setFill(); CGRect(x: x, y: Self.roll.minY + 4, width: w - 1, height: Self.roll.height - 8).fill() }
            guard s.on == 1 else { Ink.c(0x3A3A3A).setFill(); CGRect(x: x + (w - 3) / 2, y: high ? Self.roll.midY - 1 : Self.roll.maxY - 9, width: 2, height: 2).fill(); continue }
            let vel = CGFloat(m.lanes[0] > 0 ? m.steps[i % m.lanes[0]].vel : s.vel) / 127, long = CGFloat(m.lanes[1] > 0 ? m.steps[i % m.lanes[1]].len : s.len) / 100
            let bar = max(2, (w - 1.5) * (s.slide == 1 ? 1 : min(1, long * CGFloat(pow(4, a.v[A.gate] * 2 - 1))))), tint = here ? Ink.orange : Ink.c(0xE2DDD3)
            let r = high ? CGRect(x: x, y: Self.roll.midY - 2 - CGFloat(Int(s.note) - 64) * 2.7, width: bar, height: 4.5) : CGRect(x: x, y: Self.roll.maxY - 6 - vel * 62, width: bar, height: vel * 62)
            Ink.sieve(Int(m.lanes[2] > 0 ? m.steps[i % m.lanes[2]].prob : s.spare == 1 ? 30 : s.prob), tint).setFill(); r.fill()
            if s.ratchet > 1 { Ink.orange.setFill(); for k in 0..<Int(s.ratchet) { CGRect(x: x + CGFloat(k) * 4, y: Self.roll.minY + 5, width: 2.5, height: 2.5).fill() } }
        }
        var n = a.name
        while n.count > 1, Ink.text(n, 12, ink, bold: true).size().width > 176 { n = String(n.dropLast(n.hasSuffix("…") ? 2 : 1)) + "…" }
        Ink.text(n, 12, ink, bold: true).draw(at: CGPoint(x: 528, y: 156))
        Ink.text(a.motif.isEmpty ? "une note par pas" : String(a.motif.split(separator: "/")[0]), 9.5, soft).draw(at: CGPoint(x: 528, y: 172))
        Ink.text(hint(a), 9.5, soft).draw(at: CGPoint(x: 14, y: 248))
    }
}
