import SwiftUI

struct ShellView: View {
    @Environment(LibrarySession.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var router: Router

    init(router: Router = Router()) { _router = State(initialValue: router) }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                sections
                SharingBar()
                NoticeBar()
                Deck()
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .accessibilityHidden(router.isPlayerOpen)

            if router.isPlayerOpen {
                PlayerView()
                    // It comes in by itself, uncovering the cover.
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .identity, removal: .move(edge: .bottom)))
                    .zIndex(1)
            }
        }
        .providesScreenSize()
        .background(.ground)
        .animation(.panel, value: router.isPlayerOpen)
        .sheet(item: $router.songForPlaylist) { AddToPlaylistView(song: $0) }
        .environment(router)
        .task(id: library.playback.current?.song.artworkID) {
            await library.accent.follow(library.playback.current?.song.artworkID)
        }
        .onChange(of: library.playback.current == nil) { _, isEmpty in
            if isEmpty { router.isPlayerOpen = false }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .inactive { library.playback.setForeground(phase == .active) }
            if phase == .active { Task { await library.downloads.checkPodcasts() } }
            if phase == .background, library.downloads.followsPodcasts { PodcastRefresh.schedule() }
        }
    }

    private var sections: some View {
        ZStack {
            ForEach(Section.allCases, id: \.self) { section in
                if router.visited.contains(section) {
                    let isShown = section == router.section
                    NavigationStack(path: Binding { router.paths[section] ?? [] } set: { router.paths[section] = $0 }) {
                        root(section)
                            .swipesBack()
                            .toolbar(.hidden, for: .navigationBar)
                            .navigationDestination(for: Route.self, destination: destination)
                    }
                    .opacity(isShown ? 1 : 0)
                    .allowsHitTesting(isShown)
                    .accessibilityHidden(!isShown)
                }
            }
        }
    }

    @ViewBuilder private func root(_ section: Section) -> some View {
        switch section {
        case .home: HomeView()
        case .library: LibraryView()
        case .search: SearchView()
        }
    }

    private func destination(_ route: Route) -> some View {
        Group {
            switch route {
            case .album(let id): AlbumView(id: id)
            case .artist(let id): ArtistView(id: id)
            case .playlist(let id): PlaylistView(id: id)
            case .podcast(let id): PodcastView(id: id)
            case .favorites: FavoritesList()
            case .downloads: DownloadsList()
            }
        }
        .backBar()
    }
}

/// One line about something that went wrong; a tap or a few seconds dismiss it.
struct NoticeBar: View {
    @Environment(LibrarySession.self) private var library

    var body: some View {
        if let text = library.playback.problem ?? library.favorites.failure ?? changes?.notice {
            Button(action: dismiss) {
                Text(text)
                    .font(.detail)
                    .foregroundStyle(text == changes?.notice && changes?.hasFailed == false ? Color.ink : .alarm)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: Space.touch, alignment: .leading)
                    .padding(.horizontal, Space.l)
            }
            .buttonStyle(KeyStyle())
            .task(id: text) {
                AccessibilityNotification.Announcement(text).post()
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { dismiss() }
            }
        }
    }

    private func dismiss() {
        library.playback.dismissProblem()
        library.favorites.dismissFailure()
        library.playlists.dismissNotice()
        library.broadcasts.dismissNotice()
    }

    private var changes: ServerChanges? { [library.playlists, library.broadcasts].first { $0.notice != nil } }
}

#if DEBUG
#Preview("App") { PreviewLibrary { ShellView() } }
#Preview("App, dark") { PreviewLibrary { ShellView() }.preferredColorScheme(.dark) }
#Preview("App, large text") { PreviewLibrary { ShellView() }.dynamicTypeSize(.accessibility3) }
#endif
