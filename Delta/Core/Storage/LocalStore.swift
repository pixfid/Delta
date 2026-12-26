import Foundation
import OSLog

/// What was playing, to continue after the app restarts.
struct PlaybackSnapshot: Codable, Sendable {
    var queue: QueueManager
    var position: Double
}

/// Small JSON files of the signed-in account: the queue, recent songs,
/// search results and plays not reported yet. Reading and writing happen off the main thread.
actor LocalStore {
    private let directory: URL

    init(directory: URL = .applicationSupportDirectory.appending(path: "Session")) {
        self.directory = directory
    }

    enum File: String { case queue, recentSongs, recentlyFound, waitingPlays }

    func load<Value: Decodable & Sendable>(_ file: File, as type: Value.Type = Value.self) -> Value? {
        guard let data = try? Data(contentsOf: url(file)) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    func save<Value: Encodable & Sendable>(_ value: Value, to file: File) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // The queue is saved behind a locked screen too.
            try JSONEncoder().encode(value).write(to: url(file), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            Logger.storage.error("saving \(file.rawValue, privacy: .public) failed: \(error.localizedDescription)")
        }
    }

    func removeAll() { try? FileManager.default.removeItem(at: directory) }

    private func url(_ file: File) -> URL { directory.appending(path: file.rawValue + ".json") }
}
