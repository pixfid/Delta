import Foundation
import Observation

/// Prepares a song's file for the system's share sheet: the copy on the iPhone if there is one, else the server's original.
@MainActor @Observable
final class FileSharing {
    /// The song whose file is on its way.
    private(set) var song: Song?
    private(set) var progress: DownloadProgress?

    @ObservationIgnored private let repository: any MusicRepository
    @ObservationIgnored private let urlSession: URLSession
    @ObservationIgnored private let localFile: (Song) -> URL?
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private var task: Task<Void, Never>?

    init(repository: any MusicRepository, urlSession: URLSession = .api, directory: URL = .temporaryDirectory.appending(path: "Shared"),
         localFile: @escaping (Song) -> URL?) {
        self.repository = repository
        self.urlSession = urlSession
        self.directory = directory
        self.localFile = localFile
    }

    /// One at a time: another song takes the place of the one being fetched.
    func start(_ song: Song, then present: @escaping @MainActor (URL) -> Void, failed: @escaping @MainActor (any Error) -> Void) {
        cancel()
        self.song = song
        task = Task {
            do {
                let file = try await prepare(song)
                try Task.checkCancellation()
                finish()
                present(file)
            } catch {
                guard !Task.isCancelled else { return } // `song` may be another one by now
                finish()
                failed(error)
            }
        }
    }

    func cancel() {
        task?.cancel()
        finish()
    }

    /// The last file stays until the next one: another app may still be reading it when the share sheet closes.
    func removeFiles() { try? FileManager.default.removeItem(at: directory) }

    private func finish() {
        task = nil
        song = nil
        progress = nil
    }

    private func prepare(_ song: Song) async throws -> URL {
        removeFiles()
        // A folder of its own: a cancelled song may still be putting its file away.
        let folder = directory.appending(path: UUID().uuidString)
        if let kept = localFile(song) {
            return try await Task.detached {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appending(path: Self.name(for: song, extension: kept.pathExtension))
                try FileManager.default.copyItem(at: kept, to: file)
                return file
            }.value
        }
        var request = URLRequest(url: repository.downloadURL(for: song))
        request.timeoutInterval = 60 // the server may have to cut the song out first
        let watcher = Watcher { [weak self] new in
            Task { @MainActor in if self?.song?.id == song.id { self?.progress = new } }
        }
        do {
            let (location, response) = try await urlSession.download(for: request, delegate: watcher)
            return try await Task.detached {
                defer { try? FileManager.default.removeItem(at: location) }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200 else { throw APIError.http(status) }
                let head = try FileHandle(forReadingFrom: location).read(upToCount: 12) ?? Data()
                // The server's refusals are JSON with status 200.
                if head.first == UInt8(ascii: "{") {
                    let _: EmptyPayload = try Envelope.decode(Data(contentsOf: location))
                    throw APIError.badResponse
                }
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appending(path: Self.name(for: song, extension: Self.fileExtension(mimeType: response.mimeType, head: head, song: song)))
                try FileManager.default.moveItem(at: location, to: file)
                return file
            }.value
        } catch let error as URLError {
            throw APIError(error)
        }
    }

    /// "Artist - Title.flac", as people name such files.
    nonisolated static func name(for song: Song, extension suffix: String) -> String {
        var name = [song.artist, song.title].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " - ")
            .components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)).joined(separator: "_")
        while name.utf8.count > 200 { name.removeLast() } // the file system takes 255 bytes
        if name.hasPrefix(".") { name = "_" + name.dropFirst() } // would be hidden
        return name + "." + suffix
    }

    /// The song's own `suffix` tells what is streamed; the original of the same song may be, say, Monkey's Audio.
    nonisolated static func fileExtension(mimeType: String?, head: Data, song: Song) -> String {
        let types = ["audio/flac": "flac", "audio/x-flac": "flac", "audio/mpeg": "mp3", "audio/mp4": "m4a", "audio/aac": "aac"]
        if let known = mimeType.flatMap({ types[$0] }) { return known }
        let marks = ["fLaC": "flac", "ID3": "mp3", "MAC ": "ape", "wvpk": "wv", "DSD ": "dsf", "FRM8": "dff", "TTA1": "tta", "OggS": "ogg",
                     "RIFF": "wav", "FORM": "aiff", "\u{1A}E": "mka", "0&": "wma"]
        return marks.first { head.starts(with: Data($0.key.utf8)) }?.value ?? song.suffix?.lowercased() ?? "mp3"
    }
}

/// `download(for:)` doesn't tell its delegate about the bytes, so the task itself is watched.
private final class Watcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let tell: @Sendable (DownloadProgress) -> Void
    private var observation: NSKeyValueObservation?
    private var last: DownloadProgress?

    init(tell: @escaping @Sendable (DownloadProgress) -> Void) { self.tell = tell }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.observe(\.countOfBytesReceived) { [weak self] task, _ in
            guard let self, task.countOfBytesReceived > 0 else { return }
            let progress = DownloadProgress(received: task.countOfBytesReceived, of: task.countOfBytesExpectedToReceive, isExact: true)
            guard progress != last else { return }
            last = progress
            tell(progress)
        }
    }
}
