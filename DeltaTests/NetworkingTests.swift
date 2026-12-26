import Foundation
import Testing
@testable import Delta

struct ServerAddressTests {
    @Test(arguments: [
        ("192.168.1.5:4533", ["http://192.168.1.5:4533", "https://192.168.1.5:4533"]),
        ("nas.local", ["http://nas.local", "https://nas.local"]),
        ("music.example.com", ["https://music.example.com"]),
        ("http://music.example.com/", ["http://music.example.com"]),
        (" https://example.com/music/rest/ ", ["https://example.com/music"]),
        ("https://user:secret@example.com?x=1", ["https://example.com"]),
    ])
    func candidates(input: String, expected: [String]) throws {
        #expect(try ServerAddress.candidates(for: input).map(\.absoluteString) == expected)
    }

    @Test(arguments: ["", "   ", "ftp://host", "http://"])
    func rejects(input: String) { #expect(throws: APIError.invalidAddress) { try ServerAddress.candidates(for: input) } }

    @Test(arguments: [("http://10.0.0.1", false), ("http://100.100.1.2", false), ("http://172.32.0.1", true),
                      ("http://example.com", true), ("https://example.com", false), ("http://[fd00::1]:4533", false)])
    func warnsAboutPlainHTTPOutsideTheLAN(url: String, exposed: Bool) { #expect(ServerAddress.isExposed(URL(string: url)!) == exposed) }
}

struct DecodingTests {
    // The fixtures are the server's own golden files.
    @Test func album() throws {
        let album = try Envelope<AlbumPayload>.decode(fixture("album")).album
        #expect(album.model.name == "Худшее")
        #expect(album.model.year == 1997)
        #expect(album.song?.count == 2)
        #expect(album.song?.first?.model.suffix == "flac")
    }

    @Test func lists() throws {
        #expect(try Envelope<ArtistsPayload>.decode(fixture("artists")).artists?.index?.isEmpty == false)
        #expect(try Envelope<ArtistPayload>.decode(fixture("artist")).artist.album?.isEmpty == false)
        #expect(try Envelope<AlbumListPayload>.decode(fixture("albumList2")).albumList2?.model.albums.isEmpty == false)
        #expect(try Envelope<PlaylistPayload>.decode(fixture("playlist")).playlist.entry?.count == 2)
        #expect(try Envelope<PlaylistsPayload>.decode(fixture("playlists")).playlists?.playlist?.isEmpty == false)
        #expect(try Envelope<GenresPayload>.decode(fixture("genres")).genres?.genre?.isEmpty == false)
        let found = try Envelope<SearchPayload>.decode(fixture("search3_all")).searchResult3!.model
        #expect(!found.artists.isEmpty && !found.albums.isEmpty && !found.songs.isEmpty)
    }

    @Test func absentListsAreEmpty() throws {
        #expect(try Envelope<StarredPayload>.decode(fixture("starred2_empty")).starred2?.model.isEmpty == true)
    }

    @Test func failures() {
        #expect(throws: APIError.notFound) { try Envelope<AlbumPayload>.decode(fixture("notFound")) }
        #expect(throws: APIError.server(code: 10, message: "Required parameter is missing: id")) {
            try Envelope<EmptyPayload>.decode(fixture("missingParam"))
        }
        #expect(throws: APIError.badResponse) { try Envelope<EmptyPayload>.decode(Data("<html>".utf8)) }
    }
}

struct APIClientTests {
    private let ok = Data(#"{"subsonic-response":{"status":"ok"}}"#.utf8)
    private func session(_ host: String) -> Session { Session(baseURL: URL(string: "http://\(host)/music")!, username: "анна", token: "tok", salt: "salt") }

    @Test func tokenIsMD5OfPasswordAndSalt() {
        // The example of the Subsonic API documentation.
        #expect(Session.token(password: "sesame", salt: "c19b2d") == "26719a1196d2a940705a59634eb18eab")
        let one = Session(baseURL: URL(string: "http://a")!, username: "u", password: "p")
        let two = Session(baseURL: URL(string: "http://a")!, username: "u", password: "p")
        #expect(one.salt != two.salt)
    }

    @Test func credentialsTravelInTheBodyNotTheURL() async throws {
        let ok = ok
        let stub = StubProtocol.session(host: "body.test") { request, body in
            guard request.httpMethod == "POST", request.url?.absoluteString == "http://body.test/music/rest/search3",
                  body.contains("query=AC%2FDC%20%26%20%2B"), body.contains("t=tok"), body.contains("f=json") else { return (500, Data()) }
            return (200, ok)
        }
        try await APIClient(session: session("body.test"), urlSession: stub).perform("search3", [.init(name: "query", value: "AC/DC & +")])
    }

    @Test func aLostConnectionIsRetriedOnceForReadsOnly() async {
        let calls = Counter(), ok = ok
        let stub = StubProtocol.session(host: "lost.test") { _, _ in
            if calls.increment() == 1 { throw URLError(.networkConnectionLost) }
            return (200, ok)
        }
        let client = APIClient(session: session("lost.test"), urlSession: stub)
        await #expect(throws: Never.self) { try await client.perform("ping") }
        #expect(calls.value == 2)
        calls.reset()
        await #expect(throws: APIError.unreachable) { try await client.perform("scrobble", retries: false) }
        #expect(calls.value == 1)
    }

    @Test func aRefusedTokenIsReported() async {
        let refused = Counter()
        let stub = StubProtocol.session(host: "auth.test") { _, _ in
            (200, Data(#"{"subsonic-response":{"status":"failed","error":{"code":40,"message":"no"}}}"#.utf8))
        }
        let client = APIClient(session: session("auth.test"), urlSession: stub) { refused.increment() }
        await #expect(throws: APIError.unauthorized) { try await client.perform("ping") }
        await #expect(throws: APIError.unauthorized) { try await client.data("getCoverArt", []) }
        #expect(refused.value == 2)
    }

    @Test func streamFormatFollowsQualityAndContainer() {
        let repository = SubsonicRepository(client: APIClient(session: session("s.test")))
        func query(_ suffix: String, _ quality: AudioQuality, _ fallback: StreamFallback? = nil) -> String {
            repository.streamURL(for: song("1", suffix: suffix), quality: quality, fallback: fallback).query()!
        }
        #expect(!query("m4a", .original).contains("format="))
        #expect(query("opus", .original).contains("format=flac"))
        #expect(query("flac", .medium).contains("format=mp3&maxBitRate=192"))
        #expect(query("m4a", .low, .flac).contains("format=flac"))
        #expect(query("mka", .original).contains("format=flac"))
        #expect(query("mka", .original, .mp3).contains("format=mp3&maxBitRate=320"))
        #expect(query("flac", .original, .mp3).contains("format=mp3&maxBitRate=320"))
    }
}

struct AuthenticationTests {
    private let ok = Data(#"{"subsonic-response":{"status":"ok"}}"#.utf8)

    @Test func connects() async throws {
        let ok = ok
        let stub = StubProtocol.session(host: "good.test") { _, _ in (200, ok) }
        let session = try await AuthenticationService(probeSession: stub, apiSession: stub).connect(address: "https://good.test/music/", with: .password(username: "u", password: "p"))
        #expect(session.baseURL.absoluteString == "https://good.test/music")
    }

    @Test func aKeyTravelsAloneAndNamesItsOwner() async throws {
        let ok = ok
        let stub = StubProtocol.session(host: "key.test") { request, body in
            switch request.url!.lastPathComponent {
            case "getOpenSubsonicExtensions": return (200, ok)
            // The server refuses a key that comes with a name or a token.
            case _ where body.contains("u=") || body.contains("t=") || body.contains("s="): return (500, Data())
            case "tokenInfo" where body.contains("apiKey=good"):
                return (200, Data(#"{"subsonic-response":{"status":"ok","tokenInfo":{"username":"anna"}}}"#.utf8))
            case "tokenInfo": return (200, Data(#"{"subsonic-response":{"status":"failed","error":{"code":44,"message":"Invalid API key"}}}"#.utf8))
            default: return (500, Data())
            }
        }
        let service = AuthenticationService(probeSession: stub, apiSession: stub)
        let session = try await service.connect(address: "https://key.test", with: .apiKey("good"))
        #expect(session.username == "anna")
        #expect(try JSONDecoder().decode(Session.self, from: JSONEncoder().encode(session)) == session)
        let query = APIClient(session: session).url("stream", []).query()!
        #expect(query.hasPrefix("apiKey=good&") && !query.contains("u=anna"))
        await #expect(throws: APIError.keyRefused) { try await service.connect(address: "https://key.test", with: .apiKey("bad")) }
    }

    @Test func aSessionSavedByAnEarlierVersionStillOpens() throws {
        let saved = Data(#"{"baseURL":"http://a","username":"u","token":"t","salt":"s"}"#.utf8)
        #expect(try JSONDecoder().decode(Session.self, from: saved) == Session(baseURL: URL(string: "http://a")!, username: "u", token: "t", salt: "s"))
    }

    @Test func sendsNoCredentialsToSomethingElse() async {
        let requests = Counter()
        let stub = StubProtocol.session(host: "other.test") { _, _ in requests.increment(); return (200, Data("<html></html>".utf8)) }
        await #expect(throws: APIError.notAServer) {
            try await AuthenticationService(probeSession: stub, apiSession: stub).connect(address: "https://other.test", with: .password(username: "u", password: "p"))
        }
        #expect(requests.value == 1)
    }

    @MainActor @Test func anExpiredTokenSignsOutAndRemembersTheAddress() async throws {
        let ok = ok
        let stub = StubProtocol.session(host: "expire.test") { _, _ in (200, ok) }
        let credentials = MemoryCredentials(), defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = SessionStore(credentials: credentials, defaults: defaults, service: .init(probeSession: stub, apiSession: stub))
        try await store.connect(address: "https://expire.test", with: .password(username: "u", password: "p"))
        let session = try #require(store.session)
        #expect(credentials.load() == session)
        store.expire(Session(baseURL: session.baseURL, username: "u", token: "old", salt: "s"))
        #expect(store.session != nil, "an answer for an older sign-in is ignored")
        store.expire(session)
        #expect(store.session == nil)
        #expect(store.notice == .unauthorized)
        #expect(credentials.load() == nil)
        #expect(store.lastAddress == "https://expire.test")
    }
}

final class MemoryCredentials: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: Session?
    func load() -> Session? { lock.withLock { session } }
    func save(_ session: Session) { lock.withLock { self.session = session } }
    func delete() { lock.withLock { session = nil } }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    @discardableResult func increment() -> Int { lock.withLock { count += 1; return count } }
    func reset() { lock.withLock { count = 0 } }
}
