import AppKit
import CTresse

/// Les accords d'une piste : une forme bâtie dans la gamme, la façon d'en étaler les notes, et l'égrené.
enum Chord {
    static let kinds: [(name: String, what: String)] = [
        ("SEUL", "une note à la fois, comme avant"), ("TRIADE", "trois notes, l'accord de tous les jours"), ("SEPTIÈME", "quatre notes, plus doux : house, soul"), ("NEUVIÈME", "ample et rêveur, sans la quinte"),
        ("SIXTE", "chaud, un peu rétro"), ("SUS 2", "ouvert, ni majeur ni mineur"), ("SUS 4", "en attente, qui demande une suite"), ("QUINTE", "deux notes et l'octave : lourd, rien ne frotte avec la disto"),
        ("OCTAVES", "la même note sur trois étages"), ("QUARTES", "froid et suspendu : dark ambient"), ("GRAPPE", "trois notes voisines qui frottent : la tension"),
    ]
    static let voicings: [(name: String, what: String)] = [
        ("SERRÉ", "les notes l'une sur l'autre, depuis celle qu'on joue"), ("RENVERSÉ 1", "la tierce en bas : plus léger"), ("RENVERSÉ 2", "la quinte en bas, pour les accords de trois notes et plus"),
        ("OUVERT", "la deuxième note monte d'une octave : plus d'air"), ("AU PLUS PRÈS", "les notes restent dans la même octave : les accords s'enchaînent sans sauter"),
    ]
    /// Ce que porte un pas, en un seul nombre pour le moteur ; 0 : il suit la piste.
    static func packed(_ kind: Int, _ spread: Int) -> Int { kind < 0 ? 0 : 1 + min(kinds.count - 1, kind) + kinds.count * (min(voicings.count - 1, max(-1, spread)) + 1) }
    static func unpacked(_ n: Int) -> (Int, Int) { n <= 0 || n > kinds.count * (voicings.count + 1) ? (-1, -1) : ((n - 1) % kinds.count, (n - 1) / kinds.count - 1) }
    /// Les réglages d'une piste, avec l'accord d'un pas à la place du sien.
    static func worn(_ s: [Float], _ n: Int, _ strum: Int = -1) -> [Float] {
        let (k, v) = unpacked(n); guard k >= 0 || strum >= 0 else { return s }
        var o = s; if strum >= 0 { o[P.strum] = Float(strum) / 100 }; guard k >= 0 else { return o }; o[P.chord] = Float(k); if v >= 0 { o[P.voicing] = Float(v) }; return o
    }
    static func worn(_ s: [Float], _ x: Step?) -> [Float] { x.map { worn(s, packed($0.chord, $0.spread), $0.strum) } ?? s }
    /// Trois notes empilées ; en escalier quand elles partent l'une après l'autre. `q` : en bas à droite.
    static func stack(_ q: CGPoint, rolled: Bool) { for j in 0..<3 { CGRect(x: q.x - 8 - (rolled ? 2.5 * CGFloat(2 - j) : 0), y: q.y - CGFloat(j) * 3.5, width: rolled ? 5 : 8, height: 1.8).fill() } }
    static func notes(_ s: [Float], _ scale: Scale, on n: Int) -> [Int] {
        if EngineInfo.drums.contains(Int(s[P.engine])) { return [n] }
        var out = [Int32](repeating: 0, count: Int(TR_VOICES))
        let k = tr_chord(Int32(s[P.chord]), Int32(s[P.voicing]), Int32(scale.pitches), Int32(scale.root), Int32(n), &out)
        return out.prefix(Int(k)).map(Int.init)
    }
    /// Le nom qu'un musicien lui donnerait : LAm7, SOL7, SI°…
    static func name(_ kind: Int, _ notes: [Int]) -> String {
        guard let r = notes.first else { return "" }
        let i = Set(notes.map { (($0 - r) % 12 + 12) % 12 }), root = Say.notes[((r % 12) + 12) % 12]
        switch kind {
        case 1, 2, 3, 4:
            let minor = i.contains(3) && !i.contains(4), flat = i.contains(6) && !i.contains(7)
            if minor, flat { return root + (kind == 2 && i.contains(10) ? "m7b5" : kind == 2 && i.contains(9) ? "°7" : "°") }
            let base = root + (minor ? "m" : ""), sharp = i.contains(4) && i.contains(8) && !i.contains(7) ? "+" : "", seven = i.contains(11) ? " maj" : ""
            switch kind {
            case 2 where i.contains(10) || i.contains(11): return base + seven + "7" + sharp
            case 3 where i.contains(10) || i.contains(11): return base + seven + (i.contains(2) ? "9" : i.contains(1) ? "7b9" : "7")
            case 4: return base + (i.contains(9) ? "6" : i.contains(8) ? "b6" : "") + (i.contains(8) ? "" : sharp)
            default: return base + sharp
            }
        case 5: return root + (i.contains(2) ? " sus2" : i.contains(1) ? " susb2" : "")
        case 6: return root + (i.contains(5) ? " sus4" : i.contains(6) ? " sus#4" : "")
        case 7: return root + (i.contains(7) ? "5" : i.contains(6) ? "b5" : "")
        default: return root
        }
    }
}

/// L'écran des accords : leur forme, le clavier où ils se posent, et une touche par degré de la gamme.
final class ChordPanel {
    enum Spot: Hashable { case kind(Int), voicing(Int), strum, scale, guess, follow, propose, mood, bass, key(Int), degree(Int), step(Int) }
    var project: () -> Project = { Project() }, track: () -> Int = { 0 }, set: (Int, Float) -> Void = { _, _ in }, hold: (Bool) -> Void = { _ in }
    /// Joue la hauteur entendue `n` tant que la souris appuie ; nil : relâche.
    var play: (Int?) -> Void = { _ in }, openScale: () -> Void = {}, guess: () -> Void = {}, octave: () -> Int = { 3 }
    /// Le pas choisi, et de quoi en choisir un ; sans pas choisi, l'écran règle toute la piste.
    var chosen: () -> Int? = { nil }, lane: () -> Lane = { Lane() }, choose: (Int) -> Void = { _ in }, follow: () -> Void = {}
    /// PROPOSER : le caractère de la suite, et si la basse la suit.
    var propose: () -> Void = {}, mood = 0, bass = false
    var hovered: Spot?
    private var held: Spot?
    private var step: Step? { chosen().map { lane().steps[$0] } }
    /// Les réglages que montre l'écran : ceux de la piste, ou du pas choisi.
    private var owned: Bool { step.map { $0.chord >= 0 || $0.strum >= 0 } ?? false }
    private var worn: [Float] { Chord.worn(project().sounds[track()], step) }
    private static let strip = CGRect(x: 12, y: 200, width: 692, height: 38)
    private var heads: [Int] { let l = lane(); return (0..<l.length).filter { l.steps[$0].on } }

    static let low = 24, high = 96                                 // de DO1 à DO7
    private static let keys = CGRect(x: 12, y: 84, width: 692, height: 50), ivory = (low...high).filter { !Face.blackIn.contains($0 % 12) }
    private static let wide = keys.width / CGFloat(ivory.count)
    static func key(_ n: Int) -> CGRect {
        let black = Face.blackIn.contains(n % 12), i = CGFloat(ivory.firstIndex(of: black ? n + 1 : n) ?? 0), x = keys.minX + i * wide
        return black ? CGRect(x: x - wide * 0.3, y: keys.minY, width: wide * 0.6, height: 30) : CGRect(x: x, y: keys.minY, width: wide - 1.5, height: keys.height)
    }
    /// La hauteur de chaque degré, depuis la tonique la plus proche du clavier de la façade.
    private var degrees: [Int] { let s = project().scale, b = 12 * (octave() + 1) + s.root - (s.root > 6 ? 12 : 0); return Scale.modes[s.mode].steps.map { b + $0 } }
    func box(_ s: Spot) -> CGRect {
        switch s {
        case .kind(let i): return CGRect(x: 12 + CGFloat(i) * 63.05, y: 30, width: 61, height: 21)
        case .voicing(let i): return CGRect(x: 12 + CGFloat(i) * 92, y: 56, width: 89, height: 21)
        case .strum: return CGRect(x: 472, y: 56, width: 232, height: 21)
        case .scale: return CGRect(x: 556, y: 5, width: 148, height: 18)
        case .follow, .guess: return CGRect(x: 428, y: 5, width: 125, height: 18)
        case .propose: return CGRect(x: 176, y: 5, width: 78, height: 18)
        case .mood: return CGRect(x: 257, y: 5, width: 98, height: 18)
        case .bass: return CGRect(x: 358, y: 5, width: 62, height: 18)
        case .key(let n): return Self.key(n)
        case .degree(let i): let n = CGFloat(degrees.count), w = (692 + 4) / n; return CGRect(x: 12 + CGFloat(i) * w, y: 139, width: w - 4, height: 56)
        case .step(let i):                                          // jusqu'à l'accord suivant
            let b = Self.strip, w = b.width / CGFloat(lane().length), n = heads.first { $0 > i } ?? lane().length
            return CGRect(x: b.minX + CGFloat(i) * w, y: b.minY, width: CGFloat(n - i) * w - 2, height: b.height)
        }
    }
    var spots: [Spot] { Chord.kinds.indices.map { .kind($0) } + Chord.voicings.indices.map { .voicing($0) } + [.strum, .propose, .mood, .bass, .scale, owned ? .follow : .guess] + heads.map { .step($0) } + degrees.indices.map { .degree($0) }
        + (Self.low...Self.high).sorted { Face.blackIn.contains($0 % 12) && !Face.blackIn.contains($1 % 12) }.map { .key($0) } }
    /// `exact` : dans la suite, le pas sous la souris, même au milieu d'un accord.
    func at(_ q: CGPoint, exact: Bool = false) -> Spot? {
        let b = Self.strip
        if b.contains(q), !drum {
            let i = min(lane().length - 1, Int((q.x - b.minX) / b.width * CGFloat(lane().length)))
            return .step(exact ? i : heads.last { $0 <= i } ?? i)
        }
        return spots.first { box($0).insetBy(dx: -0.75, dy: -1).contains(q) }
    }
    private var drum: Bool { EngineInfo.drums.contains(Int(project().sounds[track()][P.engine])) }

    func down(_ q: CGPoint, exact: Bool = false) {
        let s = at(q, exact: exact); held = s
        switch s {
        case .kind(let i): set(P.chord, Float(i))
        case .voicing(let i): set(P.voicing, Float(i))
        case .strum where (step?.strum ?? -1) >= 0 && q.x < box(.strum).minX + 70: held = nil; set(P.strum, -1)       // le mot, pas la glissière : ce pas suit de nouveau la piste
        case .strum: hold(true); drag(q)
        case .scale: openScale()
        case .guess: guess()
        case .follow: follow()
        case .propose: propose()
        case .mood: mood = (mood + 1) % Propose.moods.count
        case .bass: bass.toggle()
        case .step(let i): choose(i)
        case .key(let n): play(n)
        case .degree(let i): play(degrees[i])
        case nil: break
        }
    }
    func drag(_ q: CGPoint) {
        if held == .strum { let b = box(.strum); set(P.strum, Float(max(0, min(1, (q.x - b.minX - 80) / (b.width - 86))))); return }
        // d'une touche à l'autre sans lâcher, comme sur un clavier
        guard let s = at(q), s != held else { return }
        switch (held, s) {
        case (.degree?, .degree(let i)): held = s; play(nil); play(degrees[i])
        case (.key?, .key(let n)): held = s; play(nil); play(n)
        default: break
        }
    }
    func up() {
        switch held { case .strum?: hold(false); case .key?, .degree?: play(nil); default: break }
        held = nil
    }

    private func hint(_ s: [Float]) -> String {
        if drum { return "Cette piste est une percussion : choisis un autre oscillateur pour lui donner des accords" }
        switch hovered {
        case .kind(let i): return Chord.kinds[i].name + " : " + Chord.kinds[i].what
        case .voicing(let i): return Chord.voicings[i].name + " : " + Chord.voicings[i].what
        case .strum where (step?.strum ?? -1) >= 0: return "L'égrené de ce pas seul · clic sur le mot ÉGRENÉ : celui de la piste"
        case .strum: return "Les notes partent l'une après l'autre, comme sur une guitare, jusqu'à 80 ms d'écart"
        case .scale: return "Les accords prennent leurs notes dans cette gamme, même si GAMME est arrêtée · clic : en changer"
        case .propose: return chosen().map { "Une autre idée pour le pas \($0 + 1), et lui seul · ⌘Z revient" } ?? "Écrit une suite d'accords dans ta gamme, sur le rythme de la piste · chaque clic en donne une autre · ⌘Z revient"
        case .mood: return Propose.moods[mood].name + " : " + Propose.moods[mood].what + " · clic : le caractère suivant"
        case .bass: return bass ? "PROPOSER pose aussi la basse sur les accords, sans changer son rythme" : "La basse reste où elle est · clic : elle suivra la suite proposée"
        case .follow: return "Ce pas reprend l'accord et l'égrené de la piste"
        case .step(let i): return lane().steps[i].on ? "Pas \(i + 1) : clic pour lui donner son accord · Majuscule : un pas précis, pour en ajouter un" : "Pas \(i + 1), vide : clic, puis un degré, pour y poser un accord"
        case .guess: return "Cherche la gamme qui va le mieux aux notes de tous tes motifs"
        case .key(let n): return Say.note(n) + " : " + notes(s, n).map(Say.note).joined(separator: " ")
        case .degree(let i): return notes(s, degrees[i]).map(Say.note).joined(separator: " ") + " · tenir pour l'écouter · REC et lecture : il s'écrit"
        case nil:
            let e = Int(s[P.engine])
            if let i = chosen() { return "Pas \(i + 1) seul : forme, étalement, égrené, degré · flèches : le pas d'à côté · un second clic : toute la piste" }
            if s[P.chord] > 0, e == 6 || e == 14 { return "\(EngineInfo.all[e].short) joue déjà un accord avec HARMONICS : ici, ils s'ajoutent" }
            return s[P.chord] < 0.5 ? "Choisis une forme : chaque note de la piste deviendra un accord, toujours dans la gamme" : "Chaque note de la piste joue cet accord · clique dans la suite, juste au-dessus, pour donner le sien à un pas"
        }
    }
    /// La suite : les accords du motif, l'un après l'autre, larges comme ils durent.
    private func drawStrip(_ p: Project, _ t: Int, _ now: Int) {
        let l = lane(), b = Self.strip, w = b.width / CGFloat(l.length), all = heads, pick = chosen()
        Ink.c(0x141210).setFill(); Ink.round(b.insetBy(dx: 0, dy: 0), 4).fill()
        for i in 0..<l.length { Ink.c(0xF2F2F2, i % 16 == 0 ? 0.3 : i % 4 == 0 ? 0.14 : 0.05).setFill(); CGRect(x: b.minX + CGFloat(i) * w, y: b.maxY - (i % 4 == 0 ? 8 : 4), width: 1, height: i % 4 == 0 ? 8 : 4).fill() }
        if all.isEmpty { Ink.center(Ink.text("LA SUITE EST VIDE · clique un endroit, puis un degré", 9.5, Ink.c(0xF2F2F2, 0.5)), b.midX, b.midY - 3) }
        for (k, i) in all.enumerated() {
            let s = l.steps[i], r = box(.step(i)), on = pick == i, here = now >= i && now < (k + 1 < all.count ? all[k + 1] : l.length), own = s.chord >= 0 || s.strum >= 0, x = Chord.worn(p.sounds[t], s)
            (on ? Ink.orange : hovered == .step(i) ? Ink.c(0x4A443E) : here ? Ink.c(0x6B645C) : Ink.c(own ? 0x37322D : 0x24211E)).setFill(); Ink.round(r, 4).fill()
            let ink = on ? Ink.black : own ? Ink.paper : Ink.c(0xF2F2F2, 0.55), n = Chord.notes(x, p.scale, on: p.heard(t, s.note) + Int(p.sounds[t][P.tune])), kind = Int(x[P.chord])
            if own { (on ? Ink.black : Ink.orange).setFill(); CGRect(x: r.minX + 4, y: r.minY + 3, width: min(12, r.width - 8), height: 2).fill() }
            if kind > 0, x[P.strum] > 0.005, r.width > 34 { ink.withAlphaComponent(s.strum >= 0 || on ? 1 : 0.5).setFill(); Chord.stack(CGPoint(x: r.maxX - 4, y: r.minY + 10), rolled: true) }
            let name = kind == 0 ? Say.note(max(0, min(127, n[0]))) : Chord.name(kind, n), wide = Ink.text(name, 12, ink, bold: true).size().width
            if r.width > wide + 4 { Ink.center(Ink.text(name, 12, ink, bold: true), r.midX, r.midY - (kind > 0 ? 3 : 0)); if kind > 0, r.width > 52 { Ink.center(Ink.text(Chord.kinds[kind].name, 7, ink.withAlphaComponent(0.7)), r.midX, r.maxY - 7) } }
            else if r.width > 20 { Ink.center(Ink.text(Say.notes[((n[0] % 12) + 12) % 12], min(9, r.width / 2.6), ink, bold: true), r.midX, r.midY) }
        }
        if let i = pick, i < l.length, !l.steps[i].on { Ink.orange.setStroke(); let o = Ink.round(CGRect(x: b.minX + CGFloat(i) * w, y: b.minY, width: max(4, w - 1), height: b.height).insetBy(dx: 0.75, dy: 0.75), 3); o.lineWidth = 1.5; o.stroke() }
    }
    private func notes(_ s: [Float], _ n: Int) -> [Int] { Chord.notes(s, project().scale, on: n) }

    func draw(_ st: tr_state_t, glow: [CGFloat]) {
        let p = project(), t = track(), s = worn, own = step.map { $0.chord >= 0 }, ink = Ink.c(0xF2F2F2), soft = Ink.c(0xF2F2F2, 0.5), kind = drum ? 0 : Int(s[P.chord]), mask = p.scale.pitches
        Ink.text("ACCORDS \(t + 1) · " + (chosen().map { "PAS \($0 + 1)" } ?? EngineInfo.all[Int(s[P.engine])].short), 11, Ink.orange, bold: true, kern: 0.6).draw(at: CGPoint(x: 14, y: 7))
        func chip(_ b: Spot, _ name: String, _ on: Bool, _ size: CGFloat = 9, dim: Bool = false, faint: Bool = false) {
            let r = box(b), on = on && !faint, rest = faint ? Ink.c(0x5E574F) : Ink.c(0x1F1F1F); (on ? Ink.orange : hovered == b ? Ink.c(0x3A3A3A) : rest).setFill(); Ink.round(r, 4).fill()
            Ink.center(Ink.text(name, size, on ? Ink.black : dim ? soft : ink, bold: true), r.midX, r.midY)
        }
        chip(.propose, "PROPOSER", held == .propose, 9.5, dim: drum); chip(.mood, Propose.moods[mood].name, false, 9, dim: drum); chip(.bass, "+ BASSE", bass, 9, dim: drum)
        if !drum, held != .propose { Ink.orange.setStroke(); let o = Ink.round(box(.propose).insetBy(dx: 0.6, dy: 0.6), 4); o.lineWidth = 1.2; o.stroke() }
        chip(.scale, p.scale.name, false, 9.5); if owned { chip(.follow, "COMME LA PISTE", false, 9.5) } else { chip(.guess, "TROUVER LA GAMME", false, 9.5) }
        for (i, k) in Chord.kinds.enumerated() { chip(.kind(i), k.name, i == kind, dim: drum, faint: i == kind && own == false) }
        for (i, v) in Chord.voicings.enumerated() { chip(.voicing(i), v.name, i == Int(s[P.voicing]) && kind > 0, dim: kind == 0, faint: i == Int(s[P.voicing]) && kind > 0 && own != nil && (step?.spread ?? -1) < 0) }
        let b = box(.strum), v = CGFloat(s[P.strum]), bar = CGRect(x: b.minX + 80, y: b.midY - 3, width: b.width - 86, height: 6)
        Ink.c(hovered == .strum ? 0x3A3A3A : 0x1F1F1F).setFill(); Ink.round(b, 4).fill()
        Ink.text("ÉGRENÉ \(Int((v * 80).rounded()))", 9, kind == 0 ? soft : ink, bold: true).draw(at: CGPoint(x: b.minX + 7, y: b.midY - 6))
        Ink.c(0x0A0A0A).setFill(); Ink.round(bar, 3).fill()
        (kind == 0 || step != nil && step!.strum < 0 ? soft : Ink.orange).setFill(); Ink.round(CGRect(x: bar.minX, y: bar.minY, width: max(6, bar.width * v), height: 6), 3).fill()

        // le clavier : l'accord qui sonne, ou celui qu'on montre du doigt
        let last = withUnsafeBytes(of: st.heard) { Int($0.bindMemory(to: Int32.self)[t]) }
        let form = withUnsafeBytes(of: st.form) { Int($0.bindMemory(to: Int32.self)[t]) }
        var show = last, full = glow[t] > 0.02 || held != nil
        if case .degree(let i)? = hovered, held == nil { show = degrees[i]; full = true } else if case .key(let n)? = hovered, held == nil { show = n; full = true }
        let lit = Set(show >= 0 ? notes(show == last ? Chord.worn(p.sounds[t], form) : s, show) : [])
        for n in Self.ivory + (Self.low...Self.high).filter({ Face.blackIn.contains($0 % 12) }) {
            let r = Self.key(n), black = Face.blackIn.contains(n % 12), inside = mask >> (n % 12) & 1 == 1, path = Ink.round(r, black ? 2 : 2.5)
            (black ? Ink.c(inside ? 0x3A3632 : 0x181818) : inside ? Ink.paper : Ink.c(0x6E6962)).setFill(); path.fill()
            if black { Ink.black.setStroke(); path.lineWidth = 1; path.stroke() }
            if lit.contains(n) { (full ? Ink.orange : Ink.sieve(50, Ink.orange)).setFill(); path.fill() }
            if n == show, lit.contains(n) { Ink.black.setFill(); NSBezierPath(ovalIn: CGRect(x: r.midX - 2.5, y: r.maxY - (black ? 9 : 10), width: 5, height: 5)).fill() }
            else if n % 12 == 0 { Ink.center(Ink.text("\(n / 12 - 1)", 7.5, Ink.c(0x0A0A0A, 0.55), bold: true), r.midX, r.maxY - 7) }
        }

        // un accord par degré
        let roman = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII"]
        for (i, d) in degrees.enumerated() {
            let r = box(.degree(i)), all = notes(s, d), here = last >= 0 && last % 12 == d % 12, on = held == .degree(i) || here && glow[t] > 0.3, k = Ink.key(r, 6, down: held == .degree(i), on ? Ink.orange : hovered == .degree(i) ? Ink.c(0x3A3A3A) : Ink.cap)
            let c = on ? Ink.black : ink, name = Chord.name(kind, all)
            Ink.text(roman[i], 8.5, on ? Ink.black : Ink.orange, bold: true).draw(at: CGPoint(x: k.minX + 6, y: k.minY + 4))
            Ink.center(Ink.text(name, name.count > 8 ? 10 : name.count > 6 ? 11 : 14, c, bold: true), k.midX, k.midY - 1)
            Ink.center(Ink.text(all.map { Say.notes[$0 % 12] }.joined(separator: " "), all.count > 3 ? 7.5 : 8.5, c.withAlphaComponent(on ? 0.8 : 0.5)), k.midX, k.maxY - 8)
        }
        if !drum { drawStrip(p, t, withUnsafeBytes(of: st.step) { st.playing ? Int($0.bindMemory(to: Int32.self)[t]) : -1 }) }
        Ink.text(hint(s), 9.5, soft).draw(at: CGPoint(x: 14, y: 246))
    }
}
