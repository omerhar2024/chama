// Does an answer of three points survive noise and an "OK", and does it still fall silent when you mean it?
// The real voice and the real rules, with the volume at zero: nothing is heard, no microphone is used, no Claude.
// The microphone is played by numbers: how loud it is, and when words come in. Run: test/speech.sh
import AppKit

let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
UserDefaults.standard.set("af_heart", forKey: "voice")
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1 }; print(ok ? "PASS" : "FAIL", what) }

let voice = Voice(); voice.silent = true
let floor = Floor(voice)
var started: [(text: String, at: Date)] = [], diary: [String] = [], level: Float = 0.2, t0 = Date(), quietAt = Date()
voice.noted = { started.append(($0["text"] as? String ?? "", Date())) }
voice.changed = { floor.changed(talking: $0); if !$0 { quietAt = Date() } }
floor.noted = { diary.append("\($0): \($1["not heard"] ?? $1["text"] ?? "")") }
Timer.scheduledTimer(withTimeInterval: 1.0 / 24, repeats: true) { _ in floor.sound(level) }
@discardableResult func run(_ s: Double, until: () -> Bool = { false }) -> Bool { let e = Date() + s; while Date() < e { if until() { return true }; RunLoop.main.run(until: Date() + 0.01) }; return until() }
func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
func noise(_ at: Double, _ long: Double = 0.4) { after(at) { level = 0.7 }; after(at + long) { level = 0.2 } }
/// You say something over it: loud at once, the words half a second later. True if they took the floor.
var took: [Bool] = []
func say(_ words: String, _ at: Double, loud: Bool = true) { if loud { noise(at, 0.5) }; after(at + 0.6) { took.append(floor.takes(words, asking: false)) } }

let points = ["Three things.", "I start safe steps, like opening an app, while you're still talking.", "I wait less after an app opens.", "And I reconnect by myself if Claude drops.", "In tests, my first step came after 1.1 seconds instead of 1.6."]
let answer = points.joined(separator: " ")  // an answer like this was once cut off after the second sentence
func scene(_ name: String) { voice.stop(); run(0.3); print("--", name); (started, diary, took, level, t0) = ([], [], [], 0.2, Date()) }
func heard() -> [String] { started.map(\.text) }

var ok = false
Task { let r = await voice.load(); await MainActor.run { ok = r } }
check(run(90) { ok }, "the voice is ready")
voice.speak("Warming up. Now it is warm."); run(10) { !voice.speaking }

scene("three points, nothing else")
voice.speak(answer); run(40) { !voice.speaking }
let plain = quietAt.timeIntervalSince(t0)
check(heard() == points, "says every point, without being asked (\(heard().count) of \(points.count))")
print("   from one sentence to the next:", zip(started, started.dropFirst()).map { String(format: "%.2f", $1.at.timeIntervalSince($0.at)) }.joined(separator: ", "), String(format: "s; all of it %.1f s", plain))

scene("noise in the room, five times")
for t in [1.0, 3.0, 5.0, 7.5, 10.0] { noise(t) }
voice.speak(answer); var pauses = 0, was = false; run(40) { if voice.held, !was { pauses += 1 }; was = voice.held; return !voice.speaking }
check(heard() == points && diary.isEmpty, "noise doesn't cut it off")
check(pauses == 1 && quietAt.timeIntervalSince(t0) < plain + 2.3, String(format: "and makes it pause once, not five times (%d, %.1f s longer)", pauses, quietAt.timeIntervalSince(t0) - plain))

scene("OK in the middle, and uh-huh")
say("OK", 2.5); say("Uh-huh", 6)
voice.speak(answer); run(40) { !voice.speaking }
check(heard() == points && took == [false, false] && diary.isEmpty, "OK doesn't cut it off (\(took))")
check(quietAt.timeIntervalSince(t0) < plain + 3, String(format: "and it goes on at once (%.1f s longer for both)", quietAt.timeIntervalSince(t0) - plain))
check(floor.passes("Uh-huh") && !floor.passes("Uh-huh and two"), "the OK itself needs no answer")

scene("a word that is really its own voice, or far away")
say("three thing", 3.5, loud: false)
voice.speak(answer); run(40) { !voice.speaking }
check(heard() == points && took == [false], "faint scraps don't cut it off")

scene("a real question")
say("what about the second one", 3)
voice.speak(answer); run(3.3); let still = voice.held; run(20) { !voice.speaking }
check(still, "falls silent a moment after you begin")
check(took == [true] && quietAt.timeIntervalSince(t0) < 3.8, String(format: "your words end it (%.1f s after you began)", quietAt.timeIntervalSince(t0) - 3))
check(floor.unheard == points[1...].joined(separator: " "), "knows what you didn't hear, from the sentence it was in: \(floor.unheard)")
let more = floor.rest(); check(more != nil && floor.rest() == nil && floor.unheard.isEmpty, "and can go on with it, once")

scene("a noise that is taken for words")
say("the", 5)
voice.speak(answer); run(20) { !voice.speaking }
let first = heard(); if let r = floor.rest() { voice.speak(r) }; run(40) { !voice.speaking }
check(took == [true] && Set(heard()) == Set(points) && heard().last == points.last, "Claude ignores it, and it goes on by itself: \(first.count) sentences, then \(heard().count - first.count)")

scene("stop")
say("stop", 3)
voice.speak(answer); run(20) { !voice.speaking }; floor.silence("stop")
check(took == [true] && floor.rest() == nil && !floor.unheard.isEmpty, "stop ends it, and it doesn't start again by itself")

scene("the first sentence while the rest is still being written")
floor.begins(points[0]); voice.speak(points[0]); after(0.6) { if let r = floor.ends(answer) { voice.speak(r) } }
run(40) { started.count == points.count && !voice.speaking }
check(heard() == points, "says all of it, nothing twice (\(heard().count) of \(points.count))")
print("   from one sentence to the next:", zip(started, started.dropFirst()).map { String(format: "%.2f", $1.at.timeIntervalSince($0.at)) }.joined(separator: ", "))

scene("you break in before the rest is there")
floor.begins(points[0]); voice.speak(points[0]); say("what about the second one", 0.2)
var late: String? = "?"; after(1.5) { late = floor.ends(answer) }; run(2.5)
check(late == nil && heard() == [points[0]] && !voice.speaking && floor.unheard.hasSuffix(points[1...].joined(separator: " ")), "stays silent and knows the rest was missed too: \(floor.unheard.prefix(70))")
check(floor.ends("Another answer. With two sentences.") == "Another answer. With two sentences.", "the next answer is spoken from its beginning")

scene("you agree before it gets to its question")
voice.speak("The prompt is ready, and it is not sent yet. Would you like me to send it?"); run(10) { started.count == 1 }; run(0.5)
voice.unask(); voice.speak("It's sent."); run(20) { !voice.speaking }
check(heard() == ["The prompt is ready, and it is not sent yet.", "It's sent."], "doesn't ask any more, and says that it is done: \(heard())")

scene("a question at the end")
voice.speak("I can add it for you. Shall I add it now?"); run(10) { started.count == 2 }; run(0.6)
check(floor.takes("OK", asking: false) && !voice.speaking, "there an OK is an answer")

UserDefaults.standard.removeObject(forKey: "voice")
print(failed == 0 ? "ALL GOOD: speech" : "\(failed) FAILED: speech"); exit(failed == 0 ? 0 : 1)
