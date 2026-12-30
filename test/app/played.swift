// The whole app, from your voice to its answer, without a sound, a window or a click: the real main.swift, Ears, Floor, Bar and Brain.
// Played here, with the same names as the real ones: the microphone, speech recognition, its voice (as long as it would take, but
// only written down), the menu bar, the keyboard, macOS's permissions and Claude; the Mac is test/FakeDesktop.swift. Run: test/app.sh
import AVFoundation
import AppKit
import Speech

// -- macOS ---------------------------------------------------------------------------------
enum AVCaptureDevice {
    enum Media { case audio }; enum Status { case authorized }
    static func requestAccess(for _: Media, completionHandler: @escaping (Bool) -> Void) { completionHandler(true) }
    static func authorizationStatus(for _: Media) -> Status { .authorized }
}
func AXIsProcessTrustedWithOptions(_: CFDictionary) -> Bool { true }
func AXIsProcessTrusted() -> Bool { true }
struct NSSound { init?(named _: String) {}; func play() {} }
final class NSPanel: AppKit.NSPanel {
    static var all: [NSPanel] = []
    var up = false
    override init(contentRect: NSRect, styleMask: AppKit.NSWindow.StyleMask, backing: AppKit.NSWindow.BackingStoreType, defer d: Bool) { super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: d); Self.all.append(self) }
    override func orderFrontRegardless() { up = true }
    override func orderOut(_: Any?) { up = false }
}
final class StatusButton: NSButton { var appearsDisabled = false }
final class StatusItem { let button: StatusButton? = StatusButton(); var menu: NSMenu? }
struct NSStatusBar { static let system = NSStatusBar(); func statusItem(withLength _: CGFloat) -> StatusItem { prepare(); return StatusItem() } }  // the first thing the app does
struct NSEvent {
    enum Kind { case keyDown, flagsChanged }
    struct Mask: OptionSet { let rawValue: Int; static let flagsChanged = Mask(rawValue: 1), keyDown = Mask(rawValue: 2) }
    struct Flags { var rawValue: UInt }
    var type = Kind.flagsChanged, keyCode: UInt16 = 60, isARepeat = false, modifierFlags = Flags(rawValue: 0)
    static var tell: (NSEvent) -> Void = { _ in }, mouseLocation = NSPoint.zero
    static func addGlobalMonitorForEvents(matching _: Mask, handler: @escaping (NSEvent) -> Void) { tell = handler }
    static func addLocalMonitorForEvents(matching _: Mask, handler _: @escaping (NSEvent) -> NSEvent?) {}
}
final class Mute {
    static let helper = "--never"
    static func helperMain() -> Never { exit(1) }
    struct Mic { let id = "test", isDefault = true; static let all = [Mic()] }
    var on = false, behind = false, stillOpen: [String] = [], changed: () -> Void = {}
    func toggle() { on.toggle() }
    func tick() {}
    func askForTurn() {}
    func start(pressed _: @escaping () -> Void, switched _: @escaping () -> Void, turned _: @escaping () -> Void, stranger _: @escaping () -> Void) {}
}

// -- the microphone and what is understood ---------------------------------------------------
final class Piece: AVAudioPCMBuffer { var word = "" }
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
final class Owner {
    enum Lesson { case heard(Int), learned, mixed, failed }
    static let seconds = 15
    var out: (AVAudioPCMBuffer, Date) -> Void = { _, _ in }, stranger: (Date) -> Void = { _ in }, noted: (String, [String: Any]) -> Void = { _, _ in }, unknown: () -> Void = {}, talking = false, match: Float?
    init(_: URL) {}
    func begin(_: String? = nil) {}; func end() {}; func word() {}; func stopLearning() {}; func learn(_: @escaping (Lesson) -> Void) {}
    func hear(_ b: AVAudioPCMBuffer) { out(b, Date()) }
}
/// The good listener. "stop|stopped" in a scene: speech recognition hears "stop", this one "stopped"; "|X" only this one hears.
final class Second {
    static var there = true, takes = 0.15
    var ready: Bool { Self.there }
    private var sound: [(at: Date, word: String)] = [], end = Date.distantPast
    func load() {}
    func hear(_ b: AVAudioPCMBuffer, _ at: Date) { if let w = (b as? Piece)?.word.components(separatedBy: "|").last, !w.isEmpty { sound.append((at, w)) }; end = at }
    func forget() { sound = [] }
    func mute(since: Date) { sound.removeAll { $0.at > since } }
    func listen(from: Date, names _: [String], _ done: @escaping (_ heard: String, _ until: Date) -> Void) {
        let heard = sound.filter { $0.at >= from }.map(\.word).joined(separator: " "), until = end
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.takes) { done(heard, until) }
    }
}
struct Result { struct Text { let formattedString: String }; let bestTranscription: Text, isFinal = false }
final class SFSpeechRecognitionTask { func cancel() {} }
var behind = 0.35  // seconds from a word to its text
final class SFSpeechAudioBufferRecognitionRequest {
    var requiresOnDeviceRecognition = false, contextualStrings: [String] = [], words: [String] = [], tell: (Result?, Error?) -> Void = { _, _ in }
    /// It stops by itself, and the words still on their way are gone with it.
    static func giveUp() { last?.dead = true; last?.tell(nil, NSError(domain: "test", code: 1)) }
    private static var last: SFSpeechAudioBufferRecognitionRequest?
    private var dead = false
    init() { Self.last = self }
    func append(_ b: AVAudioPCMBuffer) {
        guard let w = (b as? Piece)?.word.components(separatedBy: "|").first, !w.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + behind) { if self.dead { return }; self.words.append(w); self.tell(Result(bestTranscription: .init(formattedString: self.words.joined(separator: " "))), nil) }
    }
}
final class SFSpeechRecognizer {
    enum Status { case authorized }
    static func requestAuthorization(_ done: @escaping (Status) -> Void) { done(.authorized) }
    static func authorizationStatus() -> Status { .authorized }
    let isAvailable = true
    init?(locale _: Locale) {}
    func recognitionTask(with r: SFSpeechAudioBufferRecognitionRequest, resultHandler: @escaping (Result?, Error?) -> Void) -> SFSpeechRecognitionTask { r.tell = resultHandler; return SFSpeechRecognitionTask() }
}

// -- its voice --------------------------------------------------------------------------------
final class Voice {
    static var id = "af_heart", speed = 1.0, log: [(at: Date, text: String)] = [], last: Voice!
    var noted: ([String: Any]) -> Void = { _ in }, unspoken: (String) -> Void = { _ in }, changed: (Bool) -> Void = { _ in }
    private(set) var held = false, now = ""
    private(set) var speaking = false { didSet { if oldValue != speaking { changed(speaking) } } }
    private var waiting: [String] = [], began = Date(), turn = 0
    var level: Float { speaking && !held ? 0.6 : 0 }
    init() { Voice.last = self }
    func load() async -> Bool { DispatchQueue.global().async { scenes() }; return false }  // everything is set up: here the test begins
    static func lasts(_ t: String) -> Double { Double(t.count) / 15 }
    func speak(_ t: String) { waiting += Voices.sentences(t); if !speaking { speaking = true; next() } }
    private func next() {
        guard !waiting.isEmpty else { now = ""; speaking = false; return }
        (now, began) = (waiting.removeFirst(), Date())
        Voice.log.append((began, now))
        let mine = turn
        DispatchQueue.main.asyncAfter(deadline: .now() + Voice.lasts(now)) { if mine == self.turn { self.next() } }
    }
    private var share: Double { min(1, Date().timeIntervalSince(began) / Voice.lasts(now)) }
    var asks: Bool { speaking && waiting.isEmpty && now.hasSuffix("?") && Voices.left(now, heard: share).count < 2 }
    var reached: Bool { !speaking || waiting.isEmpty && Voices.left(now, heard: share).count < 2 && share * Double(now.count) > 15 }
    /// The word it is at.
    var word: String { let w = now.split(separator: " ").map(String.init); return w.isEmpty ? "" : w[min(w.count - 1, Int(share * Double(w.count)))] }
    func hold() { held = true }
    func release() { held = false }
    @discardableResult func stop() -> String {
        let left = speaking ? (Voices.left(now, heard: share) + waiting).joined(separator: " ") : ""
        turn += 1
        (held, now, waiting, speaking) = (false, "", [], false)
        return left
    }
    func unask() { if waiting.last?.hasSuffix("?") == true { waiting.removeLast() } }
}
