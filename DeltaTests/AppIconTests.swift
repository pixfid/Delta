import Testing
import UIKit
@testable import Delta

@MainActor struct AppIconTests {
    /// An icon missing from the build or the settings' pictures would only show up as a failed choice.
    @Test func everyIconIsInTheAppWithItsPicture() throws {
        let icons = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let alternates = try #require(icons["CFBundleAlternateIcons"] as? [String: Any])
        #expect(Set(alternates.keys) == Set(AppIcon.allCases.compactMap(\.alternateName)))
        for icon in AppIcon.allCases { #expect(UIImage(named: "Preview" + icon.rawValue) != nil, "\(icon)") }
    }
}
