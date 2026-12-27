import SwiftUI

extension EnvironmentValues {
    /// Whether swiping a song queues it; its menu does the same everywhere.
    @Entry var songsSwipe = true
}

struct SongRow: View {
    enum Lead { case artwork, number }
    let song: Song
    var lead: Lead = .artwork
    var showsArtist = true
    let play: () -> Void

    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.songsSwipe) private var songsSwipe

    var body: some View {
        let isCurrent = library.playback.current?.song.id == song.id
        let isStarred = library.favorites.contains(song.id, loaded: song.isStarred)
        Button(action: play) {
            HStack(spacing: Space.m) {
                leading(isCurrent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.row).foregroundStyle(isCurrent ? Color.lamp : .ink)
                    if showsArtist, let artist = song.artist { Text(artist).font(.detail).foregroundStyle(.inkSoft) }
                }
                .lineLimit(1)
                Spacer(minLength: Space.s)
                DownloadMark(id: song.id)
                if isStarred { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.inkSoft) }
                Text(TimeText.clock(Double(song.duration))).font(.digits).foregroundStyle(.inkSoft)
            }
            .padding(.horizontal, Space.l)
            .frame(minHeight: lead == .artwork ? 60 : 52)
        }
        .buttonStyle(KeyStyle(kind: .bare))
        .contextMenu { SongMenu(song: song) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [song.title, song.artist, TimeText.spoken(Double(song.duration)),
                                                     downloadState].compactMap(\.self).joined(separator: ", ")))
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { play() }
        .accessibilityAction(named: "Play next") { library.playback.playNext([song]) }
        .accessibilityAction(named: "Add to queue") { library.playback.append([song]) }
        .accessibilityAction(named: isStarred ? "Remove from favorites" : "Add to favorites") {
            library.favorites.toggle(song.id, kind: .song, loaded: song.isStarred)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if songsSwipe {
                Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { library.playback.playNext([song]) }.tint(.lamp)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if songsSwipe {
                Button("Add to queue", systemImage: "text.append") { library.playback.append([song]) }.tint(.inkSoft)
            }
        }
    }

    private var downloadState: String? {
        let downloads = library.downloads
        return downloads.contains(song) ? String(localized: "Downloaded") : downloads.active.contains(song.id) ? String(localized: "Downloading") : nil
    }

    @ViewBuilder private func leading(_ isCurrent: Bool) -> some View {
        switch lead {
        case .artwork:
            Artwork(id: song.artworkID, side: 44).frame(width: 44, height: 44)
        case .number:
            ZStack {
                if isCurrent {
                    DeltaMark().fill(.lamp).frame(width: 10, height: 12)
                } else {
                    Text(song.track.map(String.init) ?? "–").font(.digits).foregroundStyle(.inkSoft)
                }
            }
            .frame(width: 28, alignment: .leading)
        }
    }
}

/// Whether a song is on the iPhone, or how far it is. Apart from the row: the number changes many times a second.
struct DownloadMark: View {
    let id: String
    @Environment(LibrarySession.self) private var library

    var body: some View {
        let downloads = library.downloads
        if downloads.files[id] != nil {
            Image(systemName: "arrow.down").font(.caption2.weight(.semibold)).foregroundStyle(.inkSoft)
        } else if downloads.failed.contains(id) {
            Image(systemName: "exclamationmark").font(.caption2.weight(.semibold)).foregroundStyle(.alarm)
        } else if let progress = downloads.progress[id] {
            Text(verbatim: progress.text).font(.digits).foregroundStyle(.lamp)
        } else if downloads.active.contains(id) {
            Image(systemName: "ellipsis").font(.caption2.weight(.semibold)).foregroundStyle(.lamp)
        }
    }
}

struct SongMenu: View {
    let song: Song
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        let isStarred = library.favorites.contains(song.id, loaded: song.isStarred)
        Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { library.playback.playNext([song]) }
        Button("Add to queue", systemImage: "text.append") { library.playback.append([song]) }
        Button(isStarred ? "Remove from favorites" : "Add to favorites", systemImage: isStarred ? "star.slash" : "star") {
            library.favorites.toggle(song.id, kind: .song, loaded: song.isStarred)
        }
        SongKeepingMenu(song: song)
        if let id = song.albumID { Button("Go to album", systemImage: "square.stack") { router.open(.album(id)) } }
        GoToArtist(id: song.artistID, artists: song.artists)
    }
}

/// The part of the menu the player shows as well: the rest is on its screen already.
struct SongKeepingMenu: View {
    let song: Song
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        Button("Add to playlist…", systemImage: "music.note.list") { router.songForPlaylist = song }
        if library.downloads.isSingle(song) {
            Button(library.downloads.active.contains(song.id) ? "Cancel the download" : "Remove from iPhone", systemImage: "trash") { library.downloads.remove(song) }
        } else if !library.downloads.contains(song) {
            Button("Download", systemImage: "arrow.down") { library.downloads.add(song) }
        }
        Button("Share the file", systemImage: "square.and.arrow.up") { library.share(song) }
    }
}

/// The menu line leading to the artist, or to a choice of them.
private struct GoToArtist: View {
    let id: String?
    let artists: [ArtistLink]?
    @Environment(Router.self) private var router

    var body: some View {
        if let artists {
            Menu("Go to artist", systemImage: "person") {
                ForEach(artists) { artist in Button(artist.name) { router.open(.artist(artist.id)) } }
            }
        } else if let id {
            Button("Go to artist", systemImage: "person") { router.open(.artist(id)) }
        }
    }
}

/// The artist under a title; several are links of their own in one line of text.
struct ArtistNames: View {
    let name: String
    let id: String?
    let artists: [ArtistLink]?
    let color: Color
    @Environment(Router.self) private var router

    var body: some View {
        if let artists {
            Text(links(artists))
                .environment(\.openURL, OpenURLAction { url in
                    guard let index = Int(url.lastPathComponent), artists.indices.contains(index) else { return .discarded }
                    router.open(.artist(artists[index].id))
                    return .handled
                })
        } else {
            Button { if let id { router.open(.artist(id)) } } label: { Text(name).foregroundStyle(color) }
                .buttonStyle(.plain)
                .allowsHitTesting(id != nil)
                .accessibilityHint(id == nil ? Text(verbatim: "") : Text("Opens the artist"))
        }
    }

    private func links(_ artists: [ArtistLink]) -> AttributedString {
        artists.enumerated().reduce(into: AttributedString()) { text, item in
            var name = AttributedString(item.element.name)
            name.link = URL(string: "artist:/\(item.offset)")
            name.foregroundColor = color
            var comma = AttributedString(", ")
            comma.foregroundColor = .inkSoft
            text += (item.offset > 0 ? comma : AttributedString()) + name
        }
    }
}

/// An album, artist, playlist, station or podcast in a dense list, its cover placed as a song's.
struct EntryRow: View {
    let artworkID: String?
    let title: String
    let detail: String
    var isCurrent = false
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.m) {
                Artwork(id: artworkID, side: 44).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.row.weight(.medium)).foregroundStyle(isCurrent ? Color.lamp : .ink)
                    if !detail.isEmpty { Text(detail).font(.detail).foregroundStyle(.inkSoft) }
                }
                .lineLimit(1)
                Spacer(minLength: Space.s)
            }
            .padding(.horizontal, Space.l)
            .frame(minHeight: 60)
        }
        .buttonStyle(KeyStyle(kind: .bare))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

struct AlbumRow: View {
    let album: Album
    var showsArtist = true
    var onOpen: () -> Void = {}
    @Environment(Router.self) private var router

    var body: some View {
        let parts = [showsArtist ? album.artist : nil, album.year.map(String.init)]
        EntryRow(artworkID: album.artworkID, title: album.name, detail: parts.compactMap(\.self).joined(separator: " · ")) {
            onOpen()
            router.open(.album(album.id))
        }
        .contextMenu { AlbumMenu(album: album) }
    }
}

struct AlbumMenu: View {
    let album: Album
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        let isStarred = library.favorites.contains(album.id, loaded: album.isStarred)
        Button("Play", systemImage: "play") { withSongs { library.playback.play($0) } }
        Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { withSongs { library.playback.playNext($0) } }
        Button("Add to queue", systemImage: "text.append") { withSongs { library.playback.append($0) } }
        Button(isStarred ? "Remove from favorites" : "Add to favorites", systemImage: isStarred ? "star.slash" : "star") {
            library.favorites.toggle(album.id, kind: .album, loaded: album.isStarred)
        }
        GoToArtist(id: album.artistID, artists: album.artists)
    }

    private func withSongs(_ action: @escaping @MainActor ([Song]) -> Void) {
        library.fetch { try await $0.album(id: album.id).songs } then: { action($0) }
    }
}

struct ArtistRow: View {
    let artist: Artist
    var onOpen: () -> Void = {}
    @Environment(Router.self) private var router

    var body: some View {
        EntryRow(artworkID: artist.artworkID, title: artist.name, detail: String(localized: "\(artist.albumCount) albums")) {
            onOpen()
            router.open(.artist(artist.id))
        }
    }
}

extension View {
    /// Flush rows on the ground colour, in the system's recycling list.
    func plainRow() -> some View {
        listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.ground)
    }

    func plainList() -> some View {
        listStyle(.plain).scrollContentBackground(.hidden).background(.ground).environment(\.defaultMinListRowHeight, 1)
    }
}

#if DEBUG
#Preview("Rows") {
    PreviewLibrary {
        List {
            ForEach(PreviewRepository.songs) { SongRow(song: $0) {}.plainRow() }
            ForEach(PreviewRepository.albums) { AlbumRow(album: $0).plainRow() }
        }
        .plainList()
    }
}
#endif
