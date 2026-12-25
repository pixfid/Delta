import MediaPlayer
import UIKit

/// Lock screen, Control Center, headphones: shows what is playing and
/// forwards their buttons.
@MainActor
final class SystemMediaControls {
    private let playback: PlaybackController
    private let artwork: ArtworkCache
    private var artworkID: String?
    private var shownArtwork: MPMediaItemArtwork?
    private var loading: Task<Void, Never>?

    init(playback: PlaybackController, artwork: ArtworkCache) {
        self.playback = playback
        self.artwork = artwork
        connectCommands()
        playback.onChange = { [weak self] in self?.update() }
    }

    private func connectCommands() {
        let center = MPRemoteCommandCenter.shared()
        connect(center.playCommand) { $0.resume() }
        connect(center.pauseCommand) { $0.pause() }
        connect(center.togglePlayPauseCommand) { $0.togglePlay() }
        connect(center.nextTrackCommand) { $0.next() }
        connect(center.previousTrackCommand) { $0.previous() }
        center.changePlaybackPositionCommand.addTarget { [weak playback] event in
            guard let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in playback?.seek(to: position) }
            return .success
        }
    }

    private func connect(_ command: MPRemoteCommand, _ action: @escaping @MainActor @Sendable (PlaybackController) -> Void) {
        command.addTarget { [weak playback] _ in
            Task { @MainActor in if let playback { action(playback) } }
            return .success
        }
    }

    func disconnect() {
        loading?.cancel()
        let center = MPRemoteCommandCenter.shared()
        for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.nextTrackCommand,
                        center.previousTrackCommand, center.changePlaybackPositionCommand] as [MPRemoteCommand] {
            command.removeTarget(nil)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func update() {
        let center = MPNowPlayingInfoCenter.default()
        guard let song = playback.current?.song else {
            center.nowPlayingInfo = nil
            return
        }
        loadArtwork(song.artworkID)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyIsLiveStream: playback.isLive,
            // The system counts on from here by itself.
            MPNowPlayingInfoPropertyElapsedPlaybackTime: playback.clock.position,
            MPNowPlayingInfoPropertyPlaybackRate: playback.status == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
        ]
        if !playback.isLive { info[MPMediaItemPropertyPlaybackDuration] = playback.clock.duration }
        MPRemoteCommandCenter.shared().changePlaybackPositionCommand.isEnabled = !playback.isLive
        info[MPMediaItemPropertyArtist] = playback.byline
        info[MPMediaItemPropertyAlbumTitle] = song.album
        info[MPMediaItemPropertyArtwork] = shownArtwork
        center.nowPlayingInfo = info
        center.playbackState = playback.isActive ? .playing : .paused
    }

    private func loadArtwork(_ id: String?) {
        guard id != artworkID else { return }
        artworkID = id
        shownArtwork = nil
        loading?.cancel()
        guard let id else { return }
        loading = Task {
            guard let image = try? await artwork.image(id, size: 600), !Task.isCancelled, artworkID == id else { return }
            shownArtwork = Self.wrap(image)
            update()
        }
    }

    /// Outside the main actor: the system asks for the picture on its own queue.
    private nonisolated static func wrap(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
