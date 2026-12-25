import Observation

/// Favourite marks changed since the lists on screen were loaded, so every
/// screen shows the same state without reloading.
@MainActor @Observable
final class FavoritesStore {
    private var changes: [String: Bool] = [:]
    /// Grows with every confirmed change; the favourites list reloads on it.
    private(set) var revision = 0
    private(set) var failure: String?
    @ObservationIgnored private let repository: any MusicRepository

    init(repository: any MusicRepository) { self.repository = repository }

    func contains(_ id: String, loaded: Bool) -> Bool { changes[id] ?? loaded }

    func toggle(_ id: String, kind: FavoriteKind, loaded: Bool) {
        let previous = contains(id, loaded: loaded)
        changes[id] = !previous
        failure = nil
        Task {
            do {
                try await repository.setFavorite(!previous, id: id, kind: kind)
                revision += 1
            } catch {
                changes[id] = previous
                failure = error.localizedDescription
            }
        }
    }

    func dismissFailure() { failure = nil }
}
