#if DEBUG
import SwiftUI
import UIKit

// Sample data for Xcode previews only: the whole file is left out of Release builds.

/// Puts a view into a signed-in app with a small made-up library.
struct PreviewLibrary<Content: View>: View {
    @State private var app: AppModel
    @State private var library: LibrarySession
    @State private var router = Router()
    private let playing: Bool
    private let content: Content

    init(playing: Bool = true, repository: PreviewRepository = PreviewRepository(), @ViewBuilder content: () -> Content) {
        let app = AppModel.preview()
        _app = State(initialValue: app)
        _library = State(initialValue: LibrarySession(account: "preview", repository: repository, engine: PreviewEngine(), settings: app.settings,
                                                      reachability: app.reachability,
                                                      store: LocalStore(directory: .temporaryDirectory.appending(path: UUID().uuidString)),
                                                      transport: DownloadTransport(directory: .temporaryDirectory.appending(path: UUID().uuidString),
                                                                                   configuration: .ephemeral)))
        self.playing = playing
        self.content = content()
    }

    var body: some View {
        content
            .environment(app).environment(app.settings).environment(library).environment(router)
            .tint(.lamp)
            .task { if playing { library.playback.play(PreviewRepository.songs, startAt: 1) } }
    }
}

extension AppModel {
    /// Signed out, and away from the real keychain and settings.
    static func preview() -> AppModel {
        let defaults = UserDefaults(suiteName: "preview")!
        return AppModel(sessions: SessionStore(credentials: PreviewCredentials(), defaults: defaults), settings: SettingsStore(defaults: defaults))
    }
}

private struct PreviewCredentials: CredentialStore {
    func load() -> Session? { nil }
    func save(_ session: Session) throws {}
    func delete() {}
}

/// Reports a song standing at 1:11, without sound.
private final class PreviewEngine: PlaybackEngine {
    var onEvent: ((EngineEvent) -> Void)?
    private(set) var currentTime = 0.0

    func replace(with item: EngineItem, at position: Double, playing: Bool) {
        currentTime = 71
        onEvent?(.duration(214))
        onEvent?(.status(playing ? .playing : .paused))
        onEvent?(.time(currentTime))
    }
    func setNext(_ item: EngineItem?) {}
    func play() { onEvent?(.status(.playing)) }
    func pause() { onEvent?(.status(.paused)) }
    func seek(to position: Double) { currentTime = position; onEvent?(.time(position)) }
    func setVolume(_ volume: Float) {}
    func stop() {}
    func setTimeInterval(_ seconds: Double) {}
}

struct PreviewRepository: MusicRepository {
    /// Every request fails, to look at the error states.
    var fails = false

    static let albums = ["Low Water", "Paper Rooms", "Полярная станция", "Night Bus"].enumerated().map { i, name in
        Album(id: "al\(i)", name: name, artist: artists[i % 2].name, artistID: artists[i % 2].id, artworkID: "cover\(i)", songCount: 5,
              duration: 1070, year: 2011 + i, isStarred: i == 0)
    }
    static let artists = ["Harbour Line", "Молотов и Ко"].enumerated().map { i, name in
        Artist(id: "ar\(i)", name: name, artworkID: "cover\(i)", albumCount: 2, isStarred: false)
    }
    static let songs = ["Tide Table", "Калька", "Slack Water", "A Long Title That Does Not Fit on One Line", "Ebb"].enumerated().map { i, title in
        Song(id: "so\(i)", title: title, artist: artists[0].name, artistID: "ar0", album: albums[0].name, albumID: "al0", track: i + 1, disc: 1,
             duration: 214, artworkID: "cover0", suffix: "flac", isStarred: i == 1, isLossless: true)
    }
    static let playlist = Playlist(id: "pl0", name: "Evening", owner: "delta", songCount: 5, duration: 1070, artworkID: "cover1")

    private func answer<Value>(_ value: Value) throws -> Value {
        if fails { throw APIError.unreachable }
        return value
    }
    private var catalog: Catalog { Catalog(artists: Self.artists, albums: Self.albums, songs: Self.songs) }

    func ping() async throws { try answer(()) }
    func artists() async throws -> [ArtistSection] { try answer(Self.artists.map { ArtistSection(letter: String($0.name.prefix(1)), artists: [$0]) }) }
    func artist(id: String) async throws -> ArtistDetail { try answer(ArtistDetail(artist: Self.artists[0], albums: Self.albums)) }
    func album(id: String) async throws -> AlbumDetail { try answer(AlbumDetail(album: Self.albums[0], songs: Self.songs)) }
    func albums(sort: AlbumSort, genre: String?, offset: Int, count: Int) async throws -> [Album] { try answer(offset == 0 ? Self.albums : []) }
    func topSongs(artist: String, count: Int) async throws -> [Song] { try answer(Self.songs) }
    func randomSongs(count: Int) async throws -> [Song] { try answer(Self.songs) }
    func genres() async throws -> [String] { try answer(["Ambient", "Rock"]) }
    func playlists() async throws -> [Playlist] { try answer([Self.playlist]) }
    func playlist(id: String) async throws -> PlaylistDetail { try answer(PlaylistDetail(playlist: Self.playlist, songs: Self.songs)) }
    func createPlaylist(name: String, songIDs: [String]) async throws -> Playlist { try answer(Self.playlist) }
    func addToPlaylist(id: String, songIDs: [String]) async throws { try answer(()) }
    func editPlaylist(id: String, _ edit: PlaylistEdit) async throws { try answer(()) }
    func deletePlaylist(id: String) async throws { try answer(()) }
    func favorites() async throws -> Catalog { try answer(catalog) }
    func stations() async throws -> [Station] {
        try answer(["Harbour FM", "Ночная волна"].enumerated().map { Station(id: "\($0)", name: $1, genre: "Ambient", bitRate: 128, artworkID: "cover\($0)") })
    }
    func onAir(stationID: String) async throws -> String? { "Hollow Pines — Northbound" }
    func podcasts() async throws -> [Podcast] { try answer([Self.podcast]) }
    func podcast(id: String) async throws -> PodcastDetail {
        try answer(PodcastDetail(podcast: Self.podcast, episodes: (1...3).map {
            Episode(song: Song(id: "pe-\($0)", title: "Episode \($0)", artist: Self.podcast.title, albumID: "pc-0", duration: 2400, artworkID: "cover2", isStarred: false),
                    about: "Tides, and who counts them.", published: Date(timeIntervalSince1970: 1_790_000_000 - Double($0) * 604_800))
        }))
    }
    private static let podcast = Podcast(id: "pc-0", title: "Tide Notes", about: "A weekly talk about the sea.", artworkID: "cover2")
    func isAdministrator() async throws -> Bool { true }
    func addStation(url: String, name: String?) async throws { try answer(()) }
    func deleteStation(id: String) async throws { try answer(()) }
    func addPodcast(url: String) async throws { try answer(()) }
    func deletePodcast(id: String) async throws { try answer(()) }
    func search(_ query: String) async throws -> Catalog { try answer(catalog) }
    func setFavorite(_ starred: Bool, id: String, kind: FavoriteKind) async throws {}
    func reportNowPlaying(songID: String) async throws {}
    func reportPlayed(songID: String, at date: Date) async throws {}
    func saveQueue(songIDs: [String], currentID: String?, position: Double) async throws {}
    func savedQueue() async throws -> SavedQueue? { nil }

    /// A flat two-colour cover, a different one for every id.
    func artworkData(id: String, size: Int) async throws -> Data {
        let hue = Double(id.unicodeScalars.last?.value ?? 0).truncatingRemainder(dividingBy: 10) * 0.17
        let side = Double(size)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).pngData { context in
            UIColor(hue: hue.truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.75, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            UIColor(white: 0.1, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: side * 0.62, width: side, height: side * 0.38))
        }
    }
    func streamURL(for song: Song, quality: AudioQuality, fallback: StreamFallback?) -> URL { URL(string: "http://preview.invalid/\(song.id)")! }
    func downloadURL(for song: Song) -> URL { URL(string: "http://preview.invalid/\(song.id)")! }
}
#endif
