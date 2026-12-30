// Does it learn a voice, and does only that voice get through while somebody else talks? The real model and the real sound path,
// fed the way the microphone does it. Two of Chama's own voices play the people, straight into memory: nothing is heard, no
// microphone is used, no Claude. Run: test/voice.sh
import AVFoundation
import FluidAudio

var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1 }; print(ok ? "PASS" : "FAIL", what) }
let mono = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!, kokoro = KokoroAneManager(version: .v3)
let folder = FileManager.default.temporaryDirectory.appendingPathComponent("chama-voice-\(getpid())")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

/// The main thread has to stay free for answers, so no await out here.
func wait<T>(_ work: @escaping () async throws -> T) throws -> T {
    var r: Result<T, Error>?
    Task.detached { do { let v = try await work(); DispatchQueue.main.async { r = .success(v) } } catch { DispatchQueue.main.async { r = .failure(error) } } }
    while r == nil { RunLoop.main.run(until: Date() + 0.01) }
    return try r!.get()
}
func made(_ voice: String, _ text: String) throws -> [Float] {
    let f = folder.appendingPathComponent("a.wav")
    try wait { try await kokoro.synthesize(text: text, voice: voice, speed: 1) }.write(to: f)
    let file = try AVAudioFile(forReading: f), b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: b)
    let c = AVAudioConverter(from: b.format, to: mono)!, o = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: AVAudioFrameCount(Double(b.frameLength) * 48000 / b.format.sampleRate) + 4096)!
    var given = false
    c.convert(to: o, error: nil) { _, s in s.pointee = given ? .endOfStream : .haveData; defer { given = true }; return given ? nil : b }
    return Array(UnsafeBufferPointer(start: o.floatChannelData![0], count: Int(o.frameLength)))
}
func quieter(_ x: [Float], _ db: Float) -> [Float] { let r = (x.reduce(0) { $0 + $1 * $1 } / Float(x.count)).squareRoot(); return x.map { $0 / r * pow(10, db / 20) } }

try wait { try await kokoro.initialize(prewarm: .stages) }
let long = ["So this morning I went down to the harbour, because I wanted to see the old boats before they paint them again.", "There was a man with a dog who told me that the green one has been there for sixty years, and I believe him.", "Later I bought bread and two lemons, and on the way home it started to rain, so I waited under a bridge for a while.", "I think next week I will take my brother along, he likes that kind of thing more than I do."]
func all(_ v: String, _ lines: [String]) throws -> [Float] { var x: [Float] = []; for l in lines { x += try made(v, l) + [Float](repeating: 0, count: 14400) }; return x }
let you = quieter(try all("am_michael", long), -26), guest = quieter(try all("af_heart", long.reversed()), -34)
let orders = [quieter(try made("am_michael", "Open my calendar and move the call to Friday afternoon."), -26), quieter(try made("am_michael", "Stop."), -26), quieter(try made("am_michael", "Now write to the bakery that I will be ten minutes late."), -26)]
print(String(format: "you talk for %.0f s, the guest for %.0f s", Double(you.count) / 48000, Double(guest.count) / 48000))

let owner = Owner(folder)
var noticed = 0.0, got: [(id: ObjectIdentifier, silent: Bool)] = [], still: [Bool] = [], notes: [String] = [], strangers = 0, lesson: [Int] = [], end = "", keep: [AVAudioPCMBuffer] = []
let lock = NSLock()
func silent(_ b: AVAudioPCMBuffer) -> Bool { UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)).allSatisfy { $0 == 0 } }
func quiet(_ b: AVAudioPCMBuffer) -> Bool { UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)).reduce(0) { $0 + $1 * $1 } / Float(b.frameLength) < 1e-5 }
owner.out = { b, _ in let s = silent(b); lock.lock(); got.append((ObjectIdentifier(b), s)); lock.unlock() }
owner.noted = { k, w in lock.lock(); notes.append("\(k) \(w)"); lock.unlock() }
owner.stranger = { _ in lock.lock(); strangers += 1; noticed = Double(got.count) / 10; lock.unlock() }
/// Three times as fast as real. Gives back which pieces of a tenth of a second got through.
func feed(_ x: [Float]) -> [Bool] {
    lock.lock(); (got, strangers) = ([], 0); lock.unlock(); (keep, still) = ([], [])
    for s in stride(from: 0, to: x.count - 4799, by: 4800) {
        let b = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 4800)!
        b.frameLength = 4800
        x[s..<(s + 4800)].withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: 4800) }
        keep.append(b); still.append(quiet(b)); owner.hear(b)
        if still.count > 5, !still[still.count - 6] { owner.word() }  // speech recognition is half a second behind a voice
        RunLoop.main.run(until: Date() + 0.033)
    }
    RunLoop.main.run(until: Date() + 0.6)
    lock.lock(); defer { lock.unlock() }
    check(got.map(\.id) == keep.prefix(got.count).map { ObjectIdentifier($0) } && keep.count - got.count <= 11, "every piece in its order, none twice, at most a second held back (\(keep.count - got.count) of \(keep.count))")
    return zip(got, still).map { !$0.silent || $1 }  // a pause has nothing to lose
}
func teach(_ x: [Float]) { (lesson, end) = ([], ""); owner.learn { l in switch l { case .heard(let s): lesson.append(s); case .learned: end = "learned"; case .mixed: end = "mixed"; case .failed: end = "failed" } }; _ = feed(x); for _ in 0..<200 where end.isEmpty { RunLoop.main.run(until: Date() + 0.1) } }
Hears.onlyYou = false

owner.begin("built in")
check(feed(Array(guest.prefix(48000 * 4))).allSatisfy { $0 } && strangers == 0, "before you teach it, everything passes")
teach(Array(you.prefix(48000 * 9)) + Array(guest))
check(end == "mixed" && !Hears.known, "two voices in the lesson: it says so and keeps nothing (\(end))")
teach(you)
check(end == "learned" && lesson == Array(1...15) && Hears.known && Hears.onlyYou, "learns you in fifteen seconds (\(end), \(lesson.last ?? 0))")
let file = folder.appendingPathComponent("voice.json"), mode = (try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int) ?? 0
check(mode == 0o600, "the numbers are for you alone (\(String(mode, radix: 8)))")

RunLoop.main.run(until: Date() + 0.3)
check(feed(Array(you.suffix(48000 * 12))).allSatisfy { $0 } && strangers == 0, "alone with you nothing is held back or lost")

// A guest talks all the time; you give three orders in between.
var scene = Array((guest + guest).prefix(48000 * 34)), at: [ClosedRange<Double>] = []
for (o, s) in zip(orders, [8.0, 17.0, 24.0]) { let i = Int(s * 48000); for k in 0..<min(o.count, scene.count - i) { scene[i + k] += o[k] }; at.append(s...(s + Double(o.count) / 48000)) }
owner.begin("built in"); RunLoop.main.run(until: Date() + 0.2)
let through = feed(scene)
let pauses = still
/// Of the pieces with a sound in them.
func part(_ r: ClosedRange<Double>) -> Double { let p = through.enumerated().filter { r.contains((Double($0.offset) + 0.5) / 10) && !pauses[$0.offset] }; return Double(p.filter(\.element).count) / Double(max(1, p.count)) }
check(strangers == 1 && noticed < 6, "notices the guest, once, after \(noticed) s")
for (r, n) in zip(at, ["the first order", "\"stop\"", "the last order"]) { check(part(r) >= 0.9, "\(n) gets through (\(Int(part(r) * 100)) %)") }
// Half a second on each side of an order may still be taken for yours.
let ends = [noticed] + at.map(\.upperBound), starts = at.map(\.lowerBound) + [33.0], leaks = zip(ends, starts).map { part($0 + 0.5...$1 - 0.5) }
check(leaks.allSatisfy { $0 < 0.15 }, "the guest doesn't (\(leaks.map { "\(Int($0 * 100)) %" }.joined(separator: ", ")))")

let again = Owner(folder)
again.begin("built in"); again.out = { _, _ in }
RunLoop.main.run(until: Date() + 1)
check(Hears.known, "knows you after a restart")
again.begin("headset"); RunLoop.main.run(until: Date() + 0.3)
check(!Hears.known, "says that it doesn't know you through another microphone")
Hears.onlyYou = false
owner.begin("built in"); RunLoop.main.run(until: Date() + 0.3)
check(feed(Array(guest.prefix(48000 * 5))).allSatisfy { $0 }, "listening to everyone: the guest gets through again")
UserDefaults.standard.removeObject(forKey: "onlyYou")
print(notes.joined(separator: "\n"))
try? FileManager.default.removeItem(at: folder)
print(failed == 0 ? "ALL GOOD" : "\(failed) FAILED")
exit(failed == 0 ? 0 : 1)
