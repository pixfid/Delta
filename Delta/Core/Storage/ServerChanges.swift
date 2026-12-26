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

    /// For questions whose failure is no news.
    func read(_ work: (any MusicRepository) async throws -> Void) async { try? await work(repository) }

    @discardableResult func fail(_ error: any Error) -> Bool {
        hasFailed = true
        notice = error.localizedDescription
        return false
    }

    @discardableResult func change(_ success: String, _ work: (any MusicRepository) async throws -> Void) async -> Bool {
        do {
            try await work(repository)
            revision += 1
            hasFailed = false
            notice = success
            return true
        } catch {
            return fail(error)
        }
    }
}
