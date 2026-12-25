import Foundation
import Testing
@testable import Delta

struct QueueManagerTests {
    private func ids(_ queue: QueueManager) -> [String] { queue.items.map(\.song.id) }

    @Test func startsAtTheChosenSong() {
        let queue = QueueManager(songs: songs(5), startAt: 2)
        #expect(queue.current?.song.id == "2")
        #expect(queue.upcoming.map(\.song.id) == ["3", "4"])
    }

    @Test func repeatDecidesWhatFollowsTheLastSong() {
        var queue = QueueManager(songs: songs(3), startAt: 2)
        #expect(queue.nextIndex(automatic: true) == nil)
        queue.repeatMode = .all
        #expect(queue.nextIndex(automatic: true) == 0)
        queue.repeatMode = .one
        #expect(queue.nextIndex(automatic: true) == 2)
        #expect(queue.nextIndex(automatic: false) == 0, "the Next key leaves a repeated song")
    }

    @Test func shuffleKeepsTheCurrentSongAndLosesNone() {
        var queue = QueueManager(songs: songs(50), startAt: 20)
        let current = queue.current
        queue.setShuffled(true)
        #expect(queue.current == current)
        #expect(queue.index == 0)
        #expect(Set(ids(queue)).count == 50)
        #expect(ids(queue) != songs(50).map(\.id))
    }

    @Test func unshuffleRestoresTheOrderAroundTheCurrentSong() {
        var queue = QueueManager(songs: songs(20), startAt: 5)
        queue.setShuffled(true)
        queue.select(7)
        let current = queue.current
        queue.setShuffled(false)
        #expect(ids(queue) == songs(20).map(\.id))
        #expect(queue.current == current)
    }

    @Test func songsAddedWhileShuffledSurviveUnshuffling() {
        var queue = QueueManager(songs: songs(3), startAt: 1)
        queue.setShuffled(true)
        queue.playNext([song("next")])
        queue.append([song("last")])
        #expect(queue.items[1].song.id == "next")
        queue.setShuffled(false)
        #expect(ids(queue) == ["0", "1", "next", "2", "last"])
    }

    @Test func removingAnEarlierSongKeepsTheCurrentOne() {
        var queue = QueueManager(songs: songs(4), startAt: 2)
        queue.remove(queue.items[0].id)
        #expect(queue.current?.song.id == "2")
        queue.remove(queue.current!.id)
        #expect(queue.current?.song.id == "2", "the playing song isn't removable")
    }

    @Test func movesOnlyWithinUpcoming() {
        var queue = QueueManager(songs: songs(5), startAt: 1) // upcoming 2 3 4
        queue.moveUpcoming(from: [0], to: 3)
        #expect(ids(queue) == ["0", "1", "3", "4", "2"])
        queue.moveUpcoming(from: [2], to: 0)
        #expect(ids(queue) == ["0", "1", "2", "3", "4"])
        queue.moveUpcoming(from: [9], to: 0)
        #expect(ids(queue) == ["0", "1", "2", "3", "4"])
    }

    @Test func theSameSongMayBeQueuedTwice() {
        var queue = QueueManager(songs: [song("a"), song("a")], startAt: 0)
        queue.remove(queue.items[1].id)
        #expect(queue.items.count == 1)
    }

    @Test func survivesSavingWhileShuffled() throws {
        var queue = QueueManager(songs: songs(10), startAt: 3)
        queue.setShuffled(true)
        var restored = try JSONDecoder().decode(QueueManager.self, from: JSONEncoder().encode(queue))
        #expect(restored == queue)
        restored.setShuffled(false)
        #expect(ids(restored) == songs(10).map(\.id))
    }

    @Test func emptyQueueIsHarmless() {
        var queue = QueueManager()
        queue.setShuffled(true)
        queue.clearUpcoming()
        #expect(queue.nextIndex(automatic: true) == nil)
        queue.append([song("a")])
        #expect(queue.current?.song.id == "a")
    }
}
