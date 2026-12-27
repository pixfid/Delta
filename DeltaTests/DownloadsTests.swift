import Foundation
import Testing
@testable import Delta

/// One stub answers for the fake repository's only host, so the tests take turns.
@Suite(.serialized) @MainActor struct DownloadsTests {
    let repository = FakeRepository()
    let settings = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    let directory = temporaryDirectory()

    private func store(account: String = "u@a", _ answer: @escaping StubProtocol.Handler = { request, _ in
        (200, Data("audio of \(request.url!.lastPathComponent)".utf8))
    }) -> DownloadsStore {
        let transport = DownloadTransport(directory: directory, configuration: StubProtocol.session(host: "test", answer).configuration)
        return DownloadsStore(account: account, repository: repository, settings: settings, transport: transport)
    }

    private func album(_ id: String, _ songs: [Song]) -> DownloadedCollection {
        DownloadedCollection(AlbumDetail(album: repository.album(id), songs: songs))
    }

    private var audioFiles: Int { ((try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []).count { $0.hasSuffix(".flac") || $0.hasSuffix(".mp3") } }

    @Test func anAlbumArrivesAndSurvivesARestart() async throws {
        let first = store()
        await first.restore()
        first.add(album("al", songs(3)))
        #expect(await eventually { first.files.count == 3 })
        let file = try #require(first.file(for: song("1")))
        #expect(try String(contentsOf: file, encoding: .utf8) == "audio of 1")
        await first.saveNow()

        let second = store { _, _ in Issue.record("nothing is downloaded twice"); return (500, Data()) }
        await second.restore()
        #expect(second.album("al")?.songs.count == 3)
        #expect(second.files.count == 3)
        #expect(second.failed.isEmpty)
    }

    @Test func aSongNeededElsewhereKeepsItsFile() async {
        let store = store()
        await store.restore()
        store.add(album("one", [song("1"), song("2")]))
        store.add(album("two", [song("2"), song("3")]))
        store.add(song("3"))
        #expect(await eventually { store.files.count == 3 })
        #expect(store.songs.count == 3)
        store.remove(DownloadedCollection.id(album: "two"))
        #expect(Set(store.files.keys) == ["1", "2", "3"], "3 was chosen by itself, 2 belongs to the other album")
        store.remove(DownloadedCollection.id(album: "one"))
        #expect(Set(store.files.keys) == ["3"])
        #expect(await eventually { audioFiles == 1 })
    }

    @Test func aRefusalIsNotKeptAsMusic() async {
        let refuses = Flag(true)
        let store = store { _, _ in refuses.value ? (404, Data("no".utf8)) : (200, Data("audio".utf8)) }
        await store.restore()
        store.add(album("al", songs(1)))
        #expect(await eventually { store.failed == ["0"] })
        #expect(store.files.isEmpty && audioFiles == 0)
        refuses.value = false
        store.retry()
        #expect(await eventually { store.files.count == 1 })
    }

    @Test func aChangedPlaylistIsFollowed() async {
        let store = store(), playlist = Playlist(id: "p", name: "P", owner: "u", songCount: 2, duration: 0, artworkID: nil)
        await store.restore()
        store.refresh(DownloadedCollection(PlaylistDetail(playlist: playlist, songs: songs(2))))
        #expect(store.isEmpty, "opening a page downloads nothing")
        store.add(DownloadedCollection(PlaylistDetail(playlist: playlist, songs: songs(2))))
        #expect(await eventually { store.files.count == 2 })
        store.refresh(DownloadedCollection(PlaylistDetail(playlist: playlist, songs: [song("1"), song("5")])))
        #expect(await eventually { Set(store.files.keys) == ["1", "5"] })
    }

    @Test func anEpisodeIsKeptAndStandsInForItsPodcast() async {
        let store = store()
        var episode = song("pe-7", suffix: nil)
        episode.artist = "Tide Notes"
        episode.albumID = "pc-1"
        await store.restore()
        store.add(episode)
        #expect(await eventually { store.contains(episode) })
        #expect(store.file(for: episode)?.pathExtension == "mp3", "episodes are not converted to FLAC")
        #expect(store.podcast("pc-1")?.episodes.map(\.id) == ["pe-7"])
        #expect(store.podcast("pc-1")?.podcast.title == "Tide Notes")
        store.remove(episode)
        #expect(store.podcast("pc-1") == nil)
        #expect(await eventually { audioFiles == 0 })
        store.add(song("ir-1"))
        #expect(store.isEmpty, "a broadcast has no end to download")
    }

    private func podcast(_ days: [Int]) -> PodcastDetail {
        PodcastDetail(podcast: Podcast(id: "pc-1", title: "P"), episodes: days.map { Episode(song: song("pe-\($0)", suffix: "mp3"), published: Date(timeIntervalSince1970: Double($0) * 86400)) })
    }

    @Test func newEpisodesComeByThemselvesOnceAndOldOnesDoNot() async {
        let first = store()
        await first.restore()
        first.follow(podcast([10, 9]))
        #expect(first.isEmpty, "what is already out is chosen by hand")
        await first.saveNow()

        let second = store() // the choice survives a restart
        repository.podcast = podcast([11, 10, 9, 3]) // 3 is an old episode under a new id
        await second.checkPodcasts()
        #expect(second.songs.map(\.id) == ["pe-11"])
        #expect(await eventually { second.files.count == 1 })
        second.remove(song("pe-11"))
        second.notice(podcast([11, 10, 9, 3]))
        #expect(second.isEmpty, "an episode removed after listening doesn't come back")

        second.unfollow(podcast([]).podcast)
        second.notice(podcast([12, 11]))
        #expect(second.isEmpty)
    }

    @Test func aPodcastDeletedOnTheServerIsNoLongerFollowedButAFailureChangesNothing() async {
        let store = store()
        await store.restore()
        store.follow(podcast([1]))
        repository.online = false
        await store.checkPodcasts()
        #expect(store.followsPodcasts)
        repository.online = true
        await store.checkPodcasts()
        #expect(!store.followsPodcasts)
    }

    @Test func aWholePodcastIsAddedAndRemovedAtOnce() async {
        let store = store()
        await store.restore()
        store.add(podcast([3, 2, 1]).episodes)
        #expect(store.songs.map(\.id) == ["pe-3", "pe-2", "pe-1"])
        #expect(await eventually { store.files.count == 3 })
        #expect(store.progress.isEmpty)
        store.remove(["pe-3", "pe-2", "pe-1"])
        #expect(store.isEmpty && store.files.isEmpty)
    }

    /// The list on a phone was written before podcasts could be followed.
    @Test func aListOfAnEarlierVersionKeepsItsFiles() async throws {
        let first = store()
        await first.restore()
        first.add(song("1"))
        #expect(await eventually { first.files.count == 1 })
        await first.saveNow()
        let url = directory.appending(path: "manifest.json")
        var list = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(list.removeValue(forKey: "followed") != nil)
        try JSONSerialization.data(withJSONObject: list).write(to: url)
        let second = store()
        await second.restore()
        #expect(second.files.count == 1)
    }

    @Test func anotherAccountFindsNothing() async {
        let first = store()
        await first.restore()
        first.add(song("1"))
        #expect(await eventually { first.files.count == 1 })
        await first.close(keepingFiles: true)
        #expect(audioFiles == 1, "a changed password keeps the files")
        let second = store(account: "someone@a")
        await second.restore()
        #expect(second.isEmpty && audioFiles == 0)
    }

    @Test func signingOutDeletesEverything() async {
        let store = store()
        await store.restore()
        store.add(song("1"))
        #expect(await eventually { store.files.count == 1 })
        await store.close(keepingFiles: false)
        #expect(!FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)))
    }

    @Test func progressIsCountedFromWhatWasAskedForTogether() async {
        let store = store()
        await store.restore()
        store.add(song("0"))
        #expect(store.batch == ["0"] && store.active == ["0"])
        #expect(await eventually { store.files.count == 1 })
        #expect(store.batch.isEmpty)
        store.add(album("al", songs(3)))
        #expect(store.batch == ["1", "2"], "what is already here isn't progress")
        #expect(store.share(of: ["0", "1", "2", "3"]) == 0.25)
        store.remove(DownloadedCollection.id(album: "al"))
        #expect(store.batch.isEmpty && store.active.isEmpty, "nothing goes on after a change of mind")
    }

    @Test func aSongBeingConvertedHasProgressToo() {
        #expect(DownloadProgress(received: 50, of: 200, isExact: true) == .percent(25))
        #expect(DownloadProgress(received: 300, of: 200, isExact: false) == .percent(99), "a guess is never the end")
        #expect(DownloadProgress(received: 7_900_000, of: 0, isExact: false) == .megabytes(7))
        #expect(DownloadsStore.expectedSize(of: song("1", duration: 100), quality: .high) == 4_000_000)
        #expect(DownloadsStore.expectedSize(of: song("1", duration: 100), quality: .original) == nil)
        #expect(DownloadsStore.expectedSize(of: song("pe-1", duration: 100), quality: .high) == nil, "episodes come as they are")
    }

    @Test func theFileIsNamedAfterWhatTheServerSends() {
        #expect(DownloadsStore.name(for: song("1", suffix: "m4a"), quality: .original).hasSuffix(".m4a"))
        #expect(DownloadsStore.name(for: song("1", suffix: "ape"), quality: .original).hasSuffix(".flac"))
        #expect(DownloadsStore.name(for: song("1", suffix: "flac"), quality: .high).hasSuffix(".mp3"))
        #expect(DownloadsStore.name(for: song("pe-1", suffix: "m4a"), quality: .high).hasSuffix(".m4a"), "the server doesn’t convert episodes")
    }
}

@MainActor struct OfflinePlaybackTests {
    let engine = FakeEngine(), repository = FakeRepository(), store = LocalStore(directory: temporaryDirectory())

    private func playback(_ file: URL) -> PlaybackController {
        PlaybackController(engine: engine, repository: repository, store: store, history: HistoryStore(store: store), quality: { .low },
                           localFile: { $0.id == "0" ? file : nil })
    }

    @Test func aKeptSongPlaysFromItsFileAndABadFileFromTheServer() {
        let file = URL(filePath: "/kept/0.flac"), playback = playback(file)
        var list = songs(2)
        list[0].isLossless = true
        playback.play(list)
        #expect(engine.item?.url == file)
        #expect(playback.isLossless == true, "the file is what plays, whatever the quality for streams")
        #expect(engine.next?.url.isFileURL == false)
        engine.send(.failed(.unplayable))
        #expect(engine.item?.url.isFileURL == false)
    }

    @Test func aPlayHeardOfflineIsReportedLater() async {
        let playback = playback(URL(filePath: "/kept/0.flac"))
        repository.online = false
        playback.play([song("0", duration: 10)])
        engine.send(.status(.playing))
        for second in 0...6 { engine.send(.time(Double(second))) }
        let store = store
        #expect(await eventually { (await store.load(.waitingPlays, as: [PlayReports.Play].self))?.count == 1 })
        #expect(repository.played.isEmpty)
        repository.online = true
        playback.networkRestored()
        #expect(await eventually { repository.played == ["0"] })
        #expect(await eventually { (await store.load(.waitingPlays, as: [PlayReports.Play].self))?.isEmpty == true })
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag: Bool
    init(_ flag: Bool) { self.flag = flag }
    var value: Bool { get { lock.withLock { flag } } set { lock.withLock { flag = newValue } } }
}
