import AVFoundation
import MediaToolbox

/// Multiplies the samples of one player item. AVPlayer's own volume belongs to the whole
/// player, so it couldn't change exactly where one song passes into the next, and it only lowers.
final class Amplifier: Sendable {
    /// Read on the audio thread, which must not wait for a lock; an aligned Float is written whole.
    nonisolated(unsafe) private let gain: UnsafeMutablePointer<Float>
    var volume: Float {
        get { gain.pointee }
        set { gain.pointee = newValue }
    }

    init(volume: Float) {
        gain = .allocate(capacity: 1)
        gain.initialize(to: volume)
    }

    deinit { gain.deallocate() }

    /// The mix keeps the amplifier alive for as long as it plays.
    func mix(for track: AVAssetTrack) -> AVAudioMix? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: Unmanaged.passRetained(self).toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { Unmanaged<Amplifier>.fromOpaque(MTAudioProcessingTapGetStorage($0)).release() },
            prepare: nil, unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                let volume = Unmanaged<Amplifier>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue().volume
                guard volume != 1 else { return }
                for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                    // Taps on a track are handed 32-bit floats.
                    guard let samples = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    for i in 0..<Int(buffer.mDataByteSize) / MemoryLayout<Float>.size { samples[i] *= volume }
                }
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(nil, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap) == noErr, let tap else {
            Unmanaged.passUnretained(self).release()
            return nil
        }
        let parameters = AVMutableAudioMixInputParameters(track: track), mix = AVMutableAudioMix()
        parameters.audioTapProcessor = tap
        mix.inputParameters = [parameters]
        return mix
    }
}
