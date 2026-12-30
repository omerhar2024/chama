// Knows your voice. It learns it from fifteen seconds of your speech and keeps 192 numbers for each microphone, no recording.
// All of that happens on this Mac. What gets through is decided in Gate.swift; until you teach it, that is everything.
import AVFoundation
import CoreML
import FluidAudio

final class Owner {
    enum Lesson { case heard(Int), learned, mixed, failed }
    static let seconds = 15

    /// What speech recognition gets, in order, and when each piece was heard: with somebody else in the room it comes a second late.
    /// *stranger*: the words since then were somebody else's.
    var out: (AVAudioPCMBuffer, Date) -> Void = { _, _ in }, stranger: (Date) -> Void = { _ in }, noted: (String, [String: Any]) -> Void = { _, _ in }
    /// You want it to listen only to you, but it hasn't learned you through this microphone: every one makes a voice sound different.
    var unknown: () -> Void = {}
    private let queue = DispatchQueue(label: "chama.owner", qos: .userInitiated), lock = NSLock()
    private var gate: Gate<(sound: AVAudioPCMBuffer, at: Date)>?, model: CampPlusEmbedder?, small = Small()
    private var pupil: [Float]?, told = 0, tell: (Lesson) -> Void = { _ in }
    private var microphone = "", busy = false, inLine = 0, isTalking = false, fit: Float?

    private let file: URL
    private var known: [String: Known] = [:]

    init(_ folder: URL) {
        file = folder.appendingPathComponent("voice.json")
        known = (try? JSONDecoder().decode([String: Known].self, from: Data(contentsOf: file))) ?? [:]
        Hears.known = !known.isEmpty
    }

    /// Chama speaks now: what is left of its own voice in the microphone is neither you nor a stranger.
    var talking: Bool {
        get { lock.lock(); defer { lock.unlock() }; return isTalking }
        set { lock.lock(); defer { lock.unlock() }; isTalking = newValue }
    }
    /// How well the last sounds fitted your voice; nil if it doesn't look.
    var match: Float? { lock.lock(); defer { lock.unlock() }; return fit }
    private var works: Bool {
        get { lock.lock(); defer { lock.unlock() }; return busy }
        set { lock.lock(); busy = newValue; if !newValue { fit = nil }; lock.unlock() }
    }

    // -- listening ------------------------------------------------------------------------------

    /// The microphone opens, or (nil) you changed your mind about whom to listen to. Every time it starts by letting everything
    /// through: if it should ever take you for somebody else, off and on again helps.
    func begin(_ new: String? = nil) {
        queue.async { [self] in
            keep()
            microphone = new ?? microphone
            (gate, small) = (nil, Small())
            works = pupil != nil
            Hears.known = known[microphone] != nil
            guard Hears.onlyYou else { return }
            guard let v = known[microphone] else { return DispatchQueue.main.async { self.unknown() } }
            guard ready() else { return }
            gate = Gate(v) { [unowned self] in fingerprint($0) }
            works = true
        }
    }
    func end() {
        queue.async { [self] in
            keep()
            (gate, small) = (nil, Small())
            works = false
        }
    }

    func hear(_ b: AVAudioPCMBuffer) {
        let at = Date()
        lock.lock()
        let direct = !busy && inLine == 0  // while older sound is still in line, nothing overtakes it
        if !direct { inLine += 1 }
        let own = isTalking
        lock.unlock()
        if direct { return out(b, at) }
        queue.async { [self] in
            defer { lock.lock(); inLine -= 1; lock.unlock() }
            guard let x = small(b) else { return out(b, at) }
            if pupil != nil, !own { learn(x) }
            guard gate != nil else { return out(b, at) }
            if gate?.waits == false { out(b, at) }
            for (piece, mine) in gate?.hear((b, at), x, talking: own, late: Date().timeIntervalSince(at) > 0.5) ?? [] {
                if !mine, let c = piece.sound.floatChannelData { c[0].update(repeating: 0, count: Int(piece.sound.frameLength)) }
                out(piece.sound, piece.at)
            }
            lock.lock(); fit = gate?.match; lock.unlock()
            if let ago = gate?.stranger {
                noted("stranger", ["match": Double(gate?.match ?? 0)])
                stranger(Date().addingTimeInterval(-ago))
            }
        }
    }

    /// Speech recognition has a new word.
    func word() { queue.async { [self] in gate?.word() } }

    // -- learning -------------------------------------------------------------------------------

    /// Fifteen seconds of speech, wherever it comes from while Chama is silent. The first time the model is fetched: 29 MB.
    func learn(_ tell: @escaping (Lesson) -> Void) {
        queue.async { [self] in
            (self.tell, told, pupil) = (tell, 0, [])
            works = true  // what you say while the model loads waits in line
            guard !ready(fetch: true) else { return }
            (pupil, works) = (nil, gate != nil)
            answer(.failed)
        }
    }
    func stopLearning() { queue.async { [self] in pupil = nil; works = gate != nil } }

    private func learn(_ x: [Float]) {
        pupil! += Gate<Int>.voiced(x[...])
        let s = min(pupil!.count / Gate<Int>.rate, Self.seconds)
        if s > told { told = s; answer(.heard(s)) }
        guard s == Self.seconds, let all = pupil else { return }
        pupil = nil
        guard let l = Known.taught(by: all, print: fingerprint) else { works = gate != nil; return answer(.failed) }
        noted("voice learned", ["apart": Double(l.apart), "usual": Double(l.voice.usual), "kept": l.apart >= 0.35])
        guard l.apart >= 0.35 else { works = gate != nil; return answer(.mixed) }
        known[microphone] = l.voice
        (Hears.known, Hears.onlyYou, gate) = (true, true, nil)
        save()
        begin()
        answer(.learned)
    }
    private func answer(_ l: Lesson) { let tell = tell; DispatchQueue.main.async { tell(l) } }

    private func keep() { if let v = gate?.known { known[microphone] = v; save() } }
    private func save() {
        guard let d = try? JSONEncoder().encode(known) else { return }
        try? d.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    // -- the model ------------------------------------------------------------------------------

    /// On the processor alone: just as fast there, and the graphics chip stays free. Without the model everything passes.
    private func ready(fetch: Bool = false) -> Bool {
        if model != nil { return true }
        return Self.wait {
            let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FluidAudio/Models/campplus-coreml")
            guard fetch || CampPlusModels.modelsExist(at: root) else { return false }
            let folder = try await CampPlusModels.download(), c = MLModelConfiguration()
            c.computeUnits = .cpuOnly
            func part(_ n: String) throws -> MLModel { try MLModel(contentsOf: folder.appendingPathComponent(n + ".mlmodelc"), configuration: c) }
            self.model = CampPlusEmbedder(models: CampPlusModels(preprocessor: try part("CamPlusPreprocessor_v2"), model: try part("CamPlusPlus_v2")))
            return true
        } ?? false
    }
    private func fingerprint(_ x: [Float]) -> Print? { guard let model else { return nil }; return Self.wait { try await model.embed(audio: x) } }

    /// For a queue that has nothing else to do; the model answers in about 15 milliseconds.
    static func wait<T>(_ priority: TaskPriority = .userInitiated, _ work: @escaping () async throws -> T) -> T? {
        let done = DispatchSemaphore(value: 0)
        var result: T?
        Task.detached(priority: priority) { result = try? await work(); done.signal() }
        done.wait()
        return result
    }
}

/// Sound as the models want it: one channel with 16,000 numbers a second.
final class Small {
    private var converter: AVAudioConverter?
    func callAsFunction(_ b: AVAudioPCMBuffer) -> [Float]? {
        let to = AVAudioFormat(standardFormatWithSampleRate: Double(Gate<Int>.rate), channels: 1)!
        if converter == nil || converter?.inputFormat != b.format { converter = AVAudioConverter(from: b.format, to: to) }
        guard let converter, let o = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * to.sampleRate / b.format.sampleRate) + 64) else { return nil }
        var given = false
        converter.convert(to: o, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : b
        }
        return Array(UnsafeBufferPointer(start: o.floatChannelData![0], count: Int(o.frameLength)))
    }
}
