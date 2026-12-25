import SwiftUI

struct PlaylistView: View {
    let id: String
    @Environment(LibrarySession.self) private var library
    @Environment(AppModel.self) private var app
    @State private var addsSongs = false

    var body: some View {
        Loadable(id: [AnyHashable(id), AnyHashable(library.playlists.revision)]) { try await library.repository.playlist(id: id) } content: { detail in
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
                        .padding(.bottom, Space.s)
                }
                if app.owns(detail.playlist) {
                    Button { addsSongs = true } label: {
                        Label("Add songs", systemImage: "plus").font(.label).foregroundStyle(.lamp)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, Space.l)
                    }
                    .buttonStyle(KeyStyle(kind: .bare))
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
    }
}

#if DEBUG
#Preview("Playlist") { PreviewLibrary { PlaylistView(id: "pl0") } }
#endif
