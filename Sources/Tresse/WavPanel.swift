import AppKit
import CTresse

/// L'écran WAV : l'onde de la piste, ses tranches, et de quoi les poser sur les pas.
final class WavPanel {
    enum Spot: Hashable { case choose, catalog, tempo, wave, cut(Int), back, loop, sow(Int), sync, half, twice, grain, flow, freeze, input, level, bars, sooner, later, record }
    var track: () -> Int = { 0 }, project: () -> Project = { Project() }, lost: (Int) -> Bool = { _ in false }
    /// Les verrous du pas choisi, s'il y en a un : la tranche cliquée ira sur lui.
    var step: () -> Step? = { nil }, playing: () -> Int = { -1 }
    var act: (Spot) -> Void = { _ in }, aim: (Float) -> Void = { _ in }, hold: (Bool) -> Void = { _ in }, listen: () -> Void = {}
    var hovered: Spot?, intake = Intake()
    private var holding = false

    static let field = CGRect(x: 14, y: 32, width: 688, height: 92)
    static func box(_ s: Spot) -> CGRect {
        switch s {
        case .tempo: return CGRect(x: 342, y: 5, width: 106, height: 18)
        case .catalog: return CGRect(x: 454, y: 5, width: 106, height: 18)
        case .choose: return CGRect(x: 566, y: 5, width: 138, height: 18)
        case .wave: return field
        case .cut(let i): return CGRect(x: 92 + CGFloat(i) * 60, y: 134, width: 56, height: 22)
        case .back: return CGRect(x: 528, y: 134, width: 84, height: 22)
        case .loop: return CGRect(x: 618, y: 134, width: 84, height: 22)
        case .grain: return CGRect(x: 456, y: 134, width: 62, height: 22)
        case .flow: return CGRect(x: 92, y: 164, width: 86, height: 24)
        case .freeze: return CGRect(x: 182, y: 164, width: 86, height: 24)
        case .input: return CGRect(x: 72, y: 198, width: 180, height: 24)
        case .level: return CGRect(x: 258, y: 198, width: 116, height: 24)
        case .bars: return CGRect(x: 380, y: 198, width: 62, height: 24)
        case .sooner: return CGRect(x: 450, y: 198, width: 22, height: 24)
        case .later: return CGRect(x: 546, y: 198, width: 22, height: 24)
        case .record: return CGRect(x: 580, y: 198, width: 122, height: 24)
        case .sow(let i): return CGRect(x: 138 + CGFloat(i) * 106, y: 164, width: 102, height: 24)
        case .sync: return CGRect(x: 468, y: 164, width: 66, height: 24)
        case .half: return CGRect(x: 540, y: 164, width: 34, height: 24)
        case .twice: return CGRect(x: 668, y: 164, width: 34, height: 24)
        }
    }
    static let spots: [Spot] = [.choose, .catalog, .tempo, .wave, .back, .loop, .sync, .half, .twice, .grain] + inputs + (0..<Int(TR_WAV_CUTS)).map { .cut($0) } + (0..<3).map { .sow($0) }
    static let inputs: [Spot] = [.input, .level, .bars, .sooner, .later, .record]
    private var cloudy: Bool { project().sounds[track()][P.grain] > 0.5 }
    /// Les touches qu'on voit : en GRAIN, deux d'entre elles remplacent POSER LES PAS.
    var shown: [Spot] {
        if wave == nil { return [.choose, .catalog, .wave] + Self.inputs }
        return cloudy ? Self.spots.filter { if case .sow = $0 { return false }; return true } + [.flow, .freeze] : Self.spots
    }
    private var wave: Wave? { let p = project(), t = track(); return Int(p.sounds[t][P.engine]) == Waves.engine && !p.waves[t].isEmpty ? Waves.get(p.waves[t]) : nil }
    private var cuts: Int { let t = track(), h = step()?.lock[P.harm] ?? -1; return Waves.cuts(project().sounds[t], lock: h) }
    private var morph: Float { let m = step()?.lock[P.morph] ?? -1; return m >= 0 ? m : project().sounds[track()][P.morph] }
    func at(_ q: CGPoint) -> Spot? {
        guard let s = shown.first(where: { Self.box($0).contains(q) }) else { return nil }
        return s == .wave && wave == nil ? .choose : s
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
    /// La rangée du bas : ce qui entre par la carte son.
    private func drawInput() {
        let i = intake, soft = Ink.c(0xF2F2F2, 0.55), m = Self.box(.level), on = i.phase != .closed
        Ink.text("ENTRÉE", 10, Ink.orange, bold: true, kern: 0.5).draw(at: CGPoint(x: 14, y: 204))
        var n = i.pick.map { p in (names[p.uid] ?? "DÉBRANCHÉE") + (p.voice == 0 ? " · 1+2" : " · \(p.voice)") } ?? "CHOISIR…"
        while n.count > 2, Ink.text(n, 9.5, Ink.paper, bold: true).size().width > 150 { n = String(n.dropLast(n.hasSuffix("…") ? 2 : 1)) + "…" }
        chip(.input, n + " ▾", false, 9.5)
        Ink.c(hovered == .level ? 0x2A2622 : 0x161412).setFill(); Ink.round(m, 4).fill()
        if on {
            let db = 20 * log10(max(1e-5, CGFloat(i.level))), x = max(0, min(1, (db + 54) / 54))
            for k in 0..<20 { (CGFloat(k) / 20 < x ? k > 17 ? Ink.orange : Ink.c(0xF2F2F2) : Ink.c(0x34302B)).setFill(); CGRect(x: m.minX + 6 + CGFloat(k) * 5.3, y: m.minY + 7, width: 3.6, height: 10).fill() }
        } else { Ink.center(Ink.text("ÉCOUTER", 9.5, soft, bold: true), m.midX, m.midY) }
        chip(.bars, i.bars == 0 ? "LIBRE" : "\(i.bars) MES"); chip(.sooner, "−"); chip(.later, "+")
        Ink.center(Ink.text("\(i.shift > 0 ? "+" : "")\(i.shift) MS", 9.5, soft, bold: true), (Self.box(.sooner).maxX + Self.box(.later).minX) / 2, m.midY)
        let t: String
        switch i.phase {
        case .closed, .open: t = "● PRENDRE"
        case .armed: t = tr_clock_now().playing ? "À LA MESURE…" : "JOUE…"
        case .taking: t = i.aimed == 0 ? String(format: "FINIR · %.1f", i.at) : "\(min(i.aimed, Int(i.at) + 1)) SUR \(i.aimed)"
        case .ending: t = "…"
        }
        chip(.record, t, i.busy)
    }
    private var inputHint: String? {
        switch hovered {
        case .input: return "La carte son et la voie où est branchée ta machine, ou le micro"
        case .level: return intake.phase == .closed ? "Ouvrir l'entrée, pour voir son niveau" : "Le niveau de l'entrée · clic : la fermer"
        case .bars: return "Combien de mesures prendre · LIBRE : jusqu'au second clic"
        case .sooner, .later: return "Si la prise tombe en retard, + ; en avance, − · Majuscule : 10 ms · gardé pour cette carte"
        case .record: return intake.busy ? "Clic : " + (intake.aimed == 0 && intake.phase == .taking ? "finir la prise" : "annuler") : "En lecture, part à la mesure suivante ; à l'arrêt, au premier son · va sur la piste \(track() + 1)"
        default: return nil
        }
    }
    /// Les noms des cartes, relus quand l'écran s'ouvre.
    var names: [String: String] = [:]
    func refresh() { names = Dictionary(Device.inputs().map { ($0.uid, $0.name) }) { a, _ in a } }

    func draw() {
        let t = track(), p = project(), s = p.sounds[t], soft = Ink.c(0xF2F2F2, 0.55), f = Self.field, w = wave, here = Int(s[P.engine]) == Waves.engine
        var name = "WAV · PISTE \(t + 1)" + (w.map { " · " + Waves.title($0.id) } ?? "")
        while name.count > 2, Ink.text(name, 11, Ink.orange, bold: true, kern: 1).size().width > 318 { name = String(name.dropLast(name.hasSuffix("…") ? 2 : 1)) + "…" }
        Ink.text(name, 11, Ink.orange, bold: true, kern: 1).draw(at: CGPoint(x: 14, y: 7))
        chip(.choose, "CHOISIR UN WAV…"); chip(.catalog, "SONS WAV"); drawInput()
        Ink.c(0x161412).setFill(); Ink.round(f, 5).fill()
        guard let w = w else {
            let e = Ink.round(f.insetBy(dx: 5, dy: 5), 4); e.lineWidth = 1.5; e.setLineDash([6, 5], count: 2, phase: 0); (hovered == .choose ? Ink.orange : Ink.c(0x5E5851)).setStroke(); e.stroke()
            let gone = here && lost(t)
            Ink.center(Ink.text(gone ? "« \(Waves.title(p.waves[t])) » EST INTROUVABLE" : "GLISSE UN WAV ICI", 17, Ink.orange, bold: true, kern: 1), f.midX, f.midY - 11)
            Ink.center(Ink.text(gone ? "Repose-le ici, ou choisis-en un autre." : "depuis le Finder ou l'étagère des prises · WAV, AIFF, MP3, M4A, FLAC", 11, soft), f.midX, f.midY + 12)
            Ink.text(inputHint ?? "SONS WAV : ceux de Tresse, prêts à jouer · PRENDRE : enregistrer ce qui entre · clic droit sur une prise : la poser ici", 9.5, soft).draw(at: CGPoint(x: 14, y: 236))
            return
        }
        let n = cuts, cloud = cloudy, back = s[P.aux] > 0.5 && !cloud, size = CGFloat(max(0.01, s[P.timbre])), k = Waves.slice(morph, of: n)
        // la part qui joue
        let from = n > 1 ? CGFloat(k) / CGFloat(n) : CGFloat(morph) * 0.999, span = (n > 1 ? 1 / CGFloat(n) : 1 - from), part = CGRect(x: f.minX + f.width * from, y: f.minY, width: cloud ? (s[P.grain] > 1.5 ? 0 : f.width * span) : max(2, f.width * span * size), height: f.height)
        Ink.c(0x5A2D0E).setFill(); part.fill()
        if n > 1, hovered == .wave { Ink.c(0xFFFFFF, 0.04).setFill(); f.fill() }
        let m = w.shape.count, half = f.height / 2 - 9, mid = f.midY + (n > 1 ? 5 : 0)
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
        if cloud {                                      // les grains qui sonnent
            var at = [Float](repeating: -1, count: Int(TR_SPECKS)); tr_wav_specks(Int32(t), &at)
            for (i, x) in at.enumerated() where x >= 0 { Ink.orange.setFill(); let w = max(3, f.width * CGFloat(Waves.grain(s[P.timbre])) / 1000 / CGFloat(w.seconds)); Ink.round(CGRect(x: max(f.minX, min(f.maxX - w, f.minX + f.width * CGFloat(x) - w / 2)), y: f.minY + 6 + CGFloat(i) * 10, width: w, height: 6), 2).fill() }
        }
        if head >= 0 { Ink.c(0xFFFFFF).setFill(); CGRect(x: f.minX + f.width * min(1, head), y: f.minY, width: 1.5, height: f.height).fill() }

        let beats = Waves.beats(s, w), synced = s[P.beats] > 0.5, tempo = Double(beats) * 60 / w.seconds
        chip(.tempo, String(format: "TEMPO %.1f", tempo), abs(tempo - Double(p.global[G.tempo])) < 0.06)
        Ink.text("TRANCHES", 10, Ink.orange, bold: true, kern: 0.5).draw(at: CGPoint(x: 14, y: 139))
        for (i, c) in Waves.pieces.enumerated() { chip(.cut(i), i == 0 ? "ENTIER" : "\(c)", c == n && !cloud) }; chip(.grain, "GRAIN", cloud)
        chip(.back, "ENVERS", s[P.aux] > 0.5); chip(.loop, "TENUE", s[P.hold] > 0.5)
        if cloud {
            Ink.text("LE TEMPS", 10, Ink.orange, bold: true, kern: 0.5).draw(at: CGPoint(x: 14, y: 170)); chip(.flow, "AVANCE", s[P.grain] < 1.5); chip(.freeze, "FIGÉ", s[P.grain] > 1.5)
            Ink.text("\(Waves.grain(s[P.timbre])) MS · DISPERSION \(Say.percent(s[P.harm]))", 9.5, soft).draw(at: CGPoint(x: 280, y: 170))
        } else {
            Ink.text("POSER LES PAS", 10, Ink.orange, bold: true, kern: 0.5).draw(at: CGPoint(x: 14, y: 170))
            for (i, x) in ["DANS L'ORDRE", "À REBOURS", "MÉLANGÉES"].enumerated() { chip(.sow(i), x) }
        }
        chip(.sync, "CALÉ", synced); chip(.half, "÷2"); chip(.twice, "×2")
        Ink.center(Ink.text("\(beats) TEMPS" + (synced || w.beats > 0 ? "" : " ?"), 10, synced ? Ink.c(0xF2F2F2) : soft, bold: synced), (Self.box(.half).maxX + Self.box(.twice).minX) / 2, Self.box(.half).midY)
        let hint: String
        switch hovered {
        case .tempo: hint = "Met le tempo à celui du WAV" + (w.beats > 0 ? "" : ", deviné à sa longueur : juste si c'est une boucle")
        case .catalog: hint = "Les sons faits avec les WAV de Tresse, et les ensembles du même nom dans MOTIFS"
        case .choose: hint = "Prendre un fichier sur le disque · ou glisse-le sur la façade"
        case .grain: hint = cloud ? "Revenir au WAV entier" : "Le WAV en nuage de petits morceaux : nappes, bégaiements, textures"
        case .flow: hint = "Le nuage traverse le fichier, à son rythme ou CALÉ sur le tempo"
        case .freeze: hint = "Le nuage reste où tu le mets · glisse sur l'onde, ou fais bouger MORPH"
        case .back where cloud: hint = "Tous les grains à l'envers · le bouton OUT > AUX en dose la part"
        case .loop where cloud: hint = "Le nuage dure tant que dure la note"
        case .back: hint = "Chaque tranche se joue de sa fin vers son début · c'est le bouton OUT > AUX"
        case .loop: hint = "La part orange tourne en boucle tant que dure la note"
        case .sow(let i): hint = ["Remplace les pas de la piste : la boucle entière, recousue au tempo", "Remplace les pas de la piste : la dernière tranche d'abord", "Remplace les pas de la piste : un autre tirage à chaque clic"][i]
        case .sync: hint = synced ? "Il suit le tempo, sans changer de hauteur · clic : le rendre à sa vitesse" : "Le faire durer \(beats) temps à tous les tempos, sans changer de hauteur"
        case .half, .twice: hint = "Combien de temps dure le fichier entier (\(Takes.clock(w.seconds)) à sa vitesse) · Majuscule : un temps à la fois"
        case .cut: hint = "En combien de morceaux égaux · c'est le bouton HARMONICS"
        default: hint = inputHint ?? (cloud ? "Glisse sur l'onde pour choisir l'endroit · DISPERSION et TAILLE : les deux premiers grands boutons" : step() != nil ? "Le pas choisi jouera la tranche que tu cliques" : n > 1 ? "Clic sur une tranche : l'entendre · choisis un pas d'abord (clic droit) pour la lui donner" : "Glisse sur l'onde pour choisir le départ · TIMBRE : la longueur · TON : la hauteur")
        }
        Ink.text(hint, 9.5, soft).draw(at: CGPoint(x: 14, y: 236))
    }
}
