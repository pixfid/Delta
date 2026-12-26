import Foundation
import Observation
import SwiftUI

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

@MainActor @Observable
final class SettingsStore {
    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    var wifiQuality: AudioQuality { didSet { defaults.set(wifiQuality.rawValue, forKey: "wifiQuality") } }
    var cellularQuality: AudioQuality { didSet { defaults.set(cellularQuality.rawValue, forKey: "cellularQuality") } }
    var leveling: Leveling { didSet { defaults.set(leveling.rawValue, forKey: "leveling") } }
    var downloadQuality: AudioQuality { didSet { defaults.set(downloadQuality.rawValue, forKey: "downloadQuality") } }
    var downloadsOnCellular: Bool { didSet { defaults.set(downloadsOnCellular, forKey: "downloadsOnCellular") } }
    /// Megabytes of covers kept on disk.
    var artworkLimit: Int { didSet { defaults.set(artworkLimit, forKey: "artworkLimit") } }

    /// Every section of the library in the user's order, the hidden ones too: they come back in their place.
    var libraryOrder: [LibraryCategory] { didSet { defaults.set(libraryOrder.map(\.rawValue), forKey: "libraryOrder") } }
    private(set) var hiddenSections: Set<LibraryCategory> { didSet { defaults.set(hiddenSections.map(\.rawValue), forKey: "hiddenSections") } }
    var librarySections: [LibraryCategory] { libraryOrder.filter { !hiddenSections.contains($0) } }

    /// The last section stays: an empty library would have nothing to show.
    func setSection(_ section: LibraryCategory, shown: Bool) {
        if shown { hiddenSections.remove(section) } else if librarySections != [section] { hiddenSections.insert(section) }
    }

    static let artworkLimits = [100, 250, 500]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: "appearance").flatMap(Appearance.init) ?? .system
        wifiQuality = defaults.string(forKey: "wifiQuality").flatMap(AudioQuality.init) ?? .original
        cellularQuality = defaults.string(forKey: "cellularQuality").flatMap(AudioQuality.init) ?? .high
        leveling = defaults.string(forKey: "leveling").flatMap(Leveling.init) ?? .off
        downloadQuality = defaults.string(forKey: "downloadQuality").flatMap(AudioQuality.init) ?? .original
        downloadsOnCellular = defaults.bool(forKey: "downloadsOnCellular")
        artworkLimit = defaults.object(forKey: "artworkLimit") as? Int ?? 250
        let order = (defaults.stringArray(forKey: "libraryOrder") ?? []).compactMap(LibraryCategory.init)
        // Sections a later version brings go to the end, shown.
        libraryOrder = order + LibraryCategory.allCases.filter { !order.contains($0) }
        hiddenSections = Set((defaults.stringArray(forKey: "hiddenSections") ?? []).compactMap(LibraryCategory.init))
    }
}
