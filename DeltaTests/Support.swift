import Foundation
import UIKit
@testable import Delta

private final class Marker {}

func fixture(_ name: String) throws -> Data {
    let url = Bundle(for: Marker.self).url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
    return try Data(contentsOf: url)
}

func song(_ id: String, title: String? = nil, artist: String = "Artist", duration: Int = 200, suffix: String? = "flac") -> Song {
    Song(id: id, title: title ?? "Song \(id)", artist: artist, artistID: "ar", album: "Album", albumID: "al", track: 1, disc: 1,
         duration: duration, artworkID: nil, suffix: suffix, isStarred: false)
}

func songs(_ count: Int) -> [Song] { (0..<count).map { song(String($0)) } }

/// With a space, as in "Application Support".
func temporaryDirectory() -> URL { .temporaryDirectory.appending(path: "Test " + UUID().uuidString) }

/// Waits for asynchronous work the code under test started by itself.
@MainActor func eventually(_ condition: () async -> Bool) async -> Bool {
    for _ in 0..<300 {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return false
}

@MainActor final class FakeEngine: PlaybackEngine {
    var onEvent: ((EngineEvent) -> Void)?
    var currentTime: Double = 0
    var item: EngineItem?
    var next: EngineItem?
    var isPlaying = false
    var startedAt: Double = 0
    var replaced = 0
    var seeks: [Double] = []

    func replace(with item: EngineItem, at position: Double, playing: Bool) {
        self.item = item
        next = nil
        startedAt = position
        isPlaying = playing
        replaced += 1
    }
    func setNext(_ item: EngineItem?) { next = item }
    func play() { isPlaying = true }
    func pause() { isPlaying = false }
    func seek(to position: Double) { seeks.append(position) }
    func setVolume(_ volume: Float) { item?.volume = volume }
    func stop() { item = nil; next = nil; isPlaying = false }
    func setTimeInterval(_ seconds: Double) {}

    func send(_ event: EngineEvent) { onEvent?(event) }
    /// The current song ends and the queued one starts, as AVQueuePlayer does.
    func finishItem() {
        if let next { item = next; self.next = nil; send(.advanced(next.id)) } else { item = nil; send(.finished) }
    }
}

final class FakeRepository: MusicRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var _played: [String] = []
    private var _online = true
    private var _saved: SavedQueue?
    private var _favoriteFails = false
    private var _albums: [Album] = []
    private var _onAirTitle: String?
    var onAirTitle: String? { get { lock.withLock { _onAirTitle } } set { lock.withLock { _onAirTitle = newValue } } }
    private var _playlistSongs: [Song]?
    private var _edits: [PlaylistEdit] = []
    var playlistSongs: [Song]? { get { lock.withLock { _playlistSongs } } set { lock.withLock { _playlistSongs = newValue } } }
    var edits: [PlaylistEdit] { get { lock.withLock { _edits } } set { lock.withLock { _edits = newValue } } }
    private var _added: [[String]] = []
    var added: [[String]] { lock.withLock { _added } }
    var played: [String] { lock.withLock { _played } }
    nonisolated(unsafe) var podcast: PodcastDetail?
    var online: Bool { get { lock.withLock { _online } } set { lock.withLock { _online = newValue } } }
    var saved: SavedQueue? { get { lock.withLock { _saved } } set { lock.withLock { _saved = newValue } } }
    var albums: [Album] { get { lock.withLock { _albums } } set { lock.withLock { _albums = newValue } } }
    var favoriteFails: Bool { get { lock.withLock { _favoriteFails } } set { lock.withLock { _favoriteFails = newValue } } }

    func ping() async throws { if !online { throw APIError.unreachable } }
    func artists() async throws -> [ArtistSection] { [] }
    func artist(id: String) async throws -> ArtistDetail { throw APIError.notFound }
    func album(id: String) async throws -> AlbumDetail {
        if id == "gone" { throw APIError.notFound }
        // Later albums answer first: the order must not depend on it.
        try await Task.sleep(for: .milliseconds(id == "0" ? 30 : 1))
        return AlbumDetail(album: album(id), songs: [song(id + "-1"), song(id + "-2")])
    }
    func album(_ id: String) -> Album {
        Album(id: id, name: id, artist: nil, artistID: nil, artworkID: nil, songCount: 2, duration: 0, year: nil, isStarred: false)
    }
    func albums(sort: AlbumSort, genre: String?, offset: Int, count: Int) async throws -> [Album] { offset == 0 ? albums : [] }
    func topSongs(artist: String, count: Int) async throws -> [Song] { [] }
    func randomSongs(count: Int) async throws -> [Song] { [] }
    func genres() async throws -> [String] { [] }
    func playlists() async throws -> [Playlist] { [] }
    func playlist(id: String) async throws -> PlaylistDetail {
        guard let playlistSongs else { throw APIError.notFound }
        return PlaylistDetail(playlist: Playlist(id: id, name: "List", owner: "u", songCount: 0, duration: 0, artworkID: nil), songs: playlistSongs)
    }
    func editPlaylist(id: String, _ edit: PlaylistEdit) async throws { edits.append(edit) }
    func deletePlaylist(id: String) async throws { if !online { throw APIError.offline } }
    func createPlaylist(name: String, songIDs: [String]) async throws -> Playlist {
        if !online { throw APIError.offline }
        return Playlist(id: "new", name: name, owner: "u", songCount: songIDs.count, duration: 0, artworkID: nil)
    }
    func addToPlaylist(id: String, songIDs: [String]) async throws { if !online { throw APIError.offline } }
    func favorites() async throws -> Catalog { Catalog() }
    func stations() async throws -> [Station] { [] }
    func onAir(stationID: String) async throws -> String? { onAirTitle }
    func podcasts() async throws -> [Podcast] { [] }
    func podcast(id: String) async throws -> PodcastDetail {
        if !online { throw APIError.offline }
        guard let podcast else { throw APIError.notFound }
        return podcast
    }
    func isAdministrator() async throws -> Bool { true }
    func addStation(url: String, name: String?) async throws { lock.withLock { _added.append([url, name].compactMap(\.self)) } }
    func deleteStation(id: String) async throws {}
    func addPodcast(url: String) async throws { throw APIError.server(code: 0, message: url.hasSuffix("known") ? "already subscribed" : "the feed could not be read") }
    func deletePodcast(id: String) async throws {}
    func search(_ query: String) async throws -> Catalog { Catalog() }
    func setFavorite(_ starred: Bool, id: String, kind: FavoriteKind) async throws { if favoriteFails { throw APIError.offline } }
    func reportNowPlaying(songID: String) async throws {}
    func reportPlayed(songID: String, at date: Date) async throws { if !online { throw APIError.unreachable }; lock.withLock { _played.append(songID) } }
    func saveQueue(songIDs: [String], currentID: String?, position: Double) async throws {}
    func savedQueue() async throws -> SavedQueue? { saved }
    func artworkData(id: String, size: Int) async throws -> Data { throw APIError.notFound }
    func downloadURL(for song: Song) -> URL { URL(string: "http://share.test/\(song.id)")! }
    func streamURL(for song: Song, quality: AudioQuality, fallback: StreamFallback?) -> URL {
        URL(string: "http://test/\(song.id)?\(fallback == .flac || fallback == nil && song.suffix == "ogg" ? "flac" : fallback == .mp3 ? "mp3" : quality.rawValue)")!
    }
}

/// Answers requests from a closure, without a network.
final class StubProtocol: URLProtocol {
    typealias Handler = @Sendable (URLRequest, String) throws -> (Int, Data)
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]
    private static let lock = NSLock()

    static func session(host: String, _ handler: @escaping Handler) -> URLSession {
        lock.withLock { handlers[host] = handler }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let handler = Self.lock.withLock { Self.handlers[request.url!.host()!]! }
        do {
            let (status, data) = try handler(request, request.httpBodyStream.map(Self.read) ?? "")
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    private static func read(_ stream: InputStream) -> String {
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
        return String(decoding: data, as: UTF8.self)
    }
}

func jpeg(side: CGFloat, color: UIColor = .red) -> Data {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).jpegData(withCompressionQuality: 0.8) {
        color.setFill()
        $0.fill(CGRect(x: 0, y: 0, width: side, height: side))
    }
}
