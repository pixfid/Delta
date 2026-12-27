import SwiftUI

struct HomeContent: Sendable {
    var newest: [Album]
    /// From the server, for a device that has no history of its own yet.
    var recent: [Album]
    var favorites: [Song]
}

struct HomeView: View {
    @Environment(LibrarySession.self) private var library
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(SettingsStore.self) private var settings
    @State private var showsSettings = false
    /// Until then the header stands above the wait or the failure: settings are needed without the server too.
    @State private var isLoaded = false

    var body: some View {
        VStack(spacing: 0) {
            if !isLoaded { header }
            Loadable(id: library.favorites.revision, load: load) { content in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        if !library.downloads.batch.isEmpty {
                            Button { router.show(.downloads, isListed: settings.librarySections.contains(.downloads)) } label: { DownloadingLine(ids: library.downloads.batch) }
                                .buttonStyle(KeyStyle(kind: .bare))
                                .accessibilityHint("Open downloads")
                                .padding(.bottom, Space.m)
                        }
                        if content.newest.isEmpty {
                            EmptyState(title: "The library is empty", message: "Add music to the server’s folders and scan them. Pull down to check again.")
                        } else {
                            if let song = library.playback.current?.song { ResumeBlock(song: song) } else { shuffleKey }
                            recent(content)
                            SectionTitle("New in the library")
                            NewestAlbums(albums: content.newest)
                            favorites(content.favorites)
                        }
                    }
                    .padding(.bottom, Space.xl)
                }
                .onAppear { isLoaded = true }
            }
        }
        .background(.ground)
        .sheet(isPresented: $showsSettings) { SettingsView() }
    }

    private func load() async throws -> HomeContent {
        let repository = library.repository
        async let newest = repository.albums(sort: .newest, genre: nil, offset: 0, count: 7)
        async let favorites = repository.favorites()
        let recent = library.history.songs.isEmpty ? try await repository.albums(sort: .recent, genre: nil, offset: 0, count: 5) : []
        return try await HomeContent(newest: newest, recent: recent, favorites: favorites.songs)
    }

    private var header: some View {
        HStack {
            DeltaMark().fill(.ink).frame(width: 16, height: 20).accessibilityHidden(true)
            if !app.reachability.isOnline {
                Text("No network").font(.detail).foregroundStyle(.alarm).padding(.leading, Space.s)
            }
            Spacer()
            Button { showsSettings = true } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 19, weight: .medium)).foregroundStyle(.inkSoft)
                    .frame(width: Space.touch, height: Space.touch)
            }
            .accessibilityLabel("Settings")
        }
        .padding(.leading, Space.l)
        .padding(.trailing, Space.s)
    }

    private var shuffleKey: some View {
        Button {
            library.fetch { try await $0.randomSongs(count: 500) } then: { library.playback.play($0) }
        } label: {
            HStack(spacing: Space.l) {
                Text("Shuffle the library").font(.display).multilineTextAlignment(.leading).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Image(systemName: "shuffle").font(.system(size: 26, weight: .medium))
            }
            .padding(Space.l)
            .frame(minHeight: 140)
        }
        .buttonStyle(KeyStyle())
        .padding(.top, Space.s)
    }

    @ViewBuilder private func recent(_ content: HomeContent) -> some View {
        let songs = Array(library.history.songs.prefix(5))
        if !songs.isEmpty {
            SectionTitle("Recently played")
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                SongRow(song: song) { library.playback.play(songs, startAt: index) }
            }
        } else if !content.recent.isEmpty {
            SectionTitle("Recently played")
            ForEach(content.recent) { AlbumRow(album: $0) }
        }
    }

    @ViewBuilder private func favorites(_ songs: [Song]) -> some View {
        if !songs.isEmpty {
            SectionTitle("Favorites")
            HStack(spacing: 1) {
                Button { router.show(.favorites, isListed: settings.librarySections.contains(.favorites)) } label: {
                    Text("\(songs.count) songs").font(.label).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading).padding(.leading, Space.l)
                }
                .buttonStyle(KeyStyle())
                Button { library.playback.play(songs, shuffled: true) } label: {
                    Image(systemName: "shuffle").font(.system(size: 19, weight: .medium)).frame(width: 72, height: 60)
                }
                .buttonStyle(KeyStyle())
                .accessibilityLabel("Shuffle favorites")
            }
        }
    }
}

/// Where you stopped: the cover runs off the right edge, the words stand beside it.
private struct ResumeBlock: View {
    let song: Song
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m)) : AnyLayout(HStackLayout(alignment: .bottom, spacing: Space.l))
        layout {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(library.playback.isActive ? "Now playing" : "Continue").font(.detail).foregroundStyle(.inkSoft)
                Text(song.title).font(.heading).foregroundStyle(.ink).lineLimit(4).minimumScaleFactor(0.7)
                if let artist = song.artist { Text(artist).font(.detail).foregroundStyle(.inkSoft).lineLimit(2) }
                PlayPauseButton(size: 26, tint: .ground)
                    .frame(width: 84, height: 60)
                    .background(.ink)
                    .padding(.top, Space.m)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, Space.l)
            Button { router.isPlayerOpen = true } label: {
                Artwork(id: song.artworkID, side: 230).aspectRatio(1, contentMode: .fit)
            }
            .buttonStyle(.plain)
            .shareOfScreen(0.58)
            .accessibilityLabel("Opens the player")
        }
        .padding(.top, Space.s)
    }
}

/// The newest album large, the rest three abreast.
private struct NewestAlbums: View {
    let albums: [Album]
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let first = albums.first {
                button(first) {
                    HStack(alignment: .top, spacing: Space.m) {
                        Artwork(id: first.artworkID, side: 260).aspectRatio(1, contentMode: .fit)
                            .shareOfScreen(0.62)
                        caption(first, title: .label, lines: 5)
                    }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2, alignment: .top), count: 3), spacing: Space.l) {
                ForEach(albums.dropFirst()) { album in
                    button(album) {
                        VStack(alignment: .leading, spacing: Space.s) {
                            Artwork(id: album.artworkID, side: 130).aspectRatio(1, contentMode: .fit)
                            caption(album, title: .footnote.weight(.medium), lines: 2).padding(.leading, Space.s)
                        }
                    }
                }
            }
        }
    }

    private func button(_ album: Album, @ViewBuilder label: () -> some View) -> some View {
        Button { router.open(.album(album.id)) } label: { label().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .contextMenu { AlbumMenu(album: album) }
            .accessibilityElement(children: .combine)
    }

    private func caption(_ album: Album, title: Font, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(album.name).font(title).foregroundStyle(.ink).lineLimit(lines)
            if let artist = album.artist { Text(artist).font(.footnote).foregroundStyle(.inkSoft).lineLimit(lines) }
        }
        .multilineTextAlignment(.leading)
        .padding(.trailing, Space.s)
    }
}

#if DEBUG
#Preview("Home") { PreviewLibrary { HomeView() } }
#Preview("Home, server unreachable") { PreviewLibrary(playing: false, repository: PreviewRepository(fails: true)) { HomeView() } }
#endif
