import SwiftUI

struct ArtistView: View {
    private struct Content: Sendable {
        let detail: ArtistDetail
        let popular: [Song]
    }

    private enum Part: Hashable, CaseIterable { case albums, songs }

    let id: String
    @Environment(LibrarySession.self) private var library
    @State private var part: Part = .albums
    @State private var songs: PagedList<AlbumDetailItem>?
    @State private var isGathering = false

    var body: some View {
        Loadable(id: id, load: load) { content in
            let detail = content.detail
            List {
                header(detail.artist).plainRow()
                PlayKeys(isBusy: isGathering, play: { play(detail.albums, shuffled: false) }, shuffle: { play(detail.albums, shuffled: true) })
                    .plainRow()
                WordPicker(values: Part.allCases, selection: $part) { $0 == .albums ? "Albums" : "Songs" }
                    .padding(.top, Space.l)
                    .padding(.bottom, Space.s)
                    .plainRow()
                switch part {
                case .albums: ForEach(detail.albums) { AlbumRow(album: $0, showsArtist: $0.artistID != detail.artist.id).plainRow() }
                case .songs: songRows(content)
                }
            }
            .plainList()
            .task(id: part) { if part == .songs, songs == nil { await loadSongs(detail.albums) } }
        }
    }

    private func load() async throws -> Content {
        let repository = library.repository
        let detail = try await repository.artist(id: id)
        // Only an ornament of the page: without it the artist still opens.
        let popular = (try? await repository.topSongs(artist: detail.artist.name, count: 5)) ?? []
        return Content(detail: detail, popular: popular)
    }

    private func header(_ artist: Artist) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Artwork(id: artist.artworkID, side: 393).aspectRatio(1.35, contentMode: .fit)
            HStack(alignment: .firstTextBaseline) {
                Text(artist.name).font(.display).foregroundStyle(.ink).minimumScaleFactor(0.6).lineLimit(3).accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s)
                FavoriteButton(id: artist.id, kind: .artist, loaded: artist.isStarred)
            }
            .padding(.leading, Space.l)
            .padding(.trailing, Space.s)
        }
        .padding(.bottom, Space.m)
    }

    @ViewBuilder private func songRows(_ content: Content) -> some View {
        if !content.popular.isEmpty {
            Text("Most played here").font(.detail.weight(.medium)).foregroundStyle(.inkSoft)
                .padding(.horizontal, Space.l).padding(.vertical, Space.xs).plainRow()
            ForEach(Array(content.popular.enumerated()), id: \.element.id) { index, song in
                SongRow(song: song) { library.playback.play(content.popular, startAt: index) }.plainRow()
            }
        }
        if let songs {
            AlbumSongs(list: songs)
            PageFooter(list: songs).plainRow()
        }
    }

    private func loadSongs(_ albums: [Album]) async {
        let repository = library.repository
        let list = PagedList<AlbumDetailItem>(pageSize: 10) { offset in
            try await repository.songs(of: Array(albums.dropFirst(offset).prefix(10)))
        }
        songs = list
        await list.more()
    }

    private func play(_ albums: [Album], shuffled: Bool) {
        isGathering = true
        Task {
            defer { isGathering = false }
            do {
                let songs = try await library.repository.songs(of: albums).flatMap(\.songs)
                library.playback.play(songs, shuffled: shuffled)
            } catch {
                library.playback.report(error)
            }
        }
    }
}

#if DEBUG
#Preview("Artist") { PreviewLibrary { ArtistView(id: "ar0") } }
#endif
