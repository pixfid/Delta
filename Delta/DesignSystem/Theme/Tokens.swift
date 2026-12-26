import SwiftUI
import UIKit

// Values and reasons: docs/DESIGN.md.

extension RGB {
    static let ground = (light: RGB(0xDDE1E3), dark: RGB(0x1A1E22))
    static let plate = (light: RGB(0xEBEEEF), dark: RGB(0x252A2F))
    static let ink = (light: RGB(0x14191C), dark: RGB(0xE8ECEE))
    static let inkSoft = (light: RGB(0x4C565C), dark: RGB(0xA3AEB5))
    static let rule = (light: RGB(0xB4BCC0), dark: RGB(0x3D454B))
    static let lamp = (light: RGB(0x0A5C9E), dark: RGB(0x74C4F0))
    static let alarm = (light: RGB(0xA82A1E), dark: RGB(0xFF9385))
}

extension Color {
    init(_ pair: (light: RGB, dark: RGB)) {
        let light = pair.light.uiColor, dark = pair.dark.uiColor
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

extension ShapeStyle where Self == Color {
    static var ground: Color { Color(RGB.ground) }
    static var plate: Color { Color(RGB.plate) }
    static var ink: Color { Color(RGB.ink) }
    static var inkSoft: Color { Color(RGB.inkSoft) }
    static var rule: Color { Color(RGB.rule) }
    static var lamp: Color { Color(RGB.lamp) }
    static var alarm: Color { Color(RGB.alarm) }
}

extension Font {
    /// Engraved panel lettering: wide San Francisco, for names and headings.
    static let display = Font.system(.largeTitle, weight: .semibold).width(.expanded)
    static let heading = Font.system(.title2, weight: .semibold).width(.expanded)
    static let label = Font.system(.subheadline, weight: .medium).width(.expanded)
    static let row = Font.system(.body)
    static let detail = Font.system(.subheadline)
    static let digits = Font.system(.subheadline).monospacedDigit()
}

/// San Francisco has no Korean, Chinese or Japanese. iOS opens the fonts that do at the first such title,
/// reading them from storage on the main thread: 0.3 s of a stopped list on an iPhone 13 Pro.
/// Laying out one glyph of each in every face used for names opens them beforehand.
enum FallbackFonts {
    static func warm() async {
        await Task.detached(priority: .utility) {
            let body = UIFont.preferredFont(forTextStyle: .body).pointSize
            let faces: [UIFont] = [
                .systemFont(ofSize: body),
                .systemFont(ofSize: body, weight: .medium),
                .systemFont(ofSize: body, weight: .medium, width: .expanded),
                .systemFont(ofSize: body, weight: .semibold, width: .expanded),
            ]
            for face in faces { _ = NSAttributedString(string: "가漢あ", attributes: [.font: face]).size() }
        }.value
    }
}

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 20
    static let xl: CGFloat = 32
    /// Smallest comfortable touch target.
    static let touch: CGFloat = 44
}

extension Animation {
    static let key = Animation.easeOut(duration: 0.18)
    static let panel = Animation.smooth(duration: 0.32)
}
