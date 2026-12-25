import UIKit

/// A colour as numbers, so contrast can be computed and tested.
struct RGB: Hashable, Sendable {
    var r: Double, g: Double, b: Double

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    init(_ hex: UInt32) {
        self.init(r: Double(hex >> 16 & 0xFF) / 255, g: Double(hex >> 8 & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
    }

    var uiColor: UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }

    /// WCAG relative luminance.
    var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    func contrast(with other: RGB) -> Double {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    var hsv: (h: Double, s: Double, v: Double) {
        let high = max(r, g, b), delta = high - min(r, g, b)
        guard delta > 0 else { return (0, 0, high) }
        let sector = high == r ? (g - b) / delta : high == g ? (b - r) / delta + 2 : (r - g) / delta + 4
        return ((sector < 0 ? sector + 6 : sector) / 6, delta / high, high)
    }

    func mixed(with other: RGB, _ amount: Double) -> RGB {
        RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }

    /// The same hue moved toward black or white until it reads on all of `backgrounds`.
    func readable(on backgrounds: [RGB], ratio: Double = 4.5) -> RGB {
        let isDark = (backgrounds.first?.luminance ?? 0) < 0.18
        let end = isDark ? RGB(0xFFFFFF) : RGB(0x000000)
        for step in 0...20 {
            let candidate = mixed(with: end, Double(step) / 20)
            if backgrounds.allSatisfy({ candidate.contrast(with: $0) >= ratio }) { return candidate }
        }
        return end
    }
}
