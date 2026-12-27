import SwiftUI

struct PodcastView: View {
    let id: String
    @Environment(LibrarySession.self) private var library
    @State private var showsWholeText = false

    var body: some View {
        Loadable(id: id, load: load) { detail in
            List {
                header(detail.podcast).plainRow()
                if !detail.isPartial, !detail.episodes.isEmpty { PodcastDownloads(detail: detail).plainRow() }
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
            let detail = try await library.repository.podcast(id: id)
            library.downloads.notice(detail)
            return detail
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
        return [showsPodcast ? episode.song.artist : nil, episode.published?.formatted(date: .abbreviated, time: .omitted), duration > 0 ? TimeText.length(duration) : nil,
                episode.song.format()]
            .compactMap(\.self).joined(separator: " · ")
    }
}

/// The whole podcast at once, and its new episodes by themselves.
private struct PodcastDownloads: View {
    let detail: PodcastDetail
    @Environment(LibrarySession.self) private var library
    @State private var question: Question?
    private enum Question { case add, remove }

    var body: some View {
        let downloads = library.downloads, chosen = Set(downloads.singles.map(\.id))
        let missing = detail.episodes.filter { !chosen.contains($0.id) }, here = detail.episodes.filter { chosen.contains($0.id) }
        let done = here.count { downloads.contains($0.song) }
        VStack(alignment: .leading, spacing: 0) {
            switch question {
            case .add:
                ask(volume(missing), "Download") { downloads.add(missing) }
            case .remove:
                ask(Text("Remove every downloaded episode of this podcast?"), "Remove from iPhone", isDestructive: true) { downloads.remove(Set(here.map(\.id))) }
            case nil:
                if !missing.isEmpty { key("Download all episodes", "arrow.down") { question = .add } }
                if here.contains(where: { downloads.failed.contains($0.id) }), !here.contains(where: { downloads.active.contains($0.id) }) {
                    key("Not everything is downloaded. Try again", "arrow.clockwise") { downloads.retry() }
                } else if done < here.count {
                    Button { question = .remove } label: { DownloadingLine(ids: Set(here.map(\.id))) }.buttonStyle(KeyStyle(kind: .bare))
                } else if done > 0 {
                    key("Downloaded: \(done) of \(detail.episodes.count)", "checkmark") { question = .remove }
                }
            }
            Toggle("Download new episodes", isOn: Binding { downloads.follows(detail.podcast) } set: { $0 ? downloads.follow(detail) : downloads.unfollow(detail.podcast) })
                .font(.label).tint(.lamp).padding(.horizontal, Space.l).frame(minHeight: 52)
        }
        .padding(.bottom, Space.s)
    }

    /// Feeds often tell nonsense about sizes, so the sum is shown only when every one looks like audio.
    private func volume(_ episodes: [Episode]) -> Text {
        let sizes = episodes.compactMap(\.size).filter { $0 > 100_000 }
        guard sizes.count == episodes.count else { return Text("Episodes: \(episodes.count). The server will keep a copy of each too.") }
        let size = ByteCountFormatter.string(fromByteCount: Int64(sizes.reduce(0, +)), countStyle: .file)
        return Text("Episodes: \(episodes.count), about \(size). The server will keep a copy of each too.")
    }

    private func ask(_ text: Text, _ answer: LocalizedStringKey, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            text.font(.detail).foregroundStyle(.inkSoft).padding(.horizontal, Space.l)
            HStack(spacing: 1) {
                Button { question = nil } label: { Text("Cancel").font(.label).frame(maxWidth: .infinity, minHeight: 52) }
                Button { question = nil; action() } label: {
                    Text(answer).font(.label).foregroundStyle(isDestructive ? Color.alarm : .ink).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 52)
                }
            }
            .buttonStyle(KeyStyle())
        }
    }

    private func key(_ title: LocalizedStringKey, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.label).monospacedDigit().foregroundStyle(.lamp)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, Space.l)
        }
        .buttonStyle(KeyStyle(kind: .bare))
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
                Button { downloads.remove(song) } label: { 
                    if let progress = downloads.progress[song.id] {
                        Text(verbatim: progress.text).font(.digits).foregroundStyle(.lamp).lineLimit(1).minimumScaleFactor(0.6)
                            .frame(width: 60).frame(minHeight: Space.touch).contentShape(.rect)
                    } else {
                        icon("ellipsis", .inkSoft)
                    }
                }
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
