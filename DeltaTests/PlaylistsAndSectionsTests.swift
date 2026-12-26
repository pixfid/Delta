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
        #expect(restarted.librarySections == [.radio, .albums, .songs, .playlists, .favorites, .podcasts, .downloads])
        restarted.setSection(.artists, shown: true)
        #expect(restarted.librarySections == [.radio, .albums, .artists, .songs, .playlists, .favorites, .podcasts, .downloads], "a hidden section keeps its place")
    }

    @Test func theLastSectionStays() {
        let settings = SettingsStore(defaults: defaults)
        for section in LibraryCategory.allCases { settings.setSection(section, shown: false) }
        #expect(settings.librarySections == [.downloads])
    }

    @Test func aSectionTheSavedOrderDoesNotKnowIsShownLast() {
        defaults.set(["songs", "retired", "albums"], forKey: "libraryOrder")
        #expect(SettingsStore(defaults: defaults).librarySections == [.songs, .albums, .artists, .playlists, .favorites, .radio, .podcasts, .downloads])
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
            case "updatePlaylist" where body.hasPrefix("playlistId=7&name=New&songIndexToRemove=0&songIndexToRemove=2&songIdToAdd=1&"),
                 "deletePlaylist" where body.hasPrefix("id=7&"):
                (200, Data(#"{"subsonic-response":{"status":"ok"}}"#.utf8))
            default: (500, Data())
            }
        }
        let session = Session(baseURL: URL(string: "http://lists.test")!, username: "u", token: "t", salt: "s")
        let repository = SubsonicRepository(client: APIClient(session: session, urlSession: stub))
        #expect(try await repository.createPlaylist(name: "А&B", songIDs: ["1", "2"]).id == "7")
        try await repository.addToPlaylist(id: "7", songIDs: ["3"])
        try await repository.editPlaylist(id: "7", PlaylistEdit(name: "New", removed: [0, 2], added: ["1"]))
        try await repository.deletePlaylist(id: "7")
    }

    /// Plays the server's part: remove by place, then add at the end.
    @Test(arguments: [[0, 1, 2, 3, 4], [4, 0, 1, 2, 3], [1, 2, 3, 4, 0], [0, 3, 1], [], [2], [0, 1, 4], [3, 2, 1, 0]])
    func anEditGivesTheOrderChosen(order: [Int]) {
        let songs = ["a", "b", "a", "c", "d"] // a song may stand twice
        let edit = PlaylistEdit(name: nil, songs: songs, order: order)
        let left = songs.enumerated().filter { !edit.removed.contains($0.offset) }.map(\.element)
        #expect(left + edit.added == order.map { songs[$0] })
        if order == order.sorted() { #expect(edit.added.isEmpty, "removing alone moves nothing") }
    }

    @Test func aListChangedElsewhereIsLeftAlone() async throws {
        repository.playlistSongs = songs(3)
        let store = PlaylistsStore(repository: repository), detail = try await repository.playlist(id: "7")
        #expect(await store.save(detail, name: "List", order: [0, 1, 2]))
        #expect(repository.edits.isEmpty, "nothing changed, nothing is sent")
        #expect(await store.save(detail, name: " New ", order: [0, 2]))
        #expect(repository.edits == [PlaylistEdit(name: "New", removed: [1])])
        repository.playlistSongs = songs(4)
        #expect(await !store.save(detail, name: "List", order: [0, 2]))
        #expect(repository.edits.count == 1)
        #expect(store.hasFailed)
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
