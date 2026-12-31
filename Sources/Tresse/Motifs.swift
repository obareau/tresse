import Foundation

/// Ce que joue une piste. `drum` : les notes sont des écarts autour de 60, posés sur la note propre à la piste.
/// `ours` : écrit pour le catalogue, donc ses verrous ne partent que vers les moteurs qui les comprennent.
struct Part: Equatable {
    var name = "", lane = Lane(), drum = false, ours = true
    func fitted(engine: Int, root: Int) -> Lane {
        var l = lane
        for i in l.steps.indices where l.steps[i].on {
            if drum { l.steps[i].note = max(0, min(127, root + l.steps[i].note - 60)) }
            if ours {
                if ![6, 7, 14].contains(engine) { l.steps[i].lock[P.harm] = -1 }        // l'accord
                if engine != 23 { l.steps[i].lock[P.morph] = -1 }                        // le charleston ouvert
            }
        }
        return l
    }
}
/// Un motif prêt à jouer : une partie pour la piste choisie, ou les huit avec leurs sons et leur tempo.
struct Motif {
    var name: String, parts: [Part?], kit: [Preset]? = nil, tempo: Float = 120, swing: Float = 0
    var whole: Bool { kit != nil }
}
struct Shelf { let name: String, motifs: [Motif] }

enum Motifs {
    /// Ce qui n'a pas pu être lu dans les textes ci-dessous ; vide, sinon les vérifications échouent.
    private(set) static var faults: [String] = []

    // MARK: lire l'écriture

    /// Des frappes, un signe par pas : X fort, x normal, o léger, ? une fois sur deux, 2 3 4 répétées, O charleston ouvert.
    /// `tones` : les hauteurs, en demi-tons, prises à tour de rôle.
    private static func hits(_ name: String, _ s: String, _ tones: [Int] = [0]) -> Part {
        let c = Array(s.filter { $0 != " " })
        var l = Lane(), k = 0
        l.length = min(stepCount, max(1, c.count))
        if c.isEmpty || c.count > stepCount { faults.append(name) }
        for (i, ch) in c.prefix(stepCount).enumerated() where ch != "." {
            guard let v = ["X": 120, "x": 96, "o": 62, "?": 72, "2": 92, "3": 90, "4": 86, "O": 100][String(ch)] else { faults.append("\(name) : \(ch)"); continue }
            var t = Step(on: true, note: 60 + tones[k % tones.count], vel: v)
            k += 1
            if ch == "?" { t.prob = 50 }
            if let n = ch.wholeNumberValue { t.ratchet = n }
            if ch == "O" { t.lock[P.morph] = 0.66 }
            l.steps[i] = t
        }
        return Part(name: name, lane: l, drum: true)
    }
    private static let letters: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
    private static let chords = ["oct": 0, "5": 1, "sus4": 2, "m": 3, "m7": 4, "m9": 5, "m11": 6, "69": 7, "M9": 8, "M7": 9, "M": 10]
    /// Des notes, un mot par pas : « . » silence, « - » tient la précédente, « A2 » une note (A4 = 440 Hz).
    /// Après la note : ! forte, , douce, ~ liée, ? une fois sur deux, * répétée, :m7 l'accord.
    private static func notes(_ name: String, _ s: String) -> Part {
        let w = s.split(separator: " ").map(String.init)
        var l = Lane(), last: Int?, held = 1
        l.length = min(stepCount, max(1, w.count))
        if w.isEmpty || w.count > stepCount { faults.append(name) }
        for (i, x) in w.prefix(stepCount).enumerated() {
            if x == "." { last = nil; continue }
            if x == "-" { if let j = last { held += 1; l.steps[j].len = held * 8 - 2 } else { faults.append("\(name) : tenue sans note") }; continue }
            let sides = x.split(separator: ":").map(String.init)
            var c = Array(sides[0]), t = Step(on: true, note: 48, vel: 92)
            while let e = c.last, "!,~?*".contains(e) {
                switch e { case "!": t.vel = 118; case ",": t.vel = 66; case "~": t.slide = true; case "?": t.prob = 50; default: t.ratchet = 2 }
                c.removeLast()
            }
            let sharp = c.count == 3 && c[1] == "#"
            guard c.count == (sharp ? 3 : 2), let n = letters[c[0]], let o = c.last?.wholeNumberValue else { faults.append("\(name) : \(x)"); continue }
            t.note = 12 * (o + 1) + n + (sharp ? 1 : 0); t.len = 5
            if sides.count > 1 { if let k = chords[sides[1]] { t.lock[P.harm] = (Float(k) + 0.5) / 11 } else { faults.append("\(name) : \(x)") } }
            l.steps[i] = t; last = i; held = 1
        }
        return Part(name: name, lane: l)
    }
    private static func x(_ n: Int, _ s: String) -> String { Array(repeating: s, count: n).joined(separator: " ") }
    /// k coups répartis au plus égal sur n pas.
    private static func even(_ k: Int, _ n: Int) -> Part { hits("\(k) SUR \(n)", String((0..<n).map { $0 == 0 ? "X" : $0 * k % n < k ? "x" : "." })) }

    // MARK: les parties

    private static let kicks = [
        hits("QUATRE TEMPS", "X...X...X...X..."), hits("QUATRE ET RELANCE", "X...X...X...X..o"), hits("ROULANT", "X...X..oX...X.o."), hits("TECHNO CASSÉ", "X..X..X...X..X.."),
        hits("BOOM BAP", "X..o....x.X....."), hits("HIP-HOP LENT", "X.......x.x....."), hits("TRAP", "X.....x.......x. X...x.....2....."), hits("DEMI-TEMPS", "X.........x....."),
        hits("ÉLECTRO", "X..x..x...X....."), hits("BREAK", "X.x.......xx...."), hits("DRUM AND BASS", "X.........X....."), hits("DEUX TEMPS", "X......o..X....."),
        hits("DUBSTEP", "X.....o......... X..o..........o."), hits("TROIS-TROIS-DEUX", "X..x..x.X..x..x."), hits("SUR LE TROIS", "........X......."), hits("MARTEAU", "X...X...X...X.22"),
        hits("VALSE", "X...o...o..."), hits("PRESQUE RIEN", "X..............."),
    ]
    private static let snares = [
        hits("DEUX ET QUATRE", "....X.......X..."), hits("FANTÔMES", "....X.o....oX.o."), hits("BREAK", "....X..o.o..X..o"), hits("DEMI-TEMPS", "........X......."),
        hits("TRAP ROULÉE", "........X....... ........X...2.34"), hits("TROIS-TROIS-DEUX", "...x..X....x..X."), hits("ÉLECTRO", "....X.......X.x."), hits("GARAGE", "....X..?....X?.o"),
        hits("DÉCALÉE", "....X.....X....."), hits("MARCHE", "x.oox.oox.ooxoxo"), hits("ROULEMENT", "x.o.x.o.xoxo2222"), hits("RIM DUB", "......x......x.."),
        hits("FIN DE PHRASE", "....X.......X... ....X.......X.XX"), hits("CONTRETEMPS", "..x...x...x...x."), hits("AU HASARD", "....X..?.?..X.??"),
    ]
    private static let hats = [
        hits("CONTRETEMPS", "..O...O...O...O."), hits("CROCHES", "x.o.x.o.x.o.x.o."), hits("DOUBLES", "XoxoXoxoXoxoXoxo"), hits("HOUSE", "o.Ooo.Ooo.Ooo.Oo"), hits("DISCO", "xoOoxoOoxoOoxoOo"),
        hits("NOIRES", "x...x...x...x..."), hits("BOOM BAP", "x.x.x.xox.x.x.O."), hits("TRAP", "x.x.x.x.x.2.x.3."), hits("TRAP FOLLE", "x.x.2.x.x.x.3.4. x.x.x.2.x.4.x.x."),
        hits("GARAGE", "..x...x...x..ox."), hits("ÉLECTRO", "x.xxx.xxx.xxx.xO"), hits("BREAK", "x.x.x.x.x.O.x.x."), hits("GALOP", "X.ooX.ooX.ooX.oo"), hits("VAPEUR", "XOooXOooXOooXOoo"),
        hits("DUB", "..o...o...o..?o."), hits("SEPT PAS", "x.x.xo."), hits("CINQ PAS", "x.ox."), hits("AU HASARD", "x?x?x?x?x?x?x?x?"),
    ]
    private static let percs = [
        hits("CLAVE SON", "x..x..x...x.x..."), hits("CLAVE RUMBA", "x..x...x..x.x..."), hits("CLAVE BOSSA", "x..x..x...x..x.."), hits("CINQUILLO", "x.xx.xx.x.xx.xx."),
        hits("CLOCHE EN DOUZE", "x.x.xx.x.x.x"), hits("CONGAS", "o.x.o.XXo.x.o.XX", [0, 0, 0, 5, 5]), hits("BOIS EN DOUZE", "..x..x..x.2.", [0, 5, 12, 7]), hits("TOMS QUI TOMBENT", "..........xxxxXX", [12, 12, 7, 7, 0, 0]),
        hits("GOUTTES", "?..?.?..?..?..?.", [0, 7, 3, 12, 10]), hits("CLOCHE À VACHE", "x.xx.x.xx.x.x.x."), hits("SYNCOPE", "...x..x....x..x."), hits("RÉPONSE", "................ ..x..x.x..x.2.x.", [0, 5, 0, 7]),
        hits("UN SUR TROIS", "x.."), hits("CINQ PAS", "x..o.", [0, 7]), hits("SEPT PAS", "x..x.o.", [0, 5, 3]), hits("ONZE PAS", "x...x..x.o.", [0, 3, 7, 12]),
    ]
    private static let basses = [
        notes("OCTAVES", "A1! . A2 . A1! . A2 . A1! . A2 . G1! . G2 ."), notes("CONTRETEMPS", x(4, ". . A1! -")), notes("ROULANTE", x(4, ". A1 A1, A1")), notes("TENUE", "A1! " + x(15, "-")),
        notes("ACIDE 1", "A1! A1 A2~ . A1 . C2! A1~ . A1 G1 . A1! E2~ A1 ."), notes("ACIDE 2", "A1! . A1 A2~ G2 . A1! . D2 D#2~ E2 . A1 A1, C2~ ."), notes("ACIDE 3", "A2! A1 . A1 A#1~ A1 . A2! . A1 G2~ A2~ . A1 E1! ."),
        notes("DUB", "A1! - . . . . C2 . . E1 . . G1 - . ."), notes("HOUSE PROFONDE", "A1! . . A1 . . C2 - . . G1 . A1 - . E2,"), notes("GARAGE", "A1! - . . . . . A2 . . G1! - . . E1 G1"),
        notes("FUNK", "A1! . . A2 . G2, A2 . . E1 . G1 A1 . C2 C#2~"), notes("TECHNO", "A1! . A1, . A1 . A1, C2 . A1 . A1, G1 . A1 ."), notes("CROCHES", "A1! . A1 . A1 . A1 . A1! . A1 . A1 . A1 ."),
        notes("LONGUE 808", "A1! - - - - - . A1 - - . . C2 - - . A1! - - - - - . . F1 - - - E1~ - - ."), notes("DRUM AND BASS", "A1! - - - - - . . . . C2 - G1~ - - . A1! - - - - - . . . . E1 - D#1~ - D1~ -"),
        notes("PROMENADE", "A1! - - . C2 - - . D2 - - . E2 - G2 ."), notes("SEPT PAS", "A1! . A1, C2 . G1 ."),
        notes("LA FA DO SOL", x(4, "A1! . A1 A1,") + " " + x(4, "F1! . F1 F1,") + " " + x(4, "C2! . C2 C2,") + " " + x(4, "G1! . G1 G1,")),
        notes("LA SOL FA MI", "A1! - - . . . A1 . . . A2 . A1 . . . G1! - - . . . G1 . . . G2 . G1 . . . F1! - - . . . F1 . . . F2 . F1 . . . E1! - - . . . E1 . . . E2 . G1 . . ."),
    ]
    private static let arps = [
        notes("MONTÉE", x(4, "A3! C4 E4 A4")), notes("DESCENTE", x(4, "A4! E4 C4 A3")), notes("ALLER-RETOUR", x(2, "A3! C4 E4 A4 C5! A4 E4 C4")), notes("DEUX OCTAVES", x(2, "A3! C4 E4 A4 C5 E5 A5 E5")),
        notes("EN CROCHES", "A3! . C4 . E4 . A4 . C5! . A4 . E4 . C4 ."), notes("TROIS CONTRE QUATRE", "A3! C4 E4"), notes("MINEUR SEPT", x(4, "A3! C4 E4 G4")), notes("SUSPENDU", "A3! D4 E4 A4 D5"),
        notes("PÉDALE", "A3! E4 A3, F4 A3! G4 A3, E4 A3! D4 A3, E4 A3! C4 A3, B3"), notes("SÉQUENCE", "A2! A2, E3 A2 G3! A2, C4 A2 A2! A2, E3 A2 D4! A2, B3 A2"), notes("CASCADE", "E5! C5 A4 . C5! A4 E4 . A4! E4 C4 . E4! C4 A3 ."),
        notes("TRANSE", ". A4! A4, E5 . A4! C5, A4 . A4! A4, D5 . A4! C5, B4"), notes("TREMBLÉ", "A4!* . E4 . C4* . E4 . A4!* . G4 . E4* . C4 ."), notes("AU HASARD", "A3! C4? E4 G4? A4! C5? E4? A4 A3! E4? D4 C4? E5!? C5? B4 A4?"),
        notes("LA FA DO SOL", x(4, "A3! C4 E4 C4") + " " + x(4, "F3! A3 C4 A3") + " " + x(4, "G3! C4 E4 C4") + " " + x(4, "G3! B3 D4 B3")),
        notes("LA SOL FA MI", x(4, "A4! E4 C4 E4") + " " + x(4, "G4! D4 B3 D4") + " " + x(4, "F4! C4 A3 C4") + " " + x(4, "E4! B3 G3 B3")),
    ]
    private static let tunes = [
        notes("APPEL", "A4! - . C5 - . E5! - . . . D5 . . G4 ."), notes("RÉPONSE", ". . . . . . . . E5! - D5 C5 - A4 - ."), notes("LANCINANT", "E5! . . D5 . . C5 . . E5! . . D5 . B4 ."), notes("BERCEUSE", "E4! - - - G4 - A4 - C5! - B4 - G4 - - ."),
        notes("SAUTS", "A3! . A4 . . E4 . D5 . . A4 . C5! . . ."), notes("GLISSADE", "A4! - C5~ - B4~ - G4~ - A4! - - - E4~ - - -"), notes("TROIS NOTES", "A4! . . . C5 . . . . . B4 . . . . ."), notes("PLUIE FINE", "A5? . . E5 . C5? . . D5 . . A4? . . G5? ."),
        notes("LENTE", "A4! - - - - - - - C5 - - - B4 - - - E5! - - - - - - - D5 - - - G4 - - -"), notes("SIRÈNE", "A4! - - - E5~ - - - A4~ - - - E5~ - - -"), notes("CINQ PAS", "A4! . E4 G4 ."), notes("SEPT PAS", "A4! . C5 . E5 D5 ."),
        notes("BLUES", "A4! . C5 D5 D#5~ D5 C5 . A4! . G4 A4 . . E4 ."), notes("MACHINE À ÉCRIRE", "A4! A4, . A4 . A4 A4, . C5! . A4 . G4 G4, . ."),
        notes("LA FA DO SOL", "E5! - - . C5 - A4 . . . C5 - E5 - . . F5! - - . C5 - A4 . . . C5 - F5 - . . E5! - - . G5 - E5 . . . D5 - C5 - . . D5! - - . B4 - G4 . . . B4 - D5 - . ."),
    ]
    private static let harmony = [
        notes("CONTRETEMPS", x(4, ". . A3:m7 .")), notes("DUB", ". . . A3!:m9 . . . . . . . . . . . ."), notes("DUB À DEUX", ". . A3!:m9 . . . . . . A3,:m9 . . . . . ."), notes("HOUSE", "A3!:m7 . . A3:m7 . . A3:m7 . . . G3!:sus4 . . G3:sus4 . ."),
        notes("RAVE", "A3!:m . . A3:m . . A3:m . . . C4!:m . . D4:m . ."), notes("TENU", "A3!:m9 " + x(15, "-")), notes("DEUX ACCORDS", "A3!:m9 " + x(15, "-") + " F3!:M7 " + x(15, "-")), notes("TROIS-TROIS-DEUX", "A3!:m . . A3:m . . A3:m . A3!:m . . A3:m . . A3:m ."),
        notes("REGGAE", ". . . . A3!:m . . . . . . . A3!:m . . ."), notes("SKANK", x(4, ". . A3!:m A3,:m")), notes("PIANO HOUSE", "A3!:m7 . . A3:m7 . . F3!:M7 . . F3:M7 . . G3!:M . G3:M ."), notes("POULS", x(4, "A3!:m7 . A3,:m7 .")),
        notes("LA FA DO SOL", ["A3!:m", "F3!:M", "C4!:M", "G3!:M"].map { $0 + " " + x(13, "-") + " . ." }.joined(separator: " ")),
        notes("LA SOL FA MI", ["A3!:m7", "G3!:M", "F3!:M7", "E3!:m7"].map { ". . " + $0 + " - . . . . . . " + $0.replacingOccurrences(of: "!", with: ",") + " - . . . ." }.joined(separator: " ")),
    ]
    private static let evens = [(2, 5), (3, 7), (3, 8), (5, 8), (4, 9), (5, 9), (3, 10), (4, 11), (5, 12), (7, 12), (5, 13), (3, 16), (5, 16), (7, 16), (9, 16), (11, 16)].map { even($0, $1) }

    private static let shelves: [(String, [Part])] = [("KICKS", kicks), ("CAISSES", snares), ("HATS", hats), ("PERCUS", percs), ("BASSES", basses), ("ARPÈGES", arps), ("MÉLODIES", tunes), ("ACCORDS", harmony), ("EUCLIDE", evens)]

    // MARK: les ensembles

    private static let balance: [(Float, Float)] = [(0.56, 0), (0.46, 0), (0.42, 0.15), (0.4, -0.25), (0.5, 0), (0.43, 0.22), (0.43, -0.12), (0.4, 0.1)]
    private static func kit(_ s: String, _ loud: Float = 1) -> [Preset] {
        let w = s.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        let k = w.compactMap { x -> Preset? in
            let p = x.split(separator: "/").map(String.init)
            let r = p.count == 2 ? Presets.families.first { $0.name == p[0] }?.presets.first { $0.name == p[1] } : nil
            if r == nil { faults.append("son \(x)") }
            return r
        }
        if k.count != trackCount { faults.append("kit de \(k.count) sons") }
        // l'équilibre de départ : la grosse caisse et la basse devant, le reste réparti dans la stéréo
        return zip(k, balance).map { p, b in var p = p; p.sound[P.level] = b.0 * loud; p.sound[P.pan] = b.1; return p }
    }
    private static let kits: [String: [Preset]] = [
        "club": kit("KICKS/CLUB | CAISSES/CLAP | HATS/FERMÉ | PERCUS/CONGA | BASSES/RONDE | LEADS/SÉQUENCE | ACCORDS/HOUSE | VOIX/VOYELLES"),
        "hangar": kit("KICKS/HANGAR | CAISSES/909 | HATS/SOMBRE | PERCUS/TÔLE | BASSES/ACIDE | LEADS/LASER | ACCORDS/STAB RAVE | TEXTURES/RADAR"),
        "dub": kit("KICKS/SOURD | CAISSES/RIM | HATS/FIN | PERCUS/GOUTTE | BASSES/SUB | CLOCHES/FM PURE | ACCORDS/DUB MINEUR | TEXTURES/SONAR"),
        "rue": kit("KICKS/LONG 808 | CAISSES/808 | HATS/808 FERMÉ | PERCUS/CLOCHE À VACHE | BASSES/SUB | CLOCHES/GLOCKEN | ACCORDS/CORDES COURTES | VOIX/LUTIN"),
        "grenier": kit("KICKS/ROND | CAISSES/GRENIER | HATS/SABLE | PERCUS/WOODBLOCK | BASSES/CONTREBASSE | CLOCHES/VIBRAPHONE | ACCORDS/MAJ7 DOUX | VOIX/RADIO LOINTAINE"),
        "robot": kit("KICKS/909 | CAISSES/SÈCHE | HATS/MÉTAL | PERCUS/ZAP | BASSES/FM SÈCHE | LEADS/8 BITS | ACCORDS/CORDES COURTES | VOIX/ROBOT"),
        "nuit": kit("KICKS/PROFOND | CAISSES/GRASSE | HATS/FERMÉ | PERCUS/TOM GRAVE | BASSES/SYNTHÉ DX | LEADS/CS 80 | NAPPES/SOLINA | CLOCHES/TUBULAIRE"),
        "soleil": kit("KICKS/BOIS CREUX | CAISSES/RIM | HATS/SHAKER | PERCUS/LATINE | BASSES/ÉLECTRIQUE | CLOCHES/MARIMBA | ACCORDS/HOUSE | CLOCHES/KALIMBA"),
        "rupture": kit("KICKS/SEC | CAISSES/CLAIRE | HATS/BRUIT COURT | PERCUS/VERRE | BASSES/REESE | LEADS/TABLE QUI TOURNE | NAPPES/SOLINA SOMBRE | VOIX/SAM"),
        "usine": kit("KICKS/GABBER | CAISSES/CASSÉE | HATS/ACIDE | PERCUS/RESSORT | BASSES/FM GRONDANTE | LEADS/HURLEUR | ACCORDS/QUINTE | TEXTURES/PARASITE", 0.78),
    ]
    /// Huit parties : « KICKS/QUATRE TEMPS », ou « . » pour une piste qui se tait. Sans famille, c'est celle qui va d'habitude à la piste.
    private static func set(_ name: String, _ tempo: Float, _ swing: Float, _ k: String, _ s: String) -> Motif {
        let w = s.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        if w.count != trackCount || kits[k] == nil { faults.append("ensemble \(name)") }
        let parts = w.enumerated().map { t, x -> Part? in
            if x == "." { return nil }
            let p = x.split(separator: "/").map(String.init), f = p.count == 2 ? p[0] : ["KICKS", "CAISSES", "HATS", "PERCUS", "BASSES", "ARPÈGES", "ACCORDS", "MÉLODIES"][t]
            let r = shelves.first { $0.0 == f }?.1.first { $0.name == p.last }
            if r == nil { faults.append("\(name) : \(x)") }
            return r
        }
        return Motif(name: name, parts: parts, kit: kits[k] ?? [], tempo: tempo, swing: swing)
    }
    private static let sets: [Motif] = [
        set("HOUSE", 122, 0.2, "club", "QUATRE TEMPS | DEUX ET QUATRE | HOUSE | CONGAS | HOUSE PROFONDE | . | HOUSE | ."),
        set("HOUSE AU PIANO", 124, 0.15, "club", "ROULANT | DEUX ET QUATRE | DISCO | CLOCHE À VACHE | CONTRETEMPS | . | CONTRETEMPS | RÉPONSE"),
        set("DISCO", 118, 0.05, "club", "QUATRE TEMPS | DEUX ET QUATRE | DISCO | CONGAS | OCTAVES | EN CROCHES | POULS | ."),
        set("GARAGE", 132, 0.45, "club", "DEUX TEMPS | GARAGE | GARAGE | SYNCOPE | GARAGE | . | DUB À DEUX | RÉPONSE"),
        set("TECHNO", 134, 0, "hangar", "QUATRE TEMPS | . | CONTRETEMPS | SEPT PAS | TECHNO | TROIS CONTRE QUATRE | . | ."),
        set("ACIDE", 128, 0.08, "hangar", "QUATRE ET RELANCE | DEUX ET QUATRE | VAPEUR | . | ACIDE 1 | . | . | ."),
        set("ACIDE SOMBRE", 136, 0, "hangar", "TECHNO CASSÉ | CONTRETEMPS | DOUBLES | EUCLIDE/5 SUR 13 | ACIDE 3 | . | DUB | ."),
        set("RAVE", 142, 0, "hangar", "QUATRE TEMPS | DEUX ET QUATRE | DOUBLES | . | CONTRETEMPS | TRANSE | RAVE | ."),
        set("DUB TECHNO", 120, 0.1, "dub", "QUATRE TEMPS | RIM DUB | DUB | GOUTTES | DUB | . | DUB | TROIS NOTES"),
        set("DUB LENT", 72, 0.3, "dub", "SUR LE TROIS | RIM DUB | CROCHES | GOUTTES | DUB | . | REGGAE | PLUIE FINE"),
        set("BRUME", 88, 0, "dub", "PRESQUE RIEN | . | CINQ PAS | ONZE PAS | TENUE | AU HASARD | DUB | PLUIE FINE"),
        set("TRAP", 140, 0, "rue", "TRAP | TRAP ROULÉE | TRAP | . | LONGUE 808 | . | . | TROIS NOTES"),
        set("TRAP FOLLE", 146, 0, "rue", "TRAP | DEMI-TEMPS | TRAP FOLLE | RÉPONSE | LONGUE 808 | ALLER-RETOUR | . | ."),
        set("ÉLECTRO", 126, 0, "robot", "ÉLECTRO | ÉLECTRO | ÉLECTRO | CLOCHE À VACHE | FUNK | . | TROIS-TROIS-DEUX | ."),
        set("PUCES", 150, 0, "robot", "QUATRE TEMPS | DEUX ET QUATRE | CROCHES | . | LA FA DO SOL | LA FA DO SOL | . | ."),
        set("ROBOTS EN PANNE", 108, 0.1, "robot", "BREAK | AU HASARD | AU HASARD | CINQ PAS | SEPT PAS | TREMBLÉ | . | CINQ PAS"),
        set("BOOM BAP", 88, 0.5, "grenier", "BOOM BAP | FANTÔMES | BOOM BAP | . | PROMENADE | . | DUB À DEUX | ."),
        set("GRENIER", 76, 0.6, "grenier", "HIP-HOP LENT | DEUX ET QUATRE | CROCHES | BOIS EN DOUZE | HOUSE PROFONDE | MÉLODIES/BLUES | DEUX ACCORDS | ."),
        set("ROUTE DE NUIT", 100, 0, "nuit", "QUATRE TEMPS | DEUX ET QUATRE | CROCHES | . | LA FA DO SOL | MÉLODIES/LA FA DO SOL | LA FA DO SOL | ."),
        set("GÉNÉRIQUE", 84, 0, "nuit", "DEMI-TEMPS | DEMI-TEMPS | NOIRES | TOMS QUI TOMBENT | LA SOL FA MI | LA SOL FA MI | LA SOL FA MI | ."),
        set("PLAGE", 104, 0.2, "soleil", "TROIS-TROIS-DEUX | CONTRETEMPS | DOUBLES | CLAVE BOSSA | DUB | PÉDALE | REGGAE | ."),
        set("CARNAVAL", 98, 0.1, "soleil", "QUATRE TEMPS | TROIS-TROIS-DEUX | GALOP | CLAVE SON | FUNK | . | SKANK | SAUTS"),
        set("DRUM AND BASS", 174, 0, "rupture", "DRUM AND BASS | FANTÔMES | CROCHES | . | DRUM AND BASS | . | TENU | ."),
        set("JUNGLE", 164, 0.12, "rupture", "BREAK | BREAK | BREAK | ONZE PAS | DRUM AND BASS | . | . | RÉPONSE"),
        set("DUBSTEP", 140, 0.1, "rupture", "DUBSTEP | DEMI-TEMPS | GARAGE | GOUTTES | LONGUE 808 | . | TENU | ."),
        set("USINE", 150, 0, "usine", "MARTEAU | CONTRETEMPS | GALOP | SEPT PAS | ROULANTE | . | . | EUCLIDE/3 SUR 16"),
        set("CHAÎNE DE MONTAGE", 126, 0, "usine", "TECHNO CASSÉ | DÉCALÉE | SEPT PAS | EUCLIDE/5 SUR 9 | CROCHES | MÉLODIES/SIRÈNE | . | ."),
        set("POLYRYTHMES", 112, 0, "soleil", "EUCLIDE/3 SUR 8 | EUCLIDE/2 SUR 5 | EUCLIDE/7 SUR 12 | CLOCHE EN DOUZE | SEPT PAS | SUSPENDU | . | CINQ PAS"),
    ]
    static let families: [Shelf] = [Shelf(name: "ENSEMBLES", motifs: sets)] + shelves.map { n, p in Shelf(name: n, motifs: p.map { Motif(name: $0.name, parts: [$0]) }) }
    static var all: [Shelf] { families + [Shelf(name: "LES TIENS", motifs: mine)] }

    // MARK: les tiens — un fichier .tresse par motif, avec ses sons et son tempo

    static var folder: URL { Store.folder.appendingPathComponent("Motifs", isDirectory: true) }
    private(set) static var mine: [Motif] = []
    private static func file(_ n: String) -> URL { folder.appendingPathComponent(Recorder.clean(n) + ".tresse") }
    static func load() {
        let f = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        mine = f.filter { $0.pathExtension == "tresse" }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }.compactMap { u in
            guard let p = try? Project(data: Data(contentsOf: u)) else { return nil }           // illisible : laissé où il est
            return Motif(name: u.deletingPathExtension().lastPathComponent, parts: p.patterns[0].lanes.map { Part(lane: $0, ours: false) },
                         kit: (0..<trackCount).map { Preset(name: p.labels[$0], root: 48, sound: p.sounds[$0]) }, tempo: p.global[G.tempo], swing: p.global[G.swing])
        }
    }
    static func keep(_ name: String, _ p: Project, _ pattern: Int) throws {
        var one = p
        one.name = name; one.patterns = [Pattern](repeating: Pattern(), count: patternCount); one.patterns[0] = p.patterns[pattern]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try one.encoded().write(to: file(name), options: .atomic)
        load()
    }
    static func drop(_ name: String) throws { try FileManager.default.removeItem(at: file(name)); load() }
}
