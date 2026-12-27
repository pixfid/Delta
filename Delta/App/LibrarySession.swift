import Foundation
import Observation

/// Everything that lives as long as one account is signed in. Leaving the
/// account drops it whole, so nothing of the old server can leak into the next.
@MainActor @Observable
final class LibrarySession {
    let repository: any MusicRepository
    let artwork: ArtworkCache
    let favorites: FavoritesStore
    let history: HistoryStore
    let playlists: PlaylistsStore
    let broadcasts: BroadcastsStore
    let downloads: DownloadsStore
    let sharing: FileSharing
    let playback: PlaybackController
    let accent: AccentStore
    @ObservationIgnored private let store: LocalStore
    @ObservationIgnored private let controls: SystemMediaControls

    init(account: String, repository: any MusicRepository, engine: any PlaybackEngine, settings: SettingsStore, reachability: Reachability,
         store: LocalStore = LocalStore(), transport: DownloadTransport = .shared) {
        self.repository = repository
        self.store = store
        artwork = ArtworkCache(diskLimit: settings.artworkLimit << 20) {
            if let kept = DownloadsStore.cover($0, in: transport.directory) { return kept }
            return try await repository.artworkData(id: $0, size: $1)
        }
        let downloads = DownloadsStore(account: account, repository: repository, settings: settings, transport: transport)
        self.downloads = downloads
        sharing = FileSharing(repository: repository) { downloads.file(for: $0) }
        favorites = FavoritesStore(repository: repository)
        history = HistoryStore(store: store)
        playlists = PlaylistsStore(repository: repository)
        broadcasts = BroadcastsStore(repository: repository)
        playback = PlaybackController(engine: engine, repository: repository, store: store, history: history, quality: {
            reachability.isExpensive ? settings.cellularQuality : settings.wifiQuality
        }, leveling: { settings.leveling }, localFile: { downloads.file(for: $0) })
        accent = AccentStore(artwork: artwork)
        controls = SystemMediaControls(playback: playback, artwork: artwork)
        // Not from the screen: the system may wake the app just to hand over downloads.
        Task { await downloads.restore() }
    }

    func restore() async {
        await downloads.read() // the queue is to find its files
        async let history: Void = history.restore()
        async let playback: Void = playback.restore()
        _ = await (history, playback)
        await artwork.trim()
        if sharing.song == nil { sharing.removeFiles() } // left from the last time
        await downloads.checkPodcasts()
    }

    /// - Parameter keepingDownloads: when the server ended the session, not the user.
    func close(keepingDownloads: Bool) async {
        playback.reset()
        controls.disconnect()
        sharing.cancel()
        sharing.removeFiles()
        await downloads.close(keepingFiles: keepingDownloads)
        await store.removeAll()
        await artwork.clear()
    }
}

extension LibrarySession {
    /// Loads songs for a command such as "play this album" and reports a failure in the notice line.
    func fetch(_ load: @escaping @Sendable (any MusicRepository) async throws -> [Song], then action: @escaping @MainActor ([Song]) -> Void) {
        Task {
            do { action(try await load(repository)) } catch { playback.report(error) }
        }
    }
}
