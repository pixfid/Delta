import Foundation
import Testing
@testable import Delta

@MainActor struct PlaybackControllerTests {
    let engine = FakeEngine()
    let repository = FakeRepository()
    let store = LocalStore(directory: temporaryDirectory())
    let playback: PlaybackController

    init() { playback = Self.controller(engine, repository, store) }

    static func controller(_ engine: FakeEngine, _ repository: FakeRepository, _ store: LocalStore) -> PlaybackController {
        PlaybackController(engine: engine, repository: repository, store: store, history: HistoryStore(store: store),
                           quality: { .original }, retryDelays: Array(repeating: .milliseconds(5), count: 3), patience: .milliseconds(20))
    }

    @Test func playsAndPreparesTheNextSong() {
        playback.play(songs(3), startAt: 1)
        #expect(engine.item?.url.path() == "/1")
        #expect(engine.next?.url.path() == "/2")
        engine.send(.status(.playing))
        #expect(playback.status == .playing)
    }

    @Test func followsTheEngineToTheNextSong() {
        playback.play(songs(3))
        engine.send(.status(.playing))
        engine.finishItem()
        #expect(playback.current?.song.id == "1")
        #expect(playback.clock.position == 0)
        #expect(engine.next?.url.path() == "/2")
        #expect(engine.replaced == 1, "a seamless transition must not reload the engine")
    }

    @Test func stopsAtTheEndPausedOnTheFirstSong() {
        playback.play(songs(2), startAt: 1)
        engine.send(.status(.playing))
        engine.finishItem()
        #expect(playback.status == .paused)
        #expect(playback.current?.song.id == "0")
        #expect(engine.item == nil)
    }

    @Test func repeatOneQueuesTheSameSong() {
        playback.play(songs(2))
        playback.cycleRepeat()
        playback.cycleRepeat()
        #expect(playback.queue.repeatMode == .one)
        #expect(engine.next?.url.path() == "/0")
    }

    @Test func queueEditsReachTheEngine() {
        playback.play(songs(3))
        playback.playNext([song("x")])
        #expect(engine.next?.url.path() == "/x")
        playback.remove(playback.queue.items[1].id)
        #expect(engine.next?.url.path() == "/1")
        playback.clearUpcoming()
        #expect(engine.next == nil)
        #expect(engine.replaced == 1)
    }

    @Test func previousGoesBackOnlyNearTheStart() {
        playback.play(songs(3), startAt: 1)
        engine.send(.status(.playing))
        engine.send(.time(50))
        playback.previous()
        #expect(engine.seeks == [0])
        #expect(playback.current?.song.id == "1")
        playback.previous()
        #expect(playback.current?.song.id == "0")
    }

    @Test func swipeLeadsToTheSongsBesideAndStopsAtTheEnds() throws {
        playback.play(songs(3), startAt: 1)
        engine.send(.status(.playing))
        engine.send(.time(50))
        // Far into the song the button would only rewind it.
        playback.turn(to: try #require(playback.neighbour(forward: false)))
        #expect(playback.current?.song.id == "0")
        #expect(playback.neighbour(forward: false) == nil)
        playback.pause()
        playback.turn(to: try #require(playback.neighbour(forward: true)))
        playback.turn(to: try #require(playback.neighbour(forward: true)))
        #expect(playback.current?.song.id == "2")
        #expect(!playback.isActive)
        #expect(playback.neighbour(forward: true) == nil)
    }

    @Test func aLoneSongHasNoNeighbourEvenWhenRepeated() {
        playback.play(songs(1))
        playback.cycleRepeat()
        #expect(playback.neighbour(forward: true) == nil)
        #expect(playback.neighbour(forward: false) == nil)
    }

    @Test func undecodableSongIsRetriedAsFLACAndMP3ThenSkipped() {
        playback.play(songs(3))
        engine.send(.failed(.unplayable))
        #expect(engine.item?.url.query() == "flac")
        engine.send(.failed(.unplayable))
        #expect(engine.item?.url.query() == "mp3")
        #expect(playback.current?.song.id == "0")
        engine.send(.failed(.unplayable))
        #expect(playback.current?.song.id == "1")
        #expect(playback.problem != nil)
    }

    @Test func aStreamThatFailedIsNotAskedForAgain() {
        playback.play([song("0", suffix: "ogg"), song("1")])
        #expect(engine.item?.url.query() == "flac")
        engine.send(.failed(.unplayable))
        #expect(engine.item?.url.query() == "mp3", "the FLAC has just failed")
    }

    @Test func aLibraryThatCannotPlayDoesNotRunThroughTheQueue() {
        playback.play(songs(100))
        for _ in 0..<20 { engine.send(.failed(.unplayable)) }
        #expect(playback.status == .failed)
        #expect(playback.current?.song.id == "2")
    }

    @Test func reconnectsAtTheSamePosition() async {
        playback.play(songs(2))
        engine.send(.status(.playing))
        engine.send(.time(73))
        repository.online = false
        engine.send(.failed(.network))
        #expect(playback.status == .reconnecting)
        repository.online = true
        #expect(await eventually { engine.replaced == 2 })
        #expect(engine.startedAt == 73)
        #expect(engine.isPlaying)
    }

    /// The player only says "waiting" when a connection dies silently.
    @Test func aSilentServerMeansReconnecting() async {
        playback.play(songs(2))
        engine.send(.status(.playing))
        engine.send(.time(73))
        repository.online = false
        engine.send(.status(.waiting))
        #expect(playback.status == .loading)
        #expect(await eventually { playback.status == .reconnecting })
        repository.online = true
        #expect(await eventually { engine.replaced == 2 })
        #expect(engine.startedAt == 73)
    }

    @Test func aPlayerThatRecoversByItselfIsNotReloaded() async throws {
        playback.play(songs(2))
        engine.send(.status(.playing))
        repository.online = false
        engine.send(.status(.waiting))
        #expect(await eventually { playback.status == .reconnecting })
        engine.send(.status(.playing))
        #expect(playback.status == .playing)
        repository.online = true
        try await Task.sleep(for: .milliseconds(60))
        #expect(engine.replaced == 1)
        #expect(playback.status == .playing)
    }

    @Test func givesUpWhenTheServerStaysAwayAndCanBeStartedAgain() async {
        playback.play(songs(2))
        engine.send(.status(.playing))
        engine.send(.time(10))
        repository.online = false
        engine.send(.failed(.network))
        #expect(await eventually { playback.status == .failed })
        playback.resume()
        #expect(engine.startedAt == 10)
        #expect(playback.status == .loading)
    }

    @Test func aStreamThatKeepsBreakingEndsToo() async {
        playback.play(songs(2))
        engine.send(.status(.playing))
        for expected in 2...4 {
            engine.send(.failed(.network))
            #expect(await eventually { engine.replaced == expected })
        }
        engine.send(.failed(.network))
        #expect(playback.status == .failed)
    }

    @Test func pauseDuringReconnectingStaysPaused() async {
        playback.play(songs(2))
        engine.send(.status(.playing))
        engine.send(.failed(.network))
        playback.pause()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(playback.status == .paused)
        #expect(engine.replaced == 1)
        playback.resume()
        #expect(engine.replaced == 2)
    }

    @Test func aPhoneCallPausesAndResumes() {
        playback.play(songs(1))
        engine.send(.status(.playing))
        engine.send(.interruptionBegan)
        #expect(playback.status == .paused)
        engine.send(.interruptionEnded(shouldResume: true))
        #expect(engine.isPlaying)
    }

    @Test func anInterruptionDoesNotStartWhatWasPaused() {
        playback.play(songs(1))
        engine.send(.status(.playing))
        playback.pause()
        engine.send(.interruptionBegan)
        engine.send(.interruptionEnded(shouldResume: true))
        #expect(!engine.isPlaying)
    }

    @Test func unpluggedHeadphonesPause() {
        playback.play(songs(1))
        engine.send(.status(.playing))
        engine.send(.outputLost)
        #expect(!engine.isPlaying)
    }

    @Test func countsAPlayAfterHalfTheSongOnce() async {
        playback.play([song("a", duration: 20)])
        engine.send(.status(.playing))
        for second in 0...9 { engine.send(.time(Double(second))) }
        #expect(repository.played.isEmpty)
        for second in 10...19 { engine.send(.time(Double(second))) }
        #expect(await eventually { repository.played == ["a"] })
    }

    @Test func seekingIsNotListening() async {
        playback.play([song("a", duration: 100)])
        engine.send(.status(.playing))
        engine.send(.time(1))
        playback.seek(to: 95)
        engine.send(.time(95))
        engine.send(.time(96))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(repository.played.isEmpty)
    }

    @Test func restoresPausedWithoutTouchingTheNetwork() async {
        playback.play(songs(3), startAt: 1)
        engine.send(.status(.playing))
        engine.send(.time(42))
        await playback.saveNow()

        let engine = FakeEngine()
        let next = Self.controller(engine, repository, store)
        await next.restore()
        #expect(next.status == .paused)
        #expect(next.current?.song.id == "1")
        #expect(next.clock.position == 42)
        #expect(engine.item == nil, "nothing loads before the user presses play")
        next.resume()
        #expect(engine.startedAt == 42)
    }

    @Test func continuesFromAnotherDevice() async {
        repository.saved = SavedQueue(songs: songs(3), currentID: "2", position: 12)
        await playback.restore()
        #expect(playback.current?.song.id == "2")
        #expect(playback.clock.position == 12)
        #expect(!engine.isPlaying)
    }
}
