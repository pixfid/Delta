import SwiftUI

/// Keeps an album or playlist on the iPhone, shows how far it is, and removes it.
struct DownloadKey: View {
    let collection: DownloadedCollection
    @Environment(LibrarySession.self) private var library
    @State private var confirmsRemoval = false

    var body: some View {
        let downloads = library.downloads
        if downloads.collection(collection.id) == nil {
            key("Download", "arrow.down") { downloads.add(collection) }
        } else if confirmsRemoval {
            HStack(spacing: 1) {
                Button { confirmsRemoval = false } label: { Text("Cancel").font(.label).frame(maxWidth: .infinity, minHeight: 52) }
                Button { confirmsRemoval = false; downloads.remove(collection.id) } label: {
                    Text("Remove from iPhone").font(.label).foregroundStyle(.alarm).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 52)
                }
            }
            .buttonStyle(KeyStyle())
        } else {
            let ids = Set(collection.songs.map(\.id)), done = ids.count { downloads.files[$0] != nil }
            if done == ids.count {
                key("Downloaded", "checkmark") { confirmsRemoval = true }
            } else if !ids.isDisjoint(with: downloads.failed) {
                key("Not everything is downloaded. Try again", "arrow.clockwise") { downloads.retry() }
            } else {
                key("Downloading: \(done) of \(ids.count)", "arrow.down.to.line") { confirmsRemoval = true }
            }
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

/// Everything kept on the iPhone. Nothing here waits for the server.
struct DownloadsList: View {
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        let downloads = library.downloads, chosen = downloads.songs, ready = chosen.filter(downloads.contains)
        let songs = downloads.singles.filter { $0.kind == .music }, episodes = downloads.singles.filter { $0.kind == .episode }
        let music = ready.filter { $0.kind == .music }
        List {
            if downloads.isEmpty {
                EmptyState(title: "Nothing downloaded yet", message: "Open an album, a playlist or a podcast and choose “Download”: it will play without a network.").plainRow()
            } else {
                if chosen.count > episodes.count {
                    PlayKeys(play: { library.playback.play(music) }, shuffle: { library.playback.play(music, shuffled: true) })
                        .disabled(music.isEmpty)
                        .plainRow()
                }
                if !downloads.failed.isEmpty {
                    Button { downloads.retry() } label: {
                        Label("Not everything is downloaded. Try again", systemImage: "arrow.clockwise").font(.label).foregroundStyle(.alarm)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading).padding(.horizontal, Space.l)
                    }
                    .buttonStyle(KeyStyle(kind: .bare))
                    .plainRow()
                } else if ready.count < chosen.count {
                    Text("Downloading: \(ready.count) of \(chosen.count)").font(.digits).foregroundStyle(.inkSoft)
                        .padding(.horizontal, Space.l).frame(minHeight: Space.touch).plainRow()
                }
            }
            ForEach(downloads.collections) { row($0).plainRow() }
            if !songs.isEmpty {
                SectionTitle("Songs").plainRow()
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    SongRow(song: song) { library.playback.play(songs, startAt: index) }.plainRow()
                }
            }
            if !episodes.isEmpty {
                SectionTitle("Episodes").plainRow()
                ForEach(Array(episodes.enumerated()), id: \.element.id) { index, episode in
                    EpisodeRow(episode: Episode(song: episode), showsPodcast: true) { library.playback.playOrToggle(episodes, startAt: index) }.plainRow()
                }
            }
        }
        .plainList()
    }

    @ViewBuilder private func row(_ collection: DownloadedCollection) -> some View {
        switch collection.source {
        case .album(let album): AlbumRow(album: album)
        case .playlist(let playlist):
            EntryRow(artworkID: playlist.artworkID, title: playlist.name, detail: String(localized: "\(collection.songs.count) songs")) {
                router.open(.playlist(playlist.id))
            }
        }
    }
}

#if DEBUG
#Preview("Downloads") { PreviewLibrary { DownloadsList() } }
#endif
