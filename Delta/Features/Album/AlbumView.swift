import SwiftUI

struct AlbumView: View {
    let id: String
    @Environment(LibrarySession.self) private var library

    var body: some View {
        Loadable(id: id, kept: { library.downloads.album(id) }) {
            let detail = try await library.repository.album(id: id)
            library.downloads.refresh(DownloadedCollection(detail))
            return detail
        } content: { detail in
            List {
                AlbumHeader(album: detail.album, songs: detail.songs).plainRow()
                PlayKeys(play: { library.playback.play(detail.songs) }, shuffle: { library.playback.play(detail.songs, shuffled: true) })
                    .disabled(detail.songs.isEmpty)
                    .plainRow()
                if !detail.songs.isEmpty { DownloadKey(collection: DownloadedCollection(detail)).plainRow() }
                let discs = Set(detail.songs.map { $0.disc ?? 1 }).count
                ForEach(Array(detail.songs.enumerated()), id: \.element.id) { index, song in
                    if discs > 1, index == 0 || detail.songs[index - 1].disc != song.disc {
                        Text("Disc \(song.disc ?? 1)").font(.label).foregroundStyle(.inkSoft)
                            .padding(.horizontal, Space.l).padding(.top, Space.l).padding(.bottom, Space.xs)
                            .plainRow()
                            .accessibilityAddTraits(.isHeader)
                    }
                    SongRow(song: song, lead: .number, showsArtist: song.artist != detail.album.artist) {
                        library.playback.play(detail.songs, startAt: index)
                    }
                    .plainRow()
                }
            }
            .plainList()
        }
    }
}

private struct AlbumHeader: View {
    let album: Album
    let songs: [Song]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .bottom, spacing: Space.l) {
                Artwork(id: album.artworkID, side: 260)
                    .aspectRatio(1, contentMode: .fit)
                    .shareOfScreen(0.64)
                VStack(alignment: .leading, spacing: Space.xs) {
                    if let year = album.year { Text(String(year)) }
                    Text("\(songs.count) songs")
                    Text(TimeText.length(songs.reduce(0) { $0 + $1.duration }))
                    FavoriteButton(id: album.id, kind: .album, loaded: album.isStarred).padding(.leading, -Space.m)
                }
                .font(.digits)
                .foregroundStyle(.inkSoft)
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(album.name).font(.display).foregroundStyle(.ink).minimumScaleFactor(0.6).lineLimit(4).accessibilityAddTraits(.isHeader)
                if let artist = album.artist {
                    ArtistNames(name: artist, id: album.artistID, artists: album.artists, color: .lamp)
                        .font(.row).frame(minHeight: Space.touch, alignment: .leading)
                }
            }
            .padding(.horizontal, Space.l)
        }
        .padding(.bottom, Space.s)
    }
}

struct FavoriteButton: View {
    let id: String
    let kind: FavoriteKind
    let loaded: Bool
    @Environment(LibrarySession.self) private var library

    var body: some View {
        let isOn = library.favorites.contains(id, loaded: loaded)
        Button { library.favorites.toggle(id, kind: kind, loaded: loaded) } label: {
            Image(systemName: isOn ? "star.fill" : "star")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(isOn ? Color.ink : .inkSoft)
                .frame(width: Space.touch, height: Space.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: isOn)
        .accessibilityLabel(isOn ? "Remove from favorites" : "Add to favorites")
    }
}

#if DEBUG
#Preview("Album") { PreviewLibrary { AlbumView(id: "al0") } }
#endif
