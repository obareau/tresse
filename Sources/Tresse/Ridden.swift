import Foundation

/// Les ensembles à macro : chacun amène une des douze macros, réglée sur ses pistes, et la ligne qu'elle suit toute seule.
/// Le gros bouton reprend la main dès qu'on le tient.
extension Motifs {
    private static func ride(_ recipe: String, _ n: Int, _ s: Shape, _ m: Motif) -> Motif {
        guard let r = Recipe.all.first(where: { $0.name == recipe }), let k = m.kit else { faults.append("\(m.name) : pas de macro \(recipe)"); return m }
        var p = Project(), o = m
        for t in 0..<trackCount { p.sounds[t] = k[t].mixed(to: p.sounds[t]); if let x = m.parts[t] { p.patterns[0].lanes[t] = x.fitted(engine: Int(p.sounds[t][P.engine]), root: k[t].root) } }
        o.macro = Macro(name: r.name, aims: r.aims(p)); o.ride = drawn(Move(t: 0, p: P.drive, n: n, shape: s))
        return o
    }
    private static func bursts(_ a: [(ClosedRange<Int>, Float)]) -> Shape { var d: [Int: Float] = [:]; for (r, v) in a { for i in r { d[i] = v } }; return .at(d) }

    static let ridden: [Motif] = [
        ride("MONTÉE", 64, .line([0, 0, 0.35, 1]), live("DERNIÈRE MESURE", 128, 0, MINEUR, "CLUB | CLAP LARGE | OUVERT | ÉCLAT | SCIE SALE | TRANSE | SUPERSCIE | ANGES",
             "QUATRE TEMPS | DEUX ET QUATRE | CONTRETEMPS | . | =.+1 A1!+1 .+1 A1+1 .+1 A1!+1 .+1 C2+1 .+1 F1!+1 .+1 F1+1 .+1 G1!+1 .+1 G1+1 | =A4! E4 C5 A4 E5 C5 A4 E4 F4! C4 A4 F4 G4! D4 B4 G4 | =A3!+15 C4+15 F3+15 G3+15 | .",
             chords: [7: (TRI, PRES, 0)], [], 0.85, lift: 3)),
        ride("NOYADE", 64, .line([0, 0.1, 0.9, 1, 0.1]), live("BARQUE RETOURNÉE", 74, 0.2, DORIEN, "ROND | GRENIER | VINYLE | GOUTTE | CONTREBASSE | VIBRAPHONE | RHODES | OOH",
             "BOOM BAP | DEUX ET QUATRE | BOOM BAP | GOUTTES | =A1!+2 .+4 A1 D2!+3 .+3 C2+1 | =.+7 E5,+3 .+19 C5,+3 .+11 D5,+3 .+11 | =A3!+13 .+1 D4+13 .+1 | .",
             chords: [7: (NEUF, PRES, 0.4)], [], 0.95, lift: 5)),
        ride("SOUS L'EAU", 64, .steps([0, 0, 0, 1, 1, 1, 0, 0]), live("PORTE DU CLUB", 122, 0.2, DORIEN, "PROFOND | CLAP | FERMÉ | CONGA | RONDE | SÉQUENCE | DEEP | AAH",
             "QUATRE TEMPS | DEUX ET QUATRE | HOUSE | CONGAS | HOUSE PROFONDE | . | =A3!+1 .+4 A3 .+1 A3!+1 .+5 G3!+1 .+4 G3 .+1 D4!+1 .+5 | .",
             chords: [7: (SEPT, PRES, 0)], [], 0.9, lift: 4)),
        ride("EFFONDREMENT", 64, .line([0, 0.35, 0.8, 1]), live("IMMEUBLE", 112, 0, MINEUR, "HANGAR | GRASSE | FERMÉ | TOM FM | MOOGUE | CS 80 | CORDES GRAVES | CHŒUR GRAVE",
             "ÉLECTRO | DEUX ET QUATRE | DOUBLES | . | =A1! . A1 . . A1 . C2 D2! . D2 . . E2 . G1 | =A4!+6 . C5+3 D5+3 E5!+10 .+4 D5!+6 . C5+3 B4+3 A4!+10 .+4 | =A2!+31 D3+15 E3+15 | .",
             chords: [7: (TRI, PRES, 0)], [], 0.85, lift: 4)),
        ride("SURCHAUFFE", 64, .line([0, 0.3, 0.2, 0.7, 1]), live("MÉTAL ROUGE", 134, 0, PHRYGIEN, "BÉTON | PLAQUE | LIME | ENCLUME | PISTON | CIRCUIT OUVERT | STAB D'USINE | MACHINERIE",
             "QUATRE TEMPS | DÉCALÉE | DOUBLES | ENCLUME | INDUSTRIELLE | . | =A2! .+6 A2 .+7 A#2! .+6 A2 .+7 | .", tune: [7: [P.aux: 0.3, P.level: 0.5]], [], 0.75)),
        ride("RAYURE", 64, bursts([(12...15, 0.5), (28...31, 1), (40...41, 0.7), (44...47, 0.35), (56...59, 0.6), (60...63, 1)]), live("BRAS QUI SAUTE", 96, 0.15, MINEUR, "MINIMAL | CRAQUANTE | BRUIT COURT | BOIS DX | SUB | PINCÉ | PIANO ÉLEC | HOQUET",
             "BOOM BAP | DEUX ET QUATRE | CROCHES | . | =A1!+5 . A1 . D2!+3 . C2+1 | =A4! C5 E5 . G5 E5 C5 . A4! D5 F5 . A5 F5 D5 . | =A3!+6 . C4+6 . D4!+6 . G3+6 . | .",
             chords: [7: (SEPT, PRES, 0.1)], [], 0.9, lift: 4)),
        ride("TRANSISTOR", 64, .steps([1, 1, 0, 0, 0, 0, 0, 0.6]), live("POSTE À GALÈNE", 104, 0.1, HARMO, "POP | DISCO | TAMBOURIN | WOODBLOCK | DOIGTS | TROMPETTE | ORGUE 60 | AAH",
             "QUATRE TEMPS | DEUX ET QUATRE | CROCHES | . | =A1!+2 . E2+2 . A1!+2 . E2+2 . D2!+2 . A1+2 . E2!+2 . B1+2 . | =A4!+3 B4+1 C5+5 .+3 B4!+3 A4+1 G#4+5 .+3 | =.+3 A3! .+3 A3+1 .+2 A3! .+3 .+3 D4! .+3 E4+1 .+2 E4! .+3 | .",
             chords: [7: (TRI, PRES, 0)], [], 0.9, lift: 4)),
        ride("DÉSERT", 64, .steps([0, 0, 0, 0, 0, 1, 1, 0.6]), live("PLACE VIDE", 124, 0, MINEUR, "909 | CLAP LARGE | 808 OUVERT | BONGO | SOLIDE | ANALOGUE 4 | SOLINA | ÉTHÉRÉ",
             "QUATRE TEMPS | DEUX ET QUATRE | CONTRETEMPS | SYNCOPE | =A1! . A1 A1 . A1 . A1 F1! . F1 F1 . G1 . G1 | =A4!+2 C5+2 E5+3 .+5 D5!+2 C5+2 G4+3 .+5 | =A3!+15 F3+15 C4+15 G3+15 | .",
             chords: [7: (SEPT, PRES, 0)], [], 0.85, lift: 3)),
        ride("OUVERTURE", 64, .wave(0, 1, 1), live("PREMIER SOLEIL", 106, 0.1, DORIEN, "CHAUD | RIM | SHAKER | TRIANGLE | MOOGUE | ANALOGUE 6 | CORDES 2 | AURORE",
             "QUATRE TEMPS | RIM DUB | CROCHES | . | =A1!+3 . A1 . A2 . . C2!+3 . C2 . G1 | =A4! E5 C5 A5 G5 E5 D5 C5 | =A3!+31 D4+15 E4+15 | .",
             chords: [7: (NEUF, OUVERT, 0.3)], tune: [5: [P.timbre: 0.25, P.filter: -0.3], 6: [P.timbre: 0.2, P.color: 0.25, P.filter: -0.3], 7: [P.timbre: 0.2, P.filter: -0.45]], [], 0.95, lift: 4)),
        ride("À SEC", 64, .steps([0, 0, 1, 0]), live("CHAMBRE SOURDE", 90, 0, MINEUR, "SOURD | RIM | SABLE | RESSORT | FM BOISÉE | KALIMBA | DUB MINEUR | SONAR",
             "QUATRE TEMPS | RIM DUB | CROCHES | . | =A1!+3 .+3 A1+1 C2+1 D2!+3 .+4 | =A4!+2 E5+2 D5+1 C5!+2 A4+2 G4+1 | =.+3 A3! .+3 .+3 A3 .+3 .+3 D4! .+3 .+3 C4 .+3 | .",
             tune: [2: [P.reverb: 0.6, P.delay: 0.5], 6: [P.reverb: 0.6, P.delay: 0.6, P.decay: 0.7], 7: [P.reverb: 0.7, P.delay: 0.7, P.decay: 0.6]], [], 1)),
        ride("VERTIGE", 64, .wave(0, 1, 1), live("MAL DE MER", 62, 0, PHRYGIEN, "SOUTERRAIN | HALL | GRÉSIL | VERRE | ABYSSE | CRISTAL | NUIT POLAIRE | SPECTRES",
             "CŒUR | . | ÉTINCELLES | ONZE PAS | =A1!+31 A#1+31 | =A4!+5 E5+5 A#4+5 D5+5 | =A2!+31 A#2+31 | =A3,+15 .+15",
             chords: [7: (SUS2, OUVERT, 0.6)], tune: [6: [P.lfoRate: 5, P.lfoDest: 1, P.lfo2Rate: 4, P.lfo2Dest: 6], 7: [P.lfoRate: 3, P.lfoDest: 4, P.lfo2Rate: 5, P.lfo2Dest: 1], 8: [P.lfoRate: 6, P.lfoDest: 5, P.lfo2Rate: 3, P.lfo2Dest: 4]], [], 0.8, lift: 3)),
        ride("POMPE", 64, .line([0.2, 0.4, 1, 1]), live("SOUFFLERIE", 126, 0, MINEUR, "909 | CLAP SALE | CYMBALE | KETTLE | REESE | RÉSO | CORDES LONGUES | VENTILATION",
             "QUATRE TEMPS | DEUX ET QUATRE | CONTRETEMPS | . | =A1!+7 A1+7 F1!+7 G1+7 | =.+2 A4! .+2 C5 .+1 .+2 E5! .+2 D5 .+1 | =A3!+15 A3+15 F3+15 G3+15 | .",
             chords: [7: (NEUF, PRES, 0)], [], 0.85, lift: 6)),
    ]
}
