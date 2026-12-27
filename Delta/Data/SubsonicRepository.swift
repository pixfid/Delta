import Foundation

struct SubsonicRepository: MusicRepository {
    let client: APIClient

    func ping() async throws { try await client.perform("ping") }

    func artists() async throws -> [ArtistSection] {
        let payload: ArtistsPayload = try await client.call("getArtists")
        return payload.artists?.index?.map { ArtistSection(letter: $0.name, artists: $0.artist?.map(\.model) ?? []) } ?? []
    }

    func artist(id: String) async throws -> ArtistDetail {
        let payload: ArtistPayload = try await client.call("getArtist", [.init("id", id)])
        return ArtistDetail(artist: payload.artist.model, albums: payload.artist.album?.map(\.model) ?? [])
    }

    func album(id: String) async throws -> AlbumDetail {
        let payload: AlbumPayload = try await client.call("getAlbum", [.init("id", id)])
        return AlbumDetail(album: payload.album.model, songs: payload.album.song?.map(\.model) ?? [])
    }

    func albums(sort: AlbumSort, genre: String?, offset: Int, count: Int) async throws -> [Album] {
        var parameters: [URLQueryItem] = [.init("size", count), .init("offset", offset)]
        switch sort {
        case .artist: parameters.append(.init("type", "alphabeticalByArtist"))
        case .name: parameters.append(.init("type", "alphabeticalByName"))
        case .newest: parameters.append(.init("type", "newest"))
        case .recent: parameters.append(.init("type", "recent"))
        case .frequent: parameters.append(.init("type", "frequent"))
        case .year: // from > to sorts newest first
            parameters += [.init("type", "byYear"), .init("fromYear", 9999), .init("toYear", 0)]
        }
        if let genre { parameters.append(.init("genre", genre)) }
        let payload: AlbumListPayload = try await client.call("getAlbumList2", parameters)
        return payload.albumList2?.model.albums ?? []
    }

    func topSongs(artist: String, count: Int) async throws -> [Song] {
        let payload: TopSongsPayload = try await client.call("getTopSongs", [.init("artist", artist), .init("count", count)])
        return payload.topSongs?.model.songs ?? []
    }

    func randomSongs(count: Int) async throws -> [Song] {
        let payload: RandomSongsPayload = try await client.call("getRandomSongs", [.init("size", count)])
        return payload.randomSongs?.model.songs ?? []
    }

    func genres() async throws -> [String] {
        let payload: GenresPayload = try await client.call("getGenres")
        return payload.genres?.genre?.filter { ($0.albumCount ?? 0) > 0 }.map(\.value) ?? []
    }

    func playlists() async throws -> [Playlist] {
        let payload: PlaylistsPayload = try await client.call("getPlaylists")
        return payload.playlists?.playlist?.map(\.model) ?? []
    }

    func playlist(id: String) async throws -> PlaylistDetail {
        let payload: PlaylistPayload = try await client.call("getPlaylist", [.init("id", id)])
        return PlaylistDetail(playlist: payload.playlist.model, songs: payload.playlist.entry?.map(\.model) ?? [])
    }

    // Neither is repeated on a lost connection: the server may have done it already.
    func createPlaylist(name: String, songIDs: [String]) async throws -> Playlist {
        let payload: PlaylistPayload = try await client.call("createPlaylist", [.init("name", name)] + songIDs.map { .init("songId", $0) }, retries: false)
        return payload.playlist.model
    }

    func addToPlaylist(id: String, songIDs: [String]) async throws {
        try await client.perform("updatePlaylist", [.init("playlistId", id)] + songIDs.map { .init("songIdToAdd", $0) }, retries: false)
    }

    /// One request: the server applies all of it or nothing. It removes first and adds at the end.
    func editPlaylist(id: String, _ edit: PlaylistEdit) async throws {
        try await client.perform("updatePlaylist", [.init("playlistId", id)] + (edit.name.map { [.init("name", $0)] } ?? [])
            + edit.removed.map { .init("songIndexToRemove", $0) } + edit.added.map { .init("songIdToAdd", $0) }, retries: false)
    }

    func deletePlaylist(id: String) async throws { try await client.perform("deletePlaylist", [.init("id", id)], retries: false) }

    func favorites() async throws -> Catalog {
        let payload: StarredPayload = try await client.call("getStarred2")
        return payload.starred2?.model ?? Catalog()
    }

    func stations() async throws -> [Station] {
        let payload: StationsPayload = try await client.call("getInternetRadioStations")
        return payload.internetRadioStations?.internetRadioStation?.map(\.model) ?? []
    }

    func onAir(stationID: String) async throws -> String? {
        let answer: OnAirDTO = try await client.get("api/radio/\(stationID)/now")
        // Between songs some stations send a bare " - ".
        return answer.title.contains { $0.isLetter || $0.isNumber } ? answer.title : nil
    }

    func podcasts() async throws -> [Podcast] {
        let payload: PodcastsPayload = try await client.call("getPodcasts", [.init("includeEpisodes", "false")])
        return payload.podcasts?.channel?.map(\.model) ?? []
    }

    func podcast(id: String) async throws -> PodcastDetail {
        let payload: PodcastsPayload = try await client.call("getPodcasts", [.init("id", id)])
        guard let channel = payload.podcasts?.channel?.first else { throw APIError.notFound }
        return PodcastDetail(podcast: channel.model, episodes: channel.episode?.map(\.model) ?? [])
    }

    func isAdministrator() async throws -> Bool {
        let payload: UserPayload = try await client.call("getUser", [.init("username", client.session.username)])
        return payload.user.adminRole == true
    }

    // The server opens the stream or the feed before it answers.
    func addStation(url: String, name: String?) async throws {
        try await client.perform("createInternetRadioStation", [.init("streamUrl", url)] + (name.map { [.init("name", $0)] } ?? []), retries: false, timeout: 60)
    }

    func deleteStation(id: String) async throws { try await client.perform("deleteInternetRadioStation", [.init("id", id)], retries: false) }

    func addPodcast(url: String) async throws { try await client.perform("createPodcastChannel", [.init("url", url)], retries: false, timeout: 60) }

    func deletePodcast(id: String) async throws { try await client.perform("deletePodcastChannel", [.init("id", id)], retries: false) }

    func search(_ query: String) async throws -> Catalog {
        let payload: SearchPayload = try await client.call("search3", [
            .init("query", query), .init("artistCount", 12), .init("albumCount", 24), .init("songCount", 60),
        ])
        return payload.searchResult3?.model ?? Catalog()
    }

    func setFavorite(_ starred: Bool, id: String, kind: FavoriteKind) async throws {
        let name = switch kind {
        case .song: "id"
        case .album: "albumId"
        case .artist: "artistId"
        }
        try await client.perform(starred ? "star" : "unstar", [.init(name, id)])
    }

    func reportNowPlaying(songID: String) async throws {
        try await client.perform("scrobble", [.init("id", songID), .init("submission", "false")])
    }

    func reportPlayed(songID: String, at date: Date) async throws {
        // Not repeated on a lost connection: the play could be counted twice.
        try await client.perform("scrobble", [.init("id", songID), .init("time", Int(date.timeIntervalSince1970 * 1000))], retries: false)
    }

    func saveQueue(songIDs: [String], currentID: String?, position: Double) async throws {
        var parameters = songIDs.map { URLQueryItem("id", $0) }
        if let currentID { parameters.append(.init("current", currentID)) }
        parameters.append(.init("position", Int(position * 1000)))
        try await client.perform("savePlayQueue", parameters)
    }

    func savedQueue() async throws -> SavedQueue? {
        let payload: PlayQueuePayload = try await client.call("getPlayQueue")
        guard let queue = payload.playQueue, let songs = queue.entry, !songs.isEmpty else { return nil }
        return SavedQueue(songs: songs.map(\.model), currentID: queue.current, position: Double(queue.position ?? 0) / 1000)
    }

    func artworkData(id: String, size: Int) async throws -> Data {
        try await client.data("getCoverArt", [.init("id", id), .init("size", size)])
    }

    /// Containers AVPlayer opens. Anything else (Ogg, Opus, Matroska, WMA) is asked for as FLAC.
    static let playable: Set<String> = ["flac", "mp3", "m4a", "mp4", "aac", "wav", "aif", "aiff"]

    func streamURL(for song: Song, quality: AudioQuality, fallback: StreamFallback?) -> URL {
        var parameters: [URLQueryItem] = [.init("id", song.id)]
        guard song.kind == .music else { return client.url("stream", parameters) } // sent as they are
        let suffix = song.suffix?.lowercased() ?? ""
        if let bitRate = quality.mp3BitRate(fallback: fallback) {
            parameters += [.init("format", "mp3"), .init("maxBitRate", bitRate)]
        } else if fallback == .flac || !suffix.isEmpty && !Self.playable.contains(suffix) {
            parameters.append(.init("format", "flac"))
        }
        return client.url("stream", parameters)
    }

    func downloadURL(for song: Song) -> URL { client.url("download", [.init("id", song.id)]) }
}

private extension URLQueryItem {
    init(_ name: String, _ value: String) { self.init(name: name, value: value) }
    init(_ name: String, _ value: Int) { self.init(name: name, value: String(value)) }
}
