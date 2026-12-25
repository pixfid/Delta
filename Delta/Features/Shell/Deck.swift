import SwiftUI

/// The bottom of every screen: progress, what is playing, and the three
/// sections, in one plate instead of a tab bar with a player floating above.
struct Deck: View {
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        VStack(spacing: 0) {
            if let song = library.playback.current?.song {
                ScaleSeam(clock: library.playback.clock, tint: library.accent.color)
                nowPlaying(song)
            }
            navigation
        }
        .background(Color.plate.ignoresSafeArea(edges: .bottom))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(.panel, value: library.playback.current == nil)
    }

    private func nowPlaying(_ song: Song) -> some View {
        HStack(spacing: 0) {
            Button { router.isPlayerOpen = true } label: {
                HStack(spacing: Space.m) {
                    Artwork(id: song.artworkID, side: 60).frame(width: 60, height: 60)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title).font(.row.weight(.medium)).foregroundStyle(.ink)
                        Text(library.playback.byline ?? song.album ?? "").font(.detail).foregroundStyle(.inkSoft)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Now playing: \(song.title), \(library.playback.byline ?? "")")
            .accessibilityHint("Opens the player")
            PlayPauseButton(size: 22, tint: library.accent.color).frame(width: 64, height: 60)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { value in
            if value.translation.height < -30 { router.isPlayerOpen = true }
        })
    }

    private var navigation: some View {
        HStack(spacing: 0) {
            ForEach(Section.allCases, id: \.self) { section in
                let isOn = router.section == section
                Button { router.select(section) } label: {
                    VStack(spacing: 5) {
                        Text(title(section)).font(.label).lineLimit(1).minimumScaleFactor(0.6)
                        Rectangle().fill(.lamp).frame(width: 14, height: 2).opacity(isOn ? 1 : 0)
                    }
                    .foregroundStyle(isOn ? Color.ink : .inkSoft)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, Space.s)
        .accessibilityElement(children: .contain)
    }

    private func title(_ section: Section) -> LocalizedStringKey {
        switch section {
        case .home: "Home"
        case .library: "Library"
        case .search: "Search"
        }
    }
}

struct PlayPauseButton: View {
    let size: CGFloat
    let tint: Color
    @Environment(LibrarySession.self) private var library

    var body: some View {
        let playback = library.playback
        Button { playback.togglePlay() } label: {
            ZStack {
                if playback.status == .loading || playback.status == .reconnecting {
                    ProgressView().tint(tint)
                } else {
                    Image(systemName: playback.isActive ? "pause.fill" : "play.fill")
                        .font(.system(size: size))
                        .foregroundStyle(tint)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(KeyStyle(kind: .bare))
        .sensoryFeedback(.impact(weight: .light), trigger: playback.isActive)
        .accessibilityLabel(playback.isActive ? "Pause" : "Play")
    }
}
