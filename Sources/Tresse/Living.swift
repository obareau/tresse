import Foundation

/// Les ensembles vivants : des accords bâtis dans la gamme, et des boutons qui bougent tout seuls.
extension Motifs {
    /// La ligne que suit un bouton : des points reliés, des paliers, une vague qui part du bas, ou zéro partout sauf à ces pas.
    enum Shape { case line([Float]), steps([Float]), wave(Float, Float, Float), at([Int: Float]) }
    struct Move { let t: Int, p: Int, n: Int, shape: Shape }
    static func go(_ t: Int, _ p: Int, _ n: Int, _ s: Shape) -> Move { Move(t: t - 1, p: p, n: n, shape: s) }
    static func drawn(_ m: Move) -> Motion {
        var o = Motion(length: m.n); let k = P.all[m.p]
        for i in 0..<m.n {
            let x = Float(i) / Float(max(1, m.n - 1)); var v: Float
            switch m.shape {
            case .line(let a): let at = x * Float(a.count - 1), j = min(a.count - 2, Int(at)); v = a[j] + (a[j + 1] - a[j]) * (at - Float(j))
            case .at(let a): v = a[i] ?? 0
            case .steps(let a): v = a[i * a.count / m.n]
            case .wave(let low, let high, let turns): v = low + (high - low) * (0.5 - 0.5 * cos(2 * .pi * turns * Float(i) / Float(m.n)))
            }
            if v < k.low || v > k.high { faults.append("mouvement de \(k.name) hors bornes : \(v)"); v = k.clamp(v) }
            o.points[i] = v
        }
        return o
    }
    /// Comme `set`, avec en plus des notes écrites sur place : « =A2!+31 F2+31 », où +n tient la note n pas de plus (ou le silence).
    /// `lift` : des décibels de plus pour les pistes à accords. `chords` : piste → forme, disposition, égrené. `tune` : des réglages changés dans le son d'une piste. Pistes de 1 à 8.
    static func live(_ name: String, _ tempo: Float, _ swing: Float, _ mode: Int, _ k: String, _ s: String, chords: [Int: (Int, Int, Float)] = [:], tune: [Int: [Int: Float]] = [:], _ moves: [Move], _ loud: Float = 1, lift: Float = 0) -> Motif {
        let w = s.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        let plain = w.map { $0.hasPrefix("=") ? "." : $0 }.joined(separator: " | ")
        var m = set(name, tempo, swing, k, plain, loud)
        for (t, x) in w.enumerated() where x.hasPrefix("=") && t < m.parts.count {
            let long = x.dropFirst().split(separator: " ").flatMap { y -> [String] in
                let c = y.split(separator: "+").map(String.init)
                return [c[0]] + [String](repeating: c[0] == "." ? "." : "-", count: c.count > 1 ? Int(c[1]) ?? 0 : 0)
            }
            m.parts[t] = notes(name, long.joined(separator: " "))
        }
        for v in moves {
            if m.parts[v.t] == nil || !P.moves.contains(v.p) { faults.append("\(name) : mouvement sur une piste muette, ou d'un réglage fixe"); continue }
            m.parts[v.t]!.lane.motion[v.p] = drawn(v)
        }
        for (t, c) in chords { m.kit?[t - 1].sound[P.chord] = Float(c.0); m.kit?[t - 1].sound[P.voicing] = Float(c.1); m.kit?[t - 1].sound[P.strum] = c.2 }
        for (t, d) in tune { for (p, v) in d { m.kit?[t - 1].sound[p] = v } }
        for t in chords.keys {
            let up = pow(10, lift / 40), was = m.kit?[t - 1].sound[P.level] ?? 0; m.kit?[t - 1].sound[P.level] = P.all[P.level].clamp(was * up)
            if let o = m.parts[t - 1]?.lane.motion[P.level] { m.parts[t - 1]?.lane.motion[P.level]?.points = o.points.map { $0 > Motion.none / 2 ? P.all[P.level].clamp($0 * up) : $0 } }
        }
        m.tone = (9, mode)
        return m
    }

    static let TRI = 1, SEPT = 2, NEUF = 3, SIX = 4, SUS2 = 5, SUS4 = 6, QUINTE = 7, OCT = 8, QUARTES = 9, GRAPPE = 10
    static let SERRE = 0, RENV1 = 1, RENV2 = 2, OUVERT = 3, PRES = 4
    static let MINEUR = 1, HARMO = 2, DORIEN = 3, PHRYGIEN = 4, LYDIEN = 6

    static let living: [Motif] = [
        // dark ambient
        live("MARÉE NOIRE", 56, 0, PHRYGIEN, "SOUTERRAIN | FEUTRÉE | COURANT D'AIR | GOUTTE DE CAVE | ABYSSE | CLOCHE FÊLÉE | NAPPE TOXIQUE | SOUFFLE PROFOND",
             "UN COUP AU LOIN | . | COURANT D'AIR | GOUTTES LENTES | =A1!+31 F1+31 | . | =A2!+31 F2+31 | SOUFFLES", chords: [7: (QUARTES, PRES, 0.6)],
             [go(7, P.filter, 64, .line([-0.75, 0, -0.35, -0.75])), go(7, P.reverb, 64, .wave(0.35, 0.8, 1)), go(5, P.timbre, 64, .wave(0.15, 0.6, 2)), go(8, P.pan, 48, .wave(-0.8, 0.8, 1))], 0.84, lift: 3),
        live("CATHÉDRALE VIDE", 60, 0, HARMO, "SOUTERRAIN | HALL | COURANT D'AIR | TRIANGLE | SUB | CLOCHE NOYÉE | ORGUE NOYÉ | SPECTRES",
             "UN COUP AU LOIN | . | . | . | =A1!+15 D2+15 E1+15 A1+15 | =.+23 E5,+7 .+23 C5,+7 | =A2!+15 D3+15 E3+15 A2+15 | VOIX/SPECTRES", chords: [7: (TRI, PRES, 0.3)],
             [go(7, P.timbre, 64, .line([0.1, 0.35, 0.7, 0.1])), go(7, P.filter, 64, .line([-0.55, -0.2, 0, -0.55])), go(6, P.delay, 64, .line([0.2, 0.75])), go(8, P.reverb, 64, .wave(0.3, 0.9, 1))], 1, lift: 2),
        live("SOUS LA GLACE", 50, 0, MINEUR, "SOUTERRAIN | PAPIER | GRÉSIL | VERRE | SOUS-MARIN | CRISTAL | ESSAIM LENT | VENT",
             ". | . | ÉTINCELLES | ONZE PAS | =A1!+31 G1+31 | ÉTOILES | =A3!+31 G3+31 | =A3,+31 A3~+31", chords: [7: (SUS2, OUVERT, 1)],
             [go(7, P.filter, 64, .wave(-0.7, 0.1, 1)), go(7, P.morph, 48, .wave(0.2, 0.8, 1)), go(6, P.reverb, 32, .wave(0.3, 0.9, 1)), go(4, P.pan, 11, .steps([-0.7, 0.5, -0.3, 0.8])), go(8, P.filter, 64, .line([-0.6, 0.1, -0.6]))], 1, lift: 3),
        live("RUCHE MORTE", 66, 0, PHRYGIEN, "CAVE | HALL | FRITURE | OS | PLAQUE TECTONIQUE | CLOCHE FÊLÉE | TABLE LENTE | RADIO MORTE",
             "CŒUR | AU FOND DU TUNNEL | FRITURE | OSSEMENTS | ABYSSE | . | =A3!+15 .+15 D4+15 .+15 | =A3,+31 .+31", chords: [7: (GRAPPE, SERRE, 0.8)],
             [go(7, P.filter, 64, .line([-0.6, -0.1, -0.7, 0, -0.6])), go(7, P.timbre, 32, .wave(0.1, 0.8, 1)), go(3, P.level, 64, .line([0.05, 0.4, 0.05])), go(8, P.filter, 64, .wave(-0.5, 0.5, 2)), go(5, P.morph, 64, .wave(0.2, 0.8, 1))], 0.95, lift: 3),
        live("PHARE ÉTEINT", 58, 0, MINEUR, "SOUTERRAIN | FEUTRÉE | COURANT D'AIR | TRIANGLE | SUB | PIANO HANTÉ | PLANÈTES | SONAR",
             "UN COUP AU LOIN | . | COURANT D'AIR | . | =A1!+15 F1+15 D1+15 E1+15 | MÉLODIES/PIANO HANTÉ | =A2!+15 F2+15 D3+15 E3+15 | =A4,+2 .+12", chords: [7: (NEUF, PRES, 0.5)],
             [go(7, P.filter, 64, .line([-0.5, 0, -0.5])), go(8, P.pan, 30, .wave(-0.9, 0.9, 1)), go(8, P.reverb, 64, .line([0.2, 0.9])), go(6, P.delay, 64, .line([0.1, 0.6, 0.1]))], 1, lift: 2),
        live("DERNIER SIGNAL", 72, 0, MINEUR, "CAVE | JET DE VAPEUR | FRITURE | TUYAU FRAPPÉ | ABYSSE | CRISTAL | CIRRUS | SIGNAL PERDU",
             "CŒUR | SOUPAPE | COURANT D'AIR | TUYAUX | =A1!+31 C2+15 G1+15 | . | =A3!+31 C4+15 G3+15 | SIGNAL", chords: [7: (QUARTES, OUVERT, 0.4)],
             [go(7, P.filter, 64, .line([-0.7, -0.5, 0.1, -0.7])), go(8, P.timbre, 32, .wave(0.1, 0.9, 1)), go(8, P.delay, 64, .steps([0.1, 0.5, 0.1, 0.8])), go(2, P.reverb, 64, .line([0.2, 0.8])), go(4, P.pan, 24, .steps([-0.6, 0.2, 0.7]))]),
        live("MINE ABANDONNÉE", 64, 0, MINEUR, "PILON | TÔLE FROISSÉE | COURANT D'AIR | GOUTTE DE CAVE | TURBINE | CLOCHE FÊLÉE | ORGUE NOYÉ | ÉGOUTS",
             "PRESQUE RIEN | AU FOND DU TUNNEL | SOUFFLE | GOUTTES | TURBINE | SPIRALE LENTE | =A2!+31 A2~+15 F2+15 | =A3,+31 A3~+31", chords: [7: (OCT, SERRE, 1), 6: (QUINTE, SERRE, 0.5)],
             [go(5, P.timbre, 64, .line([0.05, 0.5, 0.05])), go(7, P.filter, 64, .wave(-0.8, -0.1, 1)), go(6, P.reverb, 64, .line([0.3, 0.9])), go(8, P.level, 64, .wave(0.1, 0.45, 2))], 1, lift: 3),
        // industriel
        live("HAUTE TENSION", 128, 0, PHRYGIEN, "BÉTON | RIVET | LIME | ENCLUME | TRANSFORMATEUR | CIRCUIT OUVERT | HURLEUR | ARC ÉLECTRIQUE",
             "QUATRE TEMPS | DEUX ET QUATRE | CHAÎNE DE MONTAGE | ENCLUME | INDUSTRIELLE | . | =A2!+1 .+5 A2+1 .+7 A2!+1 .+5 A#2+3 .+5 | NÉON", chords: [7: (QUINTE, SERRE, 0)], tune: [7: [P.filter: -0.15]],
             [go(5, P.filter, 64, .line([-0.55, 0.05])), go(5, P.drive, 64, .line([0.1, 0.6])), go(7, P.drive, 32, .wave(0.2, 0.7, 1)), go(3, P.decay, 16, .steps([0.2, 0.2, 0.7, 0.3])), go(8, P.pan, 48, .steps([-0.8, 0.8, 0]))], 0.8, lift: 5),
        live("LAMINOIR", 110, 0, PHRYGIEN, "PRESSE | PLAQUE | ACIDE | BARIL | FOREUSE | PISTON | STAB D'USINE | MACHINERIE",
             "PRESSE | PRESSE | SEPT PAS | BARILS | FOREUSE | PISTONS | =A2! .+6 A2 .+7 F2! .+6 G2 .+7 | MACHINERIE", tune: [7: [P.aux: 0.3, P.level: 0.55]],
             [go(5, P.timbre, 64, .line([0.1, 0.9, 0.3])), go(5, P.filter, 64, .line([-0.5, 0, -0.5])), go(6, P.filter, 48, .wave(-0.6, 0.3, 1)), go(3, P.pan, 14, .wave(-0.6, 0.6, 1)), go(7, P.reverb, 64, .steps([0.1, 0.1, 0.1, 0.8]))], 0.8),
        live("SURCHAUFFE", 140, 0, MINEUR, "MARTEAU-PIQUEUR | CLAP SALE | LIME | CHAÎNE | COURROIE | HURLEUR | CLAVINET | SIRÈNE D'USINE",
             "INDUSTRIEL | DEUX ET QUATRE | DOUBLES | CHAÎNE | COURROIE | . | =A2!+1 . A2 .+4 A2!+1 . G2 .+4 A2!+1 . A2 .+4 C3!+1 . D3 .+4 | SIRÈNE D'USINE", chords: [7: (QUINTE, SERRE, 0)], tune: [7: [P.drive: 0.5]],
             [go(7, P.drive, 64, .line([0.15, 0.8])), go(7, P.filter, 64, .line([-0.6, 0])), go(5, P.drive, 64, .line([0, 0.55])), go(3, P.filter, 64, .line([-0.4, 0.3])), go(8, P.reverb, 64, .line([0.1, 0.8]))], 0.75, lift: 7),
        live("PIQUET DE GRÈVE", 96, 0.1, MINEUR, "PILON | PLAQUE | BOÎTE | TUYAU FRAPPÉ | PISTON | TABLE QUI TOURNE | ORGUE | MÉGAPHONE",
             "DEMI-TEMPS | DEMI-TEMPS | GALOP | TUYAUX | INDUSTRIELLE | . | =A2!+7 .+7 C3+7 .+7 D3!+7 .+7 G2+7 .+7 | VOIX/UN DEUX", chords: [7: (SUS4, RENV1, 0.2)], tune: [7: [P.drive: 0.4]],
             [go(7, P.filter, 64, .line([-0.5, 0.1, -0.5])), go(5, P.timbre, 32, .wave(0.1, 0.7, 1)), go(4, P.delay, 48, .steps([0, 0, 0.7])), go(8, P.filter, 64, .line([0.5, 0.05]))], 0.8, lift: 8),
        live("ALTERNATEUR", 134, 0, PHRYGIEN, "BÉTON | RIVET | SOMBRE | TÔLE | FM GRONDANTE | LASER | ESSAIM LENT | NÉON MOURANT",
             "QUATRE TEMPS | DÉCALÉE | CONTRETEMPS | SEPT PAS | TECHNO | . | =A2!+27 .+3 A#2+27 .+3 | NÉON", chords: [7: (QUINTE, OUVERT, 0)],
             [go(5, P.timbre, 12, .steps([0.1, 0.8, 0.3])), go(5, P.filter, 64, .line([-0.5, 0])), go(7, P.level, 16, .steps([0, 0.25, 0.4, 0.45])), go(7, P.filter, 64, .wave(-0.7, 0.1, 1)), go(4, P.reverb, 28, .wave(0, 0.7, 1))], 0.92, lift: 4),
        live("FOUR À ARC", 120, 0, HARMO, "PRESSE | JET DE VAPEUR | ÉTINCELLE | ENCLUME | COURROIE | CODE-BARRES | NAPPE TOXIQUE | SCIE CIRCULAIRE",
             "FONDERIE | CONTRETEMPS | ÉTINCELLES | ENCLUME | COURROIE | . | =A2!+15 F2+15 D2+15 E2+15 | SCIE", chords: [7: (TRI, PRES, 0)],
             [go(7, P.filter, 64, .line([-0.7, -0.4, -0.1, 0.2])), go(7, P.timbre, 64, .wave(0.2, 0.8, 2)), go(8, P.level, 64, .line([0, 0.4])), go(2, P.decay, 32, .wave(0.2, 0.8, 1)), go(5, P.morph, 24, .wave(0.1, 0.8, 1))], 0.8, lift: 5),
        // glitch
        live("MÉMOIRE VIVE", 118, 0.1, MINEUR, "COUP NUMÉRIQUE | BÉGAYÉE | MOUCHE | BIT CASSÉ | BASSE CASSÉE | CRISTAL | TABLE LENTE | DONNÉES PERDUES",
             "COUPURES | COUPURES | MOUCHES | BITS | COUPURES | . | =A3!+15 F3+15 C4+15 G3+15 | PAQUETS PERDUS", chords: [7: (SEPT, PRES, 0)],
             [go(7, P.level, 16, .steps([0.42, 0.05, 0.42, 0.42, 0, 0.42, 0.1, 0.42])), go(7, P.filter, 64, .line([-0.5, 0.1, -0.5])), go(4, P.timbre, 11, .steps([0.1, 0.9, 0.4, 0.7])), go(8, P.pan, 7, .steps([-0.9, 0.9, 0, 0.6])), go(3, P.decay, 20, .steps([0.1, 0.1, 0.8, 0.2, 0.1]))], 0.92, lift: 4),
        live("CACHE VIDE", 94, 0.2, DORIEN, "MINIMAL | DISQUE SAUTÉ | VINYLE | RAYURE | SUB | VERRE BRISÉ | RHODES | VOYELLES HACHÉES",
             "SAUT DE DISQUE | ACCROC | FRITURE | . | DUB | . | =A3!+5 .+2 A3,+1 .+5 D3!+5 .+2 D3,+1 .+5 | VOIX/VOYELLES HACHÉES", chords: [7: (NEUF, PRES, 0.35)],
             [go(7, P.pan, 6, .steps([-0.5, 0.5])), go(7, P.delay, 32, .steps([0, 0, 0, 0.8])), go(8, P.filter, 24, .steps([0.3, -0.3, 0.6])), go(2, P.reverb, 32, .steps([0, 0, 0.7, 0])), go(3, P.filter, 64, .wave(-0.3, 0.5, 1))], 0.95, lift: 5),
        live("TAMPON CIRCULAIRE", 136, 0, MINEUR, "MINIMAL | RIVET | FRITURE | ERREUR | BASSE CASSÉE | TAMPON PLEIN | PPG 1 | MESSAGE CORROMPU",
             "COUPURES | ACCROC | DOUBLES | ERREURS | COUPURES | CODE-BARRES | =A3! . A3, . A3* . . A3 . C4! . C4, D4* . . . | VOIX/MESSAGE CORROMPU", chords: [7: (SUS2, SERRE, 0)],
             [go(6, P.morph, 13, .steps([0.1, 0.8, 0.5])), go(6, P.filter, 64, .line([-0.6, 0.2, -0.6])), go(7, P.decay, 12, .steps([0.15, 0.15, 0.7])), go(7, P.timbre, 20, .steps([0.1, 0.5, 0.9, 0.3, 0.7])), go(5, P.timbre, 7, .steps([0.1, 0.6, 0.9])), go(3, P.level, 32, .line([0.05, 0.42]))], 0.85, lift: 7),
        live("FEUILLE DE CALCUL", 126, 0, MINEUR, "COUP NUMÉRIQUE | RIVET | MOUCHE | CLIC | FM SÈCHE | CODE-BARRES | PINCÉ | TÉLÉGRAPHE",
             "QUATRE TEMPS | DÉCALÉE | CROCHES | TÉLÉGRAPHE | PULSATION | . | =A3! . A3 . . A3, . C4! . C4 . . G3, . G3 . | CINQ PAS", chords: [7: (QUARTES, SERRE, 0)],
             [go(7, P.decay, 24, .wave(0.1, 0.8, 1)), go(7, P.timbre, 64, .line([0.1, 0.9])), go(8, P.pan, 5, .steps([-0.8, 0.2, 0.8])), go(5, P.timbre, 12, .steps([0.1, 0.5, 0.2])), go(4, P.reverb, 48, .steps([0, 0, 0.8]))]),
        live("COMPRESSION", 104, 0.15, PHRYGIEN, "COUP NUMÉRIQUE | BÉGAYÉE | ÉTINCELLE | BIT CASSÉ | SUB | VERRE BRISÉ | NUAGE | ARC ÉLECTRIQUE",
             "SAUT DE DISQUE | UN SEUL | MOUCHES | ERREURS | TENUE | CIRCUIT OUVERT | =A3!+15 A#3+15 | NÉON", chords: [7: (GRAPPE, OUVERT, 0)],
             [go(7, P.level, 12, .steps([0.45, 0, 0.45, 0.2])), go(7, P.filter, 32, .steps([-0.6, 0.2, -0.3, 0.5])), go(6, P.delay, 64, .line([0, 0.7])), go(5, P.timbre, 32, .wave(0, 0.5, 1)), go(4, P.pan, 9, .steps([-0.9, 0.9, 0]))], 0.8, lift: 5),
        // et le reste
        live("HOUSE QUI S'OUVRE", 122, 0.2, DORIEN, "CLUB | CLAP | FERMÉ | CONGA | RONDE | SÉQUENCE | RHODES | AAH",
             "QUATRE TEMPS | DEUX ET QUATRE | HOUSE | CONGAS | =A1! .+2 A1 .+2 D2+1 .+2 E1 . A1+1 . G1, | . | =A3!+1 . A3 .+2 A3+1 .+3 D3!+1 . D3 .+2 | AU LOIN", chords: [7: (SEPT, PRES, 0.1)],
             [go(7, P.filter, 64, .line([-0.6, 0])), go(7, P.reverb, 64, .line([0.05, 0.45])), go(3, P.level, 64, .line([0.15, 0.42])), go(5, P.timbre, 64, .line([0.1, 0.6]))], 0.92, lift: 4),
        live("TRANSE LONGUE", 138, 0, MINEUR, "CLUB | CLAP LARGE | OUVERT | ÉCLAT | SCIE SALE | TRANSE | SUPERSCIE | ANGES",
             "QUATRE TEMPS | DEUX ET QUATRE | CONTRETEMPS | . | LA FA DO SOL | TRANSE | =A3! . A3 A3, . A3! . A3 . A3 . A3! . A3 . A3 F3! . F3 F3, . F3! . F3 . F3 . F3! . F3 . F3 C4! . C4 C4, . C4! . C4 . C4 . C4! . C4 . C4 G3! . G3 G3, . G3! . G3 . G3 . G3! . G3 . G3 | .", chords: [7: (TRI, PRES, 0)],
             [go(7, P.filter, 64, .line([-0.65, 0])), go(7, P.decay, 64, .line([0.15, 0.6])), go(6, P.filter, 64, .wave(-0.5, 0.1, 1)), go(6, P.pan, 24, .wave(-0.5, 0.5, 1))], 0.85, lift: 4),
        live("DUB SANS FOND", 118, 0.1, MINEUR, "SOURD | RIM | FIN | GOUTTE | SUB | FM PURE | ORGUE 60 | SONAR",
             "QUATRE TEMPS | RIM DUB | DUB | GOUTTES | DUB | . | =.+2 A3! .+28 | =A4, .+22", chords: [7: (NEUF, SERRE, 0)], tune: [7: [P.hold: 0, P.decay: 0.35]],
             [go(7, P.delay, 64, .wave(0.35, 0.85, 1)), go(7, P.filter, 64, .wave(-0.65, -0.1, 2)), go(7, P.reverb, 48, .wave(0.1, 0.6, 1)), go(5, P.timbre, 64, .wave(0, 0.4, 1))], 0.95, lift: 9),
        live("CASSETTE FONDUE", 78, 0.5, DORIEN, "ROND | GRENIER | VINYLE | WOODBLOCK | CONTREBASSE | VIBRAPHONE | PIANO ÉLEC | OOH",
             "BOOM BAP | FANTÔMES | BOOM BAP | . | =A1!+2 .+4 C2 D2!+2 .+4 E2 G1!+2 .+4 B1 C2!+2 .+2 E1+2 | . | =A3!+6 . D3+6 . G3!+6 . C4+6 . | .", chords: [7: (NEUF, PRES, 0.7)],
             [go(7, P.filter, 64, .wave(-0.45, -0.1, 2)), go(7, P.fmAmt, 24, .wave(-0.04, 0.04, 1)), go(3, P.level, 64, .wave(0.2, 0.42, 1)), go(5, P.level, 32, .wave(0.42, 0.52, 1))], 0.9, lift: 5),
        live("AUBE", 80, 0, MINEUR, "SOURD | FEUTRÉE | SOIE | TRIANGLE | SUB | HARPE | DOUCEUR | ANGES",
             "PRESQUE RIEN | . | . | TIC TAC | =F1!+31 C2+15 G1+15 | =F4,+1 A4+1 C5+1 E5+1 C5,+1 A4+1 C5+1 E5+1 | =F3!+31 C4+15 G3+15 | VOIX/CHŒUR", chords: [7: (SEPT, PRES, 0.6)],
             [go(7, P.filter, 64, .line([-0.5, 0.05])), go(6, P.reverb, 64, .line([0.2, 0.7])), go(6, P.pan, 32, .wave(-0.5, 0.5, 1)), go(8, P.level, 64, .line([0.05, 0.38]))], 1, lift: 1),
        live("PÉRIPH' DE NUIT", 104, 0, MINEUR, "909 | HALL | FERMÉ | TOM FM | MOOGUE | ANALOGUE 6 | CS 80 | SCIE",
             "MOTORIK | DEUX ET QUATRE | DOUBLES | TOMS QUI TOMBENT | =A1! A1 A2, A1 A1! A1 A2, A1 A1! A1 A2, A1 A1! A1 A2, A1 F1! F1 F2, F1 F1! F1 F2, F1 G1! G1 G2, G1 G1! G1 G2, G1 | . | =A3!+15 F3+7 G3+7 | .", chords: [7: (SUS2, OUVERT, 0.3)],
             [go(5, P.filter, 64, .line([-0.8, -0.2, -0.8])), go(7, P.filter, 64, .line([-0.4, 0.1])), go(3, P.pan, 24, .wave(-0.4, 0.4, 1)), go(4, P.reverb, 32, .line([0.1, 0.8]))], 0.95, lift: 3),
        // des suites : chaque pas a son accord
        live("FIN DE SOIRÉE", 122, 0.2, MINEUR, "CLUB | CLAP | FERMÉ | CONGA | RONDE | SÉQUENCE | PIANO DX | AAH",
             "QUATRE TEMPS | DEUX ET QUATRE | HOUSE | CONGAS | =A1!+2 . . A1+1 . . . A1+1 . . . . D2!+2 . . D2+1 . . . D2+1 . . . . F1!+2 . . F1+1 . . . F1+1 . . . . E1!+2 . . E1+1 . . . E1+1 . . G1 . | . | =A3!:SEPT+1 . A3:SEPT . . A3,:SEPT . . A3:NEUF+2 . . . . D4!:NEUF+1 . D4:NEUF . . D4,:SEPT . . D4:NEUF+2 . . . . F3!:SEPT+1 . F3:SEPT . . F3,:SEPT . . F3:NEUF+2 . . . . E3!:SUS4+1 . E3:SUS4 . . E3,:SEPT . . E3:SEPT+2 . . . . | =E4,+31 .+31",
             chords: [7: (SEPT, PRES, 0.1)], [go(7, P.filter, 64, .wave(-0.3, 0.1, 1)), go(8, P.filter, 64, .line([-0.5, 0.1]))], 0.95, lift: 2),
        live("CINQ À SEPT", 86, 0.35, MINEUR, "ROND | RIM | RIDE | WOODBLOCK | CONTREBASSE | VIBRAPHONE | RHODES | OOH",
             "BOOM BAP | UN SEUL | NOIRES | . | =D2!+3 F2+3 G2+3 B1+3 C2!+3 E2+3 F2+3 A2+3 B1!+3 D2+3 E2+3 G#1+3 A1!+3 C2+3 E2+3 C2+3 | =.+11 A4+1 C5+1 .+4 G4+3 .+14 D5+1 C5+1 .+11 E4+3 .+3 | =D4!:NEUF+6 . G3:SEPT+6 . C4!:SEPT+6 . F3:SEPT+6 . B3!:SEPT+6 . E3:SEPT+6 . A3!:NEUF+14 . | .",
             chords: [7: (SEPT, PRES, 0.35)], [go(7, P.filter, 64, .wave(-0.4, 0, 1)), go(6, P.delay, 64, .line([0.1, 0.45]))], 1, lift: 2),
        live("ROUTE SOUS LA PLUIE", 104, 0, MINEUR, "POP | CLAP LARGE | FERMÉ | GOUTTE | TB FM | CARRÉ DOUX | VANGELIS | CS 80",
             "QUATRE TEMPS | DEUX ET QUATRE | CROCHES | GOUTTES | LA FA DO SOL | LA FA DO SOL | =A3!:NEUF+15 F3:SEPT+15 C4!:SUS2+7 C4:TRI+7 G3:SUS4+7 G3:TRI+7 | =E4!+11 D4+3 C4+15 G4!+11 E4+3 D4+15",
             chords: [7: (TRI, PRES, 0.2)], [go(7, P.filter, 64, .line([-0.4, 0.15])), go(6, P.pan, 32, .wave(-0.5, 0.5, 2)), go(6, P.filter, 64, .line([0.1, -0.5]))], 0.9, lift: 2),
        live("PROCESSION DE NUIT", 60, 0, PHRYGIEN, "SOUTERRAIN | HALL | COURANT D'AIR | GOUTTE DE CAVE | ABYSSE | CLOCHE FÊLÉE | ESSAIM LENT | MOINES",
             "UN COUP AU LOIN | AU FOND DU TUNNEL | COURANT D'AIR | GOUTTES LENTES | =A1!+15 G1+15 F1+15 A#1+15 | =.+7 A4+7 .+15 E4+7 .+23 | =A3!:QUARTES+15 G3:QUARTES+15 F3!:QUARTES+15 A#3:GRAPPE+15 | =A2!+31 F2+31",
             chords: [7: (QUARTES, PRES, 0.8)], [go(7, P.filter, 64, .wave(-0.55, 0, 1)), go(7, P.reverb, 64, .line([0.4, 0.85])), go(6, P.pan, 48, .wave(-0.7, 0.7, 1)), go(6, P.reverb, 64, .line([0.2, 0.9]))], 0.9, lift: 3),
        live("HAUTS FOURNEAUX", 132, 0, PHRYGIEN, "PILON | PLAQUE | LIME | ENCLUME | COURROIE | CIRCUIT OUVERT | ANALOGUE 6 | MACHINERIE",
             "FONDERIE | PRESSE | CHAÎNE DE MONTAGE | ENCLUME | COURROIE | . | =A2!:QUINTE+2 . A2:QUINTE . . A2!:QUINTE+3 . . A2:OCT . . A2!:QUINTE+2 . A2:QUINTE . . C3!:QUINTE+3 . A#2!:GRAPPE+3 | .",
             chords: [7: (QUINTE, SERRE, 0)], [go(7, P.drive, 64, .line([0.2, 0.7])), go(7, P.filter, 32, .wave(-0.4, 0.1, 1))], 0.8, lift: 1),
        live("LEVER DU JOUR", 136, 0, MINEUR, "TUNNEL | CLAP LARGE | OUVERT | TOM FM | RONDE | TRANSE | CORDES 2 | ANGES",
             "QUATRE TEMPS | DEUX ET QUATRE | CONTRETEMPS | . | =. A1 A1! A1 . A1 A1! A1 . A1 A1! A1 . A1 A1! A1 . F1 F1! F1 . F1 F1! F1 . F1 F1! F1 . F1 F1! F1 . C2 C2! C2 . C2 C2! C2 . C2 C2! C2 . C2 C2! C2 . G1 G1! G1 . G1 G1! G1 . G1 G1! G1 . G1 G1! G1 | TRANSE | =A3!:SUS2+7 A3:TRI+7 F3!:SEPT+15 C4!:TRI+7 C4:SIX+7 G3!:SUS4+7 G3:TRI+7 | =A4!+31 G4+31",
             chords: [7: (TRI, OUVERT, 0)], [go(7, P.filter, 64, .line([-0.6, 0.2])), go(6, P.filter, 64, .line([-0.5, 0.1]))], 0.85, lift: 2),
        live("MÉMOIRE ABÎMÉE", 90, 0.15, DORIEN, "COUP NUMÉRIQUE | DISQUE SAUTÉ | VINYLE | CLIC | SUB | VERRE BRISÉ | PIANO ÉLEC | DONNÉES PERDUES",
             "SAUT DE DISQUE | UN SEUL | FRITURE | PLUIE DE CLICS | =A1!+11 .+3 F#1!+9 .+5 | . | =A3!:NEUF+2 . A3*:GRAPPE . . D4:SEPT . D4*:SEPT . E3!:OCT . . E3:SEPT+1 F#3!:SEPT+4 . F#3*:SEPT . B3:SUS4+1 . E3!:SUS2+3 . | PAQUETS PERDUS",
             chords: [7: (SEPT, PRES, 0.15)], [go(7, P.stutter, 64, .at([14: 0.6, 15: 0.6, 46: 0.8, 47: 0.8, 62: 0.5, 63: 0.9])), go(7, P.crush, 64, .line([0, 0.35]))], 0.95, lift: 2),
        live("DIMANCHE MATIN", 96, 0.25, MINEUR, "CHAUD | DISCO | SHAKER | BONGO | FRANCHE | GLOCKEN | ORGUE | AAH",
             "BOOM BAP | DEUX ET QUATRE | GALOP | . | =C2!+6 . F1+6 . C2!+6 . A1+6 . D2!+6 . F1+6 . G1!+6 . G1+3 B1+3 | =.+27 G4+1 E4+1 .+27 D5+1 B4+1 | =C4!:TRI+6 . F3:SIX+6 . C4!:TRI+6 . A3:SEPT+6 . D4!:SEPT+6 . F3:SEPT+6 . G3!:SUS4+6 . G3:SEPT+6 . | =E4,+31 D4+31",
             chords: [7: (TRI, PRES, 0.25)], [go(7, P.filter, 64, .wave(-0.55, 0, 1)), go(8, P.filter, 64, .wave(-0.4, 0, 1))], 0.95, lift: 1),
        // l'égrené, pas par pas : plaqué, gratté, roulé
        live("NUIT AU REFUGE", 84, 0.1, MINEUR, "ROND | FEUTRÉE | SHAKER | BONGO | CONTREBASSE | FLÛTE | GUITARE | OOH",
             "BOOM BAP | UN SEUL | GALOP | . | =A1!+7 E2+5 . . F1!+7 C2+5 . . C2!+7 G1+5 . . G1!+7 D2+5 . . | =.+7 E4+3 D4+3 C4+7 .+11 G4+3 E4+3 D4+7 .+7 | =A3!:TRI~45+3 . . A3,:TRI~10+1 . . A3:TRI~25+3 . . F3!:SEPT~45+3 . . F3,:SEPT~10+1 . . F3:SEPT~25+3 . . C4!:TRI~45+3 . . C4,:TRI~10+1 . . C4:SIX~25+3 . . G3!:SUS4~45+3 . . G3,:SUS4~10+1 . . G3:TRI~75+3 . . | .",
             chords: [7: (TRI, PRES, 0.3)], [go(7, P.filter, 64, .wave(-0.5, 0, 1)), go(6, P.delay, 64, .line([0.1, 0.5]))], 1, lift: 2),
        live("BOSSA DE MINUIT", 68, 0, MINEUR, "ROND | RIM | SHAKER | WOODBLOCK | CONTREBASSE | VIBRAPHONE | GUITARE SÈCHE | AAH",
             "BOOM BAP | UN SEUL | CROCHES | . | =D2!+5 . A1+7 . G1!+5 . D2+7 . C2!+5 . G1+7 . A1!+5 . E2+7 . | =.+7 F4+3 E4+3 .+7 D4+7 .+7 E4+3 D4+3 .+7 C4+7 | =D4!:NEUF~0+2 . . D4,:SEPT~0+1 . D4:NEUF~35+2 . . D4,:SEPT~0+1 . G3!:SEPT~0+2 . . G3,:SEPT~0+1 . G3:SIX~35+2 . . G3,:SEPT~0+1 . C4!:SEPT~0+2 . . C4,:SEPT~0+1 . C4:NEUF~35+2 . . C4,:SEPT~0+1 . A3!:NEUF~0+2 . . A3,:SEPT~0+1 . A3:SEPT~35+2 . . A3,:SEPT~0+1 . | .",
             chords: [7: (SEPT, PRES, 0)], [go(7, P.filter, 64, .wave(-0.5, 0, 1)), go(6, P.pan, 32, .wave(-0.4, 0.4, 1)), go(6, P.reverb, 64, .line([0.15, 0.6]))], 1, lift: 2),
    ]
}
