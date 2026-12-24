// Chama for Mac: double-tap right Shift (or click the menu bar icon), then just talk.
// It listens until you turn it off, say "stop listening", or two minutes go by without a
// request. Speech is turned into text on this Mac.
import AppKit
import AVFoundation
import Speech

/// The open microphone: hands over what you said once you have finished, and at your first
/// short pause already, so Claude can start thinking.
final class Ears {
    var partial: (String) -> Void = { _ in }, paused: (String) -> Void = { _ in }, said: (String) -> Void = { _ in }, failed: (String) -> Void = { _ in }
    var question: String?, echo = "", onScreen: [String] = [], own: [String] = [], collecting = false
    private(set) var lastWord = Date()
    var talking: () -> Bool = { false }
    private var selfHeard = false
    var level: Float { mic.level }
    /// An app, or a chat in the list on the screen, by its full name: no need to wait for more.
    var known: (String) -> Bool = { _ in false }
    private let mic = Mic(), recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?, task: SFSpeechRecognitionTask?
    private var on = false, text = "", turn = 0, quickFailures = 0
    private var pieces = Pieces(), stamp = 0
    /// How many pauses the last request was put together over.
    private(set) var joins = 0
    var midSentence: Bool { !text.isEmpty }
    /// How long it waited for words you were already saying.
    private(set) var held = 0.0
    /// From the end of your voice to the arrival of the last word. Nil: there was a sound after it, so nobody knows.
    private(set) var late: Double?
    private var sound = Float(0), soundAt = Date.distantPast
    /// Names it should recognise: "Grok", not "Groot".
    private let names = ["Chama", "Claude", "Sonnet", "Opus", "Grok", "ChatGPT"] + Array(Set(["/Applications", "/System/Applications"].flatMap {
        ((try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? []).filter { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
    })).sorted().prefix(50)

    init() {
        mic.changed = { [weak self] in self?.close(); self?.open() }
    }

    func open() {
        guard !on else { return }
        if let problem = mic.open({ [weak self] b in
            guard let self else { return }
            lock.lock()
            request?.append(b)
            sound += (mic.level - sound) * 0.25
            if sound > 0.3 { soundAt = Date() }  // its own voice leaves at most 0.27
            lock.unlock()
        }) { return failed(problem) }
        on = true
        listen()
    }

    func close() {
        guard on else { return }
        on = false
        stamp += 1
        text = ""
        deafen()
        mic.close()
    }

    /// Deaf while Chama talks, so it doesn't answer itself.
    func deafen() {
        turn += 1
        lock.lock(); request = nil; lock.unlock()
        task?.cancel()
        task = nil
    }

    /// Chama stopped talking: if it heard some of that, start clean.
    func hush() {
        guard text.isEmpty else { return }
        if selfHeard { listen() } else { echo = "" }
    }

    /// *going on*: the recogniser gave up in the middle of what you are saying; keep that.
    func listen(goingOn: Bool = false) {
        if !talking() { echo = "" }
        selfHeard = false
        guard on, let recognizer, recognizer.isAvailable else { return }
        deafen()
        let r = SFSpeechAudioBufferRecognitionRequest(), mine = turn, began = Date()
        r.requiresOnDeviceRecognition = true
        // Your own names, then what is on the screen, then apps. It takes about a hundred.
        r.contextualStrings = Array((own + onScreen + names).prefix(100))
        if !goingOn { (text, pieces) = ("", Pieces()); stamp += 1 }
        lock.lock(); request = r; lock.unlock()
        task = recognizer.recognitionTask(with: r) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, mine == self.turn else { return }
                // It hears you while it talks; its own words, if any slip through, don't count.
                let raw = result?.bestTranscription.formattedString ?? "", piece = Rules.withoutEcho(raw, self.echo)
                if piece.isEmpty, !raw.isEmpty { self.selfHeard = true }
                if !piece.isEmpty {
                    let t = self.pieces.hear(piece)
                    if Rules.same(t, self.text) { self.text = t }  // only a capital or a comma: the clock goes on
                    if t != self.text {
                        self.lastWord = Date()
                        (self.text, self.quickFailures) = (t, 0)
                        self.stamp += 1
                        let now = self.stamp
                        self.partial(t)
                        DispatchQueue.main.asyncAfter(deadline: .now() + Rules.thinkAfter(t)) { if now == self.stamp { self.paused(t) } }
                        DispatchQueue.main.asyncAfter(deadline: .now() + (self.collecting ? max(1.0, Rules.pause(after: t) - 0.5) : self.known(t) ? 0.5 : Rules.pause(after: t, question: self.question))) {
                            if now == self.stamp { self.deliver() }
                        }
                    }
                }
                if error != nil || result?.isFinal == true {  // it gives up after long silences: start again
                    if !self.text.isEmpty { return self.listen(goingOn: true) }  // the timer above decides when you are done
                    self.quickFailures = Date().timeIntervalSince(began) < 1 ? self.quickFailures + 1 : 0
                    if self.quickFailures > 5 { return self.failed("Speech recognition isn't working right now.") }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if mine == self.turn { self.listen() } }
                }
            }
        }
    }

    /// Claude has something to say or do about exactly these words: now less silence is enough.
    func decided(acts: Bool) {
        guard on, !text.isEmpty, !collecting else { return }
        let now = stamp, left = Rules.pause(after: text, question: question, decided: true, acts: acts) - Date().timeIntervalSince(lastWord)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, left)) { if now == self.stamp { self.deliver() } }
    }

    /// The recogniser can be over a second behind your voice. Handing over in between lost the words you were saying just then.
    private func deliver(waited: Double = 0) {
        lock.lock(); let s = soundAt; lock.unlock()
        let now = stamp
        if waited < 3, !Rules.isStop(text), Rules.stillTalking(sound: Date().timeIntervalSince(s), word: Date().timeIntervalSince(lastWord)) {
            return DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if now == self.stamp { self.deliver(waited: waited + 0.15) } }
        }
        held = waited
        late = (0...3).contains(lastWord.timeIntervalSince(s)) ? lastWord.timeIntervalSince(s) : nil
        let t = text
        joins = pieces.joins
        listen()
        said(t)
    }
}

final class App: NSObject, NSApplicationDelegate {
    private let work = DispatchQueue(label: "chama.brain")
    private var brain: Brain!
    private let ears = Ears(), voice = Voice()
    private let mic = Mute()  // F5: off for every app. `muted` is the other one: you said "mute", and it waits for "I'm back"
    private var on = false, busy = false, allowed = false, lastRequest = Date()
    private lazy var floor = Floor(voice)
    private var waitsForYes = false, asked = "", flash = Date.distantPast  // flash: something was done at once, and it says so without a word
    private var chats: [Item] = []
    private var unfinished: (text: String, at: Date)?, front = "", handedOver = Date.distantPast, muted = false
    private var diary: Diary { brain.diary }
    private var draft: Draft?, collected: [String]?  // "listen first": what you said so far
    private var lastEsc = Date.distantPast, shiftDown = Date.distantPast, lastTap = Date.distantPast
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    private lazy var label: NSTextField = {
        let l = NSTextField(labelWithString: "")
        l.font = .systemFont(ofSize: 15, weight: .medium)
        l.textColor = .white
        l.alignment = .center
        l.lineBreakMode = .byWordWrapping
        l.maximumNumberOfLines = 4
        return l
    }()
    private let bar = Bar()
    private lazy var live: NSPanel = {
        let p = panel()
        bar.level = { [weak self] in self.map { max($0.bar.mode == .talking ? $0.voice.level : $0.ears.level, Float(1 - Date().timeIntervalSince($0.flash) / 0.5)) } ?? 0 }
        p.contentView = bar
        p.hasShadow = false  // the shadow of a glow is a dark line around it
        return p
    }()
    private func panel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = .statusBar
        p.isOpaque = false
        p.backgroundColor = .clear
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return p
    }
    /// Setup, problems and what it can't say aloud. While you talk there is just the live icon.
    private lazy var pill: NSPanel = {
        let p = panel()
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor(white: 0.08, alpha: 0.94).cgColor
        v.layer?.cornerRadius = 18
        v.addSubview(label)
        p.contentView = v
        return p
    }()

    func applicationDidFinishLaunching(_: Notification) {
        item.button?.target = self
        item.button?.action = #selector(iconClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        icon()

        let diary = Diary()
        diary.write("started", ["version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?", "model": Model.name])
        ears.own = Array(diary.spokenNames.prefix(60))
        brain = Brain(diary) { [weak self] o in DispatchQueue.main.async { self?.show(o) } }
        work.async { self.brain.claude.startWarm() }
        voice.noted = { diary.write("voice", $0) }
        voice.unspoken = { [weak self] in self?.show($0, hide: 6) }
        floor.noted = { diary.write($0, $1) }
        voice.changed = { [weak self] talking in
            guard let self, on else { return }
            floor.changed(talking: talking)
            if talking { if bar.mode != .asking { state(.talking) } } else {
                idle()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if self.on, !self.voice.speaking { self.ears.hush() } }
            }
        }
        ears.known = { t in Desktop.app(for: t)?.rest == "" || Rules.chat(t, in: self.chats, seen: diary.chats, names: diary.spokenNames)?.sure == true }
        ears.talking = { [weak self] in self?.voice.speaking ?? false }
        ears.partial = { [weak self] t in
            guard let self else { return }
            if muted { return }
            guard floor.takes(t, asking: ears.question != nil) else { return }  // you talk: it stops and listens. "OK": it goes on
            // It took a breath for the end. What you say now belongs behind what you said before.
            if front.isEmpty, let u = unfinished, Date().timeIntervalSince(u.at) < 8, u.text.count < 900 { front = u.text }
            unfinished = nil
            if busy, front.isEmpty, !brain.touched, Date().timeIntervalSince(handedOver) < 5, !Rules.isStop(t), ears.question == nil {
                front = asked
                floor.answered()  // you weren't done yet: it answers all of it anew
                brain.takeBack()
            }
            if let d = draft, !Rules.same(d.text, whole(t)) { drop() }
        }
        ears.paused = { [weak self] t in
            guard let self, on, !muted, !busy, collected == nil, draft == nil, !floor.passes(t), !Rules.isGoodbye(t), !Rules.isListen(t), !Rules.isMute(t), Rules.instant(t)?.isSound != true else { return }
            draft = Draft(whole(t), lastWord: ears.lastWord, missed: floor.unheard)
            think(draft!)
        }
        ears.said = { [weak self] t in
            guard let self else { return }
            if ears.joins > 0, !muted { diary.write("joined", ["pieces": ears.joins + 1, "text": t]) }
            if ears.held > 0, !muted { diary.write("held", ["seconds": ears.held]) }
            if floor.passes(t) { return diary.write("let pass", ["text": t]) }
            if let late = ears.late, !muted { diary.write("hearing", ["behind": late]) }  // how long the last word was on its way
            heard(t)
        }
        ears.failed = { [weak self] why in self?.turn(on: false); self?.show(why, hide: 5) }
        Timer.scheduledTimer(withTimeInterval: 1.0 / 24, repeats: true) { [weak self] _ in
            if let self, on { floor.sound(ears.level) }
        }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, on, !busy, !voice.speaking, Date().timeIntervalSince(lastRequest) > (muted || mic.on ? 1800 : 120) else { return }
            turn(on: false)
        }
        mic.changed = { [weak self] in self?.showMic() }
        if mic.on { showMic() }  // updated while muted
        askForPermissions()
    }

    func applicationWillTerminate(_: Notification) { brain.quit() }

    private func askForPermissions() {
        AVCaptureDevice.requestAccess(for: .audio) { _ in
            SFSpeechRecognizer.requestAuthorization { _ in
                DispatchQueue.main.async {
                    _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
                    self.waitForPermissions()
                }
            }
        }
    }

    private func waitForPermissions() {
        var missing: [String] = []
        if AVCaptureDevice.authorizationStatus(for: .audio) != .authorized { missing.append("Microphone") }
        if SFSpeechRecognizer.authorizationStatus() != .authorized { missing.append("Speech Recognition") }
        if !AXIsProcessTrusted() { missing.append("Accessibility") }
        guard missing.isEmpty else {
            show("Switch on Chama in System Settings, Privacy & Security: \(missing.joined(separator: ", "))", hide: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.waitForPermissions() }
            return
        }
        // Only now: macOS gives no keys to a monitor added before the permission.
        NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] in self?.key($0) }
        NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] in self?.key($0); return $0 }
        allowed = true  // you can talk right away; its own voice may take a minute after an update
        diary.write("ready")  // install.sh waits for this: without the permissions it goes back to the version before
        if !Desktop.maySee { CGRequestScreenCaptureAccess() }  // for pictures; everything else works without
        show("Double-tap right Shift, then just talk", hide: 8)
        mic.start(pressed: { [weak self] in self?.f5() }, switched: { [weak self] in self?.micSwitched() }, turned: { [weak self] in self?.turned() }, stranger: { [weak self] in
            self?.show("F5 can't switch the microphone off yet: another program has that key, and macOS doesn't say which one. Quit your other dictation or voice programs, and F5 works here a second later. Until then: right-click my icon in the menu bar, Microphone off", hide: 25)
        })
        Task {
            _ = await voice.load()
            await MainActor.run { if !self.on, !self.mic.on, !self.mic.behind { self.voice.speak("Hi, I'm Chama. Double tap the right Shift key, and just talk to me.") } }
        }
    }

    // -- on and off ---------------------------------------------------------------------------

    @objc private func iconClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            menu.addItem(withTitle: "Double-tap right Shift to start or stop listening", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: "Tap it once while I talk to cut me off", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: "Press Esc twice to stop what I'm doing", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: "Press F5 to switch the microphone off or on, for every app", action: nil, keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Open my log: what I heard, said and did", action: #selector(openLog), keyEquivalent: "").target = self
            if !mic.behind { menu.addItem(withTitle: mic.on ? "Microphone on" : "Microphone off", action: #selector(f5), keyEquivalent: "").target = self }
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Chama", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else if allowed, mic.behind {
            mic.askForTurn()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.mic.tick(); if self.mic.behind { self.turned() } else { self.turn(on: true) } }
        } else if allowed { turn(on: !on) }
    }

    /// Another assistant like this one is open: only one of the two listens.
    private func turned() {
        if mic.behind { turn(on: false) }
        icon()
        show(mic.behind ? "Another Chama is open and listens, so I wait. Click my icon in the menu bar to talk to me instead" : "Double-tap right Shift, then just talk", hide: mic.behind ? 15 : 8)
    }

    private func turn(on now: Bool) {
        guard on != now else { return }
        on = now
        voice.stop()
        floor.answered()
        drop()
        if busy { brain.halt() }
        (ears.question, bar.mode, collected, ears.collecting) = (nil, .listening, nil, false)
        (unfinished, front, muted) = (nil, "", false)
        ears.own = Array(diary.spokenNames.prefix(60))
        NSSound(named: now ? "Tink" : "Bottle")?.play()
        if now { lastRequest = Date(); pill.orderOut(nil); state(.listening); if !mic.on { ears.open() } } else {
            ears.close()
            if mic.on { state(.listening) } else { live.orderOut(nil) }  // while the microphone is off you see that, always
            if brain.claude.context > 40_000 { brain.renew() }
        }
        icon()
    }

    private func icon() {
        item.button?.image = NSImage(systemSymbolName: mic.on ? "mic.slash.fill" : on ? "waveform.circle.fill" : "waveform.circle", accessibilityDescription: mic.on ? "The microphone is off" : on ? "Chama is listening" : "Chama is off")
        item.button?.appearsDisabled = mic.behind
        item.button?.contentTintColor = on || mic.on ? .systemRed : nil
    }

    /// F5: the microphone off for every app, or on again. Nothing you say in between is heard, and what you hadn't finished saying is dropped.
    @objc private func f5() {
        mic.toggle()
        micSwitched()
    }

    @objc private func openLog() { if let page = diary.page() { NSWorkspace.shared.open(page) } }

    private func micSwitched() {
        diary.write("microphone", ["off": mic.on, "still open": mic.stillOpen.joined(separator: ", ")])
        if mic.on {
            ears.close()
            drop()
            (front, unfinished) = ("", nil)
        } else {
            (muted, lastRequest) = (false, Date())
            if on { ears.open() }
        }
        showMic()
    }

    private func showMic() {
        icon()
        if on || mic.on { state(on ? bar.mode : .listening) } else { live.orderOut(nil) }
    }

    private func idle() { if on, !busy, !voice.speaking { state(ears.question == nil ? .listening : .asking) } }

    /// Only a yes-or-no question comes with words: you should see what you are agreeing to.
    private func state(_ m: Bar.Mode) {
        guard on || mic.on else { return }
        let off = mic.stillOpen.isEmpty ? "Mic off. F5 turns it on" : "Only I am muted. Other apps still hear \(mic.stillOpen.joined(separator: ", "))"
        (bar.muted, bar.micOff) = (muted, mic.on)
        (bar.mode, bar.text) = (m, mic.on ? (m == .asking ? (ears.question ?? "") + "  " : "") + off : m == .asking ? (ears.question ?? "") + "  Say yes or no" : muted ? "Muted. Say “I’m back”" : collected != nil ? "Say “go” when you're done" : "")
        let screen = NSScreen.main?.visibleFrame ?? .zero, size = bar.size
        live.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 2, width: size.width, height: size.height), display: true)
        live.orderFrontRegardless()
    }

    private func drop() { if let d = draft { draft = nil; brain.drop(d) } }

    private func key(_ e: NSEvent) {
        if mic.behind { return }
        if e.type == .keyDown {
            lastTap = .distantPast  // Shift used for typing is not a tap
            shiftDown = .distantPast
            guard e.keyCode == 53, !e.isARepeat else { return }
            if Date().timeIntervalSince(lastEsc) < 1 { floor.silence("Esc"); if busy { brain.halt() } }
            lastEsc = Date()
        } else if e.keyCode == 60 {  // right Shift
            if e.modifierFlags.rawValue & 0x4 != 0 { shiftDown = Date(); return }
            guard Date().timeIntervalSince(shiftDown) < 0.35 else { return }
            if voice.speaking, on { lastTap = Date(); return floor.silence("tap") }  // one tap: stop talking, listen to me
            if Date().timeIntervalSince(lastTap) < 0.5, allowed { lastTap = .distantPast; turn(on: !on) } else { lastTap = Date() }
        } else { lastTap = .distantPast }
    }

    // -- talking ------------------------------------------------------------------------------

    private func heard(_ text: String) {
        guard on else { return }
        if muted {  // nothing of this is kept
            guard Rules.isUnmute(text) else { return }
            (muted, lastRequest) = (false, Date())
            state(.listening)
            return speak("I'm back.")
        }
        if Rules.isGoodbye(text) { return turn(on: false) }
        lastRequest = Date()
        if Rules.isNamed(text), Rules.instant(text) != nil { front = "" }  // "Chama, scroll down" stands by itself, whatever came before
        if collected == nil, front.isEmpty, brain.sound(text, since: ears.lastWord) { return goOn() }
        if !busy, collected == nil, !waitsForYes, Rules.isStop(text), Date().timeIntervalSince(floor.taken) < 10 {  // it has stopped already, and that was all
            drop()
            front = ""
            floor.silence("stop")
            return idle()
        }
        if Rules.isHush(text), !muted {
            drop()
            front = ""
            floor.silence("hush")
            return busy ? () : idle()
        }
        if Rules.isMute(text) {
            drop()
            (muted, front, unfinished) = (true, "", nil)
            diary.write("muted")
            return busy ? () : state(.listening)
        }
        if busy {
            if Rules.isStop(text) { front = ""; return brain.halt() }
            return brain.add(text)
        }
        var text = whole(text)
        front = ""
        if let soFar = collected {
            if Rules.isStop(text), Rules.isNo(text) { (collected, ears.collecting) = (nil, false); return idle() }
            guard let last = Rules.untilGo(text) else { collected = soFar + [text]; return }
            text = (soFar + [last]).filter { !$0.isEmpty }.joined(separator: ". ")
            (collected, ears.collecting) = (nil, false)
            if text.isEmpty { return idle() }
        } else if Rules.isListen(text) {
            drop()
            (collected, ears.collecting, ears.question) = ([], true, nil)
            speak("I'm listening.")
            return
        }
        let d: Draft
        if let mine = draft, Rules.same(mine.text, text) { d = mine } else { drop(); d = Draft(text, lastWord: ears.lastWord, missed: floor.unheard); think(d) }
        (draft, busy, ears.question, asked, handedOver) = (nil, true, nil, text, Date())
        state(.thinking)
        d.finish()
    }

    /// With the piece in front that came before your pause.
    private func whole(_ t: String) -> String { front.isEmpty ? t : front + " " + t }

    private func think(_ d: Draft) {
        d.decided = { [weak self] acts in DispatchQueue.main.async { if let self, self.draft === d { self.ears.decided(acts: acts) } } }
        work.async {
            self.brain.hear(d)
            DispatchQueue.main.async {
                guard !d.dropped else { return }
                self.busy = false
                self.lastRequest = Date()
                if let more = self.brain.leftover() { self.heard(more) } else { self.idle() }
            }
        }
    }

    private func speak(_ t: String) { ears.echo += " " + Voices.spoken(t) + " " + t; voice.speak(t) }

    /// What you said needed no answer: it goes on where you broke in. Later if you seem to be in the middle of a sentence.
    private func goOn(after words: String = "") {
        DispatchQueue.main.asyncAfter(deadline: .now() + (Rules.pause(after: words) >= 2.8 ? 4 : 0.3)) { [self] in
            if on, !muted, !busy, !voice.speaking, !ears.midSentence, let rest = floor.rest() { speak(rest) }
        }
    }

    private func show(_ o: Brain.Out) {
        guard on else { return }
        switch o {
        case .begin(let t):  // Caramel needs the whole answer to sound right
            guard !Voice.id.hasPrefix("caramel") else { return }
            floor.begins(t)
            speak(t)
        case .say(let t):
            waitsForYes = Rules.offers(t)
            if let rest = floor.ends(t) { speak(rest) }
        case .plan(let t): waitsForYes = true; floor.answered(); speak(t)
        case .aside(let t, let filler): if !(filler && (ears.midSentence || voice.speaking)) { speak(t) }
        case .ignored(let t): unfinished = (t, Date()); goOn(after: t)
        case .ask(let t):
            waitsForYes = true
            floor.answered()
            ears.question = t
            state(.asking)
            // Its own "send it" must never sound like your yes.
            speak(t == "Send it?" ? "Should I?" : t.replacingOccurrences(of: " \\(.*\\)$", with: "", options: .regularExpression))
        case .status: if busy, !voice.speaking { state(.thinking) }
        case .voice(let id): Voice.id = id
        case .speed(let n): Voice.speed = n
        case .model(let m): Model.name = m
        case .names(let n): chats = n; ears.onScreen = Array(n.map { Rules.title($0.name).split(separator: " ").prefix(4).joined(separator: " ") }.filter { $0.count > 3 }.prefix(45))
        case .agreed: voice.unask()
        case .quiet: break
        case .done:
            flash = Date()
            switch Rules.instant(asked) { case .scroll, .more: goOn(); default: break }  // the same page: the answer still fits
        }
    }

    private var hideAt = 0
    private func show(_ text: String, hide seconds: Double?) {
        label.stringValue = text
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let size = label.sizeThatFits(NSSize(width: min(560, screen.width - 80), height: 200))
        let w = size.width + 44, h = size.height + 26
        label.frame = NSRect(x: 22, y: 13, width: size.width, height: size.height)
        pill.setFrame(NSRect(x: screen.midX - w / 2, y: screen.minY + Bar.side + 6, width: w, height: h), display: true)
        pill.orderFrontRegardless()
        hideAt += 1
        let mine = hideAt
        if let seconds { DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { if mine == self.hideAt { self.pill.orderOut(nil) } } }
    }
}

if CommandLine.arguments.contains(Mute.helper) { Mute.helperMain() }
signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
