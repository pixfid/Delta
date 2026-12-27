import Foundation

struct Song: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var title: String
    var artist: String?
    var artistID: String?
    var album: String?
    var albumID: String?
    var track: Int?
    var disc: Int?
    /// Whole seconds, as the server reports them; 0 when unknown.
    var duration: Int
    var artworkID: String?
    /// Container the server sends when nothing is transcoded.
    var suffix: String?
    var isStarred: Bool
    /// Whether the source keeps every sample; nil when the server doesn't tell.
    var isLossless: Bool?
    /// What a station says about its stream, or an episode's size about its file, in kbps.
    var bitRate: Int?
    /// Everyone named in the tag, when there are several.
    var artists: [ArtistLink]?
    var loudness: Loudness?

    /// Stations and episodes play through the same queue but aren't in the library:
    /// no favourites, history, play counts or conversion.
    enum Kind { case music, station, episode }
    /// The server marks them in the id, which saved queues keep as well.
    var kind: Kind { id.hasPrefix("ir-") ? .station : id.hasPrefix("pe-") ? .episode : .music }

    /// "MP3 · 128 kbps". Measured values go first, what the server knows stands in for them.
    func format(codec: String? = nil, bitRate measured: Int? = nil) -> String? {
        let names = ["mp3": "MP3", "m4a": "AAC", "m4b": "AAC", "aac": "AAC", "ogg": "Ogg", "oga": "Ogg", "opus": "Opus", "flac": "FLAC", "wav": "WAV"]
        let parts = [codec ?? suffix.flatMap { names[$0.lowercased()] }, (measured ?? bitRate).map { String(localized: "\($0) kbps") }].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// ReplayGain: how far a song is from the common loudness, in decibels, and its highest sample (1 is full scale).
struct Loudness: Hashable, Codable, Sendable {
    var trackGain: Double?
    var albumGain: Double?
    var trackPeak: Double?
    var albumPeak: Double?
}

enum BitRate {
    /// An average in kbps, or nil when it can't be that of a recording: feeds often tell nonsense about sizes.
    /// Tags and a cover inside the file add a little, so a value close to a usual one is that one.
    static func plausible(_ bitsPerSecond: Double) -> Int? {
        let kbps = bitsPerSecond / 1000
        guard (24...512).contains(kbps) else { return nil }
        let usual = [32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320].min { abs(Double($0) - kbps) < abs(Double($1) - kbps) }!
        return abs(Double(usual) - kbps) <= Double(usual) * 0.04 ? usual : Int(kbps.rounded())
    }
}

enum Leveling: String, CaseIterable, Identifiable, Sendable {
    /// `album` keeps the quiet songs of an album quieter than its loud ones.
    case off, track, album
    var id: String { rawValue }

    /// What the samples are multiplied by. A quiet song is raised only as far as its peak allows.
    func volume(for loudness: Loudness?) -> Float {
        guard self != .off, let loudness else { return 1 }
        let track = (loudness.trackGain, loudness.trackPeak), album = (loudness.albumGain, loudness.albumPeak)
        let (preferred, other) = self == .album ? (album, track) : (track, album)
        let (gain, peak) = preferred.0 == nil ? other : preferred
        guard let gain, gain.isFinite else { return 1 }
        let wanted = pow(10, gain / 20)
        // Without a peak nobody knows how much room is left.
        let room = peak.map { $0 > 0 ? 1 / $0 : .infinity } ?? 1
        return Float(wanted > 1 ? max(1, min(wanted, room)) : wanted)
    }
}

struct Station: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var genre: String?
    var bitRate: Int?
    var artworkID: String?

    var song: Song { Song(id: "ir-" + id, title: name, artist: genre, duration: 0, artworkID: artworkID, isStarred: false, bitRate: bitRate) }
}

struct Podcast: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var about: String?
    var artworkID: String?
}

struct Episode: Identifiable, Hashable, Sendable {
    var song: Song
    var about: String?
    var published: Date?
    /// Bytes, as the feed tells; often wrong or missing.
    var size: Int?
    var id: String { song.id }
}

struct PodcastDetail: Hashable, Sendable {
    let podcast: Podcast
    let episodes: [Episode]
    /// Only what is on the device: the server didn't answer.
    var isPartial = false
}

struct Album: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var name: String
    var artist: String?
    var artistID: String?
    var artworkID: String?
    var songCount: Int
    var duration: Int
    var year: Int?
    var isStarred: Bool
    var artists: [ArtistLink]?
}

struct ArtistLink: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let name: String
}

struct Artist: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var name: String
    var artworkID: String?
    var albumCount: Int
    var isStarred: Bool
}

struct Playlist: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var name: String
    var owner: String
    var songCount: Int
    var duration: Int
    var artworkID: String?
}

/// Changes to a playlist, in the server's terms: places to remove, songs to add at the end.
struct PlaylistEdit: Hashable, Sendable {
    var name: String?
    var removed: [Int] = []
    var added: [String] = []
    var isEmpty: Bool { name == nil && removed.isEmpty && added.isEmpty }
}

extension PlaylistEdit {
    /// - Parameter order: old places of the songs that stay, in their new order.
    /// The server can't move a song, so from the first one out of order on they are
    /// removed and added again. Sending the whole list anew would be simpler, but
    /// would drop songs the playlist keeps for files now missing from the library.
    init(name: String?, songs: [String], order: [Int]) {
        self.name = name
        let kept = Set(zip(order, [-1] + order).prefix { $0 > $1 }.map(\.0))
        removed = songs.indices.filter { !kept.contains($0) }
        added = order.dropFirst(kept.count).map { songs[$0] }
    }
}

struct ArtistSection: Identifiable, Hashable, Sendable {
    let letter: String
    let artists: [Artist]
    var id: String { letter }
}

struct ArtistDetail: Hashable, Sendable {
    let artist: Artist
    let albums: [Album]
}

struct AlbumDetail: Hashable, Sendable {
    let album: Album
    let songs: [Song]
}

struct PlaylistDetail: Hashable, Sendable {
    let playlist: Playlist
    let songs: [Song]
}

/// Results of a search, and the shape of the favourites list.
struct Catalog: Hashable, Sendable {
    var artists: [Artist] = []
    var albums: [Album] = []
    var songs: [Song] = []
    var isEmpty: Bool { artists.isEmpty && albums.isEmpty && songs.isEmpty }
}

/// Something opened from the search results.
enum Found: Identifiable, Hashable, Codable, Sendable {
    case artist(Artist), album(Album), song(Song)

    /// With the kind: the server doesn't promise that ids of different kinds never meet.
    var id: String {
        switch self {
        case .artist(let artist): "artist/" + artist.id
        case .album(let album): "album/" + album.id
        case .song(let song): "song/" + song.id
        }
    }
}

struct SavedQueue: Hashable, Sendable {
    var songs: [Song]
    var currentID: String?
    var position: Double
}

enum AlbumSort: String, CaseIterable, Identifiable, Sendable {
    case artist, name, newest, year, recent, frequent
    var id: String { rawValue }
}

enum FavoriteKind: Sendable { case song, album, artist }

/// What to ask for when the system couldn't play the usual stream.
enum StreamFallback: CaseIterable, Sendable { case flac, mp3 }

enum AudioQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case original, high, medium, low
    var id: String { rawValue }
    /// MP3 bit rate in kbps; nil sends the source.
    var bitRate: Int? {
        switch self {
        case .original: nil
        case .high: 320
        case .medium: 192
        case .low: 128
        }
    }

    /// Bit rate of the MP3 the server is asked for; nil when nothing is lost on the way.
    func mp3BitRate(fallback: StreamFallback?) -> Int? {
        fallback == .flac ? nil : bitRate ?? (fallback == .mp3 ? 320 : nil)
    }
}
