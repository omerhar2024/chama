// Reading and working the window in front, through the Mac's Accessibility system.
// Ported from Open Ultron's mac_desktop.py (Apache License 2.0, see NOTICE).
import AppKit
import AudioToolbox
import ScreenCaptureKit

enum Desktop {
    static var stopped: () -> Bool = { false }
    static var nudged: () -> Bool = { false }  // you said something while it works: no point in waiting on

    private static let kinds = [
        "AXButton": "Button", "AXMenuButton": "Button", "AXDisclosureTriangle": "Button", "AXPopUpButton": "Button",
        "AXLink": "Link", "AXMenuItem": "Menu item", "AXMenuBarItem": "Menu", "AXCheckBox": "Checkbox",
        "AXRadioButton": "Option", "AXTextField": "Text box", "AXTextArea": "Text box", "AXComboBox": "Text box",
        "AXRow": "Row", "AXHeading": "Heading",
    ]
    // The window's own buttons have no title, so "Close" would not ask first.
    private static let windowButtons = ["AXCloseButton": "Close", "AXMinimizeButton": "Minimize", "AXZoomButton": "Zoom", "AXFullScreenButton": "Full screen"]
    private static var ready = Set<pid_t>(), pushed = Set<pid_t>()
    /// Why the last window showed no controls, for the diary.
    private(set) static var trouble = ""

    // -- reading ------------------------------------------------------------------------

    private static func get(_ el: AXUIElement, _ attr: String) -> AnyObject? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
    }
    private static func element(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
        guard let v = get(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    /// Can its content be changed by typing? A day or month field is no text box, but it can.
    private static func editable(_ el: AXUIElement) -> Bool {
        var yes: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(el, "AXValue" as CFString, &yes) == .success && yes.boolValue
    }
    private static func text(_ v: Any?) -> String {
        guard let s = v as? String else { return "" }
        let marks = Set("\u{200e}\u{200f}\u{2066}\u{2067}\u{2068}\u{2069}\u{fffc}".unicodeScalars)
        return String(String.UnicodeScalarView(s.unicodeScalars.filter { !marks.contains($0) })).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct Node { var role = "", sub = "", name = "", value = "", frame = CGRect.zero, kids: [AXUIElement] = [] }
    private static let attrs = ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXPosition", "AXSize", "AXChildren", "AXPlaceholderValue", "AXHelp", "AXValue"] as CFArray

    /// Everything about one control in a single call: each call is a trip to the other app.
    private static func read(_ el: AXUIElement) -> Node {
        var out: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(el, attrs, AXCopyMultipleAttributeOptions(), &out) == .success,
              let v = out as? [AnyObject], v.count == 10 else { return Node() }
        var n = Node(role: text(v[0]), sub: text(v[1]))
        n.name = windowButtons[n.sub] ?? [v[2], v[3], v[7], v[8]].map { text($0) }.first { !$0.isEmpty } ?? ""
        var p = CGPoint.zero, s = CGSize.zero
        if CFGetTypeID(v[4]) == AXValueGetTypeID(), AXValueGetValue(v[4] as! AXValue, .cgPoint, &p),
           CFGetTypeID(v[5]) == AXValueGetTypeID(), AXValueGetValue(v[5] as! AXValue, .cgSize, &s) {
            n.frame = CGRect(origin: p, size: s)
        }
        n.kids = v[6] as? [AXUIElement] ?? []
        if n.sub != "AXSecureTextField" { n.value = text(v[9]) }
        return n
    }

    /// A list row has no name of its own: use the first text inside it (a file's name).
    private static func rowName(_ kids: [AXUIElement], _ depth: Int = 3) -> String {
        for kid in kids.prefix(8) {
            let n = read(kid)
            if let t = [n.name, n.value].first(where: { !$0.isEmpty }) { return String(t.prefix(80)) }
            if depth > 0 { let t = rowName(n.kids, depth - 1); if !t.isEmpty { return t } }
        }
        return ""
    }

    static func front() -> Screen? {
        guard let a = NSWorkspace.shared.frontmostApplication, a.processIdentifier != getpid() else { return nil }
        return Screen(app: a.localizedName ?? "", bundle: a.bundleIdentifier ?? "", pid: a.processIdentifier, title: "")
    }

    /// The window in front with its controls, page first. Nothing is read in a blocked app.
    static func look() -> Screen? {
        trouble = ""
        guard let s = front(), !Rules.blocked(s) else { return front() }
        let first = read(s)
        guard first.items.isEmpty, pushed.insert(s.pid).inserted, !stopped() else { return first }
        // Nothing at all: ask the app once more, the way VoiceOver does.
        let app = AXUIElementCreateApplication(s.pid)
        let a = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue).rawValue
        let b = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue).rawValue
        Thread.sleep(forTimeInterval: 0.8)
        let second = read(s)
        trouble += ", asked again (\(a), \(b)): \(second.items.count) controls"
        return second
    }

    private static func read(_ front: Screen) -> Screen {
        var s = front
        let app = AXUIElementCreateApplication(s.pid)
        AXUIElementSetMessagingTimeout(app, 2)
        if ready.insert(s.pid).inserted {  // browsers and Electron apps build their tree on request
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            if Rules.isBrowser(s) {
                AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
                Thread.sleep(forTimeInterval: 0.7)
            }
        }
        if let f = element(app, "AXFocusedUIElement") {
            let n = read(f)
            (s.focusRole, s.focusName, s.focusValue, s.focusPassword) = (n.role, n.name, n.value, n.sub == "AXSecureTextField")
            s.focusEditable = editable(f)
        }
        let win = element(app, "AXFocusedWindow") ?? element(app, "AXMainWindow") ?? (get(app, "AXWindows") as? [AXUIElement])?.first
        if win == nil {
            var v: CFTypeRef?
            trouble = "no window: error \(AXUIElementCopyAttributeValue(app, "AXFocusedWindow" as CFString, &v).rawValue), role error \(AXUIElementCopyAttributeValue(app, "AXRole" as CFString, &v).rawValue)"
        }
        var box = CGRect.infinite
        if let win { let n = read(win); s.title = n.name; if !n.frame.isEmpty { box = n.frame } }

        var page: [Item] = [], rest: [Item] = [], seen = 0, letters = 0, lastText = ("", CGRect.zero)
        // (control, inside a web page, inside a menu); the menu bar is read last
        var stack: [(AXUIElement, Bool, Bool)] = []
        if let menu = element(app, "AXMenuBar") { stack.append((menu, false, true)) }
        if let win { stack.append((win, false, false)) }
        // ponytail: 3000 controls at most, so a huge page still answers in a few seconds
        while let (el, wasPage, wasMenu) = stack.popLast(), page.count + rest.count < 400, seen < 3000, !stopped() {
            seen += 1
            let n = read(el)
            let inPage = wasPage || n.role == "AXWebArea"
            if n.role == "AXWebArea", s.url.isEmpty, let u = get(el, "AXURL") as? URL { s.url = u.absoluteString }
            let visible = !n.frame.isEmpty && (wasMenu || box.contains(CGPoint(x: n.frame.midX, y: n.frame.midY)))
            let kind = n.sub == "AXTabButton" ? "Tab" : kinds[n.role] ?? ""
            if n.role == "AXStaticText", !n.value.isEmpty { lastText = (String(n.value.prefix(60)), n.frame) }
            var name = kind == "Row" && n.name.isEmpty && visible ? rowName(n.kids) : n.name
            // A switch or menu in Settings often has no name: use the text on the same line before it.
            if name.isEmpty, !kind.isEmpty, kind != "Heading", abs(lastText.1.midY - n.frame.midY) < 14 { name = lastText.0 }
            let secure = n.sub == "AXSecureTextField"
            if visible, secure || (!kind.isEmpty && !name.isEmpty) {
                let i = Item(name: name, kind: kind.isEmpty ? "Text box" : kind, value: kind == "Text box" ? n.value : "", inPage: inPage, password: secure, frame: n.frame, ref: el)
                if inPage { page.append(i) } else { rest.append(i) }
            } else if n.role == "AXStaticText", visible, s.texts.count < 60, letters < 6000, !n.value.isEmpty, n.value.count <= 500, !s.texts.contains(n.value) {
                letters += n.value.count
                s.texts.append(n.value)
            }
            // Scrolled out of the window: so is everything in it. Long pages read many times faster.
            if inPage, !wasMenu, !n.frame.isEmpty, !n.frame.intersects(box) { continue }
            // A closed menu still lists everything in it: only look inside an open one.
            if n.role == "AXMenuBarItem", (get(el, "AXSelected") as? Bool) != true { continue }
            stack += n.kids.reversed().map { ($0, inPage, wasMenu || n.role == "AXMenu") }
        }
        s.items = page + rest
        return s
    }

    /// Same app, same controls, but where the keys go now: enough between two quick steps.
    static func refocus(_ s: Screen) -> Screen? {
        guard var now = front(), now.pid == s.pid else { return nil }
        (now.title, now.items, now.texts, now.url) = (s.title, s.items, s.texts, s.url)
        if let f = element(AXUIElementCreateApplication(s.pid), "AXFocusedUIElement") {
            let n = read(f)
            (now.focusRole, now.focusName, now.focusValue, now.focusPassword) = (n.role, n.name, n.value, n.sub == "AXSecureTextField")
            now.focusEditable = editable(f)
        }
        return now
    }

    /// Is the control still what it was when the window was read?
    static func stillThere(_ i: Item) -> Bool {
        guard let el = i.ref else { return false }
        let n = read(el)
        return !n.role.isEmpty && (n.name.isEmpty || n.name == i.name)
    }

    static func find(_ name: String, in s: Screen) -> Item? {
        Rules.find(name, in: s.items)
    }

    // -- opening ------------------------------------------------------------------------

    private static let nicknames = ["claude code": "claude", "claude called": "claude", "chrome": "google chrome", "edge": "microsoft edge", "brave": "brave browser", "settings": "system settings", "vs code": "visual studio code", "word": "microsoft word", "excel": "microsoft excel"]

    /// *whole*: your words must be its first words, "grok" for "Helper Bot". "Go back to the…" once opened an app that starts with "The".
    static func app(named name: String, whole: Bool = false) -> URL? {
        let said = name.lowercased().trimmingCharacters(in: .whitespaces)
        if Rules.isNamed(said) { return nil }  // that's this app: it has no window to go to
        if ["internet", "browser", "web browser"].contains(said) { return NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) }
        let want = nicknames[said] ?? said
        let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications", "/System/Library/CoreServices"]
        let all = dirs.flatMap { d in
            ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).filter { $0.hasSuffix(".app") }.map { URL(fileURLWithPath: d + "/" + $0) }
        }
        func label(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent.lowercased() }
        // Helpers without a window can't come to the front: "Go back to Claude Code" once tried its URL handler.
        func shows(_ u: URL) -> Bool { !["1", "true", "yes"].contains("\(Bundle(url: u)?.object(forInfoDictionaryKey: "LSBackgroundOnly") ?? 0)".lowercased()) }
        return all.first { label($0) == want }
            ?? all.filter { label($0).hasPrefix(want + (whole ? " " : "")) && want.count > 2 && want != "the" && shows($0) }.min { label($0).count < label($1).count }
    }

    /// "Open Notes", "Go to Notes, what did I write there": the app, and what else you want.
    static func app(for said: String) -> (app: URL, rest: String)? {
        if let u = Rules.appToOpen(said).flatMap({ app(named: $0, whole: true) }) { return (u, "") }
        for p in Rules.places(said) { if let u = app(named: p.name.joined(separator: " ").replacingOccurrences(of: "^(the|my) ", with: "", options: .regularExpression), whole: true) { return (u, p.rest) } }
        return nil
    }

    /// Opens an app and waits until it is in front.
    static func open(app url: URL) -> Bool {
        let c = NSWorkspace.OpenConfiguration()
        c.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: c)
        let id = Bundle(url: url)?.bundleIdentifier
        for _ in 0..<100 where !stopped() {
            Thread.sleep(forTimeInterval: 0.05)
            guard let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == id else { continue }
            for _ in 0..<8 where element(AXUIElementCreateApplication(front.processIdentifier), "AXFocusedWindow") == nil { Thread.sleep(forTimeInterval: 0.05) }
            return true
        }
        return false
    }

    static func open(site url: URL) -> Bool {
        guard NSWorkspace.shared.open(url) else { return false }
        for _ in 0..<30 where !(front().map(Rules.isBrowser) ?? false) { Thread.sleep(forTimeInterval: 0.05) }  // the page itself: settle()
        return true
    }

    /// Waits until the screen has changed from *s* and stands still again, at most *most* seconds.
    static func settle(_ most: Double, still: Double, since s: Screen) {
        func face(_ s: Screen?) -> [String] { s.map { [$0.title, $0.url] + $0.items.flatMap { [$0.name, $0.value] } + $0.texts } ?? [] }
        let end = Date().addingTimeInterval(most), before = face(s)
        var last = before, since = Date()
        while Date() < end, !stopped(), !nudged() {
            Thread.sleep(forTimeInterval: 0.08)
            let now = face(look())
            if now != last { (last, since) = (now, Date()) } else if last != before, Date().timeIntervalSince(since) > still { return }
        }
    }

    /// Watches the window until *words* are on it, or have gone, at most *most* seconds. True: that happened.
    static func watch(_ most: Double, for words: String, gone: Bool) -> Bool {
        let end = Date().addingTimeInterval(most), w = words.lowercased()
        repeat {
            if let s = look(), !Rules.blocked(s), (s.items.contains { $0.name.lowercased().contains(w) || $0.value.lowercased().contains(w) } || (s.texts + [s.title]).contains { $0.lowercased().contains(w) }) != gone { return true }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < end && !stopped() && !nudged()
        return false
    }

    // -- acting: always in the app that was just read --------------------------------------

    private static func stillFront(_ s: Screen) -> Bool {
        !stopped() && NSWorkspace.shared.frontmostApplication?.processIdentifier == s.pid
    }

    static func click(_ i: Item, double: Bool, right: Bool, _ s: Screen) -> Bool {
        guard stillFront(s), let el = i.ref else { return false }
        if !double, !right {
            if i.kind == "Text box", AXUIElementSetAttributeValue(el, "AXFocused" as CFString, kCFBooleanTrue) == .success {
                for _ in 0..<4 {  // some pages say yes and do nothing: then really click it
                    if let f = element(AXUIElementCreateApplication(s.pid), "AXFocusedUIElement"), Rules.textRoles.contains(read(f).role) || editable(f) { return true }
                    Thread.sleep(forTimeInterval: 0.05)
                }
            }
            if i.kind != "Row", i.kind != "Text box", AXUIElementPerformAction(el, "AXPress" as CFString) == .success { return true }
        }
        return mouse(CGPoint(x: i.frame.midX, y: i.frame.midY), double: double, right: right, s)
    }

    private static func top(_ at: CGPoint, _ s: Screen) -> AXUIElement? {
        var top: AXUIElement?, pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(at.x), Float(at.y), &top) == .success,
              let top, AXUIElementGetPid(top, &pid) == .success, pid == s.pid else { return nil }
        return top
    }

    /// Whose window is on top at a point, from the window list. Works for apps that tell
    /// Accessibility nothing. The Dock and menu bar keep invisible windows over the whole screen.
    static func owner(at p: CGPoint) -> pid_t? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list {  // front to back
            guard let pid = w["kCGWindowOwnerPID"] as? pid_t, pid != getpid(), !["Dock", "Window Server"].contains(w["kCGWindowOwnerName"] as? String ?? ""),
                  (w["kCGWindowAlpha"] as? Double ?? 1) > 0, let b = w["kCGWindowBounds"] as? [String: Any], let r = CGRect(dictionaryRepresentation: b as CFDictionary), r.contains(p) else { continue }
            return pid
        }
        return nil
    }

    static func mouse(_ at: CGPoint, double: Bool = false, right: Bool = false, _ s: Screen) -> Bool {
        // Something of another app may lie on top (a permission prompt, say): never click that.
        guard stillFront(s), top(at, s) != nil || owner(at: at) == s.pid else { return false }
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: at, mouseButton: .left)?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.04)
        let (down, up, button): (CGEventType, CGEventType, CGMouseButton) = right ? (.rightMouseDown, .rightMouseUp, .right) : (.leftMouseDown, .leftMouseUp, .left)
        for n in 1...(double ? 2 : 1) {
            for t in [down, up] {
                let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: at, mouseButton: button)
                e?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                e?.post(tap: .cghidEventTap)
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return true
    }

    /// What the Mac itself says is at a point Claude picked from a picture.
    static func item(at p: CGPoint, called what: String, _ s: Screen) -> Item? {
        guard let el = top(p, s) else {  // the app tells nothing: go by what Claude saw
            return owner(at: p) == s.pid ? Item(name: what, kind: "Button", frame: CGRect(origin: p, size: .zero)) : nil
        }
        let n = read(el)
        let kind = kinds[n.role] ?? "Button"
        return Item(name: Rules.tapped(n.role, n.name, called: what), kind: kind, password: n.sub == "AXSecureTextField", frame: CGRect(origin: p, size: .zero), ref: el)
    }

    static func type(_ text: String, enterIsSafe: Bool, _ s: Screen) -> Bool {
        // Text boxes take a handful of letters per key event; anything else gets them one by one.
        let atOnce = Rules.textRoles.contains(s.focusRole) ? 16 : 1
        var part: [UniChar] = []
        func flush() -> Bool {
            guard !part.isEmpty else { return true }
            guard stillFront(s) else { return false }
            if s.hasPassword, refocus(s).map(Rules.inSecret) != false { return false }  // the page moved on to the key box
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                e?.flags = []
                e?.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part)
                e?.post(tap: .cghidEventTap)
            }
            part = []
            Thread.sleep(forTimeInterval: 0.004)  // 0.012 until 0.27: two seconds for a long message
            return true
        }
        for ch in text {
            if ch.isNewline {  // where Enter would send, a line break is Shift+Enter
                guard flush(), press(enterIsSafe ? "enter" : "shift+enter", s) else { return false }
                continue
            }
            let u = Array(String(ch).utf16)
            if part.count + u.count > atOnce, !flush() { return false }
            part += u
        }
        return flush()
    }

    private static let codes: [String: CGKeyCode] = [
        "enter": 36, "tab": 48, "space": 49, "backspace": 51, "esc": 53, "delete": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126, "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    ]
    // Where each letter sits on a US keyboard, for layouts without Latin letters.
    private static let us = Dictionary(uniqueKeysWithValues: zip("asdfhgzxcv", 0...9).map { ($0, CGKeyCode($1)) } + zip("bqweryt123465=97-80]ou[ip", 11...35).map { ($0, CGKeyCode($1)) } + zip("lj'k;\\,/nm.", 37...47).map { ($0, CGKeyCode($1)) })

    /// The key that types *ch* on your own layout: on a French keyboard the US position
    /// of A is Q, and Cmd+Q would quit the app instead of selecting all.
    private static func code(_ ch: Character) -> CGKeyCode? {
        for c in CGKeyCode(0)..<51 where ![10, 36, 48, 49].contains(c) {
            var n = 0, u = [UniChar](repeating: 0, count: 4)
            CGEvent(keyboardEventSource: nil, virtualKey: c, keyDown: true)?.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &n, unicodeString: &u)
            if n > 0, String(utf16CodeUnits: u, count: n) == String(ch) { return c }
        }
        return us[ch]
    }

    static func press(_ combo: String, _ s: Screen) -> Bool {
        let keys = Rules.canonical(combo).split(separator: "+").map(String.init)
        guard let key = keys.last, stillFront(s), let c = codes[key] ?? (key.count == 1 ? code(key.first!) : nil) else { return false }
        let masks: [String: CGEventFlags] = ["ctrl": .maskControl, "cmd": .maskCommand, "shift": .maskShift, "alt": .maskAlternate]
        guard keys.dropLast().allSatisfy({ masks[$0] != nil }) else { return false }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: c, keyDown: down)
            e?.flags = CGEventFlags(keys.dropLast().compactMap { masks[$0] })
            e?.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.02)
        }
        return true
    }

    /// Under your mouse if that is over the window in front, else in the middle of it. Nothing is clicked.
    static func scroll(_ px: Int, _ s: Screen) -> Bool {
        guard stillFront(s), var at = CGEvent(source: nil)?.location else { return false }
        if owner(at: at) != s.pid {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            guard let b = list.first(where: { $0["kCGWindowOwnerPID"] as? pid_t == s.pid && $0["kCGWindowLayer"] as? Int == 0 })?["kCGWindowBounds"] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { return false }
            at = CGPoint(x: r.midX, y: r.midY)
        }
        let mouse = CGEvent(source: nil)?.location
        for _ in 0..<12 {
            let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(-px / 12), wheel2: 0, wheel3: 0)
            e?.location = at
            e?.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.012)
        }
        // An aimed scroll takes the mouse along (measured): put it back where you had it.
        if let mouse, mouse != at { CGWarpMouseCursorPosition(mouse); CGAssociateMouseAndMouseCursorPosition(1) }
        return true
    }

    // -- sound: no window is touched, and macOS asks no permission for it -----------------------

    private static func sound<T>(_ o: AudioObjectID, _ what: AudioObjectPropertySelector, _ zero: T, output: Bool = false) -> T? {
        var a = AudioObjectPropertyAddress(mSelector: what, mScope: output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), v = zero, n = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v) == noErr ? v : nil
    }
    private static func setSound<T>(_ what: AudioObjectPropertySelector, _ v: T) -> Bool {
        guard let o = sound(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) else { return false }
        var a = AudioObjectPropertyAddress(mSelector: what, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain), v = v
        return AudioObjectSetPropertyData(o, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v) == noErr
    }
    static func louder(_ by: Float) -> Bool {
        guard let o = sound(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)),
              let now = sound(o, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0), output: true) else { return false }
        if by > 0 { _ = soundOn(true) }
        return setSound(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(min(1, max(0, now + by))))
    }
    static func soundOn(_ on: Bool) -> Bool { setSound(kAudioDevicePropertyMute, UInt32(on ? 0 : 1)) }

    /// Does another program make sound right now? One that also listens is a call, no music.
    static var playing: Bool {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), n = UInt32(0)
        let all = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(all, &a, 0, nil, &n) == noErr else { return false }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(all, &a, 0, nil, &n, &ids) == noErr else { return false }
        return ids.contains { sound($0, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1 && sound($0, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 1 && sound($0, kAudioProcessPropertyPID, pid_t(0)) != getpid() }
    }
    enum Media: Int { case playOrPause = 16, next = 17 }
    /// The play and next keys of the keyboard: the Mac hands them to whatever played last.
    static func media(_ key: Media) -> Bool {
        for down in [true, false] {
            let e = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00), timestamp: 0, windowNumber: 0, context: nil,
                                       subtype: 8, data1: key.rawValue << 16 | (down ? 0xA : 0xB) << 8, data2: -1)?.cgEvent
            guard let e else { return false }
            e.post(tap: .cghidEventTap)
        }
        return true
    }

    // -- seeing -----------------------------------------------------------------------------

    struct Picture { let jpeg: Data, width: Int, height: Int, frame: CGRect, tiny: [UInt8]
        func point(_ x: Int, _ y: Int) -> CGPoint {
            CGPoint(x: frame.minX + CGFloat(x) * frame.width / CGFloat(width), y: frame.minY + CGFloat(y) * frame.height / CGFloat(height))
        }
    }
    static var maySee: Bool { CGPreflightScreenCaptureAccess() }
    /// The picture as 96 by 60 greys, to see whether a step changed anything.
    static func tiny(_ image: CGImage) -> [UInt8] {
        var g = [UInt8](repeating: 0, count: 96 * 60)
        let c = CGContext(data: &g, width: 96, height: 60, bitsPerComponent: 8, bytesPerRow: 96, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
        c?.interpolationQuality = .medium
        c?.draw(image, in: CGRect(x: 0, y: 0, width: 96, height: 60))
        return g
    }

    /// A picture of only the window in front. Never of a private app or a window with a password box.
    static func picture(_ s: Screen) -> Picture? {
        guard maySee, !Rules.blocked(s), !s.hasPassword else { return nil }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        guard let id = list.first(where: { $0["kCGWindowOwnerPID"] as? pid_t == s.pid && $0["kCGWindowLayer"] as? Int == 0 })?["kCGWindowNumber"] as? CGWindowID else { return nil }
        let done = DispatchSemaphore(value: 0)
        var out: Picture?
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { content, _ in
            guard let w = content?.windows.first(where: { $0.windowID == id }) else { done.signal(); return }
            // At most 1568 pixels a side: under Claude's own limit, so its coordinates match.
            let k = min(2, 1568 / max(w.frame.width, w.frame.height))
            let c = SCStreamConfiguration()
            (c.width, c.height, c.showsCursor) = (Int(w.frame.width * k), Int(w.frame.height * k), false)
            c.ignoreShadowsSingleWindow = true
            SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: c) { image, _ in
                if let image, let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.8]) {
                    out = Picture(jpeg: jpeg, width: image.width, height: image.height, frame: w.frame, tiny: tiny(image))
                }
                done.signal()
            }
        }
        return done.wait(timeout: .now() + 4) == .success ? out : nil
    }
}
