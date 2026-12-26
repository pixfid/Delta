import AVFoundation
import Foundation
import Testing
@testable import Delta

private let environment = ProcessInfo.processInfo.environment

/// Runs against a real CueSonic server: see "Tests" in README.md.
@Suite(.enabled(if: environment["DELTA_SERVER"] != nil), .serialized)
@MainActor struct LiveServerTests {
    private func repository() async throws -> SubsonicRepository {
        let session = try await AuthenticationService().connect(
            address: environment["DELTA_SERVER"]!, with: .password(username: environment["DELTA_USER"] ?? "", password: environment["DELTA_PASSWORD"] ?? ""))
        return SubsonicRepository(client: APIClient(session: session))
    }

    @Test func wrongPasswordIsRefused() async {
        await #expect(throws: APIError.unauthorized) {
            try await AuthenticationService().connect(address: environment["DELTA_SERVER"]!, with: .password(username: environment["DELTA_USER"] ?? "", password: "wrong"))
        }
    }

    @Test(.enabled(if: environment["DELTA_KEY"] != nil)) func aKeySignsIn() async throws {
        let session = try await AuthenticationService().connect(address: environment["DELTA_SERVER"]!, with: .apiKey(environment["DELTA_KEY"]!))
        #expect(session.username == environment["DELTA_USER"])
        let repository = SubsonicRepository(client: APIClient(session: session))
        let song = try #require(try await repository.randomSongs(count: 1).first)
        let (data, _) = try await URLSession.shared.data(from: repository.streamURL(for: song, quality: .original, fallback: nil))
        #expect(data.first != UInt8(ascii: "{"), "streams accept the key as well")
        await #expect(throws: APIError.keyRefused) {
            try await AuthenticationService().connect(address: environment["DELTA_SERVER"]!, with: .apiKey("wrong"))
        }
    }

    @Test func browses() async throws {
        let repository = try await repository()
        for sort in AlbumSort.allCases { _ = try await repository.albums(sort: sort, genre: nil, offset: 0, count: 5) }
        let album = try #require(try await repository.albums(sort: .name, genre: nil, offset: 0, count: 1).first)
        let songs = try await repository.album(id: album.id).songs
        #expect(!songs.isEmpty)
        #expect(try await !repository.artists().isEmpty)
        #expect(try await repository.search(String(album.name.prefix(4))).albums.contains { $0.id == album.id })
        _ = try await (repository.genres(), repository.playlists(), repository.favorites(), repository.randomSongs(count: 5))
        #expect(songs.contains { $0.loudness != nil }, "the server measures loudness after a scan")
        if let cover = album.artworkID { #expect(try await ArtworkCache.decode(repository.artworkData(id: cover, size: 256), size: 256) != nil) }
    }

    @Test func favouritesAndQueueRoundTrip() async throws {
        let repository = try await repository()
        let songs = try await repository.randomSongs(count: 3)
        let first = try #require(songs.first)
        try await repository.setFavorite(true, id: first.id, kind: .song)
        #expect(try await repository.favorites().songs.contains { $0.id == first.id })
        try await repository.setFavorite(false, id: first.id, kind: .song)
        #expect(try await !repository.favorites().songs.contains { $0.id == first.id })
        try await repository.saveQueue(songIDs: songs.map(\.id), currentID: first.id, position: 12.5)
        let queue = try #require(try await repository.savedQueue())
        #expect(queue.songs.map(\.id) == songs.map(\.id))
        #expect(queue.position == 12.5)
    }

    @Test func playlistsAreEditedAndDeleted() async throws {
        let repository = try await repository()
        let songs = try await repository.randomSongs(count: 4)
        try #require(songs.count == 4)
        let store = PlaylistsStore(repository: repository)
        let playlist = try #require(await store.create("Delta test", with: songs))
        let detail = try await repository.playlist(id: playlist.id)
        #expect(await store.save(detail, name: "Delta test 2", order: [3, 0, 2]))
        let edited = try await repository.playlist(id: playlist.id)
        #expect(edited.playlist.name == "Delta test 2")
        #expect(edited.songs.map(\.id) == [3, 0, 2].map { songs[$0].id })
        #expect(await store.delete(playlist))
        await #expect(throws: APIError.notFound) { try await repository.playlist(id: playlist.id) }
    }

    /// DELTA_FEED: an RSS feed the server can reach.
    @Test(.enabled(if: environment["DELTA_FEED"] != nil)) func stationsAndPodcastsComeAndGo() async throws {
        let repository = try await repository(), store = BroadcastsStore(repository: repository)
        await store.checkRights()
        #expect(store.mayEdit)
        #expect(await store.addStation("http://127.0.0.1:9/live", name: "Delta test"))
        let station = try #require(try await repository.stations().first { $0.name == "Delta test" })
        #expect(await store.delete(station))
        #expect(try await !repository.stations().contains { $0.id == station.id })
        #expect(await store.subscribe(environment["DELTA_FEED"]!))
        #expect(await !store.subscribe(environment["DELTA_FEED"]!))
        #expect(store.notice == PodcastRefused.known.localizedDescription)
        let podcast = try #require(try await repository.podcasts().first)
        let episode = try #require(try await repository.podcast(id: podcast.id).episodes.first).song
        try await playsFromItsFile(episode, repository)
        #expect(await store.delete(podcast))
    }

    private func playsFromItsFile(_ episode: Song, _ repository: SubsonicRepository) async throws {
        let downloads = DownloadsStore(account: "live", repository: repository, settings: SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!),
                                       transport: DownloadTransport(directory: temporaryDirectory(), configuration: .ephemeral))
        await downloads.restore()
        downloads.add(episode)
        #expect(await wait { downloads.contains(episode) })
        let store = LocalStore(directory: temporaryDirectory()), offline = FakeRepository()
        offline.online = false
        let playback = PlaybackController(engine: AVPlaybackEngine(), repository: offline, store: store, history: HistoryStore(store: store),
                                          quality: { .low }, localFile: { downloads.file(for: $0) })
        playback.play([episode])
        #expect(await wait { playback.status == .playing && playback.clock.position > 0.5 })
        playback.reset()
        await downloads.close(keepingFiles: false)
    }

    /// Every format as a file on the device, joined to the next one like a stream.
    @Test func downloadsPlayWithoutTheServer() async throws {
        let repository = try await repository(), directory = temporaryDirectory()
        let settings = SettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let downloads = DownloadsStore(account: "live", repository: repository, settings: settings,
                                       transport: DownloadTransport(directory: directory, configuration: .ephemeral))
        await downloads.restore()
        var kinds: Set<String> = [], albums: [Album] = []
        for album in try await repository.albums(sort: .name, genre: nil, offset: 0, count: 50) where album.songCount > 1 {
            let detail = try await repository.album(id: album.id)
            guard let suffix = detail.songs.first?.suffix, kinds.insert(suffix).inserted else { continue }
            downloads.add(DownloadedCollection(detail))
            albums.append(album)
        }
        #expect(await wait { downloads.files.count == downloads.songs.count })
        #expect(downloads.failed.isEmpty)
        for album in albums {
            let songs = try #require(downloads.album(album.id)).songs
            let store = LocalStore(directory: temporaryDirectory()), repository = FakeRepository()
            repository.online = false
            let playback = PlaybackController(engine: AVPlaybackEngine(), repository: repository, store: store, history: HistoryStore(store: store),
                                              quality: { .original }, leveling: { .track }, localFile: { downloads.file(for: $0) })
            playback.play(songs)
            #expect(await wait { playback.status == .playing && playback.clock.position > 0.5 }, "\(songs[0].suffix ?? "")")
            playback.seek(to: playback.clock.duration - 1)
            #expect(await wait { playback.current?.song.id == songs[1].id && playback.clock.position > 0.3 }, "\(songs[0].suffix ?? "")")
            #expect(playback.problem == nil)
            playback.reset()
        }
        await downloads.close(keepingFiles: false)
    }

    /// The real engine: starts, seeks, and passes to the next song by itself.
    @Test(arguments: AudioQuality.allCases)
    func playsSeeksAndAdvances(quality: AudioQuality) async throws {
        let repository = try await repository()
        let album = try #require(try await repository.albums(sort: .name, genre: nil, offset: 0, count: 50).first { $0.songCount > 1 })
        try await playAcrossTheSeam(of: album, repository, quality)
    }

    /// Whatever containers the library holds: FLAC, MP3, ALAC, Opus, CUE images.
    @Test func playsEveryKindOfFile() async throws {
        let repository = try await repository()
        var kinds: Set<String> = []
        for album in try await repository.albums(sort: .name, genre: nil, offset: 0, count: 50) where album.songCount > 1 {
            guard let suffix = try await repository.album(id: album.id).songs.first?.suffix, kinds.insert(suffix).inserted else { continue }
            try await playAcrossTheSeam(of: album, repository, .original)
        }
        print("played containers:", kinds.sorted())
    }

    private func playAcrossTheSeam(of album: Album, _ repository: SubsonicRepository, _ quality: AudioQuality) async throws {
        let songs = try await repository.album(id: album.id).songs
        let store = LocalStore(directory: temporaryDirectory()), engine = AVPlaybackEngine()
        let playback = PlaybackController(engine: engine, repository: repository, store: store, history: HistoryStore(store: store), quality: { quality },
                                          leveling: { .track })
        playback.play(songs)
        #expect(await wait { playback.status == .playing && playback.clock.position > 0.5 })
        let end = playback.clock.duration - 2
        playback.seek(to: end)
        #expect(await wait { playback.clock.position > end || playback.current?.song.id == songs[1].id })
        #expect(await wait { playback.current?.song.id == songs[1].id && playback.clock.position > 0.5 })
        #expect(playback.problem == nil)
        playback.reset()
    }

    private func wait(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<400 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}
