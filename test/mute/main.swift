// Checks F5 with the real microphone and real key events, without a sound. Run: test/mute.sh
// It is three programs in one: the checks (which also play "another app that records"), a stand-in for Chama, and Chama's helper.
import AppKit
import AVFoundation
import Carbon
import CoreAudio

setvbuf(stdout, nil, _IOLBF, 0)
let role = CommandLine.arguments.dropFirst().first ?? ""
if role == Mute.helper { Mute.helperMain() }
if role == "chama" {  // the same two parts as in main.swift, nothing else of Chama
    let app = NSApplication.shared, mute = Mute()
    var kept: Any?
    app.setActivationPolicy(.accessory)
    signal(SIGUSR2, SIG_IGN)
    let press = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: .main)  // stands for F5 while the real Chama has that key
    press.setEventHandler { mute.toggle() }
    press.resume()
    if CommandLine.arguments.contains("pair") {  // two of these share a spare key (F18), like two apps share F5
        MuteKey.codes = [79]
        Turn.file = NSTemporaryDirectory() + "f5check\(CommandLine.arguments.contains("alone") ? "-alone" : "").turn"
        mute.start(pressed: { mute.toggle(); print(mute.on ? "off" : "on") }, switched: { print(mute.on ? "off" : "on") }, turned: { print(mute.behind ? "waits" : "my turn") }, stranger: { print("stranger") })
        signal(SIGWINCH, SIG_IGN)
        let click = DispatchSource.makeSignalSource(signal: SIGWINCH, queue: .main)  // stands for a click on its icon
        click.setEventHandler { mute.askForTurn(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { mute.tick() } }
        click.resume()
        kept = click  // or it is gone at the end of this block
    }
    guard CommandLine.arguments.contains("no-key") || CommandLine.arguments.contains("pair") || MuteKey.take({ let t = Date(); mute.toggle(); print(mute.on ? "off" : "on", Int(Date().timeIntervalSince(t) * 1000)) }) else { print("no key"); exit(1) }
    signal(SIGUSR1, SIG_IGN)
    let quit = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
    quit.setEventHandler { app.terminate(nil) }
    quit.resume()
    DispatchQueue.main.async { print("ready") }
    withExtendedLifetime(kept) { app.run() }
}
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1 }; print(ok ? "PASS" : "FAIL", what) }
func wait(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }
func off() -> Bool { !Mute.Mic.all.isEmpty && Mute.Mic.all.allSatisfy(\.muted) }
func isOn() -> Bool { Mute.Mic.all.allSatisfy { !$0.muted } }
func soon(_ what: () -> Bool, _ s: Double = 2) -> Double? { let t = Date(); while Date().timeIntervalSince(t) < s { if what() { return Date().timeIntervalSince(t) }; wait(0.01) }; return nil }

/// Someone is talking to another program: don't touch the microphone now.
func busy() -> Bool {
    var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), n = UInt32(0)
    AudioObjectGetPropertyDataSize(1, &a, 0, nil, &n)
    var ids = [AudioObjectID](repeating: 0, count: Int(n) / 4)
    AudioObjectGetPropertyData(1, &a, 0, nil, &n, &ids)
    func get(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> UInt32 { var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0), v = UInt32(0), n = UInt32(4); AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v); return v }
    return ids.contains { get($0, kAudioProcessPropertyIsRunningInput) == 1 && get($0, kAudioProcessPropertyPID) != UInt32(getpid()) }
}

final class Chama {
    let p = Process(), out = Pipe()
    private var text = ""
    init(_ more: [String] = []) {
        p.executableURL = Bundle.main.executableURL
        p.arguments = ["chama"] + more
        p.standardOutput = out
        out.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; DispatchQueue.main.async { self.text += String(decoding: d, as: UTF8.self) } }
        try! p.run()
        _ = soon({ self.text.contains("ready") }, 5)
    }
    var lines: [String] { text.split(separator: "\n").map(String.init).filter { $0 != "ready" } }
    var helpers: [pid_t] {
        let q = Process(), o = Pipe()
        q.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        q.arguments = ["-P", "\(p.processIdentifier)"]
        q.standardOutput = o
        try! q.run()
        return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").compactMap { pid_t($0) }
    }
}
/// How often macOS started its own Dictation, from the system's log: every start also means a beep.
let began = Date()
func dictations() -> Int {
    let q = Process(), o = Pipe(), f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    q.executableURL = URL(fileURLWithPath: "/usr/bin/log")
    q.arguments = ["show", "--start", f.string(from: began), "--style", "compact", "--predicate", "process == \"DictationIM\" AND eventMessage CONTAINS \"Dictation Hotkey\""]
    (q.standardOutput, q.standardError) = (o, FileHandle.nullDevice)
    try! q.run()
    return String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").filter { $0.contains("Dictation Hotkey") }.count
}
func end(_ v: Chama?) -> Never {
    if let v, v.p.isRunning { kill(v.p.processIdentifier, SIGKILL); wait(0.5) }
    for m in Mute.Mic.all { m.mute(false) }
    wait(1.5)
    let n = dictations()
    check(n == 0, "macOS never started its own Dictation (\(n) times)")
    print(failed == 0 ? "ALL PASS" : "\(failed) FAILED")
    exit(failed == 0 ? 0 : 1)
}
func calm(_ v: Chama?) { if busy() { print("STOPPED: someone is using the microphone"); failed += 1; end(v) } }
/// As the keyboard sends it: 176 with the fn flag for the plain key, 96 for fn+F5.
func f5(_ code: CGKeyCode = 176, downs: Int = 1) {
    for i in 0..<downs { let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true)!; e.flags = CGEventFlags(rawValue: 0x800100); e.setIntegerValueField(.keyboardEventAutorepeat, value: i == 0 ? 0 : 1); e.post(tap: .cghidEventTap); if downs > 1 { wait(0.04) } }
    let u = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)!
    u.flags = CGEventFlags(rawValue: 0x800100)
    u.post(tap: .cghidEventTap)
}

if role == "update" {  // test/mute.sh update: an update while muted. Needs no key, so it can run beside the real Chama
    if busy() || !isOn() { print("STOPPED: the microphone is in use or off, nothing touched"); exit(1) }
    let a = Chama(["no-key"])
    kill(a.p.processIdentifier, SIGUSR2)
    check(soon(off) != nil, "muted")
    wait(0.3)
    var open = 0, looks = 0
    let eye = Timer.scheduledTimer(withTimeInterval: 0.005, repeats: true) { _ in looks += 1; if !off() { open += 1 } }
    let helpers = a.helpers
    kill(a.p.processIdentifier, SIGSTOP)
    for h in helpers + [a.p.processIdentifier] { kill(h, SIGKILL) }
    wait(2)
    let b = Chama(["no-key", Mute.stay])
    wait(2.5)
    check(open == 0 && looks > 200, "off all along while Chama is replaced (\(looks) looks, \(open) times on)")
    check(b.helpers.count == 1, "the new Chama has its helper")
    eye.invalidate()
    kill(b.p.processIdentifier, SIGUSR2)
    check(soon(isOn) != nil && b.helpers.isEmpty, "one press switches it on")
    kill(b.p.processIdentifier, SIGUSR2); _ = soon(off)
    kill(b.p.processIdentifier, SIGKILL)
    check(soon(isOn, 5) != nil, "and if the new Chama crashes while muted, the microphone comes on as before")
    for m in Mute.Mic.all { m.mute(false) }
    print(failed == 0 ? "ALL PASS" : "\(failed) FAILED"); exit(failed == 0 ? 0 : 1)
}

if role == "pair" {  // test/mute.sh pair: two apps with the same F5, or one takes the place of the other. Can run beside the real ones
    if busy() || !isOn() { print("STOPPED: the microphone is in use or off, nothing touched"); exit(1) }
    func press() { f5(79) }
    func finish(_ all: [Chama]) -> Never { for v in all where v.p.isRunning { for h in v.helpers + [v.p.processIdentifier] { kill(h, SIGKILL) } }; for m in Mute.Mic.all { m.mute(false) }; print(failed == 0 ? "ALL PASS" : "\(failed) FAILED"); exit(failed == 0 ? 0 : 1) }
    let a = Chama(["pair"]); wait(0.5)
    let b = Chama(["pair"]); wait(1.5)
    check(a.lines.isEmpty && b.lines == ["waits"], "the first has the turn, the second waits")
    press(); check(soon(off) != nil && soon({ a.lines.last == "off" }) != nil, "one press: the microphone is off for every app")
    wait(2.2); press(); check(soon(isOn) != nil, "one press: on again")
    wait(2.2); check(isOn() && b.lines == ["waits"], "it stays on, and the second did nothing at all")
    press(); _ = soon(off)
    kill(a.p.processIdentifier, SIGUSR1)
    check(soon(isOn, 4) != nil && soon({ b.lines.contains("my turn") }, 4) != nil, "the first quits while muted: the microphone comes on, the second has the turn")
    wait(1.5); if off() { press(); _ = soon(isOn) }
    press(); check(soon(off) != nil && soon({ b.lines.last == "off" }) != nil, "F5 works in the second one")
    // An update while muted, with the other app still open: the old one and its helper are killed, the new one starts muted.
    let c = Chama(["pair", Mute.stay]); wait(2.5)
    check(off() && c.lines.contains("waits"), "a third one that starts muted leaves the switching to the second")
    press(); check(soon(isOn) != nil, "one press: on")
    wait(2.5); check(isOn(), "and the third doesn't switch it off again")
    press(); _ = soon(off); wait(1.5)
    kill(b.p.processIdentifier, SIGSTOP); for h in b.helpers + [b.p.processIdentifier] { kill(h, SIGKILL) }
    check(soon({ c.lines.contains("my turn") }, 4) != nil && soon({ c.lines.last == "off" || c.lines.dropLast().last == "off" }) != nil && off(), "the one with the turn is killed while muted: still muted, and the other knows it")
    press(); check(soon(isOn) != nil, "one press switches it on")
    let e = Chama(["pair"]); wait(1.5)
    press(); _ = soon(off)
    kill(e.p.processIdentifier, SIGWINCH)
    check(soon({ e.lines.contains("my turn") }, 3) != nil && soon({ c.lines.last == "waits" }) != nil && off(), "a click on the waiting one's icon: they swap, and muted stays muted")
    wait(4); press(); check(soon(isOn) != nil && soon({ e.lines.last == "on" }) != nil, "one press there switches it on")
    wait(2); check(isOn() && c.lines.last == "waits", "and the other one keeps waiting")
    kill(c.p.processIdentifier, SIGUSR1)
    let d = Chama(["pair", "alone"]); wait(3.5)
    check(d.lines == ["stranger"], "a key that belongs to a strange program: says so once")
    kill(e.p.processIdentifier, SIGUSR1); wait(2.5)
    press(); check(soon(off) != nil && soon({ d.lines.last == "off" }) != nil, "and takes it as soon as it is free")
    finish([a, b, c, d, e])
}

calm(nil)
check(isOn() && !Mute.Mic.all.isEmpty, "starts with the microphone on: \(Mute.Mic.all.map(\.name).joined(separator: ", "))")
var v = Chama()
check(v.p.isRunning && isOn(), "Chama starts and leaves the microphone alone")

// Another app is recording all along; only its loudness is looked at, no sound is kept.
let engine = AVAudioEngine(), lock = NSLock()
var loudest = Float(0)
engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: engine.inputNode.outputFormat(forBus: 0)) { b, _ in
    var m = Float(0)
    for i in 0..<Int(b.frameLength) { m = max(m, abs(b.floatChannelData![0][i])) }
    lock.lock(); loudest = max(loudest, m); lock.unlock()
}
func hears(_ s: Double = 0.6) -> Float { lock.lock(); loudest = 0; lock.unlock(); wait(s); lock.lock(); defer { lock.unlock() }; return loudest }
try! engine.start()
wait(0.8)
check(hears() > 0, "another app hears the room")
for (code, name) in [(CGKeyCode(176), "F5"), (96, "fn+F5")] {
    calm(v)
    f5(code)
    let t = soon(off)
    check(t != nil, "\(name) switches the microphone off, in \(Int((t ?? 0) * 1000)) ms")
    wait(0.4)
    check(hears() == 0, "\(name): the other app hears nothing at all")
    f5(code)
    check(soon(isOn) != nil, "\(name) again switches it on")
    wait(0.4)
    check(hears() > 0, "\(name): the other app hears the room again")
}
engine.stop()
if v.lines.count != 4 { print("     F5 doesn't belong to Chama, stopping"); failed += 1; end(v) }  // or every press below would start Dictation
print("     F5 took Chama (ms):", v.lines.joined(separator: ", "))
EnableSecureEventInput()
f5(); let inSecret = soon(off) != nil
f5(); let andBack = soon(isOn) != nil
DisableSecureEventInput()
check(inSecret && andBack, "works while a password box has the keyboard")
f5(downs: 12); wait(0.3)
check(off(), "holding F5 down counts once")
f5(); wait(0.3)
for _ in 0..<7 { f5(); wait(0.03) }
wait(1.5)
check(off(), "seven quick presses: off, and it stays off")
Mute.Mic.all.forEach { $0.mute(false) }
check(soon(off, 2.5) != nil, "another program switches it on while muted: off again within a second")
f5()
check(soon(isOn) != nil && v.helpers.isEmpty, "on again, and no helper stays behind")

for (how, signal) in [("quits", SIGUSR1), ("crashes", SIGSEGV), ("is force-quit", SIGKILL), ("is told to stop", SIGTERM)] {
    calm(v)
    f5(); _ = soon(off)
    let was = off()
    kill(v.p.processIdentifier, signal)
    let t = soon(isOn, 5)
    check(was && t != nil, "Chama \(how) while muted: the microphone is on after \(Int((t ?? 0) * 1000)) ms")
    _ = soon({ !v.p.isRunning }, 5)
    v = Chama()
    check(isOn(), "and Chama starts again unmuted")
}
do {  // Chama's own ears, with their echo cancelling, in the program that mutes: its speakers must not pass for a microphone
    let ears = Mic(), mute = Mute()
    check(ears.open { _ in } == nil && soon({ ears.level > 0 }, 4) != nil, "Chama's own ears hear")
    mute.toggle()
    let whileOpen = mute.stillOpen
    ears.close(); wait(1.2)
    check(off() && whileOpen.isEmpty && mute.stillOpen.isEmpty, "no false warning that others still hear you \(whileOpen + mute.stillOpen)")
    mute.toggle()
    check(ears.open { _ in } == nil && soon({ ears.level > 0 }, 4) != nil, "and they hear again afterwards")
    ears.close()
}
calm(v)
f5(); _ = soon(off)
for h in v.helpers { kill(h, SIGKILL) }
wait(1.5)
check(off() && v.helpers.count == 1, "the helper dies: Chama starts a new one, still muted")
let all = v.helpers + [v.p.processIdentifier]
kill(v.p.processIdentifier, SIGSTOP)
for h in all { kill(h, SIGKILL) }
wait(0.5)
let stuck = off()
v = Chama()
check(stuck && soon(isOn) != nil, "Chama and its helper both killed at once: the next start switches it on")
end(v)
