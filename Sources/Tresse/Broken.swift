import Foundation

/// Les ensembles cassés : chacun montre une façon de se servir de BROYER et de BÉGAYER.
extension Motifs {
    private static let E8: Float = 1, E16: Float = 2, T16: Float = 3, E32: Float = 4, T32: Float = 5, E64: Float = 6, E128: Float = 7
    private static let CR = P.crush, BG = P.stutter

    static let broken: [Motif] = [
        // BROYER seul
        live("GRAIN DE SAMPLER", 92, 0.45, DORIEN, "ROND | GRENIER | VINYLE | WOODBLOCK | CONTREBASSE | VIBRAPHONE | PIANO ÉLEC | OOH",
             "BOOM BAP | FANTÔMES | BOOM BAP | . | =A1!+2 .+4 C2 D2!+2 .+4 E2 | . | =A3!+6 . D3+6 . | .", chords: [7: (NEUF, PRES, 0.5)],
             tune: [1: [CR: 0.28], 2: [CR: 0.35], 3: [CR: 0.4], 5: [CR: 0.25], 7: [CR: 0.32]], [go(7, P.filter, 64, .wave(-0.4, 0, 1)), go(7, CR, 64, .line([0.2, 0.5, 0.2]))], 0.9, lift: 5),
        live("CONSOLE DE POCHE", 144, 0, MINEUR, "COUP NUMÉRIQUE | RIVET | MOUCHE | CLIC | BASSE CASSÉE | CARRÉ DOUX | PINCÉ | TÉLÉGRAPHE",
             "ÉLECTRO | DEUX ET QUATRE | DOUBLES | . | =A1! . A2 . A1 . A2 . F1! . F2 . G1 . G2 . | =A4! C5 E5 A5 E5 C5 A4 C5 F4! A4 C5 F5 G4 B4 D5 G5 | =A3!+3 .+4 F3+3 .+4 | .", chords: [7: (TRI, PRES, 0)],
             tune: [2: [CR: 0.55], 3: [CR: 0.5], 5: [CR: 0.5], 6: [CR: 0.55], 7: [CR: 0.5]], [go(6, CR, 64, .steps([0.35, 0.5, 0.65, 0.8])), go(5, P.timbre, 32, .wave(0.1, 0.7, 1))], 0.85, lift: 4),
        live("CAISSE QUI FOND", 126, 0, MINEUR, "HANGAR | CLAP SALE | FERMÉ | TÔLE | COURROIE | HURLEUR | STAB SOMBRE | SIRÈNE D'USINE",
             "QUATRE TEMPS | DEUX ET QUATRE | CONTRETEMPS | . | COURROIE | . | . | .", tune: [2: [P.reverb: 0.3]],
             [go(2, CR, 64, .line([0, 1])), go(2, P.reverb, 64, .line([0.1, 0.7])), go(5, P.timbre, 64, .line([0.05, 0.8]))], 0.9),
        live("BASSE PIXEL", 130, 0, PHRYGIEN, "BÉTON | RIVET | SOMBRE | TÔLE | FM GRONDANTE | LASER | NAPPE TOXIQUE | NÉON MOURANT",
             "QUATRE TEMPS | DÉCALÉE | CONTRETEMPS | . | TECHNO | . | =A2!+27 .+3 A#2+27 .+3 | .", chords: [7: (QUINTE, OUVERT, 0)],
             [go(5, CR, 12, .steps([0, 0.9, 0.45, 0.7])), go(5, P.filter, 64, .line([-0.3, 0.05])), go(7, P.filter, 64, .wave(-0.7, 0, 1))], 0.9, lift: 3),
        live("POUSSIÈRE LENTE", 58, 0, MINEUR, "SOUTERRAIN | FEUTRÉE | COURANT D'AIR | TRIANGLE | SUB | PIANO HANTÉ | PLANÈTES | SONAR",
             "UN COUP AU LOIN | . | COURANT D'AIR | . | =A1!+31 F1+31 | MÉLODIES/PIANO HANTÉ | =A2!+31 F2+31 | .", chords: [7: (QUARTES, PRES, 0.6)],
             [go(7, CR, 64, .line([0, 0.3, 0.85, 1])), go(7, P.filter, 64, .line([-0.5, -0.1, 0])), go(7, P.reverb, 64, .line([0.3, 0.9])), go(6, CR, 32, .wave(0.1, 0.7, 1))], 0.95, lift: 3),
        live("RADIO ENTERRÉE", 74, 0, HARMO, "CAVE | HALL | FRITURE | GOUTTE DE CAVE | ABYSSE | CLOCHE NOYÉE | ORGUE NOYÉ | SPECTRES",
             "CŒUR | AU FOND DU TUNNEL | FRITURE | GOUTTES | =A1!+15 D2+15 E1+15 A1+15 | . | =A2!+15 D3+15 E3+15 A2+15 | VOIX/SPECTRES", chords: [7: (TRI, PRES, 0.3)],
             tune: [4: [CR: 0.7]], [go(8, CR, 64, .wave(0.2, 0.9, 2)), go(7, CR, 48, .wave(0, 0.6, 1)), go(3, P.pan, 48, .wave(-0.7, 0.7, 1)), go(8, P.filter, 64, .wave(0, 0.5, 1))], 0.9, lift: 3),

        // BÉGAYER seul
        live("DISQUE RAYÉ", 94, 0.2, DORIEN, "MINIMAL | DISQUE SAUTÉ | VINYLE | RAYURE | SUB | VIBRAPHONE | RHODES | OOH",
             "BOOM BAP | DEUX ET QUATRE | BOOM BAP | . | =A1!+5 . A1 . D2!+5 . E2 . | . | =A3!+7 D3+7 G3+7 C4+7 | .", chords: [7: (NEUF, PRES, 0.2)],
             [go(7, BG, 32, .at([12: E16, 13: E16, 14: E16, 15: E16, 28: E32, 29: E32, 30: E32, 31: E32])), go(7, P.pan, 32, .at([12: -0.6, 13: 0.6, 14: -0.6, 15: 0.6])), go(3, BG, 64, .at([60: E32, 61: E32, 62: E64, 63: E64]))], 0.9, lift: 5),
        live("ROULEMENT DE FIN", 128, 0, MINEUR, "CLUB | CLAP LARGE | OUVERT | ÉCLAT | SCIE SALE | TRANSE | SUPERSCIE | ANGES",
             "QUATRE TEMPS | =A2! . . . A2 . . . A2 . . . A2 . . . | CONTRETEMPS | . | LA FA DO SOL | . | =A3!+15 F3+15 C4+15 G3+15 | .", chords: [7: (TRI, PRES, 0)],
             [go(2, BG, 64, .at([48: E8, 49: E8, 50: E8, 51: E8, 52: E16, 53: E16, 54: E16, 55: E16, 56: E32, 57: E32, 58: E32, 59: E32, 60: E64, 61: E64, 62: E128, 63: E128])), go(2, P.level, 64, .line([0.3, 0.3, 0.3, 0.46])), go(7, P.filter, 64, .line([-0.6, 0]))], 0.9, lift: 3),
        live("VOIX COINCÉE", 112, 0.1, MINEUR, "CLUB | CLAP | FERMÉ | CONGA | FM SÈCHE | SÉQUENCE | RHODES | SPEAKER",
             "QUATRE TEMPS | DEUX ET QUATRE | HOUSE | . | PULSATION | . | =A3!+1 .+5 C4+1 .+7 | VOIX/UN DEUX", chords: [7: (SEPT, PRES, 0)],
             [go(8, BG, 32, .at([4: E32, 5: E32, 6: E32, 7: E32, 12: T16, 13: T16, 14: T16, 15: T16, 20: E64, 21: E64, 22: E64, 23: E64, 28: E16, 29: E16, 30: E16, 31: E16])), go(8, P.pan, 32, .steps([0, -0.6, 0, 0.6])), go(7, P.filter, 64, .line([-0.5, 0]))], 0.9, lift: 4),
        live("KICK MITRAILLE", 142, 0, MINEUR, "MARTEAU-PIQUEUR | PLAQUE | LIME | BARIL | PISTON | HURLEUR | STAB D'USINE | MACHINERIE",
             "QUATRE TEMPS | DÉCALÉE | DOUBLES | . | INDUSTRIELLE | . | =A2! .+15 F2 .+14 | .", tune: [7: [P.aux: 0.3, P.level: 0.5]],
             [go(1, BG, 32, .at([12: E32, 13: E32, 14: E32, 15: E32, 24: T16, 25: T16, 26: T16, 27: T16, 28: E64, 29: E64, 30: E64, 31: E64])), go(5, P.timbre, 32, .wave(0.1, 0.8, 1)), go(7, BG, 32, .at([0: E16, 1: E16, 2: E32, 3: E32]))], 0.8),
        live("ARPÈGE BLOQUÉ", 120, 0, MINEUR, "CLUB | RIM | FIN | TRIANGLE | SUB | PINCÉ | DOUCEUR | ANGES",
             "QUATRE TEMPS | RIM DUB | CROCHES | . | =A1!+15 F1+15 D1+15 E1+15 | =A4! C5 E5 A5 C5 E5 A5 C6 | =A3!+15 F3+15 D3+15 E3+15 | .", chords: [7: (SEPT, PRES, 0.4)],
             [go(6, BG, 64, .at([8: E8, 9: E8, 10: E8, 11: E8, 24: E16, 25: E16, 26: E16, 27: E16, 40: E32, 41: E32, 42: E32, 43: E32, 56: E8, 57: E8, 58: E16, 59: E16, 60: E32, 61: E32, 62: E64, 63: E64])), go(6, P.delay, 64, .line([0.1, 0.6])), go(6, P.pan, 24, .wave(-0.5, 0.5, 1))], 0.95, lift: 3),
        live("HATS EN RAFALE", 140, 0, PHRYGIEN, "LONG 808 | 808 | 808 FERMÉ | CLOCHE À VACHE | SUB | CLOCHE FÊLÉE | NAPPE TOXIQUE | CONTREMAÎTRE",
             "TRAP | DEMI-TEMPS | CROCHES | . | . | SPIRALE LENTE | =A2!+31 A#2+31 | .", chords: [7: (QUINTE, OUVERT, 0)],
             [go(3, BG, 64, .at([6: E32, 7: E32, 14: E64, 15: E64, 20: T32, 21: T32, 22: T32, 23: T32, 30: E64, 31: E128, 38: E32, 39: E32, 44: T16, 45: T16, 46: T32, 47: T32, 52: E32, 53: E32, 54: E64, 55: E64, 60: E16, 61: E32, 62: E64, 63: E128])), go(3, P.pan, 32, .wave(-0.5, 0.5, 1)), go(7, P.filter, 64, .wave(-0.7, -0.2, 1))], 0.85, lift: 3),
        live("NAPPE FIGÉE", 66, 0, MINEUR, "SOUTERRAIN | PAPIER | GRÉSIL | VERRE | SOUS-MARIN | CRISTAL | ORGUE NOYÉ | VENT",
             ". | . | ÉTINCELLES | . | =A1!+31 G1+31 | ÉTOILES | =A3!+31 G3+31 | .", chords: [7: (SUS2, OUVERT, 0.8)],
             [go(7, BG, 64, .at([16: E8, 17: E8, 18: E8, 19: E8, 20: E8, 21: E8, 22: E8, 23: E8, 24: E16, 25: E16, 26: E16, 27: E16, 28: E32, 29: E32, 30: E32, 31: E32, 48: T16, 49: T16, 50: T16, 51: T16, 52: T16, 53: T16, 54: T16, 55: T16])), go(7, P.reverb, 64, .wave(0.3, 0.9, 1)), go(7, P.filter, 64, .wave(-0.5, 0.05, 2)), go(6, P.delay, 64, .line([0.1, 0.7]))], 1, lift: 3),

        // les deux ensemble
        live("ERREUR DE LECTURE", 118, 0.1, MINEUR, "COUP NUMÉRIQUE | BÉGAYÉE | MOUCHE | BIT CASSÉ | BASSE CASSÉE | CRISTAL | TABLE LENTE | DONNÉES PERDUES",
             "COUPURES | COUPURES | MOUCHES | BITS | COUPURES | . | =A3!+15 F3+15 C4+15 G3+15 | PAQUETS PERDUS", chords: [7: (SEPT, PRES, 0)],
             [go(7, BG, 20, .at([4: E32, 5: E32, 10: E16, 11: E16, 12: E64, 13: E64, 18: E128])), go(7, CR, 28, .steps([0, 0.5, 0, 0.85, 0.2, 0, 0.7])), go(4, CR, 11, .steps([0, 0.9, 0.4])), go(5, BG, 32, .at([12: E32, 13: E32, 14: E64, 15: E64])), go(8, P.pan, 7, .steps([-0.9, 0.9, 0, 0.6]))], 0.9, lift: 5),
        live("PRESSE À BITS", 110, 0, PHRYGIEN, "PRESSE | PLAQUE | ACIDE | BARIL | FOREUSE | PISTON | STAB D'USINE | MACHINERIE",
             "PRESSE | PRESSE | SEPT PAS | BARILS | FOREUSE | PISTONS | =A2! .+6 A2 .+7 F2! .+6 G2 .+7 | MACHINERIE", tune: [7: [P.aux: 0.3, P.level: 0.55]],
             [go(5, CR, 64, .line([0, 0.75, 0.2])), go(6, CR, 24, .steps([0.1, 0.8, 0.5])), go(2, BG, 32, .at([28: E32, 29: E32, 30: E64, 31: E64])), go(4, BG, 48, .at([8: T16, 9: T16, 10: T16, 11: T16, 40: E64, 41: E64, 42: E64, 43: E64])), go(7, CR, 64, .steps([0, 0.3, 0.6, 0.9]))], 0.8),
        live("DISQUE DUR MORT", 98, 0, MINEUR, "MINIMAL | RIVET | FRITURE | ERREUR | SUB | CODE-BARRES | NUAGE | RADIO MORTE",
             "SAUT DE DISQUE | ACCROC | FRITURE | ERREURS | TENUE | CODE-BARRES | =A3!+31 F3+31 | .", chords: [7: (SUS4, OUVERT, 0)],
             [go(6, BG, 64, .at([12: E64, 13: E64, 14: E64, 15: E64, 28: E32, 29: E32, 30: E128, 31: E128, 44: T32, 45: T32, 46: T32, 47: T32, 56: E8, 57: E8, 58: E16, 59: E16, 60: E32, 61: E64, 62: E128, 63: E128])), go(6, CR, 64, .line([0, 0.9])), go(7, CR, 64, .steps([0, 0, 0.5, 0.9])), go(1, CR, 64, .line([0, 1])), go(4, P.pan, 9, .steps([-0.9, 0.9, 0]))], 0.85, lift: 5),
        live("SIGNAL COUPÉ", 62, 0, MINEUR, "CAVE | JET DE VAPEUR | FRITURE | TUYAU FRAPPÉ | ABYSSE | CRISTAL | CIRRUS | SIGNAL PERDU",
             "CŒUR | SOUPAPE | COURANT D'AIR | TUYAUX | =A1!+31 C2+15 G1+15 | . | =A3!+31 C4+15 G3+15 | SIGNAL", chords: [7: (QUARTES, OUVERT, 0.4)],
             [go(7, BG, 48, .at([20: E8, 21: E8, 22: E8, 23: E8, 24: E32, 25: E32, 26: E32, 27: E32, 44: E64, 45: E64, 46: E64, 47: E64])), go(7, CR, 64, .line([0.1, 0.7, 0.1])), go(8, CR, 64, .wave(0, 0.9, 2)), go(4, BG, 32, .at([24: T16, 25: T16, 26: T16, 27: T16])), go(7, P.filter, 64, .wave(-0.5, 0, 1))], 0.9),
        live("MACHINE QUI LÂCHE", 136, 0, MINEUR, "BÉTON | RIVET | LIME | CHAÎNE | COURROIE | HURLEUR | CLAVINET | SIRÈNE D'USINE",
             "QUATRE TEMPS | DEUX ET QUATRE | DOUBLES | CHAÎNE | COURROIE | . | =A2!+1 . A2 .+4 A2!+1 . G2 .+4 | .", chords: [7: (QUINTE, SERRE, 0)], tune: [7: [P.drive: 0.4]],
             [go(1, CR, 64, .line([0, 0.2, 0.6, 1])), go(2, CR, 64, .line([0, 0.2, 0.9])), go(3, CR, 64, .line([0, 0.8])), go(5, CR, 64, .line([0, 0.1, 0.8])), go(7, CR, 64, .line([0, 0.9])), go(5, BG, 64, .at([56: E16, 57: E16, 58: E16, 59: E16, 60: E32, 61: E32, 62: E64, 63: E64])), go(7, BG, 64, .at([44: E32, 45: E32, 46: E32, 47: E32, 60: E32, 61: E64, 62: E128, 63: E128]))], 0.8, lift: 6),
        live("HASARD CONTRÔLÉ", 124, 0, DORIEN, "CLUB | CLAP | FERMÉ | CONGA | RONDE | SÉQUENCE | RHODES | AAH",
             "QUATRE TEMPS | DEUX ET QUATRE | HOUSE | . | =A1! .+2 A1 .+2 D2+1 .+2 E1 . A1+1 . G1, | =A4! C5 D5 E5 G5 E5 D5 C5 | =A3!+1 . A3 .+2 A3+1 .+3 D3!+1 . D3 .+2 | .", chords: [7: (SEPT, PRES, 0)],
             tune: [6: [P.lfoRate: 6, P.lfoAmt: 0.8, P.lfoDest: 8, P.lfoShape: 5, P.lfo2Rate: 7, P.lfo2Amt: 1, P.lfo2Dest: 7, P.lfo2Shape: 5], 3: [P.lfoRate: 6, P.lfoAmt: 0.7, P.lfoDest: 8, P.lfoShape: 5]],
             [go(6, P.pan, 24, .wave(-0.6, 0.6, 1)), go(7, P.filter, 64, .line([-0.5, 0]))], 0.9, lift: 3),
        live("DÉSINTÉGRATION", 84, 0, MINEUR, "SOURD | FEUTRÉE | SOIE | TRIANGLE | SUB | HARPE | DOUCEUR | ANGES",
             "PRESQUE RIEN | . | . | . | =F1!+31 C2+15 G1+15 | =F4,+1 A4+1 C5+1 E5+1 C5,+1 A4+1 C5+1 E5+1 | =F3!+31 C4+15 G3+15 | .", chords: [7: (SEPT, PRES, 0.6)],
             [go(7, CR, 64, .line([0, 0.15, 0.5, 1])), go(6, CR, 64, .line([0, 0.3, 0.9])), go(6, BG, 64, .at([36: E16, 37: E16, 38: E16, 39: E16, 44: E32, 45: E32, 46: E32, 47: E32, 52: E32, 53: E32, 54: E64, 55: E64, 60: E64, 61: E64, 62: E128, 63: E128])), go(7, P.reverb, 64, .line([0.3, 0.9])), go(6, P.pan, 32, .wave(-0.5, 0.5, 1))], 0.95, lift: 2),
    ]
}
