import Foundation
import OSLog
import UIKit

/// How far a file is. The server doesn't know the size of a song it is still converting.
enum DownloadProgress: Hashable, Sendable {
    case percent(Int), megabytes(Int)

    init(received: Int64, of total: Int64, isExact: Bool) {
        // A guess may turn out too small: the last percent waits for the file itself.
        self = total > 0 ? .percent(Int(min(received * 100 / total, isExact ? 100 : 99))) : .megabytes(Int(received / 1_000_000))
    }

    var share: Double { if case .percent(let percent) = self { Double(percent) / 100 } else { 0 } }

    var text: String {
        switch self {
        case .percent: share.formatted(.percent)
        case .megabytes(let count): ByteCountFormatter.string(fromByteCount: Int64(count) * 1_000_000, countStyle: .file)
        }
    }
}

/// Fetches files through the system's background session: it goes on while the app is
/// suspended, and wakes it when everything is done. One for the app's whole life,
/// since the system allows a single session of a name.
final class DownloadTransport: NSObject, Sendable {
    enum Event: Sendable {
        case finished(id: String, file: String, size: Int)
        case failed(id: String)
        case progress(id: String, DownloadProgress)
        /// Everything that happened while the app was suspended has been told.
        case caughtUp
    }

    static let shared = DownloadTransport(directory: .applicationSupportDirectory.appending(path: "Downloads"), configuration: {
        let configuration = URLSessionConfiguration.background(withIdentifier: "app.projectdelta.player.downloads")
        configuration.httpMaximumConnectionsPerHost = 2 // the server may have to convert each song
        configuration.httpCookieStorage = nil
        return configuration
    }())

    let directory: URL
    private let configuration: URLSessionConfiguration
    @MainActor private var session: URLSession?
    @MainActor private var handler: ((Event) -> Void)?
    /// What was told last, by task: the system reports far more often than the number changes.
    private let told = OSAllocatedUnfairLock(initialState: [Int: DownloadProgress]())

    init(directory: URL, configuration: URLSessionConfiguration) {
        self.directory = directory
        self.configuration = configuration
    }

    /// The session opens here, so nothing it tells about past downloads is missed.
    /// - Returns: ids of the downloads still under way.
    @MainActor func attach(_ handler: @escaping (Event) -> Void) async -> Set<String> {
        self.handler = handler
        if session == nil { session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil) }
        return Set(await session!.allTasks.compactMap { Self.names($0)?.id })
    }

    /// - Parameter expected: about how many bytes will come, for when the server doesn't say.
    @MainActor func start(_ id: String, from url: URL, as file: String, expected: Int64?, cellular: Bool) {
        var request = URLRequest(url: url)
        request.allowsCellularAccess = cellular
        request.allowsExpensiveNetworkAccess = cellular
        guard let task = session?.downloadTask(with: request) else { return }
        if let expected { task.countOfBytesClientExpectsToReceive = expected }
        task.taskDescription = file + "\n" + id
        task.resume()
    }

    /// - Parameter ids: nil cancels everything.
    @MainActor func cancel(_ ids: Set<String>? = nil) async {
        for task in await session?.allTasks ?? [] where ids.map({ ids in Self.names(task).map { ids.contains($0.id) } ?? true }) ?? true { task.cancel() }
    }

    fileprivate static func names(_ task: URLSessionTask) -> (file: String, id: String)? {
        guard let parts = task.taskDescription?.split(separator: "\n", maxSplits: 1), parts.count == 2 else { return nil }
        return (String(parts[0]), String(parts[1]))
    }

    /// The main queue keeps the order of events, which separate tasks wouldn't promise.
    fileprivate func tell(_ event: Event) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.handler?(event) } }
    }
}

extension DownloadTransport: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let (file, id) = Self.names(downloadTask) else { return }
        // The server's refusals are JSON with status 200.
        // 206 comes when the system went on with an interrupted file; it is whole then.
        guard let response = downloadTask.response as? HTTPURLResponse, [200, 206].contains(response.statusCode),
              !["json", "html", "xml"].contains(where: { response.mimeType?.contains($0) == true }) else { return tell(.failed(id: id)) }
        do {
            // The temporary file is gone as soon as this method returns.
            let target = directory.appending(path: file)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: location, to: target)
            // Songs play on behind a locked screen.
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: target.path(percentEncoded: false))
            tell(.finished(id: id, file: file, size: try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0))
        } catch {
            Logger.storage.error("download not kept: \(error.localizedDescription)")
            tell(.failed(id: id))
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = Self.names(downloadTask)?.id else { return }
        let isExact = totalBytesExpectedToWrite > 0, key = downloadTask.taskIdentifier
        let progress = DownloadProgress(received: totalBytesWritten, of: isExact ? totalBytesExpectedToWrite : downloadTask.countOfBytesClientExpectsToReceive, isExact: isExact)
        guard told.withLock({ $0.updateValue(progress, forKey: key) }) != progress else { return }
        tell(.progress(id: id, progress))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let key = task.taskIdentifier
        told.withLock { _ = $0.removeValue(forKey: key) }
        guard let error = error as? URLError, error.code != .cancelled, let id = Self.names(task)?.id else { return }
        Logger.network.notice("download failed: \(error.code.rawValue)")
        tell(.failed(id: id))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) { tell(.caughtUp) }
}

/// Keeps what the system wants called once the woken app has dealt with its downloads.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var downloadsHandled: (() -> Void)?

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        Self.downloadsHandled = completionHandler
    }
}
