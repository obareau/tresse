import Foundation

/// Un son prêt à charger. Il ne touche ni au niveau, ni au pan, ni au muet : le mélange reste à toi.
struct Preset: Equatable {
    var name: String, root: Int, sound: [Float], wave = "", twin: Twin? = nil
    static let kept: Set<Int> = [P.level, P.pan, P.mute, P.chord, P.voicing, P.strum, P.push, P.sway, P.human]
    func applied(to s: [Float]) -> [Float] { s.indices.map { Self.kept.contains($0) ? s[$0] : sound[$0] } }
    /// Le son avec son niveau et sa place, comme un ensemble l'amène ; seul le muet reste.
    func mixed(to s: [Float]) -> [Float] { s.indices.map { $0 == P.mute ? s[$0] : sound[$0] } }
    func same(as s: [Float]) -> Bool { applied(to: s) == s }
}
struct Family { let name: String, presets: [Preset] }

enum Presets {
    private static func p(_ name: String, _ engine: Int, _ root: Int, _ h: Float, _ t: Float, _ m: Float, _ d: Float = 0.5, _ c: Float = 0.5, _ more: [Int: Float] = [:]) -> Preset {
        var s = P.all.map(\.start)
        s[P.engine] = Float(engine); s[P.harm] = h; s[P.timbre] = t; s[P.morph] = m; s[P.decay] = d; s[P.color] = c
        for (k, v) in more { s[k] = v }
        s[P.trim] = trims["\(engine) \(name)"] ?? 1
        return Preset(name: name, root: root, sound: s)
    }
    /// HARMONICS qui tombe au milieu d'un accord, ou d'un son des banques FM.
    private static func ac(_ i: Int) -> Float { (Float(i) + 0.5) / 11 }
    private static func dx(_ i: Int) -> Float { (Float(i) + 0.5) / 32 / 1.02 }
    private static let HT = P.fmAmt, TI = P.timbreAmt, MO = P.morphAmt, AUX = P.aux, FI = P.filter, DR = P.drive, EC = P.delay, RV = P.reverb, HO = P.hold, GL = P.glide,
                       LR = P.lfoRate, LA = P.lfoAmt, LD = P.lfoDest, LS = P.lfoShape, R2 = P.lfo2Rate, A2 = P.lfo2Amt, D2 = P.lfo2Dest, S2 = P.lfo2Shape, CR = P.crush, BG = P.stutter

    static let families: [Family] = plaits + [Family(name: "WAV", presets: sliced + locked + clouds)]
    private static let plaits: [Family] = [
        Family(name: "KICKS", presets: [
            p("ROND", 21, 31, 0.12, 0.35, 0.42), p("PROFOND", 21, 28, 0.1, 0.25, 0.62), p("SEC", 21, 34, 0.25, 0.55, 0.22), p("CLUB", 21, 31, 0.3, 0.5, 0.4, 0.5, 0.5, [DR: 0.2]),
            p("LONG 808", 21, 29, 0.15, 0.3, 0.85), p("909", 21, 32, 0.4, 0.6, 0.42, 0.5, 0.5, [AUX: 1]), p("CARTON", 21, 38, 0.5, 0.7, 0.18, 0.5, 0.5, [AUX: 1, FI: -0.2]), p("BÉTON", 21, 30, 0.7, 0.6, 0.4, 0.5, 0.5, [DR: 0.5]),
            p("GABBER", 21, 33, 0.95, 0.8, 0.5, 0.5, 0.5, [DR: 0.9]), p("SOURD", 21, 30, 0.08, 0.1, 0.4, 0.5, 0.5, [FI: -0.45]), p("CLAQUANT", 21, 33, 0.35, 0.95, 0.3, 0.5, 0.5, [AUX: 0.5]), p("HANGAR", 21, 30, 0.3, 0.45, 0.45, 0.5, 0.5, [DR: 0.3, RV: 0.55, FI: -0.12]),
            p("BOIS CREUX", 20, 33, 0.2, 0.3, 0.25), p("FM PLONGEANT", 10, 28, 0.3, 0.2, 0.4, 0.35, 0.1, [HT: 0.75, TI: 0.4]), p("PEAU DX", 3, 36, dx(31), 0.5, 0.5),
            p("CHAUD", 21, 31, 0.18, 0.3, 0.5, 0.5, 0.5, [DR: 0.25, FI: -0.15]), p("POP", 21, 33, 0.3, 0.7, 0.3, 0.5, 0.5), p("CAVE", 21, 28, 0.12, 0.2, 0.7, 0.5, 0.5, [RV: 0.5, FI: -0.2]), p("TUNNEL", 21, 29, 0.35, 0.4, 0.55, 0.5, 0.5, [DR: 0.4, RV: 0.4]),
            p("BOUM", 21, 26, 0.2, 0.35, 0.95, 0.5, 0.5, [DR: 0.15]), p("MINIMAL", 21, 34, 0.1, 0.5, 0.25, 0.5, 0.5, [FI: -0.1]), p("POUSSIÈRE", 21, 32, 0.45, 0.5, 0.35, 0.5, 0.5, [DR: 0.3, FI: -0.3]), p("DISTO LONGUE", 21, 29, 0.6, 0.5, 0.8, 0.5, 0.5, [DR: 0.7]),
            p("FM COURT", 10, 31, 0.25, 0.15, 0.3, 0.22, 0.2, [HT: 0.6, TI: 0.3]), p("CUIR", 20, 31, 0.1, 0.2, 0.3, 0.5, 0.5),
            p("PILON", 21, 28, 0.75, 0.5, 0.55, 0.5, 0.5, [DR: 0.75, RV: 0.35, FI: -0.1]),
            p("PRESSE", 21, 30, 0.85, 0.75, 0.3, 0.5, 0.5, [DR: 0.95, AUX: 0.4]),
            p("MARTEAU-PIQUEUR", 21, 34, 0.9, 0.95, 0.12, 0.5, 0.5, [DR: 0.8, FI: 0.08]),
            p("SOUTERRAIN", 21, 28, 0.1, 0.2, 0.8, 0.5, 0.5, [RV: 0.75, FI: -0.28]),
            p("COUP NUMÉRIQUE", 10, 29, 0.55, 0.3, 0.7, 0.16, 0.5, [HT: 0.9, TI: 0.5, DR: 0.3]),
        ]),
        Family(name: "CAISSES", presets: [
            p("CLAIRE", 22, 54, 0.5, 0.5, 0.4), p("SÈCHE", 22, 57, 0.6, 0.5, 0.15), p("GRASSE", 22, 48, 0.45, 0.3, 0.55, 0.5, 0.5, [DR: 0.3]), p("808", 22, 53, 0.35, 0.4, 0.4), p("909", 22, 52, 0.6, 0.55, 0.42, 0.5, 0.5, [AUX: 1]),
            p("TIMBRE SEUL", 22, 56, 1, 0.6, 0.35), p("PEAU SEULE", 22, 52, 0.05, 0.4, 0.4), p("GRENIER", 22, 50, 0.7, 0.5, 0.5, 0.5, 0.5, [RV: 0.65, FI: -0.15]), p("CASSÉE", 22, 58, 0.8, 0.8, 0.3, 0.5, 0.5, [DR: 0.85]),
            p("CLAP", 17, 74, 0.5, 0.95, 0.45, 0.32, 0.8, [RV: 0.3]), p("CLAP LARGE", 17, 70, 0.5, 0.9, 0.3, 0.42, 0.8, [RV: 0.7, FI: 0.15]), p("RIM", 20, 79, 0.6, 0.8, 0.05), p("COUP DE FOUET", 17, 84, 0.3, 1, 0.55, 0.2, 0.9, [HT: 0.6]),
            p("CRAQUANTE", 22, 55, 0.75, 0.65, 0.3, 0.5, 0.5, [DR: 0.4]), p("FEUTRÉE", 22, 49, 0.4, 0.25, 0.35, 0.5, 0.5, [FI: -0.35]), p("DISCO", 22, 53, 0.5, 0.6, 0.5, 0.5, 0.5, [RV: 0.3]), p("HALL", 22, 51, 0.6, 0.45, 0.6, 0.5, 0.5, [RV: 0.75]),
            p("AIGUË", 22, 62, 0.55, 0.7, 0.25, 0.5, 0.5), p("PAPIER", 17, 80, 0.6, 0.8, 0.25, 0.28, 0.9), p("CLAP SEC", 17, 76, 0.5, 0.95, 0.5, 0.24, 0.9), p("CLAP SALE", 17, 72, 0.5, 0.9, 0.5, 0.34, 0.8, [DR: 0.6]),
            p("CLAQUE DX", 3, 55, dx(25), 0.6, 0.4, 0.5, 0.5), p("BÂTONS", 20, 84, 0.4, 0.9, 0.08, 0.5, 0.5),
            p("PLAQUE", 20, 52, 0.98, 0.9, 0.3, 0.5, 0.5, [DR: 0.7, RV: 0.3]),
            p("RIVET", 22, 64, 0.9, 0.9, 0.1, 0.5, 0.5, [DR: 0.9]),
            p("JET DE VAPEUR", 17, 82, 0.35, 0.9, 0.3, 0.45, 0.9, [RV: 0.4, DR: 0.3, MO: -0.4]),
            p("TÔLE FROISSÉE", 22, 50, 0.95, 0.6, 0.6, 0.5, 0.5, [DR: 1, AUX: 1, RV: 0.3]),
            p("BÉGAYÉE", 17, 78, 0.5, 0.95, 0.5, 0.4, 0.9, [LR: 10, LA: 1, LD: 5, LS: 4]),
            p("DISQUE SAUTÉ", 18, 79, 0.9, 0.9, 0.7, 0.3, 0.9, [DR: 0.5, LR: 9, LA: 0.7, LD: 2, LS: 5]),
        ]),
        Family(name: "HATS", presets: [
            p("FERMÉ", 23, 76, 0.35, 0.62, 0.2), p("OUVERT", 23, 76, 0.35, 0.62, 0.7), p("FIN", 23, 88, 0.5, 0.85, 0.12), p("SOMBRE", 23, 64, 0.3, 0.35, 0.3), p("808 FERMÉ", 23, 72, 0.15, 0.6, 0.22), p("808 OUVERT", 23, 72, 0.15, 0.6, 0.75),
            p("BRUIT COURT", 23, 80, 1, 0.75, 0.15), p("CYMBALE", 23, 79, 0.6, 0.6, 0.98, 0.5, 0.5, [RV: 0.4]), p("MÉTAL", 23, 60, 0.02, 0.7, 0.35, 0.5, 0.5, [AUX: 1]), p("SABLE", 17, 100, 0.95, 1, 0.2, 0.25, 0.9),
            p("SHAKER", 17, 92, 0.6, 0.95, 0.35, 0.3, 0.7, [TI: -0.2]), p("GRÉSIL", 18, 96, 0.8, 0.95, 0.3, 0.3, 0.8), p("ACIDE", 23, 70, 0.4, 0.5, 0.3, 0.5, 0.5, [DR: 0.8, FI: 0.3]),
            p("SOIE", 23, 84, 0.6, 0.9, 0.2, 0.5, 0.5, [FI: 0.2]), p("BOÎTE", 23, 70, 0.2, 0.45, 0.2, 0.5, 0.5), p("LONG", 23, 78, 0.45, 0.7, 0.9, 0.5, 0.5), p("LAITON", 23, 66, 0.1, 0.55, 0.5, 0.5, 0.5, [AUX: 1]),
            p("PLUIE FINE", 18, 100, 0.6, 0.98, 0.2, 0.2, 0.9), p("CABASA", 17, 96, 0.7, 1, 0.3, 0.22, 0.8, [FI: 0.2]), p("TAMBOURIN", 23, 82, 0.2, 0.8, 0.45, 0.5, 0.5, [RV: 0.25]), p("RIDE", 23, 74, 0.3, 0.75, 0.85, 0.5, 0.5, [AUX: 0.5, RV: 0.2]),
            p("VINYLE", 17, 88, 0.9, 0.7, 0.15, 0.2, 0.9, [FI: -0.15, DR: 0.3]), p("LASER FIN", 23, 92, 0.05, 0.9, 0.15, 0.5, 0.5, [DR: 0.5]),
            p("LIME", 23, 62, 0.05, 0.75, 0.3, 0.5, 0.5, [DR: 0.9, AUX: 1, FI: 0.25]),
            p("ÉTINCELLE", 18, 103, 0.9, 0.95, 0.8, 0.25, 0.9, [DR: 0.4, FI: 0.3]),
            p("FRITURE", 18, 90, 0.95, 0.85, 0.1, 0.35, 0.9, [LR: 9, LA: 0.8, LD: 0, LS: 5]),
            p("MOUCHE", 8, 100, 0.9, 0.2, 0.4, 0.14, 0.8, [HT: 0.3, LR: 9, LA: 0.7, LD: 3, LS: 5]),
            p("COURANT D'AIR", 17, 90, 0.5, 0.85, 0.1, 0.6, 0.5, [RV: 0.5]),
        ]),
        Family(name: "PERCUS", presets: [
            p("CONGA", 20, 55, 0.22, 0.4, 0.28), p("WOODBLOCK", 20, 76, 0.35, 0.6, 0.1), p("CLOCHE À VACHE", 10, 67, 0.62, 0.45, 0.5, 0.28, 0.4), p("TOM GRAVE", 21, 43, 0.15, 0.4, 0.5, 0.5, 0.5, [AUX: 1]), p("TOM AIGU", 21, 55, 0.15, 0.4, 0.4, 0.5, 0.5, [AUX: 1]),
            p("GOUTTE", 18, 72, 0.4, 0.3, 0.2, 0.35, 0.5, [EC: 0.45, RV: 0.4]), p("BIP", 8, 84, 0, 0.5, 0, 0.12, 0.3), p("ZAP", 10, 60, 0.4, 0.5, 0.5, 0.25, 0.6, [HT: 0.9]), p("VERRE", 20, 84, 0.85, 0.7, 0.45, 0.5, 0.5, [RV: 0.4]), p("TÔLE", 20, 48, 0.95, 0.85, 0.35, 0.5, 0.5, [DR: 0.35]),
            p("TAMBOUR DX", 3, 48, dx(26), 0.5, 0.5), p("KETTLE", 3, 43, dx(24), 0.5, 0.5, 0.5, 0.5, [RV: 0.35]), p("LATINE", 3, 55, dx(28), 0.5, 0.5), p("CLAC", 4, 60, dx(0), 0.5, 0.4), p("RESSORT", 19, 64, 0.95, 0.7, 0.3, 0.5, 0.5, [RV: 0.5]),
            p("BOIS DX", 3, 67, dx(27), 0.5, 0.5), p("TAMBOUR 25", 3, 50, dx(30), 0.5, 0.5), p("BONGO", 20, 62, 0.25, 0.5, 0.18, 0.5, 0.5), p("DJEMBÉ", 20, 50, 0.15, 0.55, 0.3, 0.5, 0.5, [RV: 0.2]),
            p("TABLA", 20, 57, 0.3, 0.35, 0.4, 0.5, 0.5, [HT: 0.15]), p("TRIANGLE", 20, 91, 0.75, 0.8, 0.6, 0.5, 0.5, [RV: 0.3]), p("AGOGO", 20, 79, 0.55, 0.7, 0.25, 0.5, 0.5), p("BOUTEILLE", 20, 72, 0.7, 0.4, 0.3, 0.5, 0.5, [EC: 0.3]),
            p("CLIC", 10, 84, 0.3, 0.3, 0.4, 0.08, 0.6), p("TOM FM", 10, 45, 0.2, 0.25, 0.4, 0.3, 0.3, [HT: 0.45]), p("ÉCLAT", 20, 76, 0.9, 0.9, 0.2, 0.5, 0.5, [EC: 0.5, RV: 0.5]), p("BULLE", 10, 69, 0.1, 0.15, 0.3, 0.16, 0.3, [HT: -0.4, EC: 0.3]),
            p("ENCLUME", 20, 69, 0.92, 0.95, 0.6, 0.5, 0.5, [DR: 0.4, RV: 0.4]),
            p("CHAÎNE", 20, 81, 0.98, 0.8, 0.2, 0.5, 0.5, [DR: 0.5, EC: 0.25]),
            p("TUYAU FRAPPÉ", 19, 45, 0.9, 0.8, 0.45, 0.5, 0.5, [DR: 0.35, RV: 0.4]),
            p("BARIL", 20, 40, 0.7, 0.45, 0.5, 0.5, 0.5, [DR: 0.45, RV: 0.3]),
            p("GOUTTE DE CAVE", 10, 81, 0.1, 0.1, 0.2, 0.14, 0.2, [HT: -0.5, EC: 0.55, RV: 0.9]),
            p("OS", 20, 64, 0.5, 0.35, 0.12, 0.5, 0.5, [RV: 0.65, FI: -0.1]),
            p("BIT CASSÉ", 7, 72, ac(0), 0.8, 0.1, 0.12, 0.7, [LR: 9, LA: 1, LD: 3, LS: 5, DR: 0.3]),
            p("ERREUR", 10, 76, 0.9, 0.7, 0.9, 0.14, 0.8, [LR: 9, LA: 0.9, LD: 2, LS: 5]),
            p("RAYURE", 17, 69, 0.8, 0.9, 0.6, 0.18, 0.9, [HT: -0.8, DR: 0.4]),
        ]),
        Family(name: "BASSES", presets: [
            p("SUB", 8, 33, 0, 0, 0, 0.6, 0.2, [HO: 1, FI: -0.62]), p("ACIDE", 0, 33, 0.72, 0.22, 0.6, 0.38, 0.8, [TI: 0.65, DR: 0.4, GL: 0.45]), p("ACIDE CARRÉE", 0, 33, 0.72, 0.22, 0.2, 0.38, 0.8, [TI: 0.65, DR: 0.4, GL: 0.45]), p("RONDE", 0, 33, 0.2, 0.32, 0.9, 0.5, 0.4, [TI: 0.25]),
            p("FUNK", 0, 36, 0.45, 0.36, 0.55, 0.3, 0.7, [TI: 0.55]), p("REESE", 8, 33, 0.28, 0.2, 0.7, 0.7, 0.4, [HO: 1, FI: -0.4, LR: 2, LA: 0.25, LD: 4]), p("FM SÈCHE", 10, 33, 0.25, 0.35, 0.5, 0.35, 0.5, [TI: 0.5]), p("FM GRONDANTE", 10, 28, 0.2, 0.55, 0.75, 0.55, 0.6, [TI: 0.3, DR: 0.3]),
            p("SOLIDE", 2, 36, dx(0), 0.5, 0.5), p("MOOGUE", 2, 36, dx(1), 0.5, 0.5), p("ÉLECTRIQUE", 2, 36, dx(7), 0.5, 0.5), p("SYNTHÉ DX", 2, 36, dx(10), 0.5, 0.5), p("PLIÉE", 9, 33, 0.35, 0.4, 0.5, 0.45, 0.6, [TI: 0.45]),
            p("CONTREBASSE", 19, 33, 0.28, 0.35, 0.55), p("PUCE", 7, 45, ac(0), 0, 0.3, 0.45), p("RÂPE", 1, 33, 0.35, 0.45, 0.4, 0.45, 0.7, [TI: 0.4, DR: 0.5]), p("WOBBLE", 0, 33, 0.55, 0.38, 0.65, 0.7, 0.6, [HO: 1, LR: 6, LA: 0.6, LD: 0, DR: 0.3]),
            p("BANDE", 2, 36, dx(2), 0.5, 0.5), p("TB FM", 2, 36, dx(3), 0.5, 0.5), p("DOIGTS", 2, 36, dx(4), 0.5, 0.5), p("BILL", 2, 36, dx(5), 0.5, 0.5),
            p("FRANCHE", 2, 36, dx(6), 0.5, 0.5), p("GRAVE DX", 2, 36, dx(8), 0.5, 0.5), p("HOOVER", 8, 33, 0.35, 0.35, 0.85, 0.6, 0.7, [HO: 1, DR: 0.4, LR: 7, LA: 0.12, LD: 3]), p("SOUS-MARIN", 0, 28, 0.15, 0.2, 0.95, 0.65, 0.3, [HO: 1, FI: -0.35]),
            p("CAOUTCHOUC", 0, 36, 0.6, 0.25, 0.5, 0.25, 0.6, [TI: 0.6, GL: 0.5]), p("SCIE SALE", 8, 33, 0.15, 0.3, 1, 0.45, 0.7, [DR: 0.6, FI: -0.25]), p("808 CHANTANTE", 8, 33, 0, 0.1, 0.05, 0.85, 0.15, [FI: -0.5, DR: 0.35, GL: 0.5]), p("FM BOISÉE", 10, 33, 0.3, 0.25, 0.3, 0.28, 0.4, [TI: 0.4]),
            p("GROGNEMENT", 11, 33, 0.3, 0.3, 0.55, 0.6, 0.6, [HO: 1, LR: 6, LA: 0.5, LD: 0, DR: 0.4]), p("TABLE BASSE", 13, 33, 0.2, 0.3, 0.25, 0.45, 0.5, [TI: 0.4]),
            p("TURBINE", 10, 28, 0.3, 0.45, 0.8, 0.7, 0.6, [HO: 1, DR: 0.5, LR: 2, LA: 0.5, LD: 0, LS: 2, A2: 0.35, R2: 8, D2: 5, S2: 4]),
            p("TRANSFORMATEUR", 8, 33, 0.02, 0.15, 0.9, 0.7, 0.5, [HO: 1, DR: 0.8, FI: -0.35, LR: 10, LA: 0.25, LD: 5, LS: 4]),
            p("FOREUSE", 1, 28, 0.15, 0.6, 0.6, 0.6, 0.8, [HO: 1, DR: 0.7, LR: 8, LA: 0.5, LD: 0, LS: 3]),
            p("PISTON", 10, 33, 0.35, 0.5, 0.65, 0.22, 0.7, [TI: 0.55, DR: 0.5]),
            p("COURROIE", 0, 33, 0.35, 0.35, 0.3, 0.28, 0.7, [TI: 0.45, DR: 0.6]),
            p("ABYSSE", 8, 28, 0.03, 0.05, 0.1, 0.9, 0.2, [HO: 1, FI: -0.5, RV: 0.3, LR: -1, LA: 0.4, LD: 4, LS: 6]),
            p("PLAQUE TECTONIQUE", 16, 28, 0.15, 0.2, 0.9, 0.9, 0.3, [HO: 1, FI: -0.4, RV: 0.35, DR: 0.3, LR: 0, LA: 0.4, LD: 0, LS: 6]),
            p("BASSE CASSÉE", 10, 33, 0.4, 0.45, 0.6, 0.35, 0.7, [TI: 0.3, DR: 0.4, LR: 8, LA: 0.8, LD: 2, LS: 5, A2: 0.6, R2: 9, D2: 0, S2: 5]),
        ]),
        Family(name: "LEADS", presets: [
            p("SCIE", 8, 60, 0.12, 0.4, 1, 0.6, 0.6, [HO: 1, EC: 0.35]), p("CARRÉ DOUX", 8, 60, 0.05, 0.5, 0, 0.5, 0.35, [EC: 0.4]), p("SIFFLET", 12, 72, 0, 0.05, 0.1, 0.6, 0.4, [HO: 1, RV: 0.4, LR: 8, LA: 0.18, LD: 3]), p("LASER", 1, 60, 0.6, 0.5, 0.5, 0.45, 0.7, [TI: 0.5, EC: 0.45]),
            p("PLI CHAUD", 9, 57, 0.3, 0.35, 0.4, 0.55, 0.5, [HO: 1, TI: 0.3, RV: 0.3]), p("TROMPETTE", 4, 60, dx(31), 0.5, 0.5, 0.5, 0.5, [RV: 0.35]), p("CUIVRE", 4, 55, dx(29), 0.5, 0.5, 0.5, 0.5, [RV: 0.3]), p("8 BITS", 7, 60, ac(0), 0.1, 0.5, 0.5, 0.5, [HO: 1]), p("ARPÈGE PUCE", 7, 60, ac(3), 0.45, 0.4, 0.75),
            p("FORMANT", 11, 57, 0.4, 0.45, 0.5, 0.5, 0.6, [TI: 0.4, EC: 0.35]), p("RÉSO", 0, 60, 0.85, 0.5, 0.6, 0.45, 0.7, [TI: 0.45, EC: 0.4]), p("HURLEUR", 9, 60, 0.8, 0.75, 0.6, 0.7, 0.8, [HO: 1, DR: 0.7, EC: 0.3, GL: 0.55]), p("TABLE QUI TOURNE", 13, 60, 0.3, 0.4, 0.3, 0.6, 0.6, [HO: 1, LR: 2, LA: 0.8, LD: 1, EC: 0.35]),
            p("CS 80", 2, 57, dx(16), 0.5, 0.5, 0.5, 0.5, [RV: 0.4]), p("SITAR", 3, 57, dx(12), 0.5, 0.5, 0.5, 0.5, [RV: 0.3]), p("SÉQUENCE", 2, 60, dx(30), 0.5, 0.5, 0.5, 0.5, [EC: 0.45]),
            p("LARMES", 2, 60, dx(11), 0.5, 0.5, 0.5, 0.5, [EC: 0.3]), p("CHROME", 2, 60, dx(12), 0.5, 0.5, 0.5, 0.5, [RV: 0.3]), p("ANALOGUE 4", 2, 60, dx(13), 0.5, 0.5, 0.5, 0.5, [EC: 0.3]), p("ANALOGUE 6", 2, 60, dx(15), 0.5, 0.5, 0.5, 0.5, [EC: 0.3]),
            p("TROT", 2, 60, dx(19), 0.5, 0.5), p("REBOND", 2, 60, dx(31), 0.5, 0.5, 0.5, 0.5, [EC: 0.35]), p("SYNTHÉ JX", 4, 60, dx(8), 0.5, 0.5, 0.5, 0.5, [RV: 0.3]), p("SUPERSCIE", 8, 60, 0.3, 0.5, 1, 0.6, 0.7, [HO: 1, RV: 0.35, EC: 0.3]),
            p("PINCÉ", 8, 64, 0.15, 0.5, 0.8, 0.22, 0.7, [TI: 0.3, EC: 0.45, RV: 0.25]), p("TRANSE", 8, 64, 0.25, 0.5, 1, 0.28, 0.75, [EC: 0.5, RV: 0.4]), p("FLÛTE", 12, 72, 0.05, 0.1, 0.2, 0.5, 0.3, [HO: 1, RV: 0.45]), p("GOUTTE D'ACIDE", 0, 57, 0.8, 0.35, 0.6, 0.28, 0.8, [TI: 0.6, DR: 0.4, EC: 0.35]),
            p("VIEUX JEU", 7, 67, ac(0), 0, 0.2, 0.3, 0.5), p("THÉRÉMINE", 8, 69, 0, 0, 0, 0.6, 0.3, [HO: 1, GL: 0.7, LR: 8, LA: 0.12, LD: 3, RV: 0.45]),
            p("SIRÈNE D'USINE", 9, 57, 0.6, 0.6, 0.5, 0.7, 0.7, [HO: 1, DR: 0.6, RV: 0.5, LR: 2, LA: 0.6, LD: 3, LS: 1]),
            p("SCIE CIRCULAIRE", 8, 57, 0.45, 0.8, 1, 0.55, 0.8, [HO: 1, DR: 0.8, FI: 0.1, LR: 9, LA: 0.5, LD: 5, LS: 3]),
            p("CIRCUIT OUVERT", 13, 60, 0.5, 0.5, 0.5, 0.3, 0.7, [EC: 0.3, LR: 9, LA: 1, LD: 1, LS: 5, A2: 0.8, R2: 8, D2: 0, S2: 5]),
            p("CODE-BARRES", 7, 64, ac(0), 0.5, 0.4, 0.2, 0.7, [EC: 0.25, LR: 9, LA: 1, LD: 1, LS: 5, A2: 0.8, R2: 8, D2: 6, S2: 5]),
            p("TAMPON PLEIN", 11, 57, 0.5, 0.5, 0.5, 0.4, 0.8, [HO: 1, LR: 10, LA: 1, LD: 5, LS: 4, A2: 0.9, R2: 7, D2: 0, S2: 5]),
        ]),
        Family(name: "CLOCHES", presets: [
            p("FM PURE", 10, 72, 0.68, 0.3, 0.5, 0.65, 0.2, [TI: 0.3, EC: 0.4, RV: 0.5]), p("TUBULAIRE", 3, 60, dx(22), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]), p("GLOCKEN", 3, 72, dx(19), 0.5, 0.5, 0.5, 0.5, [RV: 0.4]), p("VIBRAPHONE", 3, 60, dx(18), 0.5, 0.5, 0.5, 0.5, [RV: 0.35]), p("MARIMBA", 3, 60, dx(17), 0.5, 0.5),
            p("XYLOPHONE", 3, 72, dx(16), 0.5, 0.5), p("KOTO", 3, 60, dx(13), 0.5, 0.5, 0.5, 0.5, [RV: 0.3]), p("CLAVECIN", 3, 60, dx(14), 0.5, 0.5), p("CIMBALUM", 3, 60, dx(29), 0.5, 0.5, 0.5, 0.5, [RV: 0.35]), p("VERRE À PIED", 2, 72, dx(23), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]),
            p("BOL", 20, 60, 0.65, 0.35, 0.8, 0.5, 0.5, [RV: 0.5]), p("KALIMBA", 20, 65, 0.42, 0.35, 0.4, 0.5, 0.5, [EC: 0.3, RV: 0.3]), p("HARPE", 19, 60, 0.25, 0.55, 0.7, 0.5, 0.5, [RV: 0.4]), p("GUITARE", 19, 52, 0.27, 0.65, 0.6), p("GONG", 3, 40, dx(23), 0.5, 0.5, 0.5, 0.5, [RV: 0.6]),
            p("CLOCHE C", 3, 60, dx(20), 0.5, 0.5, 0.5, 0.5, [RV: 0.45]), p("CARILLON", 3, 60, dx(21), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]), p("ANNEAUX", 2, 60, dx(21), 0.5, 0.5, 0.5, 0.5, [RV: 0.4]), p("PERROQUET", 2, 60, dx(22), 0.5, 0.5, 0.5, 0.5, [EC: 0.35]),
            p("GUITARE SÈCHE", 3, 52, dx(11), 0.5, 0.5, 0.5, 0.5, [RV: 0.2]), p("BOÎTE À MUSIQUE", 20, 79, 0.45, 0.4, 0.45, 0.5, 0.5, [RV: 0.4]), p("STEELPAN", 20, 65, 0.35, 0.5, 0.45, 0.5, 0.5, [RV: 0.25]), p("CORDE FROTTÉE", 19, 57, 0.35, 0.4, 0.8, 0.5, 0.5, [RV: 0.4]),
            p("LUTH", 19, 57, 0.25, 0.7, 0.45, 0.5, 0.5, [RV: 0.15]), p("CRISTAL", 10, 76, 0.85, 0.25, 0.4, 0.55, 0.2, [TI: 0.2, EC: 0.4, RV: 0.6]),
            p("CLOCHE FÊLÉE", 10, 57, 0.77, 0.35, 0.6, 0.75, 0.3, [TI: 0.25, RV: 0.7, DR: 0.2]),
            p("CLOCHE NOYÉE", 20, 45, 0.8, 0.25, 0.76, 0.5, 0.5, [RV: 0.95, EC: 0.3, FI: -0.25]),
            p("PIANO HANTÉ", 19, 57, 0.4, 0.3, 0.72, 0.5, 0.5, [RV: 0.85, LR: 5, LA: 0.12, LD: 3, LS: 6]),
            p("VERRE BRISÉ", 20, 88, 0.95, 0.85, 0.5, 0.5, 0.5, [EC: 0.6, RV: 0.5, LR: 9, LA: 0.5, LD: 2, LS: 5]),
        ]),
        Family(name: "ACCORDS", presets: [
            p("DUB MINEUR", 14, 57, ac(4), 0.3, 0.35, 0.4, 0.4, [EC: 0.7, RV: 0.5, FI: -0.2]), p("DUB NEUF", 14, 57, ac(5), 0.35, 0.3, 0.45, 0.4, [EC: 0.65, RV: 0.55, FI: -0.25]), p("STAB RAVE", 14, 57, ac(3), 0.5, 0.75, 0.3, 0.8, [DR: 0.3, EC: 0.35]), p("HOUSE", 14, 57, ac(6), 0.45, 0.6, 0.35, 0.6, [RV: 0.3]), p("MAJ7 DOUX", 14, 53, ac(9), 0.4, 0.15, 0.65, 0.3, [RV: 0.5]),
            p("QUINTE", 14, 45, ac(1), 0.2, 0.8, 0.45, 0.7, [DR: 0.4]), p("RHODES", 3, 57, dx(2), 0.5, 0.5, 0.5, 0.5, [RV: 0.3]), p("PIANO ÉLEC", 3, 57, dx(0), 0.5, 0.5, 0.5, 0.5, [RV: 0.3]), p("CLAVINET", 3, 48, dx(7), 0.5, 0.5), p("PIANO DX", 3, 57, dx(9), 0.5, 0.5, 0.5, 0.5, [RV: 0.25]),
            p("ORGUE", 4, 57, dx(1), 0.5, 0.5), p("ORGUE 60", 4, 57, dx(3), 0.5, 0.5), p("CORDES COURTES", 6, 57, ac(4), 0.4, 0.5, 0.4, 0.5, [EC: 0.5, RV: 0.4]), p("PUCE MINEURE", 7, 57, ac(3), 0.7, 0.5, 0.6),
            p("DUB PROFOND", 14, 57, ac(5), 0.25, 0.2, 0.35, 0.3, [EC: 0.75, RV: 0.6, FI: -0.35]), p("DEEP", 14, 57, ac(4), 0.4, 0.3, 0.4, 0.45, [RV: 0.4, FI: -0.12]), p("GARAGE", 14, 57, ac(5), 0.5, 0.45, 0.28, 0.7, [RV: 0.25]), p("SKA", 14, 57, ac(3), 0.55, 0.65, 0.2, 0.8, [FI: 0.15]),
            p("JAZZ", 14, 57, ac(5), 0.35, 0.1, 0.55, 0.35, [RV: 0.3]), p("RETRO", 14, 57, ac(3), 0.45, 0.85, 0.45, 0.6, [RV: 0.35, DR: 0.15]), p("CORDES LONGUES", 6, 57, ac(3), 0.5, 0.4, 0.65, 0.5, [HO: 1, RV: 0.45]), p("CORDES GRAVES", 6, 45, ac(3), 0.3, 0.3, 0.5, 0.5, [RV: 0.35]),
            p("STAB SOMBRE", 14, 57, ac(3), 0.3, 0.7, 0.3, 0.6, [DR: 0.5, FI: -0.25, RV: 0.4]), p("PUCE VIVE", 7, 57, ac(3), 0.8, 0.35, 0.35, 0.6), p("LO-FI", 14, 57, ac(5), 0.35, 0.25, 0.5, 0.4, [DR: 0.3, FI: -0.3, LR: 5, LA: 0.06, LD: 3]), p("GELÉS", 6, 57, ac(5), 0.7, 0.6, 0.5, 0.4, [EC: 0.5, RV: 0.7, FI: 0.15]),
            p("STAB D'USINE", 14, 45, ac(1), 0.6, 0.9, 0.28, 0.9, [DR: 0.85, RV: 0.3]),
            p("ACCORD BRISÉ", 14, 57, ac(3), 0.5, 0.6, 0.4, 0.7, [HO: 1, LR: 9, LA: 1, LD: 5, LS: 4, A2: 0.8, R2: 8, D2: 1, S2: 5]),
            p("BANDE FROISSÉE", 6, 57, ac(5), 0.45, 0.4, 0.6, 0.5, [HO: 1, RV: 0.5, DR: 0.25, LR: 4, LA: 0.2, LD: 3, LS: 6, A2: 0.5, R2: 9, D2: 5, S2: 5]),
        ]),
        Family(name: "NAPPES", presets: [
            p("SOLINA", 6, 57, ac(3), 0.55, 0.45, 0.8, 0.5, [HO: 1, RV: 0.55]), p("SOLINA SOMBRE", 6, 45, ac(5), 0.3, 0.3, 0.85, 0.4, [HO: 1, RV: 0.6]), p("GLACE", 4, 60, dx(10), 0.5, 0.5, 0.5, 0.5, [RV: 0.65]), p("BANDE ORIGINALE", 4, 57, dx(9), 0.5, 0.5, 0.5, 0.5, [RV: 0.55]), p("PLANÈTES", 4, 57, dx(14), 0.5, 0.5, 0.5, 0.5, [RV: 0.6]),
            p("CIRRUS", 4, 57, dx(15), 0.5, 0.5, 0.5, 0.5, [RV: 0.6]), p("VANGELIS", 4, 57, dx(22), 0.5, 0.5, 0.5, 0.5, [RV: 0.6]), p("ORCHESTRE", 4, 57, dx(27), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]), p("ESSAIM LENT", 16, 57, 0.25, 0.35, 0.85, 0.85, 0.4, [HO: 1, RV: 0.6]), p("TABLE LENTE", 13, 57, 0.55, 0.3, 0.3, 0.85, 0.4, [HO: 1, LR: 0, LA: 0.8, LD: 1, RV: 0.55]),
            p("ACCORD MOUVANT", 14, 57, ac(5), 0.3, 0.5, 0.85, 0.4, [HO: 1, LR: 0, LA: 0.7, LD: 1, RV: 0.6, FI: -0.15]), p("TUYAUX", 4, 48, dx(5), 0.5, 0.5, 0.5, 0.5, [RV: 0.6]), p("TERRAIN CALME", 5, 45, 0.3, 0.25, 0.4, 0.85, 0.4, [HO: 1, LR: 1, LA: 0.5, LD: 0, RV: 0.5]),
            p("M1", 4, 57, dx(11), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]), p("CARLOS", 4, 57, dx(12), 0.5, 0.5, 0.5, 0.5, [RV: 0.45]), p("DOUCEUR", 4, 57, dx(13), 0.5, 0.5, 0.5, 0.5, [RV: 0.55]), p("ENTRELACS", 4, 57, dx(16), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]),
            p("CORDES 2", 4, 57, dx(25), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]), p("CORDES 3", 4, 57, dx(24), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]), p("CORDES 7", 4, 57, dx(26), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]),
            p("SYMPHONIE", 4, 57, dx(28), 0.5, 0.5, 0.5, 0.5, [RV: 0.55]), p("SPIRALE", 2, 57, dx(18), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]), p("BROUILLARD", 6, 45, ac(5), 0.2, 0.2, 0.9, 0.3, [HO: 1, RV: 0.7, FI: -0.3, LR: 1, LA: 0.25, LD: 4]),
            p("CATACOMBES", 6, 33, ac(3), 0.2, 0.25, 0.9, 0.3, [HO: 1, RV: 0.9, FI: -0.35, LR: -1, LA: 0.45, LD: 4, LS: 6]),
            p("NUIT POLAIRE", 16, 57, 0.3, 0.3, 0.9, 0.95, 0.3, [HO: 1, RV: 0.85, FI: -0.2, LR: -2, LA: 0.7, LD: 0, A2: 0.5, R2: 0, D2: 6, S2: 6]),
            p("MATIÈRE NOIRE", 5, 33, 0.35, 0.3, 0.4, 0.95, 0.3, [HO: 1, RV: 0.8, FI: -0.3, LR: -2, LA: 0.8, LD: 1, LS: 6, A2: 0.5, R2: -1, D2: 0, S2: 6]),
            p("ORGUE NOYÉ", 12, 33, 0.3, 0.25, 0.4, 0.95, 0.3, [HO: 1, RV: 0.95, FI: -0.25, LR: 0, LA: 0.5, LD: 1, A2: 0.1, R2: 4, D2: 3, S2: 6]),
            p("CRYPTE", 14, 45, ac(1), 0.15, 0.3, 0.9, 0.3, [HO: 1, RV: 0.9, FI: -0.35, LR: -1, LA: 0.6, LD: 1, LS: 6]),
            p("ÉCLIPSE", 13, 45, 0.6, 0.3, 0.4, 0.9, 0.3, [HO: 1, RV: 0.8, FI: -0.25, LR: -2, LA: 0.9, LD: 1, LS: 1, A2: 0.5, R2: 0, D2: 4, S2: 6]),
            p("NAPPE TOXIQUE", 9, 33, 0.5, 0.35, 0.5, 0.9, 0.4, [HO: 1, DR: 0.5, RV: 0.7, FI: -0.25, LR: 0, LA: 0.5, LD: 0, LS: 6, A2: 0.25, R2: 8, D2: 5]),
        ]),
        Family(name: "VOIX", presets: [
            p("VOYELLES", 15, 45, 0, 0.5, 0.3, 0.55, 0.5, [HO: 1, RV: 0.3]), p("CHŒUR LENT", 15, 57, 0.05, 0.4, 0.4, 0.8, 0.4, [HO: 1, LR: 1, LA: 0.5, LD: 1, RV: 0.65]), p("ROBOT", 15, 40, 0.18, 0.5, 0.4, 0.5, 0.6), p("SAM", 15, 45, 0.22, 0.5, 0.6, 0.5, 0.5, [EC: 0.35]), p("GÉANT", 15, 33, 0.3, 0.15, 0.35, 0.6, 0.5, [RV: 0.4]),
            p("LUTIN", 15, 57, 0.3, 0.9, 0.55, 0.45, 0.6), p("DICTÉE 1", 15, 45, 0.55, 0.5, 0.1), p("DICTÉE 2", 15, 45, 0.7, 0.5, 0.3), p("DICTÉE 3", 15, 45, 0.82, 0.5, 0.5), p("DICTÉE 4", 15, 45, 0.97, 0.5, 0.3),
            p("RADIO LOINTAINE", 15, 45, 0.7, 0.5, 0.6, 0.5, 0.5, [DR: 0.6, FI: 0.4, EC: 0.45, RV: 0.4]), p("VOCODEUR", 2, 48, dx(29), 0.5, 0.5, 0.5, 0.5, [RV: 0.3]), p("OUA-OUA", 11, 45, 0.3, 0.3, 0.6, 0.5, 0.6, [HO: 1, LR: 6, LA: 0.7, LD: 0]),
            p("CHŒUR GRAVE", 15, 40, 0.05, 0.25, 0.45, 0.8, 0.4, [HO: 1, RV: 0.6]), p("ALIEN", 15, 50, 0.15, 0.75, 0.7, 0.5, 0.6, [EC: 0.4, LR: 6, LA: 0.3, LD: 2]), p("HOQUET", 15, 52, 0.1, 0.5, 0.5, 0.18, 0.7), p("AAH", 11, 57, 0.35, 0.4, 0.35, 0.7, 0.5, [HO: 1, RV: 0.55]),
            p("OOH", 11, 52, 0.2, 0.2, 0.3, 0.7, 0.4, [HO: 1, RV: 0.55]), p("MÉGAPHONE", 15, 45, 0.6, 0.5, 0.4, 0.5, 0.6, [DR: 0.8, FI: 0.3]),
            p("SPEAKER", 15, 45, 0.889, 0.5, 0.84, 0.5, 0.5), p("SPEAKERINE", 15, 52, 0.889, 0.64, 0.25, 0.5, 0.5), p("COULEURS", 15, 45, 0.485, 0.5, 0.35, 0.5, 0.5), p("OGRE", 15, 33, 0.889, 0.25, 0.52, 0.5, 0.5, [RV: 0.35]),
            p("SOURIS", 15, 60, 0.586, 0.82, 0.3, 0.5, 0.5, [EC: 0.25]), p("CATHÉDRALE", 15, 43, 0.788, 0.45, 0.1, 0.5, 0.5, [RV: 0.85]), p("DUB PARLÉ", 15, 45, 0.586, 0.5, 0.15, 0.5, 0.5, [EC: 0.75, RV: 0.45, FI: -0.15]), p("PRESSÉ", 15, 45, 0.889, 0.5, 0.25, 0.5, 0.5, [MO: 0.5]),
            p("TRAÎNANT", 15, 40, 0.889, 0.45, 0.55, 0.5, 0.5, [MO: -0.5, RV: 0.25]), p("BAVARD", 15, 45, 0.788, 0.5, 0.4, 0.5, 0.5, [HT: 1, MO: 0.2]), p("TALKIE-WALKIE", 15, 45, 0.788, 0.52, 0.18, 0.5, 0.5, [DR: 0.75, FI: 0.45]), p("TÉLÉPHONE", 15, 48, 0.586, 0.55, 0.2, 0.5, 0.5, [FI: 0.5, DR: 0.3]),
            p("HAUT-PARLEUR", 15, 40, 0.889, 0.42, 0.5, 0.5, 0.5, [DR: 0.55, RV: 0.5]), p("ORDINATEUR", 15, 38, 0.889, 0.5, 0.2, 0.5, 0.5, [EC: 0.3, DR: 0.2]), p("BOURDON PARLÉ", 15, 45, 0.889, 0.5, 0.7, 0.5, 0.5, [AUX: 1, RV: 0.3]), p("SOPRANO", 15, 69, 0.03, 0.72, 0, 0.7, 0.5, [HO: 1, RV: 0.6, LR: 7, LA: 0.08, LD: 3]),
            p("TÉNOR", 15, 57, 0.03, 0.5, 0.75, 0.7, 0.5, [HO: 1, RV: 0.5, LR: 7, LA: 0.06, LD: 3]), p("MOINES", 15, 38, 0.06, 0.12, 0.8, 0.85, 0.35, [HO: 1, RV: 0.75, GL: 0.4]), p("SCAT", 15, 57, 0.03, 0.55, 0.2, 0.3, 0.65, [RV: 0.25]), p("PETIT ROBOT", 15, 60, 0.2, 0.8, 0.5, 0.35, 0.7, [EC: 0.3]),
            p("GOSIER", 15, 40, 0.33, 0.35, 0.5, 0.5, 0.5, [HO: 1, LR: 8, LA: 0.5, LD: 1, DR: 0.3]), p("ANGES", 15, 72, 0.04, 0.85, 0.1, 0.85, 0.4, [HO: 1, RV: 0.85, EC: 0.35, LR: 2, LA: 0.3, LD: 1]),
            p("CONTREMAÎTRE", 15, 36, 0.889, 0.35, 0.5, 0.5, 0.6, [DR: 0.9, RV: 0.5, FI: 0.12]),
            p("INCANTATION", 15, 33, 0.04, 0.1, 0.5, 0.9, 0.3, [HO: 1, RV: 0.95, LR: -1, LA: 0.9, LD: 1, LS: 6, A2: 0.06, R2: 7, D2: 3]),
            p("SPECTRES", 15, 57, 0.08, 0.7, 0.4, 0.9, 0.3, [HO: 1, RV: 0.95, EC: 0.4, FI: 0.15, LR: 0, LA: 0.8, LD: 1, LS: 6, A2: 0.8, R2: 1, D2: 6, S2: 6]),
            p("MESSAGE CORROMPU", 15, 45, 0.788, 0.5, 0.5, 0.5, 0.6, [DR: 0.4, LR: 8, LA: 1, LD: 0, LS: 5, A2: 0.9, R2: 9, D2: 5, S2: 4]),
            p("VOYELLES HACHÉES", 15, 48, 0.1, 0.5, 0.5, 0.5, 0.7, [HO: 1, LR: 9, LA: 1, LD: 1, LS: 5, A2: 0.9, R2: 10, D2: 5, S2: 4]),
        ]),
        Family(name: "TEXTURES", presets: [
            p("PLUIE", 18, 72, 0.7, 0.75, 0.6, 0.85, 0.5, [HO: 1, RV: 0.5]), p("GEIGER", 18, 84, 0.3, 0.45, 0.1, 0.8, 0.7, [HO: 1]), p("VENT", 17, 60, 0.5, 0.9, 0.6, 0.9, 0.4, [HO: 1, LR: 1, LA: 0.5, LD: 4, FI: -0.2, RV: 0.5]), p("MARÉE", 17, 45, 0.1, 0.8, 0.2, 0.9, 0.3, [HO: 1, LR: 0, LA: 0.8, LD: 5, RV: 0.6]),
            p("RUCHE", 16, 45, 0.5, 0.7, 0.3, 0.8, 0.5, [HO: 1]), p("NUAGE", 16, 69, 0.8, 0.5, 0.6, 0.85, 0.4, [HO: 1, RV: 0.7]), p("MOTEUR", 5, 28, 0.6, 0.6, 0.5, 0.7, 0.6, [HO: 1, DR: 0.4, LR: 7, LA: 0.3, LD: 0]), p("RADAR", 10, 84, 0.5, 0.1, 0.5, 0.4, 0.2, [EC: 0.75, RV: 0.6]),
            p("PARASITE", 17, 48, 0.4, 0.35, 0.8, 0.3, 0.8, [DR: 0.6, EC: 0.4]), p("SONAR", 20, 72, 0.5, 0.2, 0.75, 0.5, 0.5, [EC: 0.6, RV: 0.7]), p("AURORE", 2, 57, dx(24), 0.5, 0.5, 0.5, 0.5, [RV: 0.65]), p("ÉTHÉRÉ", 4, 57, dx(19), 0.5, 0.5, 0.5, 0.5, [RV: 0.65]), p("SOUFFLE", 17, 84, 1, 1, 0.1, 0.75, 0.3, [HO: 1, FI: -0.35, RV: 0.4]),
            p("FAIRLIGHT", 2, 57, dx(25), 0.5, 0.5, 0.5, 0.5, [RV: 0.5]), p("PPG 1", 2, 57, dx(26), 0.5, 0.5, 0.5, 0.5, [RV: 0.45]), p("PPG 2", 2, 57, dx(27), 0.5, 0.5, 0.5, 0.5, [RV: 0.45]), 
            p("AÉRIEN", 4, 57, dx(20), 0.5, 0.5, 0.5, 0.5, [RV: 0.65]), p("BORON", 4, 57, dx(21), 0.5, 0.5, 0.5, 0.5, [RV: 0.55]), p("GAZ", 2, 57, dx(20), 0.5, 0.5, 0.5, 0.5, [RV: 0.4]), p("GRENAILLE", 18, 60, 0.5, 0.6, 0.3, 0.8, 0.6, [HO: 1, DR: 0.3]),
            p("ESSAIM AIGU", 16, 81, 0.4, 0.6, 0.5, 0.8, 0.4, [HO: 1, RV: 0.6, EC: 0.3]), p("TÉLÉGRAPHE", 10, 79, 0.2, 0.2, 0.3, 0.1, 0.5, [EC: 0.65, RV: 0.3]),
            p("MACHINERIE", 5, 28, 0.5, 0.5, 0.4, 0.8, 0.6, [HO: 1, DR: 0.5, RV: 0.45, LR: 8, LA: 0.5, LD: 5, LS: 3, A2: 0.5, R2: 0, D2: 1, S2: 6]),
            p("VENTILATION", 17, 48, 0.2, 0.6, 0.5, 0.9, 0.4, [HO: 1, RV: 0.4, LR: 8, LA: 0.5, LD: 5, A2: 0.3, R2: 0, D2: 4, S2: 6]),
            p("ARC ÉLECTRIQUE", 18, 57, 0.95, 0.8, 0.9, 0.7, 0.8, [HO: 1, DR: 0.7, LR: 8, LA: 1, LD: 5, LS: 5, A2: 0.6, R2: 9, D2: 2, S2: 5]),
            p("NÉON MOURANT", 8, 57, 0.05, 0.15, 0.9, 0.6, 0.6, [HO: 1, DR: 0.5, FI: 0.2, LR: 9, LA: 1, LD: 5, LS: 5, A2: 0.15, R2: 2, D2: 3, S2: 6]),
            p("ÉGOUTS", 18, 48, 0.3, 0.35, 0.8, 0.85, 0.4, [HO: 1, RV: 0.95, EC: 0.4, FI: -0.25]),
            p("SOUFFLE PROFOND", 17, 33, 0.3, 0.7, 0.3, 0.95, 0.3, [HO: 1, RV: 0.85, FI: -0.3, LR: 0, LA: 0.9, LD: 5, A2: 0.5, R2: -1, D2: 4, S2: 6]),
            p("RADIO MORTE", 17, 69, 0.5, 0.6, 0.7, 0.9, 0.5, [HO: 1, DR: 0.4, FI: 0.25, LR: 4, LA: 0.8, LD: 2, LS: 5, A2: 0.5, R2: 7, D2: 5, S2: 5]),
            p("DONNÉES PERDUES", 10, 69, 0.5, 0.5, 0.7, 0.5, 0.6, [HO: 1, LR: 9, LA: 1, LD: 2, LS: 5, A2: 0.9, R2: 8, D2: 5, S2: 5]),
            p("SIGNAL PERDU", 12, 69, 0.5, 0.4, 0.3, 0.8, 0.4, [HO: 1, RV: 0.7, EC: 0.5, LR: 8, LA: 0.9, LD: 0, LS: 5, A2: 0.9, R2: 2, D2: 6, S2: 6]),
        ]),
        // ce que font BROYER (CR) et BÉGAYER (BG)
        Family(name: "CASSE", presets: [
            p("SAMPLER USÉ", 2, 45, dx(10), 0.5, 0.5, 0.5, 0.5, [CR: 0.35]), p("JEU VIDÉO", 7, 57, 0.3, 0.5, 0.5, 0.35, 0.5, [CR: 0.45]), p("BASSE PIXEL", 10, 33, 0.3, 0.6, 0.3, 0.5, 0.6, [CR: 0.65, DR: 0.2]), p("ÉCRAN GELÉ", 13, 57, 0.4, 0.4, 0.5, 0.8, 0.5, [HO: 1, CR: 0.6, RV: 0.3]),
            p("ROULEAU", 8, 45, 0.4, 0.5, 0.5, 0.4, 0.5, [BG: 2, RV: 0.2]), p("MITRAILLEUSE", 9, 33, 0.3, 0.6, 0.5, 0.3, 0.6, [BG: 4, DR: 0.5]), p("TRIOLETS FOUS", 10, 57, 0.3, 0.4, 0.5, 0.4, 0.5, [BG: 3, EC: 0.3]), p("BOURDON NUMÉRIQUE", 8, 33, 0.6, 0.5, 0.5, 0.6, 0.5, [HO: 1, BG: 7]),
            p("MODEM", 10, 69, 0.6, 0.7, 0.6, 0.5, 0.7, [HO: 1, CR: 0.7, LR: 9, LA: 1, LD: 2, LS: 5]), p("ROBOT EN PANNE", 15, 45, 0.18, 0.5, 0.4, 0.5, 0.6, [CR: 0.5, BG: 4]), p("VOIX DE FER", 15, 45, 0.889, 0.5, 0.25, 0.5, 0.5, [CR: 0.75]), p("MOT COINCÉ", 15, 45, 0.788, 0.5, 0.4, 0.5, 0.5, [BG: 2, EC: 0.25]),
            p("CD QUI SAUTE", 14, 57, ac(3), 0.4, 0.3, 0.8, 0.5, [HO: 1, LR: 6, LA: 0.8, LD: 8, LS: 5, RV: 0.3]), p("NAPPE RONGÉE", 6, 45, ac(3), 0.3, 0.3, 0.9, 0.4, [HO: 1, RV: 0.6, LR: 1, LA: 0.9, LD: 7]), p("ORGUE CASSÉ", 12, 45, 0.3, 0.4, 0.4, 0.8, 0.5, [HO: 1, CR: 0.55, DR: 0.3]), p("BITS AU HASARD", 8, 45, 0.5, 0.6, 0.5, 0.5, 0.6, [HO: 1, LR: 8, LA: 1, LD: 7, LS: 5, A2: 0.7, R2: 6, D2: 8, S2: 5]),
            p("SCIE ROUILLÉE", 8, 45, 0.55, 0.9, 0.9, 0.6, 0.6, [HO: 1, CR: 0.8, DR: 0.4, FI: -0.1]), p("TRANSISTOR", 9, 57, 0.4, 0.5, 0.4, 0.5, 0.5, [CR: 0.6, FI: 0.35, DR: 0.3]), p("CLOCHE EN MORCEAUX", 20, 69, 0.5, 0.4, 0.6, 0.6, 0.5, [CR: 0.5, BG: 5, RV: 0.4]), p("FIN DE TRANSMISSION", 17, 57, 0.5, 0.6, 0.7, 0.9, 0.5, [HO: 1, CR: 0.7, LR: 4, LA: 0.8, LD: 8, LS: 5, RV: 0.4]),
        ]),
    ]
    /// Les sons qui jouent un WAV de Tresse. Découpés : toujours en 16.
    private static func w(_ name: String, _ file: String, _ cut: Bool, _ start: Float = 0, _ size: Float = 1, _ d: Float = 1, _ more: [Int: Float] = [:]) -> Preset {
        var x = p(name, Waves.engine, 60, cut ? Waves.harm(16) : 0, size, start, d, 0.5, more); x.wave = Waves.ours + file; return x
    }
    private static let sliced: [Preset] = [
        w("BOUCLE DROITE", "BOUCLE DROITE", true), w("BOUCLE BRISÉE", "BOUCLE BRISÉE", true), w("BOUCLE D'USINE", "BOUCLE D'USINE", true), w("MIX EN MIETTES", "MORCEAU ENTIER", true), w("ROBOT DÉCOUPÉ", "PHRASE DE ROBOT", true), w("PIANO EN TRANCHES", "PIANO", true),
        w("BOUCLE SÈCHE", "BOUCLE BRISÉE", true, 0, 0.45, 0.5), w("BOUCLE ÉCRASÉE", "BOUCLE BRISÉE", true, 0, 1, 1, [CR: 0.45, DR: 0.4]), w("BOUCLE AU RALENTI", "BOUCLE DROITE", true, 0, 1, 1, [P.tune: -12, FI: -0.1]), w("USINE À L'ENVERS", "BOUCLE D'USINE", true, 0, 1, 1, [AUX: 1, RV: 0.3]),
        w("MIETTES LOINTAINES", "MORCEAU ENTIER", true, 0, 0.8, 0.7, [FI: 0.35, RV: 0.5, EC: 0.3]), w("ROBOT GRAVE", "PHRASE DE ROBOT", true, 0, 1, 1, [P.tune: -7, DR: 0.3]), w("CHŒUR GELÉ", "CHŒUR", false, 0.3, 0.5, 0.7, [HO: 1, RV: 0.4]), w("CHŒUR À L'ENVERS", "CHŒUR", false, 0, 0.6, 0.8, [HO: 1, AUX: 1, RV: 0.5]),
        w("CORDE SUR BANDE", "CORDE", false), w("CORDE COURTE", "CORDE", false, 0, 1, 0.4, [EC: 0.25]), w("CORDE ASPIRÉE", "CORDE", false, 0, 0.35, 1, [AUX: 1, RV: 0.3]), w("CLOCHE SUR BANDE", "CLOCHE", false), w("CLOCHE ENGLOUTIE", "CLOCHE", false, 0, 1, 1, [P.tune: -12, RV: 0.6, FI: -0.2]),
        w("PLUIE DE TÔLE", "PLUIE DE TÔLE", false, 0, 1, 0.8, [HO: 1, RV: 0.4]), w("TÔLE QUI TOURNE", "PLUIE DE TÔLE", false, 0.2, 0.06, 0.6, [HO: 1, DR: 0.3]), w("BASSE ENREGISTRÉE", "BASSE", false, 0, 1, 0.6, [HO: 1]), w("BASSE HACHÉE", "BASSE", false, 0.1, 1, 0.3, [BG: 2, DR: 0.3]), w("AIGUILLE PERDUE", "MORCEAU ENTIER", false, 0, 1, 0.8, [LR: 2, LA: 0.9, LD: 1, LS: 5, EC: 0.2]),
    ]
    /// Les mêmes, CALÉS : entiers, en boucle, sur tant de temps.
    private static func sync(_ name: String, _ file: String, _ beats: Float, _ more: [Int: Float] = [:], from: Float = 0, size: Float = 1, _ d: Float = 1) -> Preset { w(name, file, false, from, size, d, [HO: 1, P.beats: beats].merging(more) { $1 }) }
    private static let locked: [Preset] = [
        sync("DROITE CALÉE", "BOUCLE DROITE", 4), sync("BRISÉE CALÉE", "BOUCLE BRISÉE", 4), sync("USINE CALÉE", "BOUCLE D'USINE", 4), sync("MORCEAU CALÉ", "MORCEAU ENTIER", 8), sync("ROBOT CALÉ", "PHRASE DE ROBOT", 8), sync("PIANO CALÉ", "PIANO", 8),
        sync("BRISÉE LENTE", "BOUCLE BRISÉE", 8, [FI: -0.1, RV: 0.15]), sync("DROITE GRAVE", "BOUCLE DROITE", 4, [P.tune: -7, DR: 0.2]), sync("USINE AIGUË", "BOUCLE D'USINE", 4, [P.tune: 7, FI: 0.2, CR: 0.2]), sync("ROBOT TRAÎNANT", "PHRASE DE ROBOT", 24, [P.tune: -5, RV: 0.3]),
        sync("PIANO SANS FIN", "PIANO", 64, [RV: 0.5, FI: -0.1], 0.8), sync("CHŒUR SANS FIN", "CHŒUR", 64, [RV: 0.5], from: 0.1, 0.8), sync("CLOCHE SANS FIN", "CLOCHE", 64, [RV: 0.5, P.tune: -12], 0.8), sync("MORCEAU NOYÉ", "MORCEAU ENTIER", 128, [RV: 0.6, FI: -0.25], 0.8),
        sync("TÔLE SANS FIN", "PLUIE DE TÔLE", 48, [RV: 0.4, P.tune: -12], 0.8), sync("PIANO À REBOURS", "PIANO", 8, [AUX: 1, RV: 0.3]),
    ]
    /// Les mêmes, en GRAIN : le temps avance (1) ou il est figé (2) ; puis l'endroit, la taille, la dispersion.
    private static func cloud(_ name: String, _ file: String, _ mode: Float, _ place: Float, _ size: Float, _ spread: Float, _ more: [Int: Float] = [:], _ d: Float = 0.7) -> Preset { w(name, file, false, place, size, d, [HO: 1, P.grain: mode, P.harm: spread].merging(more) { $1 }) }
    private static let clouds: [Preset] = [
        cloud("CHŒUR EN NUAGE", "CHŒUR", 2, 0.35, 0.75, 0.12, [RV: 0.5, LR: -1, LA: 0.3, LD: 1]), cloud("CHŒUR D'OCTAVES", "CHŒUR", 2, 0.4, 0.7, 0.8, [RV: 0.6]), cloud("VENT À REBOURS", "CHŒUR", 2, 0.5, 0.8, 0.5, [P.tune: -12, AUX: 1, RV: 0.5], 0.8), cloud("PIANO GELÉ", "PIANO", 2, 0.06, 0.8, 0.05, [RV: 0.4]),
        cloud("PIANO EN PLUIE", "PIANO", 1, 0, 0.35, 0.5, [P.beats: 16, RV: 0.4, EC: 0.25]), cloud("CLOCHE FIGÉE", "CLOCHE", 2, 0.05, 0.85, 0.06, [RV: 0.5]), cloud("POUSSIÈRE DE CLOCHE", "CLOCHE", 2, 0.12, 0.2, 0.62, [RV: 0.5, EC: 0.3]), cloud("CORDE FILÉE", "CORDE", 2, 0.12, 0.7, 0.08, [RV: 0.3]),
        cloud("BASSE GELÉE", "BASSE", 2, 0.3, 0.6, 0.06, [FI: -0.1]), cloud("ROBOT BÈGUE", "PHRASE DE ROBOT", 2, 0.1, 0.3, 0.02, [LR: 6, LA: 0.8, LD: 1, LS: 5]), cloud("ROBOT EN CENDRES", "PHRASE DE ROBOT", 1, 0, 0.3, 0.45, [P.beats: 16, RV: 0.4, DR: 0.2]), cloud("TÔLE EN NUAGE", "PLUIE DE TÔLE", 2, 0.4, 0.5, 0.55, [P.tune: -12, RV: 0.5]),
        cloud("GRAVIER", "BOUCLE BRISÉE", 1, 0, 0.25, 0.22, [P.beats: 4]), cloud("BATTERIE GELÉE", "BOUCLE BRISÉE", 2, 0.02, 0.12, 0.02, [DR: 0.3, LR: 5, LA: 0.9, LD: 1, LS: 5]), cloud("USINE EN MIETTES", "BOUCLE D'USINE", 1, 0, 0.15, 0.4, [P.beats: 4, CR: 0.3]), cloud("MORCEAU ÉVANOUI", "MORCEAU ENTIER", 1, 0, 0.9, 0.3, [P.beats: 64, RV: 0.6, FI: -0.2]),
    ]
    /// Ce que visent les niveaux d'une famille : une crête pour ce qui frappe, un corps pour ce qui dure.
    static func target(_ family: String) -> (peak: Float?, body: Float) {
        switch family {
        case "KICKS": return (0.6, 1); case "CAISSES": return (0.5, 1); case "HATS": return (0.3, 1); case "PERCUS": return (0.42, 1)
        case "BASSES": return (nil, 0.17); case "NAPPES", "TEXTURES": return (nil, 0.085)
        default: return (nil, 0.12)
        }
    }

    // MARK: les tiens

    private struct Mine: Codable { var nom: String, note: Int, reglages: [String: Float], wav: String?, fondu: FileTwin? }
    static var file: URL { Store.folder.appendingPathComponent("mes-sons.json") }
    private(set) static var mine: [Preset] = []
    /// Faux si le fichier est là mais illisible : on ne l'écrasera pas.
    private static var writable = true

    static func load() {
        guard let d = try? Data(contentsOf: file) else { mine = []; writable = !FileManager.default.fileExists(atPath: file.path); return }
        guard let m = try? JSONDecoder().decode([Mine].self, from: d) else { mine = []; writable = false; return }
        writable = true
        mine = m.map { x in Preset(name: x.nom, root: max(0, min(127, x.note)), sound: P.all.map { $0.clamp(x.reglages[$0.key] ?? $0.start) }, wave: x.wav.flatMap { Waves.valid($0) ? $0 : nil } ?? "", twin: x.fondu?.twin) }
    }
    struct Blocked: LocalizedError { var errorDescription: String? { "Le fichier mes-sons.json est illisible. Déplace-le, puis recommence." } }
    /// Garde un son ; le même nom remplace.
    static func keep(_ p: Preset) throws { try write(mine.contains { $0.name == p.name } ? mine.map { $0.name == p.name ? p : $0 } : mine + [p]) }
    static func drop(_ name: String) throws { try write(mine.filter { $0.name != name }) }
    private static func write(_ list: [Preset]) throws {
        guard writable else { throw Blocked() }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let m = list.map { p in Mine(nom: p.name, note: p.root, reglages: Dictionary(uniqueKeysWithValues: P.all.filter { !Preset.kept.contains($0.id) }.map { ($0.key, p.sound[$0.id]) }), wav: p.wave.isEmpty ? nil : p.wave, fondu: p.twin.map { FileTwin($0) }) }
        try FileManager.default.createDirectory(at: Store.folder, withIntermediateDirectories: true)
        try e.encode(m).write(to: file, options: .atomic)
        mine = list
    }
    static var all: [Family] { families + [Family(name: "LES TIENS", presets: mine)] }
}
