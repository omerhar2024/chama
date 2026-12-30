// Chama's own voice, made on this Mac; nothing it says is sent anywhere. One voice, always: Caramel, however late;
// swapping voices between sentences was confusing. Kokoro speaks only if you choose one of its voices, or if Caramel won't
// start at all, and then for good. Never the Mac's built-in voice: it sounds robotic.
import AVFoundation
import FluidAudio

final class Voice: NSObject, AVAudioPlayerDelegate {
    private let model = KokoroAneManager(version: .v3)
    private var short: [String: Data] = [:]  // "Done." and the like, ready at once
    private var sounds: [String: String] = [:]  // how to say the words so far
    private let caramel = Caramel(), node = AVAudioPlayerNode(), pace = AVAudioUnitTimePitch()
    let engine = AVAudioEngine()
    /// What spoke, how long until its first sound, and how often it had to wait for more.
    var noted: ([String: Any]) -> Void = { _ in }
    /// Nothing could say this: show it instead.
    var unspoken: (String) -> Void = { _ in }
    var silent = false { didSet { engine.mainMixerNode.outputVolume = silent ? 0 : 1 } }  // for tests: no sound at all
    private var line: Caramel.Line?, begun = false, given = 0, heard = 0, gaps = 0, pass = 0, skipped = 0
    private var oneVoice: Bool { Voice.id.hasPrefix("caramel") && !caramel.broken }
    private var ready = false, loading = false, waiting: [(text: String, line: Caramel.Line?)] = [], player: AVAudioPlayer?, turn = 0
    private var now = "", ahead: (key: String, wav: Task<Data?, Never>)?  // what it is saying; the next sentence, made meanwhile
    private(set) var held = false
    private(set) var speaking = false { didSet { if oldValue != speaking { changed(speaking) } } }
    var changed: (Bool) -> Void = { _ in }

    static var id: String {
        get { UserDefaults.standard.string(forKey: "voice").flatMap { Voices.all[$0] == nil ? nil : $0 } ?? (Caramel.installed ? "caramel-2-female" : "af_heart") }
        set { UserDefaults.standard.set(newValue, forKey: "voice") }
    }
    private static var kokoro: String { id == "caramel-2-male" ? "am_michael" : id == "caramel-2-female" ? "af_heart" : id }
    static var speed: Double {
        get { let s = UserDefaults.standard.double(forKey: "speed"); return s == 0 ? 1 : s }
        set { UserDefaults.standard.set(min(max(newValue, 0.6), 1.6), forKey: "speed") }
    }

    override init() {
        super.init()
        engine.attach(node)
        engine.attach(pace)
        node.volume = 0.75  // as loud as Kokoro: how its own voice is told from yours was measured with that
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, begun else { return }  // headphones came or went: go on from the same place
            play(from: heard)
        }
    }

    /// Loads the model; the first time ever it is downloaded.
    func load() async -> Bool {
        if await MainActor.run(body: { oneVoice }) {
            await MainActor.run { caramel.start() }
            while await MainActor.run(body: { oneVoice && !caramel.ready }) { try? await Task.sleep(for: .milliseconds(300)) }
            if await MainActor.run(body: { caramel.ready }) { return true }
        }
        return await loadKokoro()
    }

    private func loadKokoro() async -> Bool {
        do {
            Sounds.warm()
            try await model.initialize(prewarm: .stages)
            _ = try await model.synthesize(text: "Ready.", voice: Voice.kokoro)
            await MainActor.run { ready = true }
            for t in ["Done.", "Sent."] { if let w = try? await model.synthesize(text: t, voice: Voice.kokoro, speed: Float(Voice.speed)) { let k = Self.key(t); await MainActor.run { short[k] = w } } }
            return true
        } catch { return false }
    }

    /// How loud it sounds right now, 0...1.
    var level: Float {
        if held { return 0 }
        if let p = player, p.isPlaying { p.updateMeters(); return Mic.loudness(pow(10, p.averagePower(forChannel: 0) / 10)) }
        guard begun, let l = line, let t = node.lastRenderTime, let at = node.playerTime(forNodeTime: t) else { return 0 }
        let i = (skipped + Int(at.sampleTime)) / 960
        return l.loud.indices.contains(i) ? l.loud[i] : 0
    }

    func speak(_ text: String) {
        let mine = oneVoice
        if mine, !begun { wire() }
        // Caramel gets the whole answer at once: it sounds more human, and it invents words around a lone "Morning."
        if mine { waiting.append((text, caramel.say(Voices.sounded(text), Voice.id))) } else { waiting += Voices.sentences(text).map { ($0, nil) } }
        if !speaking { speaking = true; next() } else if player != nil { prepare() }
    }

    /// How much of *now* you have heard, 0...1.
    private var share: Double {
        if let p = player { return p.currentTime / max(0.1, p.duration - Voices.pause) }
        guard begun, let l = line else { return 0 }
        return Double(l.sound.prefix(heard).reduce(0) { $0 + Int($1.frameLength) }) / 48000 / max(0.1, l.ended ? l.seconds : max(l.seconds, Double(now.count) * 0.072))
    }
    /// It is at a question at the end of what it says: an "OK" now is an answer.
    var asks: Bool { speaking && waiting.isEmpty && now.hasSuffix("?") && Voices.left(now, heard: share).count < 2 }
    /// You have heard at least the first second of the last thing it had to say.
    var reached: Bool { !speaking || waiting.isEmpty && Voices.left(now, heard: share).count < 2 && share * Double(now.count) > 15 }

    /// You made a sound: silent at once. If it was only a cough, it goes on, half a second back so that no word is lost.
    func hold() {
        guard speaking, !held else { return }
        held = true
        player?.pause()
        node.pause()
    }
    func release() {
        guard held else { return }
        held = false
        if let p = player { p.currentTime = max(0, p.currentTime - 0.5); p.play() }
        if begun { node.play() }
    }

    /// Returns what you haven't heard, from the start of the sentence it was in.
    @discardableResult func stop() -> String {
        let left = speaking ? (Voices.left(now, heard: share) + waiting.map(\.text)).joined(separator: " ") : ""
        turn += 1
        (held, now, ahead) = (false, "", nil)
        waiting = []
        player?.stop()
        player = nil
        caramel.stop()
        quiet()
        speaking = false
        return left
    }

    /// They said yes before it came to the question: "Would you like me to send it?" came after it had been sent.
    func unask() {
        guard waiting.last?.text.hasSuffix("?") == true else { return }
        waiting.removeLast()
        if waiting.isEmpty { ahead = nil }
    }

    private func next() {
        guard !waiting.isEmpty else { now = ""; quiet(); speaking = false; return }
        let one = waiting.removeFirst()
        now = one.text
        if let l = one.line { live(l, one.text) } else if oneVoice { patient(one.text) } else { whole(one.text) }
    }

    /// Caramel is (re)starting: wait for it, a few seconds. Meanwhile you can read what it wants to say.
    private func patient(_ text: String, _ tries: Int = 0) {
        let mine = turn
        if tries == 8 { unspoken(text) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, mine == turn else { return }
            if !oneVoice { return whole(text) }
            if let l = caramel.say(Voices.sounded(text), Voice.id) { return live(l, text) }
            if tries > 160 { return next() }
            patient(text, tries + 1)
        }
    }

    /// Caramel: heard while it is being made. Late? You can read it after two seconds, and it still says it itself.
    private func live(_ l: Caramel.Line, _ text: String) {
        let mine = turn, asked = Date()
        (line, begun, given, heard, gaps) = (l, false, 0, 0, 0)
        let step = { [weak self, weak l] in
            guard let self, let l, mine == turn, line === l else { return }
            if begun { return give() }
            if l.ended, l.sound.isEmpty {  // it crashed, or had nothing to say
                line = nil
                if !caramel.ready { return patient(text) }
                unspoken(text)
                return next()
            }
            guard l.enough else { return }
            noted(["voice": Voice.id, "wait": Date().timeIntervalSince(asked), "text": text])
            begun = true
            play(from: 0)
        }
        l.changed = step
        step()
        for (after, last) in [(2.0, false), (10.0, true)] {
            DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
                guard let self, mine == turn, line === l, !begun else { return }
                if last { caramel.restart() } else { unspoken(text) }
            }
        }
    }

    /// Straight to the speakers; through the pace changer only if you asked for another speed.
    private func wire() {
        let straight = Voice.speed == 1
        pace.rate = Float(Voice.speed)
        engine.disconnectNodeOutput(node)
        engine.disconnectNodeOutput(pace)
        engine.connect(node, to: straight ? engine.mainMixerNode : pace, format: Caramel.format)
        if !straight { engine.connect(pace, to: engine.mainMixerNode, format: Caramel.format) }
        try? engine.start()
    }

    private func play(from i: Int) {
        pass += 1
        node.stop()
        given = i
        skipped = line?.sound.prefix(i).reduce(0) { $0 + Int($1.frameLength) } ?? 0
        if !engine.isRunning { try? engine.start() }
        guard engine.isRunning else { unspoken(line?.text ?? ""); quiet(); return next() }
        give()
        if !held { node.play() }
    }

    private func give() {
        guard let l = line else { return }
        let mine = pass
        while given < l.sound.count {
            node.scheduleBuffer(l.sound[given], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self, mine == self.pass, self.line === l else { return }
                    self.heard += 1
                    if self.heard == l.sound.count, !l.ended { self.gaps += 1 }
                    self.over()
                }
            }
            given += 1
        }
        over()
    }

    private func over() {
        guard begun, let l = line, l.ended, heard >= l.sound.count else { return }
        if gaps > 0 { noted(["voice": Voice.id, "gaps": gaps, "text": l.text]) }
        (line, begun) = (nil, false)
        next()
    }

    private func quiet() {
        pass += 1
        (line, begun) = (nil, false)
        node.stop()
        engine.pause()
    }

    private func whole(_ sentence: String, tries: Int = 0) {
        let mine = turn, asked = Date()
        guard ready else {
            if !loading { loading = true; Task { _ = await loadKokoro(); await MainActor.run { loading = false } } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, mine == turn else { return }
                if tries > 200 { unspoken(sentence); return next() }
                whole(sentence, tries: tries + 1)
            }
            return
        }
        if let wav = short[Self.key(sentence)] {
            noted(["voice": Voice.kokoro, "wait": 0, "text": sentence])
            return play(wav, sentence)
        }
        let made = ahead?.key == Self.key(sentence) ? ahead!.wav : make(sentence)
        ahead = nil
        Task {
            let wav = await made.value
            await MainActor.run {
                guard mine == self.turn else { return }
                self.noted(["voice": Voice.kokoro, "wait": Date().timeIntervalSince(asked), "text": sentence])
                if let wav, sentence.count < 24 { self.short[Self.key(sentence)] = wav }
                self.play(wav, sentence)
            }
        }
    }

    private func make(_ sentence: String) -> Task<Data?, Never> {
        let p = Sounds.prepare(sentence)
        sounds.merge(p.sounds) { $1 }
        let all = sounds
        return Task {
            await model.setEnglishCustomLexicon(all)
            return try? await model.synthesize(text: p.text, voice: Voice.kokoro, speed: Float(Voice.speed))
        }
    }
    /// The next sentence is made while you hear this one, so there is no gap in between.
    private func prepare() {
        guard ahead == nil, let n = waiting.first, n.line == nil, short[Self.key(n.text)] == nil else { return }
        ahead = (Self.key(n.text), make(n.text))
    }

    private static func key(_ text: String) -> String { "\(kokoro) \(speed) \(text)" }

    private func play(_ wav: Data?, _ text: String) {
        guard let wav, let p = try? AVAudioPlayer(data: Voices.trimmed(wav)) else { unspoken(text); return next() }
        p.delegate = self
        p.volume = silent ? 0 : 1
        p.isMeteringEnabled = true
        player = p
        if !held, !p.play() { player = nil; return next() }
        prepare()
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully _: Bool) { DispatchQueue.main.async { if p === self.player { self.player = nil; self.next() } } }
}
