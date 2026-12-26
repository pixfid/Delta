import Foundation
import Testing
import UIKit
@testable import Delta

struct ArtworkCacheTests {
    @Test func downscalesAndReadsFromDiskNextTime() async throws {
        let folder = temporaryDirectory(), fetches = Counter(), data = jpeg(side: 900)
        let cache = ArtworkCache(directory: folder, diskLimit: 1 << 20) { _, _ in fetches.increment(); return data }
        let image = try await cache.image("a", size: 256)
        #expect(image.cgImage?.width == 256)
        #expect(cache.cached("a", size: 256) != nil)
        let later = ArtworkCache(directory: folder, diskLimit: 1 << 20) { _, _ in throw APIError.offline }
        _ = try await later.image("a", size: 256)
        #expect(fetches.value == 1)
    }

    @Test func rowsAskingTogetherShareOneDownload() async throws {
        let fetches = Counter(), data = jpeg(side: 100)
        let cache = ArtworkCache(directory: temporaryDirectory(), diskLimit: 1 << 20) { _, _ in
            fetches.increment()
            try await Task.sleep(for: .milliseconds(50))
            return data
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<10 { group.addTask { _ = try await cache.image("a", size: 128) } }
            try await group.waitForAll()
        }
        #expect(fetches.value == 1)
    }

    @Test func scrollingAwayCancelsTheDownload() async {
        let cancelled = Counter()
        let cache = ArtworkCache(directory: temporaryDirectory(), diskLimit: 1 << 20) { _, _ in
            do { try await Task.sleep(for: .seconds(5)) } catch { cancelled.increment(); throw error }
            return Data()
        }
        let task = Task { try await cache.image("a", size: 128) }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        _ = await task.result
        #expect(cancelled.value == 1)
    }

    @Test func missingCoverIsAskedForOnce() async {
        let fetches = Counter()
        let cache = ArtworkCache(directory: temporaryDirectory(), diskLimit: 1 << 20) { _, _ in fetches.increment(); throw APIError.notFound }
        for _ in 0..<3 { _ = try? await cache.image("a", size: 128) }
        #expect(fetches.value == 1)
    }

    @Test func keepsWithinTheLimitDroppingTheOldest() async throws {
        let folder = temporaryDirectory(), data = jpeg(side: 600)
        let cache = ArtworkCache(directory: folder, diskLimit: .max) { _, _ in data }
        for i in 0..<10 {
            _ = try await cache.image("\(i)", size: 128)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(i))],
                                                  ofItemAtPath: folder.appending(path: ArtworkCache.key("\(i)", 128)).path(percentEncoded: false))
        }
        let limit = data.count * 5
        await cache.setDiskLimit(limit)
        #expect(await cache.diskUsage() <= limit)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: ArtworkCache.key("0", 128)).path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: ArtworkCache.key("9", 128)).path(percentEncoded: false)))
    }
}

struct ColorTests {
    @Test func textColoursReadOnTheirGrounds() {
        for ground in [RGB.ground, RGB.plate] {
            for text in [RGB.ink, RGB.inkSoft, RGB.lamp, RGB.alarm] {
                #expect(text.light.contrast(with: ground.light) >= 4.5)
                #expect(text.dark.contrast(with: ground.dark) >= 4.5)
            }
        }
    }

    @Test func anyCoverColourBecomesReadable() {
        for hue in stride(from: 0.0, to: 1, by: 0.05) {
            for (s, v) in [(1.0, 1.0), (0.5, 1.0), (1.0, 0.3)] {
                let c = UIColor(hue: hue, saturation: s, brightness: v, alpha: 1).cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)!.components!
                let pair = Accent.pair(for: RGB(r: c[0], g: c[1], b: c[2]))
                #expect(pair.light.contrast(with: RGB.ground.light) >= 4.5)
                #expect(pair.dark.contrast(with: RGB.plate.dark) >= 4.5)
            }
        }
    }

    @Test func greyCoversHaveNoAccent() {
        #expect(Accent.dominant(in: Array(repeating: RGB(0x808080), count: 100)) == nil)
        let red = Accent.dominant(in: Array(repeating: RGB(0x808080), count: 80) + Array(repeating: RGB(0xD02020), count: 20))
        #expect(red.map { $0.r > 0.7 && $0.g < 0.3 } == true)
    }
}

struct ScaleMetricsTests {
    @Test(arguments: [1.0, 45, 213, 600, 3600, 36000])
    func marksNeverMergeAndLabelsNeverOverlap(duration: Double) {
        let metrics = ScaleMetrics(duration: duration, width: 393)
        #expect(metrics.minor * metrics.pointsPerSecond >= 7)
        #expect(metrics.major * metrics.pointsPerSecond >= 70)
        #expect(metrics.major.truncatingRemainder(dividingBy: metrics.minor) == 0)
        #expect(duration * metrics.pointsPerSecond >= 393 * 2 - 1)
        #expect(duration * metrics.pointsPerSecond <= 393 * 4 + 1)
    }

    @Test func clockText() {
        #expect(TimeText.clock(187) == "3:07")
        #expect(TimeText.clock(3765) == "1:02:45")
        #expect(TimeText.clock(.nan) == "0:00")
    }
}

@MainActor struct ListTests {
    private struct Row: Identifiable, Sendable { let id: Int }

    @Test func pagesUntilAShortPageWithoutRepeats() async {
        let list = PagedList<Row>(pageSize: 10) { offset in
            (offset..<min(offset + 10, 25)).map { Row(id: max($0 - (offset > 0 ? 1 : 0), 0)) } // the library shifted by one
        }
        await list.more()
        await list.more()
        #expect(!list.isComplete)
        await list.more()
        #expect(list.isComplete)
        #expect(Set(list.items.map(\.id)).count == list.items.count)
    }

    @Test func aFailedPageKeepsTheRowsAndCanBeRetried() async {
        let calls = Counter()
        let list = PagedList<Row>(pageSize: 10) { offset in
            if calls.increment() == 2 { throw APIError.offline }
            return (offset..<offset + 10).map(Row.init)
        }
        await list.more()
        await list.more()
        #expect(list.items.count == 10 && list.failure != nil)
        await list.more()
        #expect(list.items.count == 20 && list.failure == nil)
    }

    @Test func songsKeepTheOrderOfAlbums() async throws {
        let repository = FakeRepository()
        let items = try await repository.songs(of: ["0", "1", "gone", "3", "4", "5", "6"].map { repository.album($0) })
        #expect(items.map(\.id) == ["0", "1", "gone", "3", "4", "5", "6"])
        #expect(items[0].songs.map(\.id) == ["0-1", "0-2"])
        #expect(items[2].songs.isEmpty)
    }

    @Test func aRefusedFavouriteReturns() async {
        let repository = FakeRepository(), favorites = FavoritesStore(repository: repository)
        favorites.toggle("a", kind: .song, loaded: false)
        #expect(favorites.contains("a", loaded: false))
        #expect(await eventually { favorites.revision == 1 })
        repository.favoriteFails = true
        favorites.toggle("a", kind: .song, loaded: false)
        #expect(await eventually { favorites.failure != nil })
        #expect(favorites.contains("a", loaded: false))
    }
}
