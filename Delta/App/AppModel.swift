import Foundation
import Observation

/// Builds the app's parts and swaps the library when the account changes.
@MainActor @Observable
final class AppModel {
    let sessions: SessionStore
    let settings: SettingsStore
    let reachability = Reachability()
    private(set) var library: LibrarySession?

    init(sessions: SessionStore = SessionStore(), settings: SettingsStore = SettingsStore()) {
        self.sessions = sessions
        self.settings = settings
        reachability.onChange = { [weak self] in
            guard let self, let playback = self.library?.playback else { return }
            playback.qualityChanged()
            if self.reachability.isOnline { playback.networkRestored() }
        }
        reachability.start()
        openLibrary()
    }

    func refreshPodcasts() async {
        guard let downloads = library?.downloads else { return }
        await downloads.checkPodcasts()
        if downloads.followsPodcasts { PodcastRefresh.schedule() }
    }

    /// Called at launch and whenever `sessions.session` changes.
    func openLibrary() {
        let closing = library
        library = nil
        guard let session = sessions.session else {
            if let closing { Task { await closing.close(keepingDownloads: sessions.notice != nil) } }
            return
        }
        let client = APIClient(session: session) { [weak self] in
            Task { @MainActor in self?.sessions.expire(session) }
        }
        library = LibrarySession(account: session.username + "@" + session.baseURL.absoluteString, repository: SubsonicRepository(client: client), engine: AVPlaybackEngine(),
                                 settings: settings, reachability: reachability)
    }
}
