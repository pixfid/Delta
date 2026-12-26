import CryptoKit
import ImageIO
import OSLog
import UIKit

/// Covers: memory, then disk, then the server. A cover's id changes with its
/// picture, so entries never go stale; only space limits them.
actor ArtworkCache {
    /// The thumbnail sizes the server keeps ready.
    static let sizes = [128, 256, 384, 600, 1000]

    typealias Fetch = @Sendable (_ id: String, _ size: Int) async throws -> Data

    private struct Load {
        let task: Task<UIImage, any Error>
        var waiters: Int
    }

    private let fetch: Fetch
    private let directory: URL
    private var diskLimit: Int
    private var loads: [String: Load] = [:]
    private var missing: Set<String> = []
    private var writes = 0
    // NSCache is thread-safe; lists read it synchronously to avoid a flash.
    nonisolated(unsafe) private let memory = NSCache<NSString, UIImage>()

    init(directory: URL = .cachesDirectory.appending(path: "Artwork"), diskLimit: Int, memoryLimit: Int = 48 << 20, fetch: @escaping Fetch) {
        self.directory = directory
        self.diskLimit = diskLimit
        self.fetch = fetch
        memory.totalCostLimit = memoryLimit
    }

    static func size(for pixels: CGFloat) -> Int { sizes.first { CGFloat($0) >= pixels } ?? sizes[sizes.count - 1] }

    nonisolated func cached(_ id: String, size: Int) -> UIImage? { memory.object(forKey: Self.key(id, size) as NSString) }

    func image(_ id: String, size: Int) async throws -> UIImage {
        let key = Self.key(id, size)
        if let image = memory.object(forKey: key as NSString) { return image }
        if missing.contains(id) { throw APIError.notFound }
        let task: Task<UIImage, any Error>
        if let load = loads[key] {
            task = load.task
            loads[key]?.waiters += 1
        } else {
            let file = directory.appending(path: key)
            task = Task { [fetch] in try await Self.load(id: id, size: size, file: file, fetch: fetch) }
            loads[key] = Load(task: task, waiters: 1)
        }
        do {
            let image = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                Task { await self.leave(key, task) }
            }
            finish(key, task)
            memory.setObject(image, forKey: key as NSString, cost: image.cost)
            return image
        } catch {
            finish(key, task)
            if error as? APIError == .notFound { missing.insert(id) }
            throw error
        }
    }

    /// A row scrolled away; the download stops when nobody else waits for it.
    private func leave(_ key: String, _ task: Task<UIImage, any Error>) {
        guard let load = loads[key], load.task == task else { return }
        if load.waiters > 1 {
            loads[key]?.waiters -= 1
        } else {
            task.cancel()
            loads[key] = nil
        }
    }

    private func finish(_ key: String, _ task: Task<UIImage, any Error>) {
        guard loads[key]?.task == task else { return }
        loads[key] = nil
        writes += 1
        if writes % 200 == 0 { trim() }
    }

    private static func load(id: String, size: Int, file: URL, fetch: Fetch) async throws -> UIImage {
        if let data = try? Data(contentsOf: file), let image = decode(data, size: size) {
            // The modification date is the last use, for trimming.
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path(percentEncoded: false))
            return image
        }
        let data = try await fetch(id, size)
        try Task.checkCancellation()
        guard let image = decode(data, size: size) else { throw APIError.badResponse }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } catch {
            Logger.storage.error("cover not cached: \(error.localizedDescription)")
        }
        return image
    }

    /// Decodes straight to the needed size: a full scan never lands in memory.
    static func decode(_ data: Data, size: Int) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: size,
              ] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }

    static func key(_ id: String, _ size: Int) -> String {
        SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() + "_\(size)"
    }

    // MARK: Disk space

    func diskUsage() -> Int { files().reduce(0) { $0 + $1.size } }

    func setDiskLimit(_ bytes: Int) {
        diskLimit = bytes
        trim()
    }

    func clear() {
        memory.removeAllObjects()
        missing = []
        try? FileManager.default.removeItem(at: directory)
    }

    /// Deletes the least recently used covers above the limit.
    func trim() {
        var files = files()
        var total = files.reduce(0) { $0 + $1.size }
        guard total > diskLimit else { return }
        files.sort { $0.used < $1.used }
        for file in files where total > diskLimit * 9 / 10 {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    private func files() -> [(url: URL, size: Int, used: Date)] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys) else { return nil }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
    }
}

private extension UIImage {
    var cost: Int { cgImage.map { $0.bytesPerRow * $0.height } ?? 0 }
}
