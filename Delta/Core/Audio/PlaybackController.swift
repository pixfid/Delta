import Foundation
import Observation
import OSLog

/// The single source of truth for playback: owns the queue, drives the
/// engine, reports to the server and to the system.
@MainActor @Observable
final class PlaybackController {
    enum Status: Equatable { case idle, paused, loading, playing, reconnecting, failed }

    private(set) var status: Status = .idle
    private(set) var current: QueueItem?
    private(set) var queue = QueueManager()
    /// A song that couldn't be played, for a short message.
    private(set) var problem: String?
    let clock = PlaybackClock()

    /// Whether the music arrives without loss: the source, unless it is asked for as MP3.
    var isLossless: Bool? {
        guard let current, current.song.kind == .music else { return nil }
        return mp3Streams.contains(current.id) ? false : current.song.isLossless
    }

    private struct Format: Equatable { var codec: String, bitRate: Int? }
    private var format: Format?

    /// How a station or an episode is coded: "MP3 · 128 kbps". Nearly all of them are lossy, so that alone would say nothing.
    var streamFormat: String? {
        guard let song = current?.song, song.kind != .music else { return nil }
        return song.format(codec: format?.codec, bitRate: format?.bitRate)
    }

    /// What the station playing now says is on.
    private(set) var onAir: String?

    /// The line under the title.
    var byline: String? { onAir ?? current?.song.artist }

    var isLive: Bool { current?.song.kind == .station }

    /// Items whose latest stream was asked for as MP3.
    private var mp3Streams: Set<UUID> = []

    var isActive: Bool { status == .playing || status == .loading || status == .reconnecting }

    @ObservationIgnored private let engine: any PlaybackEngine
    @ObservationIgnored private let repository: any MusicRepository
    @ObservationIgnored private let store: LocalStore
    @ObservationIgnored private let history: HistoryStore
    @ObservationIgnored private let quality: () -> AudioQuality
    @ObservationIgnored private let leveling: () -> Leveling
    /// Where a downloaded song is.
    @ObservationIgnored private let localFile: (Song) -> URL?
    @ObservationIgnored private let reports: PlayReports
    @ObservationIgnored private let retryDelays: [Duration]
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private let onAirInterval: Duration

    /// Called when the song, its state or its position jumps: not on every tick.
    @ObservationIgnored var onChange: (() -> Void)?

    /// The engine holds the current song; false after a restart until play.
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var resumesAfterInterruption = false
    @ObservationIgnored private var fallbacks: [UUID: StreamFallback] = [:]
    @ObservationIgnored private var failuresInARow = 0
    /// Reloads since the music last played: the server may answer while the stream keeps breaking.
    @ObservationIgnored private var reloads = 0
    @ObservationIgnored private var recovery: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var listeningIn: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var uploading: Task<Void, Never>?
    /// Seconds of the current song actually heard.
    @ObservationIgnored private var listened: Double = 0
    @ObservationIgnored private var lastTick: Double?
    @ObservationIgnored private var isAnnounced = false
    @ObservationIgnored private var isCounted = false
    @ObservationIgnored private var lastSavedPosition: Double = 0

    init(engine: any PlaybackEngine, repository: any MusicRepository, store: LocalStore, history: HistoryStore,
         quality: @escaping () -> AudioQuality, leveling: @escaping () -> Leveling = { .off },
         localFile: @escaping (Song) -> URL? = { _ in nil }, retryDelays: [Duration] = [1, 2, 4, 8, 15, 30, 30, 60].map { .seconds($0) },
         patience: Duration = .seconds(6), onAirInterval: Duration = .seconds(10)) {
        self.engine = engine
        self.repository = repository
        self.store = store
        self.history = history
        self.quality = quality
        self.leveling = leveling
        self.localFile = localFile
        reports = PlayReports(repository: repository, store: store)
        self.retryDelays = retryDelays
        self.patience = patience
        self.onAirInterval = onAirInterval
        engine.onEvent = { [weak self] in self?.handle($0) }
    }

    // MARK: Starting

    /// - Parameter start: index of the chosen song; nil starts at the top, or anywhere when shuffled.
    func play(_ songs: [Song], startAt start: Int? = nil, shuffled: Bool = false) {
        guard !songs.isEmpty else { return }
        queue = QueueManager(songs: songs, startAt: start, shuffled: shuffled, repeatMode: queue.repeatMode)
        failuresInARow = 0
        startCurrent()
    }

    /// For stations and episodes: a tap on the one playing pauses it instead of losing the place.
    func playOrToggle(_ songs: [Song], startAt start: Int) {
        current?.song.id == songs[start].id ? togglePlay() : play(songs, startAt: start)
    }

    func jump(to id: UUID) {
        guard let index = queue.position(of: id) else { return }
        queue.select(index)
        failuresInARow = 0
        startCurrent()
    }

    /// Brings back the queue of the last run, paused. Falls back to the queue
    /// the server keeps from another device.
    func restore() async {
        Task { await reports.send() }
        if let snapshot: PlaybackSnapshot = await store.load(.queue), !snapshot.queue.isEmpty {
            adopt(snapshot.queue, at: snapshot.position)
        } else if let saved = try? await repository.savedQueue() {
            let index = saved.songs.firstIndex { $0.id == saved.currentID }
            adopt(QueueManager(songs: saved.songs, startAt: index), at: index == nil ? 0 : saved.position)
        }
    }

    private func adopt(_ restored: QueueManager, at position: Double) {
        guard queue.isEmpty, restored.current != nil else { return } // the user was faster
        queue = restored
        setCurrent(restored.current)
        clock.position = isLive ? 0 : position
        status = .paused
        onChange?()
    }

    private func startCurrent(at position: Double = 0, playing: Bool = true) {
        endRecovery()
        guard let item = queue.current else { return finish() }
        problem = nil
        reloads = 0
        setCurrent(item)
        beginSong()
        clock.position = position
        load(item, at: position, playing: playing)
        queueChanged()
    }

    private func load(_ item: QueueItem, at position: Double, playing: Bool) {
        let position = isLive ? 0 : position
        clock.position = position
        isLoaded = true
        setStatus(playing ? .loading : .paused)
        engine.replace(with: engineItem(item), at: position, playing: playing)
        if playing { watch() }
        syncNext()
        onChange?()
    }

    private func setCurrent(_ item: QueueItem?) {
        if current != item {
            current = item
            format = nil
            forgetOnAir()
        }
        clock.duration = Double(item?.song.duration ?? 0)
    }

    private func engineItem(_ item: QueueItem) -> EngineItem {
        let quality = quality(), fallback = fallbacks[item.id]
        let file = fallback == nil ? localFile(item.song) : nil // a file that didn't play is asked for in another form
        let isMP3 = file.map { $0.pathExtension == "mp3" } ?? (quality.mp3BitRate(fallback: fallback) != nil)
        if isMP3 != mp3Streams.contains(item.id) { mp3Streams.formSymmetricDifference([item.id]) }
        return EngineItem(id: item.id, url: file ?? repository.streamURL(for: item.song, quality: quality, fallback: fallback),
                          isLive: item.song.kind == .station, volume: leveling().volume(for: item.song.loudness))
    }

    // MARK: Transport

    func togglePlay() { isActive ? pause() : resume() }

    func resume() {
        guard let item = queue.current else { return }
        resumesAfterInterruption = false
        switch status {
        case .playing, .loading, .reconnecting: return
        case .failed: startCurrent(at: clock.position)
        case .idle, .paused:
            if isLoaded, !isLive { // a broadcast starts anew, from this moment
                setStatus(.loading)
                engine.play()
                watch()
                onChange?()
            } else {
                beginSong()
                load(item, at: clock.position, playing: true)
            }
        }
    }

    func pause() {
        guard isActive else { return }
        let wasReconnecting = status == .reconnecting
        endRecovery()
        watchdog?.cancel()
        engine.pause()
        if wasReconnecting { isLoaded = false }
        setStatus(.paused)
        lastTick = nil
        savePosition()
        uploadQueue(after: .zero)
        onChange?()
    }

    func next() {
        guard let index = queue.nextIndex(automatic: false) else { return finish() }
        turn(to: index)
    }

    /// Back to the start of the song, or to the previous one right at its start.
    func previous() {
        if clock.position <= 3 || isLive, let index = queue.previousIndex() {
            turn(to: index)
        } else {
            seek(to: 0)
        }
    }

    /// What a swipe leads to; nil at the end of the queue.
    func neighbour(forward: Bool) -> QueueItem? {
        guard let index = forward ? queue.nextIndex(automatic: false) : queue.previousIndex(), index != queue.index else { return nil }
        return queue.items[index]
    }

    /// Unlike `previous`, always changes the song.
    func turn(to item: QueueItem) {
        guard let index = queue.position(of: item.id) else { return }
        turn(to: index)
    }

    /// Paused stays paused.
    private func turn(to index: Int) {
        queue.select(index)
        failuresInARow = 0
        startCurrent(playing: isActive || status == .failed)
    }

    func seek(to position: Double) {
        guard current != nil, !isLive else { return }
        let end = clock.duration > 0 ? clock.duration : .infinity
        clock.position = min(max(position, 0), end)
        lastTick = nil
        if isLoaded, status != .reconnecting { engine.seek(to: clock.position) }
        savePosition()
        onChange?()
    }

    // MARK: Queue

    func playNext(_ songs: [Song]) { edit(songs) { $0.playNext(songs) } }
    func append(_ songs: [Song]) { edit(songs) { $0.append(songs) } }

    private func edit(_ songs: [Song], _ change: (inout QueueManager) -> Void) {
        guard !songs.isEmpty else { return }
        let wasEmpty = queue.isEmpty
        change(&queue)
        // "Add to queue" with nothing to add to means "play".
        wasEmpty ? startCurrent() : queueEdited()
    }

    func remove(_ id: UUID) {
        queue.remove(id)
        queueEdited()
    }

    func moveUpcoming(from source: IndexSet, to destination: Int) {
        queue.moveUpcoming(from: source, to: destination)
        queueEdited()
    }

    func clearUpcoming() {
        queue.clearUpcoming()
        queueEdited()
    }

    func toggleShuffle() {
        queue.setShuffled(!queue.isShuffled)
        queueEdited()
    }

    func cycleRepeat() {
        queue.repeatMode = switch queue.repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        queueEdited()
    }

    private func queueEdited() {
        syncNext()
        queueChanged()
        onChange?()
    }

    /// Keeps the engine's next item equal to the queue's.
    private func syncNext() {
        guard isLoaded, status != .reconnecting else { return }
        // A broadcast has no end to join the next item to. Stations and episodes aren't
        // opened before their turn: the server starts downloading an episode at once.
        let next = isLive ? nil : queue.nextIndex(automatic: true).map { queue.items[$0] }
        engine.setNext(next.flatMap { $0.song.kind == .music ? engineItem($0) : nil })
    }

    /// Plays on with another quality from the next song; the current one isn't interrupted.
    func qualityChanged() { syncNext() }

    /// Heard at once, unlike another quality.
    func levelingChanged() {
        guard isLoaded, let current else { return }
        engine.setVolume(leveling().volume(for: current.song.loudness))
        syncNext()
    }

    // MARK: Engine events

    private func handle(_ event: EngineEvent) {
        switch event {
        case .status(let new): engineStatus(new)
        case .time(let seconds): tick(seconds)
        case .duration(let seconds):
            guard !isLive else { return } // the player's guess at what has no end
            clock.duration = seconds
            onChange?()
        case .format(let codec, let bitRate):
            let new = Format(codec: codec, bitRate: bitRate)
            if current?.song.kind != .music, format != new { format = new }
        case .advanced(let id): advanced(to: id)
        case .finished: ended()
        case .failed(let failure): failed(failure)
        case .interruptionBegan:
            let wasActive = isActive
            pause()
            resumesAfterInterruption = wasActive
        case .interruptionEnded(let shouldResume):
            if shouldResume, resumesAfterInterruption { resume() }
            resumesAfterInterruption = false
        case .outputLost: pause()
        case .servicesReset:
            let position = clock.position
            isLoaded = false
            endRecovery()
            if status != .idle { setStatus(.paused) }
            clock.position = position
            onChange?()
        }
    }

    private func engineStatus(_ new: EngineStatus) {
        // While reconnecting only music counts: the player may recover by itself.
        guard isLoaded, status != .failed, status != .reconnecting || new == .playing else { return }
        switch new {
        case .playing:
            watchdog?.cancel()
            failuresInARow = 0
            reloads = 0
            endRecovery()
            setStatus(.playing)
            announce()
        case .waiting:
            guard isActive else { return }
            setStatus(.loading)
            watch()
        case .paused:
            // The system paused it, for example from a car's screen.
            if status == .playing { setStatus(.paused) }
        }
        onChange?()
    }

    private func setStatus(_ new: Status) {
        guard status != new else { return }
        status = new
        switch new {
        case .playing: followOnAir()
        case .loading, .reconnecting: listeningIn?.cancel() // the title stays: it is the same broadcast
        case .idle, .paused, .failed: forgetOnAir()
        }
    }

    /// The server learns the titles from the stream it relays, so they are asked for only while it plays.
    private func followOnAir() {
        listeningIn?.cancel()
        guard isLive, let id = current?.song.id.dropFirst(3) else { return }
        listeningIn = Task { [weak self, repository, onAirInterval] in
            var wait = min(onAirInterval, .seconds(1))
            while true {
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled else { return }
                wait = onAirInterval
                do {
                    let title = try await repository.onAir(stationID: String(id))
                    guard !Task.isCancelled, let self else { return }
                    if title != self.onAir {
                        self.onAir = title
                        self.onChange?()
                    }
                } catch APIError.http(404) {
                    return // a server that doesn't know titles
                } catch {}
            }
        }
    }

    private func forgetOnAir() {
        listeningIn?.cancel()
        if onAir != nil { onAir = nil }
    }

    private func tick(_ seconds: Double) {
        guard isLoaded, status != .reconnecting else { return }
        clock.position = seconds
        if status == .playing {
            if let lastTick, seconds > lastTick, seconds - lastTick < 12 { listened += seconds - lastTick }
            lastTick = seconds
            countIfHeard()
        }
        if abs(seconds - lastSavedPosition) >= 15 { savePosition() }
    }

    private func advanced(to id: UUID) {
        countIfHeard()
        guard let index = queue.position(of: id) else { return ended() }
        queue.select(index)
        setCurrent(queue.current)
        beginSong()
        clock.position = 0
        if status == .playing { announce() }
        syncNext()
        queueChanged()
        onChange?()
    }

    private func ended() {
        if isLive { return reconnect() } // a station doesn't end, it drops
        countIfHeard()
        guard let index = queue.nextIndex(automatic: true) else { return finish() }
        queue.select(index)
        startCurrent()
    }

    /// The end of the queue: back to its first song, paused.
    private func finish() {
        endRecovery()
        watchdog?.cancel()
        engine.stop()
        isLoaded = false
        if !queue.isEmpty {
            queue.select(0)
            setCurrent(queue.current)
        }
        clock.position = 0
        setStatus(queue.isEmpty ? .idle : .paused)
        savePosition()
        queueChanged()
        onChange?()
    }

    /// Stops and forgets everything: the account is being left.
    func reset() {
        for task in [recovery, watchdog, saving, uploading] { task?.cancel() }
        engine.stop()
        isLoaded = false
        queue = QueueManager()
        setCurrent(nil)
        clock.position = 0
        setStatus(.idle)
        onChange?()
    }

    func dismissProblem() { problem = nil }
    func report(_ error: any Error) { problem = error.localizedDescription }

    // MARK: Failures

    private func failed(_ failure: EngineFailure) {
        guard isLoaded, let item = queue.current, status != .reconnecting else { return }
        Logger.playback.notice("playback failed: \(String(describing: failure), privacy: .public)")
        watchdog?.cancel()
        switch failure {
        case .network: reconnect()
        case .unplayable where isLive:
            // A station out of reach, or a slow first answer AVPlayer refuses (-12939) and takes the next time.
            listened > 0 || reloads < 2 ? reconnect() : giveUp()
        case .unplayable:
            if useFallback(item) {
                load(item, at: clock.position, playing: isActive)
            } else {
                skipUnplayable(item)
            }
        }
    }

    /// The next form of the song that is really a different stream: FLAC, then MP3.
    private func useFallback(_ item: QueueItem) -> Bool {
        let failed = engineItem(item).url
        let forms = StreamFallback.allCases
        let rest = fallbacks[item.id].flatMap { forms.firstIndex(of: $0) }.map { forms[($0 + 1)...] } ?? forms[...]
        for form in rest {
            fallbacks[item.id] = form
            if engineItem(item).url != failed { return true }
        }
        return false
    }

    private func skipUnplayable(_ item: QueueItem) {
        failuresInARow += 1
        // A refused password also looks like broken audio: the server answers with JSON.
        Task { try? await repository.ping() }
        if failuresInARow < 3, isActive, let index = queue.nextIndex(automatic: false), queue.items[index].id != item.id {
            queue.select(index)
            startCurrent()
        } else {
            engine.stop()
            isLoaded = false
            setStatus(.failed)
            onChange?()
        }
        problem = unplayable(item.song)
    }

    private func unplayable(_ song: Song?) -> String { String(localized: "“\(song?.title ?? "")” couldn’t be played.") }

    private func reconnect() {
        guard isActive else { isLoaded = false; return }
        guard reloads < retryDelays.count else { return giveUp() }
        if reloads == 0, let item = queue.current, localFile(item.song) != nil {
            // Downloaded while it was streaming: no server needed.
            reloads = 1
            return load(item, at: clock.position, playing: true)
        }
        setStatus(.reconnecting)
        onChange?()
        recovery?.cancel()
        recovery = Task { [weak self, retryDelays, reloadsSoFar = reloads] in
            for delay in retryDelays.dropFirst(reloadsSoFar) {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self else { return }
                if await self.serverAnswers() {
                    guard !Task.isCancelled else { return }
                    return self.reload()
                }
            }
            guard !Task.isCancelled else { return }
            self?.giveUp()
        }
    }

    private func serverAnswers() async -> Bool {
        do { try await repository.ping(); return true } catch { return false }
    }

    private func reload() {
        guard status == .reconnecting, let item = queue.current else { return }
        recovery = nil
        reloads += 1
        load(item, at: clock.position, playing: true)
    }

    private func giveUp() {
        reloads = 0
        engine.stop()
        isLoaded = false
        setStatus(.failed)
        problem = isLive ? unplayable(current?.song) : String(localized: "The connection to the server was lost.")
        onChange?()
    }

    /// The network came back: no need to wait for the next attempt.
    func networkRestored() {
        if status == .reconnecting { reconnectNow() }
        Task { await reports.send() }
    }

    private func reconnectNow() {
        recovery?.cancel()
        recovery = Task { [weak self] in
            guard let self else { return }
            if await self.serverAnswers(), !Task.isCancelled { self.reload() } else if !Task.isCancelled { self.reconnect() }
        }
    }

    private func endRecovery() {
        recovery?.cancel()
        recovery = nil
    }

    /// AVPlayer can wait long on a dead connection without reporting an error:
    /// a silent server means reconnecting, one that answers gets time to convert the song.
    private func watch() {
        watchdog?.cancel()
        watchdog = Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            guard !Task.isCancelled, self?.status == .loading else { return }
            if await self?.serverAnswers() == true { try? await Task.sleep(for: patience * 4) }
            guard !Task.isCancelled, let self, self.status == .loading else { return }
            self.reconnect()
        }
    }

    // MARK: Reporting

    private func beginSong() {
        listened = 0
        lastTick = nil
        isAnnounced = false
        isCounted = false
    }

    private func announce() {
        guard !isAnnounced, let song = current?.song, song.kind == .music else { return }
        isAnnounced = true
        history.add(song)
        Task { try? await repository.reportNowPlaying(songID: song.id) }
    }

    /// Counts a play once half of the song, or four minutes, were heard.
    private func countIfHeard() {
        guard !isCounted, let song = current?.song, song.kind == .music, clock.duration > 0, listened >= min(clock.duration / 2, 240) else { return }
        isCounted = true
        let isLocal = localFile(song) != nil
        Task { await reports.report(song.id, at: .now, keeps: isLocal) }
    }

    // MARK: Saving

    private func queueChanged() {
        saveSoon()
        uploadQueue(after: .seconds(3))
    }

    private func savePosition() {
        lastSavedPosition = clock.position
        saveSoon()
    }

    private func saveSoon() {
        guard saving == nil else { return }
        saving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.saveNow()
        }
    }

    func saveNow() async {
        saving?.cancel()
        saving = nil
        await store.save(PlaybackSnapshot(queue: queue, position: clock.position), to: .queue)
    }

    /// Lets another device continue; the server keeps only songs of the library. A huge queue is sent from the current song on.
    private func uploadQueue(after delay: Duration) {
        uploading?.cancel()
        uploading = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, let index = self.queue.index, self.current?.song.kind == .music else { return }
            let start = self.queue.items.count > 1000 ? index : 0
            let ids = self.queue.items[start...].filter { $0.song.kind == .music }.prefix(1000).map(\.song.id)
            try? await self.repository.saveQueue(songIDs: ids, currentID: self.current?.song.id, position: self.clock.position)
        }
    }

    /// In the background nothing shows the position, so the app wakes up rarely.
    func setForeground(_ foreground: Bool) {
        engine.setTimeInterval(foreground ? 0.5 : 5)
        if !foreground { savePosition() }
    }
}
