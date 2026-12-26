import CryptoKit
import Foundation
import Observation
import OSLog

/// An album or playlist kept on the device, whole: its page opens without the server.
struct DownloadedCollection: Identifiable, Hashable, Codable, Sendable {
    enum Source: Hashable, Codable, Sendable { case album(Album), playlist(Playlist) }
    var source: Source
    var songs: [Song]

    init(_ detail: AlbumDetail) { source = .album(detail.album); songs = detail.songs }
    init(_ detail: PlaylistDetail) { source = .playlist(detail.playlist); songs = detail.songs }

    var id: String {
        switch source {
        case .album(let album): Self.id(album: album.id)
        case .playlist(let playlist): Self.id(playlist: playlist.id)
        }
    }
    static func id(album: String) -> String { "album/" + album }
    static func id(playlist: String) -> String { "playlist/" + playlist }

    var artworkID: String? {
        switch source {
        case .album(let album): album.artworkID
        case .playlist(let playlist): playlist.artworkID
        }
    }
}

/// Music kept on the device. What the user chose is the truth; the files follow it:
/// whatever is chosen and missing gets downloaded, a file nothing needs any more is deleted.
@MainActor @Observable
final class DownloadsStore {
    struct File: Codable, Hashable, Sendable { var name: String; var size: Int }

    private struct Manifest: Codable, Sendable {
        var account: String
        var collections: [DownloadedCollection] = []
        var singles: [Song] = []
        var files: [String: File] = [:]
    }

    private(set) var collections: [DownloadedCollection] = []
    /// Songs and podcast episodes chosen one by one.
    private(set) var singles: [Song] = []
    private(set) var files: [String: File] = [:]
    /// Songs the server didn't give; asked for again on request and at the next launch.
    private(set) var failed: Set<String> = []

    @ObservationIgnored private let account: String
    @ObservationIgnored private let repository: any MusicRepository
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let transport: DownloadTransport
    @ObservationIgnored private var active: Set<String> = []
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var restoring: Task<Void, Never>?
    @ObservationIgnored private var isAttached = false
    @ObservationIgnored private var covering: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var isClosed = false

    private var directory: URL { transport.directory }

    /// - Parameter account: files of another one are deleted.
    init(account: String, repository: any MusicRepository, settings: SettingsStore, transport: DownloadTransport) {
        self.account = account
        self.repository = repository
        self.settings = settings
        self.transport = transport
    }

    // MARK: What there is

    var isEmpty: Bool { collections.isEmpty && singles.isEmpty }
    var size: Int { files.values.reduce(0) { $0 + $1.size } }

    /// Every chosen song once.
    var songs: [Song] {
        var seen: Set<String> = []
        return (collections.flatMap(\.songs) + singles).filter { seen.insert($0.id).inserted }
    }

    func contains(_ song: Song) -> Bool { files[song.id] != nil }
    func isSingle(_ song: Song) -> Bool { singles.contains { $0.id == song.id } }
    func collection(_ id: String) -> DownloadedCollection? { collections.first { $0.id == id } }

    func album(_ id: String) -> AlbumDetail? {
        guard let kept = collection(DownloadedCollection.id(album: id)), case .album(let album) = kept.source else { return nil }
        return AlbumDetail(album: album, songs: kept.songs)
    }

    func playlist(_ id: String) -> PlaylistDetail? {
        guard let kept = collection(DownloadedCollection.id(playlist: id)), case .playlist(let playlist) = kept.source else { return nil }
        return PlaylistDetail(playlist: playlist, songs: kept.songs)
    }

    /// What is left of a podcast without the server: its downloaded episodes.
    func podcast(_ id: String) -> PodcastDetail? {
        let episodes = singles.filter { $0.kind == .episode && $0.albumID == id }
        guard let first = episodes.first else { return nil }
        return PodcastDetail(podcast: Podcast(id: id, title: first.artist ?? "", artworkID: first.artworkID), episodes: episodes.map { Episode(song: $0) })
    }

    func file(for song: Song) -> URL? { files[song.id].map { directory.appending(path: $0.name) } }

    // MARK: Choosing

    func add(_ collection: DownloadedCollection) {
        if let index = collections.firstIndex(where: { $0.id == collection.id }) { collections[index] = collection } else { collections.insert(collection, at: 0) }
        failed.subtract(collection.songs.map(\.id))
        sync()
    }

    /// A kept album or playlist follows the server whenever its page is opened.
    func refresh(_ collection: DownloadedCollection) {
        guard let kept = self.collection(collection.id), kept != collection else { return }
        add(collection)
    }

    func remove(_ id: DownloadedCollection.ID) {
        collections.removeAll { $0.id == id }
        sync()
    }

    func add(_ song: Song) {
        guard song.kind != .station, !isSingle(song) else { return }
        singles.insert(song, at: 0)
        failed.remove(song.id)
        sync()
    }

    func remove(_ song: Song) {
        singles.removeAll { $0.id == song.id }
        sync()
    }

    func retry() {
        failed = []
        sync()
    }

    /// Downloads not finished yet begin again under the new rule.
    func cellularChanged() {
        let ids = active
        Task {
            await transport.cancel(ids)
            active.subtract(ids)
            sync()
        }
    }

    // MARK: Files

    /// Learns which files there are. Quick, unlike `restore()`, which also waits for the system's download service.
    func read() async {
        let task = reading ?? Task {
            let directory = directory, account = account
            let manifest = await Task.detached { Self.load(directory, account) }.value
            collections = manifest.collections
            singles = manifest.singles
            files = manifest.files
        }
        reading = task
        await task.value
    }

    func restore() async {
        let task = restoring ?? Task {
            await read()
            active = await transport.attach { [weak self] in self?.handle($0) }
            isAttached = true
            sync()
        }
        restoring = task
        await task.value
    }

    private nonisolated static func manifestURL(_ directory: URL) -> URL { directory.appending(path: "manifest.json") }
    private nonisolated static func covers(_ directory: URL) -> URL { directory.appending(path: "Covers") }

    private nonisolated static func load(_ directory: URL, _ account: String) -> Manifest {
        guard let data = try? Data(contentsOf: manifestURL(directory)), var manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              manifest.account == account else {
            try? FileManager.default.removeItem(at: directory)
            return Manifest(account: account)
        }
        let present = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? [])
        manifest.files = manifest.files.filter { present.contains($0.value.name) }
        return manifest
    }

    /// Makes the files match what is chosen.
    private func sync() {
        guard isAttached, !isClosed else { return }
        let songs = songs, wanted = Set(songs.map(\.id))
        for (id, file) in files where !wanted.contains(id) {
            files[id] = nil
            delete(file.name)
        }
        let unwanted = active.subtracting(wanted)
        if !unwanted.isEmpty {
            active.subtract(unwanted)
            Task { await transport.cancel(unwanted) }
        }
        failed.formIntersection(wanted)
        for song in songs where files[song.id] == nil && !active.contains(song.id) && !failed.contains(song.id) {
            active.insert(song.id)
            transport.start(song.id, from: repository.streamURL(for: song, quality: settings.downloadQuality, fallback: nil),
                            as: Self.name(for: song, quality: settings.downloadQuality), cellular: settings.downloadsOnCellular)
        }
        fetchCovers(Set((songs.map(\.artworkID) + collections.map(\.artworkID)).compactMap(\.self)))
        save()
    }

    /// AVPlayer goes by the extension of a local file, so it tells what the server was asked for.
    static func name(for song: Song, quality: AudioQuality) -> String {
        let suffix = song.suffix?.lowercased() ?? ""
        // Episodes come as they are, and an address without an extension is nearly always MP3.
        if song.kind == .episode { return hash(song.id) + "." + (SubsonicRepository.playable.contains(suffix) ? suffix : "mp3") }
        let format = quality.bitRate != nil ? "mp3" : SubsonicRepository.playable.contains(suffix) ? suffix : "flac"
        return hash(song.id) + "." + format
    }

    private nonisolated static func hash(_ id: String) -> String { SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() }

    private func delete(_ name: String) {
        let url = directory.appending(path: name)
        Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: url) }
    }

    private func handle(_ event: DownloadTransport.Event) {
        switch event {
        case .finished(let id, let name, let size):
            active.remove(id)
            guard !isClosed, songs.contains(where: { $0.id == id }) else { return delete(name) } // changed their mind meanwhile
            failed.remove(id)
            files[id] = File(name: name, size: size)
            save()
        case .failed(let id):
            active.remove(id)
            if !isClosed { failed.insert(id) }
        case .caughtUp:
            Task {
                await saveNow()
                AppDelegate.downloadsHandled?()
                AppDelegate.downloadsHandled = nil
            }
        }
    }

    // MARK: Covers

    /// One large picture for each cover; the usual cache makes the small ones from it, and may forget them.
    nonisolated static func cover(_ id: String, in directory: URL) -> Data? {
        try? Data(contentsOf: covers(directory).appending(path: hash(id)))
    }

    private func fetchCovers(_ ids: Set<String>) {
        covering?.cancel()
        let folder = Self.covers(directory), repository = repository
        covering = Task.detached(priority: .utility) {
            let wanted = Dictionary(ids.map { (Self.hash($0), $0) }) { first, _ in first }
            let present = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? [])
            for name in present.subtracting(wanted.keys) { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
            for (name, id) in wanted where !present.contains(name) {
                guard !Task.isCancelled else { return }
                guard let data = try? await repository.artworkData(id: id, size: 1000), !Task.isCancelled else { continue }
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? data.write(to: folder.appending(path: name), options: .atomic)
            }
        }
    }

    // MARK: Saving

    /// Files arrive in bursts, so a moment passes before the list is written.
    private func save() {
        guard saving == nil else { return }
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await self?.saveNow()
        }
    }

    func saveNow() async {
        saving?.cancel()
        saving = nil
        guard !isClosed, isAttached else { return }
        let manifest = Manifest(account: account, collections: collections, singles: singles, files: files)
        var directory = directory
        await Task.detached {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                // The server has it all: gigabytes don't belong in a backup.
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
                try JSONEncoder().encode(manifest).write(to: Self.manifestURL(directory), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                Logger.storage.error("saving downloads failed: \(error.localizedDescription)")
            }
        }.value
    }

    /// - Parameter keepingFiles: signed out by the server, not by the user: gigabytes wait for the new password.
    func close(keepingFiles: Bool) async {
        if keepingFiles { await saveNow() }
        isClosed = true
        saving?.cancel()
        covering?.cancel()
        await transport.cancel()
        if !keepingFiles { try? FileManager.default.removeItem(at: directory) }
    }

    func removeAll() {
        collections = []
        singles = []
        sync()
    }
}
