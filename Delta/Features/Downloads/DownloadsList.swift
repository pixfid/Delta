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
            } else if ids.isDisjoint(with: downloads.active), !ids.isDisjoint(with: downloads.failed) { // the rest comes first
                key("Not everything is downloaded. Try again", "arrow.clockwise") { downloads.retry() }
            } else {
                Button { confirmsRemoval = true } label: { DownloadingLine(ids: ids) }.buttonStyle(KeyStyle(kind: .bare))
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

/// How far several downloads are together.
struct DownloadingLine: View {
    let ids: Set<String>
    @Environment(LibrarySession.self) private var library
    @Environment(AppModel.self) private var app
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let downloads = library.downloads, share = downloads.share(of: ids), done = ids.count { downloads.files[$0] != nil }
        HStack(spacing: Space.s) {
            Label(title(done), systemImage: "arrow.down.to.line").font(.label).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            Text(share, format: .percent.precision(.fractionLength(0)).rounded(rule: .down)).font(.digits)
        }
        .monospacedDigit()
        .foregroundStyle(.lamp)
        .frame(minHeight: 52)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.rule).overlay { Rectangle().fill(.lamp).scaleEffect(x: share, anchor: .leading) }.frame(height: 2)
        }
        .padding(.horizontal, Space.l)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func title(_ done: Int) -> LocalizedStringKey {
        guard library.downloads.progress.isEmpty else { return "Downloading: \(done) of \(ids.count)" }
        if !app.reachability.isOnline { return "Waiting for the network: \(done) of \(ids.count)" }
        if app.reachability.isExpensive, !settings.downloadsOnCellular { return "Waiting for Wi‑Fi: \(done) of \(ids.count)" }
        return "Downloading: \(done) of \(ids.count)"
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
                }
                if !downloads.batch.isEmpty { DownloadingLine(ids: downloads.batch).plainRow() }
            }
            ForEach(downloads.collections) { collection in
                HStack(spacing: 0) {
                    row(collection)
                    CollectionShare(collection: collection)
                }
                .plainRow()
            }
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

private struct CollectionShare: View {
    let collection: DownloadedCollection
    @Environment(LibrarySession.self) private var library

    var body: some View {
        let ids = Set(collection.songs.map(\.id))
        if !ids.isDisjoint(with: library.downloads.active) {
            Text(library.downloads.share(of: ids), format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
                .font(.digits).foregroundStyle(.lamp).padding(.trailing, Space.l)
        }
    }
}

#if DEBUG
#Preview("Downloads") { PreviewLibrary { DownloadsList() } }
#endif
