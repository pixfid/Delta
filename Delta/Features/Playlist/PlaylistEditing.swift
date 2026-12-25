import SwiftUI

/// A key that turns into a field for the name, then makes the playlist, with the song in it if there is one.
struct NewPlaylistKey: View {
    @Binding var isNaming: Bool
    var song: Song?
    let done: (Playlist) -> Void
    @Environment(LibrarySession.self) private var library
    @State private var name = ""
    @State private var isCreating = false
    @FocusState private var isFocused: Bool

    var body: some View {
        if isNaming {
            HStack(spacing: Space.s) {
                TextField("Playlist name", text: $name)
                    .font(.row)
                    .focused($isFocused)
                    .submitLabel(.done)
                    .onSubmit(create)
                let isReady = !isCreating && !name.allSatisfy(\.isWhitespace)
                Button("Create", action: create).font(.label).foregroundStyle(isReady ? Color.lamp : .inkSoft).buttonStyle(.borderless)
                    .frame(minHeight: Space.touch)
                    .disabled(!isReady)
                Button { close() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(.inkSoft)
                        .frame(width: Space.touch, height: Space.touch)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Cancel")
            }
            .padding(.leading, Space.l)
            .padding(.trailing, Space.xs)
            .frame(minHeight: 56)
            .background(.plate)
            .onAppear { isFocused = true }
        } else {
            Button { isNaming = true } label: {
                Label("New playlist", systemImage: "plus").font(.label)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .padding(.horizontal, Space.l)
            }
            .buttonStyle(KeyStyle())
        }
    }

    private func create() {
        guard !isCreating else { return }
        isCreating = true
        Task {
            // A failure keeps the name for another try.
            if let playlist = await library.playlists.create(name, with: song.map { [$0] } ?? []) {
                close()
                done(playlist)
            }
            isCreating = false
        }
    }

    private func close() {
        isFocused = false
        name = ""
        isNaming = false
    }
}

extension AppModel {
    /// Others' public playlists are listed too, but only the owner may change one.
    func owns(_ playlist: Playlist) -> Bool {
        sessions.session.map { $0.username.caseInsensitiveCompare(playlist.owner) == .orderedSame } ?? false
    }
}

/// Chooses the playlist for one song.
struct AddToPlaylistView: View {
    let song: Song
    @Environment(LibrarySession.self) private var library
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var isNaming = false

    var body: some View {
        Loadable(id: 0) { try await library.repository.playlists() } content: { playlists in
            List {
                NewPlaylistKey(isNaming: $isNaming, song: song) { _ in dismiss() }.plainRow()
                ForEach(playlists.filter(app.owns)) { playlist in
                    EntryRow(artworkID: playlist.artworkID, title: playlist.name, detail: String(localized: "\(playlist.songCount) songs")) {
                        dismiss()
                        Task { await library.playlists.add(song, to: playlist) }
                    }
                    .plainRow()
                }
            }
            .plainList()
        }
        .topBar("Add to playlist") { Button("Cancel") { dismiss() } }
        .safeAreaInset(edge: .bottom, spacing: 0) { NoticeBar() }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(0)
        .presentationBackground(.ground)
    }
}

/// Finds songs and puts them into a playlist one by one.
struct AddSongsView: View {
    let playlist: Playlist
    /// Songs the playlist holds, those added here included.
    @State var added: Set<String>
    @Environment(LibrarySession.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var songs: [Song]?
    @State private var failure: (any Error)?
    @State private var attempt = 0
    @State private var sending: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            SearchField(prompt: "Artist, album or song", text: $query)
            List {
                if let failure {
                    FailureState(error: failure) { attempt += 1 }.plainRow()
                } else if let songs {
                    if songs.isEmpty { EmptyState(title: "Nothing found").plainRow() }
                    ForEach(songs) { row($0).plainRow() }
                }
            }
            .plainList()
            .scrollDismissesKeyboard(.immediately)
        }
        .background(.ground)
        .topBar("Add songs") { Button("Done") { dismiss() } }
        .safeAreaInset(edge: .bottom, spacing: 0) { if library.playlists.hasFailed { NoticeBar() } }
        .presentationCornerRadius(0)
        .presentationBackground(.ground)
        .sensoryFeedback(.success, trigger: added.count)
        .task(id: [AnyHashable(query), AnyHashable(attempt)]) { await search() }
    }

    private func row(_ song: Song) -> some View {
        let isAdded = added.contains(song.id)
        return Button { add(song) } label: {
            HStack(spacing: Space.m) {
                Artwork(id: song.artworkID, side: 44).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.row).foregroundStyle(.ink)
                    Text([song.artist, song.album].compactMap(\.self).joined(separator: " · ")).font(.detail).foregroundStyle(.inkSoft)
                }
                .lineLimit(1)
                Spacer(minLength: Space.s)
                Image(systemName: isAdded ? "checkmark" : "plus").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isAdded ? Color.inkSoft : .lamp)
                    .frame(width: 24)
            }
            .padding(.horizontal, Space.l)
            .frame(minHeight: 60)
        }
        .buttonStyle(KeyStyle(kind: .bare))
        .allowsHitTesting(!isAdded)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isAdded ? Text("In the playlist") : Text(verbatim: ""))
    }

    private func add(_ song: Song) {
        guard sending.insert(song.id).inserted else { return }
        Task {
            if await library.playlists.add(song, to: playlist) { added.insert(song.id) }
            sending.remove(song.id)
        }
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        failure = nil
        guard !text.isEmpty else { return songs = nil }
        do {
            try await Task.sleep(for: .milliseconds(300))
            let found = try await library.repository.search(text).songs
            try Task.checkCancellation()
            songs = found
        } catch is CancellationError {
        } catch {
            failure = error
        }
    }
}

#if DEBUG
#Preview("Add to playlist") { PreviewLibrary { AddToPlaylistView(song: PreviewRepository.songs[0]) } }
#Preview("Add songs") { PreviewLibrary { AddSongsView(playlist: PreviewRepository.playlist, added: ["so0"]) } }
#endif
