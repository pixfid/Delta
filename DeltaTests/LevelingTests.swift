import AVFoundation
import Testing
@testable import Delta

struct LevelingRuleTests {
    private let loudness = Loudness(trackGain: -6.0206, albumGain: -12.0412, trackPeak: 0.9, albumPeak: 1)

    @Test func followsTheChosenGain() {
        #expect(Leveling.off.volume(for: loudness) == 1)
        #expect(abs(Leveling.track.volume(for: loudness) - 0.5) < 0.001)
        #expect(abs(Leveling.album.volume(for: loudness) - 0.25) < 0.001)
        #expect(Leveling.track.volume(for: nil) == 1)
        #expect(abs(Leveling.album.volume(for: Loudness(trackGain: -6.0206)) - 0.5) < 0.001, "a song without an album gain uses its own")
    }

    @Test func aQuietSongIsRaisedOnlyToItsPeak() {
        #expect(abs(Leveling.track.volume(for: Loudness(trackGain: 6.0206, trackPeak: 0.25)) - 2) < 0.001)
        #expect(abs(Leveling.track.volume(for: Loudness(trackGain: 12, trackPeak: 0.8)) - 1.25) < 0.001)
        #expect(Leveling.track.volume(for: Loudness(trackGain: 6, trackPeak: 1.1)) == 1, "clipped already: neither raised nor lowered")
        #expect(Leveling.track.volume(for: Loudness(trackGain: 6)) == 1)
    }
}

@MainActor struct LevelingPlaybackTests {
    @Test func everySongGetsItsOwnVolumeAndASwitchIsHeardAtOnce() {
        let engine = FakeEngine(), store = LocalStore(directory: temporaryDirectory())
        var leveling = Leveling.track
        let playback = PlaybackController(engine: engine, repository: FakeRepository(), store: store, history: HistoryStore(store: store),
                                          quality: { .original }, leveling: { leveling })
        var list = songs(2)
        list[0].loudness = Loudness(trackGain: -6.0206)
        list[1].loudness = Loudness(trackGain: -12.0412)
        playback.play(list)
        #expect(abs(engine.item!.volume - 0.5) < 0.001)
        #expect(abs(engine.next!.volume - 0.25) < 0.001)
        leveling = .off
        playback.levelingChanged()
        #expect(engine.item?.volume == 1)
        #expect(engine.next?.volume == 1)
        #expect(engine.replaced == 1, "the music isn't interrupted")
    }

    /// The samples behind the mix the player gets, amplified ones included.
    @Test(arguments: [0.25, 0.8, 2] as [Float]) func theMixMultipliesTheSamples(volume: Float) async throws {
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
        try writeTone(to: file, amplitude: 0.2)
        defer { try? FileManager.default.removeItem(at: file) }
        let asset = AVURLAsset(url: file), track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let output = AVAssetReaderAudioMixOutput(audioTracks: [track], audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
        ])
        output.audioMix = try #require(Amplifier(volume: volume).mix(for: track))
        let reader = try AVAssetReader(asset: asset)
        reader.add(output)
        reader.startReading()
        var peak: Float = 0
        while let data = try output.copyNextSampleBuffer()?.dataBuffer?.dataBytes() {
            data.withUnsafeBytes { peak = $0.bindMemory(to: Float.self).reduce(peak) { max($0, abs($1)) } }
        }
        #expect(abs(peak - 0.2 * volume) < 0.002)
    }

    private func writeTone(to url: URL, amplitude: Float) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 3)!
        buffer.frameLength = buffer.frameCapacity
        for channel in 0..<2 { for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData![channel][i] = amplitude * sin(Float(i) * 0.0627) } }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }
}
