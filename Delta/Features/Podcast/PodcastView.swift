import SwiftUI

struct PodcastView: View {
    let id: String
    @Environment(LibrarySession.self) private var library
    @State private var showsWholeText = false

    var body: some View {
        Loadable(id: id, load: load) { detail in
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

    private func load() async throws -> PodcastDetail {
        do {
            return try await library.repository.podcast(id: id)
        } catch let error as APIError where error.isConnectivity {
            guard let kept = library.downloads.podcast(id) else { throw error }
            return kept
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

struct EpisodeRow: View {
    let episode: Episode
    var showsPodcast = false
    let play: () -> Void
    @Environment(LibrarySession.self) private var library

    var body: some View {
        let isCurrent = library.playback.current?.song.id == episode.id
        HStack(spacing: 0) {
            row(isCurrent)
            EpisodeDownloadKey(song: episode.song)
        }
    }

    private func row(_ isCurrent: Bool) -> some View {
        Button(action: play) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(episode.song.title).font(.row.weight(.medium)).foregroundStyle(isCurrent ? Color.lamp : .ink).lineLimit(2)
                if let about = episode.about { Text(about).font(.detail).foregroundStyle(.inkSoft).lineLimit(2) }
                if !facts.isEmpty { Text(facts).font(.digits).foregroundStyle(.inkSoft) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, Space.l)
            .padding(.vertical, Space.m)
        }
        .buttonStyle(KeyStyle(kind: .bare))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private var facts: String {
        let duration = episode.song.duration
        return [showsPodcast ? episode.song.artist : nil, episode.published?.formatted(date: .abbreviated, time: .omitted), duration > 0 ? TimeText.length(duration) : nil]
            .compactMap(\.self).joined(separator: " · ")
    }
}

/// Keeps an episode on the iPhone, shows how it goes, and removes it.
private struct EpisodeDownloadKey: View {
    let song: Song
    @Environment(LibrarySession.self) private var library

    var body: some View {
        let downloads = library.downloads
        Group {
            if downloads.contains(song) {
                Menu {
                    Button("Remove from iPhone", systemImage: "trash", role: .destructive) { downloads.remove(song) }
                } label: { icon("checkmark") }
                    .accessibilityLabel("Downloaded")
            } else if downloads.failed.contains(song.id) {
                Button { downloads.retry() } label: { icon("arrow.clockwise", .alarm) }
                    .accessibilityLabel("Not downloaded. Try again")
            } else if downloads.isSingle(song) {
                Button { downloads.remove(song) } label: { ProgressView().tint(.lamp).frame(width: 60).frame(minHeight: Space.touch) }
                    .accessibilityLabel("Cancel the download")
            } else {
                Button { downloads.add(song) } label: { icon("arrow.down") }
                    .accessibilityLabel("Download")
            }
        }
        .buttonStyle(KeyStyle(kind: .bare))
        .accessibilityValue(Text(verbatim: song.title))
    }

    private func icon(_ name: String, _ color: Color = .lamp) -> some View {
        Image(systemName: name).font(.system(size: 17, weight: .medium)).foregroundStyle(color).frame(width: 60).frame(minHeight: Space.touch).contentShape(.rect)
    }
}

#if DEBUG
#Preview("Podcast") { PreviewLibrary { PodcastView(id: "pc-0") } }
#endif
