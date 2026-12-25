import Foundation
import Testing
@testable import Delta

@MainActor struct LibrarySectionsTests {
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!

    @Test func orderAndHiddenSectionsSurviveARestart() {
        let settings = SettingsStore(defaults: defaults)
        #expect(settings.librarySections == LibraryCategory.allCases)
        settings.libraryOrder.move(fromOffsets: [5], toOffset: 0)
        settings.setSection(.artists, shown: false)
        let restarted = SettingsStore(defaults: defaults)
        #expect(restarted.librarySections == [.radio, .albums, .songs, .playlists, .favorites, .podcasts])
        restarted.setSection(.artists, shown: true)
        #expect(restarted.librarySections == [.radio, .albums, .artists, .songs, .playlists, .favorites, .podcasts], "a hidden section keeps its place")
    }

    @Test func theLastSectionStays() {
        let settings = SettingsStore(defaults: defaults)
        for section in LibraryCategory.allCases { settings.setSection(section, shown: false) }
        #expect(settings.librarySections == [.podcasts])
    }

    @Test func aSectionTheSavedOrderDoesNotKnowIsShownLast() {
        defaults.set(["songs", "retired", "albums"], forKey: "libraryOrder")
        #expect(SettingsStore(defaults: defaults).librarySections == [.songs, .albums, .artists, .playlists, .favorites, .radio, .podcasts])
    }
}

@MainActor struct PlaylistsStoreTests {
    let repository = FakeRepository()

    @Test func aChangeReloadsTheListsAndSaysSo() async {
        let store = PlaylistsStore(repository: repository)
        let playlist = await store.create("  Evening ", with: [song("1")])
        #expect(playlist?.name == "Evening")
        #expect(playlist?.songCount == 1)
        #expect(await store.add(song("2"), to: playlist!))
        #expect(store.revision == 2)
        #expect(store.notice != nil && !store.hasFailed)
    }

    @Test func aFailureChangesNothing() async {
        repository.online = false
        let store = PlaylistsStore(repository: repository)
        #expect(await store.create("Evening") == nil)
        #expect(store.revision == 0)
        #expect(store.hasFailed && store.notice != nil)
    }

    @Test func aNameOfSpacesMakesNothing() async {
        let store = PlaylistsStore(repository: repository)
        #expect(await store.create("   ") == nil)
        #expect(store.revision == 0)
    }

    @Test func requestsNameThePlaylistAndEverySong() async throws {
        let stub = StubProtocol.session(host: "lists.test") { request, body in
            switch request.url!.lastPathComponent {
            case "createPlaylist" where body.hasPrefix("name=%D0%90%26B&songId=1&songId=2&"):
                (200, Data(#"{"subsonic-response":{"status":"ok","playlist":{"id":"7","name":"А&B","owner":"u","songCount":2}}}"#.utf8))
            case "updatePlaylist" where body.hasPrefix("playlistId=7&songIdToAdd=3&"):
                (200, Data(#"{"subsonic-response":{"status":"ok"}}"#.utf8))
            default: (500, Data())
            }
        }
        let session = Session(baseURL: URL(string: "http://lists.test")!, username: "u", token: "t", salt: "s")
        let repository = SubsonicRepository(client: APIClient(session: session, urlSession: stub))
        #expect(try await repository.createPlaylist(name: "А&B", songIDs: ["1", "2"]).id == "7")
        try await repository.addToPlaylist(id: "7", songIDs: ["3"])
    }
}

struct SeveralArtistsTests {
    private func decode(_ artists: String) throws -> Song {
        try JSONDecoder().decode(SongDTO.self, from: Data(#"{"id":"1","title":"t","artist":"A;B feat. C","artistId":"a","artists":[\#(artists)]}"#.utf8)).model
    }

    @Test func severalAreNamedApart() throws {
        let song = try decode(#"{"id":"a","name":"A"},{"id":"b","name":"B"},{"id":"c","name":"C"}"#)
        #expect(song.artist == "A, B, C")
        #expect(song.artists?.map(\.id) == ["a", "b", "c"])
    }

    @Test func oneIsShownAsTheTagHasIt() throws {
        let song = try decode(#"{"id":"a","name":"A"}"#)
        #expect(song.artist == "A;B feat. C")
        #expect(song.artists == nil)
    }
}
