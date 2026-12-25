import Observation

/// Position within the song. Apart from the controller, so that twice a
/// second only the scale redraws, not every view that shows what is playing.
@MainActor @Observable
final class PlaybackClock {
    var position: Double = 0
    var duration: Double = 0
    var progress: Double { duration > 0 ? min(max(position / duration, 0), 1) : 0 }
}
