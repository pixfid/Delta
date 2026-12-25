import SwiftUI

struct SearchView: View {
    private enum Phase { case idle, searching, found(Catalog), failed(any Error) }

    @Environment(LibrarySession.self) private var library
    @State private var query = ""
    @State private var phase: Phase = .idle
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            SearchField(prompt: "Artist, album or song", text: $query)
                .padding(.top, Space.s)
            List {
                switch phase {
                case .idle: recent
                case .searching: LoadingState().plainRow()
                case .found(let catalog) where catalog.isEmpty:
                    EmptyState(title: "Nothing found", message: "Try part of a name: the search looks inside words.").plainRow()
                case .found(let catalog):
                    CatalogSections(catalog: catalog) { library.history.add($0) }
                case .failed(let error): FailureState(error: error) { attempt += 1 }.plainRow()
                }
            }
            .plainList()
            .scrollDismissesKeyboard(.immediately)
        }
        .background(.ground)
        // A new letter cancels the previous search, request included.
        .task(id: [AnyHashable(query), AnyHashable(attempt)]) { await search() }
    }

    @ViewBuilder private var recent: some View {
        let history = library.history
        if !history.found.isEmpty {
            HStack {
                Text("Recently found").font(.detail).foregroundStyle(.inkSoft).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Clear") { history.clearFound() }.font(.detail).foregroundStyle(.lamp).buttonStyle(.plain)
                    .frame(minHeight: Space.touch)
            }
            .padding(.horizontal, Space.l)
            .padding(.top, Space.s)
            .plainRow()
            ForEach(history.found) { item in
                Group {
                    switch item {
                    case .artist(let artist): ArtistRow(artist: artist) { history.add(item) }
                    case .album(let album): AlbumRow(album: album) { history.add(item) }
                    case .song(let song):
                        // Not a `SongRow`: beside albums and artists its smaller cover would stand out of line.
                        EntryRow(artworkID: song.artworkID, title: song.title, detail: song.artist ?? "",
                                 isCurrent: library.playback.current?.song.id == song.id) {
                            history.add(item)
                            library.playback.play([song])
                        }
                        .contextMenu { SongMenu(song: song) }
                    }
                }
                .plainRow()
            }
        }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return phase = .idle }
        // Results stay on screen while the next ones load.
        if case .found = phase {} else { phase = .searching }
        do {
            try await Task.sleep(for: .milliseconds(300))
            let catalog = try await library.repository.search(text)
            try Task.checkCancellation()
            phase = .found(catalog)
        } catch is CancellationError {
        } catch {
            phase = .failed(error)
        }
    }
}

#if DEBUG
#Preview("Search") { PreviewLibrary { SearchView() } }
#endif
