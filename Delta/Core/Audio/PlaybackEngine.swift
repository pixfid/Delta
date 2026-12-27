import Foundation

struct EngineItem: Equatable, Sendable {
    let id: UUID
    let url: URL
    /// A broadcast: no length, no seeking, and nothing to buffer far ahead.
    var isLive = false
    /// What its samples are multiplied by; may be above 1.
    var volume: Float = 1
}

enum EngineFailure: Equatable, Sendable {
    /// The connection broke; the same item may work later.
    case network
    /// The data isn't audio the system can play.
    case unplayable
}

enum EngineStatus: Sendable { case paused, waiting, playing }

enum EngineEvent: Sendable {
    case status(EngineStatus)
    case time(Double)
    case duration(Double)
    /// What the sound turned out to be coded with, once it plays; kbps when the file tells.
    case format(codec: String, bitRate: Int?)
    /// The next item started by itself.
    case advanced(UUID)
    /// The current item ended and none was queued.
    case finished
    case failed(EngineFailure)
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    /// Headphones unplugged: music must not go on through the speaker.
    case outputLost
    case servicesReset
}

/// Plays one item and holds the next one ready. Knows nothing of the queue,
/// the server or the interface.
@MainActor
protocol PlaybackEngine: AnyObject {
    var onEvent: ((EngineEvent) -> Void)? { get set }
    var currentTime: Double { get }
    func replace(with item: EngineItem, at position: Double, playing: Bool)
    func setNext(_ item: EngineItem?)
    func play()
    func pause()
    func seek(to position: Double)
    /// Changes the current item while it plays.
    func setVolume(_ volume: Float)
    func stop()
    /// How often `time` arrives, in seconds.
    func setTimeInterval(_ seconds: Double)
}
