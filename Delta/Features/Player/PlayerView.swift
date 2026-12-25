import AVKit
import SwiftUI

struct PlayerView: View {
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.screenSize) private var screen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isArriving = true
    @State private var scrub: Double?
    @State private var showsQueue = false
    @State private var pull: CGFloat = 0
    @State private var width: CGFloat = 393

    var body: some View {
        let playback = library.playback
        // Opening: the window rises, the cover already stands in its place and is
        // uncovered from below. 120 is more than any safe areas.
        let below = isArriving && !reduceMotion ? screen.height + 120 : 0
        VStack(spacing: 0) {
            if let song = playback.current?.song {
                // The cover gives way: on a small screen or with large type the
                // controls keep their size and the picture is cropped.
                Artwork(id: song.artworkID, side: 393, shift: -below)
                    .frame(maxWidth: .infinity, minHeight: 90, maxHeight: width)
                    .layoutPriority(-1)
                Spacer(minLength: Space.m)
                names(song)
                Spacer(minLength: Space.m)
                Scale(clock: playback.clock, tint: library.accent.color, isLive: playback.isLive, scrub: $scrub) { playback.seek(to: $0) }
                PlayerTimes(clock: playback.clock, scrub: scrub, status: playback.status, isLive: playback.isLive, isLossless: playback.isLossless, streamFormat: playback.streamFormat)
                Spacer(minLength: Space.m)
                transport
                options
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { GeometryReader { proxy in Color.clear.onChange(of: proxy.size.width, initial: true) { width = $1 } } }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar() }
        // Moves as one piece: otherwise the names part from the rest. The background
        // stays outside: a group doesn't reach under the status bar.
        .geometryGroup()
        .background(Color.ground.ignoresSafeArea())
        .offset(y: pull + below)
        // Only once the starting place has been drawn: begun together with the first
        // frame, the first opening after the background moved the cover with the window.
        .task {
            await FrameTicks.wait(2)
            withAnimation(.panel) { isArriving = false }
        }
        .gesture(DragGesture(minimumDistance: 16).onChanged { value in
            pull = max(value.translation.height, 0)
        }.onEnded { value in
            if value.translation.height > 120 || value.predictedEndTranslation.height > 400 {
                router.isPlayerOpen = false
            } else {
                withAnimation(.panel) { pull = 0 }
            }
        })
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { router.isPlayerOpen = false }
        .sheet(isPresented: $showsQueue) { QueueView() }
    }

    private func names(_ song: Song) -> some View {
        HStack(alignment: .top, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Button { if let id = song.albumID { router.open(song.kind == .episode ? .podcast(id) : .album(id)) } } label: {
                    Text(song.title).font(.heading).foregroundStyle(.ink).lineLimit(2).minimumScaleFactor(0.75).multilineTextAlignment(.leading)
                }
                .accessibilityHint(song.albumID == nil ? Text(verbatim: "") : song.kind == .episode ? Text("Opens the podcast") : Text("Opens the album"))
                ArtistNames(name: library.playback.byline ?? "", id: song.artistID, artists: song.artists, color: .inkSoft)
                    .font(.row).lineLimit(song.artists == nil && song.kind != .station ? 1 : 2).frame(minHeight: 30, alignment: .top)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            if song.kind == .music { FavoriteButton(id: song.id, kind: .song, loaded: song.isStarred) }
        }
        .padding(.leading, Space.l)
        .padding(.trailing, Space.s)
    }

    private var transport: some View {
        let playback = library.playback
        return HStack(spacing: 1) {
            key("backward.end.fill", "Previous") { playback.previous() }
            PlayPauseButton(size: 30, tint: .ground)
                .background(.ink)
                .frame(width: width * 0.44)
            key("forward.end.fill", "Next") { playback.next() }
        }
        .frame(height: 78)
    }

    private func key(_ icon: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 22)).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(KeyStyle())
        .accessibilityLabel(title)
    }

    private var options: some View {
        let playback = library.playback, tint = library.accent.color
        return HStack(spacing: 0) {
            ToggleKey(icon: "chevron.down", title: "Close the player", isOn: false, tint: tint) { router.isPlayerOpen = false }
            ToggleKey(icon: "shuffle", title: "Shuffle", isOn: playback.queue.isShuffled, tint: tint) { playback.toggleShuffle() }
            ToggleKey(icon: playback.queue.repeatMode == .one ? "repeat.1" : "repeat", title: "Repeat", isOn: playback.queue.repeatMode != .off, tint: tint) {
                playback.cycleRepeat()
            }
            .accessibilityValue(repeatTitle)
            RoutePicker(tint: tint).frame(width: 32, height: 32).offset(y: -4).frame(maxWidth: .infinity, minHeight: 52)
            ToggleKey(icon: "list.bullet", title: "Queue", isOn: false, tint: tint) { showsQueue = true }
        }
        .padding(.horizontal, Space.s)
        .padding(.vertical, Space.xs)
    }

    private var repeatTitle: LocalizedStringKey {
        switch library.playback.queue.repeatMode {
        case .off: "Off"
        case .all: "All"
        case .one: "One song"
        }
    }
}

/// Apart from the player: these digits change twice a second.
private struct PlayerTimes: View {
    let clock: PlaybackClock
    let scrub: Double?
    let status: PlaybackController.Status
    let isLive: Bool
    let isLossless: Bool?
    let streamFormat: String?

    var body: some View {
        let position = scrub ?? clock.position
        HStack {
            Text(TimeText.clock(position)).foregroundStyle(.ink).accessibilityHidden(true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                switch status {
                case .reconnecting: Text("Reconnecting…").foregroundStyle(.alarm)
                case .failed: Text("Not playing").foregroundStyle(.alarm)
                default:
                    // Said the same way in every language.
                    if let isLossless {
                        Text(verbatim: isLossless ? "Lossless" : "Lossy")
                            .font(.footnote.weight(.medium).width(.expanded))
                            .foregroundStyle(isLossless ? Color.ink : .inkSoft)
                    } else if let streamFormat {
                        Text(verbatim: streamFormat)
                            .font(.footnote.weight(.medium).width(.expanded))
                            .foregroundStyle(.inkSoft)
                    }
                }
            }
            .layoutPriority(1) // the sides share the rest equally: it stands under the needle
            Group {
                if isLive {
                    Text("Live")
                } else {
                    Text(verbatim: "−" + TimeText.clock(max(clock.duration - position, 0))).accessibilityHidden(true)
                }
            }
            .foregroundStyle(.inkSoft)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .font(.digits)
        .padding(.horizontal, Space.l)
    }
}

/// The system's own AirPlay button.
private struct RoutePicker: UIViewRepresentable {
    let tint: Color

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = UIColor(.inkSoft)
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) { view.activeTintColor = UIColor(tint) }
}

#if DEBUG
#Preview("Player") { PreviewLibrary { PlayerView() } }
#Preview("Player, dark") { PreviewLibrary { PlayerView() }.preferredColorScheme(.dark) }
#endif
