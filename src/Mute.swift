// F5: switches this Mac's microphones off for every app, and back on. While they are off a small helper
// waits beside Chama and switches them on again the moment Chama is gone: quit, crashed or killed.
import AppKit
import Carbon
import CoreAudio

/// F5 belongs to Chama while it runs, whatever is in front, also while a password box has the keyboard. The plain key arrives
/// as "dictation" (176), fn+F5 as F5 (96). Only those two: no other key passes through here, and Cmd+F5 stays VoiceOver.
/// Exclusive, or macOS starts its Dictation as well: seen in its log, and gone with this.
enum MuteKey {
    private static var pressed: (() -> Void)?, refs: [EventHotKeyRef] = []
    static var codes: [UInt32] = [176, 96]

    /// False: another app has it. Ask again later, it may let go.
    static func take(_ action: @escaping () -> Void) -> Bool {
        if pressed == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in MuteKey.pressed?(); return noErr }, 1, &kind, nil, nil)
        }
        pressed = action
        if refs.isEmpty {
            for code in codes {
                var ref: EventHotKeyRef?
                if RegisterEventHotKey(code, 0, EventHotKeyID(signature: 0x4D55_5445, id: code), GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref) == noErr, let ref { refs.append(ref) }
            }
        }
        if refs.count < codes.count { give() }
        return !refs.isEmpty
    }
    static func give() { refs.forEach { UnregisterEventHotKey($0) }; refs = [] }
}

/// Two copies of Chama can be open, an old and a new one. Only one listens, acts and has F5, or both
/// answer at once and do everything twice. The first one has the turn; macOS frees the lock when it quits or crashes.
enum Turn {
    static var file = NSHomeDirectory() + "/Library/Caches/local.assistant.turn"
    private static var fd = Int32(-1), mine = false

    static func take() -> Bool {
        if mine { return true }
        if fd < 0 { fd = open(file, O_RDWR | O_CREAT | O_CLOEXEC, 0o600) }
        guard fd >= 0 else { return true }  // no file, no other one to wait for
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return false }
        mine = true
        return true
    }
    static func give() { if mine { flock(fd, LOCK_UN); mine = false } }
}

final class Mute {
    static let helper = "--unmute-when-chama-is-gone"
    /// For an update while the microphone is off: it stays off all along, F5 still switches it on.
    static let stay = "--stay-muted-after-update"
    private(set) var on = CommandLine.arguments.contains(Mute.stay)
    /// Another assistant has the turn: this one does nothing.
    private(set) var behind = false
    private var hasKey = false, leftOff = false, tries = 0, restUntil = Date.distantPast, turnTimer: Timer?
    private var pressed: () -> Void = {}, switched: () -> Void = {}, turned: () -> Void = {}, stranger: () -> Void = {}
    /// Microphones in use that have no off switch: other apps still hear these.
    private(set) var stillOpen: [String] = []
    var changed: () -> Void = {}
    private var timer: Timer?, waiting: Process?, line: FileHandle?
    /// What Chama switched off and has not switched on again yet. Survives a crash and a headset that is gone for a while.
    private var owed: [String] {
        get { UserDefaults.standard.stringArray(forKey: "mutedMics") ?? [] }
        set { UserDefaults.standard.set(newValue.isEmpty ? nil : newValue, forKey: "mutedMics") }
    }

    /// At the start: whatever an earlier Chama left off goes on again, unless this is an update while muted.
    init() { if on || !owed.isEmpty { keepAt() } }

    func toggle() {
        on = !on && !Self.isOff
        if !on {
            dropHelper()
            for m in Mic.all { m.mute(false) }  // F5 means "hear me", whoever switched it off
        }
        keepAt()
    }

    /// First the helper, so it can't switch anything on after your next F5.
    private func dropHelper() {
        if let w = waiting { kill(w.processIdentifier, SIGKILL) }
        (waiting, line, stillOpen) = (nil, nil, [])
    }

    /// Looks once a second whether the turn and F5 are free. *switched*: the microphone went off or on without F5.
    /// *turned*: `behind` changed. *stranger*: some other program has F5.
    func start(pressed: @escaping () -> Void, switched: @escaping () -> Void, turned: @escaping () -> Void, stranger: @escaping () -> Void) {
        (self.pressed, self.switched, self.turned, self.stranger) = (pressed, switched, turned, stranger)
        DistributedNotificationCenter.default().addObserver(forName: Self.please, object: nil, queue: .main) { [weak self] n in
            if n.object as? String != "\(getpid())" { self?.stepBack() }
        }
        turnTimer = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }
    func tick() {
        guard Date() > restUntil else { return }
        let (was, before) = (on, behind)
        behind = !Turn.take()
        if behind {
            if on { dropHelper(); (on, owed) = (false, []) }  // updated while muted: that belongs to the other one now
            leftOff = Self.isOff
        } else {
            if !hasKey {
                hasKey = MuteKey.take(pressed)
                tries += 1
                if !hasKey, tries == 3 { stranger() }
            }
            if leftOff, Self.isOff, watched() {  // the other one left without switching it on
                on = true
                for m in Mic.all where m.muted && !owed.contains(m.id) { owed.append(m.id); tell(m.id) }
                keepAt()
            }
            leftOff = false
        }
        if on != was { switched() }
        if behind != before { turned() }
    }

    private static var please: Notification.Name { .init((Turn.file as NSString).lastPathComponent) }
    /// You clicked this one's icon: the other one steps back, and a muted microphone stays muted.
    func askForTurn() { DistributedNotificationCenter.default().postNotificationName(Self.please, object: "\(getpid())", userInfo: nil, deliverImmediately: true) }
    private func stepBack() {
        guard !behind else { return }
        if on { dropHelper(); (on, owed) = (false, []); switched() }
        Turn.give()
        MuteKey.give()
        (hasKey, tries, behind, leftOff, restUntil) = (false, 0, true, Self.isOff, Date().addingTimeInterval(3))
        turned()
    }
    private static var isOff: Bool { Mic.all.contains { $0.isDefault && $0.muted } }

    // ponytail: looks once a second instead of listening for changes, so a headset that joins while muted can be open for up to a second.
    private func keepAt() {
        if timer == nil { timer = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.look() } }
        look()
    }

    private func look() {
        let mics = Mic.all
        guard on else {
            owed = owed.filter { id in
                guard let m = mics.first(where: { $0.id == id }) else { return true }
                m.mute(false)
                return m.muted
            }
            if owed.isEmpty { timer?.invalidate(); timer = nil }
            return
        }
        let safe = watched()
        for m in mics where safe && !m.muted && m.canMute {
            if !owed.contains(m.id) { owed.append(m.id); tell(m.id) }  // before it goes off, never after
            m.mute(true)
        }
        let open = mics.filter { !$0.muted && $0.used }.map(\.name)
        if open != stillOpen { stillOpen = open; changed() }
    }

    // -- the helper -----------------------------------------------------------------------------

    /// Without the helper nothing is switched off: better heard than stuck on mute.
    private func watched() -> Bool {
        if waiting?.isRunning == true { return true }
        let p = Process(), i = Pipe()
        p.executableURL = Bundle.main.executableURL
        p.arguments = [Self.helper]
        (p.standardInput, p.standardOutput, p.standardError) = (i, FileHandle.nullDevice, FileHandle.nullDevice)
        guard (try? p.run()) != nil else { return false }
        (waiting, line) = (p, i.fileHandleForWriting)
        owed.forEach(tell)
        return true
    }

    private func tell(_ id: String) { try? line?.write(contentsOf: Data((id + "\n").utf8)) }

    /// The helper's whole life: its input ends when Chama does, however that happens.
    static func helperMain() -> Never {
        for s in [SIGTERM, SIGINT, SIGHUP] { signal(s, SIG_IGN) }  // when you log out it still finishes
        let ids = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
        for m in Mic.all where ids.contains(m.id) { m.mute(false) }
        exit(0)
    }

    // -- the microphones ------------------------------------------------------------------------

    struct Mic {
        let device: AudioObjectID, id: String, name: String

        /// Real ones only: programs that pretend to be a microphone are left alone.
        static var all: [Mic] {
            read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, of: AudioObjectID.self).compactMap { d in
                guard !read(d, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput, of: AudioObjectID.self).isEmpty,
                      let kind = read(d, kAudioDevicePropertyTransportType, of: UInt32.self).first,
                      ![kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeAutoAggregate].contains(kind),
                      let id = text(d, kAudioDevicePropertyDeviceUID) else { return nil }
                let m = Mic(device: d, id: id, name: text(d, kAudioObjectPropertyName) ?? "microphone")
                return m.isSpeaker ? nil : m
            }
        }

        /// One switch for the whole microphone, or one per channel.
        private var switches: [UInt32] {
            func has(_ e: UInt32) -> Bool {
                var a = Mic.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput, e), yes = DarwinBoolean(false)
                return AudioObjectHasProperty(device, &a) && AudioObjectIsPropertySettable(device, &a, &yes) == noErr && yes.boolValue
            }
            return has(0) ? [0] : (1...8).filter(has)
        }
        var canMute: Bool { !switches.isEmpty }
        var muted: Bool { let s = switches; return !s.isEmpty && s.allSatisfy { Mic.read(device, kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput, $0, of: UInt32.self).first == 1 } }
        var isDefault: Bool { Mic.read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, of: AudioObjectID.self).first == device }
        var used: Bool { isDefault || Mic.read(device, kAudioDevicePropertyDeviceIsRunningSomewhere, kAudioObjectPropertyScopeInput, of: UInt32.self).first == 1 }
        /// While Chama cancels echo, the Mac's speakers look like a microphone to it: they play, and what they "hear" has no kind and no switch.
        private var isSpeaker: Bool {
            !isDefault && !canMute && !Mic.read(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput, of: AudioObjectID.self).isEmpty
                && Mic.read(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput, of: AudioObjectID.self).allSatisfy { Mic.read($0, kAudioStreamPropertyTerminalType, of: UInt32.self).first ?? 0 == 0 }
        }
        func mute(_ off: Bool) {
            for e in switches {
                var a = Mic.address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput, e), v = UInt32(off ? 1 : 0)
                AudioObjectSetPropertyData(device, &a, 0, nil, 4, &v)
            }
        }

        private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ e: UInt32) -> AudioObjectPropertyAddress { .init(mSelector: s, mScope: scope, mElement: e) }
        private static func read<T: BitwiseCopyable>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ e: UInt32 = 0, of: T.Type) -> [T] {
            var a = address(s, scope, e), n = UInt32(0)
            guard AudioObjectGetPropertyDataSize(o, &a, 0, nil, &n) == noErr, n > 0 else { return [] }
            return [T](unsafeUninitializedCapacity: Int(n) / MemoryLayout<T>.stride) { b, count in
                count = AudioObjectGetPropertyData(o, &a, 0, nil, &n, b.baseAddress!) == noErr ? Int(n) / MemoryLayout<T>.stride : 0
            }
        }
        private static func text(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> String? {
            var a = address(s, kAudioObjectPropertyScopeGlobal, 0), n = UInt32(MemoryLayout<CFString?>.size), v: Unmanaged<CFString>?
            return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v) == noErr ? v?.takeRetainedValue() as String? : nil
        }
    }
}
