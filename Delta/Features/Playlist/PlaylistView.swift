import SwiftUI

struct PlaylistView: View {
    let id: String
    @Environment(LibrarySession.self) private var library
    @Environment(AppModel.self) private var app
    @State private var addsSongs = false
    @State private var isEditing = false

    var body: some View {
        Loadable(id: [AnyHashable(id), AnyHashable(library.playlists.revision)], kept: { library.downloads.playlist(id) }) {
            let detail = try await library.repository.playlist(id: id)
            library.downloads.refresh(DownloadedCollection(detail))
            return detail
        } content: { detail in
            if isEditing {
                PlaylistEditor(detail: detail) { isEditing = false }
            } else {
                list(detail)
            }
        }
    }

    private func list(_ detail: PlaylistDetail) -> some View {
        List {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(detail.playlist.name).font(.display).foregroundStyle(.ink).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                HStack(spacing: Space.s) {
                    Text("\(detail.songs.count) songs")
                    if !detail.songs.isEmpty { Text(TimeText.length(detail.songs.reduce(0) { $0 + $1.duration })) }
                }
                .font(.digits).foregroundStyle(.inkSoft)
            }
            .padding(Space.l)
            .plainRow()
            if detail.songs.isEmpty {
                EmptyState(title: "This playlist is empty").plainRow()
            } else {
                PlayKeys(play: { library.playback.play(detail.songs) }, shuffle: { library.playback.play(detail.songs, shuffled: true) })
                    .plainRow()
                DownloadKey(collection: DownloadedCollection(detail)).plainRow()
            }
            if app.owns(detail.playlist) {
                HStack(spacing: 0) {
                    key("Add songs", "plus") { addsSongs = true }
                    key("Edit", "pencil") { isEditing = true }
                }
                .plainRow()
            }
            // By place, not by id: a playlist may hold a song twice.
            ForEach(Array(detail.songs.enumerated()), id: \.offset) { index, song in
                SongRow(song: song) { library.playback.play(detail.songs, startAt: index) }.plainRow()
            }
        }
        .plainList()
        .sheet(isPresented: $addsSongs) { AddSongsView(playlist: detail.playlist, added: Set(detail.songs.map(\.id))) }
    }

    private func key(_ title: LocalizedStringKey, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.label).foregroundStyle(.lamp)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, Space.l)
        }
        .buttonStyle(KeyStyle(kind: .bare))
    }
}

/// The playlist's name, order and songs. Nothing is sent until "Save".
private struct PlaylistEditor: View {
    let detail: PlaylistDetail
    let done: () -> Void
    @Environment(LibrarySession.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    /// Old places of the songs that stay, in their new order.
    @State private var order: [Int]
    @State private var isBusy = false
    @State private var confirmsDelete = false
    @State private var moves = 0

    init(detail: PlaylistDetail, done: @escaping () -> Void) {
        self.detail = detail
        self.done = done
        _name = State(initialValue: detail.playlist.name)
        _order = State(initialValue: Array(detail.songs.indices))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 1) {
                Button(action: done) { Text("Cancel").font(.label).frame(maxWidth: .infinity, minHeight: 52) }.buttonStyle(KeyStyle())
                Button(action: save) { Text("Save").font(.label).frame(maxWidth: .infinity, minHeight: 52) }.buttonStyle(KeyStyle(kind: .solid))
                    .disabled(name.allSatisfy(\.isWhitespace))
            }
            List {
                TextField("Playlist name", text: $name).font(.heading).foregroundStyle(.ink).submitLabel(.done)
                    .padding(Space.l)
                    .plainRow()
                ForEach(order, id: \.self) { row(detail.songs[$0]).plainRow() }
                    .onMove { source, destination in
                        order.move(fromOffsets: source, toOffset: destination)
                        moves += 1
                    }
                    .onDelete { order.remove(atOffsets: $0) }
                deletion.plainRow().padding(.top, Space.xl)
            }
            .plainList()
            .environment(\.editMode, .constant(.active))
            .scrollDismissesKeyboard(.immediately)
            .sensoryFeedback(.impact(weight: .light), trigger: moves)
        }
        .disabled(isBusy)
    }

    private func row(_ song: Song) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(song.title).font(.row).foregroundStyle(.ink)
            if let artist = song.artist { Text(artist).font(.detail).foregroundStyle(.inkSoft) }
        }
        .lineLimit(1)
        .padding(.leading, Space.m)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var deletion: some View {
        if confirmsDelete {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Delete this playlist from the server? The songs stay in the library.").font(.detail).foregroundStyle(.ink)
                HStack {
                    Button("Cancel") { confirmsDelete = false }.foregroundStyle(.lamp)
                    Spacer()
                    Button("Delete", role: .destructive, action: delete).foregroundStyle(.alarm)
                }
                .font(.label)
                .frame(minHeight: Space.touch)
                .buttonStyle(.borderless) // two buttons in one row, each on its own
            }
            .padding(Space.l)
        } else {
            Button { withAnimation(.panel) { confirmsDelete = true } } label: {
                Label("Delete playlist", systemImage: "trash").font(.label).foregroundStyle(.alarm)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, Space.l)
            }
            .buttonStyle(KeyStyle(kind: .bare))
        }
    }

    private func save() { run { await library.playlists.save(detail, name: name, order: order) } then: { done() } }
    private func delete() { run { await library.playlists.delete(detail.playlist) } then: {
        library.downloads.remove(DownloadedCollection.id(playlist: detail.playlist.id))
        dismiss()
    } }

    private func run(_ work: @escaping () async -> Bool, then: @escaping () -> Void) {
        isBusy = true
        Task {
            // A failure keeps the changes for another try.
            if await work() { then() }
            isBusy = false
        }
    }
}

#if DEBUG
#Preview("Playlist") { PreviewLibrary { PlaylistView(id: "pl0") } }
#endif
