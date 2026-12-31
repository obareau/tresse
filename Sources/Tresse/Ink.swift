import AppKit

/// L'encre et les pièces de la machine.
enum Ink {
    static func c(_ h: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
    }
    static let black = c(0x0A0A0A), paper = c(0xE8E4DC), orange = c(0xF97316), tray = c(0x161412), cap = c(0x2A2725), cap2 = c(0x393531), edge = c(0x47423D), slot = c(0x0E0C0B)
    private static var fonts: [String: NSFont] = [:]
    static func text(_ s: String, _ size: CGFloat, _ color: NSColor, bold: Bool = false, kern: CGFloat = 0) -> NSAttributedString {
        let key = "\(bold)\(size)", f = fonts[key] ?? NSFont(name: bold ? "Menlo-Bold" : "Menlo", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        fonts[key] = f
        return NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: color, .kern: kern])
    }
    static func center(_ t: NSAttributedString, _ x: CGFloat, _ y: CGFloat) { let s = t.size(); t.draw(at: CGPoint(x: x - s.width / 2, y: y - s.height / 2)) }
    static func round(_ r: CGRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }
    static func line(_ a: CGPoint, _ b: CGPoint, _ w: CGFloat, _ c: NSColor) { let p = NSBezierPath(); p.move(to: a); p.line(to: b); p.lineWidth = w; c.setStroke(); p.stroke() }

    static func tray(_ r: CGRect, _ radius: CGFloat) {
        c(0xFFFDF8, 0.9).setFill(); round(r.offsetBy(dx: 0, dy: 2), radius).fill()
        tray.setFill(); round(r, radius).fill()
    }
    /// Une touche : elle s'enfonce de deux points.
    @discardableResult static func key(_ r: CGRect, _ radius: CGFloat, down: Bool, _ fill: NSColor) -> CGRect {
        slot.setFill(); round(r.offsetBy(dx: 0, dy: 3), radius).fill()
        let top = down ? r.offsetBy(dx: 0, dy: 2) : r
        fill.setFill(); round(top, radius).fill()
        edge.setStroke(); let l = round(top.insetBy(dx: 0.5, dy: 0.5), radius); l.lineWidth = 1; l.stroke()
        return top
    }
    static func image(_ i: CGImage, _ r: CGRect, _ g: CGContext, smooth: Bool) {
        g.saveGState()
        g.interpolationQuality = smooth ? .high : .none
        g.translateBy(x: r.minX, y: r.maxY); g.scaleBy(x: 1, y: -1)
        g.draw(i, in: CGRect(origin: .zero, size: r.size))
        g.restoreGState()
    }
    static let bayer: [Double] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
    /// Des points en trame, un pour deux, là où `f` dépasse le seuil.
    static func dither(_ size: CGSize, _ rgb: UInt32, _ f: (Double, Double) -> Double) -> CGImage? {
        let w = Int(size.width / 2), h = Int(size.height / 2)
        var d = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h { for x in 0..<w where f(Double(x) / Double(w), Double(y) / Double(h)) > (bayer[(y & 3) * 4 + (x & 3)] + 0.5) / 16 {
            let i = (y * w + x) * 4
            d[i] = UInt8(rgb >> 16 & 255); d[i + 1] = UInt8(rgb >> 8 & 255); d[i + 2] = UInt8(rgb & 255); d[i + 3] = 255
        } }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: CGDataProvider(data: Data(d) as CFData)!,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
    /// Une matière trouée selon la chance qu'a un pas de sonner.
    static func sieve(_ chance: Int, _ c: NSColor) -> NSColor {
        if chance >= 100 { return c }
        let n = 8, i = NSImage(size: CGSize(width: n, height: n), flipped: true) { _ in
            c.setFill()
            for y in 0..<4 { for x in 0..<4 where Double(max(8, chance)) / 100 > (bayer[y * 4 + x] + 0.5) / 16 { CGRect(x: 2 * x, y: 2 * y, width: 2, height: 2).fill() } }
            return true
        }
        return NSColor(patternImage: i)
    }
}
