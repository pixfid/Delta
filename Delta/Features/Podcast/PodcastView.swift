import SwiftUI

struct PodcastView: View {
    let id: String
    @Environment(LibrarySession.self) private var library
    @State private var showsWholeText = false

    var body: some View {
        Loadable(id: id) { try await library.repository.podcast(id: id) } content: { detail in
            List {
                header(detail.podcast).plainRow()
                if detail.episodes.isEmpty { EmptyState(title: "No episodes yet").plainRow() }
                ForEach(Array(detail.episodes.enumerated()), id: \.element.id) { index, episode in
                    EpisodeRow(episode: episode) {
                        library.playback.playOrToggle(detail.episodes.map(\.song), startAt: index)
                    }
                    .plainRow()
                }
            }
            .plainList()
        }
    }

    private func header(_ podcast: Podcast) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Artwork(id: podcast.artworkID, side: 260).aspectRatio(1, contentMode: .fit).shareOfScreen(0.64)
            VStack(alignment: .leading, spacing: Space.s) {
                Text(podcast.title).font(.display).foregroundStyle(.ink).minimumScaleFactor(0.6).lineLimit(4).accessibilityAddTraits(.isHeader)
                if let about = podcast.about {
                    Text(about).font(.detail).foregroundStyle(.inkSoft).lineLimit(showsWholeText ? nil : 4)
                        .onTapGesture { showsWholeText.toggle() }
                }
            }
            .padding(.horizontal, Space.l)
        }
        .padding(.bottom, Space.m)
    }
}

private struct EpisodeRow: View {
    let episode: Episode
    let play: () -> Void
    @Environment(LibrarySession.self) private var library

    var body: some View {
        let isCurrent = library.playback.current?.song.id == episode.id
        Button(action: play) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(episode.song.title).font(.row.weight(.medium)).foregroundStyle(isCurrent ? Color.lamp : .ink).lineLimit(2)
                if let about = episode.about { Text(about).font(.detail).foregroundStyle(.inkSoft).lineLimit(2) }
                if !facts.isEmpty { Text(facts).font(.digits).foregroundStyle(.inkSoft) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.m)
        }
        .buttonStyle(KeyStyle(kind: .bare))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private var facts: String {
        let duration = episode.song.duration
        return [episode.published?.formatted(date: .abbreviated, time: .omitted), duration > 0 ? TimeText.length(duration) : nil]
            .compactMap(\.self).joined(separator: " · ")
    }
}

#if DEBUG
#Preview("Podcast") { PreviewLibrary { PodcastView(id: "pc-0") } }
#endif
