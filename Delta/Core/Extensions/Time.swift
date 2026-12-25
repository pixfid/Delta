import Foundation

enum TimeText {
    /// 3:07, 1:02:45.
    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// "48 min", "1 hr, 12 min" in the user's language.
    static func length(_ seconds: Int) -> String {
        let value = Duration.seconds(max(seconds, 60))
        return value.formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, fractionalPart: .hide(rounded: .down)))
    }

    /// Words instead of digits and colons, for VoiceOver.
    static func spoken(_ seconds: Double) -> String {
        Duration.seconds(seconds.isFinite ? Int(max(seconds, 0)) : 0)
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
