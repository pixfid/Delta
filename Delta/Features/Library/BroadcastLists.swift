import SwiftUI

struct StationsList: View {
    @Environment(LibrarySession.self) private var library

    var body: some View {
        Loadable(id: 0) { try await library.repository.stations() } content: { stations in
            List {
                if stations.isEmpty {
                    EmptyState(title: "No stations yet", message: "Stations added on the server appear here.").plainRow()
                }
                ForEach(Array(stations.enumerated()), id: \.element.id) { index, station in
                    // The other stations stand in the queue: next and previous switch between them.
                    let isCurrent = library.playback.current?.song.id == station.song.id
                    EntryRow(artworkID: station.artworkID, title: station.name,
                             detail: isCurrent ? library.playback.onAir ?? detail(station) : detail(station), isCurrent: isCurrent) {
                        library.playback.playOrToggle(stations.map(\.song), startAt: index)
                    }
                    .plainRow()
                }
            }
            .plainList()
        }
    }

    private func detail(_ station: Station) -> String {
        [station.genre, station.bitRate.map { String(localized: "\($0) kbps") }].compactMap(\.self).joined(separator: " · ")
    }
}

struct PodcastsList: View {
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        Loadable(id: 0) { try await library.repository.podcasts() } content: { podcasts in
            List {
                if podcasts.isEmpty {
                    EmptyState(title: "No podcasts yet", message: "Podcasts added on the server appear here.").plainRow()
                }
                ForEach(podcasts) { podcast in
                    EntryRow(artworkID: podcast.artworkID, title: podcast.title, detail: podcast.about ?? "") {
                        router.open(.podcast(podcast.id))
                    }
                    .plainRow()
                }
            }
            .plainList()
        }
    }
}

#if DEBUG
#Preview("Radio") { PreviewLibrary { StationsList() } }
#Preview("Podcasts") { PreviewLibrary { PodcastsList() } }
#endif
