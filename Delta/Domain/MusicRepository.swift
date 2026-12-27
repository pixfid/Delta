import Foundation

/// Everything the app needs from the server.
protocol MusicRepository: Sendable {
    func ping() async throws

    func artists() async throws -> [ArtistSection]
    func artist(id: String) async throws -> ArtistDetail
    func album(id: String) async throws -> AlbumDetail
    func albums(sort: AlbumSort, genre: String?, offset: Int, count: Int) async throws -> [Album]
    func topSongs(artist: String, count: Int) async throws -> [Song]
    func randomSongs(count: Int) async throws -> [Song]
    func genres() async throws -> [String]
    func playlists() async throws -> [Playlist]
    func playlist(id: String) async throws -> PlaylistDetail
    func createPlaylist(name: String, songIDs: [String]) async throws -> Playlist
    func addToPlaylist(id: String, songIDs: [String]) async throws
    func editPlaylist(id: String, _ edit: PlaylistEdit) async throws
    func deletePlaylist(id: String) async throws
    func favorites() async throws -> Catalog
    func stations() async throws -> [Station]
    /// What a station says it is playing; nil when it says nothing.
    func onAir(stationID: String) async throws -> String?
    func podcasts() async throws -> [Podcast]
    func podcast(id: String) async throws -> PodcastDetail
    /// Whether this user may change what all users of the server share.
    func isAdministrator() async throws -> Bool
    /// - Parameter name: nil takes the one the station tells about itself.
    func addStation(url: String, name: String?) async throws
    func deleteStation(id: String) async throws
    func addPodcast(url: String) async throws
    func deletePodcast(id: String) async throws
    func search(_ query: String) async throws -> Catalog

    func setFavorite(_ starred: Bool, id: String, kind: FavoriteKind) async throws
    func reportNowPlaying(songID: String) async throws
    func reportPlayed(songID: String, at date: Date) async throws
    func saveQueue(songIDs: [String], currentID: String?, position: Double) async throws
    func savedQueue() async throws -> SavedQueue?

    func artworkData(id: String, size: Int) async throws -> Data
    func streamURL(for song: Song, quality: AudioQuality, fallback: StreamFallback?) -> URL
    /// The original file; a song that is a part of a larger file comes cut out.
    func downloadURL(for song: Song) -> URL
}
