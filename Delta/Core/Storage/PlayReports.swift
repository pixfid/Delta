import Foundation

/// Tells the server which songs were heard. Plays of downloaded songs wait here
/// until the server is within reach again.
actor PlayReports {
    struct Play: Codable, Sendable { let songID: String; let date: Date }

    private let repository: any MusicRepository
    private let store: LocalStore
    private var waiting: [Play]?
    private var isSending = false

    init(repository: any MusicRepository, store: LocalStore) {
        self.repository = repository
        self.store = store
    }

    /// - Parameter keeps: a stream heard to its half came from the server, so there a failure
    ///   may be a lost answer, and the play would be counted twice.
    func report(_ songID: String, at date: Date, keeps: Bool) async {
        do {
            try await repository.reportPlayed(songID: songID, at: date)
        } catch let error as APIError where keeps && error.isConnectivity {
            await load()
            waiting?.append(Play(songID: songID, date: date))
            return await store.save(waiting ?? [], to: .waitingPlays)
        } catch { return }
        await send()
    }

    func send() async {
        await load()
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        while let play = waiting?.first {
            do { try await repository.reportPlayed(songID: play.songID, at: play.date) } catch let error as APIError where error.isConnectivity { return } catch {}
            waiting?.removeFirst()
            await store.save(waiting ?? [], to: .waitingPlays)
        }
    }

    private func load() async {
        guard waiting == nil else { return }
        let saved: [Play] = await store.load(.waitingPlays) ?? []
        if waiting == nil { waiting = saved }
    }
}
