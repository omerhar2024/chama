// The good listener. It gets the same sound as speech recognition and works along while you talk: after every new word it goes through all of
// what you have said once more, which takes it a tenth of a second, a third for a whole minute. So its words are there when you stop, and
// they are the ones that count. Whom to believe where the two differ: Words.best.
// First it ran along on trial for some days of real use: of 80 sentences it had 22 right where speech recognition didn't, and 5 wrong
// where that was right.
// Parakeet Ultra (NVIDIA's Parakeet, trained on by Moondream; CC BY 4.0) through FluidAudio, all on this Mac; no sound is kept. Its model is
// never fetched by itself: tools/listener.sh does that. Without it speech recognition goes on alone, as before.
import AVFoundation
import FluidAudio

final class Second {
    static let model = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FluidAudio/Models/parakeet-ultra-coreml")
    private(set) var ready = false
    private let queue = DispatchQueue(label: "chama.second", qos: .userInitiated)
    private var ear: AsrManager?, small = Small()
    private var sound: [Float] = [], end = Date.distantPast  // the last two to four minutes, in memory only, and when the last piece of it was heard
    private static let rate = 16000, keeps = 120 * rate
    private let lock = NSLock()
    private var waiting = 0  // pieces of sound it hasn't taken yet

    /// A few seconds; the very first time the Mac prepares the model for about half a minute.
    func load() {
        guard FileManager.default.fileExists(atPath: Self.model.path) else { return }
        AppLogger.minimumLevel = .warning  // or its library could write what you said into the system's log
        queue.async { [self] in
            ear = (try? AsrModels.loadLocal(from: Self.model, version: .ultra)).map { AsrManager(models: $0) }
            if let ear { for _ in 0..<2 { _ = text(ear, [Float](repeating: 0, count: 2 * Self.rate), []) } }  // the first times are slow
            let there = ear != nil
            DispatchQueue.main.async { self.lock.lock(); self.ready = there; self.lock.unlock() }
        }
    }

    /// *at*: when it was heard. With somebody else in the room it comes a second late.
    func hear(_ b: AVAudioPCMBuffer, _ at: Date) {
        lock.lock(); let full = !ready || waiting > 1000; if !full { waiting += 1 }; lock.unlock()
        guard !full else { return }  // it hangs: better a gap than all the memory
        queue.async { [self] in
            lock.lock(); waiting -= 1; lock.unlock()
            sound += small(b) ?? []
            end = at
            if sound.count > 2 * Self.keeps { sound.removeFirst(sound.count - Self.keeps) }
        }
    }
    func forget() { queue.async { [self] in (sound, small) = ([], Small()) } }
    /// From then on it was somebody else: of that only silence is left.
    func mute(since: Date) { queue.async { [self] in for i in index(since)..<sound.count { sound[i] = 0 } } }
    private func index(_ t: Date) -> Int { min(sound.count, max(0, sound.count - Int(max(-1, min(1000, end.timeIntervalSince(t))) * Double(Self.rate)))) }

    /// Everything said since *from*, with your *names* in mind, and until when it has listened. Answers on the main thread.
    func listen(from: Date, names: [String], _ done: @escaping (_ heard: String, _ until: Date) -> Void) {
        queue.async { [self] in
            let x = Array(sound[index(from)...]), until = end
            let heard = x.count > Self.rate / 2 ? ear.flatMap { text($0, x, names) } ?? "" : ""
            DispatchQueue.main.async { done(heard, until) }
        }
    }
    private func text(_ ear: AsrManager, _ x: [Float], _ names: [String]) -> String? {
        Owner.wait {
            await ear.setCustomVocabulary(names.map { CustomVocabularyTerm(text: $0) })
            var state = TdtDecoderState.make()
            return try await ear.transcribe(x, decoderState: &state, language: .english).text
        }
    }
}
