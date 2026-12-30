// What Chama may do on its own, what it must ask about first, and what it never does.
// Adapted from Open Ultron's desktop_control.py, pilot_mode.py and ultron_safety.py
// (Apache License 2.0, see NOTICE). Pure functions only, so test/run.sh can check them.
import AppKit

struct Item {
    let name: String, kind: String
    var value = ""  // what a text box holds
    var inPage = true  // on the web page itself, not the browser's own bars (bookmarks, tabs)
    var password = false
    var frame = CGRect.zero
    var ref: AXUIElement? = nil
}

struct Screen {
    var app: String, bundle: String, pid: pid_t, title: String
    var items: [Item] = [], texts: [String] = []
    var focusRole = "", focusName = "", focusValue = "", focusPassword = false, focusEditable = false
    var url = ""  // the page in a browser
    /// A test copy of something on this Mac: nothing in it is real.
    var isLocal: Bool {
        guard let h = URL(string: url)?.host?.lowercased() else { return false }
        return ["localhost", "127.0.0.1", "::1", "[::1]"].contains(h) || h.hasSuffix(".localhost") || h.hasSuffix(".test")
    }
    var hasPassword: Bool { focusPassword || items.contains { $0.password } }
}

/// What makes a step worth a question. A yes covers that one kind for the rest of the task.
enum Risk: String { case money = "paying", losing = "deleting", access = "changing access", sending, computer = "changing your Mac", settings = "changing a setting", marked = "something you called risky", fetching = "downloading or installing" }
enum Verdict: Equatable { case go, ask(String, Risk), refuse(String) }

enum Command: Equatable {
    case open(String), click(String, double: Bool, right: Bool), type(String), press(String)
    case wait(Int), waitFor(Int, String, gone: Bool), say(String), done(String), voice(String), speed(Double), model(String), ignore, look, tap(Int, Int, String)
    case recall(String), remember(String), forget(String), check(String), note(String), reason(String), plan(String), order, drop, name(String), sounds(String), risky(String), safe(String), hear(String)
}

private func rx(_ p: String) -> NSRegularExpression {
    try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
}
private func hit(_ r: NSRegularExpression, _ s: String) -> Bool {
    r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
}

enum Rules {
    // Password managers and macOS's own permission prompts: never read, never touched.
    private static let never = rx("1password|bitwarden|lastpass|dashlane|keepass|nordpass|proton ?pass|keychain|^passwords$|com\\.apple\\.passwords|^wallet$|securityagent|usernotificationcenter|universalaccessauthwarn|coreservicesuiagent|authorizationhost|loginwindow")
    // Every line here can change the whole Mac.
    private static let careful = rx("terminal|iterm|warp|ghostty|kitty|alacritty|script ?editor|automator|shortcuts|disk ?utility|installer|migration")
    private static let settings = rx("system ?settings|system ?preferences")
    private static let browser = rx("com\\.apple\\.safari|google\\.chrome|microsoft\\.edge|brave|firefox|thebrowser|opera|vivaldi|chromium")
    // What a label can do. Most of it is simply part of your request: see worthAsking.
    private static let risks: [(Risk, NSRegularExpression)] = [
        (.money, rx("\\b(buy|pay|purchase|checkout|check out|subscribe|donate|transfer|withdraw|deposit|trade(?! (pages?|names?|types?|lists?|templates?)\\b)|sell|bid|upgrade (to|your plan|plan|account)|(order|book|reserve) (now|it|this|and)|(place|submit|complete|confirm|finish)( your| my| the)? (order|booking|purchase|payment|reservation)|start( my| your)?( free)? trial)\\b")),
        (.fetching, rx("\\b(download|install(?! steps (from|for|in|on|of|to)\\b))\\b(?! (history|folder|location))")),
        (.losing, rx("\\b(delete|remove|erase|discard|uninstall|trash|wipe|reset|overwrite|don.?t save|merge|move to bin|empty (the )?bin|format (disk|drive|volume))\\b|^replace\\b")),
        (.access, rx("\\b(allow|grant|authori[sz]e|approve|deploy|shut ?down|restart|log ?out|sign ?out)\\b")),
        (.sending, rx("\\b(send|post|publish|submit|reply|share|invite|comment|tweet|call|join)\\b")),
    ]
    static func risk(_ label: String) -> Risk? { let does = action(label); return risks.first { hit($0.1, does) }?.0 }

    /// What a tap lands on. The page itself is no button, and its name only the page's title: an empty margin counted as "… Search & buy …",
    /// and a "Buy now" drawn on such a page would have counted as nothing.
    static func tapped(_ role: String, _ name: String, called what: String) -> String { name.isEmpty || ["AXWebArea", "AXWindow", "AXScrollArea"].contains(role) ? what : name }

    /// What you told it to treat as risky for good: "the Dustly live site is risky".
    static var marked: [String] = []
    private static func isMarked(_ label: String, _ s: Screen) -> Bool {
        let all = plain([label, s.app, s.title, s.url].joined(separator: " "))
        return marked.contains { !plain($0).isEmpty && all.contains(plain($0)) }
    }
    /// "Careful, that's risky", "ask me first", "don't run anything without asking me": then every risk is asked about in this task.
    static func wantsCare(_ said: String) -> Bool {
        hit(rx("\\b(don.?t|do not|never|no|nothing|not)\\b(?! (stop|pause|quit|rest|wait|ask|finish)\\b)[^.]{0,60}?\\b(without|before|until|unless)( you| i| we)?( have| ve| had| first)? ((ask|check)(ing|ed)?|my (ok|okay|yes|permission|approval)|(say|said) (so|yes|go|ok|okay)|agreed?|approved?)\\b"), said)
            || hit(rx("\\b(risky|be careful|carefully|ask( me)? (first|before)|(check|confirm) with me|(tell|show|warn|let) me( know)?( first)? before (you|doing|anything)|run (it|this|that|them|everything|anything) (by|past) me)\\b|(^|[.,!?] *|\\b(ok|okay|hey|please|but|and) )careful\\b"), said)
            && !hit(rx("\\b(((not|isn.?t|aren.?t|nothing|never|don.?t|do not|without|no (need|reason|point))( (that|this|it|s|is|really|very|too|so|be|to|need|have|even|bother|you|any|anything|at|all|ever|keep|always|want|think|for|me|i|should|must))*) (risky|careful|ask|check|confirm)|(stop|quit|skip|no more)( all| the)* (ask|check|confirm)ing)"), said)  // "you don't need to ask me", but not "don't touch anything ask me first"
    }
    private static let ownComputer = rx("\\b(install|uninstall|shut ?down|restart|don.?t save|overwrite)\\b|^replace\\b")
    private static let letsIn = rx("\\b(allow|grant|authori[sz]e|approve)\\b")
    private static let spends = rx("\\b(buy|pay|order|purchase|book|reserve|subscribe|donate|transfer|sell|bid|trade|upgrade|trial|check ?out|deposit|withdraw)\\w*")
    private static let connects = rx("\\b(allow|grant|authori[sz]e|approve|connect|link|sign ?in|log ?in|give .{0,20}access)\\b")

    /// Your request is the yes for the whole task. Worth a question are only: changes to this
    /// Mac; what you called risky; and spending real money or letting someone into an account
    /// when you didn't mention it. Nothing on a test copy on this Mac.
    /// *plan*: what you two talked over and you agreed to. Its yes counts for what it names, not for paying, deleting or commands.
    private static func worthAsking(_ r: Risk, _ label: String, _ s: Screen, inPage: Bool, said: String, plan: String = "") -> Bool {
        if isMarked(label, s) || wantsCare(said) { return true }
        let page = isBrowser(s) && inPage
        if page, s.isLocal { return false }
        switch r {
        case .computer, .marked, .fetching, .settings: return true
        case .losing: return s.bundle == "com.apple.finder" || !page && hit(ownComputer, label)
        case .access: return !page && hit(ownComputer, label) || hit(letsIn, action(label)) && ![said, plan].contains { hit(connects, $0) && !hit(negation, $0) }
        case .money: return !hit(spends, said) || hit(negation, said)
        case .sending: return false
        }
    }
    // Labels that report a state and do nothing: "Greenhouse … Merge conflicts · 2 pull requests".
    private static let status = rx("\\b(merge conflicts?|ready to merge|(open |closed |draft )?pull requests?|unread (response|reply|message)s?|(needs|waiting for|awaiting) (your )?(approval|reply|review|input))\\b")
    private static func action(_ name: String) -> String { status.stringByReplacingMatches(in: name, range: NSRange(name.startIndex..., in: name), withTemplate: "") }
    private static let goTo = rx("\\b(go|going|open|switch|show|take me|bring up|back)\\b")
    private static let searchBox = rx("\\b(search|find|filter|url)\\b|^address")
    private static let editors: Set<String> = ["com.apple.TextEdit", "com.apple.Notes", "com.apple.Stickies", "com.apple.iWork.Pages", "com.microsoft.Word", "md.obsidian"]
    private static let calculator = "com.apple.calculator"
    static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox"]
    static let freeKeys: Set<String> = ["tab", "shift+tab", "esc", "up", "down", "left", "right", "pageup", "pagedown", "home", "end", "cmd+c", "cmd+a", "cmd+v", "cmd+n", "cmd+t", "cmd+f", "cmd+l", "cmd+z", "cmd+r", "cmd+up", "cmd+down"]

    static func isBrowser(_ s: Screen) -> Bool { hit(browser, s.bundle) }

    static func blocked(_ s: Screen) -> Bool { hit(never, s.app) || hit(never, s.bundle) }

    private static func isCareful(_ s: Screen) -> Bool { hit(careful, s.app) || hit(careful, s.bundle) }
    private static func stayOut(_ s: Screen) -> Verdict { .refuse("I stay out of \(s.app). Please do that yourself.") }

    // -- what your own words already allow --------------------------------------------------

    private static let negation = rx("\\b(don.?t|do not|not|never|without|before|until|unless|draft)\\b")
    private static let sendWords = rx("\\b(can|could|would|will) you (please |just )?(send|submit|post|publish)\\b|(?<!\\b(i|will|ll|we|you|they|he|she|to|would|could|can|and i) )\\b(send|submit|post|publish)\\b|\\b(press|hit) (enter|return|send)\\b")

    /// "…and send it" is a yes to sending. "Don't send it yet" is not.
    static func wantsSend(_ said: String) -> Bool { !hit(negation, said) && hit(sendWords, said) }
    /// "Don't send it", "write it but don't post": then it can't. "Don't send it there, send it to Ben" and "OK, now send it" are an
    /// order again; "don't send it, I'll send it myself" and "I want to read the post first" are not.
    static func forbidsSend(_ said: String) -> Bool {
        if hit(rx("\\bbefore (you |we |i )?(send|submit|post)"), said) && !wantsCare(said) { return true }  // "ask me before sending" is a question, not a no
        guard let no = dontSend.matches(in: said, range: NSRange(said.startIndex..., in: said)).last, let at = Range(no.range, in: said) else { return false }
        return !hit(afterAll, plain(String(said[at.upperBound...])))
    }
    private static let dontSend = rx("(\\b(don.?t|do not|never|without)\\b|(?<!\\b(if|why) )\\bnot\\b(?!\\W+(there|here|in|on|at|this|that|the)\\b))[^.]{0,25}?\\b(send|submit|post|publish)\\w*")
    private static let afterAll = rx("\\b(ok|okay|now|instead|rather)( (you can|please|just|now))* (send|submit|post|publish)( (it|that|this|them))?( (now|please|instead))*$|(?<!\\b(i|ll|will|we|you|they|he|she|to|the|a|my|your|did|say|said|says|until|before|when|if|can|could|should|would)) (send|submit|post|publish) ((it|that|this|them) )?(to|in|into|on|over|there|here)\\b")
    private static let unsent = Verdict.refuse("the user said not to send it")

    /// "Go to Greenhouse" and the row starts with "Greenhouse": what else the row mentions is no
    /// reason to ask. Only for rows with details in apps; on a web page anyone can write a label.
    static func goesTo(_ said: String, _ i: Item, _ s: Screen) -> Bool {
        let words = plain(i.name).split(separator: " ").map(String.init), heard = plain(said).filter { $0 != " " }
        guard !isBrowser(s) || !i.inPage, !hit(negation, said), hit(goTo, said) else { return false }
        return (1...4).contains { n in
            guard words.count >= n + 3 else { return false }
            let lead = words.prefix(n).joined(separator: " "), run = words.prefix(n).joined()
            return run.count > 3 && heard.contains(run) && risk(lead) == nil
        }
    }

    /// A long label cut to its first words. If what made Chama ask is cut off, it says so.
    static func brief(_ name: String) -> String {
        guard name.count > 32 else { return name }
        var short = ""
        for w in name.split(separator: " ") { if short.count + w.count > 26 { break }; short += (short.isEmpty ? "" : " ") + w }
        if short.isEmpty { short = String(name.prefix(26)) }
        let a = action(name), r = risks.lazy.map(\.1).compactMap { $0.firstMatch(in: a, range: NSRange(a.startIndex..., in: a)) }.first
        let word = r.flatMap { Range($0.range, in: a) }.map { a[$0].lowercased() }
        return short + "…" + (word.map { short.lowercased().contains($0) ? "" : " (it says “\($0)”)" } ?? "")
    }

    // -- password and key boxes: never touched, not even one that shows its letters ----------

    private static let secretBox = rx("(?<![a-z])(pass[ _-]?(word|code|phrase)s?|pin|(api|access|secret|private|licen[cs]e|encryption|recovery|security|auth)[ _-]?keys?|secret|token|credentials?|(seed|recovery) phrase|cvv|cvc|(security|verification) code|one[ -]time|otp|2fa|mfa)(?![a-z])")
    static func isSecret(_ name: String) -> Bool { hit(secretBox, name) }
    /// Would a key or a paste land in such a box now?
    static func inSecret(_ s: Screen) -> Bool { s.focusPassword || (textRoles.contains(s.focusRole) || s.focusEditable) && isSecret(s.focusName) }
    private static let secret = Verdict.refuse("that's a password or key box: leave it to the user, and do the rest")

    // -- downloads and installs: you hear what and how big before anything starts ------------

    static func fetches(_ command: String) -> Bool {
        hit(rx("\\b(curl|wget|aria2c)\\b[^|;&]*( -[a-z]*[oJ]\\b| --(remote-name|output)|\\.(dmg|pkg|zip|gz|tgz|sh|bin|gguf|safetensors|iso)\\b)|\\b(curl|wget)\\b.*\\|\\s*(sudo )?(ba|z)?sh\\b|\\bwget\\b|\\b(brew|port) (install|reinstall|upgrade|bundle)|\\b(npm|pnpm|yarn|bun) (i|install|add|ci|update|upgrade)\\b|\\b(npx|bunx|uvx|pipx)\\b|\\bpip3? (install|download)|\\buv (add|sync|tool install|pip install)|\\b(gem|cargo|go|conda|mamba|apt|apt-get|mas) (install|get|download)|\\b(ollama|docker|podman|git lfs) (pull|run)|\\bgit clone\\b|\\b(hf|huggingface-cli) download|\\blms get|\\bsoftwareupdate\\b.*(-i|--install|-d|--download)|\\binstaller -pkg|\\bxcode-select --install"), command)
    }
    /// "Download Qwen 3, about 20 GB": names a size, or says that it is unknown.
    static func hasSize(_ s: String) -> Bool { hit(rx("\\d[\\d.,]*\\s*(kb|mb|gb|tb|kilobytes?|megabytes?|gigabytes?|gigs?|megs?)\\b|size (is )?unknown|unknown size"), s) }
    static func wantsFetch(_ said: String) -> Bool { hit(rx("\\b(download|install|pull)\\w*"), said) && !hit(negation, said) }

    /// "No, close it", and nothing else: that is the yes for closing the Terminal window in front. If a program
    /// still runs in there, Terminal itself asks before it goes.
    private static func closes(_ said: String, _ s: Screen) -> Bool {
        s.bundle == "com.apple.Terminal" && !isMarked("", s) && hit(rx("^((no|yes|ok|okay|please|now|just|can you|could you|\(me)) )*close (it|this|that|(this|that|the)( terminal)? (window|tab|one)|(the |this |that )?terminal)( (please|now|too|then|\(me)))*$"), plain(said))
    }

    // -- a new idea is talked over first ------------------------------------------------------

    /// "Can we build a brain…", "I want to create…", "what if we…": thinking out loud, no order.
    static func isIdea(_ said: String) -> Bool {
        let make = "(build|create|make|design|develop|set ?up|start|launch|have|do|put together|come up with)"
        return hit(rx("\\b((can|could|should|shall|why don.?t) (we|you and i)|what if (we|i|you)|how about we|let.?s|i.?m (thinking|wondering)|i (have|had|got) (an|this) idea|(i|we) (want|wanna|would like|.?d like|need)( to)?) (maybe |also |just |like |basically )*\(make)\\b|\\bi.?m thinking (of|about)\\b|\\b(new|an|this|my) idea\\b|\\bwhat if (we|i)\\b"), said)
            && !hit(rx("\\b(go ahead and|right now|just do it|do it now)\\b"), said)
    }
    static func lastSentence(_ t: String) -> String {
        var words = t.split(whereSeparator: \.isWhitespace), last: [Substring] = []
        while let w = words.popLast(), last.isEmpty || !".!?".contains(w.last!) { last.insert(w, at: 0) }
        return last.joined(separator: " ")
    }
    /// A plan ends with a whole question that says what a yes starts, never with just "Go?".
    static func asksFully(_ plan: String) -> Bool { offers(plan) && lastSentence(plan).split(separator: " ").count >= 6 }
    /// Ends by offering to do one thing, so a yes is a yes to that. "Shall I start with the logo or the site?" isn't.
    static func offers(_ plan: String) -> Bool {
        let q = lastSentence(plan)
        return q.hasSuffix("?") && !hit(rx("\\bor\\b"), q) && hit(rx("\\b(would you like me to|do you want me to|want me to|shall i|should i|may i|can i|could i|okay if i|ok if i)\\b"), q)
    }
    /// For a plan that still doesn't ask properly the second time.
    static func withQuestion(_ plan: String) -> String {
        if offers(plan) { return plan }
        let bare = lastSentence(plan).split(separator: " ").count <= 3 && hit(rx("\\b(go|ok|okay|ready|start|agreed)\\b"), lastSentence(plan))
        return (bare ? String(plan.trimmingCharacters(in: .whitespacesAndNewlines).dropLast(lastSentence(plan).count)).trimmingCharacters(in: .whitespaces) : plan) + " Would you like me to start with that?"
    }
    /// Your start signal for a plan you talked over: "go" always, and any normal yes when the plan offered to do one thing.
    /// Not "right" by itself: that is often just listening along.
    static func isGo(_ said: String, plan: String) -> Bool {
        let s = plain(said)
        if hit(negation, said) || said.contains("?") { return false }
        if hit(rx("^((ok|okay|yes|yeah|yep|alright|all right|great|perfect|cool|sounds good|now|\(me)|please|sure|so|and|then) )*(go|go ahead|go for it|start|start (it|that|now|building|with that)|let s (go|do it|do that|start|build it)|do it|do that|build it|make it|make it happen|get started|you can (go|start))( (now|please|\(me)|then|ahead|and (do|build|start) (it|that)))*$"), s) { return true }
        guard offers(plan) || !plan.contains("?"), s != "right" else { return false }
        if offers(plan), endsInYes(said) { return true }
        return isYes(said) || offers(plan) && hit(rx("^((yes|yeah|yep|yup|sure|ok|okay|correct|right|exactly|great|perfect) )*(yes|yeah|correct|right|sure|exactly|perfect|that (s|is) (fine|right|correct|good|great|perfect)|sounds (good|great|right)|i would|i do|please do)( (yes|yeah|please|\(me)|thanks|thank you))*$"), s)
    }
    /// While a plan is being talked over: reading is fine, making or sending something is not.
    static func changes(_ c: Command, _ label: String = "") -> Bool {
        switch c {
        case .type: return true
        case .press(let k): return !freeKeys.contains(canonical(k)) || ["cmd+v", "cmd+n", "cmd+z"].contains(canonical(k))
        case .click(let name, _, _), .tap(_, _, let name): return risk(name) != nil || hit(rx("\\b(new|create|add|start|run|save|apply|generate|build|rename|stop|resume|edit)\\b"), name)
        default: return false
        }
    }

    /// Asked while it works: this wants an answer now, not at the end.
    static func isQuestion(_ s: String) -> Bool {
        s.contains("?") || hit(rx("^((ok|okay|so|\(me)|hey|and|but|wait) )*(what|how|why|when|where|who|which|is|are|did|do|does|can|could|have|has|will|would|you (there|just stop))\\b"), plain(s))
    }

    // -- talking to someone else ----------------------------------------------------------------

    static func isMute(_ s: String) -> Bool {
        hit(rx("^((ok|okay|\(me)|hold on|wait|sorry|please|one second|one sec) )*(mute|mute yourself|go on mute|don t listen|stop listening for a (minute|moment|second)|i m on (a|the) (call|phone|phone call)|i m (getting|taking) a call|i have a call|i m talking to (someone|somebody)( else)?)( (now|please|\(me)|for a (minute|moment|second)|hold on))*$"), plain(s))
    }
    static func isUnmute(_ s: String) -> Bool {
        hit(rx("^((ok|okay|hey|hi|alright|all right) )*(unmute|un mute|(\(me) )?i m back( \(me))?|(you can )?listen again|(i m )?done with (my|the) call|\(me))( (now|please|again|\(me)|unmute|i m back|are you there|you there))*$"), plain(s))
    }

    /// *yes*: the kinds of risk you already agreed to in this task.
    static func click(_ i: Item, right: Bool, _ s: Screen, said: String = "", yes: Set<Risk> = [], plan: String = "") -> Verdict {
        if i.password || i.kind == "Text box" && isSecret(i.name) || inSecret(s) && plain(i.name).hasPrefix("paste") { return secret }
        if blocked(s) { return stayOut(s) }
        func check(_ r: Risk) -> Verdict { yes.contains(r) || !worthAsking(r, i.name, s, inPage: i.inPage, said: said, plan: plan) ? .go : .ask("Click \(brief(i.name))?", r) }
        if i.kind == "Text box" { return .go }  // putting the cursor somewhere changes nothing
        if isCareful(s) { return i.name == "Close" && closes(said, s) ? .go : check(.computer) }
        if right || s.bundle == calculator { return .go }
        if isMarked(i.name, s) { return check(.marked) }
        if hit(settings, s.app) || hit(settings, s.bundle) {
            if risk(i.name) == .fetching { return check(.fetching) }
            if !["Checkbox", "Option", "Button"].contains(i.kind) || i.kind == "Button" && hit(lookingAround, i.name) { return .go }
            if hit(grave, i.name) { return check(.computer) }
            return planned(i, plan, said) ? .go : check(.settings)
        }
        if goesTo(said, i, s) { return .go }
        if let r = risk(i.name) { return r == .sending && forbidsSend(said) ? unsent : check(r) }
        return .go
    }

    // In System Settings one yes covers the task: it once asked nine times about one switch. Not these.
    private static let grave = rx("\\b(erase|reset|delete|restart|shut ?down|log ?out|sign ?out|transfer|update now|upgrade|firewall|filevault|encrypt\\w*|gatekeeper|lockdown|pass(word|code|key)s?|touch id|remote (login|management|apple ?events)|(screen|file) sharing)\\b")
    // Going somewhere, also through a search result: "Allow assistive applications…, Privacy & Security".
    private static let lookingAround = rx("^(back|forward|search|close|minimi[sz]e|zoom|full screen)\\b|, (general|accessibility|appearance|desktop & dock|displays|sound|notifications|focus|screen time|lock screen|privacy & security|users & groups|internet accounts|keyboard|trackpad|mouse|network|wi.?fi|bluetooth|battery|spotlight|wallpaper)$")
    /// Part of the plan you agreed to: "Add", "Open" and the like, and a switch only if the plan names it.
    private static func planned(_ i: Item, _ plan: String, _ said: String) -> Bool {
        guard !plan.isEmpty, !wantsCare(said) else { return false }
        let words = Set(plain(plan).split(separator: " "))
        return i.kind == "Button" || plain(i.name).split(separator: " ").contains { $0.count > 2 && words.contains($0) }
    }

    /// Is Enter harmless here? Only where we know it is: search boxes, editors, Calculator.
    static func enterIsSafe(_ s: Screen) -> Bool {
        if s.bundle == calculator { return true }
        if editors.contains(s.bundle) { return s.focusRole == "AXTextArea" }
        return textRoles.contains(s.focusRole) && hit(searchBox, s.focusName)
    }

    static func press(_ combo: String, _ s: Screen, said: String = "", yes: Set<Risk> = []) -> Verdict {
        if blocked(s) { return stayOut(s) }
        func check(_ r: Risk, _ q: String) -> Verdict { yes.contains(r) || !worthAsking(r, "", s, inPage: true, said: said) ? .go : .ask(q, r) }
        let k = canonical(combo), inBox = textRoles.contains(s.focusRole), last = k.split(separator: "+").last.map(String.init) ?? ""
        if inSecret(s), ["backspace", "delete", "space"].contains(last) || last.count == 1 && (!k.contains("cmd") || "vxcz".contains(last)) { return secret }
        if freeKeys.contains(k) { return .go }
        if isCareful(s) { return k == "cmd+w" && closes(said, s) ? .go : check(.computer, "Press \(combo) in \(s.app)?") }
        let sends = k == "cmd+enter" || k == "enter" && (inBox || s.focusRole.isEmpty) && !enterIsSafe(s) || k == "cmd+shift+d" && s.bundle == "com.apple.mail"
        if sends, s.bundle != calculator { return forbidsSend(said) ? unsent : check(.sending, "Send it?") }
        if k.hasSuffix("backspace") || k.hasSuffix("delete"), !inBox, s.bundle != calculator { return check(.losing, "Delete it?") }
        return .go
    }

    static func type(_ text: String, _ s: Screen, yes: Set<Risk> = []) -> Verdict {
        if blocked(s) { return stayOut(s) }
        if inSecret(s) { return secret }
        if s.hasPassword {  // next to one, only into a box that says what it is, and nothing that jumps to the next box
            if s.focusName.isEmpty || !(textRoles.contains(s.focusRole) || s.focusEditable) { return .refuse("there is a password or key box here, and it isn't clear which box is selected: click the box you mean first") }
            if text.contains(where: { $0.isNewline || $0 == "\t" }) { return .refuse("next to a password or key box, type one line without tabs, one box at a time") }
        }
        if redact(text) != text { return .refuse("I don't type passwords, codes or card numbers. Please do it yourself.") }
        if isCareful(s) {
            let r: Risk = fetches(text) ? .fetching : .computer  // a yes to a command is no yes to a download
            return yes.contains(r) ? .go : .ask("Type \(text.prefix(60)) in \(s.app)?", r)
        }
        // Outside a text box, letters are shortcuts (in Gmail, "e" archives a mail). An app that
        // shows nothing about itself can only be judged from its picture.
        if textRoles.contains(s.focusRole) || s.focusEditable || s.focusRole.isEmpty || s.bundle == calculator { return .go }
        return .refuse("no text box is selected: click one first")
    }

    /// Opens if you named it, it is a web search, a plain address or a test copy on this Mac. A
    /// long one nobody named could carry your data to a stranger: Claude must take the plain one.
    static func site(_ url: URL, said: String) -> Verdict {
        guard let host = url.host?.lowercased(), ["http", "https"].contains(url.scheme ?? ""), url.user == nil else {
            return .refuse("That isn't a web address I can open.")
        }
        var there = Screen(app: "", bundle: "", pid: 0, title: "")
        there.url = url.absoluteString
        if isMarked("", there) { return .ask("Open \(host)?", .marked) }
        let parts = host.split(separator: ".")
        let known = ["google.com", "duckduckgo.com", "bing.com"]
        if there.isLocal || known.contains(where: { host == $0 || host == "www." + $0 }) { return .go }
        if url.query == nil, url.fragment == nil, url.path.count <= 30, host.count <= 40 { return .go }
        let label = parts.count >= 2 ? String(parts[parts.count - 2]) : host
        let heard = said.lowercased().filter { $0.isLetter || $0.isNumber }
        if label.count > 2, heard.contains(label.filter { $0 != "-" }) { return .go }
        return .refuse("open just \(host) and go on from there")
    }

    /// "Do the test on the screen": the window in front then speaks for you, for this task.
    static func readsScreen(_ said: String) -> Bool {
        hit(rx("\\b(do|run|follow|start|carry out|execute|complete|read)\\b.{0,40}\\b(test|prompt|instructions?|steps?|tasks?|checklist|what it says)\\b.{0,30}\\b(screen|here|page|window|in front)\\b|^(ok |okay |\(me) |please |now )*(do|run|start) the test( now| please| \(me))*$"), said.trimmingCharacters(in: .punctuationCharacters))
    }

    static func canonical(_ combo: String) -> String {
        let alias = ["control": "ctrl", "command": "cmd", "option": "alt", "opt": "alt", "return": "enter", "escape": "esc", "del": "delete", "win": "cmd"]
        let keys = combo.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }.map { alias[$0] ?? $0 }
        let mods = ["ctrl", "cmd", "shift", "alt"]
        return (mods.filter(keys.contains) + keys.filter { !mods.contains($0) }).joined(separator: "+")
    }

    /// "Open the calculator app, please" -> "calculator"; nil if it asks for more than that.
    static func appToOpen(_ said: String) -> String? {
        let r = rx("^(?:(?:ok|okay|alright|all right|now|please|just|hey|so|and|then|got it|\(me)|can you|could you|would you|will you|go ahead and),? )*(?:open|launch|start|go to|switch to|go back to)(?: up)? (?:the |my )?(.+?)(?: app| browser)?(?:,? please)?[.!]?$")
        guard let m = r.firstMatch(in: said, range: NSRange(said.startIndex..., in: said)), let n = Range(m.range(at: 1), in: said) else { return nil }
        return String(said[n])
    }

    // -- at once, without Claude --------------------------------------------------------------

    /// A whole sentence with one meaning. One word more, and it goes to Claude as always.
    enum Instant: Equatable {
        case scroll(Int), more, keys(String), louder(Float), sound(Bool), pause, play, next
        /// These leave every window alone, so they are fine while Chama works in one or waits for your yes.
        var isSound: Bool { switch self { case .louder, .sound, .pause, .play, .next: return true; default: return false } }
    }
    /// Its name, and how the recogniser writes it.
    private static let me = "(?:chama|shama|sharma|shar)"
    private static let lead = rx("^((ok|okay|alright|all right|now|please|just|hey|so|and|then|got it|\(me)|can you|could you|would you|will you|are you able to|i need you to|i want you to|go ahead and|cool|in) )+")
    private static let tail = rx("( (please|now|right now|then|started|for me|again|thanks|thank you|\(me)))+$")
    /// "Chama, scroll down": it can only mean Chama.
    static func isNamed(_ said: String) -> Bool { hit(rx("^((ok|okay|hey|now|so|alright|please) )*\(me)\\b"), plain(said)) }
    /// Your words without "okay, can you" in front and "please" behind.
    private static func bare(_ said: String) -> String {
        [lead, tail].reduce(plain(said)) { t, r in r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "") }
    }
    private static let bit = "a (little bit|little|tiny bit|bit)", tune = "(the )?(volume|sound|music)", clip = "(the |this |that )?(video|music|song)"
    private static let known: [(String, Instant)] = [
        ("(scroll|page) down( more| further| the page)?|keep scrolling( down)?", .scroll(600)), ("(scroll|page) up( more| further| the page)?", .scroll(-600)),
        ("scroll down \(bit)( more)?|scroll \(bit) down", .scroll(200)), ("scroll up \(bit)( more)?|scroll \(bit) up", .scroll(-200)),
        ("\(bit) more", .more),
        ("(scroll|go) (all the way )?(back )?(down )?to (the )?(very )?bottom( of (the|this) page)?|scroll all the way down", .scroll(100_000)),
        ("(scroll|go) (all the way )?(back )?(up )?to (the )?(very )?top( of (the|this) page)?|scroll all the way up", .scroll(-100_000)),
        ("go back( (a|one) page)?", .keys("cmd+[")), ("go forward( (a|one) page)?", .keys("cmd+]")), ("(refresh|reload)( (the|this) page)?", .keys("cmd+r")),
        ("(open )?(a )?new tab", .keys("cmd+t")), ("((go|switch) to )?(the )?next tab", .keys("ctrl+tab")), ("((go|switch) to )?(the )?previous tab", .keys("ctrl+shift+tab")),
        ("close (this |the )?(current )?tab", .keys("cmd+w")), ("reopen (the |that |my )?(last |closed )?tab|bring (the |that |my )?(last )?tab back|bring back (the |that |my )?(last )?tab", .keys("cmd+shift+t")),
        ("(turn )?\(tune) up|turn up \(tune)|turn it up|(make it )?louder", .louder(0.125)), ("(turn )?\(tune) down|turn down \(tune)|turn it down|(make it )?quieter", .louder(-0.125)),
        ("((turn )?\(tune) up|turn up \(tune)|turn it up) \(bit)|\(bit) louder", .louder(0.0625)), ("((turn )?\(tune) down|turn down \(tune)|turn it down) \(bit)|\(bit) quieter", .louder(-0.0625)),
        ("(turn )?(the )?sound off|turn off the sound|mute (the )?(sound|volume|music|video)", .sound(false)), ("(turn )?(the )?sound (back )?on|turn (back )?on the sound|unmute (the )?(sound|volume|music|video)", .sound(true)),
        ("(pause|stop) \(clip)|pause( it| this| that)?|press pause", .pause), ("(resume|continue|unpause) \(clip)|play (the )?(video|music)|(play|resume|unpause)( it)?|(keep|continue) playing|press play", .play),
        ("(play |go to )?(the )?next (song|track)|skip (this |the )?(song|track)", .next),
    ]
    private static let phrases = known.map { (rx("^(\($0.0))$"), $0.1) }
    static func instant(_ said: String) -> Instant? {
        guard !said.contains(where: \.isNumber) else { return nil }  // "scroll down 3 pages" says more than the list knows
        let s = bare(said)
        return phrases.first { hit($0.0, s) }?.1
    }

    // "Go to the voice assistant, what is it waiting for": where to, and what you want there.
    private static func words(_ s: String) -> [String] {
        let digits = ["one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10"]
        return s.lowercased().split { !$0.isLetter && !$0.isNumber }.map { digits[String($0)] ?? String($0) }
    }
    /// How the recogniser mishears your names, from what you corrected: "Zorbix (sounds like sore bricks)".
    static var misheard: [(NSRegularExpression, String)] = []
    static func learnMisheard(_ names: [String]) {
        misheard = names.flatMap { n -> [(NSRegularExpression, String)] in
            let p = n.components(separatedBy: " (sounds like ")
            guard p.count == 2 else { return [] }
            return p[1].dropLast(p[1].hasSuffix(")") ? 1 : 0).components(separatedBy: ",").map { words($0).joined(separator: " ") }.filter { $0.count > 3 }.map { (rx("\\b\(NSRegularExpression.escapedPattern(for: $0))\\b"), words(p[0]).joined(separator: " ")) }
        }
    }
    private static let going = rx("^(?:(?:go(?: back)? to|switch(?: back)? to|take me(?: back)? to|bring up) )+(.+)$")  // also with a stutter: "go to go to Claude"
    // What may follow the name of a place. Anything else could be part of a name that was misheard: that is for Claude.
    private static let onward = rx("^(what|where|how|who|why|when|which|is|are|did|does|do|can|could|tell|see|now|let|i|so|check|look|and (then|what|where|how|who|why|is|are|tell|ask|see|check|look|read|open|show|find|write|type|send|click|scroll|give|say|do|let|go|download|answer|reply|explain|make|put|create|start|run|add|use|get))\\b")
    /// The places you may mean, the longest name first. "Go to Claude my aunt called" is none: "my aunt called" is no new thought.
    static func places(_ said: String) -> [(name: [String], rest: String)] {
        var out: [(name: [String], rest: String)] = []
        let heard = [lead, rx("( (please|now|right now|then|started|for me|again|thanks|thank you))+$")].reduce(words(said).joined(separator: " ")) { t, r in r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "") }  // not its own name: "go to Chama"
        for t in [heard, misheard.reduce(heard) { t, m in m.0.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: m.1) }] {
            guard let m = going.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let n = Range(m.range(at: 1), in: t) else { continue }
            let w = t[n].split(separator: " ").map(String.init)
            for k in stride(from: w.count, to: 0, by: -1) {
                let rest = w[k...].joined(separator: " ")
                if (rest.isEmpty || hit(onward, rest)), !out.contains(where: { $0.name == Array(w[..<k]) }) { out.append((Array(w[..<k]), rest)) }
            }
        }
        return out
    }

    /// A chat's name without what its row says about it: "My Notes Unread response" -> "My Notes".
    static func title(_ row: String) -> String {
        [rx("[, ]+(started by claude from|forked from|merge conflicts)\\b.*$"), rx("([, ·]+(running|awaiting input|needs your input|unread \\w+|merged|closed|draft|ready to merge|\\d+ pull requests?))+$")]
            .reduce(row) { t, r in r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "") }
    }
    /// The control Claude means. The screen it gets says "My Notes (Link)", and it often copies the kind along.
    static func find(_ name: String, in items: [Item]) -> Item? {
        func plain(_ n: String) -> String { n.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }  // a line break or two spaces: the same name
        let live = items.filter { $0.kind != "Heading" }, want = plain(name)
        func named(_ n: String, _ from: [Item]) -> Item? {
            from.first { plain($0.name) == n } ?? from.filter { plain($0.name).contains(n) }.min { $0.name.count < $1.name.count }
        }
        if let i = named(want, live) { return i }
        if want.hasSuffix(")"), let p = want.range(of: " (", options: .backwards), p.lowerBound > want.startIndex {
            let bare = String(want[..<p.lowerBound]), kind = String(want[p.upperBound...].dropLast())
            if items.contains(where: { $0.kind.lowercased() == kind }), let i = named(bare, live.filter { $0.kind.lowercased() == kind }) ?? named(bare, live) { return i }
        }
        // A chat's row ends in what it is doing, and that may have changed since Claude read it: the same chat, by its whole name.
        func chat(_ n: String) -> String { plain(n).replacingOccurrences(of: " (running|awaiting input|unread response)( \\((link|row|button)\\))?$", with: "", options: .regularExpression) }
        return chat(want) == want ? nil : live.first { chat($0.name) == chat(want) }
    }

    /// You clicked *clicked*, a search button or box, but the keys don't go there yet: the one search box it brought up.
    static func searchBox(after clicked: String, in items: [Item]) -> Item? {
        let boxes = items.filter { $0.kind == "Text box" && !$0.password && !isSecret($0.name) && hit(searchBox, $0.name) }
        return hit(searchBox, clicked) && boxes.count == 1 ? boxes[0] : nil
    }

    /// A list is a column of equal rows. A link with the same words in a message is not in it.
    static func list(_ items: [Item]) -> [Item] {
        items.filter { i in ["Link", "Row"].contains(i.kind) && items.filter { $0.kind == i.kind && $0.frame.minX == i.frame.minX && $0.frame.width == i.frame.width }.count > 2 }
    }
    static let claudeApp = "com.anthropic.claudefordesktop"
    private static let small: Set<String> = ["the", "my", "a", "an", "of", "for", "to", "in", "on", "at", "and", "with", "chat", "chats", "session", "conversation", "thread", "channel"]
    /// The one chat you mean, or nil. Its full name, or the part before " - "; or, where *seen* tells which chats there are
    /// besides the ones in view, some of its words, if no other chat has them all. *sure*: no longer name begins like this.
    static func chat(_ said: String, in items: [Item], seen: [String]? = nil, names: [String] = []) -> (row: Item, rest: String, sure: Bool)? {
        let places = places(said)
        guard !places.isEmpty else { return nil }
        let rows = list(items).map { (row: $0, title: title($0.name)) }, all = Set(rows.map(\.title) + (seen ?? []))
        func squash(_ w: [String]) -> String { (["the", "my"].contains(w.first) ? w.dropFirst() : w[...]).joined() }
        /// Nil: no such chat. Otherwise the row, if there is just one and it is in view.
        func one(_ fits: (String) -> Bool) -> Item?? {
            let titles = all.filter(fits), there = rows.filter { $0.title == titles.first }
            return titles.isEmpty ? nil : .some(titles.count == 1 && there.count == 1 ? there[0].row : nil)
        }
        for p in places {
            var name = p.name
            while name.count > 1, ["chat", "session", "conversation", "thread"].contains(name.last) { name.removeLast() }
            let want = squash(name)
            guard want.count > 2 else { continue }
            let lead = { (t: String) in squash(words(t.components(separatedBy: " - ")[0])) }
            if let hit = one({ squash(words($0)) == want }) ?? one({ lead($0) == want }) {
                guard let i = hit else { return nil }
                return (i, p.rest, p.rest.isEmpty && !all.contains { $0 != title(i.name) && squash(words($0)).hasPrefix(want) })
            }
        }
        guard seen != nil else { return nil }
        for p in places {
            let want = p.name.filter { !small.contains($0) }
            // One word is only enough if it is a name you use and the chat begins with it: "the plan" could be anything.
            guard want.count > 1 || want.count == 1 && names.contains(where: { words($0).joined() == want[0] }) else { continue }
            func has(_ t: String) -> Bool {
                let there = words(t).filter { !small.contains($0) }
                if want.count == 1 { return there.first == want[0] }
                var w = want
                for i in w.indices.dropLast().reversed() where there.contains(w[i] + w[i + 1]) { w.replaceSubrange(i...i + 1, with: [w[i] + w[i + 1]]) }  // "photo graph" is "PhotoGraph"
                // Together and in that order, at most one other word in between: "build voice" is not "Build step 1: …, lamps by voice".
                return there.indices.contains { from in
                    var at = from
                    for x in w {
                        guard let next = there[min(at, there.count)...].firstIndex(of: x) else { return false }
                        at = next + 1
                    }
                    return there[from] == w[0] && at - from <= w.count + 1
                }
            }
            if let hit = one(has) { return hit.map { ($0, p.rest, false) } }  // nothing if two fit, or the one is out of sight
        }
        return nil
    }

    // -- your yes ---------------------------------------------------------------------

    private static func plain(_ s: String) -> String {
        s.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
    static func isYes(_ s: String) -> Bool {
        hit(rx("^(yes|yeah|yep|yup|sure|ok|okay|do it|do that|go ahead|confirm|proceed|correct|right|of course|absolutely|take care of it|handle it|just do it|go for it)( (yes|yeah|please|do it|do that|go ahead|just do it|sure|i did|i do|i want (it|that)|take care of it|handle it|go for it|\(me)))*$"), plain(s))
    }
    /// An answer to Chama's question. Saying the thing itself is a yes: "send it", "just delete it".
    static func approves(_ said: String, _ question: String) -> Bool {
        if isYes(said) { return true }
        guard !hit(negation, said), !hit(rx("^no\\b"), plain(said)), plain(said).split(separator: " ").count <= 10 else { return false }
        if question.hasPrefix("Click "), hit(rx("^((yes|yeah|ok|okay|just|please) )*click( it| that| on it)?( please| now)*$"), plain(said)) { return true }
        if question == "Send it?" { return isSendNow(said) }  // "send it to Anna instead" is something else
        let filler: Set<String> = ["yes", "yeah", "ok", "okay", "please", "just", "it", "that", "this", "the", "and", "now", "go", "ahead", "do", "in", "a", "chama", "shama", "sharma", "shar", "click", "press", "on", "button", "i", "said"]
        let heard = plain(said).split(separator: " ").map(String.init)
        // "Go open the session" is a yes to clicking it, unless the button itself is serious.
        let going: Set<String> = ["open", "to", "there", "into", "session", "chat", "tab", "page", "window", "one"]
        if question.hasPrefix("Click "), ["go", "open", "click"].contains(heard.first ?? ""), risk(question) == nil, heard.allSatisfy({ filler.contains($0) || going.contains($0) }) { return true }
        let words = heard.filter { !filler.contains($0) }
        let asked = plain(question).split(separator: " ").map(String.init)
        if hit(rx("\\bgo (to|back|there|into|in|on)\\b"), plain(said)) { return false }  // "OK, go to the logs"
        // Its words, and among them what it would do: "search the code", "yeah the code", but not just "the code".
        let does = plain(deed(question)).split(separator: " ").map(String.init).first { !["click", "press", "type"].contains($0) }
        return !words.isEmpty && words.allSatisfy(asked.contains) && (["yes", "yeah", "ok", "okay"].contains(heard[0]) || words.contains { $0 == does })
    }
    /// Its question, and your answer as speech recognition really hears it: "Do" for "Do it", or garbled words and then a
    /// clear yes ("You brought some sheep yes"). For paying, deleting and downloads only the plain words of *approves* count.
    static func agrees(_ said: String, _ question: String, _ risk: Risk) -> Bool {
        approves(said, question) || ![.money, .losing, .fetching, .marked].contains(risk) && endsInYes(said)
    }
    /// One of the two listeners heard your yes. The other one heard a no, or, where it can't be undone, no yes: then it asks once more.
    static func doubts(_ also: String, _ question: String, _ risk: Risk) -> Bool {
        !also.isEmpty && (declines(also) || objects(also) || [.money, .losing, .fetching, .marked].contains(risk) && !approves(also, question))
    }
    static func endsInYes(_ said: String) -> Bool {
        let s = plain(said), yes = "(yes|yeah|yep|do it|do that|go ahead|go for it)"
        if ["do", "yes do", "ok do", "okay do"].contains(s) { return true }
        return s.split(separator: " ").count <= 12 && hit(rx("\\b\(yes)( (please|now))*$"), s) && !hit(negation, said) && !said.contains("?")
            && !hit(rx("^(no|nope|nah)\\b|\\b(if|or|maybe|when|(he|she|they|you|who) (say|said|says)|(should|shall|did|do|does|will|would|could|can) (i|you|we|he|she|they|it))\\b|^((ok|okay|so|and|but) )*(what|how|why|when|where|who|which|is|are|did|does|should|shall)\\b|\\byour yes\\b"), s)  // "I need your yes": that is itself
    }
    /// "No" and "no, don't do that", but not "No it's still there": that says how things are, not what you want.
    static func refuses(_ said: String) -> Bool { !hit(goesOn, plain(said)) && (hit(rx("^(not (now|yet|today)|leave it|skip (it|that)|forget it)\\b"), plain(said)) || isNo(said) && !hit(rx("^(no|nope|nah) (it|that|this|there|he|she|they|you|i|we) (?!don )"), plain(said))) }
    /// A no and nothing else: "no no no", "no, don't do that". "No, look in the other folder" asks for something.
    static func onlyNo(_ said: String) -> Bool { refuses(said) && hit(rx("^((no|nope|nah|not|now|yet|today|cancel|stop|don t|do not|never ?mind|forget|skip|leave|do|it|that|this|please|thanks|thank you|ok|okay|\(me)) ?)+$"), plain(said)) }

    /// "No emojis please", "don't make it red", "not too long": how you want it, not that you don't. Behind a yes it belongs to that yes.
    static func limits(_ said: String) -> Bool {
        hit(rx("^(no|not|nothing) (more|longer|less|later|bigger) than\\b|^not too \\w+|^(no )?(don t|do not) (make|use|add|include|mention|put|write|say|be) (?!(it|that|this|them|anything|one)( (please|now|yet|there|here|\(me)))*$)\\w+"
            + "|^no (?!(no|not|don|do|stop|wait|cancel|scrap|ditch|abort|undo|discard|delete|remove|drop|kill|forget|never|leave|skip|look|use|take|open|go|try|click|send|make|just|i|you|it|that|this|he|she|they|we|the|my|your|its|his|her|our|a|an|one|thanks|thank|way|need|problem|rush|chance|sir|later|today|tomorrow|maybe|actually|please|first|sorry|good|other|another|let|give|show|tell|what|how|why|where|when|who|which|but|and|or|if|because|in|on|at|to|for|with|\(me))\\b)[a-z]+( (?!(it|that|this|them|one)\\b)[a-z]+)?( (please|in it|in there|at all|this time))*$"), plain(said))
    }

    /// The end of a plan: "oh no", "actually no", "please don't", also "go ahead… no no no". Not "hang on": then it waits.
    static func declines(_ said: String) -> Bool {
        let s = plain(said)
        return refuses(said) || onlyStops(said) && hit(rx("\\b(no|nope|nah|not|don t|do not|stop|cancel|never ?mind|forget)\\b"), s)
            || hit(rx("^((yes|yeah|yep|sure|ok|okay|go|ahead|do|it|that|please|oh|wait|actually) )+(no|nope|stop|cancel|never ?mind)( (no|nope|stop|wait|please|\(me)))*$"), s)
    }

    // -- its open question ----------------------------------------------------------------------

    /// What your yes would start: "Search Dustly's code? (type "clear; cd …")" is "search Dustly's code". The command is there to read.
    static func deed(_ question: String) -> String {
        let q = (question.range(of: "? (").map { String(question[..<$0.lowerBound]) } ?? question)
            .replacingOccurrences(of: " \\((it says) [“\"]?([^”\")]*)[”\"]?\\)", with: ", because $1 $2", options: .regularExpression)
            .replacingOccurrences(of: "[?.! ]+$", with: "", options: .regularExpression)
        return q.dropFirst().first?.isLowercase == true ? q.prefix(1).lowercased() + q.dropFirst() : q
    }
    enum Asking { case first, still, waiting, which }
    /// "Search Dustly's code?" sounded like news, as if it was doing it already: after 36 of 85 questions the user said something
    /// that was neither yes nor no. So it says that it needs you.
    static func needsYes(_ question: String, _ how: Asking = .first) -> String {
        let what = question == "Send it?" ? "before this goes out" : "to " + deed(question)  // its own "send it" must never sound like your yes
        switch how {
        case .first: return "I need your yes \(what)."
        case .still: return "And I still need your yes \(what)."  // you talked about something else in between
        case .waiting: return "I'm still waiting for your yes \(what)."  // you said nothing
        case .which: return question == "Send it?" ? "Is that your yes, so this can go out?" : "Is that your yes \(what)?"  // a yes that may have been for somebody else
        }
    }

    // -- "no" while it works --------------------------------------------------------------------

    private static let before = "(oh|ah|uh|um|hey|whoa|ok|okay|please|actually|just|god|my|\(me))", halt = "(no|nope|nah|stop|cancel|don t|do not|never ?mind|wait|hold on|hang on)"
    /// "No problem", "don't stop", "no, just do it", "wait for the page": all of that means go on.
    private static let goesOn = rx("^(\(before) )*(no )*((no|not) (a problem|problem|worries|worry|rush|hurry|need to hurry|doubt|(it s|that s|this is|it is|that is) (fine|ok|okay|good|all good|great|right|perfect))|(don t|do not) (worry|rush|hurry|forget|stop|wait|cancel|hold|pause|quit|(you|we|i|they) (think|want|have|need))|wait (for|until|till))\\b|^(\(before) )*(no )+(\(before) )*(do (it|that)|go (on|ahead)|keep going|continue|carry on|finish)\\b")
    private static let begins = rx("^(\(before) )*(no|nope|nah|stop|cancel|never ?mind|forget (it|that)|wait|hold on|hang on|(don t|do not)( (don t|do not|no))*$|not (that|this|there|here|in|the|now|yet)|wrong|(that s|this is|it s|you re in) (the wrong|wrong|not (the|that|this|what|right|it|my|there|here)))\\b|\\bno no\\b")
    /// Said anywhere: "…stop it", "…and don't click anything". But "don't make it too long" only says how: that joins the task.
    private static let forbids = rx("(?<!\\b(don t|do not|never) )\\bstop( it| that| now| please| \(me))*$|\\b(don t|do not) (do (it|that|this|anything)|send|post|start|open|click|press|type|touch|delete|remove|close|create|submit|buy|pay|archive|publish|go (there|in|into|to|on)|(run|move|change) (it|that|this|anything)|write (that|anything)|make (a|an|another|any|new))\\b")
    /// Everything stands still at this, from the first word on, until it is clear what you want.
    static func objects(_ said: String) -> Bool {
        let s = plain(said)
        return hit(begins, s) && !hit(goesOn, s) || hit(forbids, s)
    }
    /// And that was all of it: "no no no", "stop it", "don't do that".
    static func onlyStops(_ said: String) -> Bool {
        objects(said) && hit(rx("^((\(before)|\(halt)|it|that|this|now|do|doing|forget|right|there|here|not|yet|thanks|thank you|a|second|sec|minute|moment) ?)+$"), plain(said))
    }
    /// Sends, deletes, starts or saves something. While you are talking, a step like that waits until your words are read.
    static func commits(_ c: Command, _ i: Item?, _ s: Screen, said: String) -> Bool {
        if case .type = c { return false }
        if case .press(let k) = c, canonical(k) == "enter", enterIsSafe(s) { return false }
        return changes(c, i?.name ?? "") && !isHarmless(c, i, s, said: said)
    }

    /// "Open the log", "show me your diary".
    static func isLog(_ said: String) -> Bool { hit(rx("^(open|show|show me|let me (see|read)|read|see|go to) (the|your|my|today s|this) (log|logs|log ?book|diary)$"), bare(said)) }

    /// Seconds since the last sound of a voice and since the last new word: are there words still on their way?
    static func stillTalking(sound: Double, word: Double) -> Bool { sound < 0.3 || (word - sound > 0.6 && sound < 1.4) }

    /// How long a silence means you have finished: room to breathe, more in a long request,
    /// most after a word like "to" or "the". A plain yes, no or stop needs no waiting.
    /// *decided*: Claude has an answer to exactly these words, which half a sentence seldom gets. Then less silence will do, but
    /// not much less: in 56 real requests there were 168 pauses in the middle, 62 times for more than a second, and in 20 of
    /// those Claude had an answer. One second for everything would have talked over them in every third request; it is only
    /// enough for a clear order or question.
    /// *acts*: a step that changes something. That can't be taken back like a sentence, so it waits as long as before.
    static func pause(after said: String, question: String? = nil, plan: String? = nil, decided: Bool, acts: Bool = false) -> Double {
        let full = pause(after: said, question: question, plan: plan)
        return !decided || full < 1 ? full : full < 2 ? min(full, acts ? 1.3 : 1.0) : full < 2.8 ? acts ? 2.0 : 1.7 : 1.8
    }
    /// Nothing but a yes. Not "OK", "yeah" or "go" alone: of 28 of those in two days 22 were only the beginning of a sentence, of about
    /// 35 "yes" six.
    static func isPlainYes(_ said: String) -> Bool {
        hit(rx("^((yes|yep|yup|sure|correct|exactly|absolutely)( (yes|sure|please|thanks|thank you|do it|do that|go ahead|that (s|is) (right|fine|correct|good|great|perfect)|\(me)))*|((ok|okay|yeah) )?(do it|do that|go ahead|please do|sounds (good|great)|that (s|is) (right|fine|correct|good|great|perfect))( (please|thanks|thank you|\(me)))*)$"), plain(said))
    }
    /// *plan*: "Want me to…?" is open. A yes to that used to wait for 1.5 seconds. If you go on after all
    /// ("yes… but make it blue"), nothing has happened yet, and it takes all of it together.
    static func pause(after said: String, question: String? = nil, plan: String? = nil) -> Double {
        if isStop(said) || isGoodbye(said) { return 0.5 }
        if let question, isNo(said) || approves(said, question) { return 0.5 }
        if let plan, isPlainYes(said), isGo(said, plan: plan) { return 0.5 }
        if hit(rx("^(go (back|forward)|play)$"), bare(said)) { return 0.9 }  // "go back… to the main session", "play… that song"
        if isQuick(said) { return 0.5 }
        if hit(rx("^((ok|okay|so|and|but|\(me)) )*(what|who|where|when|how|which|why)\\b.* (say|like|this|that|are|about|for|on|doing|do|mean)$"), plain(said)) { return 1.4 }  // "what does it say" is whole
        if hit(rx("\\b(to|the|a|an|and|or|but|so|of|in|on|at|for|from|with|my|your|his|her|their|this|that|is|are|can|could|would|you|i|if|because|then|say|says|saying|open|go|find|tell|type|write|uh|um|like|about)$"), plain(said)) { return 2.8 }
        // Said like a story, or it starts with "before you…" and the main thing is still to come.
        if hit(rx("^((ok|okay|so|and|well|all ?right|alright|yeah|now) )*(before|when|while|after|since|if|once|because|unless)\\b"), plain(said)), said.split(separator: " ").count < 9 { return 2.8 }
        if hit(rx("\\b(want|wanna|need|gonna|going|have|has|had|get|create|build|make|use|using|be|was|were|do|did|should|will|basically|just|also|really|very|more|some|any|few|last|first|next|new|different|same|other|which|what|where|when|how|who|into|by|as|than|not|i m|it s|we|they|he|she)$"), plain(said)), !isQuestion(said) || said.split(separator: " ").count > 4 { return 2.8 }
        let n = said.split(separator: " ").count
        // An order or a question is clear when it ends. Anything else may be thinking out loud.
        let clear = hit(rx("^((ok|okay|so|now|\(me)|please|just|and|then|yes|yeah|no|hey|can you|could you|would you|will you) )*(open|close|go|click|press|type|write|send|scroll|play|pause|stop|show|tell|find|search|look|read|check|ask|delete|move|copy|paste|save|turn|switch|start|add|remove|book|call|start|put|set|make|create|rename|undo|answer|reply|what|how|why|when|where|who|which|is|are|did|do|does|can|could|have|has|will)\\b"), plain(said))
        if n > 12 { return 2.4 }
        if !clear, n > 2 { return 2.2 }
        return appToOpen(said).map { !hit(rx("\\b(tab|session|page|chat|folder|file|window|video)\\b"), $0) } == true && n <= 5 ? 0.9 : 1.4
    }
    /// The last word needs another one behind it. Not every word that *pause* waits for: "turn it on" and "I think so" are whole.
    static func breaksOff(_ said: String) -> Bool {
        let s = plain(said)
        return hit(rx("\\b(and|or|but|because|the|a|an|my|your|their|our|if|(?<!\\b(think|hope|say|said|says|do|did|guess|believe|even|or|not|why|how|just|is|like|much|more) )so)$"), s)
            || !said.hasSuffix("?") && !isQuestion(said) && hit(rx("\\b(of|to|with|from|into)$"), s)
    }
    /// Complete as it is, so no waiting for more: "send it", "close this", "scroll down".
    static func isQuick(_ s: String) -> Bool {
        isSendNow(s) || instant(s) != nil || hit(rx("^(ok |okay |\(me) |please |now |just |and |yes |yeah )*(close (it|this|that|the tab|the window)|(scroll|page) (up|down)|go back|undo( that| it)?|(pause|play)( it| the video| that)?|copy (it|that|this)|paste (it|that)|save (it|this|that))( please| now| \(me))*$"), plain(s))
    }
    static func isSendNow(_ s: String) -> Bool {
        hit(rx("^(ok |okay |\(me) |please |now |just |and |yes |yeah |i said |go ahead and |can you )*(send|submit|post)( it| that| this| the message| that message| it off| it out)?( please| now| \(me)| ok| okay| already)*$|^(press|hit) (enter|send)$"), plain(s))
    }
    /// How soon a pause is worth thinking about: later in a long story or after a word like "to", where it is mostly just breath.
    /// Throwing a started answer away takes no time and hardly any of the plan (measured: 4 % of it).
    static func thinkAfter(_ said: String) -> Double { pause(after: said) >= 2.8 ? 0.5 : said.split(separator: " ").count > 12 ? 0.3 : 0.25 }

    /// May this start while you are perhaps still talking? Only what changes nothing: going somewhere, scrolling, looking.
    /// Everything else waits until you have finished, and whatever needs a question is asked then.
    static func isHarmless(_ c: Command, _ i: Item?, _ s: Screen, said: String) -> Bool {
        switch c {
        case .look, .wait, .waitFor, .open: return true  // an address is judged by itself
        case .press(let k): return ["pageup", "pagedown", "home", "end"].contains(canonical(k)) && !inSecret(s)
        case .click(_, let double, let right):
            guard !double, !right, let i, ["Link", "Row", "Tab"].contains(i.kind), click(i, right: false, s, said: said) == .go else { return false }
            // Going to a chat is harmless, whatever it is called: "Build the shed".
            if s.bundle == claudeApp, list(s.items).contains(where: { $0.name == i.name && $0.frame == i.frame }) { return true }
            return !changes(c, i.name) && !hit(connects, i.name) && !hit(spends, i.name)
        default: return false
        }
    }

    /// Cut at a word, for a question you hear.
    static func cut(_ s: String, _ most: Int) -> String {
        guard s.count > most else { return s }
        return s.prefix(most).split(separator: " ").dropLast().joined(separator: " ")
    }

    /// "OK", "uh-huh", "yeah, right": you are still listening. It doesn't break off an answer.
    static func isNod(_ s: String) -> Bool {
        !s.contains(where: \.isNumber) && hit(rx("^((ok|okay|yes|yeah|yep|yup|uh huh|uh|um|oh|ah|aha|m+|mhm|h+m+|huh|right|sure|good|great|nice|cool|perfect|fine|wow|exactly|true|correct|excellent|awesome|interesting|all ?right|got (it|you)|i (see|got it|got you)|makes sense|thanks|thank you)( |$)){1,4}$"), plain(s))
    }
    /// One or two words that ask for nothing by themselves.
    static func isScrap(_ s: String) -> Bool { s.split(separator: " ").count < 3 && instant(s) == nil && ![isStop, isNo, isNamed, isMute, isGoodbye, isListen, isSendNow].contains { $0(s) } }

    /// What you said, without what Chama itself was saying at that moment. Empty: only itself.
    static func withoutEcho(_ heard: String, _ spoken: String) -> String {
        let h = plain(heard).split(separator: " "), s = plain(spoken).split(separator: " ")
        guard !s.isEmpty, !h.isEmpty else { return heard }
        var n = min(h.count, s.count)
        while n > 0, !(0...(s.count - n)).contains(where: { s[$0..<($0 + n)].elementsEqual(h.prefix(n)) }) { n -= 1 }
        guard n < h.count else { return "" }
        guard n >= 2 else { return heard }
        var rest = heard.split(separator: " ")[...]  // as it was written: "it's" counts as two
        while n > 0, let w = rest.popFirst() { n -= plain(String(w)).split(separator: " ").count }
        return rest.joined(separator: " ")
    }
    /// The same words, whatever the capitals and commas.
    static func same(_ a: String, _ b: String) -> Bool {
        func said(_ s: String) -> [Substring] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map { $0 == "ok" ? "okay" : $0 } }  // "12 and 3" is not yet "12 and 30"
        return said(a) == said(b)
    }

    /// "Listen first": it collects everything you say until "go".
    static func isListen(_ s: String) -> Bool {
        hit(rx("^(ok |okay |\(me) |now |just |please )*(listen first|listen up|let me finish|hear me out|let me explain|listen to (the|this|my) (whole |entire |full )?(task|thing|request)( first)?|(just )?listen( to me)?( first)?)( \(me)| please| ok| okay)*$"), plain(s))
    }
    /// The words before "go", or nil while you are still explaining.
    static func untilGo(_ s: String) -> String? {
        let r = rx("(^|[,.;!?]\\s*|\\b(ok|okay|now|alright|all right|that[’']?s it|that is it|so)[\\s,.]+)(go|go ahead|go for it|do it|you can start)( now| \(me))?[.!]*$")
        guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let x = Range(m.range, in: s) else { return nil }
        return String(s[..<x.lowerBound])
    }

    /// While Chama works, these are the only words it listens for.
    static func isStop(_ s: String) -> Bool { hit(rx("^(\(me) )?(stop|cancel|wait|no stop|stop it|never ?mind|hold on)( \(me)| it| that| please)?$"), plain(s)) }
    /// Only silence: a task goes on, and nothing is stopped or answered.
    static func isHush(_ s: String) -> Bool { hit(rx("^(\(me) )?((be|stay|keep) (quiet|silent)|quiet|shut up|shush|hush|stop talking)( \(me)| please| now)*$"), plain(s)) }
    static func isGoodbye(_ s: String) -> Bool {
        hit(rx("^(\(me) )?(stop listening|go to sleep|goodbye|bye|that s all|that is all|we re done|turn off)( \(me)| now| please| thanks| for now)*$"), plain(s))
    }
    static func isNo(_ s: String) -> Bool {
        hit(rx("^(no|nope|nah|cancel|stop|don t|never mind|nevermind)\\b"), plain(s))
    }

    // -- hide secrets before anything goes to Claude ------------------------------------

    private static let privateKey = rx("-----BEGIN [A-Z ]{0,40}PRIVATE KEY[\\s\\S]*")
    private static let secrets = ["\\b(?:sk|rk|pk)-[A-Za-z0-9_-]{16,}", "\\b(?:(?:sk|rk|pk|hf|gsk|re|whsec|shpat|npm|sbp|pat|ntn|figd|lin_api|dop_v1)_|glpat-)(?:(?=[\\w-]{0,40}\\d)(?=[\\w-]{0,40}(?-i:[A-Z]))[A-Za-z0-9_-]{16,}|[0-9a-f]{32,}\\b)",  // not "re_render_2026_12_25"
        "\\b(?:hooks\\.slack\\.com/services|discord(?:app)?\\.com/api/webhooks)/\\S+", "\\b(?:ghp|gho|ghu|ghs|github_pat)_[A-Za-z0-9_]{20,}", "\\bA[KS]IA[0-9A-Z]{16}\\b", "\\bAIza[0-9A-Za-z_-]{35}", "\\bxox[abpr]-[A-Za-z0-9-]{10,}", "(?<![A-Za-z0-9_-])eyJ[A-Za-z0-9_-]{10,}+\\.[A-Za-z0-9_-]{10,}+\\.[A-Za-z0-9_-]{10,}"].map(rx)
    private static let labelled = rx("(?<![A-Za-z])(password|passcode|passwd|pwd|pin|cvv|cvc|secret|api[ _-]?key|access[ _-]?token)([\"']?\\s{0,5}(?:is|:|=)\\s{0,5}[\"']?)(\\S+)")
    /// "postgres://me:PASSWORD@…", "Bearer 4f…"
    private static let inAddress = rx("(\\b[a-z][a-z0-9+.-]{0,20}://[^\\s/:@\"']{0,100}:)[^\\s/@\"']{1,300}@"), bearer = rx("\\b(bearer|basic) +(?=[^\\s\\d]{0,60}\\d)[A-Za-z0-9+/=._~-]{16,}")
    /// In files names are written in every way: dbPassword, "client_secret", --api-key. Numbers and the words of programs are no keys.
    private static let kept = "(?!(?:[\\d.,]{1,9}|true|false|null|nil|none|undefined|string|number|boolean|await|process\\.env\\S*|os\\.environ\\S*)(?![\\w-]))"
    private static let inFile = rx("((?:pass(?:word|wd|phrase|code)?|pwd|secret|token|cookie|webhook|credentials?|authorization|dsn|(?:api|private|access|signing|encryption|master|auth|license|account|secret)[ _-]?key)[\\w.-]{0,20}[\"'\\]]{0,2}\\s{0,3}(?:=>|:=|=|:)\\s{0,3})\(kept)(?:\"[^\"\\n]*\"|'[^'\\n]*'|[^\\s,;]+)")
    private static let flag = rx("((?<![\\w-])--?[\\w-]{0,30}?(?:pass|pwd|secret|token|key|credential)[\\w-]{0,20}(?: {1,3}|=))\(kept)[^\\s-]\\S*")
    private static let setting = rx("(?-i)\\b([A-Z][A-Z0-9_]*(?:KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIALS)[A-Z0-9_]*=)\\S+")
    private static let otp = rx("\\b(otp|one[- ]time|verification|security|login|sign[- ]?in|confirmation)\\b([^.\\n\\d]{0,40}?)\\b(\\d{4,8})\\b")
    private static let card = rx("\\b(?:\\d[ -]?){12,18}\\d\\b"), cardInFile = rx("\\b[2-6]\\d{3}([ -]?)\\d{4}\\1\\d{4}\\1\\d{1,7}\\b|\\b3\\d{3}([ -]?)\\d{6}\\2\\d{4,5}\\b")  // columns of numbers aren't cards

    static func withoutPrivateKeys(_ t: String) -> String { privateKey.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "[hidden]") }
    /// Text from outside for Claude: on one line and between quotes, so that nothing in it can look like the next line, or like your words.
    static func quoted(_ t: String) -> String {
        let e = JSONEncoder()
        e.outputFormatting = .withoutEscapingSlashes
        return (try? e.encode(t)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }
    /// *file*: out of a file or a list of programs, not off the screen.
    static func redact(_ text: String, file: Bool = false) -> String {
        var t = withoutPrivateKeys(text)
        func swap(_ r: NSRegularExpression, _ with: String) {
            t = r.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: with)
        }
        secrets.forEach { swap($0, "[hidden]") }
        swap(inAddress, "$1[hidden]@")
        swap(bearer, "$1 [hidden]")
        if file { swap(inFile, "$1[hidden]"); swap(flag, "$1[hidden]") }
        swap(labelled, "$1$2[hidden]")
        swap(setting, "$1[hidden]")
        swap(otp, "$1$2[hidden]")
        for m in (file ? cardInFile : card).matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
            guard let r = Range(m.range, in: t) else { continue }
            let digits = t[r].compactMap(\.wholeNumberValue)
            let sum = digits.reversed().enumerated().reduce(0) { a, d in
                a + (d.offset % 2 == 0 ? d.element : d.element > 4 ? d.element * 2 - 9 : d.element * 2)
            }
            if digits.count >= 13, sum % 10 == 0 { t.replaceSubrange(r, with: "[hidden]") }
        }
        return t
    }

    // -- Claude's reply, one command per line ---------------------------------------------

    static func parse(_ line: String) -> Command? {
        let l = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r\n`"))
        let verb = l.prefix { $0.isLetter }.lowercased()
        let rest = l.dropFirst(verb.count).trimmingCharacters(in: .whitespaces)
        var text = rest, tail = ""
        if rest.hasPrefix("\"") {
            // It forgets to mark quotes inside a text: done "Say a guest adds "Crème brûlée" to the list." All of it counts, up to the last one.
            let whole = rest.count > 1 && rest.hasSuffix("\"") && !rest.hasSuffix("\\\"")
            guard let end = whole ? rest.index(before: rest.endIndex) : closingQuote(rest) else { return nil }
            let quoted = String(rest[...end])
            let d = Data(quoted.replacingOccurrences(of: "\n", with: "\\n").utf8)
            text = (verb == "check" ? nil : try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed) as? String) ?? unquoted(quoted)
            tail = rest[rest.index(after: end)...].lowercased()
        }
        if verb == "ignore", rest.isEmpty { return .ignore }
        if verb == "look", rest.isEmpty { return .look }
        if verb == "order", rest.isEmpty { return .order }
        if verb == "drop", rest.isEmpty { return .drop }
        if verb == "tap" {
            let w = rest.split(separator: " ", maxSplits: 2).map(String.init)
            guard w.count >= 2, let x = Int(w[0]), let y = Int(w[1]) else { return nil }
            return .tap(x, y, w.count > 2 ? w[2].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) : "")
        }
        guard !text.isEmpty else { return verb == "done" ? .done("") : nil }  // done, without a word
        switch verb {
        case "voice": return Voices.all[text.lowercased()] == nil ? nil : .voice(text.lowercased())
        case "speed": return Double(text).map { .speed($0) }
        case "hear": return ["learn", "me", "everyone"].contains(text.lowercased()) ? .hear(text.lowercased()) : nil
        case "model": return Model.all[text.lowercased()] == nil ? nil : .model(text.lowercased())
        case "open": return .open(text)
        case "click": return rest.hasPrefix("\"") ? .click(text, double: tail.contains("double"), right: tail.contains("right")) : nil
        case "type": return rest.hasPrefix("\"") ? .type(text) : nil
        case "press": return .press(text.lowercased().replacingOccurrences(of: " ", with: ""))
        case "scroll": return .press(text.lowercased().contains("up") ? "pageup" : "pagedown")
        case "wait":  // wait 5000, wait 5000 "Saved", wait 5000 not "Stop"
            let most = min(max(Int(rest.prefix { $0.isNumber }) ?? 500, 0), 10000), more = rest.drop { $0.isNumber }.trimmingCharacters(in: .whitespaces)
            let words = more.split(separator: "\"", omittingEmptySubsequences: false).dropFirst().first.map(String.init) ?? ""
            return words.isEmpty ? .wait(most) : .waitFor(most, words, gone: more.hasPrefix("not"))
        case "note": return .note(text)
        case "reason": return .reason(text)
        case "plan": return .plan(text)
        case "name": return .name(text)
        case "sounds": return .sounds(text)
        case "risky": return .risky(text)
        case "safe": return .safe(text)
        case "recall": return .recall(text)
        case "check": return .check(text)
        case "remember": return .remember(text)
        case "forget": return .forget(text)
        case "say": return .say(text)
        case "done": return .done(text)
        default: return nil
        }
    }

    /// For text that is no proper JSON, like "grep '\.app$'": a \ that means nothing there stays.
    private static func unquoted(_ q: String) -> String {
        var out = "", escaped = false
        for c in q.dropFirst().dropLast() {
            if escaped { out += c == "n" ? "\n" : c == "t" ? "\t" : c == "\"" || c == "\\" ? String(c) : "\\\(c)"; escaped = false }
            else if c == "\\" { escaped = true } else { out.append(c) }
        }
        return out
    }
    private static func closingQuote(_ s: String) -> String.Index? {
        var escaped = false
        for i in s.indices.dropFirst() {
            if escaped { escaped = false } else if s[i] == "\\" { escaped = true } else if s[i] == "\"" { return i }
        }
        return nil
    }

    /// A type command may run over several lines: is its text still open?
    /// The first sentence of an answer Claude is still writing: done "It's open. The sec
    static func firstSentence(_ line: String) -> String? {
        let l = line.drop { $0 == " " }
        guard l.hasPrefix("done \""), !l.contains("\\") else { return nil }
        let all = Voices.sentences(String(l.dropFirst(6)))
        return all.count > 1 && all[0].count { $0 == "[" } == all[0].count { $0 == "]" } ? all[0] : nil
    }
    static func isUnfinished(_ line: String) -> Bool {
        let l = line.trimmingCharacters(in: .whitespaces)
        guard ["type", "check"].contains(where: l.lowercased().hasPrefix), let q = l.firstIndex(of: "\"") else { return false }
        return closingQuote(String(l[q...])) == nil
    }
}

/// What you are saying, put together from pieces. After a pause the speech recogniser drops
/// what it had and starts a new line; everything before that is kept here.
struct Pieces {
    private var kept: String, piece = "", last = Date.distantPast
    init(_ kept: String = "") { self.kept = kept }
    private(set) var joins = 0
    private var again = false
    var text: String {
        let k = kept.split(separator: " "), p = piece.split(separator: " ")
        let twice = again ? (0...min(8, k.count, p.count)).last { n in zip(k.suffix(n), p.prefix(n)).allSatisfy { Self.words(String($0)) == Self.words(String($1)) } } ?? 0 : 0
        return (k.dropLast(twice) + p).joined(separator: " ")
    }
    /// The recogniser gave up in the middle and begins afresh. What comes now is no better version of what it had, but its first words may
    /// be your last ones once more.
    mutating func anew() { if !text.isEmpty { (kept, piece, again, joins) = (text, "", true, joins + 1) } }

    private static func words(_ s: String) -> [String] {
        s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
    /// How many words two lines share in the same order.
    private static func shared(_ a: [String], _ b: [String]) -> Int {
        var row = [Int](repeating: 0, count: b.count + 1)
        for x in a { var diagonal = 0; for j in 1...max(b.count, 1) where j <= b.count { let up = row[j]; row[j] = x == b[j - 1] ? diagonal + 1 : max(up, row[j - 1]); diagonal = up } }
        return row[b.count]
    }
    /// A new line, or the same one heard better? A correction keeps most words and hardly shrinks.
    static func startsOver(_ old: String, _ new: String, gap: TimeInterval) -> Bool {
        let o = words(old), n = words(new)
        guard !o.isEmpty, !n.isEmpty else { return false }
        let same = shared(o, n)
        if n.count >= o.count { return same * 3 < o.count && (gap > 0.7 || o.count > 3) }
        if o.count <= 3 { return same == 0 && gap > 0.7 }
        return o.count - n.count > 3 || same * 2 < n.count
    }

    /// What you had said by then. The recogniser may have heard it better since, but not without a stranger's words in it.
    static func said(_ past: [(text: String, at: Date)], by then: Date) -> String { past.last { $0.at <= then }?.text ?? "" }

    /// The whole request so far.
    mutating func hear(_ new: String, at now: Date = Date()) -> String {
        if Self.startsOver(piece, new, gap: now.timeIntervalSince(last)) {
            let all = Self.words(text), n = Self.words(new)
            if n.count >= all.count, Self.shared(all, n) * 5 >= all.count * 4 { kept = "" } else { (kept, again, joins) = (text, false, joins + 1) }  // or it heard it all again
        } else if !kept.isEmpty {
            let k = Self.words(kept), n = Self.words(new)
            if n.count >= k.count, k.count > 2, Self.shared(k, n) * 5 >= k.count * 4 { kept = "" }
        }
        (piece, last) = (new, now)
        return text
    }
}
