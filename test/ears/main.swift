// Whose words reach Claude while a TV is on? The real Ears, Owner, Gate and voice model. The microphone and speech recognition are
// played here: every tenth of a second of sound carries the word that ends in it, and a word arrives 0.4 s later, unless its sound
// was silenced on the way. Two of Chama's own voices play the people, straight into memory: nothing is heard. Run: test/ears.sh
import AVFoundation
import FluidAudio

// -- played: these stand in for the real ones with the same names ----------------------------------
enum Voice { static var id = "af_heart", speed = 1.0 }
final class Piece: AVAudioPCMBuffer { var word = "" }
func loud(_ b: AVAudioPCMBuffer) -> Bool { UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)).contains { $0 != 0 } }
enum Mute { struct Mic { let id = "test", isDefault = true; static let all = [Mic()] } }
var feed: (AVAudioPCMBuffer) -> Void = { _ in }
final class Mic {
    var changed: () -> Void = {}
    func open(_ sound: @escaping (AVAudioPCMBuffer) -> Void) -> String? { feed = sound; return nil }
    func close() { feed = { _ in } }
    static func loudness(_ b: AVAudioPCMBuffer) -> Float {
        let x = UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)).reduce(0) { $0 + $1 * $1 } / Float(b.frameLength)
        return min(1, max(0, (10 * log10(x + 1e-9) + 50) / 35))
    }
}
var late = 0.4  // seconds from a word to its text
struct Result { struct Text { let formattedString: String }; let bestTranscription: Text, isFinal = false }
final class SFSpeechRecognitionTask { func cancel() {} }
final class SFSpeechAudioBufferRecognitionRequest {
    var requiresOnDeviceRecognition = false, contextualStrings: [String] = [], words: [String] = [], tell: (Result?, Error?) -> Void = { _, _ in }
    func append(_ b: AVAudioPCMBuffer) {
        guard let w = (b as? Piece)?.word, !w.isEmpty, loud(b) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + late) { self.words.append(w); self.tell(Result(bestTranscription: .init(formattedString: self.words.joined(separator: " "))), nil) }
    }
}
final class SFSpeechRecognizer {
    let isAvailable = true
    init?(locale: Locale) {}
    func recognitionTask(with r: SFSpeechAudioBufferRecognitionRequest, resultHandler: @escaping (Result?, Error?) -> Void) -> SFSpeechRecognitionTask { r.tell = resultHandler; return SFSpeechRecognitionTask() }
}

// -- the people ------------------------------------------------------------------------------------
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1 }; print(ok ? "PASS" : "FAIL", what) }
let mono = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!, kokoro = KokoroAneManager(version: .v3)
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("chama-ears-\(getpid())")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
func wait<T>(_ work: @escaping () async throws -> T) throws -> T {
    var r: Swift.Result<T, Error>?
    Task.detached { do { let v = try await work(); DispatchQueue.main.async { r = .success(v) } } catch { DispatchQueue.main.async { r = .failure(error) } } }
    while r == nil { RunLoop.main.run(until: Date() + 0.01) }
    return try r!.get()
}
struct Track { var sound: [Float] = [], words: [String] = [] }  // a word for every tenth of a second, mostly none
func said(_ voice: String, _ text: String, _ db: Float) throws -> Track {
    let f = folder.appendingPathComponent("a.wav")
    try wait { try await kokoro.synthesize(text: text, voice: voice, speed: 1) }.write(to: f)
    let file = try AVAudioFile(forReading: f), b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: b)
    let c = AVAudioConverter(from: b.format, to: mono)!, o = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * 48000 / b.format.sampleRate) + 4096)!
    var given = false
    c.convert(to: o, error: nil) { _, s in s.pointee = given ? .endOfStream : .haveData; defer { given = true }; return given ? nil : b }
    var x = Array(UnsafeBufferPointer(start: o.floatChannelData![0], count: Int(o.frameLength)))
    while let l = x.last, abs(l) < 0.003 { x.removeLast() }
    if let i = x.firstIndex(where: { abs($0) > 0.003 }) { x.removeFirst(i) }
    x += [Float](repeating: 0, count: (4800 - x.count % 4800) % 4800)
    let r = (x.reduce(0) { $0 + $1 * $1 } / Float(x.count)).squareRoot(), w = text.split(separator: " ").map(String.init)
    var words = [String](repeating: "", count: x.count / 4800)
    for (i, one) in w.enumerated() { let at = min(words.count - 1, (i + 1) * words.count / w.count - 1); words[at] += (words[at].isEmpty ? "" : " ") + one }
    return Track(sound: x.map { $0 / r * pow(10, db / 20) }, words: words)
}
func quiet(_ s: Double) -> Track { let n = Int(s * 10); return Track(sound: [Float](repeating: 0, count: n * 4800), words: [String](repeating: "", count: n)) }
func + (a: Track, b: Track) -> Track { Track(sound: a.sound + b.sound, words: a.words + b.words) }
/// Both at once. Where two words fall together, speech recognition gets yours: you are the louder one.
func over(_ a: Track, _ b: Track, at: Double) -> Track {
    var r = a; let i = Int(at * 10)
    for k in b.words.indices where i + k < r.words.count {
        for s in 0..<4800 { r.sound[(i + k) * 4800 + s] += b.sound[k * 4800 + s] }
        r.words[i + k] = b.words[k]  // while you talk, the quieter one isn't understood
    }
    return r
}

try wait { try await kokoro.initialize(prewarm: .stages) }
let talk = ["So this morning I went down to the harbour, because I wanted to see the old boats before they paint them again.", "There was a man with a dog who told me that the green one has been there for sixty years, and I believe him.", "Later I bought bread and two lemons, and on the way home it started to rain, so I waited under a bridge for a while."]
let lesson = try talk.map { try said("am_michael", $0, -26) + quiet(0.3) }.reduce(Track(), +)
let news = try ["The council decided last night that the market will stay open until ten during the whole summer,", "and visitors from the neighbouring towns can leave their cars behind the old station without paying,", "while the buses run every twenty minutes along the river and stop in front of the town hall."].map { try said("af_bella", $0, -34) }.reduce(Track(), +)
let calendar = try said("am_michael", "open my calendar and move the call to Friday afternoon", -26), stop = try said("am_michael", "stop", -26), bakery = try said("am_michael", "write to the bakery that I will be ten minutes late", -26)

Hears.onlyYou = false
let ears = Ears(folder)
var got: [String] = [], nobody = 0, others = 0
ears.said = { got.append($0); print("      ->", $0) }
ears.nobody = { nobody += 1 }
ears.other = { others += 1 }
ears.failed = { print("FAILED:", $0); exit(1) }
var voiceEnd = Date()
func play(_ t: Track, then: Double = 4) {
    (got, nobody, others) = ([], 0, 0)
    let last = t.words.lastIndex { !$0.isEmpty } ?? 0
    let t0 = Date()
    for (k, w) in (t.words + [String](repeating: "", count: Int(then * 10))).enumerated() {
        let p = Piece(pcmFormat: mono, frameCapacity: 4800)!
        p.frameLength = 4800
        p.word = w
        if k < t.words.count { t.sound[(k * 4800)..<((k + 1) * 4800)].withUnsafeBufferPointer { p.floatChannelData![0].update(from: $0.baseAddress!, count: 4800) } } else { p.floatChannelData![0].update(repeating: 0, count: 4800) }
        feed(p)
        if k == last { voiceEnd = Date() }
        RunLoop.main.run(until: t0 + Double(k + 1) / 10)
    }
}
let ramble: [(String, Double)] = [
    ("Okay so, um, I was thinking about the bakery website, and, uh, we need to change the front page.", 1.1), ("The photos are too small, the photos are too small on a phone,", 0.6),
    ("and people don't find the opening hours.", 1.6), ("So first, I want you to ask Claude Code,", 0.9), ("because it had, um, the same problem last year.", 1.3),
    ("Then I want to ask GardenCam if their pictures can go straight into the page.", 1.9), ("My sister said the colors are, uh, a bit cold,", 0.8), ("so maybe we should try something warmer,", 1.2),
    ("like the yellow from the old sign.", 1.4), ("And don't touch the order form yet, that one works,", 0.7), ("I only want the front page and the hours.", 1.5), ("When you are done, show me both versions next to each other.", 0)]
/// Words of *b* that *a* doesn't have, in their order.
func lost(_ a: String, _ b: String) -> [String] {
    let x = words(a), y = words(b)
    var t = [[Int]](repeating: [Int](repeating: 0, count: y.count + 1), count: x.count + 1)
    for i in x.indices.reversed() { for j in y.indices.reversed() { t[i][j] = x[i] == y[j] ? t[i + 1][j + 1] + 1 : max(t[i + 1][j], t[i][j + 1]) } }
    var i = 0, j = 0, out: [String] = []
    while j < y.count { if i < x.count, x[i] == y[j] { i += 1; j += 1 } else if i < x.count, t[i + 1][j] >= t[i][j + 1] { i += 1 } else { out.append(y[j]); j += 1 } }
    return out
}
func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter }.map(String.init) }
/// Are these the words of the order, in their order? And how many are too many?
func extra(_ heard: String, _ order: String) -> Int? {
    var i = 0; let o = words(order), h = words(heard)
    for w in h where i < o.count && w == o[i] { i += 1 }
    return i == o.count ? h.count - o.count : nil
}

ears.open()
play(calendar)
check(got.count == 1 && extra(got[0], "open my calendar and move the call to Friday afternoon") == 0, "before you teach it, it hears you as ever")
var end = ""
ears.owner.learn { switch $0 { case .learned: end = "learned"; case .mixed: end = "mixed"; case .failed: end = "failed"; case .heard: break } }
play(lesson, then: 2)
for _ in 0..<200 where end.isEmpty { RunLoop.main.run(until: Date() + 0.1) }  // on a busy Mac it takes a while
check(end == "learned", "learns you (\(end))")
ears.owner.stopLearning(); ears.listen()

print("-- alone"); play(calendar)
check(got.count == 1 && extra(got[0], "open my calendar and move the call to Friday afternoon") == 0 && others == 0, "alone: your words, nothing else")
print("-- only the news"); play(quiet(1) + news)
check(others == 1 && nobody == 1 && got.isEmpty, "only the news is on: it notices, takes back what it had, and nothing goes to Claude (\(got.count))")
print("-- an order over the news"); play(over(news, calendar, at: 6))
check(got.count == 1 && (extra(got.first ?? "", "open my calendar and move the call to Friday afternoon") ?? 99) <= 3, "your order over the news, with at most three words of the news (\(extra(got.first ?? "", "open my calendar and move the call to Friday afternoon") ?? -1))")
print("-- stop"); play(over(news, stop, at: 5))
check(got.count == 1 && (extra(got.first ?? "", "stop") ?? 99) <= 3, "a short stop too (\(extra(got.first ?? "", "stop") ?? -1) more)")
// The good listener, the real one, from the same sound: from now on its words count, and so does what only it has heard.
let model = FileManager.default.fileExists(atPath: Second.model.path)
if model {
    ears.second.load()
    for _ in 0..<900 where !ears.second.ready { RunLoop.main.run(until: Date() + 0.1) }
    check(ears.second.ready, "the good listener is there")
    ears.own = ["GardenCam", "Zorbix", "Claude Code"]; Words.learn(ears.own)
    var ready: [Double] = [], handed: [Double] = []
    let before = ears.said
    ears.said = { t in ready.append(ears.done ?? 9); handed.append(Date().timeIntervalSince(voiceEnd)); before(t) }
    ears.close(); ears.open(); RunLoop.main.run(until: Date() + 0.5)
    for (order, t) in [(calendar, "open my calendar and move the call to Friday afternoon"), (bakery, "write to the bakery that I will be ten minutes late")] {
        play(order, then: 5)
        check(got.count == 1 && [t, t.replacingOccurrences(of: "ten", with: "10")].contains { extra(got.first ?? "", $0) == 0 } && ears.both.counts == "good", "the good one's sentence, and only that one")
        check(ready.last! < 0.7, String(format: "all of it was there %.2f s after your voice, handed over after %.1f s", ready.last!, handed.last!))
    }
    print("-- a minute of rambling, with um, breaths and names")
    let long = try ramble.map { t, breath in try said("am_michael", t, -26) + quiet(breath) }.reduce(Track(), +), all = ramble.map(\.0).joined(separator: " ")
    let seconds = Double(long.words.count) / 10
    play(long, then: 6)
    let kept = got.joined(separator: " "), missing = lost(kept, Words.clean(all))
    check(got.count == 1, "\(Int(seconds)) seconds with \(ramble.count - 1) breaths of up to two seconds: one piece, not cut off (\(got.count))")
    check(missing.count <= 6, "nothing lost: \(missing.count) of \(words(Words.clean(all)).count) words are different: \(missing)")
    check(!words(kept).contains("um") && !words(kept).contains("uh") && kept.contains("Claude Code") && kept.contains("GardenCam"), "without um, and your names your way")
    check(ready.last! < 0.7, String(format: "all of it was there %.2f s after your voice, handed over after %.1f s", ready.last!, handed.last!))
    print("-- the last words come late"); late = 2; play(calendar, then: 5); late = 0.4
    check(got.count == 1 && extra(got.first ?? "", "open my calendar and move the call to Friday afternoon") == 0 && handed.last! < 2.6, String(format: "speech recognition two seconds behind: nobody waits for it (%.1f s)", handed.last!))
    ears.said = before
} else { print("SKIP the good listener: its model is not on this Mac") }
ears.close(); ears.open(); RunLoop.main.run(until: Date() + 0.5)  // off and on again: everybody counts until it notices
print("-- the news right behind you"); play(bakery + news)
check(got.count == 1 && (extra(got.first ?? "", "write to the bakery that I will be ten minutes late") ?? 99) <= 3, "the news starts right behind you: your words stay, the rest is taken back (\(extra(got.first ?? "", "write to the bakery that I will be ten minutes late") ?? -1) more)")

ears.close()
UserDefaults.standard.removeObject(forKey: "onlyYou")
try? FileManager.default.removeItem(at: folder)
print(failed == 0 ? "ALL GOOD" : "\(failed) FAILED")
exit(failed == 0 ? 0 : 1)
