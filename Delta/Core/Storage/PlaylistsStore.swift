import Foundation
import Observation

/// Changes something on the server and tells the lists on screen to reload.
@MainActor @Observable
class ServerChanges {
    /// Grows with every change the server has made.
    private(set) var revision = 0
    /// The outcome of the last change, for a short message.
    private(set) var notice: String?
    private(set) var hasFailed = false
    @ObservationIgnored private let repository: any MusicRepository

    init(repository: any MusicRepository) { self.repository = repository }

    func dismissNotice() { notice = nil }

    @discardableResult func change(_ success: String, _ work: (any MusicRepository) async throws -> Void) async -> Bool {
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

final class PlaylistsStore: ServerChanges {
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

    /// - Parameter order: old places of the songs that stay, in their new order.
    func save(_ detail: PlaylistDetail, name: String, order: [Int]) async -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines), songs = detail.songs.map(\.id)
        let edit = PlaylistEdit(name: name.isEmpty || name == detail.playlist.name ? nil : name, songs: songs, order: order)
        guard !edit.isEmpty else { return true }
        return await change(String(localized: "“\(edit.name ?? detail.playlist.name)” is saved.")) {
            // Songs are removed by place: in a list changed elsewhere those would be other songs.
            if !edit.removed.isEmpty, try await $0.playlist(id: detail.playlist.id).songs.map(\.id) != songs { throw PlaylistChanged() }
            try await $0.editPlaylist(id: detail.playlist.id, edit)
        }
    }

    func delete(_ playlist: Playlist) async -> Bool {
        await change(String(localized: "“\(playlist.name)” is deleted.")) { try await $0.deletePlaylist(id: playlist.id) }
    }
}

struct PlaylistChanged: LocalizedError {
    var errorDescription: String? { String(localized: "The playlist was changed on another device. Open it again and repeat.") }
}
