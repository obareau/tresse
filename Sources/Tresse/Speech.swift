import Foundation

/// Ce que sait dire l'oscillateur VOIX : HARMONICS choisit la banque, MORPH le mot ou la voyelle.
enum Speech {
    static let engine = 15
    static let banks: [(name: String, words: [String])] = [
        ("COULEURS", ["red", "orange", "yellow", "green", "blue", "indigo", "violet"]),
        ("CHIFFRES", ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]),
        ("LETTRES", "abcdefghijklmnopqrstuvwxyz".map(String.init)),
        ("RADIO", ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india", "juliet", "kilo", "lima", "mike", "november", "oscar", "papa", "quebec", "romeo", "sierra", "tango", "uniform", "victor", "whiskey", "xray", "yankee", "zulu"]),
        ("SYNTHÉ", ["analog", "circuit", "clock", "control", "digital", "electronic", "filter", "frequency", "generator", "instrument", "knob", "machine", "modular", "modulator", "operator", "oscillator", "patch", "sequencer", "synthesizer", "vca", "voltage", "waveform"]),
    ]
    private static let vowels = ["A", "E", "I", "O", "U"]
    /// HARMONICS au milieu d'une banque.
    static func bank(_ b: Int) -> Float { ((Float(b) + 1.5) / 1.65 + 2) / 6 }
    /// Les réglages qui disent ce mot ; une voyelle, en majuscule, laisse HARMONICS à la piste.
    static func find(_ w: String) -> (harm: Float, morph: Float)? {
        if let v = vowels.firstIndex(of: w) { return (-1, Float(v) / 4) }
        for (b, x) in banks.enumerated() { if let k = x.words.firstIndex(of: w) { return (bank(b), (Float(k) + 0.5) / Float(x.words.count)) } }
        return nil
    }
    private static func bank(at harm: Float) -> Int? { let q = harm * 6 <= 2 ? 0 : min(5, Int((harm * 6 - 2) * 1.65)); return q > 0 ? q - 1 : nil }
    static func place(_ harm: Float) -> String { bank(at: harm).map { banks[$0].name } ?? (harm < 1 / 12 ? "VOYELLES" : harm < 0.25 ? "SAM" : "PHONÈMES") }
    static func word(_ harm: Float, _ morph: Float) -> String {
        guard let b = bank(at: harm) else { return vowels[max(0, min(4, Int((morph * 4).rounded())))] }
        let w = banks[b].words
        return w[max(0, min(w.count - 1, Int(morph * Float(w.count))))].uppercased()
    }
}
