// The microphone, minus whatever this Mac is playing itself: a video or a call is cancelled
// out by the same macOS feature that keeps echo out of FaceTime calls.
import AVFoundation

final class Mic {
    private let engine = AVAudioEngine()
    private(set) var on = false
    var changed: () -> Void = {}

    init() {
        // Headphones plugged in or out: the microphone changed.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            if let self, on, !engine.isRunning { changed() }
        }
    }

    /// Hands over one-channel sound until close(). Returns what went wrong, or nil.
    func open(_ sound: @escaping (AVAudioPCMBuffer) -> Void) -> String? {
        let input = engine.inputNode
        if !input.isVoiceProcessingEnabled, (try? input.setVoiceProcessingEnabled(true)) != nil {
            // Leave the video as loud as it can be; the default turns it down a lot.
            input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
        }
        let f = input.outputFormat(forBus: 0)
        guard f.sampleRate > 0, let mono = AVAudioFormat(standardFormatWithSampleRate: f.sampleRate, channels: 1) else { return "I can't find a microphone." }
        input.installTap(onBus: 0, bufferSize: 1024, format: f) { b, _ in
            // Every channel carries the same cleaned sound; speech recognition wants one.
            guard let from = b.floatChannelData?[0], let one = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: b.frameLength), b.frameLength > 0 else { return }
            one.frameLength = b.frameLength
            one.floatChannelData![0].update(from: from, count: Int(b.frameLength))
            sound(one)
        }
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            return "I couldn't open the microphone."
        }
        on = true
        return nil
    }

    /// 0...1, for the live bar.
    static func loudness(_ b: AVAudioPCMBuffer) -> Float {
        guard let c = b.floatChannelData?[0], b.frameLength > 0 else { return 0 }
        return loudness(UnsafeBufferPointer(start: c, count: Int(b.frameLength)).reduce(0) { $0 + $1 * $1 } / Float(b.frameLength))
    }
    /// Mean square to 0...1.
    static func loudness(_ x: Float) -> Float { min(1, max(0, (10 * log10(x + 1e-9) + 50) / 35)) }

    func close() {
        guard on else { return }
        on = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
    }
}
