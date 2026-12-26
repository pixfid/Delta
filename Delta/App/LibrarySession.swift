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
    let playback: PlaybackController
    let accent: AccentStore
    @ObservationIgnored private let store: LocalStore
    @ObservationIgnored private let controls: SystemMediaControls

    init(repository: any MusicRepository, engine: any PlaybackEngine, settings: SettingsStore, reachability: Reachability, store: LocalStore = LocalStore()) {
        self.repository = repository
        self.store = store
        artwork = ArtworkCache(diskLimit: settings.artworkLimit << 20) { try await repository.artworkData(id: $0, size: $1) }
        favorites = FavoritesStore(repository: repository)
        history = HistoryStore(store: store)
        playlists = PlaylistsStore(repository: repository)
        playback = PlaybackController(engine: engine, repository: repository, store: store, history: history, quality: {
            reachability.isExpensive ? settings.cellularQuality : settings.wifiQuality
        }, leveling: { settings.leveling })
        accent = AccentStore(artwork: artwork)
        controls = SystemMediaControls(playback: playback, artwork: artwork)
    }

    func restore() async {
        async let history: Void = history.restore()
        async let playback: Void = playback.restore()
        _ = await (history, playback)
        await artwork.trim()
    }

    func close() async {
        playback.reset()
        controls.disconnect()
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
