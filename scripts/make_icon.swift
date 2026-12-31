// Icône Tresse — trois brins tressés, en trame (charte Robōtariis).
// Rendu en basse résolution (128×128) puis agrandi au plus proche (×8).
// Usage : swift make_icon.swift sortie.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let N = 128, scale = 8, S = N * scale
let bayer: [[Double]] = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]

func noise(_ x: Int, _ y: Int) -> Double {
    var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
    h = (h ^ (h >> 13)) &* 1_274_126_177
    return Double((h ^ (h >> 16)) & 0xFFFF) / 65535.0
}
func threshold(_ x: Int, _ y: Int) -> Double { 0.65 * (bayer[y % 4][x % 4] + 0.5) / 16 + 0.35 * noise(x, y) }

typealias RGB = (Double, Double, Double)
let bg: RGB = (0x0A / 255.0, 0x0A / 255.0, 0x0A / 255.0)
let ink: RGB = (0xE8 / 255.0, 0xE4 / 255.0, 0xDC / 255.0)
let orange: RGB = (0xF9 / 255.0, 0x73 / 255.0, 0x16 / 255.0)

var low = [RGB?](repeating: nil, count: N * N)  // nil = transparent (hors squircle)
let c = Double(N) / 2

for y in 0..<N {
    for x in 0..<N {
        let px = (Double(x) + 0.5 - c) / (c * 0.80), py = (Double(y) + 0.5 - c) / (c * 0.80)
        if pow(abs(px), 5) + pow(abs(py), 5) > 1 { continue }
        let t = threshold(x, y)
        var col = bg, top = -2.0
        for k in 0..<3 {                                // la hauteur suit sin θ, la profondeur sin 2θ : une vraie tresse
            let a = py * 3.6 + Double(k) * 2 * .pi / 3 + 0.5, slope = 0.44 * 3.6 * cos(a)
            let d = (px - 0.44 * sin(a)) / (1 + slope * slope).squareRoot(), depth = sin(2 * a)
            guard abs(d) < 0.20, depth > top else { continue }
            top = depth
            let u = d / 0.155
            col = abs(u) < 1 && 1.15 - 0.75 * u * u - 0.25 * (u + 1) / 2 + 0.12 * depth > t ? (k == 1 ? orange : ink) : bg
        }
        low[y * N + x] = col
    }
}
var pixels = [UInt8](repeating: 0, count: S * S * 4)
for y in 0..<S {
    for x in 0..<S {
        guard let p = low[(y / scale) * N + (x / scale)] else { continue }
        let i = (y * S + x) * 4
        pixels[i] = UInt8(min(255, p.0 * 255)); pixels[i + 1] = UInt8(min(255, p.1 * 255)); pixels[i + 2] = UInt8(min(255, p.2 * 255)); pixels[i + 3] = 255
    }
}
let ctx = CGContext(data: &pixels, width: S, height: S, bitsPerComponent: 8, bytesPerRow: S * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
