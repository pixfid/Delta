import AVFoundation
import Testing
@testable import Delta

@MainActor struct AudioSessionTests {
    /// The system's audio daemon can crash; after that the session is back to
    /// its defaults, and music would stop with the ring switch off.
    @Test func sessionIsConfiguredAgainAfterADaemonRestart() async throws {
        let session = AVAudioSession.sharedInstance()
        let engine = AVPlaybackEngine()
        #expect(await eventually { session.category == .playback })

        try session.setCategory(.ambient)
        var wasReset = false
        engine.onEvent = { if case .servicesReset = $0 { wasReset = true } }
        try await Task.sleep(for: .milliseconds(50)) // the listeners subscribe in tasks
        NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        #expect(await eventually { wasReset })

        engine.replace(with: EngineItem(id: UUID(), url: URL(string: "http://127.0.0.1:1/x")!), at: 0, playing: true)
        #expect(await eventually { session.category == .playback })
        #expect(session.routeSharingPolicy == .longFormAudio)
        engine.stop()
    }
}
