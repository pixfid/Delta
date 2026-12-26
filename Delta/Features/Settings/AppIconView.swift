import SwiftUI

/// The icons the app ships with.
enum AppIcon: String, CaseIterable, Identifiable {
    case vinyl = "Vinyl", triangle = "Triangle", wave = "Wave", city = "City", signal = "Signal", neon = "Neon", disc = "Disc", glint = "Glint"
    var id: String { rawValue }

    /// The icon set's name for the system; the main icon has none.
    var alternateName: String? { self == .vinyl ? nil : "Icon" + rawValue }
    var preview: ImageResource { ImageResource(name: "Preview" + rawValue, bundle: .main) }

    var title: LocalizedStringKey {
        switch self {
        case .vinyl: "Vinyl"
        case .triangle: "Triangle"
        case .wave: "Wave"
        case .city: "City"
        case .signal: "Signal"
        case .neon: "Neon"
        case .disc: "Disc"
        case .glint: "Glint"
        }
    }

    /// The system keeps the choice, so it isn't stored twice.
    @MainActor static var current: AppIcon {
        allCases.first { $0.alternateName == UIApplication.shared.alternateIconName } ?? .vinyl
    }
}

struct AppIconView: View {
    @State private var current = AppIcon.current
    @State private var failure: String?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: Space.s, alignment: .top)], spacing: Space.l) {
                ForEach(AppIcon.allCases) { icon in key(icon) }
            }
            .padding(Space.l)
            if let failure {
                Text(failure).font(.detail).foregroundStyle(.alarm).padding(.horizontal, Space.l)
            }
        }
        .background(.ground)
        .sensoryFeedback(.selection, trigger: current)
        .backBar("App icon")
    }

    private func key(_ icon: AppIcon) -> some View {
        Button { choose(icon) } label: {
            VStack(spacing: Space.s) {
                let shape = RoundedRectangle(cornerRadius: 18, style: .continuous) // as on the Home Screen
                Image(icon.preview).resizable().frame(width: 80, height: 80).clipShape(shape)
                    .overlay { shape.strokeBorder(.rule, lineWidth: 1) } // some are the ground's own colour
                Text(icon.title).font(.detail).foregroundStyle(icon == current ? Color.lamp : .ink)
                Rectangle().fill(.lamp).frame(width: 14, height: 2).opacity(icon == current ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(KeyStyle(kind: .bare))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(icon.title))
        .accessibilityAddTraits(icon == current ? [.isButton, .isSelected] : .isButton)
    }

    private func choose(_ icon: AppIcon) {
        guard icon != current else { return }
        Task {
            do {
                try await UIApplication.shared.setAlternateIconName(icon.alternateName)
                failure = nil
            } catch { failure = error.localizedDescription }
            current = .current
        }
    }
}

#if DEBUG
#Preview("App icon") { PreviewLibrary { NavigationStack { AppIconView() } } }
#endif
