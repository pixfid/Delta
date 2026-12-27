import AVFoundation
import OSLog

/// AVQueuePlayer with the current item and at most one more: the player
/// buffers the next one ahead and switches to it without stopping the output.
@MainActor
final class AVPlaybackEngine: PlaybackEngine {
    private struct Loaded {
        let id: UUID
        let source: EngineItem
        let item: AVPlayerItem
        let observations: [NSKeyValueObservation]
        let amplifier: Amplifier
    }

    var onEvent: ((EngineEvent) -> Void)?

    private var player = AVQueuePlayer()
    private var playerObservations: [NSKeyValueObservation] = []
    private var timeObserver: Any?
    private var timeInterval = 0.5
    private var current: Loaded?
    private var next: Loaded?
    private var wantsPlay = false
    /// Position to jump to once the item is ready, before any sound.
    private var startPosition: Double?
    private var seekID = 0
    private var isSeeking = false
    private var listeners: [Task<Void, Never>] = []

    init() {
        Task.detached(priority: .userInitiated) { Self.configureSession() }
        setUpPlayer()
        listen()
    }

    var currentTime: Double {
        if let startPosition { return startPosition }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(seconds, 0) : 0
    }

    // MARK: Commands

    func replace(with source: EngineItem, at position: Double, playing: Bool) {
        current = nil
        next = nil
        player.pause()
        player.removeAllItems()
        seekID += 1
        isSeeking = false
        wantsPlay = playing
        startPosition = position > 0.5 ? position : nil
        let loaded = load(source)
        current = loaded
        player.insert(loaded.item, after: nil)
        if playing, startPosition == nil { start() }
    }

    func setNext(_ source: EngineItem?) {
        guard next?.source != source else { return }
        if let next {
            self.next = nil
            player.remove(next.item)
        }
        guard let source, let current else { return }
        let loaded = load(source)
        guard player.canInsert(loaded.item, after: current.item) else { return }
        next = loaded
        player.insert(loaded.item, after: current.item)
        Task { await level(loaded) }
    }

    func play() {
        wantsPlay = true
        if startPosition == nil { start() }
    }

    func pause() {
        wantsPlay = false
        player.pause()
        // A paused broadcast would go on downloading, only to be out of date.
        if current?.source.isLive == true {
            current = nil
            player.removeAllItems()
        }
    }

    func seek(to position: Double) {
        guard let current else { return }
        guard current.item.status == .readyToPlay else {
            startPosition = position
            return
        }
        seekID += 1
        isSeeking = true
        let id = seekID
        // Exact: the server's files are indexed, and a scale that lands
        // somewhere else than the needle showed would feel broken.
        player.seek(to: CMTime(seconds: position, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.seekEnded(id) }
        }
    }

    func setVolume(_ volume: Float) {
        guard let current else { return }
        current.amplifier.volume = volume
        Task { await level(current) }
    }

    func stop() {
        wantsPlay = false
        current = nil
        next = nil
        startPosition = nil
        player.pause()
        player.removeAllItems()
        Task.detached(priority: .utility) {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    func setTimeInterval(_ seconds: Double) {
        guard seconds != timeInterval else { return }
        timeInterval = seconds
        observeTime()
    }

    // MARK: Player

    private func start() {
        // The session talks to the audio daemon, which may take a while to
        // answer, most of all when it has just been restarted.
        Task {
            await Self.activateSession()
            if let current { await level(current) } // before the first sound
            guard wantsPlay, startPosition == nil, current != nil else { return }
            player.play()
        }
    }

    /// Songs that play as they are do without a mix.
    private func level(_ loaded: Loaded) async {
        guard loaded.amplifier.volume != 1, loaded.item.audioMix == nil,
              let track = try? await loaded.item.asset.loadTracks(withMediaType: .audio).first, loaded.item.audioMix == nil else { return }
        loaded.item.audioMix = loaded.amplifier.mix(for: track)
    }

    private nonisolated static func activateSession() async {
        await Task.detached(priority: .userInitiated) {
            configureSession() // again: a restarted daemon has forgotten it
            do {
                try AVAudioSession.sharedInstance().setActive(true)
            } catch {
                Logger.playback.error("audio session: \(error.localizedDescription)")
            }
        }.value
    }

    private func seekEnded(_ id: Int) {
        guard id == seekID else { return } // a newer seek is on its way
        isSeeking = false
        startPosition = nil
        onEvent?(.time(currentTime))
        if wantsPlay, player.rate == 0 { start() }
    }

    private func load(_ source: EngineItem) -> Loaded {
        let item = AVPlayerItem(url: source.url)
        // Enough to ride out a tunnel without downloading a whole album ahead.
        if !source.isLive { item.preferredForwardBufferDuration = 60 }
        let id = source.id
        let status = item.observe(\.status) { [weak self] item, _ in
            let status = item.status
            let failure = (item.error as NSError?).map(Self.classify)
            Task { @MainActor in self?.itemStatusChanged(ObjectIdentifier(item), status, failure) }
        }
        return Loaded(id: id, source: source, item: item, observations: [status], amplifier: Amplifier(volume: source.volume))
    }

    private func itemStatusChanged(_ identity: ObjectIdentifier, _ status: AVPlayerItem.Status, _ failure: EngineFailure?) {
        if let current, ObjectIdentifier(current.item) == identity {
            switch status {
            case .readyToPlay:
                let seconds = current.item.duration.seconds
                if seconds.isFinite, seconds > 0 { onEvent?(.duration(seconds)) }
                if let startPosition { seek(to: startPosition) }
            case .failed:
                onEvent?(.failed(failure ?? .unplayable))
            default: break
            }
        } else if let next, ObjectIdentifier(next.item) == identity, status == .failed {
            // Its turn will come through `finished`, and with it a fresh attempt.
            self.next = nil
            player.remove(next.item)
        }
    }

    private func currentItemChanged() {
        let playing = player.currentItem
        guard let current, playing !== current.item else { return }
        if let next, playing === next.item {
            self.current = next
            self.next = nil
            let seconds = next.item.duration.seconds
            onEvent?(.advanced(next.id))
            if seconds.isFinite, seconds > 0 { onEvent?(.duration(seconds)) }
        } else if playing == nil, current.item.status != .failed {
            self.current = nil
            onEvent?(.finished)
        }
    }

    private nonisolated static func classify(_ error: NSError) -> EngineFailure {
        var current: NSError? = error
        while let e = current {
            if e.domain == NSURLErrorDomain { return .network }
            current = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return .unplayable
    }

    private func setUpPlayer() {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player = AVQueuePlayer()
        player.allowsExternalPlayback = false // AirPlay as audio, not as a video screen
        playerObservations = [
            player.observe(\.timeControlStatus) { [weak self] _, _ in
                Task { @MainActor in self?.reportStatus() }
            },
            player.observe(\.currentItem) { [weak self] _, _ in
                Task { @MainActor in self?.currentItemChanged() }
            },
        ]
        observeTime()
    }

    private func reportStatus() {
        guard current != nil else { return }
        let status: EngineStatus = switch player.timeControlStatus {
        case .playing: .playing
        case .waitingToPlayAtSpecifiedRate: .waiting
        default: wantsPlay ? .waiting : .paused
        }
        onEvent?(.status(status))
        if status == .playing, let current, let (codec, bitRate) = Self.format(of: current.item) { onEvent?(.format(codec: codec, bitRate: current.source.isLive ? nil : bitRate)) }
    }

    /// Read from the stream itself: the server doesn't tell it.
    private static func format(of item: AVPlayerItem) -> (codec: String, bitRate: Int?)? {
        for track in item.tracks.compactMap(\.assetTrack) {
            let formats = track.formatDescriptions as? [CMFormatDescription] ?? []
            if let codec = formats.lazy.compactMap({ codecName($0.mediaSubType.rawValue) }).first {
                return (codec, BitRate.plausible(Double(track.estimatedDataRate)))
            }
        }
        return nil
    }

    nonisolated static func codecName(_ format: AudioFormatID) -> String? {
        switch format {
        case kAudioFormatMPEGLayer3: "MP3"
        case kAudioFormatMPEGLayer2: "MP2"
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_LD, kAudioFormatMPEG4AAC_ELD: "AAC"
        case kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: "HE-AAC"
        case kAudioFormatFLAC: "FLAC"
        case kAudioFormatOpus: "Opus"
        default: nil
        }
    }

    private func observeTime() {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        let interval = CMTime(seconds: timeInterval, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.current != nil, !self.isSeeking, self.startPosition == nil, time.seconds.isFinite else { return }
                self.onEvent?(.time(max(time.seconds, 0)))
            }
        }
    }

    // MARK: Audio session

    private nonisolated static func configureSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        } catch {
            Logger.playback.error("audio category: \(error.localizedDescription)")
        }
    }

    private func listen() {
        listen(to: AVAudioSession.interruptionNotification) { note -> EngineEvent? in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return nil }
            guard type == .ended else { return .interruptionBegan }
            let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            return .interruptionEnded(shouldResume: options.contains(.shouldResume))
        }
        listen(to: AVAudioSession.routeChangeNotification) { note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            return reason == .oldDeviceUnavailable ? .outputLost : nil
        }
        listen(to: AVAudioSession.mediaServicesWereResetNotification) { _ in .servicesReset }
        listen(to: AVPlayerItem.failedToPlayToEndTimeNotification) { note in
            let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
            return .failed(error.map(Self.classify) ?? .network)
        }
    }

    private func listen(to name: Notification.Name, _ translate: @escaping @Sendable (Notification) -> EngineEvent?) {
        listeners.append(Task { [weak self] in
            for await event in NotificationCenter.default.notifications(named: name).compactMap(translate) {
                guard let self else { return }
                if case .servicesReset = event {
                    self.current = nil
                    self.next = nil
                    self.setUpPlayer()
                }
                self.onEvent?(event)
            }
        })
    }

    isolated deinit { listeners.forEach { $0.cancel() } }
}
