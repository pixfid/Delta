import Foundation
import Testing
@testable import Delta

/// Stations and episodes share the player with the music but not its rules.
@MainActor struct BroadcastTests {
    let engine = FakeEngine()
    let repository = FakeRepository()
    let store = LocalStore(directory: temporaryDirectory())
    let history: HistoryStore
    let playback: PlaybackController

    init() {
        history = HistoryStore(store: store)
        playback = PlaybackController(engine: engine, repository: repository, store: store, history: history, quality: { .original },
                                      retryDelays: Array(repeating: .milliseconds(5), count: 3), patience: .milliseconds(20), onAirInterval: .milliseconds(10))
    }

    private let stations = (0..<3).map { Station(id: "\($0)", name: "Station \($0)").song }

    @Test func aStationIsNeitherPreparedAheadNorSought() {
        playback.play(stations)
        #expect(engine.item?.isLive == true)
        #expect(engine.next == nil)
        engine.send(.status(.playing))
        engine.send(.time(50))
        playback.seek(to: 10)
        #expect(engine.seeks.isEmpty)
        engine.send(.duration(99))
        #expect(playback.clock.duration == 0)
        playback.next()
        playback.previous()
        #expect(playback.current?.song.id == "ir-0", "previous switches stations instead of returning to the start")
    }

    @Test func aDroppedStationIsOpenedAgain() async {
        playback.play(stations)
        engine.send(.status(.playing))
        engine.send(.time(1))
        engine.send(.time(2))
        engine.send(.finished)
        #expect(playback.status == .reconnecting)
        #expect(await eventually { engine.replaced == 2 })
        #expect(playback.current?.song.id == "ir-0")
        // The server answers but the station is still away.
        engine.send(.failed(.unplayable))
        #expect(playback.status == .reconnecting)
    }

    @Test func aDeadStationStopsInsteadOfPlayingAnother() async {
        playback.play(stations)
        for attempt in 2...3 {
            engine.send(.failed(.unplayable))
            #expect(playback.status == .reconnecting, "the first answer may be refused for nothing")
            #expect(await eventually { engine.replaced == attempt })
        }
        engine.send(.failed(.unplayable))
        #expect(playback.status == .failed)
        #expect(playback.current?.song.id == "ir-0")
        #expect(playback.problem != nil)
    }

    @Test func aStationTellsWhatIsOn() async {
        repository.onAirTitle = "One"
        var changes = 0
        playback.onChange = { changes += 1 }
        playback.play(stations)
        #expect(playback.onAir == nil)
        engine.send(.status(.playing))
        #expect(await eventually { playback.onAir == "One" })
        let before = changes
        repository.onAirTitle = "Two"
        #expect(await eventually { playback.byline == "Two" })
        #expect(changes == before + 1, "the lock screen follows, once per title")
        engine.send(.status(.waiting))
        #expect(playback.onAir == "Two", "a short stall is the same broadcast")
        playback.next()
        #expect(playback.onAir == nil, "another station")
        engine.send(.status(.playing))
        #expect(await eventually { playback.onAir == "Two" })
        playback.pause()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(playback.onAir == nil)
    }

    @Test func aStationShowsItsFormat() {
        playback.play([Station(id: "1", name: "A", bitRate: 128).song, Station(id: "2", name: "B").song])
        engine.send(.status(.playing))
        engine.send(.format(codec: "MP3", bitRate: nil))
        #expect(playback.streamFormat == "MP3 · " + String(localized: "\(128) kbps"))
        playback.next()
        #expect(playback.streamFormat == nil, "the next station's own format isn't known yet")
        engine.send(.format(codec: "FLAC", bitRate: nil))
        #expect(playback.streamFormat == "FLAC", "a station may keep its bit rate to itself")
        playback.play([song("m")])
        #expect(playback.streamFormat == nil)
    }

    @Test func anEpisodeShowsItsFormatFirstByTheFeedThenByTheFile() throws {
        func episode(_ size: Int) throws -> Song {
            try JSONDecoder().decode(PodcastDTO.Episode.self, from: Data(#"{"id":"pe-1","title":"E","duration":1000,"suffix":"mp3","channelId":"pc-1","size":\#(size)}"#.utf8)).model.song
        }
        let kbps = { (rate: Int) in "MP3 · " + String(localized: "\(rate) kbps") }
        #expect(try episode(16_200_000).format() == kbps(128), "the cover inside the file isn't sound")
        #expect(try episode(13_000_000).format() == kbps(104), "a variable rate stays as it is")
        #expect(try episode(1234).format() == "MP3", "a feed's nonsense isn't shown")
        playback.play([try episode(1234)])
        #expect(playback.streamFormat == "MP3")
        engine.send(.format(codec: "AAC", bitRate: 64))
        #expect(playback.streamFormat == "AAC · " + String(localized: "\(64) kbps"))
    }

    @Test func aPausedStationResumesLive() {
        playback.play(stations)
        engine.send(.status(.playing))
        engine.send(.time(50))
        playback.pause()
        playback.resume()
        #expect(engine.replaced == 2)
        #expect(engine.startedAt == 0)
    }

    @Test func episodesAreNotCountedAsMusic() async throws {
        var episode = song("pe-1", duration: 4)
        episode.isLossless = false
        playback.play([episode, song("m", duration: 4)])
        #expect(engine.next?.url.path() == "/m")
        engine.send(.status(.playing))
        for second in 0...3 { engine.send(.time(Double(second))) }
        #expect(history.songs.isEmpty)
        #expect(playback.isLossless == nil)
        engine.finishItem()
        for second in 0...3 { engine.send(.time(Double(second))) }
        #expect(await eventually { !repository.played.isEmpty })
        #expect(repository.played == ["m"])
        #expect(history.songs.map(\.id) == ["m"])
    }

    @Test func episodesFollowEachOtherWithoutBeingOpenedAhead() {
        playback.play([song("pe-1"), song("pe-2")])
        #expect(engine.next == nil)
        engine.send(.status(.playing))
        engine.finishItem()
        #expect(playback.current?.song.id == "pe-2")
        #expect(engine.isPlaying)
    }

    @Test func aTapOnThePlayingEpisodeKeepsItsPlace() {
        let episodes = [song("pe-1"), song("pe-2")]
        playback.playOrToggle(episodes, startAt: 1)
        engine.send(.status(.playing))
        playback.playOrToggle(episodes, startAt: 1)
        #expect(playback.status == .paused)
        #expect(engine.replaced == 1)
    }
}

@MainActor struct LosslessTests {
    @Test(arguments: [
        (#""suffix":"flac","bitDepth":16"#, true), (#""suffix":"m4a","bitDepth":24"#, true),
        (#""suffix":"m4a","bitRate":256,"samplingRate":44100,"channelCount":2"#, false), (#""suffix":"mp3","bitRate":320"#, false),
        // PCM and DSD have no bit depth here, only their bit rate gives them away.
        (#""suffix":"flac","bitRate":1411,"samplingRate":44100,"channelCount":2"#, true),
        (#""suffix":"flac","bitRate":5644,"samplingRate":352800,"channelCount":2"#, true),
        // Repacked for the player: the FLAC holds what a lossy codec left.
        (#""suffix":"flac","codec":"eac3","profile":"Dolby Digital Plus + Dolby Atmos""#, false),
        (#""suffix":"flac","codec":"dts","profile":"DTS","bitDepth":24"#, false), (#""suffix":"flac","codec":"dts","profile":"DTS-HD MA""#, true),
        (#""suffix":"flac","codec":"truehd""#, true),
        (#""suffix":"flac","codec":"ape""#, true), (#""suffix":"flac","codec":"wmav2","bitRate":192"#, false),
        // An older server doesn't name the codec: WMA or APE.
        (#""suffix":"flac","bitRate":192,"samplingRate":44100,"channelCount":2"#, nil),
    ] as [(String, Bool?)])
    func readsTheSource(fields: String, expected: Bool?) throws {
        let song = try JSONDecoder().decode(SongDTO.self, from: Data(#"{"id":"1","title":"t",\#(fields)}"#.utf8))
        #expect(song.model.isLossless == expected)
    }

    @Test func tellsWhatIsPlayedNotWhatIsStored() {
        let engine = FakeEngine(), store = LocalStore(directory: temporaryDirectory())
        var quality = AudioQuality.original
        let playback = PlaybackController(engine: engine, repository: FakeRepository(), store: store, history: HistoryStore(store: store), quality: { quality })
        var one = song("1"), two = song("2")
        one.isLossless = true
        two.isLossless = true
        playback.play([one, two])
        #expect(playback.isLossless == true)
        quality = .high
        playback.qualityChanged()
        #expect(playback.isLossless == true, "the current stream goes on as it was")
        engine.finishItem()
        #expect(playback.isLossless == false)
        quality = .original
        playback.play([one])
        engine.send(.failed(.unplayable))
        engine.send(.failed(.unplayable))
        #expect(playback.isLossless == false, "the last resort is MP3")
    }

    @Test func aQueueSavedBeforeTheMarkStillOpens() throws {
        let old = #"{"id":"1","title":"t","duration":3,"isStarred":false}"#
        #expect(try JSONDecoder().decode(Song.self, from: Data(old.utf8)).isLossless == nil)
    }
}

struct BroadcastDecodingTests {
    @Test func stationsAndPodcasts() async throws {
        let stub = StubProtocol.session(host: "cast.test") { request, body in
            let payload = request.url!.lastPathComponent == "getInternetRadioStations"
                ? #""internetRadioStations":{"internetRadioStation":[{"id":"7","name":"FM","streamUrl":"http://x","genre":"Jazz,Swing, Blues/1950,Oldies","bitRate":128,"coverArt":"ir-7-ab"}]}"#
                : body.contains("includeEpisodes=false") ? #""podcasts":{"channel":[{"id":"pc-1","url":"http://f","title":"Talk","status":"completed"}]}"#
                : #""podcasts":{"channel":[{"id":"pc-1","url":"http://f","status":"completed","episode":[{"id":"pe-3","isDir":false,"title":"One","artist":"Talk","suffix":"mp3","streamId":"pe-3","channelId":"pc-1","description":"About","status":"new","publishDate":"2026-12-01T10:00:00Z"}]}]}"#
            return (200, Data(#"{"subsonic-response":{"status":"ok",\#(payload)}}"#.utf8))
        }
        let session = Session(baseURL: URL(string: "http://cast.test")!, username: "u", token: "t", salt: "s")
        let repository = SubsonicRepository(client: APIClient(session: session, urlSession: stub))
        let station = try #require(try await repository.stations().first)
        #expect(station.song.kind == .station)
        #expect(station.genre == "Jazz, Swing, Blues")
        #expect(repository.streamURL(for: station.song, quality: .low, fallback: .mp3).query()!.hasPrefix("id=ir-7&u="))
        #expect(try await repository.podcasts().first?.title == "Talk")
        let detail = try await repository.podcast(id: "pc-1")
        let episode = try #require(detail.episodes.first)
        #expect(episode.song.kind == .episode)
        #expect(episode.song.albumID == "pc-1")
        #expect(episode.published == Date(timeIntervalSince1970: 1_796_119_200))
    }

    @Test(arguments: [("Band - Song", "Band - Song"), ("", nil), (" - ", nil)] as [(String, String?)])
    func whatIsOnAir(sent: String, shown: String?) async throws {
        let stub = StubProtocol.session(host: "air\(sent.count).test") { request, _ in
            #expect(request.httpMethod == "GET")
            #expect(request.url!.path() == "/music/api/radio/7/now")
            #expect(request.url!.query()!.hasPrefix("u=u&t=t&s=s"))
            return (200, Data(#"{"title":"\#(sent)"}"#.utf8))
        }
        let session = Session(baseURL: URL(string: "http://air\(sent.count).test/music")!, username: "u", token: "t", salt: "s")
        #expect(try await SubsonicRepository(client: APIClient(session: session, urlSession: stub)).onAir(stationID: "7") == shown)
    }

    @Test func anEmptyServerHasNone() throws {
        #expect(try Envelope<StationsPayload>.decode(fixture("radio")).internetRadioStations?.internetRadioStation?.isEmpty == true)
        #expect(try Envelope<PodcastsPayload>.decode(fixture("podcasts")).podcasts?.channel?.isEmpty == true)
    }
}

@MainActor struct BroadcastsStoreTests {
    let repository = FakeRepository()

    @Test func aStationIsAddedByItsAddressAlone() async {
        let store = BroadcastsStore(repository: repository)
        #expect(await store.addStation(" radio.example.com/live ", name: " "))
        #expect(await store.addStation("http://10.0.0.2:8000/a", name: "Home"))
        #expect(repository.added == [["https://radio.example.com/live"], ["http://10.0.0.2:8000/a", "Home"]])
        #expect(store.revision == 2)
        #expect(await !store.addStation("ftp://host/a", name: ""))
        #expect(store.hasFailed && repository.added.count == 2)
    }

    @Test func aRefusedPodcastSaysWhy() async {
        let store = BroadcastsStore(repository: repository)
        #expect(await !store.subscribe("https://example.com/known"))
        #expect(store.notice == PodcastRefused.known.localizedDescription)
        #expect(await !store.subscribe("https://example.com/site"))
        #expect(store.notice == PodcastRefused.unreadable.localizedDescription)
        #expect(store.revision == 0)
    }
}
