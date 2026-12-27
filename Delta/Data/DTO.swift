import Foundation

struct EmptyPayload: Decodable, Sendable {}

/// {"subsonic-response": {"status": …, "error": …, <payload>}}
struct Envelope<Payload: Decodable>: Decodable {
    let payload: Payload

    private enum Root: String, CodingKey { case response = "subsonic-response" }
    private enum Keys: CodingKey { case status, error }
    private struct Failure: Decodable { let code: Int; let message: String? }

    init(from decoder: any Decoder) throws {
        let root = try decoder.container(keyedBy: Root.self)
        let head = try root.nestedContainer(keyedBy: Keys.self, forKey: .response)
        if try head.decode(String.self, forKey: .status) != "ok" {
            let failure = try head.decode(Failure.self, forKey: .error)
            throw APIError(code: failure.code, message: failure.message ?? "")
        }
        payload = try root.decode(Payload.self, forKey: .response)
    }

    static func decode(_ data: Data) throws -> Payload {
        do {
            return try JSONDecoder().decode(Self.self, from: data).payload
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.badResponse
        }
    }
}

// Empty lists and fields are absent from the JSON, hence the optionals.

struct ArtistDTO: Decodable, Sendable {
    let id: String, name: String
    let coverArt: String?, albumCount: Int?, starred: String?
    let album: [AlbumDTO]?

    var model: Artist {
        Artist(id: id, name: name, artworkID: coverArt, albumCount: albumCount ?? 0, isStarred: starred != nil)
    }
}

struct AlbumDTO: Decodable, Sendable {
    let id: String, name: String
    let artist: String?, artistId: String?, coverArt: String?, starred: String?
    let songCount: Int?, duration: Int?, year: Int?
    let song: [SongDTO]?
    let artists: [ArtistLink]?

    var model: Album {
        Album(id: id, name: name, artist: artists.several?.names ?? artist, artistID: artistId, artworkID: coverArt, songCount: songCount ?? 0,
              duration: duration ?? 0, year: year, isStarred: starred != nil, artists: artists.several)
    }
}

struct SongDTO: Decodable, Sendable {
    let id: String, title: String
    let artist: String?, artistId: String?, album: String?, albumId: String?
    let track: Int?, discNumber: Int?, duration: Int?
    let coverArt: String?, suffix: String?, starred: String?
    let bitDepth: Int?, bitRate: Int?, samplingRate: Int?, channelCount: Int?, codec: String?, profile: String?
    let artists: [ArtistLink]?
    let replayGain: Loudness?

    /// `suffix` alone doesn't tell: M4A holds ALAC or AAC, and what no player opens,
    /// WMA as well as APE, is announced as the FLAC it will be sent as.
    var isLossless: Bool? {
        if let codec {
            if codec == "dts" { return profile?.contains("MA") == true }
            return ["flac", "alac", "truehd", "mlp", "wavpack", "tta", "ape", "tak", "dst", "wmalossless"].contains(codec)
                || codec.hasPrefix("pcm_") || codec.hasPrefix("dsd_")
        }
        if let bitDepth, bitDepth > 0 { return true } // lossy codecs have none
        // Neither has plain PCM or DSD here, but no lossy codec takes a byte per sample.
        if let bitRate, let samplingRate, let channelCount, samplingRate > 0, channelCount > 0,
           (bitRate + 1) * 1000 > samplingRate * channelCount * 8 { return true } // the server rounds down
        return ["mp3", "m4a", "mp4", "aac", "ogg", "oga", "opus"].contains(suffix?.lowercased()) ? false : nil
    }

    var model: Song {
        Song(id: id, title: title, artist: artists.several?.names ?? artist, artistID: artistId, album: album, albumID: albumId, track: track,
             disc: discNumber, duration: duration ?? 0, artworkID: coverArt, suffix: suffix, isStarred: starred != nil,
             isLossless: isLossless, artists: artists.several, loudness: replayGain)
    }
}

private extension [ArtistLink]? {
    /// One artist needs no list: the tag names them already.
    var several: [ArtistLink]? { flatMap { $0.count > 1 ? $0 : nil } }
}

private extension [ArtistLink] {
    /// Tags separate names in their own ways ("A;B", "A / B", "A feat. B"); the screens in one.
    var names: String { map(\.name).joined(separator: ", ") }
}

struct StationDTO: Decodable, Sendable {
    let id: String, name: String
    let genre: String?, bitRate: Int?, coverArt: String?

    var model: Station {
        // Some stations list every genre there is, for the sake of catalogues.
        let genres = genre?.split(whereSeparator: ",;/|".contains).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } ?? []
        return Station(id: id, name: name, genre: genres.isEmpty ? nil : genres.prefix(3).joined(separator: ", "), bitRate: bitRate, artworkID: coverArt)
    }
}

struct PodcastDTO: Decodable, Sendable {
    struct Episode: Decodable, Sendable {
        let id: String, title: String
        let artist: String?, duration: Int?, coverArt: String?, suffix: String?
        let channelId: String, description: String?, publishDate: String?, size: Int?

        private var bitRate: Int? {
            guard let size, let duration, duration > 0 else { return nil }
            return BitRate.plausible(Double(size) * 8 / Double(duration))
        }

        var model: Delta.Episode {
            Delta.Episode(song: Song(id: id, title: title, artist: artist, albumID: channelId, duration: duration ?? 0, artworkID: coverArt,
                                     suffix: suffix, isStarred: false, bitRate: bitRate),
                          about: description, published: publishDate.flatMap { try? Date($0, strategy: .iso8601) }, size: size)
        }
    }
    let id: String
    let title: String?, url: String?, description: String?, coverArt: String?
    let episode: [Episode]?

    var model: Podcast { Podcast(id: id, title: title ?? url ?? "", about: description, artworkID: coverArt) }
}

struct PlaylistDTO: Decodable, Sendable {
    let id: String, name: String
    let owner: String?, songCount: Int?, duration: Int?, coverArt: String?
    let entry: [SongDTO]?

    var model: Playlist {
        Playlist(id: id, name: name, owner: owner ?? "", songCount: songCount ?? 0, duration: duration ?? 0, artworkID: coverArt)
    }
}

struct CatalogDTO: Decodable, Sendable {
    let artist: [ArtistDTO]?, album: [AlbumDTO]?, song: [SongDTO]?

    var model: Catalog {
        Catalog(artists: artist?.map(\.model) ?? [], albums: album?.map(\.model) ?? [], songs: song?.map(\.model) ?? [])
    }
}

struct ArtistsPayload: Decodable, Sendable {
    struct List: Decodable, Sendable { let index: [Index]? }
    struct Index: Decodable, Sendable { let name: String; let artist: [ArtistDTO]? }
    let artists: List?
}

struct UserPayload: Decodable, Sendable {
    struct User: Decodable, Sendable { let adminRole: Bool? }
    let user: User
}

struct TokenInfoPayload: Decodable, Sendable {
    struct Info: Decodable, Sendable { let username: String }
    let tokenInfo: Info
}

struct ArtistPayload: Decodable, Sendable { let artist: ArtistDTO }
struct AlbumPayload: Decodable, Sendable { let album: AlbumDTO }
struct AlbumListPayload: Decodable, Sendable { let albumList2: CatalogDTO? }
struct SearchPayload: Decodable, Sendable { let searchResult3: CatalogDTO? }
struct StarredPayload: Decodable, Sendable { let starred2: CatalogDTO? }
struct TopSongsPayload: Decodable, Sendable { let topSongs: CatalogDTO? }
struct RandomSongsPayload: Decodable, Sendable { let randomSongs: CatalogDTO? }
struct PlaylistPayload: Decodable, Sendable { let playlist: PlaylistDTO }

struct GenresPayload: Decodable, Sendable {
    struct List: Decodable, Sendable { let genre: [Genre]? }
    struct Genre: Decodable, Sendable { let value: String; let albumCount: Int? }
    let genres: List?
}

struct PlaylistsPayload: Decodable, Sendable {
    struct List: Decodable, Sendable { let playlist: [PlaylistDTO]? }
    let playlists: List?
}

struct StationsPayload: Decodable, Sendable {
    struct List: Decodable, Sendable { let internetRadioStation: [StationDTO]? }
    let internetRadioStations: List?
}

struct PodcastsPayload: Decodable, Sendable {
    struct List: Decodable, Sendable { let channel: [PodcastDTO]? }
    let podcasts: List?
}

struct PlayQueuePayload: Decodable, Sendable {
    struct Queue: Decodable, Sendable { let current: String?; let position: Int64?; let entry: [SongDTO]? }
    let playQueue: Queue?
}

struct OnAirDTO: Decodable, Sendable { let title: String }
