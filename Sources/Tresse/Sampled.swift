import Foundation

/// Les ensembles à WAV : des sons enregistrés dans Tresse, recoupés et remontés. « C4/5 » joue la tranche 5, sur 16.
extension Motifs {
    /// Des tranches à la suite ; 0 : un pas vide ; un nombre négatif : la tranche frappée deux fois.
    private static func cut(_ s: [Int]) -> String { "=" + s.map { $0 == 0 ? "." : $0 < 0 ? "C4*/\(-$0)" : "C4/\($0)" }.joined(separator: " ") }
    private static let order = Array(1...16)

    static let sampled: [Motif] = [
        live("BOUCLE RECOUSUE", 122, 0, MINEUR, "CLUB | CLAP | FERMÉ | BOUCLE DROITE | RONDE | SÉQUENCE | DEEP | AAH",
             ". | . | . | \(cut(order + order + order + [1, 2, 3, 4, 5, 6, 7, 8, 1, 2, 1, 2, -1, -1, -1, -1])) | =A1! .+2 A1 . .+1 C2 . D2! .+2 D2 . .+1 E2 . | . | =A3!+1 .+4 A3 .+1 D4!+1 .+5 | .",
             chords: [7: (SEPT, PRES, 0)], [go(7, P.filter, 64, .line([-0.5, 0.05]))], 0.95, lift: 4),
        live("PUZZLE", 128, 0, DORIEN, "ROND | RIM | FIN | BOUCLE BRISÉE | FRANCHE | PINCÉ | RHODES | OOH",
             ". | . | CROCHES | \(cut([1, 2, 3, 4, 9, 10, 3, 4, 1, 2, 5, 6, 13, 14, 15, 16] + [1, 2, 11, 12, 5, 6, 3, 4, 9, 9, 9, 10, 13, 13, 15, 16])) | =A1!+2 .+2 A1 .+1 G1!+2 .+2 A1 .+1 | . | =A3!+5 .+1 D4+5 .+1 | .",
             chords: [7: (NEUF, PRES, 0.2)], [go(4, P.filter, 64, .line([0.25, 0]))], 0.9, lift: 4),
        live("JUNGLE DE POCHE", 168, 0, MINEUR, "ROND | RIM | FIN | BOUCLE BRISÉE | REESE | GLOCKEN | CORDES LONGUES | ANGES",
             ". | . | . | \(cut([1, 2, 3, 4, 5, 6, 3, 4, 11, 2, 11, 4, 5, 6, 15, -16] + [1, 2, 3, -4, 5, 6, 11, 4, 1, 1, 11, -11, 5, -5, -13, -14])) | =A1!+11 .+3 A1!+7 .+3 G1+3 .+1 | . | =A3!+31 F3+31 | .",
             chords: [7: (SEPT, OUVERT, 0.2)], [go(7, P.filter, 64, .wave(-0.5, 0, 1)), go(4, P.crush, 64, .at([60: 0.4, 61: 0.5, 62: 0.6, 63: 0.7]))], 0.9, lift: 4),
        live("CHAÎNE DÉMONTÉE", 112, 0, PHRYGIEN, "PILON | PLAQUE | USINE À L'ENVERS | BOUCLE D'USINE | PISTON | CIRCUIT OUVERT | STAB D'USINE | MACHINERIE",
             "QUATRE TEMPS | . | \(cut([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 8, 12, 16] + [0, 0, 6, 0, 0, 0, 14, 0, 0, 0, 0, 0, 16, 15, 14, 13])) | \(cut([1, 0, 3, 4, 5, 0, 7, 7, 1, 0, 11, 12, 5, 6, -7, -7])) | INDUSTRIELLE | . | =A2! .+15 A#2 .+14 | .",
             tune: [7: [P.aux: 0.3, P.level: 0.5]], [go(4, P.crush, 64, .line([0, 0.5]))], 0.8),
        live("MIETTES", 92, 0.2, DORIEN, "ROND | GRENIER | VINYLE | MIX EN MIETTES | CONTREBASSE | VIBRAPHONE | RHODES | OOH",
             "BOOM BAP | DEUX ET QUATRE | BOOM BAP | \(cut([1, 0, 0, 5, 0, 0, 1, 0, 9, 0, 0, 13, 0, 11, 0, 0] + [1, 0, 0, 5, 0, 0, 3, 0, 7, 0, 7, 0, 15, 15, -15, 0])) | =A1!+3 .+3 A1+1 C2+1 D2!+3 .+4 | . | . | .",
             tune: [4: [P.filter: 0.1, P.level: 0.5]], [], 0.95),
        live("ROBOT EN MORCEAUX", 110, 0, MINEUR, "COUP NUMÉRIQUE | RIVET | MOUCHE | BIT CASSÉ | BASSE CASSÉE | CARRÉ DOUX | PUCE MINEURE | ROBOT DÉCOUPÉ",
             "ÉLECTRO | DEUX ET QUATRE | DOUBLES | . | =A1! . A1 A2 . A1 . G1 A1! . A1 A2 . C2 . E2 | . | . | \(cut([1, 2, 3, 4, 0, 0, 1, 1, 5, 6, 7, 8, 0, 0, 0, 0] + [9, 10, 11, 12, 0, 0, 9, -9, 13, 13, 13, -13, 5, 3, -2, -1]))",
             [go(8, P.pan, 32, .at([6: -0.6, 7: 0.6, 24: -0.6, 25: 0.6, 26: -0.6, 27: 0.6])), go(8, P.delay, 32, .at([11: 0.5, 27: 0.5]))], 0.9),
        live("PIANO DÉCOUPÉ", 88, 0.35, DORIEN, "ROND | GRENIER | VINYLE | WOODBLOCK | DOIGTS | VIBRAPHONE | PIANO EN TRANCHES | OOH",
             "BOOM BAP | FANTÔMES | BOOM BAP | . | =A1!+2 .+4 C2 D2!+2 .+4 E2 | . | \(cut([1, 0, 0, 2, 0, 0, 1, 0, 9, 0, 0, 10, 0, 5, 0, 6] + [1, 0, 0, 2, 0, 3, 0, 0, 13, 0, 13, 0, 14, 0, -5, 0])) | .",
             tune: [7: [P.crush: 0.2, P.filter: -0.1]], [], 0.95),
        live("CHAPELLE GELÉE", 58, 0, MINEUR, "SOUTERRAIN | FEUTRÉE | GRÉSIL | VERRE | ABYSSE | CLOCHE ENGLOUTIE | CHŒUR GELÉ | CHŒUR À L'ENVERS",
             "CŒUR | . | . | . | =A1!+31 F1+31 | =A4!+11 E5+11 C5+7 A4+15 G4+15 | =A3!+31 F3+31 | =.+15 C4!+15 .+15 A3+15",
             [go(7, P.timbre, 64, .line([0.5, 0.15, 0.03])), go(7, P.filter, 64, .wave(-0.4, 0, 1)), go(8, P.pan, 48, .wave(-0.6, 0.6, 1))], 1),
        live("BOÎTE À CORDES", 104, 0.1, DORIEN, "CHAUD | RIM | SHAKER | CORDE COURTE | BASSE ENREGISTRÉE | CORDE SUR BANDE | CORDE ASPIRÉE | CLOCHE SUR BANDE",
             "QUATRE TEMPS | RIM DUB | CROCHES | =A4 . E4 . C5 . A4 E4 . D5 . A4 . E4 C4 . | =A3!+3 .+2 A3+1 C4+2 . D4!+3 .+2 E4+1 G3+3 | =A3!+7 D4+7 C4+7 E4+7 | =.+14 C4 .+15 D4+1 | =.+7 E5!+7 .+15",
             chords: [6: (NEUF, PRES, 0.5)], [go(4, P.pan, 48, .wave(-0.6, 0.6, 1))], 0.9, lift: 2),
        live("AIGUILLE FOLLE", 96, 0, MINEUR, "MINIMAL | CRAQUANTE | BRUIT COURT | BOUCLE ÉCRASÉE | SUB | PINCÉ | AIGUILLE PERDUE | MIETTES LOINTAINES",
             "BOOM BAP | . | . | =C4! C4 C4 C4 C4 C4 C4 C4 C4! C4 C4 C4 C4 C4 C4 C4 | =A1!+6 . A1+2 . D2!+2 . | . | =C4! .+4 C4 .+1 C4 .+5 C4 . | \(cut([0, 0, 0, 0, 12, 0, 0, 0, 0, 0, 0, 0, 10, 0, 9, 0]))",
             [go(4, P.morph, 64, .steps([0.03, 0.1, 0.16, 0.22, 0.28, 0.35, 0.16, 0.22, 0.6, 0.03, 0.66, 0.1, 0.28, 0.28, 0.91, 0.97])), go(4, P.stutter, 64, .at([60: 4, 61: 4, 62: 6, 63: 6]))], 0.85),
    ]
}
