import Foundation
import Observation

/// Changes playlists on the server and tells the lists on screen to reload.
@MainActor @Observable
final class PlaylistsStore {
    /// Grows with every change the server has made.
    private(set) var revision = 0
    /// The outcome of the last change, for a short message.
    private(set) var notice: String?
    private(set) var hasFailed = false
    @ObservationIgnored private let repository: any MusicRepository

    init(repository: any MusicRepository) { self.repository = repository }

    /// - Returns: the new playlist, or nil when it couldn't be made.
    func create(_ name: String, with songs: [Song] = []) async -> Playlist? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        var created: Playlist?
        await change(String(localized: "“\(name)” is created.")) { created = try await $0.createPlaylist(name: name, songIDs: songs.map(\.id)) }
        return created
    }

    @discardableResult func add(_ song: Song, to playlist: Playlist) async -> Bool {
        await change(String(localized: "Added to “\(playlist.name)”.")) { try await $0.addToPlaylist(id: playlist.id, songIDs: [song.id]) }
    }

    func dismissNotice() { notice = nil }

    @discardableResult private func change(_ success: String, _ work: (any MusicRepository) async throws -> Void) async -> Bool {
        do {
            try await work(repository)
            revision += 1
            hasFailed = false
            notice = success
            return true
        } catch {
            hasFailed = true
            notice = error.localizedDescription
            return false
        }
    }
}
