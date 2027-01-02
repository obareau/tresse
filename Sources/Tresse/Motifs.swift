import Foundation

/// Ce que joue une piste. `drum` : les notes sont des écarts autour de 60, posés sur la note propre à la piste.
/// `ours` : écrit pour le catalogue, donc ses verrous ne partent que vers les moteurs qui les comprennent.
struct Part: Equatable {
    var name = "", lane = Lane(), drum = false, ours = true, spoken = false, sliced = false
    func fitted(engine: Int, root: Int) -> Lane {
        var l = lane
        for i in l.steps.indices where l.steps[i].on {
            if EngineInfo.drums.contains(engine) { l.steps[i].chord = -1; l.steps[i].spread = -1; l.steps[i].strum = -1 }
            if drum { l.steps[i].note = max(0, min(127, root + l.steps[i].note - 60)) }
            if sliced {                                                                 // des tranches : elles n'ont de sens que pour un WAV
                if engine != Waves.engine { l.steps[i].lock[P.harm] = -1; l.steps[i].lock[P.morph] = -1 }
            } else if spoken {                                                                 // des mots : seule VOIX les dit, les autres jouent les notes
                if engine != Speech.engine { l.steps[i].lock[P.harm] = -1; l.steps[i].lock[P.morph] = -1 }
            } else if ours {
                if ![6, 7, 14].contains(engine) { l.steps[i].lock[P.harm] = -1 }        // l'accord
                if engine != 23 { l.steps[i].lock[P.morph] = -1 }                        // le charleston ouvert
            }
        }
        return l
    }
}
/// Un motif prêt à jouer : une partie pour la piste choisie, avec le son de son style, ou les huit avec leurs sons et leur tempo.
struct Motif {
    var name: String, parts: [Part?], kit: [Preset]? = nil, tempo: Float = 120, swing: Float = 0
    /// Un motif à toi revient aussi avec ses arpégiateurs et sa gamme.
    var arps: [Arp]? = nil, scale: Scale? = nil
    /// Ce que MACRO y fait bouger, et la ligne qu'il suit.
    var macro: Macro? = nil, ride: Motion? = nil
    /// La tonique et le mode où ses accords se bâtissent ; si la gamme commune est en marche, c'est elle qui décide.
    var tone: (root: Int, mode: Int)? = nil
    var whole: Bool { parts.count > 1 }
}
struct Shelf { let name: String, motifs: [Motif] }

enum Motifs {
    /// Ce qui n'a pas pu être lu dans les textes ci-dessous ; vide, sinon les vérifications échouent.
    static var faults: [String] = []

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
    private static let forms = ["SEUL": 0, "TRI": 1, "SEPT": 2, "NEUF": 3, "SIX": 4, "SUS2": 5, "SUS4": 6, "QUINTE": 7, "OCT": 8, "QUARTES": 9, "GRAPPE": 10]
    /// Des notes, un mot par pas : « . » silence, « - » tient la précédente, « A2 » une note (A4 = 440 Hz).
    /// Après la note : ! forte, , douce, ~ liée, ? une fois sur deux, * répétée, :m7 l'accord.
    /// En capitales, c'est l'accord propre au pas, bâti dans la gamme : `A3:SEPT`, et `A3:SEPT^1` pour l'étaler autrement qu'au plus près.
    /// `A3:SEPT~40` égrène ce pas-là, 40 ms d'une note à l'autre ; `~0` le plaque.
    /// `LA2=mot` : le pas dit ce mot. `C4/5` : il joue la tranche 5, sur 16.
    static func notes(_ name: String, _ s: String) -> Part {
        let w = s.split(separator: " ").map(String.init)
        var l = Lane(), last: Int?, held = 1
        l.length = min(stepCount, max(1, w.count))
        if w.isEmpty || w.count > stepCount { faults.append(name) }
        for (i, x) in w.prefix(stepCount).enumerated() {
            if x == "." { last = nil; continue }
            if x == "-" { if let j = last { held += 1; l.steps[j].len = held * 8 - 2; if held > 32 { faults.append("\(name) : note de plus de deux mesures") } } else { faults.append("\(name) : tenue sans note") }; continue }
            let bits = x.split(separator: "/").map(String.init), x = bits[0]
            let said = x.split(separator: "=").map(String.init), sides = said[0].split(separator: ":").map(String.init)
            var c = Array(sides[0]), t = Step(on: true, note: 48, vel: 92)
            while let e = c.last, "!,~?*".contains(e) {
                switch e { case "!": t.vel = 118; case ",": t.vel = 66; case "~": t.slide = true; case "?": t.prob = 50; default: t.ratchet = 2 }
                c.removeLast()
            }
            let sharp = c.count == 3 && c[1] == "#"
            guard c.count == (sharp ? 3 : 2), let n = letters[c[0]], let o = c.last?.wholeNumberValue else { faults.append("\(name) : \(x)"); continue }
            t.note = 12 * (o + 1) + n + (sharp ? 1 : 0); t.len = 5
            if sides.count > 1 { let roll = sides[1].split(separator: "~").map(String.init), w = roll[0].split(separator: "^").map(String.init); if let k = forms[w[0]] { t.chord = k; t.spread = w.count > 1 ? min(4, max(0, Int(w[1]) ?? 4)) : 4; if roll.count > 1 { if let ms = Int(roll[1]), (0...80).contains(ms) { t.strum = Int((Double(ms) / 0.8).rounded()) } else { faults.append("\(name) : \(x)") } } } else if let k = chords[sides[1]] { t.lock[P.harm] = (Float(k) + 0.5) / 11 } else { faults.append("\(name) : \(x)") } }
            if said.count > 1 { if let w = Speech.find(said[1]) { t.lock[P.harm] = w.harm; t.lock[P.morph] = w.morph } else { faults.append("\(name) : \(x)") } }
            if bits.count > 1 { if let n = Int(bits[1]), (1...16).contains(n) { t.lock[P.morph] = (Float(n) - 0.5) / 16 } else { faults.append("\(name) : tranche \(bits[1])") } }
            l.steps[i] = t; last = i; held = 1
        }
        return Part(name: name, lane: l, spoken: s.contains("="), sliced: s.contains("/"))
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
        hits("DISCO LOURD", "X...X...X...X.x."),
        hits("AFRO", "X..x..x...x.X..."),
        hits("FOOTWORK", "X..X..X..X..X.X."),
        hits("PHONK", "X..x..X...x.X..."),
        hits("INDUSTRIEL", "X.xX..X.X.xX..X."),
        hits("DRILL", "X.....X...X..... ..X...X...X....."),
        hits("BOSSA", "X..xX..xX..xX..x"),
        hits("MOTORIK", "X...X.X.X...X.X."),
        hits("ROCK", "X.....x.X.x....."),
        hits("MARCHE LENTE", "X.......X......."),
        hits("CŒUR", "X.x............."),
        hits("CINQ TEMPS", "X...x...X.x.x......."),
        hits("FONDERIE", "X...X..xX...X.xx"),
        hits("PRESSE", "X.....X...X..... X.....X...X.X.2."),
        hits("CORPS À CORPS", "X...X...X...X..x X...X...X...XxX."),
        hits("UN COUP AU LOIN", "X............... ................ ..........o..... ................"),
        hits("COUPURES", "X..2......x.3... X.x.......4..?.."),
        hits("SAUT DE DISQUE", "X.xX.xX........."),
    ]
    private static let snares = [
        hits("DEUX ET QUATRE", "....X.......X..."), hits("FANTÔMES", "....X.o....oX.o."), hits("BREAK", "....X..o.o..X..o"), hits("DEMI-TEMPS", "........X......."),
        hits("TRAP ROULÉE", "........X....... ........X...2.34"), hits("TROIS-TROIS-DEUX", "...x..X....x..X."), hits("ÉLECTRO", "....X.......X.x."), hits("GARAGE", "....X..?....X?.o"),
        hits("DÉCALÉE", "....X.....X....."), hits("MARCHE", "x.oox.oox.ooxoxo"), hits("ROULEMENT", "x.o.x.o.xoxo2222"), hits("RIM DUB", "......x......x.."),
        hits("FIN DE PHRASE", "....X.......X... ....X.......X.XX"), hits("CONTRETEMPS", "..x...x...x...x."), hits("AU HASARD", "....X..?.?..X.??"),
        hits("DRILL", "........X.....X. ........X...X..."),
        hits("BALAIS", "o.ooX.ooo.ooX.oo"),
        hits("FOOTWORK", "....X.......X.22"),
        hits("AFRO", "......x..x....x."),
        hits("CLAP DOUBLE", "....X.......XX.."),
        hits("SAMBA", "x..xx.x.x..xx.x."),
        hits("UN SUR TROIS", "..x"),
        hits("EN FIN DE TOUR", "............X.XX"),
        hits("UN SEUL", "............X..."),
        hits("CINQ TEMPS", "........X.......X..."),
        hits("PRESSE", "....X..x....X.2."),
        hits("RIVETS", "..x...x...x.X2x."),
        hits("SOUPAPE", "..............X. ......X.......X."),
        hits("COUPURES", "....X...?.2..... ....X.4...?...3?"),
        hits("ACCROC", "....X......3.... ....X.X?.......2"),
        hits("AU FOND DU TUNNEL", "................ ........X......."),
    ]
    private static let hats = [
        hits("CONTRETEMPS", "..O...O...O...O."), hits("CROCHES", "x.o.x.o.x.o.x.o."), hits("DOUBLES", "XoxoXoxoXoxoXoxo"), hits("HOUSE", "o.Ooo.Ooo.Ooo.Oo"), hits("DISCO", "xoOoxoOoxoOoxoOo"),
        hits("NOIRES", "x...x...x...x..."), hits("BOOM BAP", "x.x.x.xox.x.x.O."), hits("TRAP", "x.x.x.x.x.2.x.3."), hits("TRAP FOLLE", "x.x.2.x.x.x.3.4. x.x.x.2.x.4.x.x."),
        hits("GARAGE", "..x...x...x..ox."), hits("ÉLECTRO", "x.xxx.xxx.xxx.xO"), hits("BREAK", "x.x.x.x.x.O.x.x."), hits("GALOP", "X.ooX.ooX.ooX.oo"), hits("VAPEUR", "XOooXOooXOooXOoo"),
        hits("DUB", "..o...o...o..?o."), hits("SEPT PAS", "x.x.xo."), hits("CINQ PAS", "x.ox."), hits("AU HASARD", "x?x?x?x?x?x?x?x?"),
        hits("DRILL", "x..x..x.x..x.3.."),
        hits("JAZZ", "X...x..xX...x..x"),
        hits("AFRO", "x.xox.xox.xox.xo"),
        hits("FOOTWORK", "..x...x...x.x.x."),
        hits("PHONK", "x.x.x.x.x.x.x222"),
        hits("OUVERT SUR QUATRE", "x.x.x.O.x.x.x.O."),
        hits("MITRAILLE", "2o2o2o2o2o2o2o2o"),
        hits("SOUFFLE", "O.......O......."),
        hits("NEUF PAS", "x.xo.x.o."),
        hits("CINQ TEMPS", "x.o.x.o.x.o.x.o.x.O."),
        hits("CHAÎNE DE MONTAGE", "X.xoX.xoX.xoX2xo"),
        hits("ÉTINCELLES", "..?..2.?....?.3."),
        hits("FRITURE", "?4?.2?.?3?..?2?4"),
        hits("MOUCHES", "x?.x?2.?x.?4.?x."),
        hits("COURANT D'AIR", "o............... ........o......."),
    ]
    private static let percs = [
        hits("CLAVE SON", "x..x..x...x.x..."), hits("CLAVE RUMBA", "x..x...x..x.x..."), hits("CLAVE BOSSA", "x..x..x...x..x.."), hits("CINQUILLO", "x.xx.xx.x.xx.xx."),
        hits("CLOCHE EN DOUZE", "x.x.xx.x.x.x"), hits("CONGAS", "o.x.o.XXo.x.o.XX", [0, 0, 0, 5, 5]), hits("BOIS EN DOUZE", "..x..x..x.2.", [0, 5, 12, 7]), hits("TOMS QUI TOMBENT", "..........xxxxXX", [12, 12, 7, 7, 0, 0]),
        hits("GOUTTES", "?..?.?..?..?..?.", [0, 7, 3, 12, 10]), hits("CLOCHE À VACHE", "x.xx.x.xx.x.x.x."), hits("SYNCOPE", "...x..x....x..x."), hits("RÉPONSE", "................ ..x..x.x..x.2.x.", [0, 5, 0, 7]),
        hits("UN SUR TROIS", "x.."), hits("CINQ PAS", "x..o.", [0, 7]), hits("SEPT PAS", "x..x.o.", [0, 5, 3]), hits("ONZE PAS", "x...x..x.o.", [0, 3, 7, 12]),
        hits("AGOGO", "x.x.x.xx.x.x.xx.", [0, 0, 5]),
        hits("TABLA", "X.ooX.oox.oXo.o.", [0, 7, 5, 0, 3]),
        hits("SHEKERE", "xoxxoxoxxoxo"),
        hits("CLOCHES PHONK", "x.x.x..x.x.x.xx.", [0, 3, 5, 0, 7]),
        hits("TOMS AFRO", "x..x..xx..x.x...", [0, 5, 0, 7]),
        hits("TÉLÉGRAPHE", "x.xx...x.x....x."),
        hits("TIC TAC", "x...o...x...o...", [0, 5]),
        hits("GAMELAN", "x.x.xxx.x.x.xxx.", [0, 3, 7, 12, 10]),
        hits("HUIT CONTRE CINQ", "x.xx."),
        hits("QUESTION", "x..x..x......... ................", [0, 7, 5]),
        hits("PLUIE DE CLICS", "?o?.?oo?.?o?o.??"),
        hits("ENCLUME", "....X.....x.X...", [0, 0, 7]),
        hits("CHAÎNE", "x..xx..x.xx.x..x", [0, 0, 5]),
        hits("BARILS", "X..x..x.X..x..22", [0, 5, 3, 0, 7]),
        hits("TUYAUX", "x.....x...x..... ..x.....x....x..", [0, 7, 3, 10]),
        hits("GOUTTES LENTES", "?......?.....?.. ...?......?.....", [0, 7, 12, 3]),
        hits("OSSEMENTS", "..x.....?..o?... ......x.....o.?.", [0, -5, 3]),
        hits("ERREURS", "4..?.3..?2...4.?", [0, 12, 7, 3]),
        hits("BITS", "x2.?x.3.?.x?.4.. x.?3.x.2?..x4.?.", [0, 12, 3, 7, -12]),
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
        notes("PHONK", "A1! - - . A1 - . . C2! - . D2 - . A1 ."),
        notes("DRILL", "A1! - - - - - . . A1 - E2~ - - - . . F1! - - - - - . . G1 - A1~ - - - G1~ -"),
        notes("AFRO", "A1! . . C2 . . E1 . . A1 . . G1! . E1 ."),
        notes("MOTORIK", x(8, "A1! A1,")),
        notes("ITALO", x(2, "A1! A2 A1 A2") + " " + x(1, "G1! G2 G1 G2") + " " + x(1, "E1! E2 G1 G2")),
        notes("REGGAE", ". . . . A1! - C2 . E1 - . . G1 . A1 ."),
        notes("BOSSA", "A1! - - E1 - . E1 - A1! - - E1 - . G1 -"),
        notes("SYNTHWAVE", x(8, "A1! A2,")),
        notes("FOOTWORK", "A1! - - - - - . . . . . . C2 - G1 -"),
        notes("INDUSTRIELLE", "A1! A1 . A1 . A1 A1! . A1 . A1 A1 . A#1! A1 ."),
        notes("PULSATION", "A1! - . . A1, - . . A1 - . . A1, - . ."),
        notes("CINQ TEMPS", "A1! - - . C2 - . . E1! - . G1 - . A1 - . . E1 ."),
        notes("FA SOL LA MI", ["F1", "G1", "A1", "E1"].map { "\($0)! . . \($0) . . \($0) ." }.joined(separator: " ")),
        notes("CORPS À CORPS", "A1! A1 A2, A1 A1! A1 A2, C2 A1! A1 A2, A1 G1! G1 G2, A1"),
        notes("COURROIE", x(3, "A1! . A1 A1,") + " C2! . G1 G1,"),
        notes("TURBINE", "A1! " + x(15, "-") + " F1! " + x(7, "-") + " E1! " + x(7, "-")),
        notes("FOREUSE", "A1! - . A1 - . A1! - . . E1! - . G1~ - ."),
        notes("ABYSSE", "A1! " + x(31, "-") + " F1! " + x(31, "-")),
        notes("FAILLE", "A1! " + x(23, "-") + " E1~ " + x(7, "-")),
        notes("COUPURES", "A1! . . A1* . . A2! . . G1? . A1* . C2? . ."),
    ]
    private static let arps = [
        notes("MONTÉE", x(4, "A3! C4 E4 A4")), notes("DESCENTE", x(4, "A4! E4 C4 A3")), notes("ALLER-RETOUR", x(2, "A3! C4 E4 A4 C5! A4 E4 C4")), notes("DEUX OCTAVES", x(2, "A3! C4 E4 A4 C5 E5 A5 E5")),
        notes("EN CROCHES", "A3! . C4 . E4 . A4 . C5! . A4 . E4 . C4 ."), notes("TROIS CONTRE QUATRE", "A3! C4 E4"), notes("MINEUR SEPT", x(4, "A3! C4 E4 G4")), notes("SUSPENDU", "A3! D4 E4 A4 D5"),
        notes("PÉDALE", "A3! E4 A3, F4 A3! G4 A3, E4 A3! D4 A3, E4 A3! C4 A3, B3"), notes("SÉQUENCE", "A2! A2, E3 A2 G3! A2, C4 A2 A2! A2, E3 A2 D4! A2, B3 A2"), notes("CASCADE", "E5! C5 A4 . C5! A4 E4 . A4! E4 C4 . E4! C4 A3 ."),
        notes("TRANSE", ". A4! A4, E5 . A4! C5, A4 . A4! A4, D5 . A4! C5, B4"), notes("TREMBLÉ", "A4!* . E4 . C4* . E4 . A4!* . G4 . E4* . C4 ."), notes("AU HASARD", "A3! C4? E4 G4? A4! C5? E4? A4 A3! E4? D4 C4? E5!? C5? B4 A4?"),
        notes("LA FA DO SOL", x(4, "A3! C4 E4 C4") + " " + x(4, "F3! A3 C4 A3") + " " + x(4, "G3! C4 E4 C4") + " " + x(4, "G3! B3 D4 B3")),
        notes("LA SOL FA MI", x(4, "A4! E4 C4 E4") + " " + x(4, "G4! D4 B3 D4") + " " + x(4, "F4! C4 A3 C4") + " " + x(4, "E4! B3 G3 B3")),
        notes("ITALO", x(2, "A3! E4 A4 E4") + " " + x(1, "G3! D4 G4 D4") + " " + x(1, "E3! B3 E4 B3")),
        notes("KORA", "A3! . E4 C4 . A4 G4 . E4! . D4 C4 . E4 A3 ."),
        notes("ÉTOILES", "A5! . . E5 . . C5 . . B4 . . E5! . . ."),
        notes("MINIMAL", "A3! . . A3 . . C4 . . A3 . . G3! . . ."),
        notes("HARPE", "A3! C4 E4 G4 B4 C5 E5 G5 A5! . . . . . . ."),
        notes("BALLET", "A4! C5, E5, C5, B4! D5, E5, D5, A4! C5, E5, C5, G4! B4, E5, B4,"),
        notes("SEPT PAS", "A3! C4 E4 A4 G4 E4 C4"),
        notes("CINQ TEMPS", x(5, "A3! C4 E4 C4")),
        notes("FA SOL LA MI", x(2, "F3! A3 C4 A3") + " " + x(2, "G3! B3 D4 B3") + " " + x(2, "A3! C4 E4 C4") + " " + x(2, "E3! G3 B3 G3")),
        notes("CIRCUIT OUVERT", "A3! . C5? A4* . E4? . A5! . . C4* . G4? E5 . ."),
        notes("CODE-BARRES", "A4!* A4 . A4? E5* . A4 . C5? A4* . . G4! G4? . A4*"),
        notes("PISTONS", x(2, "A2! A2, C3 A2 A2! E3 A2, D3")),
        notes("SPIRALE LENTE", "A3! - - - . . . . E4 - - - . . . . C4! - - - . . . . B3 - - - . . . ."),
    ]
    private static let tunes = [
        notes("APPEL", "A4! - . C5 - . E5! - . . . D5 . . G4 ."), notes("RÉPONSE", ". . . . . . . . E5! - D5 C5 - A4 - ."), notes("LANCINANT", "E5! . . D5 . . C5 . . E5! . . D5 . B4 ."), notes("BERCEUSE", "E4! - - - G4 - A4 - C5! - B4 - G4 - - ."),
        notes("SAUTS", "A3! . A4 . . E4 . D5 . . A4 . C5! . . ."), notes("GLISSADE", "A4! - C5~ - B4~ - G4~ - A4! - - - E4~ - - -"), notes("TROIS NOTES", "A4! . . . C5 . . . . . B4 . . . . ."), notes("PLUIE FINE", "A5? . . E5 . C5? . . D5 . . A4? . . G5? ."),
        notes("LENTE", "A4! - - - - - - - C5 - - - B4 - - - E5! - - - - - - - D5 - - - G4 - - -"), notes("SIRÈNE", "A4! - - - E5~ - - - A4~ - - - E5~ - - -"), notes("CINQ PAS", "A4! . E4 G4 ."), notes("SEPT PAS", "A4! . C5 . E5 D5 ."),
        notes("BLUES", "A4! . C5 D5 D#5~ D5 C5 . A4! . G4 A4 . . E4 ."), notes("MACHINE À ÉCRIRE", "A4! A4, . A4 . A4 A4, . C5! . A4 . G4 G4, . ."),
        notes("LA FA DO SOL", "E5! - - . C5 - A4 . . . C5 - E5 - . . F5! - - . C5 - A4 . . . C5 - F5 - . . E5! - - . G5 - E5 . . . D5 - C5 - . . D5! - - . B4 - G4 . . . B4 - D5 - . ."),
        notes("PHONK", "A4! . C5 A4 . . G4 A4! . . E5 . D5 C5 . ."),
        notes("DRILL", "E5! - . . C5 - . . A4 - . . B4 - . . C5! - . . A4 - . . E4 - - - . . . ."),
        notes("FLÛTE", "E5! - - - D5~ - C5~ - - - A4~ - - - . ."),
        notes("KALIMBA", "A4! . E5 . C5 . . G4 . A4 . . D5! . C5 ."),
        notes("HYMNE", "A4! - - . A4 . C5 - - . D5! - - - C5~ - E5! - - - - - - - D5 - - - B4 - - -"),
        notes("BALAFON", "A4! C5 . A4 G4 . A4 . E4! G4 . A4 . C5 A4 ."),
        notes("AU LOIN", "E5! - - - . . . . . . . . . . . . D5 - - - C5~ - - - . . . . . . . ."),
        notes("CUIVRES", "A4! . . A4 . . C5 . . . . . D5! - C5 ."),
        notes("JAZZ", "E5! - . C5 D5 . A4 . . C5 . G4 A4 - . ."),
        notes("CINQ TEMPS", "A4! - - . C5 - . . E5 - D5 - . . C5 - B4 - . ."),
        notes("FA SOL LA MI", "A4! - - . C5 . A4 . B4! - - . D5 . B4 . C5! - - . E5 . C5 . B4! - - . G4 . E4 ."),
        notes("SIRÈNE D'USINE", "A3! " + x(11, "-") + " . . . . E4! " + x(11, "-") + " . . . ."),
        notes("SCIE", "A3! . . A3 . C4! . . A3 . . G3 . A3! . ."),
        notes("GLAS", "A2! " + x(15, "-") + " . . . . . . . . . . . . . . . . F2 " + x(15, "-") + " " + x(16, ".")),
        notes("PIANO HANTÉ", ". . . . A4, - - - . . . . . . C5, - - - - . . . . . B4, - - - . . . ."),
        notes("SOUFFLES", "A2, " + x(23, "-") + " . . . . . . . ."),
        notes("MACHINERIE", "A1 " + x(31, "-")),
        notes("NÉON", "A3 - - - - - . . . . A3, - . . . ."),
        notes("PAQUETS PERDUS", "A4* . . E5? . . C5* . . . A4? G4 . . E5* ."),
        notes("SIGNAL", "A4, - - - . . . . . . A4, - . . . . E5, - - - - . . . . . . . . . . ."),
        notes("VERRE PILÉ", ". . E5? . . . A5? . . C5? . . . . . E5?*"),
    ]
    /// Comme `notes`, où « +n » tient la note, ou le silence, n pas de plus.
    static func suite(_ name: String, _ s: String) -> Part {
        notes(name, s.split(separator: " ").flatMap { y -> [String] in
            let c = y.split(separator: "+").map(String.init); return [c[0]] + [String](repeating: c[0] == "." ? "." : "-", count: c.count > 1 ? Int(c[1]) ?? 0 : 0)
        }.joined(separator: " "))
    }
    /// Des suites où chaque pas a son propre accord.
    private static let suites = [
        suite("LA PLUS CONNUE", "A3!:TRI+15 F3:TRI+15 C4!:TRI+15 G3:TRI+15"),
        suite("DOUCE ET TRISTE", "A3!:NEUF+15 F3:SEPT+15 C4:SEPT+15 G3:SIX+15"),
        suite("HOUSE DU SOIR", "A3!:SEPT+1 . A3:SEPT . . A3,:SEPT . D4!:NEUF+1 . D4:NEUF . . D4,:NEUF . F3!:SEPT+1 . F3:SEPT . . F3,:SEPT . E3!:SUS4+1 . E3:SEPT . . E3:SEPT ."),
        suite("NÉO-SOUL", "D4!:NEUF+6 . D4,:NEUF+2 . . . . . G3!:SEPT+6 . G3,:SIX+2 . . . . . C4!:SEPT+6 . C4,:NEUF+2 . . . . . A3!:NEUF+9 . . E3:SEPT+2 ."),
        suite("TENSION DÉTENTE", "E3!:SUS4+15 E3:SEPT+15 A3!:SUS2+15 A3:TRI+15"),
        suite("DEUX CINQ UN", "D4!:NEUF+7 G3:SEPT+7 C4!:SEPT+7 F3:SEPT+7 B3!:SEPT+7 E3:SEPT+7 A3!:NEUF+15"),
        suite("PROCESSION", "A3!:QUARTES+15 G3:QUARTES+15 F3!:QUARTES+15 E3:GRAPPE+15"),
        suite("ORAGE", "A2!:QUINTE+5 A2:QUINTE+1 A2!:QUINTE+7 C3!:QUINTE+5 C3:QUINTE+1 B2!:GRAPPE+7"),
        suite("GOSPEL", "C4!:TRI+7 F3:SIX+7 C4!:TRI+7 A3:SEPT+7 D4!:SEPT+7 F3:SEPT+7 G3!:SUS4+7 G3:SEPT+7"),
        suite("VILLE ROSE", "F3!:SEPT+11 . . F3,:SEPT . G3!:TRI+11 . . G3,:TRI . E3!:SEPT+11 . . E3,:SEPT . A3!:SEPT+11 . . A3,:NEUF ."),
        suite("CONTRETEMPS", ". . A3!:TRI . . . A3:TRI . . . A3!:TRI . . . A3:SEPT . . . F3!:TRI . . . F3:TRI . . . G3!:SUS4 . . . G3:TRI ."),
        suite("TRANSE", ". A3:TRI A3!:TRI . . A3:TRI A3!:TRI . . F3:TRI F3!:TRI . . F3:SUS2 F3!:TRI . . C4:TRI C4!:TRI . . C4:TRI C4!:TRI . . G3:SUS4 G3!:SUS4 . . G3:TRI G3!:TRI ."),
        suite("DISQUE QUI SAUTE", "A3!:NEUF+2 . A3*:GRAPPE . . F3:SEPT . F3*:SEPT . E3!:OCT . . E3:SEPT+1"),
        suite("HYMNE", "A3!:OCT+15 F3!:QUINTE+15 C4!:TRI+15 G3!:SUS4+7 G3:TRI+7"),
        suite("SUSPENDUE", "A3!:SUS2+15 F3:SUS2+15 D4!:SUS4+15 E3:SUS4+15"),
        // l'égrené change d'un accord à l'autre
        suite("FEU DE CAMP", "A3!:TRI~45+3 . . A3,:TRI~10+1 . . A3:TRI~20+3 . . F3!:SEPT~45+3 . . F3,:SEPT~10+1 . . F3:SEPT~20+3 . . C4!:TRI~45+3 . . C4,:TRI~10+1 . . C4:TRI~20+3 . . G3!:SUS4~45+3 . . G3,:SUS4~10+1 . . G3:TRI~70+3 . ."),
        suite("PLAQUÉ PUIS ROULÉ", "A3!:NEUF~0+7 A3,:NEUF~80+7 F3!:SEPT~0+7 F3,:SEPT~80+7 D4!:NEUF~0+7 D4,:NEUF~80+7 E3!:SUS4~0+7 E3,:SEPT~80+7"),
        suite("BOSSA", "D4!:NEUF~0+2 . . D4,:NEUF~0+1 . D4:NEUF~35+2 . . D4,:SEPT~0+1 . G3!:SEPT~0+2 . . G3,:SEPT~0+1 . G3:SIX~35+2 . . G3,:SEPT~0+1 . C4!:SEPT~0+2 . . C4,:SEPT~0+1 . C4:NEUF~35+2 . . C4,:SEPT~0+1 . A3!:NEUF~0+2 . . A3,:SEPT~0+1 . A3:SEPT~35+2 . . A3,:SEPT~0+1 ."),
        suite("SLOW DU SAMEDI", "C4!:TRI~0+3 C4,:TRI~0+3 C4,:TRI~0+3 C4:SIX~75+3 A3!:TRI~0+3 A3,:TRI~0+3 A3,:TRI~0+3 A3:SEPT~75+3 F3!:TRI~0+3 F3,:TRI~0+3 F3,:TRI~0+3 F3:SIX~75+3 G3!:SUS4~0+3 G3,:SUS4~0+3 G3,:TRI~0+3 G3:SEPT~75+3"),
        suite("ÇA S'OUVRE", "A3!:NEUF~0+15 F3!:NEUF~25+15 C4!:NEUF~50+15 G3!:SIX~80+15"),
        suite("BOÎTE À MUSIQUE", "A4!:TRI~70+7 E4,:TRI~40+7 F4!:TRI~70+7 C4,:TRI~40+7 D4!:TRI~70+7 A3,:TRI~40+7 E4!:SUS4~70+7 E4,:TRI~80+7"),
        suite("DERNIÈRE LUEUR", "F3!:NEUF+15 E3:SEPT+15 D4!:NEUF+15 A3:SUS2+15"),
    ]
    private static let harmony = [
        notes("CONTRETEMPS", x(4, ". . A3:m7 .")), notes("DUB", ". . . A3!:m9 . . . . . . . . . . . ."), notes("DUB À DEUX", ". . A3!:m9 . . . . . . A3,:m9 . . . . . ."), notes("HOUSE", "A3!:m7 . . A3:m7 . . A3:m7 . . . G3!:sus4 . . G3:sus4 . ."),
        notes("RAVE", "A3!:m . . A3:m . . A3:m . . . C4!:m . . D4:m . ."), notes("TENU", "A3!:m9 " + x(15, "-")), notes("DEUX ACCORDS", "A3!:m9 " + x(15, "-") + " F3!:M7 " + x(15, "-")), notes("TROIS-TROIS-DEUX", "A3!:m . . A3:m . . A3:m . A3!:m . . A3:m . . A3:m ."),
        notes("REGGAE", ". . . . A3!:m . . . . . . . A3!:m . . ."), notes("SKANK", x(4, ". . A3!:m A3,:m")), notes("PIANO HOUSE", "A3!:m7 . . A3:m7 . . F3!:M7 . . F3:M7 . . G3!:M . G3:M ."), notes("POULS", x(4, "A3!:m7 . A3,:m7 .")),
        notes("LA FA DO SOL", ["A3!:m", "F3!:M", "C4!:M", "G3!:M"].map { $0 + " " + x(13, "-") + " . ." }.joined(separator: " ")),
        notes("LA SOL FA MI", ["A3!:m7", "G3!:M", "F3!:M7", "E3!:m7"].map { ". . " + $0 + " - . . . . . . " + $0.replacingOccurrences(of: "!", with: ",") + " - . . . ." }.joined(separator: " ")),
        notes("AFRO", "A3!:m9 . . . . . A3:m9 . . . G3!:sus4 . . . . ."),
        notes("BOSSA", "A3!:m9 - . A3:m9 - . . A3:m9 - . D3!:69 - . D3:69 - ."),
        notes("JAZZ", "D3!:m9 - - . . . D3,:m9 . G3!:69 - - . . . . . C4!:M9 - - . . . C4,:M9 . A3!:m11 - - . . . . ."),
        notes("TRANSE", x(4, ". A3:m A3!:m .")),
        notes("GARAGE", ". . A3!:m9 . . A3:m9 . . . . G3!:69 . . G3:69 . ."),
        notes("NOIRES", x(4, "A3!:m7 - . .")),
        notes("SOUPIRS", ". . . . . . . . . . . . A3!:m9 - . ."),
        notes("SYNTHWAVE", "A3!:m - - - - - - - - - - - - - - . F3!:M - - - - - - . G3!:M - - - - - - ."),
        notes("CINQ TEMPS", "A3!:m7 - - . . . . . A3:m7 - . . D3!:69 - - . . . . ."),
        notes("FA SOL LA MI", ["F3!:M7", "G3!:69", "A3!:m7", "E3!:m7"].map { "\($0) - - - - . . ." }.joined(separator: " ")),
        notes("USINE", "A3!:5 . . . . . A3:5 . . . G3!:5 . . . C4:5 ."),
        notes("CATACOMBES", "A3!:m9 " + x(31, "-") + " F3!:M7 " + x(31, "-")),
        notes("NUIT POLAIRE", "A3!:sus4 " + x(31, "-") + " E3!:m7 " + x(31, "-")),
        notes("ACCORD BRISÉ", "A3!:m9 - - - - - . . F3!:M7 - - . E3*:m7 . . ."),
        notes("BANDE FROISSÉE", "A3!:m9 " + x(13, "-") + " . . F3!:M9 " + x(9, "-") + " . . G3:69 - - -"),
    ]
    /// Des paroles : VOIX les dit, un autre oscillateur n'en garde que les notes.
    private static let spoken = [
        notes("COMPTE", "A2!=one . . . A2!=two . . . A2!=three . . . A2!=four . . ."),
        notes("COMPTE À REBOURS", "A2!=ten . . . A2!=nine . . . A2!=eight . . . A2!=seven . . . A2!=six . . . A2!=five . . . A2!=four . . . A2!=three . . . A2!=two . . . A2!=one . . . A2!=zero . . . . . . . . . . . . . . . . . . . . . . ."),
        notes("UN DEUX", "A2!=one . A2!=two . A2!=one . A2!=two . A2!=one . A2!=two . C3!=three . E3!=four ."),
        notes("VALSE", "A2!=one . . . A2!=two . . . A2!=three . . ."),
        notes("CINQ TEMPS", "A2!=one . . . A2!=two . . . A2!=three . . . A2!=four . . . A2!=five . . ."),
        notes("TÉLÉPHONE", "A2!=zero . C3!=six . E2!=one . G2!=two . C3!=eight . A2!=zero . D3!=four . E3!=seven . . . . . . . . . . . . . . . . ."),
        notes("ALPHABET", "A2!=a . A2!=b . A2!=c . A2!=d . A2!=e . A2!=f . A2!=g . A2!=h . A2!=i . A2!=j . A2!=k . A2!=l . A2!=m . A2!=n . A2!=o . A2!=p . A2!=q . A2!=r . A2!=s . A2!=t . A2!=u . A2!=v . A2!=w . A2!=x . A2!=y . A2!=z . . . . . . . . . . . . ."),
        notes("A B C", "A2!=a . C3!=b . E3!=c . A2!=a . C3!=b . D3!=c . . . . ."),
        notes("V C A", "A2!=v . . C3!=c . . E3!=a . . . . . . . . ."),
        notes("MÉLODIE DE LETTRES", "A2!=a . C3!=e . E3!=g . D3!=d . C3!=c . E2!=e . G2!=g . B2!=b ."),
        notes("RADIO", "A2!=alpha . . . . . . . A2!=bravo . . . . . . . A2!=charlie . . . . . . . A2!=delta . . . . . . ."),
        notes("TANGO", "A2!=tango . . . A2!=tango . . . E3!=echo . . . C3!=tango . . ."),
        notes("WHISKEY", "A2!=whiskey . . . . . . . C3!=tango . . . . . . . A2!=foxtrot . . . . . . . . . . . . . . ."),
        notes("COULEURS", "A2!=red . . . A2!=orange . . . A2!=yellow . . . A2!=green . . . A2!=blue . . . A2!=indigo . . . A2!=violet . . . . . . ."),
        notes("FEUX", "A2!=red . . . A2!=red . . . C3!=green . . . . . . ."),
        notes("MACHINE", "A2!=machine . . . . . . . A2!=control . . . . . . ."),
        notes("ÉLECTRONIQUE", "A2!=electronic . . . . . . . C3!=digital . . . . . . ."),
        notes("SYNTHÉTISEUR", "A2!=synthesizer . . . . . . . . . . . . . . . G2!=sequencer . . . . . . . . . . . . . . . A2!=oscillator . . . . . . . . . . . . . . . E2!=generator . . . . . . . . . . . . . . ."),
        notes("MODULAIRE", "A2!=modular . . . . . . . C3!=filter . . . . . . . A2!=patch . . . . . . . G2!=voltage . . . . . . ."),
        notes("FRÉQUENCE", "A2!=frequency . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . ."),
        notes("BÉGAIEMENT", "A2!=patch . A2=patch A2=patch . . A2!=clock . A2*=patch . . A2=patch C3!=knob . . ."),
        notes("TIC TAC", "A2!=clock . . . . . . . E2!=clock . . . . . . ."),
        notes("AU HASARD", "A2?=x C3?=q A2?=z E3?=k G2?=j A2?=b D3?=t C3?=p A2?=w E2?=h G2?=r C3?=d A2?=f E3?=m D3?=s C3?=v"),
        notes("SIRÈNE PARLÉE", "A2!=echo . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . ."),
        notes("VOYELLES", "A2!=A . A2=E . A2=I . A2=O . A2!=U . A2=O . A2=I . A2=E ."),
        notes("YAOURT", "A2!=A . C3=E A2=O . E3!=I . D3=A C3!=O . A2=U . G2=E . A2=A ."),
        notes("SCAT", "A3!=A A3=U . C4=A . D4=I . E4!=A . D4=U C4=A . A3=O G3=U . ."),
        notes("CHŒUR", "A3!=A - - - - - - - - - - - - - - - G3=O - - - - - - - - - - - - - - - F3=U - - - - - - - - - - - - - - - E3=A - - - - - - - - - - - - - - -"),
        notes("MANTRA", "A2!=O - - - - - - - A2=U - - - - - - -"),
        notes("APPEL", "E3!=E - - . C3=O - . . A2=A - - - - - . ."),
        notes("HOQUET", "A3!=A . . C4=O . . A3=A . . E4!=I . . D4=O . C4=A ."),
        notes("CONTREMAÎTRE", "A2!=machine . . . . . . . A2=operator . . . . . . ."),
        notes("MATRICULE", "A2!=zero . A2=seven . A2!=three . . . A2!=x . A2=four . . . . ."),
        notes("INCANTATION", "A2!=O " + x(15, "-") + " C3=U " + x(7, "-") + " B2=A " + x(7, "-")),
        notes("SPECTRES", ". . . . A3,=A " + x(11, "-") + " . . . . E3,=O " + x(11, "-")),
        notes("MESSAGE CORROMPU", "A2!=alpha . . . A2*=echo . . A2?=zulu . . A2*=delta . . A2?=x . ."),
        notes("VOYELLES HACHÉES", "A2! - - . A2* . C3 - - . . A2? G2* . . ."),
    ]
    private static let evens = [(2, 5), (3, 7), (3, 8), (5, 8), (4, 9), (5, 9), (3, 10), (4, 11), (5, 12), (7, 12), (5, 13), (3, 16), (5, 16), (7, 16), (9, 16), (11, 16)].map { even($0, $1) }

    /// Le son qui va au style de chaque partie ; le premier cité sert à celles qui ne sont pas nommées.
    private static let voices: [String: String] = [
        "KICKS": "CLUB: QUATRE TEMPS, ROULANT; 909: QUATRE ET RELANCE, DEUX TEMPS; HANGAR: TECHNO CASSÉ; ROND: BOOM BAP; POUSSIÈRE: HIP-HOP LENT; LONG 808: TRAP, DRILL; PROFOND: DEMI-TEMPS, MARCHE LENTE; SEC: ÉLECTRO, BREAK, DRUM AND BASS; BÉTON: DUBSTEP; CHAUD: TROIS-TROIS-DEUX, DISCO LOURD; SOURD: SUR LE TROIS, PRESQUE RIEN, CŒUR; GABBER: MARTEAU; CUIR: VALSE, AFRO, CINQ TEMPS; BOUM: FOOTWORK; DISTO LONGUE: PHONK, INDUSTRIEL; BOIS CREUX: BOSSA; POP: MOTORIK, ROCK; PILON: FONDERIE; PRESSE: PRESSE; MARTEAU-PIQUEUR: CORPS À CORPS; SOUTERRAIN: UN COUP AU LOIN; COUP NUMÉRIQUE: COUPURES, SAUT DE DISQUE",
        "CAISSES": "CLAP: DEUX ET QUATRE, CONTRETEMPS, CLAP DOUBLE; GRENIER: FANTÔMES; CLAIRE: BREAK, FIN DE PHRASE; GRASSE: DEMI-TEMPS, ROCK; 808: TRAP ROULÉE, DRILL; RIM: TROIS-TROIS-DEUX, RIM DUB, AFRO, UN SUR TROIS; SÈCHE: ÉLECTRO, ROULEMENT; CLAP SEC: GARAGE, FOOTWORK; CASSÉE: DÉCALÉE; PEAU SEULE: MARCHE; PAPIER: AU HASARD, BALAIS; BÂTONS: SAMBA; HALL: EN FIN DE TOUR, UN SEUL; FEUTRÉE: CINQ TEMPS; PLAQUE: PRESSE; RIVET: RIVETS; JET DE VAPEUR: SOUPAPE; BÉGAYÉE: COUPURES; DISQUE SAUTÉ: ACCROC; HALL: AU FOND DU TUNNEL",
        "HATS": "FERMÉ: CONTRETEMPS, CROCHES, HOUSE, OUVERT SUR QUATRE; FIN: DOUBLES, DUB, CINQ PAS; SOIE: DISCO; RIDE: NOIRES, JAZZ, CINQ TEMPS; VINYLE: BOOM BAP; 808 FERMÉ: TRAP, TRAP FOLLE, DRILL, PHONK; BRUIT COURT: GARAGE, BREAK; MÉTAL: ÉLECTRO, SEPT PAS; SHAKER: GALOP, AFRO; ACIDE: VAPEUR, MITRAILLE; SABLE: AU HASARD, NEUF PAS; BOÎTE: FOOTWORK; CYMBALE: SOUFFLE; LIME: CHAÎNE DE MONTAGE; ÉTINCELLE: ÉTINCELLES; FRITURE: FRITURE; MOUCHE: MOUCHES; COURANT D'AIR: COURANT D'AIR",
        "PERCUS": "WOODBLOCK: CLAVE SON, CLAVE RUMBA, CLAVE BOSSA, BOIS EN DOUZE, CINQUILLO; AGOGO: CLOCHE EN DOUZE, AGOGO; CONGA: CONGAS, SYNCOPE; TOM GRAVE: TOMS QUI TOMBENT; GOUTTE: GOUTTES, UN SUR TROIS; CLOCHE À VACHE: CLOCHE À VACHE, CLOCHES PHONK; BONGO: RÉPONSE, QUESTION; TÔLE: CINQ PAS, HUIT CONTRE CINQ; VERRE: SEPT PAS; BOUTEILLE: ONZE PAS; TABLA: TABLA; LATINE: SHEKERE; DJEMBÉ: TOMS AFRO; CLIC: TÉLÉGRAPHE, TIC TAC, PLUIE DE CLICS; KETTLE: GAMELAN; ENCLUME: ENCLUME; CHAÎNE: CHAÎNE; BARIL: BARILS; TUYAU FRAPPÉ: TUYAUX; GOUTTE DE CAVE: GOUTTES LENTES; OS: OSSEMENTS; ERREUR: ERREURS; BIT CASSÉ: BITS",
        "BASSES": "RONDE: HOUSE PROFONDE, CONTRETEMPS, CROCHES, LA FA DO SOL; FUNK: OCTAVES, FUNK; FM SÈCHE: ROULANTE, PULSATION; SUB: TENUE, DUB, REGGAE; ACIDE: ACIDE 1, SEPT PAS; ACIDE CARRÉE: ACIDE 2; CAOUTCHOUC: ACIDE 3; FRANCHE: GARAGE; FM GRONDANTE: TECHNO; 808 CHANTANTE: LONGUE 808, DRILL, PHONK, FOOTWORK; REESE: DRUM AND BASS; CONTREBASSE: PROMENADE, BOSSA; SYNTHÉ DX: LA SOL FA MI, SYNTHWAVE; ÉLECTRIQUE: AFRO, CINQ TEMPS; MOOGUE: MOTORIK, FA SOL LA MI; TB FM: ITALO; RÂPE: INDUSTRIELLE; PISTON: CORPS À CORPS; COURROIE: COURROIE; TURBINE: TURBINE; FOREUSE: FOREUSE; ABYSSE: ABYSSE; PLAQUE TECTONIQUE: FAILLE; BASSE CASSÉE: COUPURES",
        "ARPÈGES": "SÉQUENCE: MONTÉE, SÉQUENCE, MINEUR SEPT; PINCÉ: DESCENTE, ALLER-RETOUR, DEUX OCTAVES; CARRÉ DOUX: EN CROCHES, PÉDALE; LASER: TROIS CONTRE QUATRE, SEPT PAS; ANALOGUE 6: SUSPENDU, LA SOL FA MI; CRISTAL: CASCADE, ÉTOILES; TRANSE: TRANSE; 8 BITS: TREMBLÉ, LA FA DO SOL; FM PURE: AU HASARD; ANALOGUE 4: ITALO, FA SOL LA MI; LUTH: KORA; REBOND: MINIMAL; HARPE: HARPE; BOÎTE À MUSIQUE: BALLET; MARIMBA: CINQ TEMPS; CIRCUIT OUVERT: CIRCUIT OUVERT; CODE-BARRES: CODE-BARRES; PISTON: PISTONS; CLOCHE FÊLÉE: SPIRALE LENTE",
        "MÉLODIES": "CARRÉ DOUX: APPEL, RÉPONSE, SAUTS; CS 80: LANCINANT, LENTE, LA FA DO SOL, HYMNE; BOÎTE À MUSIQUE: BERCEUSE; SCIE: GLISSADE; GLOCKEN: TROIS NOTES, DRILL; CRISTAL: PLUIE FINE, AU LOIN; THÉRÉMINE: SIRÈNE; MARIMBA: CINQ PAS, BALAFON; KOTO: SEPT PAS; VIBRAPHONE: BLUES, JAZZ, CINQ TEMPS; 8 BITS: MACHINE À ÉCRIRE; AGOGO: PHONK; FLÛTE: FLÛTE; KALIMBA: KALIMBA; CUIVRE: CUIVRES; CHROME: FA SOL LA MI; SIRÈNE D'USINE: SIRÈNE D'USINE; SCIE CIRCULAIRE: SCIE; CLOCHE NOYÉE: GLAS; PIANO HANTÉ: PIANO HANTÉ; SOUFFLE PROFOND: SOUFFLES; MACHINERIE: MACHINERIE; NÉON MOURANT: NÉON; DONNÉES PERDUES: PAQUETS PERDUS; SIGNAL PERDU: SIGNAL; VERRE BRISÉ: VERRE PILÉ",
        "VOIX": "SPEAKER: COMPTE, VALSE, SYNTHÉTISEUR, CINQ TEMPS; HAUT-PARLEUR: COMPTE À REBOURS, FEUX; SPEAKERINE: UN DEUX, COULEURS, A B C; TÉLÉPHONE: TÉLÉPHONE; SOURIS: ALPHABET, MÉLODIE DE LETTRES; PRESSÉ: V C A, AU HASARD, MODULAIRE, BÉGAIEMENT; BAVARD: RADIO; DUB PARLÉ: TANGO, SIRÈNE PARLÉE; TALKIE-WALKIE: WHISKEY; OGRE: MACHINE; ORDINATEUR: ÉLECTRONIQUE, TIC TAC; RADIO LOINTAINE: FRÉQUENCE; VOYELLES: VOYELLES; SAM: YAOURT; SCAT: SCAT; TÉNOR: CHŒUR, APPEL; MOINES: MANTRA; HOQUET: HOQUET; CONTREMAÎTRE: CONTREMAÎTRE, MATRICULE; INCANTATION: INCANTATION; SPECTRES: SPECTRES; MESSAGE CORROMPU: MESSAGE CORROMPU; VOYELLES HACHÉES: VOYELLES HACHÉES",
        "SUITES": "VANGELIS: LA PLUS CONNUE, HYMNE; DOUCEUR: DOUCE ET TRISTE; PIANO DX: HOUSE DU SOIR, GOSPEL; RHODES: NÉO-SOUL, DEUX CINQ UN, VILLE ROSE; CORDES 2: TENSION DÉTENTE; ESSAIM LENT: PROCESSION, SUSPENDUE; ANALOGUE 6: ORAGE, TRANSE; ORGUE: CONTRETEMPS; PIANO ÉLEC: DISQUE QUI SAUTE, SLOW DU SAMEDI; GLACE: DERNIÈRE LUEUR; GUITARE: FEU DE CAMP; GUITARE SÈCHE: BOSSA; HARPE: PLAQUÉ PUIS ROULÉ; CORDES 3: ÇA S'OUVRE; BOÎTE À MUSIQUE: BOÎTE À MUSIQUE",
        "ACCORDS": "HOUSE: CONTRETEMPS, HOUSE, PIANO HOUSE; DUB MINEUR: DUB; DUB NEUF: DUB À DEUX; STAB RAVE: RAVE, TROIS-TROIS-DEUX; CORDES LONGUES: TENU, DEUX ACCORDS, LA FA DO SOL, SYNTHWAVE; SKA: REGGAE, SKANK; DEEP: POULS, AFRO; SOLINA: LA SOL FA MI; JAZZ: BOSSA, JAZZ, CINQ TEMPS; CORDES COURTES: TRANSE, NOIRES; GARAGE: GARAGE; DUB PROFOND: SOUPIRS; MAJ7 DOUX: FA SOL LA MI; STAB D'USINE: USINE; CATACOMBES: CATACOMBES; CRYPTE: NUIT POLAIRE; ACCORD BRISÉ: ACCORD BRISÉ; BANDE FROISSÉE: BANDE FROISSÉE",
    ]
    /// Où chercher un son cité sans sa famille, selon la piste ou l'étagère.
    private static let cupboards: [[String]] = [["KICKS"], ["CAISSES"], ["HATS"], ["PERCUS"], ["BASSES"], ["LEADS", "CLOCHES", "PERCUS"], ["ACCORDS", "NAPPES"], ["VOIX", "TEXTURES", "CLOCHES", "LEADS", "NAPPES"]]
    private static func sound(_ n: String, _ places: [String]) -> Preset? {
        for f in places + Presets.families.map(\.name) { if let p = Presets.families.first(where: { $0.name == f })?.presets.first(where: { $0.name == n }) { return p } }
        faults.append("son \(n)")
        return nil
    }
    private static func voice(_ family: String, _ part: String) -> Preset? {
        guard let all = voices[family], let k = ["KICKS", "CAISSES", "HATS", "PERCUS", "BASSES", "ARPÈGES", "ACCORDS", "MÉLODIES", "VOIX", "SUITES"].firstIndex(of: family) else { return nil }
        for x in all.split(separator: ";") {
            let w = x.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
            if w[1].split(separator: ",").contains(where: { $0.trimmingCharacters(in: .whitespaces) == part }) { return sound(w[0], cupboards[k == 7 ? 5 : min(7, k)]) }
        }
        faults.append("\(family)/\(part) : pas de son")
        return nil
    }

    private static let shelves: [(String, [Part])] = [("KICKS", kicks), ("CAISSES", snares), ("HATS", hats), ("PERCUS", percs), ("BASSES", basses), ("ARPÈGES", arps), ("MÉLODIES", tunes), ("ACCORDS", harmony), ("SUITES", suites), ("VOIX", spoken), ("EUCLIDE", evens)]

    // MARK: les ensembles

    private static let balance: [(Float, Float)] = [(0.56, 0), (0.46, 0), (0.42, 0.15), (0.4, -0.25), (0.5, 0), (0.43, 0.22), (0.43, -0.12), (0.4, 0.1)]
    /// Les huit sons d'un ensemble. La grosse caisse et les percussions sont accordées sur la, do ou mi, comme les notes.
    private static func kit(_ s: String, _ loud: Float) -> [Preset] {
        let w = s.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        let k = w.enumerated().compactMap { t, n in t < trackCount ? sound(n, cupboards[t]) : nil }
        if k.count != trackCount { faults.append("kit de \(k.count) sons : \(s)") }
        return zip(k.indices, zip(k, balance)).map { t, x in
            var p = x.0
            p.sound[P.level] = x.1.0 * loud; p.sound[P.pan] = x.1.1
            if t == 0 || t == 3 { p.root = [0, 1, -1, 2, -2].map { p.root + $0 }.first { [9, 0, 4].contains(($0 + 12) % 12) } ?? p.root }
            return p
        }
    }
    /// Huit parties : « KICKS/QUATRE TEMPS », ou « . » pour une piste qui se tait. Sans famille, c'est celle qui va d'habitude à la piste.
    static func set(_ name: String, _ tempo: Float, _ swing: Float, _ k: String, _ s: String, _ loud: Float = 1) -> Motif {
        let w = s.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        if w.count != trackCount { faults.append("ensemble \(name)") }
        let parts = w.enumerated().map { t, x -> Part? in
            if x == "." { return nil }
            let p = x.split(separator: "/").map(String.init), f = p.count == 2 ? p[0] : ["KICKS", "CAISSES", "HATS", "PERCUS", "BASSES", "ARPÈGES", "ACCORDS", "MÉLODIES"][t]
            let r = shelves.first { $0.0 == f }?.1.first { $0.name == p.last }
            if r == nil { faults.append("\(name) : \(x)") }
            return r
        }
        return Motif(name: name, parts: parts, kit: kit(k, loud), tempo: tempo, swing: swing)
    }
    private static let sets: [Motif] = [
        set("HOUSE", 122, 0.2, "CLUB | CLAP | FERMÉ | CONGA | RONDE | SÉQUENCE | HOUSE | VOYELLES",
            "QUATRE TEMPS | DEUX ET QUATRE | HOUSE | CONGAS | HOUSE PROFONDE | . | HOUSE | VOIX/VOYELLES"),
        set("HOUSE AU PIANO", 124, 0.15, "909 | CLAP LARGE | OUVERT | CLOCHE À VACHE | FRANCHE | PINCÉ | RETRO | AAH",
            "ROULANT | DEUX ET QUATRE | DISCO | CLOCHE À VACHE | CONTRETEMPS | . | CONTRETEMPS | RÉPONSE"),
        set("DEEP HOUSE", 120, 0.25, "CHAUD | CLAP SEC | SOIE | BONGO | SOUS-MARIN | FM PURE | DEEP | OOH",
            "QUATRE TEMPS | DEUX ET QUATRE | CONTRETEMPS | SYNCOPE | HOUSE PROFONDE | . | AFRO | AU LOIN"),
        set("DISCO", 118, 0.05, "POP | DISCO | SOIE | CONGA | FUNK | CARRÉ DOUX | CORDES COURTES | CUIVRE",
            "DISCO LOURD | DEUX ET QUATRE | DISCO | CONGAS | OCTAVES | EN CROCHES | POULS | CUIVRES"),
        set("ITALO", 122, 0, "909 | CLAP LARGE | FERMÉ | TOM FM | TB FM | ANALOGUE 4 | CORDES LONGUES | CS 80",
            "QUATRE TEMPS | DEUX ET QUATRE | CONTRETEMPS | TOMS QUI TOMBENT | ITALO | ITALO | . | ."),
        set("GARAGE", 132, 0.45, "SEC | CLAP SEC | BRUIT COURT | CLIC | FRANCHE | REBOND | GARAGE | HOQUET",
            "DEUX TEMPS | GARAGE | GARAGE | SYNCOPE | GARAGE | . | GARAGE | RÉPONSE"),
        set("GARAGE DE NUIT", 134, 0.5, "SOURD | RIM | FIN | BOUTEILLE | SUB | CRISTAL | GELÉS | AAH",
            "DEUX TEMPS | GARAGE | CROCHES | RÉPONSE | TENUE | ÉTOILES | DUB À DEUX | AU LOIN"),
        set("TECHNO", 134, 0, "HANGAR | 909 | SOMBRE | TÔLE | FM GRONDANTE | LASER | STAB SOMBRE | TALKIE-WALKIE",
            "QUATRE TEMPS | . | CONTRETEMPS | SEPT PAS | TECHNO | TROIS CONTRE QUATRE | . | VOIX/WHISKEY"),
        set("TECHNO MINIMALE", 126, 0.1, "MINIMAL | CLAP SEC | FIN | CLIC | FM SÈCHE | REBOND | DUB NEUF | TÉLÉGRAPHE",
            "QUATRE TEMPS | UN SEUL | DUB | PLUIE DE CLICS | PULSATION | MINIMAL | . | CINQ PAS"),
        set("TECHNO CASSÉE", 138, 0, "TUNNEL | CASSÉE | LAITON | ÉCLAT | RÂPE | TABLE QUI TOURNE | STAB SOMBRE | PARASITE",
            "TECHNO CASSÉ | DÉCALÉE | VAPEUR | HUIT CONTRE CINQ | TECHNO | . | DUB | TROIS NOTES"),
        set("ACIDE", 128, 0.08, "909 | 909 | FERMÉ | CLOCHE À VACHE | ACIDE | GOUTTE D'ACIDE | STAB RAVE | ORDINATEUR",
            "QUATRE ET RELANCE | DEUX ET QUATRE | VAPEUR | . | ACIDE 1 | . | . | VOIX/MACHINE"),
        set("ACIDE CARRÉE", 124, 0.12, "CLUB | CLAP | 808 FERMÉ | AGOGO | ACIDE CARRÉE | GOUTTE D'ACIDE | RETRO | SAM",
            "QUATRE TEMPS | DEUX ET QUATRE | HOUSE | AGOGO | ACIDE 2 | . | SOUPIRS | VOIX/YAOURT"),
        set("ACIDE SOMBRE", 136, 0, "BÉTON | CLAP SALE | ACIDE | TÔLE | CAOUTCHOUC | RÉSO | STAB SOMBRE | ALIEN",
            "TECHNO CASSÉ | CONTRETEMPS | DOUBLES | EUCLIDE/5 SUR 13 | ACIDE 3 | . | DUB | ."),
        set("RAVE", 142, 0, "909 | CRAQUANTE | FERMÉ | ZAP | HOOVER | TRANSE | STAB RAVE | SPEAKERINE",
            "QUATRE TEMPS | DEUX ET QUATRE | DOUBLES | . | CONTRETEMPS | TRANSE | RAVE | VOIX/COMPTE"),
        set("TRANSE", 138, 0, "CLUB | CLAP LARGE | OUVERT | ÉCLAT | SCIE SALE | TRANSE | SOLINA | SUPERSCIE",
            "QUATRE TEMPS | DEUX ET QUATRE | CONTRETEMPS | . | LA FA DO SOL | LA FA DO SOL | LA FA DO SOL | LA FA DO SOL"),
        set("DUB TECHNO", 120, 0.1, "SOURD | RIM | FIN | GOUTTE | SUB | FM PURE | DUB MINEUR | SONAR",
            "QUATRE TEMPS | RIM DUB | DUB | GOUTTES | DUB | . | DUB | TROIS NOTES"),
        set("DUB LENT", 72, 0.3, "CAVE | RIM | FERMÉ | GOUTTE | SUB | KALIMBA | SKA | DUB PARLÉ",
            "SUR LE TROIS | RIM DUB | CROCHES | GOUTTES | DUB | . | REGGAE | VOIX/TANGO"),
        set("REGGAE", 76, 0.25, "ROND | PEAU SEULE | FERMÉ | BONGO | RONDE | KALIMBA | SKA | CUIVRE",
            "SUR LE TROIS | RIM DUB | CROCHES | . | REGGAE | . | SKANK | CUIVRES"),
        set("BRUME", 88, 0, "SOURD | FEUTRÉE | GRÉSIL | VERRE | SOUS-MARIN | CRISTAL | GELÉS | ÉTHÉRÉ",
            "PRESQUE RIEN | . | CINQ PAS | ONZE PAS | TENUE | AU HASARD | DUB | PLUIE FINE"),
        set("GLACIER", 70, 0, "CAVE | HALL | LONG | TRIANGLE | SUB | GLOCKEN | SOLINA | ANGES",
            "CŒUR | EN FIN DE TOUR | SOUFFLE | GOUTTES | TENUE | ÉTOILES | DEUX ACCORDS | VOIX/CHŒUR"),
        set("TRAP", 140, 0, "LONG 808 | 808 | 808 FERMÉ | CLOCHE À VACHE | 808 CHANTANTE | GLOCKEN | CORDES GRAVES | TUBULAIRE",
            "TRAP | TRAP ROULÉE | TRAP | . | LONGUE 808 | . | . | TROIS NOTES"),
        set("TRAP FOLLE", 146, 0, "BOUM | CLAP SEC | BOÎTE | BIP | 808 CHANTANTE | FLÛTE | PUCE MINEURE | HOQUET",
            "TRAP | DEMI-TEMPS | TRAP FOLLE | RÉPONSE | LONGUE 808 | ALLER-RETOUR | . | VOIX/HOQUET"),
        set("DRILL", 142, 0.1, "LONG 808 | SÈCHE | 808 FERMÉ | CLIC | 808 CHANTANTE | VERRE À PIED | CORDES GRAVES | CHŒUR GRAVE",
            "DRILL | DRILL | DRILL | TÉLÉGRAPHE | DRILL | MÉLODIES/DRILL | . | VOIX/MANTRA"),
        set("PHONK", 130, 0, "DISTO LONGUE | CLAP SALE | 808 FERMÉ | CLOCHE À VACHE | 808 CHANTANTE | AGOGO | STAB SOMBRE | MÉGAPHONE",
            "PHONK | DEUX ET QUATRE | PHONK | CLOCHES PHONK | PHONK | . | . | VOIX/UN DEUX", 0.8),
        set("FOOTWORK", 160, 0, "BOUM | CLAP SEC | BOÎTE | TOM FM | 808 CHANTANTE | PINCÉ | JAZZ | PRESSÉ",
            "FOOTWORK | FOOTWORK | FOOTWORK | TOMS AFRO | FOOTWORK | . | DUB À DEUX | VOIX/V C A", 0.68),
        set("ÉLECTRO", 126, 0, "909 | SÈCHE | MÉTAL | CLOCHE À VACHE | FM SÈCHE | 8 BITS | CORDES COURTES | ORDINATEUR",
            "ÉLECTRO | ÉLECTRO | ÉLECTRO | CLOCHE À VACHE | FUNK | . | TROIS-TROIS-DEUX | VOIX/ÉLECTRONIQUE"),
        set("PUCES", 150, 0, "SEC | TIMBRE SEUL | BRUIT COURT | BIP | PUCE | ARPÈGE PUCE | PUCE VIVE | PETIT ROBOT",
            "QUATRE TEMPS | DEUX ET QUATRE | CROCHES | . | LA FA DO SOL | . | LA FA DO SOL | VOIX/SCAT"),
        set("ROBOTS EN PANNE", 108, 0.1, "CARTON | CASSÉE | MÉTAL | ZAP | TABLE BASSE | LASER | PUCE VIVE | ROBOT",
            "BREAK | AU HASARD | AU HASARD | CINQ PAS | SEPT PAS | TREMBLÉ | . | VOIX/AU HASARD"),
        set("BOOM BAP", 88, 0.5, "ROND | GRENIER | VINYLE | WOODBLOCK | CONTREBASSE | VIBRAPHONE | LO-FI | RADIO LOINTAINE",
            "BOOM BAP | FANTÔMES | BOOM BAP | . | PROMENADE | . | DUB À DEUX | VOIX/FRÉQUENCE"),
        set("GRENIER", 76, 0.6, "POUSSIÈRE | FEUTRÉE | SABLE | BOIS DX | DOIGTS | GUITARE SÈCHE | LO-FI | OOH",
            "HIP-HOP LENT | DEUX ET QUATRE | CROCHES | BOIS EN DOUZE | HOUSE PROFONDE | MÉLODIES/BLUES | DEUX ACCORDS | ."),
        set("CLUB DE JAZZ", 112, 0.6, "CUIR | PAPIER | RIDE | BÂTONS | CONTREBASSE | VIBRAPHONE | JAZZ | FLÛTE",
            "MARCHE LENTE | BALAIS | JAZZ | . | PROMENADE | MÉLODIES/JAZZ | SOUPIRS | ."),
        set("ROUTE DE NUIT", 100, 0, "PROFOND | GRASSE | FERMÉ | TOM FM | SYNTHÉ DX | CS 80 | CORDES LONGUES | TUBULAIRE",
            "QUATRE TEMPS | DEUX ET QUATRE | CROCHES | . | LA FA DO SOL | MÉLODIES/LA FA DO SOL | LA FA DO SOL | ."),
        set("NÉONS", 108, 0, "909 | HALL | FERMÉ | TOM AIGU | MOOGUE | ANALOGUE 6 | SOLINA | SCIE",
            "MOTORIK | DEUX ET QUATRE | DOUBLES | TOMS QUI TOMBENT | FA SOL LA MI | FA SOL LA MI | FA SOL LA MI | FA SOL LA MI"),
        set("GÉNÉRIQUE", 84, 0, "CAVE | HALL | CYMBALE | KETTLE | GRAVE DX | LARMES | CORDES LONGUES | TÉNOR",
            "DEMI-TEMPS | DEMI-TEMPS | NOIRES | TOMS QUI TOMBENT | LA SOL FA MI | LA SOL FA MI | LA SOL FA MI | VOIX/CHŒUR"),
        set("AUTOROUTE", 132, 0, "POP | CLAIRE | FIN | TAMBOUR DX | MOOGUE | PLI CHAUD | QUINTE | CARLOS",
            "MOTORIK | DEUX ET QUATRE | CROCHES | . | MOTORIK | SÉQUENCE | . | LENTE"),
        set("PLAGE", 104, 0.2, "CHAUD | BÂTONS | SHAKER | LATINE | ÉLECTRIQUE | STEELPAN | MAJ7 DOUX | KALIMBA",
            "TROIS-TROIS-DEUX | CONTRETEMPS | DOUBLES | CLAVE BOSSA | DUB | PÉDALE | REGGAE | ."),
        set("BOSSA", 126, 0.1, "BOIS CREUX | BÂTONS | SHAKER | WOODBLOCK | CONTREBASSE | GUITARE | JAZZ | FLÛTE",
            "BOSSA | . | GALOP | CLAVE BOSSA | BOSSA | . | BOSSA | FLÛTE"),
        set("CARNAVAL", 98, 0.1, "CHAUD | CRAQUANTE | TAMBOURIN | CLOCHE À VACHE | FUNK | STEELPAN | HOUSE | CUIVRE",
            "QUATRE TEMPS | TROIS-TROIS-DEUX | GALOP | CLAVE SON | FUNK | . | SKANK | SAUTS"),
        set("AFRO", 118, 0.15, "CUIR | RIM | CABASA | DJEMBÉ | ÉLECTRIQUE | MARIMBA | DEEP | KALIMBA",
            "AFRO | AFRO | AFRO | TOMS AFRO | AFRO | KORA | . | KALIMBA"),
        set("BALAFON", 110, 0.1, "CUIR | BÂTONS | CABASA | AGOGO | DOIGTS | MARIMBA | DEEP | XYLOPHONE",
            "QUATRE TEMPS | AFRO | AFRO | SHEKERE | AFRO | . | . | BALAFON"),
        set("DRUM AND BASS", 174, 0, "SEC | CLAIRE | BRUIT COURT | VERRE | REESE | TABLE QUI TOURNE | SOLINA SOMBRE | PRESSÉ",
            "DRUM AND BASS | FANTÔMES | CROCHES | . | DRUM AND BASS | . | TENU | VOIX/BÉGAIEMENT"),
        set("LIQUIDE", 172, 0.05, "CHAUD | AIGUË | SOIE | TRIANGLE | SOUS-MARIN | HARPE | CORDES LONGUES | AAH",
            "DRUM AND BASS | DEUX ET QUATRE | BREAK | . | LA FA DO SOL | LA FA DO SOL | LA FA DO SOL | ."),
        set("JUNGLE", 164, 0.12, "CARTON | CRAQUANTE | RIDE | BOUTEILLE | SUB | RÉSO | DUB PROFOND | LUTIN",
            "BREAK | BREAK | BREAK | ONZE PAS | DRUM AND BASS | . | SOUPIRS | RÉPONSE"),
        set("DUBSTEP", 140, 0.1, "BÉTON | HALL | BRUIT COURT | GOUTTE | WOBBLE | LASER | SOLINA SOMBRE | OGRE",
            "DUBSTEP | DEMI-TEMPS | GARAGE | GOUTTES | LONGUE 808 | . | TENU | VOIX/MODULAIRE"),
        set("DUBSTEP HARGNEUX", 144, 0, "DISTO LONGUE | GRASSE | ACIDE | ZAP | GROGNEMENT | HURLEUR | STAB SOMBRE | ALIEN",
            "DEMI-TEMPS | DEMI-TEMPS | TRAP | . | PHONK | . | RAVE | .", 0.8),
        set("USINE", 150, 0, "GABBER | CASSÉE | ACIDE | RESSORT | FM GRONDANTE | HURLEUR | QUINTE | PARASITE",
            "MARTEAU | CONTRETEMPS | GALOP | SEPT PAS | ROULANTE | . | . | EUCLIDE/3 SUR 16", 0.78),
        set("CHAÎNE DE MONTAGE", 126, 0, "BÉTON | CLAQUE DX | LAITON | TÔLE | RÂPE | THÉRÉMINE | STAB SOMBRE | ORDINATEUR",
            "INDUSTRIEL | DÉCALÉE | SEPT PAS | EUCLIDE/5 SUR 9 | INDUSTRIELLE | MÉLODIES/SIRÈNE | . | VOIX/TIC TAC", 0.8),
        set("GABBER", 180, 0, "GABBER | CLAP SALE | ACIDE | TÔLE | HOOVER | HURLEUR | STAB RAVE | HAUT-PARLEUR",
            "QUATRE TEMPS | CONTRETEMPS | CONTRETEMPS | . | CONTRETEMPS | . | RAVE | VOIX/COMPTE À REBOURS", 0.78),
        set("ROCK MÉCANIQUE", 136, 0, "POP | GRASSE | BOÎTE | TAMBOUR 25 | FRANCHE | PLI CHAUD | QUINTE | ORCHESTRE",
            "ROCK | DEUX ET QUATRE | CROCHES | . | CROCHES | . | CONTRETEMPS | ."),
        set("POLYRYTHMES", 112, 0, "BOIS CREUX | BÂTONS | CABASA | AGOGO | FM BOISÉE | KOTO | JAZZ | MARIMBA",
            "EUCLIDE/3 SUR 8 | EUCLIDE/2 SUR 5 | EUCLIDE/7 SUR 12 | CLOCHE EN DOUZE | SEPT PAS | SUSPENDU | . | CINQ PAS"),
        set("CINQ TEMPS", 124, 0.15, "CUIR | FEUTRÉE | RIDE | BONGO | DOIGTS | VIBRAPHONE | JAZZ | SCAT",
            "CINQ TEMPS | CINQ TEMPS | CINQ TEMPS | . | CINQ TEMPS | . | CINQ TEMPS | VOIX/CINQ TEMPS"),
        set("GAMELAN", 96, 0, "CUIR | PEAU SEULE | TAMBOURIN | KETTLE | FM BOISÉE | CIMBALUM | GELÉS | GONG",
            "MARCHE LENTE | . | NOIRES | GAMELAN | PULSATION | BALLET | . | TROIS NOTES"),
        set("VALSE MÉCANIQUE", 150, 0, "SOURD | BÂTONS | TAMBOURIN | CLIC | CONTREBASSE | BOÎTE À MUSIQUE | CORDES COURTES | SPEAKER",
            "VALSE | UN SUR TROIS | . | . | . | TROIS CONTRE QUATRE | . | VOIX/VALSE"),
        set("BOÎTE À MUSIQUE", 80, 0, "SOURD | FEUTRÉE | SOIE | TRIANGLE | SUB | BOÎTE À MUSIQUE | GELÉS | GLOCKEN",
            "PRESQUE RIEN | . | . | TIC TAC | TENUE | BALLET | SOUPIRS | BERCEUSE"),
        set("KRAUT COSMIQUE", 118, 0, "CHAUD | PEAU SEULE | TAMBOURIN | BULLE | TB FM | LARMES | SOLINA | THÉRÉMINE",
            "MOTORIK | DEUX ET QUATRE | CROCHES | GOUTTES | SYNTHWAVE | CASCADE | SYNTHWAVE | ."),
        set("PANNE DE COURANT", 62, 0, "CAVE | PAPIER | GRÉSIL | ÉCLAT | SUB | CRISTAL | DUB PROFOND | VENT",
            "CŒUR | AU HASARD | NEUF PAS | PLUIE DE CLICS | TENUE | . | DUB | AU LOIN"),
        set("CENTRAL TÉLÉPHONIQUE", 116, 0, "MINIMAL | CLAP SEC | FIN | CLIC | FM SÈCHE | 8 BITS | PUCE MINEURE | TÉLÉPHONE",
            "QUATRE TEMPS | DEUX ET QUATRE | CROCHES | TÉLÉGRAPHE | PULSATION | MINIMAL | . | VOIX/TÉLÉPHONE"),
        set("DICTÉE", 92, 0.3, "ROND | RIM | VINYLE | WOODBLOCK | RONDE | BOÎTE À MUSIQUE | LO-FI | SOURIS",
            "BOOM BAP | DEUX ET QUATRE | CROCHES | . | HOUSE PROFONDE | . | SOUPIRS | VOIX/ALPHABET"),
        set("PAROLE DE MACHINE", 128, 0, "909 | SÈCHE | MÉTAL | ZAP | TABLE BASSE | ANALOGUE 6 | CORDES COURTES | ORDINATEUR",
            "ÉLECTRO | ÉLECTRO | ÉLECTRO | . | MOTORIK | . | TROIS-TROIS-DEUX | VOIX/SYNTHÉTISEUR"),
        set("TOUR DE CONTRÔLE", 124, 0.05, "TUNNEL | RIM | SOIE | GOUTTE | SUB | FM PURE | DUB PROFOND | BAVARD",
            "QUATRE TEMPS | RIM DUB | DUB | . | DUB | . | DUB | VOIX/RADIO"),
        set("MONASTÈRE", 66, 0, "CAVE | HALL | LONG | TUBULAIRE | SOUS-MARIN | CRISTAL | CORDES GRAVES | MOINES",
            "CŒUR | EN FIN DE TOUR | SOUFFLE | . | TENUE | . | DEUX ACCORDS | VOIX/MANTRA"),
        set("FONDERIE", 118, 0, "PILON | PLAQUE | LIME | ENCLUME | COURROIE | CIRCUIT OUVERT | STAB D'USINE | MACHINERIE",
            "FONDERIE | PRESSE | CHAÎNE DE MONTAGE | ENCLUME | COURROIE | . | USINE | MACHINERIE"),
        set("CORPS À CORPS", 126, 0, "PRESSE | CLAP SALE | LIME | CHAÎNE | PISTON | SÉQUENCE | STAB SOMBRE | CONTREMAÎTRE",
            "CORPS À CORPS | DEUX ET QUATRE | CONTRETEMPS | CHAÎNE | CORPS À CORPS | . | . | VOIX/CONTREMAÎTRE"),
        set("TÔLERIE", 98, 0.1, "PRESSE | TÔLE FROISSÉE | ACIDE | BARIL | FOREUSE | RÉSO | STAB D'USINE | SCIE CIRCULAIRE",
            "PRESSE | DEMI-TEMPS | SEPT PAS | BARILS | FOREUSE | . | USINE | SCIE"),
        set("HAUT FOURNEAU", 88, 0, "PILON | JET DE VAPEUR | ÉTINCELLE | TUYAU FRAPPÉ | TURBINE | CLOCHE FÊLÉE | NAPPE TOXIQUE | SIRÈNE D'USINE",
            "DEMI-TEMPS | SOUPAPE | ÉTINCELLES | TUYAUX | TURBINE | . | . | SIRÈNE D'USINE"),
        set("TROIS-HUIT", 140, 0, "MARTEAU-PIQUEUR | RIVET | LIME | ENCLUME | TRANSFORMATEUR | PISTON | STAB D'USINE | ARC ÉLECTRIQUE",
            "INDUSTRIEL | RIVETS | CHAÎNE DE MONTAGE | CINQ PAS | INDUSTRIELLE | PISTONS | . | NÉON"),
        set("POINTEUSE", 112, 0, "BÉTON | PLAQUE | MÉTAL | CLIC | PISTON | CODE-BARRES | STAB SOMBRE | CONTREMAÎTRE",
            "QUATRE TEMPS | DÉCALÉE | DOUBLES | TIC TAC | COURROIE | . | USINE | VOIX/MATRICULE"),
        set("CATACOMBES", 60, 0, "SOUTERRAIN | HALL | COURANT D'AIR | GOUTTE DE CAVE | ABYSSE | CLOCHE FÊLÉE | CATACOMBES | INCANTATION",
            "UN COUP AU LOIN | . | COURANT D'AIR | GOUTTES LENTES | ABYSSE | . | CATACOMBES | VOIX/INCANTATION", 0.88),
        set("NUIT POLAIRE", 54, 0, "SOUTERRAIN | FEUTRÉE | COURANT D'AIR | TRIANGLE | ABYSSE | CLOCHE FÊLÉE | NUIT POLAIRE | SPECTRES",
            ". | . | SOUFFLE | . | FAILLE | SPIRALE LENTE | NUIT POLAIRE | VOIX/SPECTRES"),
        set("STATION VIDE", 70, 0, "CAVE | JET DE VAPEUR | FRITURE | TUYAU FRAPPÉ | PLAQUE TECTONIQUE | CRISTAL | MATIÈRE NOIRE | SIGNAL PERDU",
            "CŒUR | SOUPAPE | COURANT D'AIR | TUYAUX | ABYSSE | . | CATACOMBES | SIGNAL"),
        set("RITUEL", 76, 0, "SOUTERRAIN | PEAU SEULE | SHAKER | OS | SOUS-MARIN | CLOCHE FÊLÉE | CRYPTE | INCANTATION",
            "CŒUR | AU FOND DU TUNNEL | COURANT D'AIR | OSSEMENTS | TENUE | . | NUIT POLAIRE | VOIX/MANTRA"),
        set("ÉGLISE ENGLOUTIE", 58, 0, "SOUTERRAIN | HALL | COURANT D'AIR | GOUTTE DE CAVE | SUB | PIANO HANTÉ | ORGUE NOYÉ | CLOCHE NOYÉE",
            "UN COUP AU LOIN | . | . | GOUTTES LENTES | ABYSSE | MÉLODIES/PIANO HANTÉ | CATACOMBES | GLAS"),
        set("ÉCLIPSE", 64, 0, "CAVE | HALL | GRÉSIL | VERRE | ABYSSE | PIANO HANTÉ | ÉCLIPSE | SOUFFLE PROFOND",
            "UN COUP AU LOIN | AU FOND DU TUNNEL | ÉTINCELLES | . | FAILLE | SPIRALE LENTE | CATACOMBES | SOUFFLES"),
        set("DISQUE RAYÉ", 108, 0.15, "COUP NUMÉRIQUE | DISQUE SAUTÉ | VINYLE | RAYURE | SUB | VERRE BRISÉ | BANDE FROISSÉE | DONNÉES PERDUES",
            "SAUT DE DISQUE | ACCROC | FRITURE | BITS | DUB | . | BANDE FROISSÉE | PAQUETS PERDUS"),
        set("MICROCOUPURES", 124, 0.1, "COUP NUMÉRIQUE | BÉGAYÉE | MOUCHE | ERREUR | BASSE CASSÉE | CODE-BARRES | GELÉS | VOYELLES HACHÉES",
            "COUPURES | COUPURES | MOUCHES | ERREURS | COUPURES | . | DUB | VOIX/VOYELLES HACHÉES"),
        set("ERREUR SYSTÈME", 142, 0, "MINIMAL | RIVET | FRITURE | BIT CASSÉ | BASSE CASSÉE | CIRCUIT OUVERT | ACCORD BRISÉ | MESSAGE CORROMPU",
            "COUPURES | ACCROC | DOUBLES | ERREURS | COUPURES | CIRCUIT OUVERT | . | VOIX/MESSAGE CORROMPU"),
        set("PAQUETS PERDUS", 92, 0.2, "MINIMAL | DISQUE SAUTÉ | MOUCHE | CLIC | SUB | CODE-BARRES | ACCORD BRISÉ | SIGNAL PERDU",
            "SAUT DE DISQUE | UN SEUL | FRITURE | PLUIE DE CLICS | TENUE | CODE-BARRES | ACCORD BRISÉ | SIGNAL"),
        set("GRILLE-PAIN", 134, 0, "PRESSE | BÉGAYÉE | ÉTINCELLE | BIT CASSÉ | TRANSFORMATEUR | TAMPON PLEIN | STAB SOMBRE | ARC ÉLECTRIQUE",
            "FONDERIE | COUPURES | MOUCHES | BITS | TECHNO | CIRCUIT OUVERT | . | NÉON"),
    ]
    static let families: [Shelf] = [Shelf(name: "ENSEMBLES", motifs: sets)] + shelves.map { n, p in Shelf(name: n, motifs: p.map { x in Motif(name: x.name, parts: [x], kit: voice(n, x.name).map { [$0] }) }) } + [Shelf(name: "WAV", motifs: sampled), Shelf(name: "VIVANTS", motifs: living), Shelf(name: "CASSÉS", motifs: broken), Shelf(name: "MACROS", motifs: ridden)]
    static var all: [Shelf] { families + [Shelf(name: "LES TIENS", motifs: mine)] }

    // MARK: les tiens — un fichier .tresse par motif, avec ses sons et son tempo

    static var folder: URL { Store.folder.appendingPathComponent("Motifs", isDirectory: true) }
    private(set) static var mine: [Motif] = []
    private static let single = "Pistes seules"
    private static func file(_ n: String, single s: Bool = false) -> URL { (s ? folder.appendingPathComponent(single, isDirectory: true) : folder).appendingPathComponent(Recorder.clean(n) + ".tresse") }
    static func load() {
        // les motifs entiers d'abord, puis les pistes seules
        let f = [folder, folder.appendingPathComponent(single, isDirectory: true)].flatMap { d in
            ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        }
        mine = f.filter { $0.pathExtension == "tresse" }.compactMap { u in
            guard let p = try? Project(data: Data(contentsOf: u)) else { return nil }           // illisible : laissé où il est
            if u.pathComponents.contains(Self.single), let l = p.patterns[0].lanes.first { return Motif(name: u.deletingPathExtension().lastPathComponent, parts: [Part(lane: l, ours: false)],
                                                                                                                              kit: p.sounds[0] == Project().sounds[0] ? nil : [Preset(name: p.labels[0], root: 48, sound: p.sounds[0], wave: p.waves[0], twin: p.twins[0])], arps: [p.arps[0]]) }   // avant la 0.3, le son n'y était pas
            return Motif(name: u.deletingPathExtension().lastPathComponent, parts: p.patterns[0].lanes.map { Part(lane: $0, ours: false) },
                         kit: (0..<trackCount).map { Preset(name: p.labels[$0], root: 48, sound: p.sounds[$0], wave: p.waves[$0], twin: p.twins[$0]) }, tempo: p.global[G.tempo], swing: p.global[G.swing], arps: p.arps, scale: p.scale, macro: p.macro.aims.isEmpty ? nil : p.macro, ride: p.patterns[0].ride)
        }
    }
    static func keep(_ name: String, _ p: Project, _ pattern: Int, track: Int? = nil) throws {
        var one = track == nil ? p : Project()
        one.name = name; one.song = Song(); one.patterns = [Pattern](repeating: Pattern(), count: patternCount); one.patterns[0] = p.patterns[pattern]
        if let t = track { one.patterns[0] = Pattern(); one.patterns[0].lanes[0] = p.patterns[pattern].lanes[t]; one.sounds[0] = p.sounds[t]; one.labels[0] = p.labels[t]; one.waves[0] = p.waves[t]; one.twins[0] = p.twins[t]; one.arps[0] = p.arps[t] }
        // le même nom remplace, qu'il ait été un motif entier ou une piste seule
        let to = file(name, single: track != nil), other = file(name, single: track == nil)
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try one.encoded().write(to: to, options: .atomic)
        try? FileManager.default.removeItem(at: other)
        load()
    }
    static func drop(_ name: String) throws {
        let one = mine.first { $0.name == name }.map { !$0.whole } ?? false
        try FileManager.default.removeItem(at: file(name, single: one)); load()
    }
}
