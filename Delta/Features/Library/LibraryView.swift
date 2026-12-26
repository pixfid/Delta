import SwiftUI

struct LibraryView: View {
    @Environment(Router.self) private var router
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var router = router
        let sections = settings.librarySections
        VStack(spacing: 0) {
            WordPicker(values: sections, selection: $router.libraryCategory) { $0.title }
                .padding(.vertical, Space.s)
            LibraryPages(sections: sections, selection: $router.libraryCategory)
                .id(sections) // another order is another row of pages
                .environment(\.songsSwipe, false) // a swipe turns the page here
        }
        .background(.ground)
        .onChange(of: sections, initial: true) {
            if !sections.contains(router.libraryCategory), let first = sections.first { router.libraryCategory = first }
        }
    }
}

extension LibraryCategory {
    var title: LocalizedStringKey {
        switch self {
        case .albums: "Albums"
        case .artists: "Artists"
        case .songs: "Songs"
        case .playlists: "Playlists"
        case .favorites: "Favorites"
        case .radio: "Radio"
        case .podcasts: "Podcasts"
        case .downloads: "Downloads"
        }
    }
}

/// Which sections the library shows, and in what order.
struct LibrarySectionsView: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        List {
            SwiftUI.Section {
                ForEach(settings.libraryOrder, id: \.self) { section in
                    let isShown = settings.librarySections.contains(section)
                    Toggle(isOn: Binding { isShown } set: { settings.setSection(section, shown: $0) }) {
                        Text(section.title).foregroundStyle(isShown ? Color.ink : .inkSoft)
                    }
                    .disabled(settings.librarySections == [section])
                }
                .onMove { settings.libraryOrder.move(fromOffsets: $0, toOffset: $1) }
                .listRowBackground(Color.plate)
            } footer: { Text("Drag a section to move it. A hidden one keeps its place.") }
        }
        .listStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(.ground)
        .tint(.lamp)
        .environment(\.editMode, .constant(.active))
        .backBar("Library sections")
    }
}

/// Not a `TabView`: that one throws away the pages it has left.
private struct LibraryPages: View {
    let sections: [LibraryCategory]
    @Binding var selection: LibraryCategory
    @Environment(\.screenSize) private var screen
    /// Sections built so far; they stay, each with its place in the list.
    @State private var built: Set<LibraryCategory> = []
    @State private var hasAppeared = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(sections, id: \.self) { category in
                    Group {
                        if built.contains(category) { page(category) } else { Color.clear }
                    }
                    .frame(width: screen.width)
                    // A container of its own, or "not hidden" would reach what the page hides itself.
                    .accessibilityElement(children: .contain)
                    .accessibilityHidden(category != selection)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        // A position given before the first layout is ignored, only a change scrolls.
        .scrollPosition(id: Binding { hasAppeared ? selection : nil } set: { if let new = $0 { selection = new } })
        .onAppear { hasAppeared = true }
        .onChange(of: selection, initial: true) { _, category in
            // The neighbours too: they show as soon as a swipe begins.
            guard let index = sections.firstIndex(of: category) else { return }
            built.formUnion(sections[max(index - 1, 0)...min(index + 1, sections.count - 1)])
        }
    }

    @ViewBuilder private func page(_ category: LibraryCategory) -> some View {
        switch category {
        case .albums: AlbumsList()
        case .artists: ArtistsList()
        case .songs: SongsList()
        case .playlists: PlaylistsList()
        case .favorites: FavoritesList()
        case .radio: StationsList()
        case .podcasts: PodcastsList()
        case .downloads: DownloadsList()
        }
    }
}

/// Sorting and genre: two words above the list instead of a toolbar.
struct AlbumFilterBar: View {
    @Binding var sort: AlbumSort
    @Binding var genre: String?
    @Environment(LibrarySession.self) private var library
    @State private var genres: [String] = []

    var body: some View {
        HStack(spacing: Space.l) {
            Menu {
                Picker("Sort", selection: $sort) {
                    ForEach(AlbumSort.allCases) { Text($0.title).tag($0) }
                }
            } label: { label(Text(sort.title)) }
            .accessibilityLabel("Sort")
            .accessibilityValue(Text(sort.title))
            if !genres.isEmpty {
                Menu {
                    Picker("Genre", selection: $genre) {
                        Text("All genres").tag(String?.none)
                        ForEach(genres, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                } label: { label(genre.map { Text($0) } ?? Text("All genres")) }
                .accessibilityLabel("Genre")
                .accessibilityValue(genre.map { Text($0) } ?? Text("All genres"))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l)
        .task { genres = (try? await library.repository.genres()) ?? [] }
    }

    private func label(_ text: Text) -> some View {
        HStack(spacing: Space.xs) {
            text.lineLimit(1)
            Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
        }
        .font(.detail)
        .foregroundStyle(.inkSoft)
        .frame(minHeight: Space.touch)
        .contentShape(Rectangle())
    }
}

extension AlbumSort {
    var title: LocalizedStringKey {
        switch self {
        case .artist: "By artist"
        case .name: "By title"
        case .newest: "Recently added"
        case .year: "By year"
        case .recent: "Recently played"
        case .frequent: "Most played"
        }
    }
}

struct AlbumsList: View {
    @Environment(LibrarySession.self) private var library
    @State private var list: PagedList<Album>?
    /// The order and genre `list` was made for.
    @State private var listed: [AnyHashable]?
    @AppStorage("albumSort") private var sort: AlbumSort = .artist
    @State private var genre: String?

    var body: some View {
        VStack(spacing: 0) {
            AlbumFilterBar(sort: $sort, genre: $genre)
            List {
                if let list {
                    ForEach(list.items) { album in
                        AlbumRow(album: album).plainRow().onAppear { list.reached(album) }
                    }
                    if list.isComplete, list.items.isEmpty {
                        EmptyState(title: "No albums here", message: "Add music to the server’s folders, or choose another filter.").plainRow()
                    }
                    PageFooter(list: list).plainRow()
                }
            }
            .plainList()
            .id([AnyHashable(sort), AnyHashable(genre)]) // a new order starts from the top
            .refreshable { await list?.reset() }
        }
        .task(id: [AnyHashable(sort), AnyHashable(genre)]) {
            // Runs on every return to the page too: the list and its place stay.
            guard listed != [AnyHashable(sort), AnyHashable(genre)] else { return }
            let repository = library.repository, sort = sort, genre = genre
            let list = PagedList<Album>(pageSize: 100) { try await repository.albums(sort: sort, genre: genre, offset: $0, count: 100) }
            self.list = list
            listed = [AnyHashable(sort), AnyHashable(genre)]
            await list.more()
        }
    }
}

struct ArtistsList: View {
    @Environment(LibrarySession.self) private var library

    var body: some View {
        Loadable(id: 0) { try await library.repository.artists() } content: { sections in
            if sections.isEmpty {
                ScrollView { EmptyState(title: "No artists yet") }
            } else {
                ScrollViewReader { proxy in
                    List {
                        ForEach(sections) { section in
                            SwiftUI.Section {
                                ForEach(section.artists) { ArtistRow(artist: $0).plainRow() }
                            } header: {
                                Text(section.letter)
                                    .font(.label)
                                    .foregroundStyle(.inkSoft)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, Space.l)
                                    .padding(.vertical, Space.xs)
                                    .background(.ground)
                                    .listRowInsets(EdgeInsets())
                            }
                            .id(section.id)
                        }
                    }
                    .plainList()
                    .scrollIndicators(.hidden)
                    .overlay(alignment: .trailing) {
                        if sections.count > 5 {
                            LetterRail(letters: sections.map(\.letter)) { proxy.scrollTo($0, anchor: .top) }
                        }
                    }
                }
            }
        }
    }
}

/// A small scale of letters along the edge; dragging runs through the list.
struct LetterRail: View {
    let letters: [String]
    let jump: (String) -> Void
    @State private var active: String?

    var body: some View {
        GeometryReader { proxy in
            let height = min(proxy.size.height, CGFloat(letters.count) * 16)
            let top = (proxy.size.height - height) / 2
            let shown = max(1, Int((CGFloat(letters.count) * 12 / max(height, 1)).rounded(.up)))
            VStack(spacing: 0) {
                ForEach(Array(letters.enumerated()), id: \.offset) { index, letter in
                    if index % shown == 0 {
                        Text(letter)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(letter == active ? Color.lamp : .inkSoft)
                            .frame(maxHeight: .infinity)
                    }
                }
            }
            .frame(width: 28, height: height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let index = min(max(Int(value.location.y / height * CGFloat(letters.count)), 0), letters.count - 1)
                guard letters[index] != active else { return }
                active = letters[index]
                jump(letters[index])
            }.onEnded { _ in active = nil })
            .offset(y: top)
        }
        .frame(width: 28)
        .sensoryFeedback(.selection, trigger: active) { $1 != nil }
        .accessibilityHidden(true) // VoiceOver has its own headings rotor
    }
}

/// The server has no sorted list of all songs, but albums come sorted:
/// their songs follow in the same order, loaded as the list is scrolled.
struct SongsList: View {
    @Environment(LibrarySession.self) private var library
    @State private var list: PagedList<AlbumDetailItem>?
    /// The order and genre `list` was made for.
    @State private var listed: [AnyHashable]?
    @State private var sort: AlbumSort = .artist
    @State private var genre: String?

    var body: some View {
        VStack(spacing: 0) {
            AlbumFilterBar(sort: $sort, genre: $genre)
            List {
                if let list {
                    if !list.items.isEmpty {
                        PlayKeys(play: { playAll(list) }, shuffle: shuffleLibrary).plainRow()
                    }
                    AlbumSongs(list: list)
                    if list.isComplete, list.items.isEmpty { EmptyState(title: "No songs here").plainRow() }
                    PageFooter(list: list).plainRow()
                }
            }
            .plainList()
            .id([AnyHashable(sort), AnyHashable(genre)]) // a new order starts from the top
            .refreshable { await list?.reset() }
        }
        .task(id: [AnyHashable(sort), AnyHashable(genre)]) {
            // Runs on every return to the page too: the list and its place stay.
            guard listed != [AnyHashable(sort), AnyHashable(genre)] else { return }
            let repository = library.repository, sort = sort, genre = genre
            let list = PagedList<AlbumDetailItem>(pageSize: 20) { offset in
                try await repository.songs(of: repository.albums(sort: sort, genre: genre, offset: offset, count: 20))
            }
            self.list = list
            listed = [AnyHashable(sort), AnyHashable(genre)]
            await list.more()
        }
    }

    private func playAll(_ list: PagedList<AlbumDetailItem>) { library.playback.play(list.items.flatMap(\.songs)) }

    private func shuffleLibrary() {
        library.fetch { try await $0.randomSongs(count: 500) } then: { library.playback.play($0) }
    }
}

struct AlbumDetailItem: Identifiable, Sendable {
    let album: Album
    let songs: [Song]
    var id: String { album.id }
}

extension MusicRepository {
    /// Songs of several albums, in the albums' order, a few requests at a time.
    func songs(of albums: [Album]) async throws -> [AlbumDetailItem] {
        try await withThrowingTaskGroup(of: (Int, [Song]).self) { group in
            var result = [[Song]](repeating: [], count: albums.count)
            var pending = albums.enumerated().makeIterator()
            func addNext() {
                guard let (index, album) = pending.next() else { return }
                group.addTask {
                    // Gone between the two requests: the album just has no songs.
                    do { return (index, try await self.album(id: album.id).songs) } catch APIError.notFound { return (index, []) }
                }
            }
            for _ in 0..<5 { addNext() }
            while let (index, songs) = try await group.next() {
                result[index] = songs
                addNext()
            }
            return zip(albums, result).map(AlbumDetailItem.init)
        }
    }
}

/// Songs grouped under their albums; a tap plays on through what is loaded.
struct AlbumSongs: View {
    let list: PagedList<AlbumDetailItem>
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        ForEach(list.items) { item in
            Button { router.open(.album(item.album.id)) } label: {
                Text([item.album.name, item.album.artist].compactMap(\.self).joined(separator: " — "))
                    .font(.detail.weight(.medium))
                    .foregroundStyle(.inkSoft)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: Space.touch, alignment: .bottomLeading)
                    .padding(.horizontal, Space.l)
                    .padding(.bottom, Space.xs)
            }
            .buttonStyle(KeyStyle(kind: .bare))
            .plainRow()
            .onAppear { list.reached(item) }
            ForEach(item.songs) { song in
                SongRow(song: song) { play(song) }.plainRow()
            }
        }
    }

    private func play(_ song: Song) {
        let songs = list.items.flatMap(\.songs)
        library.playback.play(songs, startAt: songs.firstIndex { $0.id == song.id })
    }
}

struct PlaylistsList: View {
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    /// Pulling the list down brings the key out, pushing it up puts it away.
    @State private var showsNew = false
    @State private var pulls = 0
    /// Where the list begins on the screen.
    @State private var top: CGFloat?
    /// The name being typed keeps the key in place.
    @State private var isNaming = false

    var body: some View {
        // The pull reloads the list as well, so there is no separate refresh.
        Loadable(id: [library.playlists.revision, pulls], refreshes: false) { try await library.repository.playlists() } content: { playlists in
            List {
                Color.clear.frame(height: 0).background { place }.plainRow().accessibilityHidden(true)
                if showsNew || isNaming || voiceOver || playlists.isEmpty {
                    NewPlaylistKey(isNaming: $isNaming) { router.open(.playlist($0.id)) }.background { place }.plainRow()
                }
                if playlists.isEmpty {
                    EmptyState(title: "No playlists yet", message: "Playlists from the server appear here too.").plainRow()
                }
                ForEach(playlists) { playlist in
                    EntryRow(artworkID: playlist.artworkID, title: playlist.name, detail: String(localized: "\(playlist.songCount) songs")) {
                        router.open(.playlist(playlist.id))
                    }
                    .plainRow()
                }
            }
            .plainList()
            .background { GeometryReader { proxy in Color.clear.onChange(of: proxy.frame(in: .global).minY, initial: true) { top = $1 } } }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: pulls)
    }

    /// Reports where its row is. The empty first row sees the pull; once it
    /// leaves the screen the list drops it, and the key itself reports.
    /// Global: a coordinate space of the list's own doesn't reach its rows.
    private var place: some View {
        GeometryReader { proxy in Color.clear.onChange(of: proxy.frame(in: .global).minY) { if let top { pulled(to: $1 - top) } } }
    }

    private func pulled(to offset: CGFloat) {
        if !showsNew, offset > 50 {
            pulls += 1
            withAnimation(.panel) { showsNew = true }
        } else if showsNew, !isNaming, offset < -16 {
            withAnimation(.panel) { showsNew = false }
        }
    }
}

struct FavoritesList: View {
    @Environment(LibrarySession.self) private var library

    var body: some View {
        Loadable(id: library.favorites.revision) { try await library.repository.favorites() } content: { catalog in
            List {
                if catalog.isEmpty {
                    EmptyState(title: "Nothing here yet", message: "Hold a song and choose “Add to favorites”.").plainRow()
                }
                if !catalog.songs.isEmpty {
                    PlayKeys(play: { library.playback.play(catalog.songs) }, shuffle: { library.playback.play(catalog.songs, shuffled: true) })
                        .plainRow()
                }
                CatalogSections(catalog: catalog)
            }
            .plainList()
        }
    }
}

/// Artists, albums and songs under headings: favourites and search results.
struct CatalogSections: View {
    let catalog: Catalog
    var onOpen: (Found) -> Void = { _ in }
    @Environment(LibrarySession.self) private var library

    var body: some View {
        if !catalog.artists.isEmpty {
            SectionTitle("Artists").plainRow()
            ForEach(catalog.artists) { artist in ArtistRow(artist: artist) { onOpen(.artist(artist)) }.plainRow() }
        }
        if !catalog.albums.isEmpty {
            SectionTitle("Albums").plainRow()
            ForEach(catalog.albums) { album in AlbumRow(album: album) { onOpen(.album(album)) }.plainRow() }
        }
        if !catalog.songs.isEmpty {
            SectionTitle("Songs").plainRow()
            ForEach(Array(catalog.songs.enumerated()), id: \.element.id) { index, song in
                SongRow(song: song) {
                    onOpen(.song(song))
                    library.playback.play(catalog.songs, startAt: index)
                }
                .plainRow()
            }
        }
    }
}

#if DEBUG
#Preview("Library") { PreviewLibrary { LibraryView() } }
#endif
