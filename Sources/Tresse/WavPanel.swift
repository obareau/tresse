import AppKit
import CTresse

/// L'écran WAV : l'onde de la piste, ses tranches, et de quoi les poser sur les pas.
final class WavPanel {
    enum Spot: Hashable { case choose, catalog, tempo, wave, cut(Int), back, loop, sow(Int), sync, half, twice }
    var track: () -> Int = { 0 }, project: () -> Project = { Project() }, lost: (Int) -> Bool = { _ in false }
    /// Les verrous du pas choisi, s'il y en a un : la tranche cliquée ira sur lui.
    var step: () -> Step? = { nil }, playing: () -> Int = { -1 }
    var act: (Spot) -> Void = { _ in }, aim: (Float) -> Void = { _ in }, hold: (Bool) -> Void = { _ in }, listen: () -> Void = {}
    var hovered: Spot?
    private var holding = false

    static let field = CGRect(x: 14, y: 32, width: 688, height: 126)
    static func box(_ s: Spot) -> CGRect {
        switch s {
        case .tempo: return CGRect(x: 342, y: 5, width: 106, height: 18)
        case .catalog: return CGRect(x: 454, y: 5, width: 106, height: 18)
        case .choose: return CGRect(x: 566, y: 5, width: 138, height: 18)
        case .wave: return field
        case .cut(let i): return CGRect(x: 92 + CGFloat(i) * 62, y: 168, width: 58, height: 22)
        case .back: return CGRect(x: 520, y: 168, width: 88, height: 22)
        case .loop: return CGRect(x: 614, y: 168, width: 88, height: 22)
        case .sow(let i): return CGRect(x: 138 + CGFloat(i) * 106, y: 202, width: 102, height: 24)
        case .sync: return CGRect(x: 468, y: 202, width: 66, height: 24)
        case .half: return CGRect(x: 540, y: 202, width: 34, height: 24)
        case .twice: return CGRect(x: 668, y: 202, width: 34, height: 24)
        }
    }
    static let spots: [Spot] = [.choose, .catalog, .tempo, .wave, .back, .loop, .sync, .half, .twice] + (0..<Int(TR_WAV_CUTS)).map { .cut($0) } + (0..<3).map { .sow($0) }
    private var wave: Wave? { let p = project(), t = track(); return Int(p.sounds[t][P.engine]) == Waves.engine && !p.waves[t].isEmpty ? Waves.get(p.waves[t]) : nil }
    private var cuts: Int { let t = track(), h = step()?.lock[P.harm] ?? -1; return Waves.cuts(h >= 0 ? h : project().sounds[t][P.harm]) }
    private var morph: Float { let m = step()?.lock[P.morph] ?? -1; return m >= 0 ? m : project().sounds[track()][P.morph] }
    func at(_ q: CGPoint) -> Spot? {
        guard let s = Self.spots.first(where: { Self.box($0).contains(q) }) else { return nil }
        return s == .choose || s == .catalog || wave != nil ? s : s == .wave ? .choose : nil
    }
    func down(_ q: CGPoint) {
        guard let s = at(q) else { return }
        guard s == .wave else { return act(s) }
        holding = true; hold(true); drag(q); if cuts > 1 { listen() }
    }
    /// Entier : le départ suit la souris. Découpé : la tranche sous elle.
    func drag(_ q: CGPoint) {
        guard holding else { return }
        let x = Float(max(0, min(0.9999, (q.x - Self.field.minX) / Self.field.width))), n = cuts
        aim(n > 1 ? Waves.morph(Waves.slice(x, of: n), of: n) : x)
    }
    func up() { guard holding else { return }; holding = false; hold(false); if cuts == 1 { listen() } }

    private func chip(_ s: Spot, _ t: String, _ on: Bool = false, _ size: CGFloat = 10) {
        let r = Self.box(s)
        (on ? Ink.orange : hovered == s ? Ink.c(0x4A4540) : Ink.c(0x2E2E2E)).setFill(); Ink.round(r, 4).fill()
        Ink.center(Ink.text(t, size, on ? Ink.black : Ink.c(0xF2F2F2), bold: true, kern: 0.3), r.midX, r.midY)
    }
    func draw() {
        let t = track(), p = project(), s = p.sounds[t], soft = Ink.c(0xF2F2F2, 0.55), f = Self.field, w = wave, here = Int(s[P.engine]) == Waves.engine
        var name = "WAV · PISTE \(t + 1)" + (w.map { " · " + Waves.title($0.id) } ?? "")
        while name.count > 2, Ink.text(name, 11, Ink.orange, bold: true, kern: 1).size().width > 318 { name = String(name.dropLast(name.hasSuffix("…") ? 2 : 1)) + "…" }
        Ink.text(name, 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        chip(.choose, "CHOISIR UN WAV…"); chip(.catalog, "SONS WAV")
        Ink.c(0x161412).setFill(); Ink.round(f, 5).fill()
        guard let w = w else {
            let e = Ink.round(f.insetBy(dx: 5, dy: 5), 4); e.lineWidth = 1.5; e.setLineDash([6, 5], count: 2, phase: 0); (hovered == .choose ? Ink.orange : Ink.c(0x5E5851)).setStroke(); e.stroke()
            let gone = here && lost(t)
            Ink.center(Ink.text(gone ? "« \(Waves.title(p.waves[t])) » EST INTROUVABLE" : "GLISSE UN WAV ICI", 17, Ink.orange, bold: true, kern: 1), f.midX, f.midY - 12)
            Ink.center(Ink.text(gone ? "Repose-le ici, ou choisis-en un autre." : "depuis le Finder ou l'étagère des prises · WAV, AIFF, MP3, M4A, FLAC", 11, soft), f.midX, f.midY + 12)
            Ink.text("SONS WAV : ceux de Tresse, prêts à jouer. Un clic droit sur une prise la pose aussi sur la piste.", 9.5, soft).draw(at: CGPoint(x: 14, y: 246))
            return
        }
        let n = cuts, back = s[P.aux] > 0.5, size = CGFloat(max(0.01, s[P.timbre])), k = Waves.slice(morph, of: n)
        // la part qui joue
        let from = n > 1 ? CGFloat(k) / CGFloat(n) : CGFloat(morph) * 0.999, span = (n > 1 ? 1 / CGFloat(n) : 1 - from), part = CGRect(x: f.minX + f.width * from, y: f.minY, width: max(2, f.width * span * size), height: f.height)
        Ink.c(0x5A2D0E).setFill(); part.fill()
        if n > 1, hovered == .wave { Ink.c(0xFFFFFF, 0.04).setFill(); f.fill() }
        let m = w.shape.count, half = f.height / 2 - 12, mid = f.midY + 5
        for i in 0..<Int(f.width * 2) {
            let v = w.shape[i * m / Int(f.width * 2)], x = f.minX + CGFloat(i) / 2, on = x >= part.minX && x < part.maxX
            (on ? Ink.orange : Ink.c(0xCFC8BB, 0.75)).setFill(); CGRect(x: x, y: mid - CGFloat(v.high) * half, width: 0.5, height: max(0.7, CGFloat(v.high - v.low) * half)).fill()
        }
        // les pas qui s'en servent : un point sous leur tranche
        if n > 1 {
            let now = playing(), steps = p.patterns.indices.contains(now) ? p.patterns[now].lanes[t].steps.prefix(p.patterns[now].lanes[t].length).filter(\.on) : []
            let used = Set(steps.map { Waves.slice($0.lock[P.morph] >= 0 ? $0.lock[P.morph] : s[P.morph], of: n) })
            for i in 0..<n {
                let x = f.minX + f.width * CGFloat(i) / CGFloat(n)
                if i > 0 { Ink.black.setFill(); CGRect(x: x - 1, y: f.minY, width: 2, height: f.height).fill() }
                Ink.text("\(i + 1)", n > 16 ? 7.5 : 9, i == k ? Ink.orange : soft, bold: true).draw(at: CGPoint(x: x + 3, y: f.minY + 2))
                if used.contains(i) { Ink.orange.setFill(); CGRect(x: x + f.width / CGFloat(n) / 2 - 2, y: f.maxY - 6, width: 4, height: 4).fill() }
            }
        } else { Ink.c(0xFFFFFF).setFill(); CGRect(x: part.minX - 1, y: f.minY, width: 2, height: f.height).fill() }
        if back { Ink.center(Ink.text("◀", 15, Ink.c(0xFFFFFF, 0.8)), part.midX, f.maxY - 16) }
        let head = CGFloat(tr_wav_head(Int32(t)))
        if head >= 0 { Ink.c(0xFFFFFF).setFill(); CGRect(x: f.minX + f.width * min(1, head), y: f.minY, width: 1.5, height: f.height).fill() }

        let beats = Waves.beats(s, w), synced = s[P.beats] > 0.5, tempo = Double(beats) * 60 / w.seconds
        chip(.tempo, String(format: "TEMPO %.1f", tempo), abs(tempo - Double(p.global[G.tempo])) < 0.06)
        Ink.text("TRANCHES", 10, Ink.orange, bold: true, kern: 0.5).draw(at: CGPoint(x: 14, y: 173))
        for (i, c) in Waves.pieces.enumerated() { chip(.cut(i), i == 0 ? "ENTIER" : "\(c)", c == n) }
        chip(.back, "ENVERS", back); chip(.loop, "TENUE", s[P.hold] > 0.5)
        Ink.text("POSER LES PAS", 10, Ink.orange, bold: true, kern: 0.5).draw(at: CGPoint(x: 14, y: 208))
        for (i, x) in ["DANS L'ORDRE", "À REBOURS", "MÉLANGÉES"].enumerated() { chip(.sow(i), x) }
        chip(.sync, "CALÉ", synced); chip(.half, "÷2"); chip(.twice, "×2")
        Ink.center(Ink.text("\(beats) TEMPS" + (synced || w.beats > 0 ? "" : " ?"), 10, synced ? Ink.c(0xF2F2F2) : soft, bold: synced), (Self.box(.half).maxX + Self.box(.twice).minX) / 2, Self.box(.half).midY)
        let hint: String
        switch hovered {
        case .tempo: hint = "Met le tempo à celui du WAV" + (w.beats > 0 ? "" : ", deviné à sa longueur : juste si c'est une boucle")
        case .catalog: hint = "Les sons faits avec les WAV de Tresse, et les ensembles du même nom dans MOTIFS"
        case .choose: hint = "Prendre un fichier sur le disque · ou glisse-le sur la façade"
        case .back: hint = "Chaque tranche se joue de sa fin vers son début · c'est le bouton OUT > AUX"
        case .loop: hint = "La part orange tourne en boucle tant que dure la note"
        case .sow(let i): hint = ["Remplace les pas de la piste : la boucle entière, recousue au tempo", "Remplace les pas de la piste : la dernière tranche d'abord", "Remplace les pas de la piste : un autre tirage à chaque clic"][i]
        case .sync: hint = synced ? "Il suit le tempo, sans changer de hauteur · clic : le rendre à sa vitesse" : "Le faire durer \(beats) temps à tous les tempos, sans changer de hauteur"
        case .half, .twice: hint = "Combien de temps dure le fichier entier (\(Takes.clock(w.seconds)) à sa vitesse) · Majuscule : un temps à la fois"
        case .cut: hint = "En combien de morceaux égaux · c'est le bouton HARMONICS"
        default: hint = step() != nil ? "Le pas choisi jouera la tranche que tu cliques" : n > 1 ? "Clic sur une tranche : l'entendre · choisis un pas d'abord (clic droit) pour la lui donner" : "Glisse sur l'onde pour choisir le départ · TIMBRE : la longueur · TON : la hauteur"
        }
        Ink.text(hint, 9.5, soft).draw(at: CGPoint(x: 14, y: 246))
    }
}
