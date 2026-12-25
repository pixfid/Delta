import Foundation
import Observation

/// Songs played and results opened from search on this device, newest first:
/// the server keeps recent albums but has no list of either.
@MainActor @Observable
final class HistoryStore {
    private(set) var songs: [Song] = []
    private(set) var found: [Found] = []
    @ObservationIgnored private let store: LocalStore

    init(store: LocalStore) { self.store = store }

    func restore() async {
        let songs: [Song] = await store.load(.recentSongs) ?? []
        let found: [Found] = await store.load(.recentlyFound) ?? []
        if self.songs.isEmpty { self.songs = songs }
        if self.found.isEmpty { self.found = found }
    }

    func add(_ song: Song) {
        songs = Self.prepend(song, to: songs, limit: 30) { $0.id == song.id }
        save(songs, .recentSongs)
    }

    func add(_ item: Found) {
        found = Self.prepend(item, to: found, limit: 5) { $0.id == item.id }
        save(found, .recentlyFound)
    }

    func clearFound() {
        found = []
        save(found, .recentlyFound)
    }

    private func save<Value: Encodable & Sendable>(_ value: Value, _ file: LocalStore.File) {
        Task { await store.save(value, to: file) }
    }

    private static func prepend<T>(_ item: T, to list: [T], limit: Int, isSame: (T) -> Bool) -> [T] {
        Array(([item] + list.filter { !isSame($0) }).prefix(limit))
    }
}
