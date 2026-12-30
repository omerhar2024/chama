// Chama for Mac: double-tap right Shift (or click the menu bar icon), then just talk.
// It listens until you turn it off, say "stop listening", or five minutes go by without a
// word. Speech is turned into text on this Mac.
import AppKit
import AVFoundation
import Speech

final class App: NSObject, NSApplicationDelegate {
    private let work = DispatchQueue(label: "chama.brain")
    private var brain: Brain!
    private let ears = Ears(), voice = Voice()
    private let mic = Mute()  // F5: off for every app. `muted` is the other one: you said "mute", and it waits for "I'm back"
    private var on = false, busy = false, allowed = false, lastSign = Date()  // of life: your last word, or the end of what it did or said
    /// Seconds without any sign of life until it turns itself off. It was two minutes since the last request you had *finished*, and long
    /// instructions were cut off in the middle of a sentence.
    static var quiet = 300.0
    private lazy var floor = Floor(voice)
    private var open: String?, openAt = Date.distantPast  // the yes-or-no question that waits for you
    private var remindAt: Date?, patience: Double?  // when it looks for something that is still open, if you say nothing
    private var behind = false  // it had to say something else before that question: an "OK" until then is no yes
    private var waitsForYes = false, asked = "", flash = Date.distantPast  // flash: something was done at once, and it says so without a word
    private var chats: [Item] = []
    private var unfinished: (text: String, at: Date)?, front = "", handedOver = Date.distantPast, muted = false
    private var diary: Diary { brain.diary }
    private var draft: Draft?, collected: [String]?  // "listen first": what you said so far
    private var lesson: Int?, lessons = 0  // it is learning your voice: the seconds it has
    private var ignored = Date.distantPast  // when it noticed somebody who isn't you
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
            self?.ears.owner.talking = talking  // also while it is off: it would never learn a thing after that
            guard let self, on else { return }
            floor.changed(talking: talking)
            if talking { if bar.mode != .asking { state(.talking) } } else {
                ears.fellSilent = Date()
                idle()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if self.on, !self.voice.speaking, self.ears.fellSilent.timeIntervalSinceNow < -0.7 { self.ears.hush() } }
            }
        }
        ears.known = { [weak self] t in
            guard let self else { return false }
            return busy && Rules.onlyStops(t) || Desktop.app(for: t)?.rest == "" || Rules.chat(t, in: chats, seen: diary.chats, names: diary.spokenNames)?.sure == true
        }
        ears.talking = { [weak self] in self?.voice.speaking ?? false }
        ears.owner.noted = { diary.write($0, $1) }
        ears.gaveUp = { diary.write("listened anew", ["after": $0]) }
        ears.owner.unknown = { [weak self] in if self?.lesson == nil { self?.show("I don't know your voice through this microphone yet. Say “learn my voice”", hide: 8) } }
        // You see it, in case it should ever take you for somebody else.
        ears.other = { [weak self] in
            guard let self else { return }
            ignored = Date()
            for s in [0, 5.1] { DispatchQueue.main.asyncAfter(deadline: .now() + s) { if self.on { self.state(self.bar.mode) } } }
        }
        ears.nobody = { [weak self] in
            guard let self else { return }
            drop()
            brain.listen(nil)
            let mine = front  // their words had made it wait for the rest of yours
            front = ""
            if mine.isEmpty { goOn(); idle() } else { heard(mine) }
        }
        ears.partial = { [weak self] t in
            guard let self else { return }
            if muted || lesson != nil { return }
            remindAt = nil
            guard floor.takes(t, asking: ears.question != nil && (!behind || voice.reached)) else { return }  // you talk: it stops and listens. "OK": it goes on
            if busy {  // at a "no" it stands still at once, and you see that; the rest of your sentence decides
                brain.listen(t)
                if Rules.objects(t) { state(.listening) }
            }
            // It took a breath for the end. What you say now belongs behind what you said before.
            if front.isEmpty, let u = unfinished, Date().timeIntervalSince(u.at) < 8, u.text.count < 900 || Hears.known && Hears.onlyYou { front = u.text }  // a television goes on for ever, but this is you
            unfinished = nil
            if busy, front.isEmpty, !brain.touched, Date().timeIntervalSince(handedOver) < 5, !Rules.isStop(t), ears.question == nil {
                front = asked
                floor.answered()  // you weren't done yet: it answers all of it anew
                brain.takeBack()
            }
            if let d = draft, !Rules.same(d.text, whole(t)) { drop() }
        }
        ears.paused = { [weak self] t in
            guard let self, on, !muted, !busy, lesson == nil, collected == nil, draft == nil, !floor.passes(t), !Rules.isGoodbye(t), !Rules.isListen(t), !Rules.isMute(t), Rules.instant(t)?.isSound != true else { return }
            draft = Draft(whole(t), lastWord: ears.lastWord, missed: floor.unheard, also: ears.also.isEmpty ? "" : whole(ears.also))
            think(draft!)
        }
        ears.said = { [weak self] t in
            guard let self else { return }
            defer { brain.listen(nil) }  // only now: what you said has reached it
            if lesson != nil { return heard(t) }
            if ears.joins > 0, !muted { diary.write("joined", ["pieces": ears.joins + 1, "text": t]) }
            if ears.held > 0, !muted { diary.write("held", ["seconds": ears.held]) }
            if floor.passes(t) { return diary.write("let pass", ["text": t]) }
            if let late = ears.late, !muted { diary.write("hearing", ["behind": late, "ready": ears.done ?? late]) }  // how long the last word was on its way, and when all of it was there
            if let m = ears.owner.match, !muted { diary.write("your voice", ["match": Double(m)]) }
            if !muted, !ears.both.good.isEmpty { diary.write("listeners", ["quick": ears.both.quick, "good": ears.both.good, "counts": ears.both.counts, "text": t]) }
            heard(t, also: ears.also)
        }
        bar.clicked = { [weak self] yes, hand in
            guard let self, on, let shown = open else { return }
            let now = Date(), t = yes ? "Yes" : "No"
            diary.write("clicked", ["text": t, "question": shown, "hand": hand])
            guard hand || !yes else { return speak("Please say yes out loud. I couldn't tell that this click was yours.") }
            drop()
            floor.answered()
            voice.stop()
            (front, unfinished) = ("", nil)
            work.async { self.brain.pointed(at: shown, now) }
            let d = Draft(t, lastWord: now)
            think(d)
            self.hand(over: d)
        }
        ears.failed = { [weak self] why in self?.turn(on: false, by: why); self?.show(why, hide: 5) }
        Timer.scheduledTimer(withTimeInterval: 1.0 / 24, repeats: true) { [weak self] _ in
            guard let self, on else { return }
            floor.sound(ears.level)
            if busy || voice.speaking || ears.midSentence { lastSign = Date() }
            // Not at once: it may have come up right under your pointer.
            live.ignoresMouseEvents = Date().timeIntervalSince(openAt) < 0.7 || bar.answer(at: bar.convert(live.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)) == nil
            if busy, ears.sounding { brain.sounds() }
            if let at = remindAt, Date() > at, !busy, !voice.speaking, !ears.midSentence, !muted, !mic.on, lesson == nil, collected == nil {
                remindAt = nil
                work.async { self.brain.remind() }
            }
        }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, on, Date().timeIntervalSince(lastSign) > (muted || mic.on || collected != nil ? max(1800, Self.quiet) : Self.quiet) else { return }
            turn(on: false, by: "silence")
            show("I stopped listening, it was quiet for a while. Double-tap right Shift to talk to me", hide: 8)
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
            ears.second.load()
            await MainActor.run { if !self.on, !self.mic.on, !self.mic.behind { self.voice.speak("Hi, I'm Chama. Double tap the right Shift key, and just talk to me.") } }
        }
    }

    // -- on and off ---------------------------------------------------------------------------

    @objc private func iconClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            menu.addItem(withTitle: "Double-tap right Shift to start or stop listening", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: "Tap it once while I talk to cut me off", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: "Say “no” or “stop”, or press Esc twice, to stop what I'm doing", action: nil, keyEquivalent: "")
            menu.addItem(withTitle: "Press F5 to switch the microphone off or on, for every app", action: nil, keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: "Open my log: what I heard, said and did", action: #selector(openLog), keyEquivalent: "").target = self
            if !mic.behind {
                menu.addItem(withTitle: mic.on ? "Microphone on" : "Microphone off", action: #selector(f5), keyEquivalent: "").target = self
                let me = menu.addItem(withTitle: Hears.known ? "Listen only to me" : "Learn my voice, and listen only to me", action: allowed && !mic.on ? #selector(onlyMe) : nil, keyEquivalent: "")
                (me.target, me.state) = (self, Hears.known && Hears.onlyYou ? .on : .off)
            }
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

    private func turn(on now: Bool, by why: String = "you") {
        guard on != now else { return }
        on = now
        diary.write(now ? "on" : "off", ["by": why, "in the middle of": ears.midSentence])
        live.ignoresMouseEvents = true
        voice.stop()
        floor.answered()
        drop()
        if busy { brain.halt() }
        (ears.question, ears.plan, bar.mode, collected, ears.collecting) = (nil, nil, .listening, nil, false)
        (open, remindAt, ears.asks, bar.ask) = (nil, nil, false, nil)
        (unfinished, front, muted) = (nil, "", false)
        if lesson != nil { lesson = nil; ears.owner.stopLearning() }
        ears.own = Array(diary.spokenNames.prefix(60))
        NSSound(named: now ? "Tink" : "Bottle")?.play()
        if now { lastSign = Date(); pill.orderOut(nil); state(.listening); if !mic.on { ears.open() }; work.async { self.brain.reopen() } } else {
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
            (muted, lastSign) = (false, Date())
            if on { ears.open() }
        }
        showMic()
    }

    private func showMic() {
        icon()
        if on || mic.on { state(on ? bar.mode : .listening) } else { live.orderOut(nil) }
    }

    private func idle() {
        guard on, !busy, !voice.speaking else { return }
        state(open == nil ? .listening : .asking)
        remindAt = Date() + (patience ?? 20)
    }
    /// It needs a yes from you: that stays on the screen until you have answered.
    private func waits(for question: String?, plan: Bool, patience p: Double?) {
        (open, openAt, patience, waitsForYes) = (question, Date(), p, question != nil)
        (ears.question, ears.plan, ears.asks, bar.brief) = (plan ? nil : question, plan ? question : nil, question != nil, plan)
    }

    /// Only a yes-or-no question comes with words: you should see what you are agreeing to.
    private func state(_ m: Bar.Mode) {
        guard on || mic.on else { return }
        let off = mic.stillOpen.isEmpty ? "Mic off. F5 turns it on" : "Only I am muted. Other apps still hear \(mic.stillOpen.joined(separator: ", "))"
        (bar.muted, bar.micOff, bar.mode, bar.ask) = (muted, mic.on, m, m == .asking && !mic.on ? open : nil)
        bar.text = mic.on ? (m == .asking ? (open ?? "") + "  " : "") + off : m == .asking ? "" : muted ? "Muted. Say “I’m back”" : collected != nil ? "Say “go” when you're done" : lesson.map { "Keep talking: \($0) of \(Owner.seconds) seconds" } ?? (Date().timeIntervalSince(ignored) < 5 ? "Not your voice, so I'm ignoring it" : "")
        let screen = NSScreen.main?.visibleFrame ?? .zero, size = bar.size
        live.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 2, width: size.width, height: size.height), display: true)
        live.orderFrontRegardless()
    }

    private func drop() { if let d = draft { draft = nil; brain.drop(d) } }

    // -- whom it listens to ---------------------------------------------------------------------

    private func hear(_ whom: String) {
        if whom == "everyone" { return onlyYou(false) }
        if whom == "me", Hears.known { return onlyYou(true) }
        lesson = 0
        lessons += 1
        let mine = lessons
        speak("Talk to me for fifteen seconds, about anything, the way you always do. I'll tell you when I have it.")
        ears.owner.learn { [weak self] l in
            guard let self, mine == lessons, lesson != nil else { return }
            switch l {
            case .heard(let s): lesson = s; if !voice.speaking { state(.listening) }
            case .learned: endLesson("Got it. From now on I only listen to you.")
            case .mixed: endLesson("That sounded like more than one voice. Let's try again when it's just you.")
            case .failed: endLesson("I couldn't learn it this time. Let's try again in a minute.")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 75) { [weak self] in if let self, mine == lessons, lesson != nil { endLesson("I didn't hear enough of you. Let's try again later.") } }
    }
    private func endLesson(_ words: String) {
        ears.owner.stopLearning()
        (lesson, lastSign) = (nil, Date())
        if on { ears.listen(); speak(words) }
    }
    private func onlyYou(_ yes: Bool) {
        Hears.onlyYou = yes
        if on, !mic.on { ears.owner.begin() }
        diary.write("listens to", ["text": yes ? "only you" : "everyone"])
        if on { speak(yes ? "Okay. Only you from now on." : "Okay. I'm listening to everyone again.") }
    }
    @objc private func onlyMe() {
        if !Hears.known, !on { turn(on: true) }
        hear(Hears.known && Hears.onlyYou ? "everyone" : "me")
    }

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

    /// *also*: what the other listener understood. A "no" counts from either of them.
    private func heard(_ text: String, also: String = "") {
        guard on else { return }
        if lesson != nil {  // you talk so that it learns how you sound, not what you say
            if Rules.isStop(text) { endLesson("Okay, I stopped.") }
            return
        }
        if muted {  // nothing of this is kept
            guard Rules.isUnmute(text) else { return }
            (muted, lastSign) = (false, Date())
            state(.listening)
            return speak("I'm back.")
        }
        if Rules.isGoodbye(text) { return turn(on: false) }
        lastSign = Date()
        if Rules.isNamed(text), Rules.instant(text) != nil { front = "" }  // "Chama, scroll down" stands by itself, whatever came before
        if collected == nil, front.isEmpty, brain.sound(text, since: ears.lastWord) { idle(); return goOn() }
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
            work.async { self.brain.hush() }
            return busy ? () : idle()
        }
        if Rules.isMute(text) {
            drop()
            (muted, front, unfinished) = (true, "", nil)
            diary.write("muted")
            return busy ? () : state(.listening)
        }
        if busy {
            if Rules.isStop(text) || Rules.onlyStops(text) {
                front = ""
                brain.halt()
                if Rules.declines(text) { work.async { self.brain.decline() } }  // "yes… oh no": on a busy Mac that yes may have been taken back this very moment, and the plan is open again
                return speak("Okay, I stopped.")
            }
            return Rules.objects(text) || Rules.objects(also) ? brain.object(text) : brain.add(text)
        }
        if open != nil, Rules.isYes(text) || Rules.onlyNo(text) { front = "" }  // the answer to its question, whatever somebody said before that
        let yes = Rules.isYes(front) || Rules.isGo(front, plan: "?")
        if !front.isEmpty, Rules.onlyStops(text) {  // "Open Skiff… no no": it had not begun yet
            drop()
            front = ""
            if yes, Rules.declines(text) { work.async { self.brain.decline() } }
            speak("Okay.")
            return idle()
        }
        if yes, Rules.declines(text), !Rules.limits(text) { front = "" }  // "Yes… no, not that one, the second": only the no counts
        let other = also.isEmpty ? "" : whole(also)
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
            (collected, ears.collecting, ears.question, ears.plan) = ([], true, nil, nil)
            speak("I'm listening.")
            return
        }
        let d: Draft
        if let mine = draft, Rules.same(mine.text, text) { d = mine } else { drop(); d = Draft(text, lastWord: ears.lastWord, missed: floor.unheard, also: other); think(d) }
        d.also = other  // the last of it came after your first pause
        hand(over: d)
    }
    private func hand(over d: Draft) {
        (draft, busy, asked, handedOver) = (nil, true, d.text, Date())
        (open, remindAt, patience, ears.question, ears.plan, ears.asks) = (nil, nil, nil, nil, nil, false)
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
                self.lastSign = Date()
                // An "OK" to its "On it" is no answer to the question it has asked since. Behind a "yes…" it belongs to that.
                if let more = self.brain.leftover(), !self.front.isEmpty || self.open == nil || self.ears.lastWord > self.openAt || !Rules.isNod(more) { self.heard(more) } else { self.idle() }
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
            waits(for: Rules.offers(t) ? Rules.lastSentence(t) : nil, plan: true, patience: nil)
            if let rest = floor.ends(t) { speak(rest) }
        case .plan(let t): waits(for: Rules.lastSentence(t), plan: true, patience: 20); floor.answered(); speak(t)
        case .aside(let t, let filler): if !(filler && (ears.midSentence || voice.speaking)) { speak(t) }
        case .ignored(let t): unfinished = (t, Date()); goOn(after: t)
        case .ask(let t):
            waits(for: t, plan: false, patience: 8)  // nine of ten who understood a question answered within nine seconds
            floor.answered()
            state(.asking)
            behind = true  // you can't agree before you have heard what to
            speak(Rules.needsYes(t))
        case .open(let q, let words, let plan):
            waits(for: q, plan: plan, patience: words != nil ? 30 : plan ? 20 : 8)
            guard let words, !ears.midSentence else {
                if words != nil { work.async { self.brain.unheard() } }
                return idle()
            }
            bar.brief = false  // you were silent for a while: now all of it
            state(.asking)
            behind = voice.speaking  // a reminder out of the silence: you know what it is about
            speak(words)
        case .status: if busy, !voice.speaking { state(.thinking) }
        case .voice(let id): Voice.id = id
        case .speed(let n): Voice.speed = n
        case .model(let m): Model.name = m
        case .hear(let whom): hear(whom)
        case .names(let n): chats = n; ears.onScreen = Array(n.map { Rules.title($0.name).split(separator: " ").prefix(4).joined(separator: " ") }.filter { $0.count > 3 }.prefix(45))
        case .agreed: voice.unask()
        case .quiet: waits(for: nil, plan: true, patience: nil)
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
