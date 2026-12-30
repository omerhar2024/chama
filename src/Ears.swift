// From the microphone to your words. Two listeners get what is yours, both on this Mac. Speech recognition is quick: it hears word by word, and
// that is how Chama notices at once that you talk, or that you say no. The other one is good (Second.swift): it works along on everything you
// have said so far, and what you meant, once you pause and when you have finished, is mostly told in its words.
import AVFoundation
import Speech

/// The open microphone: hands over what you said once you have finished, and at your first
/// short pause already, so Claude can start thinking.
final class Ears {
    var partial: (String) -> Void = { _ in }, paused: (String) -> Void = { _ in }, said: (String) -> Void = { _ in }, failed: (String) -> Void = { _ in }
    var question: String?, plan: String?, asks = false, echo = "", onScreen: [String] = [], own: [String] = [], collecting = false
    private(set) var lastWord = Date()
    var talking: () -> Bool = { false }
    /// When Chama's own voice ended last.
    var fellSilent = Date.distantPast
    /// The recogniser stopped by itself while you were talking, after so many seconds.
    var gaveUp: (Double) -> Void = { _ in }
    private var selfHeard = false
    /// How loud what gets through is, 0...1: with a stranger talking the live icon stands still.
    private(set) var level: Float = 0
    /// None of it was yours: what you didn't say needs no answer.
    var nobody: () -> Void = {}, other: () -> Void = {}
    let owner: Owner, second = Second()
    private var past: [(text: String, at: Date)] = []
    /// What the other listener made of the same words, if it was something else.
    private(set) var also = ""
    /// Both versions of what you said last, as they came: for the diary.
    private(set) var both: (quick: String, good: String, counts: String) = ("", "", "")
    // The good listener's side of what you are saying: where that begins in the sound, what it made of it, and until when it had listened.
    private var opened = Date(), start = Date(), good = "", raw = "", heardUntil = Date.distantPast
    private var hesitates = false  // the last thing it heard was "um", which speech recognition never tells
    private var before = (raw: "", text: "")  // a long talk is worked out in parts: this one is finished
    private var saying = 0, working: Date?, ran = Date.distantPast, wanted = false  // ran: when its last finished round began
    private var newest = Date.distantPast, told = "", wordsAt = Date()  // the quick one's last new word; what the app knows; when what counts last changed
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
    /// From the end of your voice to the quick one's last word, and to the words that count. Nil: there was a sound after it, so nobody knows.
    private(set) var late: Double?, done: Double?
    private var sound = Float(0), soundAt = Date.distantPast, voiceAt = Date.distantPast, loudAt = Date.distantPast  // soundAt: when a voice came in here, voiceAt: when it was heard
    private var recent: [(at: Date, sound: AVAudioPCMBuffer)] = [], since = Date.distantPast  // the last ten seconds, in memory only; what was heard before *since* is not for this recogniser
    /// Somebody louder than its own voice, just now. By the single piece of sound: a "yes" is too short for the average.
    private var loud: Bool { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(loudAt) < 1.5 }
    /// A voice, right now; its words come a moment later.
    var sounding: Bool { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(soundAt) < 0.3 }
    /// Names it should recognise: "Grok", not "Groot".
    private let names = ["Chama", "Claude", "Sonnet", "Opus", "Grok", "ChatGPT"] + Array(Set(["/Applications", "/System/Applications"].flatMap {
        ((try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? []).filter { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
    })).sorted().prefix(50)

    init(_ folder: URL = Diary.home) {
        owner = Owner(folder)
        mic.changed = { [weak self] in self?.close(); self?.open() }
        owner.out = { [weak self] b, at in
            guard let self else { return }
            lock.lock()
            if at > since { request?.append(b) }
            recent.append((at, b))
            while let old = recent.first, old.at.timeIntervalSinceNow < -10 { recent.removeFirst() }
            second.hear(b, at)
            level = Mic.loudness(b)
            sound += (level - sound) * 0.25
            if sound > 0.3 { (soundAt, voiceAt) = (Date(), at) }  // its own voice leaves at most 0.27
            if level > 0.35 { loudAt = Date() }
            lock.unlock()
        }
        owner.stranger = { [weak self] since in DispatchQueue.main.async { self?.takeBack(since) } }
    }

    func open() {
        guard !on else { return }
        owner.begin(Mute.Mic.all.first { $0.isDefault }?.id ?? "")
        if let problem = mic.open({ [owner] in owner.hear($0) }) { return failed(problem) }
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
        owner.end()
        second.forget()
        lock.lock(); recent = []; lock.unlock()
        level = 0
    }

    /// Deaf while Chama talks, so it doesn't answer itself.
    func deafen() {
        turn += 1
        lock.lock(); request = nil; lock.unlock()
        task?.cancel()
        task = nil
    }

    /// Chama stopped talking 0.8 seconds ago: if it heard some of that, start clean. But what you have said since then it hears once more:
    /// "tell" alone could still be its own word, and your sentence went on without its beginning.
    func hush() {
        guard text.isEmpty else { return }
        if selfHeard { listen(again: fellSilent) } else { echo = "" }
    }

    /// *going on*: the recogniser gave up in the middle of what you are saying; keep that. *again*: what you said since then it hears
    /// once more, or it would be lost with the old one.
    func listen(goingOn: Bool = false, again: Date? = nil) {
        if !talking() { echo = "" }
        selfHeard = false
        guard on, let recognizer, recognizer.isAvailable else { return }
        deafen()
        let r = SFSpeechAudioBufferRecognitionRequest(), mine = turn, began = Date(), from = again.map { max($0, fellSilent + 0.1) }  // never its own voice
        r.requiresOnDeviceRecognition = true
        r.contextualStrings = hints
        if goingOn { pieces.anew() } else {
            (text, pieces, past, told, opened) = ("", Pieces(), [], "", from ?? began)
            (good, raw, before, heardUntil, hesitates) = ("", "", ("", ""), .distantPast, false)
            stamp += 1
            saying += 1
        }
        lock.lock()
        since = from ?? .distantPast
        if again != nil { for old in recent where old.at > since { r.append(old.sound) } }
        request = r
        lock.unlock()
        task = recognizer.recognitionTask(with: r) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, mine == self.turn else { return }
                let raw = result?.bestTranscription.formattedString ?? "", piece = self.yours(raw)
                if piece.isEmpty, !raw.isEmpty { self.selfHeard = true }
                if !piece.isEmpty {
                    let t = self.pieces.hear(piece), now = Date()
                    if Rules.same(t, self.text) { self.text = t }  // only a capital or a comma: the clock goes on
                    if t != self.text {
                        if self.text.isEmpty { self.start = max(self.opened, now.addingTimeInterval(-4)) }  // a word comes up to three seconds behind the voice, and in a room with others the voice a second late
                        (self.text, self.quickFailures) = (t, 0)
                        self.past.append((t, now))
                        self.owner.word()
                        // The good one had these words before, and there was no voice since: nothing new, the clock goes on.
                        if !(self.caughtUp && Words.holds(self.good, t)) {
                            (self.lastWord, self.newest, self.wordsAt) = (now, now, now)
                            self.tell(t)
                            self.waitForMore()
                            self.work()
                        }
                    }
                }
                if error != nil || result?.isFinal == true {  // it gives up after long silences: start again
                    if !self.text.isEmpty {  // the timer above decides when you are done
                        self.gaveUp(Date().timeIntervalSince(began))
                        return self.listen(goingOn: true, again: self.lastWord.addingTimeInterval(-1.2))  // a word comes up to about a second behind the voice
                    }
                    self.quickFailures = Date().timeIntervalSince(began) < 1 ? self.quickFailures + 1 : 0
                    if self.quickFailures > 5 { return self.failed("Speech recognition isn't working right now.") }
                    let now = Date()  // you may begin just then
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if mine == self.turn { self.listen(again: now.addingTimeInterval(-0.5)) } }
                }
            }
        }
    }

    /// It hears you while it talks; its own words, if any slip through, don't count.
    private func yours(_ heard: String) -> String {
        let t = Rules.withoutEcho(heard, echo)
        // "I need your yes to…": a yes by itself is still yours, once it has stopped talking or if it is louder than its own voice.
        return t.isEmpty && asks && (Rules.isYes(heard) || Rules.onlyNo(heard)) && (!talking() || loud) ? heard : t
    }

    // -- the good listener -----------------------------------------------------------------------

    private var voiceEnd: Date { lock.lock(); defer { lock.unlock() }; return voiceAt }
    /// Seconds since there was a voice.
    private var quiet: Double { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(soundAt) }
    /// It is there, and it isn't stuck.
    private var helps: Bool { second.ready && Date().timeIntervalSince(working ?? Date()) < 3 }
    /// It has heard you to the end.
    private var caughtUp: Bool { helps && !good.isEmpty && heardUntil > voiceEnd + 0.1 }
    /// Your own names, then what is on the screen, then apps. Both listeners get them; speech recognition takes about a hundred.
    private var hints: [String] { Array((own + onScreen + names).prefix(100)) }
    private var quick: String {
        if cleaned.raw != text { cleaned = (text, Words.spelled(Words.clean(text))) }
        return cleaned.text
    }
    /// What you have said so far, the way it counts. While the good one hasn't heard the newest word, that is what the quick one has.
    private var words: String {
        let q = quick
        if good.isEmpty || ran < newest { return q }
        if chosen.quick != q || chosen.good != good { chosen = (q, good, Words.best(quick: q, good: good)) }
        return chosen.text
    }
    private var cleaned = (raw: "", text: ""), chosen = (quick: "", good: "", text: "")  // asked for many times with every word
    private var soFar: String { hesitates && ran >= newest ? words + " um" : words }  // for how long to wait: behind an "um" more is coming
    private func tell(_ t: String) { told = t; partial(t) }

    /// All you have said so far, once more. While it is at that, new words wait for the next round.
    private func work() {
        guard second.ready, !text.isEmpty else { return }
        guard working == nil else { return wanted = true }
        let mine = saying, now = Date()
        (working, wanted) = (now, false)
        second.listen(from: start, names: hints) { [weak self] heard, until in
            guard let self else { return }
            working = nil
            if mine == saying, !text.isEmpty { let had = words, raw = yours(heard); ran = now; if !raw.isEmpty { got(raw, until, had) } }
            if wanted { work() }
        }
    }
    private func got(_ raw: String, _ until: Date, _ had: String) {
        let t = Words.spelled(Words.clean(raw))
        self.raw = before.raw.isEmpty ? raw : before.raw + " " + raw
        good = before.text.isEmpty ? t : Words.clean(before.text + " " + t)
        heardUntil = until
        // A minute at a time: so even the longest talk is there a third of a second after your last word. Best cut where you take a breath.
        let long = until.timeIntervalSince(start), end = voiceEnd
        if long > 45 && until > end + 0.25 || long > 100 { (before, start) = ((self.raw, good), until) }
        let now = words, news = !Rules.same(now, had) || !Rules.same(now, told) && Rules.objects(now), um = !hesitates && Words.hesitates(raw)
        hesitates = Words.hesitates(raw)
        guard news || um else { return }
        // It has more of it than the quick one, whose words come 0.4 s behind your voice mostly, but every tenth time two seconds. You get the same
        // time to breathe as with a word that comes as usual.
        if um || Words.count(now) > Words.count(had) { lastWord = max(lastWord, min(end, until) + 0.4) }
        if news { wordsAt = Date(); tell(now) }
        waitForMore()
    }
    /// Goes on as soon as the good listener has heard you to the end. After 0.7 seconds, on a very busy Mac, with the quick one's words.
    private func sure(_ asked: Date = Date(), _ go: @escaping () -> Void) {
        if !helps || text.isEmpty || caughtUp || ran >= asked || Date().timeIntervalSince(asked) > 0.7 { return go() }
        if working ?? .distantPast < asked { work() }
        let now = stamp
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in if let self, now == stamp { sure(asked, go) } }
    }

    // -- have you finished? ----------------------------------------------------------------------

    /// Your last word was a moment ago: a short pause is worth thinking about, after a longer one you have finished.
    private func waitForMore() {
        stamp += 1
        let now = stamp, t = soFar, since = Date().timeIntervalSince(lastWord)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, Rules.thinkAfter(t) - since)) { if now == self.stamp { self.pause() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, (collecting ? max(1.0, Rules.pause(after: t) - 0.5) : known(t) ? 0.5 : Rules.pause(after: t, question: question, plan: plan)) - since)) {
            if now == self.stamp { self.deliver() }
        }
    }
    /// Not while there is still a voice: its words are on their way.
    private func pause(waited: Double = 0) {
        let now = stamp
        if helps, waited < 1, quiet < 0.2 {
            return DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { if now == self.stamp { self.pause(waited: waited + 0.05) } }
        }
        sure { [weak self] in
            guard let self, now == stamp else { return }
            compare()
            paused(words)
        }
    }
    private func compare() {
        let t = words, q = quick, other = t == q ? good : q
        also = Words.differs(t, other) ? other : ""
        both = (text, raw, good.isEmpty ? "quick, alone" : t == q ? "quick" : "good")
    }

    /// From then on it was a stranger. Only what you had said before counts; a word arrives about 0.4 s behind the voice.
    private func takeBack(_ since: Date) {
        guard on else { return }
        other()
        second.mute(since: since)
        guard !text.isEmpty else { return }
        let yours = Pieces.said(past, by: since.addingTimeInterval(0.4)), fooled = heardUntil > since  // the good one may have had the stranger's words already
        guard yours != text || fooled else { return }
        if yours.isEmpty { listen(); return nobody() }
        if fooled { (good, raw, heardUntil, hesitates) = (before.text, before.raw, .distantPast, false) }
        saying += 1  // and what it is at right now doesn't count
        if yours != text {
            (text, pieces, lastWord) = (yours, Pieces(yours), since)
            past = past.filter { $0.at <= since.addingTimeInterval(0.4) }
            listen(goingOn: true)
        }
        waitForMore()
        work()
    }

    /// Claude has something to say or do about exactly these words: now less silence is enough.
    func decided(acts: Bool) {
        guard on, !text.isEmpty, !collecting else { return }
        let now = stamp, left = Rules.pause(after: soFar, question: question, plan: plan, decided: true, acts: acts) - Date().timeIntervalSince(lastWord)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, left)) { if now == self.stamp { self.deliver() } }
    }

    /// The quick one can be over a second behind your voice. Handing over in between lost the words you were saying just then.
    private func deliver(waited: Double = 0) {
        let now = stamp
        sure { [weak self] in
            guard let self, now == stamp else { return }
            lock.lock(); let s = soundAt; lock.unlock()
            let quiet = Date().timeIntervalSince(s), t = words
            // A voice behind your yes, and its words aren't there yet: "yes… no, not that".
            let more = s > lastWord && quiet < 1.4 && (question ?? plan) != nil && (Rules.isYes(t) || Rules.isPlainYes(t))
            if waited < 3, !Rules.isStop(t), caughtUp ? quiet < 0.3 : more || Rules.stillTalking(sound: quiet, word: Date().timeIntervalSince(lastWord)) {
                return DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if now == self.stamp { self.deliver(waited: waited + 0.15) } }
            }
            held = waited
            let (quickly, all) = (newest.timeIntervalSince(s), wordsAt.timeIntervalSince(s))
            (late, done) = ((0...3).contains(quickly) ? quickly : nil, (-0.5...3).contains(all) ? max(0, all) : nil)
            compare()
            joins = pieces.joins
            if !Rules.same(told, t) { tell(t) }
            listen()
            said(t)
        }
    }
}
