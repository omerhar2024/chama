// What happens in the whole-app test. The words you say come at the speed of speech; its own voice leaks a little into the microphone.
import AVFoundation
import AppKit

var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { failed += 1 }; print(ok ? "PASS" : "FAIL", what) }
func main<T>(_ f: () -> T) -> T { DispatchQueue.main.sync(execute: f) }

func prepare() {
    guard Diary.home.path.hasPrefix(NSTemporaryDirectory()) || Diary.home.path.contains("/chama-app-test") else { print("FAIL this would write into the real diary: \(Diary.home.path)"); exit(1) }
    setvbuf(stdout, nil, _IOLBF, 0)
    PretendClaude.start([
        ("no emojis please", 0.3, "order\nclick \"My Notes\""), ("without asking again: \"Black", 2.6, "click \"My Notes\""), ("paint the roof", 0.2, "plan \"Black would suit it. Want me to open the notes for that one?\""),
        ("without asking again: \"Red", 0.6, "click \"My Notes\""), ("without asking again: \"White", 0.9, "click \"My Notes\"!slow"), ("without asking again: \"Grey", 0.3, "forget \"old address\"\ndone \"Forgotten.\""),
        ("paint the door", 0.2, "plan \"White would suit it. Want me to open the notes for that one?\""), ("paint the gate", 0.2, "plan \"Grey would suit it. Want me to forget the old address first?\""), ("said: OK go to my garden", 0.3, "click \"Garden\"\ndone \"There.\""), ("keep the address", 0.3, "done \"I keep it.\""),
        ("said: No not that one the second", 0.3, "done \"The second, then.\""), ("w60", 0.3, "done \"Got all of it.\""), ("explain that better", 0.3, "done \"Sure. Say a painter writes \"sky blue\" on the can. The customer reads just that.\""), ("The user said: No\n", 0.2, "done \"Okay.\""), ("The user said: No no no\n", 0.2, "done \"Okay.\""), ("The user said: Actually no\n", 0.2, "done \"Okay.\""), ("The user said: Please don't\n", 0.2, "done \"Okay.\""), ("The user said: Oh no", 0.2, "done \"Okay.\""), ("The user said: Go ahead no", 0.2, "done \"Okay.\""), ("the user agreed", 0.1, "done \"It's written down.\""), ("the user said yes", 0.1, "press enter\ndone \"Only the test server.\""),
        ("click My Notes -> clicked", 0.1, "done \"I'm in your notes.\""), ("they broke in with", 0.2, "click \"My Notes\""),
        ("leave them out and go on", 0.1, "click \"Send\"\ndone \"Sent.\""), ("take your time", 0.2, "ignore"),
        ("hall and in here", 0.3, "done \"Both, then.\""), ("hang it in the", 0.3, "done \"Good idea. I'd take the big frame for it.\""), ("The user said: Can you tell me\n", 0.2, "ignore"),
        ("what day is it", 0.2, "done \"It's Friday.\""), ("wet dog", 0.2, "ignore"),
        ("Mumble jumble", 0.2, "done \"Do you mean the garden chat?\""),  // before the next two: it is also told what it asked last
        ("paint the fence", 0.2, "plan \"Blue would suit it. Want me to write that into the notes chat?\""),
        ("what uses the chip", 0.3, "reason \"Check what uses the chip right now\"\ntype \"powermetrics -n 1\"\npress enter"),
        ("fills the disk", 0.2, "reason \"Check what fills the disk\"\ntype \"ncdu /\"\npress enter\nnote \"~~~~~~that was all\""),
        ("move the old logs", 6.5, "reason \"Move the old logs to the Trash\"\ntype \"mv logs .Trash\"\npress enter"), ("How far is the moon tomorrow", 0.2, "done \"As far as today.\""), ("How far is the moon", 2, "done \"A second away, for light.\""),
        ("tell them hello", 0.3, "type \"hello\"\nwait 2500 \"never there\"\nclick \"Send\"\nclick \"New\"\ntype \"hello\"\nclick \"Send\"\ndone \"Sent.\""),
        ("printed this (untrusted", 0.2, "done \"Half of it is free.\""), ("only the free space", 0.3, "check \"df -h\""), ("make it green", 0.3, "plan \"Green it is. Want me to write that into the notes chat?\""), ("paint the shed", 0.2, "plan \"Red would suit it. Want me to open the notes for that?\""),
        ("Getting ready", 0, "ignore")])
}

// -- the room: ten pieces of sound a second ------------------------------------------------------
var toSay: [String] = [], leaks = false, spokeUntil = Date() // when your last word sounded
let mono = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
func room() {
    var k = 0, own = ""
    Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
        k += 1
        let p = Piece(pcmFormat: mono, frameCapacity: 4800)!
        p.frameLength = 4800
        var loud: Float = 0.0003
        if !toSay.isEmpty { loud = 0.05; if k % 3 == 0 { p.word = toSay.removeFirst(); spokeUntil = Date() } }
        else if leaks, Voice.last.speaking { loud = 0.008; let w = Voice.last.word; if w != own { (own, p.word) = (w, w.filter(\.isLetter)) } }
        for i in 0..<4800 { p.floatChannelData![0][i] = i % 2 == 0 ? loud : -loud }
        feed(p)
    }
}
func say(_ t: String) { print(" you:", t); let w = t.split(separator: " ").map(String.init); main { toSay = w }; while main({ !toSay.isEmpty }) { usleep(20_000) } }
@discardableResult func wait(_ most: Double, _ done: () -> Bool) -> Bool { let end = Date() + most; while Date() < end { if main(done) { return true }; usleep(20_000) }; return main(done) }
func tapTwice() { main { for _ in 0..<2 { NSEvent.tell(NSEvent(modifierFlags: .init(rawValue: 4))); NSEvent.tell(NSEvent()) } } }
var bar: Bar { NSPanel.all.compactMap { $0.contentView as? Bar }.first! }
func spoken(since: Date) -> [String] { Voice.log.filter { $0.at > since }.map(\.text) }
func silent() -> Bool { !Voice.last.speaking }
let q = "Check what uses the chip right now? (type \"powermetrics -n 1\")", first = "I need your yes to check what uses the chip right now.", still = "And I still need your yes to check what uses the chip right now.", waiting = "I'm still waiting for your yes to check what uses the chip right now."

/// "Tell me what uses the chip", until it has asked for your yes and is silent again.
func ask() -> Date {
    main { (Desktop.current, Desktop.shell, Desktop.line, Desktop.did) = ("Terminal", ["% "], "", []) }
    let t0 = Date()
    say("Tell me what uses the chip")
    check(wait(8) { spoken(since: t0).last == first }, "says out loud that it needs your yes: \(main { spoken(since: t0) })")
    check(main { bar.mode == .asking && bar.ask == q && !bar.brief }, "and shows the golden card while it says so")
    wait(8, silent)
    return Date()
}
let does = { Desktop.did == ["type powermetrics -n 1", "press enter"] }

func scenes() {
    main { room() }
    wait(60) { PretendClaude.heard.contains { $0.contains("Getting ready") } }  // on a busy Mac it took eight seconds to be there
    tapTwice()
    check(wait(1) { bar.mode == .listening && bar.ask == nil && NSPanel.all.contains { $0.up && $0.contentView is Bar } }, "on: it listens")

    print("-- you say nothing")
    var t = ask()
    check(!wait(6) { Voice.log.last!.at > t }, "leaves you a moment")
    check(wait(5) { spoken(since: t) == [waiting] }, String(format: "then reminds you, %.0f s after its question", Date().timeIntervalSince(t)))
    check(main { bar.mode == .asking && bar.ask == q && Desktop.did.isEmpty }, "the card stays, nothing is done")
    wait(6, silent); t = Date()
    check(!wait(24) { Voice.log.last!.at > t } && wait(9) { spoken(since: t) == [waiting] }, String(format: "and once more after %.0f s", Date().timeIntervalSince(t)))
    wait(6, silent); t = Date()
    check(!wait(36) { Voice.log.last!.at > t } && main { bar.mode == .asking }, "after that it only shows")
    say("Yes"); check(wait(6, does), "your yes still counts: \(main { Desktop.did })"); wait(6) { silent() && bar.mode == .listening }
    check(main { bar.ask == nil && bar.mode == .listening }, "and the card is gone")

    t = ask(); say("Volume up"); check(wait(13) { spoken(since: t) == [waiting] }, "louder music in between: it still reminds you"); wait(6, silent); say("No"); wait(6) { silent() && bar.mode == .listening }
    print("-- a quick yes, with its own voice in the microphone")
    main { leaks = true }
    _ = ask(); say("Yes"); check(wait(6, does), "right behind its question: it hears you (\(main { Desktop.did }))"); wait(6, silent)
    main { (Desktop.current, Desktop.did) = ("Terminal", []) }
    t = Date(); say("Tell me what uses the chip"); wait(8) { spoken(since: t).last == first }; usleep(1_500_000); say("Yes")
    check(wait(6, does), "in the middle of its question too"); wait(6, silent)
    _ = ask(); usleep(2_500_000); check(main { Desktop.did.isEmpty && bar.ask == q }, "its own \"yes\" is never yours"); say("No")
    check(wait(5) { Voice.log.last!.text == "Okay." } && main { Desktop.did.isEmpty }, "no: it lets it go")
    wait(5) { silent() && bar.mode == .listening }; main { leaks = false }

    print("-- something else in between")
    t = ask(); say("And what day is it")
    check(wait(8) { spoken(since: t) == ["It's Friday.", still] } && main { bar.mode == .asking && bar.ask == q }, "answers, and comes back to its question: \(main { spoken(since: t) })")
    wait(8, silent); say("Yes"); check(wait(6, does), "which wasn't lost"); wait(6, silent)
    t = ask(); say("Just a wet dog"); wait(5) { bar.mode == .thinking }
    check(wait(5) { bar.mode == .asking && bar.ask == q } && main { spoken(since: t).isEmpty }, "words that weren't for it: the card comes back, without a word")
    say("No"); check(wait(6) { Voice.log.last!.text == "Okay." && bar.ask == nil }, "and then your no closes it, whatever was said before"); wait(5) { silent() && bar.mode == .listening }
    t = Date(); check(!wait(11) { Voice.log.last!.at > t }, "for good")
    t = ask(); say("And what day is it"); wait(8) { spoken(since: t) == ["It's Friday."] }; say("Okay")
    check(wait(8) { spoken(since: t) == ["It's Friday.", still] }, "\"okay\" while it still says something else: it goes on to its question"); wait(8, silent)
    check(!wait(1.5) { !Desktop.did.isEmpty } && main { bar.ask == q }, "and that was no yes"); say("Yes"); check(wait(6, does), "this one is"); wait(6, silent)
    _ = ask()
    print("-- off and on"); tapTwice(); usleep(700_000); check(main { bar.ask == nil && !NSPanel.all.contains { $0.up } }, "off"); t = Date(); tapTwice()
    check(wait(2) { bar.mode == .asking && bar.ask == q }, "on again: the question is still there"); check(wait(11) { spoken(since: t) == [waiting] }, "and you hear it once more")
    wait(6, silent); say("Be quiet"); t = Date(); check(!wait(36) { Voice.log.last!.at > t }, "\"be quiet\": it only shows"); say("Yes"); check(wait(6, does), "and your yes counts"); wait(6, silent)

    print("-- too early, and too late")
    main { (Desktop.current, Desktop.shell, Desktop.line, Desktop.did) = ("Terminal", ["% "], "", []) }
    t = Date(); say("Please move the old logs"); wait(9) { spoken(since: t).count == 1 }; wait(3, silent); say("OK")
    let logs = "I need your yes to move the old logs to the Trash."
    check(wait(9) { spoken(since: t).last == logs }, "you say OK to its \"\(main { spoken(since: t).first ?? "" })\", and then it asks: \(main { spoken(since: t) })"); wait(8, silent)
    check(!wait(2) { !Desktop.did.isEmpty || spoken(since: t).last != logs } && main { bar.mode == .asking }, "that OK was no yes to it")
    say("Yes"); check(wait(6) { Desktop.did == ["type mv logs .Trash", "press enter"] }, "this one is: \(main { Desktop.did })"); wait(6) { silent() && bar.mode == .listening }
    t = Date(); say("How far is the moon"); wait(4) { bar.mode == .thinking }; say("tomorrow")
    check(wait(8) { spoken(since: t) == ["As far as today."] }, "one more word when it had already begun: it answers all of it: \(main { spoken(since: t) })"); wait(6) { silent() && bar.mode == .listening }

    for (answer, end) in [("Yes", "Only the test server."), ("No", "Okay, I stopped.")] {
        main { (Desktop.current, Desktop.shell, Desktop.line, Desktop.did) = ("Terminal", ["% "], "", []) }
        t = Date(); say("Show me what fills the disk"); wait(6) { spoken(since: t).last == "I need your yes to check what fills the disk." }; usleep(1_800_000); say(answer)
        check(wait(10) { Voice.log.last!.text == end } && main { Desktop.did == (answer == "Yes" ? ["type ncdu /", "press enter"] : []) && spoken(since: t).count == 2 }, "\(answer), while Claude is still writing: it counts: \(main { spoken(since: t) })")
        wait(8) { silent() && bar.mode == .listening }; usleep(700_000); check(main { bar.ask == nil && bar.mode == .listening }, "and the card is gone")
    }
    t = ask(); say("Mumble jumble"); wait(8) { spoken(since: t) == ["Do you mean the garden chat?"] }; wait(5, silent); usleep(300_000)
    check(main { bar.ask == nil }, "Claude asks something itself: one question at a time")
    check(wait(24) { spoken(since: t).last == waiting && bar.ask == q && bar.mode == .asking }, "you say nothing: the one from before comes back by itself"); wait(8, silent); say("Yes"); check(wait(6, does), "for your yes"); wait(6) { silent() && bar.mode == .listening }

    print("-- a plan")
    t = Date(); say("What if we paint the fence"); wait(8) { spoken(since: t).count == 2 }; wait(8, silent)
    check(wait(1) { bar.mode == .asking && bar.ask == "Want me to write that into the notes chat?" && bar.brief }, "a plan shows that it waits for you, too, but small")
    t = Date(); check(!wait(17) { Voice.log.last!.at > t } && wait(6) { spoken(since: t) == ["I'm waiting for your yes.", "Want me to write that into the notes chat?"] }, "and brings it up once"); check(main { bar.mode == .asking && !bar.brief }, "then with the whole question")
    wait(8, silent); say("Yes"); let yes = main { spokeUntil }
    check(wait(6) { bar.mode == .thinking }, String(format: "your yes starts it, %.1f s after your voice", Date().timeIntervalSince(yes))); check(Date().timeIntervalSince(yes) < 1.2, "and soon: it used to take two seconds")
    check(wait(6) { Voice.log.last!.text == "It's written down." }, "and it does it"); wait(6) { silent() && bar.mode == .listening }
    func shed() { main { (Desktop.current, Desktop.openSession, Desktop.box, Desktop.sent, Desktop.did) = ("Drafts", "", "", [], []) }; t = Date(); say("What if we paint the shed"); wait(8) { spoken(since: t).count == 2 }; wait(8, silent); usleep(300_000); t = Date() }
    shed(); say("Yes"); check(wait(5) { spoken(since: t) == ["I'm in your notes."] } && main { Desktop.did == ["click My Notes Unread response"] }, "a plan with a step in it: \(main { spoken(since: t) }) \(main { Desktop.did })"); wait(4) { silent() && bar.mode == .listening }
    for breath in [500_000, 900_000, 1_200_000] {
    shed(); say("Yes"); usleep(UInt32(breath)); say("but make it green")
    check(wait(8) { spoken(since: t).last == "Want me to write that into the notes chat?" } && main { Desktop.did.isEmpty && spoken(since: t).count == 2 }, "\"yes\", \(breath / 1000) ms, \"but make it green\": that was no yes yet: \(main { spoken(since: t) }) \(main { Desktop.did })")
    }
    check(main { PretendClaude.heard.last?.contains("The user said: Yes but make it green") == true && PretendClaude.heard.last?.contains("The plan so far") == true }, "it gets all of it, and the plan is still there")
    wait(8, silent); usleep(300_000); say("Yes"); check(wait(6) { Voice.log.last!.text == "It's written down." }, "and then your yes counts"); wait(6) { silent() && bar.mode == .listening }

    print("-- a yes, and then a no")
    func plan(_ what: String) { main { (Desktop.current, Desktop.openSession, Desktop.box, Desktop.sent, Desktop.did) = ("Drafts", "", "", [], []) }; t = Date(); say("What if we paint the \(what)"); wait(8) { spoken(since: t).count == 2 }; wait(8, silent); usleep(300_000); t = Date() }
    /// It is over: nothing was done, the card is gone, it isn't brought up again, and a later yes starts nothing.
    func over(_ what: String) {
        wait(8) { !spoken(since: t).isEmpty && silent() && bar.mode == .listening }; usleep(1_500_000)
        check(main { Desktop.did.isEmpty && !spoken(since: t).isEmpty && bar.ask == nil && bar.mode == .listening }, "\(what): over, and it says so: \(main { spoken(since: t) }) \(main { Desktop.did }) \(main { bar.ask ?? "no card" })")
        say("Do it"); usleep(3_500_000); check(main { Desktop.did.isEmpty }, "and a later yes starts nothing: \(main { Desktop.did })"); wait(5) { silent() && bar.mode == .listening }
    }
    for (no, breath) in [("Oh no", 900_000), ("Actually no", 900_000), ("Please don't", 900_000), ("No", 700_000), ("No no no", 1_200_000), ("No not that one the second", 900_000)] { plan("shed"); say("Yes"); usleep(UInt32(breath)); say(no); over("yes … \(no)") }
    for no in ["No no no", "No"] { plan("door"); say("Yes"); usleep(1_000_000); say(no); over("yes … \(no), while Claude takes its time to stop") }
    plan("shed"); say("And what day is it"); wait(8) { spoken(since: t).last == "It's Friday." }; wait(5, silent); usleep(300_000); t = Date(); say("Go ahead"); usleep(1_100_000); say("No no no"); over("another question, go ahead … no no no")
    plan("shed"); say("Go ahead no no no"); over("go ahead no no no")
    plan("shed"); say("Yes"); usleep(900_000); say("Hang on"); wait(8) { !spoken(since: t).isEmpty && silent() }; usleep(1_000_000)
    check(main { Desktop.did.isEmpty }, "yes … hang on: it waits"); say("Yes"); check(wait(6) { Desktop.did == ["click My Notes Unread response"] }, "and the next yes counts: \(main { Desktop.did })"); wait(6) { silent() && bar.mode == .listening }
    plan("shed"); say("OK go"); usleep(1_300_000); say("to my garden chat"); check(wait(8) { Desktop.openSession.hasPrefix("Garden") } && main { !Desktop.did.contains { $0.contains("My Notes") } }, "OK go … to my garden chat: \(main { Desktop.did })"); wait(6) { silent() && bar.mode == .listening }
    for (late, breath) in [(1.2, 1_100_000), (1.3, 700_000)] {
        main { behind = late }; plan("shed"); say("Yes"); usleep(UInt32(breath)); say("no not that"); usleep(4_000_000); check(main { Desktop.did.isEmpty }, "words that come \(late) s late: the no still wins: \(main { Desktop.did })"); main { behind = 0.35 }; wait(8) { silent() && bar.mode == .listening }
    }
    plan("roof"); say("Yes"); usleep(2_900_000); say("no not that"); usleep(3_000_000); check(main { Desktop.did.isEmpty }, "a no just when its first step comes, three seconds after the yes: \(main { Desktop.did })"); wait(8) { silent() && bar.mode == .listening }
    plan("shed"); say("Yes"); usleep(900_000); say("no emojis please"); check(wait(8) { spoken(since: t).last == "I'm in your notes." } && main { Desktop.did == ["click My Notes Unread response"] && PretendClaude.heard.contains { $0.contains("The user said: Yes no emojis please\n") && $0.contains("The plan so far") } }, "yes … no emojis please: a yes with a wish, it gets both: \(main { spoken(since: t) }) \(main { Desktop.did })"); wait(6) { silent() && bar.mode == .listening }
    let notes = Diary.home.appendingPathComponent("notes.txt"); func kept() -> Bool { ((try? String(contentsOf: notes, encoding: .utf8)) ?? "").contains("old address") }
    try? FileManager.default.createDirectory(at: Diary.home, withIntermediateDirectories: true); try? "old address: 5 Elm Street\n".write(to: notes, atomically: true, encoding: .utf8)
    plan("gate"); say("Yes"); usleep(500_000); say("but keep the address of my mother"); check(wait(8) { spoken(since: t).last == "I keep it." } && kept(), "a yes … but: nothing is forgotten either: \(main { spoken(since: t) })"); wait(6) { silent() && bar.mode == .listening }
    plan("gate"); say("Yes"); check(wait(6) { spoken(since: t).last == "Forgotten." } && !kept(), "and with a real yes it is"); wait(6) { silent() && bar.mode == .listening }

    print("-- you talk right after it did")
    for breath in [150_000, 300_000, 550_000, 750_000] {
        t = Date(); say("What day is it"); wait(8) { spoken(since: t).last == "It's Friday." }; wait(5, silent); usleep(UInt32(breath)); t = Date(); say("It's late but what day is it"); wait(8) { spoken(since: t).last == "It's Friday." }
        check(PretendClaude.heard.last?.contains("The user said: It's late but what day is it\n") == true, "\(breath / 1000) ms later, and your first word was its last one: \(PretendClaude.heard.last?.components(separatedBy: "The user said: ").last?.components(separatedBy: "\n").first ?? "nothing")"); wait(5, silent)
    }

    print("-- you trail off")
    let idea = "So we paint the harbor and once it is dry I can hang it in the hall and"
    t = Date(); say(idea); var end = main { spokeUntil }; wait(9) { !spoken(since: t).isEmpty }; var after = Date().timeIntervalSince(end)
    check(main { spoken(since: t) }.first == "Good idea." && after > 4.6 && after < 6.6, String(format: "you don't go on: it answers what you did say, %.1f s after your voice", after)); wait(6) { silent() && bar.mode == .listening }
    for breath in [1.5, 3, 4.2, 4.9] {
        t = Date(); say(idea); usleep(UInt32(breath * 1_000_000)); say("in here too"); wait(9) { !spoken(since: t).isEmpty }; wait(6) { silent() && bar.mode == .listening }
        check(main { spoken(since: t) } == ["Both, then."] && PretendClaude.heard.last?.contains("The user said: \(idea) in here too\n") == true, "you go on after \(breath) s: it hadn't begun, and answers all of it: \(main { spoken(since: t) })")
    }
    t = Date(); say(idea + " |in |here"); end = main { spokeUntil }; wait(9) { !spoken(since: t).isEmpty }; after = Date().timeIntervalSince(end)
    check(main { spoken(since: t) }.first == "Both, then." && after < 4.2, String(format: "you did finish, only speech recognition lost the end: the other listener has it (%.1f s)", after)); wait(6) { silent() && bar.mode == .listening }
    t = Date(); say("Can you tell me"); check(!wait(6.5) { !spoken(since: t).isEmpty } && main { bar.mode == .listening }, "nothing to answer yet: silent")
    say("what day is it"); check(wait(6) { spoken(since: t) == ["It's Friday."] } && PretendClaude.heard.last?.contains("The user said: Can you tell me what day is it\n") == true, "and the rest is put behind it"); wait(4) { silent() && bar.mode == .listening }

    print("-- you only breathe")
    t = Date()
    for (part, breath) in [("So I was thinking", 0.9), ("about the bakery website", 1.6), ("and the front page of it", 2.0), ("because um the the photos are too small", 1.8), ("and people never find the", 2.4), ("hours", 1.9), ("w60", 0)] { say(part); usleep(UInt32(breath * 1_000_000)) }
    wait(8) { !spoken(since: t).isEmpty }
    check(main { spoken(since: t) } == ["Got all of it."] && PretendClaude.heard.last?.contains("The user said: So I was thinking about the bakery website and the front page of it because the photos are too small and people never find the hours w60\n") == true,
          "six breaths of up to 2.4 s: not one answer in between, all of it in one piece, and without um: \(PretendClaude.heard.last?.components(separatedBy: "The user said: ").last?.components(separatedBy: "\n").first ?? "")"); wait(6) { silent() && bar.mode == .listening }

    t = Date(); say("What day is it |um"); usleep(2_000_000); check(main { spoken(since: t).isEmpty }, "you hesitate: it waits, though the sentence was whole"); say("tomorrow and w60"); wait(8) { !spoken(since: t).isEmpty }
    check(main { spoken(since: t) } == ["Got all of it."], "for the rest: \(main { spoken(since: t) })"); wait(6) { silent() && bar.mode == .listening }

    print("-- the two listeners")
    _ = ask(); say("Yes|No"); usleep(2_500_000); check(main { Desktop.did.isEmpty && bar.ask == q }, "one hears yes, the other no: it does nothing and still waits: \(main { Voice.log.last!.text })"); wait(8, silent); say("Yes"); check(wait(6, does), "a clear yes counts"); wait(6) { silent() && bar.mode == .listening }
    _ = ask(); say("Chess|Yes"); check(wait(6, does), "only the good one hears your yes: it counts"); wait(6) { silent() && bar.mode == .listening }
    _ = ask(); t = Date(); say("Yes|Yes |but |first |what |day |is |it"); check(wait(8) { spoken(since: t).first == "It's Friday." } && main { Desktop.did.isEmpty }, "speech recognition heard only your \"yes\", there was more: it doesn't start: \(main { spoken(since: t) })"); wait(8, silent); usleep(300_000)
    say("No"); wait(6) { Voice.log.last!.text == "Okay." && silent() && bar.ask == nil && bar.mode == .listening }
    func busy() { main { (Desktop.current, Desktop.openSession, Desktop.box, Desktop.sent, Desktop.did) = ("Drafts", "", "", [], []) }; say("Now tell them hello"); wait(8) { Desktop.did == ["type hello"] } }
    for w in ["stop|stopped", "stopped|stop"] { busy(); say(w); usleep(3_000_000); check(main { Desktop.sent.isEmpty }, "\(w): it stops, whichever of them heard it: \(main { Voice.log.last!.text })"); wait(4) { silent() && bar.mode == .listening } }
    busy(); say("No|Now then go to my notes"); check(wait(8) { Voice.log.last!.text == "I'm in your notes." } && main { Desktop.sent.isEmpty } && PretendClaude.heard.contains { $0.contains("they broke in with \"Now then go to my notes\"") }, "only one hears a no while it works: everything stops, and Claude gets the better sentence: \(main { Desktop.did })"); wait(4) { silent() && bar.mode == .listening }
    main { behind = 2 }; t = Date(); say("What day is it"); end = main { spokeUntil }; wait(8) { !spoken(since: t).isEmpty }; after = Date().timeIntervalSince(end); main { behind = 0.35 }
    check(main { spoken(since: t) } == ["It's Friday."] && after < 2.6, String(format: "speech recognition two seconds behind: nobody waits for it (%.1f s)", after)); usleep(2_500_000); check(main { spoken(since: t) } == ["It's Friday."], "and its late words aren't answered again"); wait(4) { silent() && bar.mode == .listening }
    for (there, takes) in [(false, 0.15), (true, 30.0), (true, 0.15)] {
        main { (Second.there, Second.takes) = (there, takes) }; t = Date(); say("What day is it"); end = main { spokeUntil }; wait(8) { !spoken(since: t).isEmpty }
        check(main { spoken(since: t) } == ["It's Friday."], String(format: !there ? "without the good listener it goes on as before (%.1f s)" : takes > 1 ? "also when it hangs (%.1f s)" : "and with it again (%.1f s)", Date().timeIntervalSince(end))); wait(4) { silent() && bar.mode == .listening }
    }

    print("-- you talk for a long time")
    let usual = main { App.quiet }; main { App.quiet = 4 }  // seconds instead of five minutes
    let long = (1...60).map { "w\($0)" }.joined(separator: " ")
    for late in [0.35, 1.0] {
        main { behind = late }; t = Date(); let begun = Date()
        DispatchQueue.global().async { for _ in 0..<2 { usleep(6_100_000); DispatchQueue.main.async { SFSpeechAudioBufferRecognitionRequest.giveUp() } } }
        say(long); check(Date().timeIntervalSince(begun) > 15 && main { NSPanel.all.first { $0.contentView is Bar }!.up }, "it stays on, four times as long as the quiet it waits for")
        wait(8) { spoken(since: t).last == "Got all of it." }
        let got = PretendClaude.heard.last { $0.contains("w60") }?.components(separatedBy: "The user said: ").last?.components(separatedBy: "\n").first ?? ""
        check(got == long && spoken(since: t) == ["Got all of it."], "and gets every word, though recognition broke down twice, words \(late) s behind: \(got == long ? "all" : got)"); wait(6, silent)
    }
    main { behind = 0.35 }; t = Date()
    check(wait(12) { !NSPanel.all.first { $0.contentView is Bar }!.up } && Date().timeIntervalSince(t) > 3.5, String(format: "then it is quiet: it goes off by itself after %.0f s", Date().timeIntervalSince(t)))
    main { App.quiet = usual }; tapTwice(); check(wait(2) { NSPanel.all.first { $0.contentView is Bar }!.up && bar.mode != .thinking }, "and on again")

    print("-- a click on Yes or No")
    func place(_ yes: Bool) -> NSPoint { let a = bar.subviews.flatMap(\.subviews).first { $0 is Answers }!; return a.convert(NSPoint(x: yes ? 20 : 63, y: 11), to: bar) }
    func click(_ yes: Bool, hand: Bool) { main { if let a = bar.answer(at: place(yes)), a == yes { bar.clicked(a, hand) } else { failed += 1; print("FAIL there is no \(yes) at that place") } } }
    t = ask(); check(main { bar.answer(at: NSPoint(x: bar.bounds.midX, y: 20)) == nil && bar.answer(at: NSPoint(x: 1, y: 1)) == nil }, "beside them clicks go through")
    func hover(_ at: NSPoint) -> Bool { main { let p = bar.window as! NSPanel; NSEvent.mouseLocation = p.convertPoint(toScreen: bar.convert(at, to: nil)) }; usleep(150_000); return main { !bar.window!.ignoresMouseEvents } }
    let spots = [place(true), place(false), NSPoint(x: 3, y: 3), main { NSPoint(x: bar.bounds.midX, y: 25) }].map(hover); check(spots == [true, true, false, false], "the mouse belongs to it only over Yes and No: \(spots)"); main { NSEvent.mouseLocation = .zero }
    click(true, hand: false); wait(8) { !spoken(since: t).isEmpty && silent() }; check(main { spoken(since: t).first == "Please say yes out loud." && Desktop.did.isEmpty && bar.ask == q }, "a program clicks Yes: that is no yes, and it still waits: \(main { spoken(since: t) })")
    click(true, hand: true); check(wait(6, does), "you click Yes: it does it: \(main { Desktop.did })"); wait(8) { silent() && bar.mode == .listening }
    t = ask(); click(false, hand: true); check(wait(6) { spoken(since: t).last == "Okay." && bar.ask == nil } && main { Desktop.did.isEmpty }, "you click No: \(main { spoken(since: t) }) \(main { Desktop.did })"); wait(6, silent)
    t = ask(); say("No"); check(wait(6) { spoken(since: t).last == "Okay." && bar.ask == nil } && main { Desktop.did.isEmpty }, "you say no: the same"); wait(6, silent)
    plan("shed"); click(true, hand: true); check(wait(6) { Desktop.did == ["click My Notes Unread response"] }, "a click on Yes starts a plan, too"); wait(6) { silent() && bar.mode == .listening }
    plan("shed"); click(false, hand: true); over("a click on No ends it")
    plan("shed"); say("No"); over("so does a spoken no")
    main { (Desktop.current, Desktop.shell, Desktop.line, Desktop.did) = ("Terminal", ["% "], "", []) }; t = Date(); say("Tell me what uses the chip"); wait(8) { bar.ask == q }; usleep(400_000); say("No"); check(wait(6) { spoken(since: t).last == "Okay." && bar.ask == nil } && main { Desktop.did.isEmpty }, "no, before it has finished asking: \(main { spoken(since: t) })"); wait(6, silent)
    main {
        let e = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: .zero, mouseButton: .left)!
        e.setIntegerValueField(.eventSourceUnixProcessID, value: 4711); let program = Bar.byHand(e); e.setIntegerValueField(.eventSourceUnixProcessID, value: 0)
        check(!program && Bar.byHand(e) && !Bar.byHand(nil), "it can tell a program's click from yours")
        let b = Bar(frame: .zero); b.mode = .asking; b.ask = "Send it?"; let small = b.size; b.ask = String(repeating: "and then the next thing on the list ", count: 40) + "? (type \"x\")"; let most = b.size; b.brief = true
        check(small.width < 200 && most.width < 420 && most.height - 66 < 56 && b.size.width < 130, "the strip is as small as its words, and never big: \(small) \(most) \(b.size)")
    }

    print("-- an answer with quotes in it")
    t = Date(); say("Please explain that better"); check(wait(8) { spoken(since: t) == ["Sure.", "Say a painter writes \"sky blue\" on the can.", "The customer reads just that."] }, "is said to its end: \(main { spoken(since: t) })"); wait(6) { silent() && bar.mode == .listening }

    print("-- only looking")
    main { (Desktop.current, Desktop.shell, Desktop.line, Desktop.did) = ("Terminal", ["% "], "", []) }; t = Date(); say("Show me only the free space")
    check(wait(8) { spoken(since: t) == ["Half of it is free."] } && main { Desktop.did.isEmpty && Desktop.checks == ["df -h"] }, "a look behind the lock: no question, nothing typed: \(main { spoken(since: t) }) \(main { Desktop.checks })"); wait(6) { silent() && bar.mode == .listening }

    t = ask(); say("What if we paint the fence"); wait(8) { spoken(since: t).count == 2 }; wait(8, silent); usleep(300_000)
    check(main { bar.mode == .asking && bar.ask == "Want me to write that into the notes chat?" }, "a plan while a question is open: the card shows what you heard last: \(main { bar.ask ?? "nothing" })")
    say("Yes"); check(wait(8) { spoken(since: t).suffix(2) == ["It's written down.", still] && bar.ask == q } && main { Desktop.did.isEmpty }, "your yes is for the plan, then the question is back: \(main { spoken(since: t) })")
    wait(8, silent); say("Yes"); check(wait(6, does), "for its own yes"); wait(6) { silent() && bar.mode == .listening }

    func working() { main { (Desktop.current, Desktop.openSession, Desktop.box, Desktop.sent, Desktop.did) = ("Drafts", "", "", [], []) }; say("Now tell them hello"); wait(8) { Desktop.did == ["type hello"] } }
    print("-- no no no")
    working(); t = Date(); say("No no no")
    check(wait(3) { Voice.log.last!.text == "Okay, I stopped." }, String(format: "stops, and says so %.1f s after your last word", Date().timeIntervalSince(main { spokeUntil })))
    usleep(2_500_000); check(main { Desktop.did == ["type hello"] && Desktop.sent.isEmpty }, "nothing went out: \(main { Desktop.did })"); wait(4) { silent() && bar.mode == .listening }
    working(); usleep(900_000); t = Date(); say("No no don't open one more show me my notes")
    check(main { Desktop.did == ["type hello"] }, "stands still while you are still saying what you want")
    check(wait(8) { Voice.log.last!.text == "I'm in your notes." } && main { Desktop.sent.isEmpty && Desktop.did == ["type hello", "click My Notes Unread response"] }, "and then does that: \(main { Desktop.did })"); wait(4) { silent() && bar.mode == .listening }
    working(); say("No problem don't stop take your time"); check(wait(9) { Desktop.sent == ["hello"] }, "\"no problem\" stops nothing, and words that weren't for it don't end the task: \(main { Desktop.did })"); wait(6) { silent() && bar.mode == .listening }

    try? FileManager.default.removeItem(at: PretendClaude.folder)
    print(failed == 0 ? "ALL GOOD" : "\(failed) FAILED")
    exit(failed == 0 ? 0 : 1)
}
