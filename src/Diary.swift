// The track record: everything Chama hears, decides and does, with how long it took and what
// it used. One line each, one file a day, on this Mac only, kept until you delete it.
// Passwords, codes and card numbers are hidden before anything is written.
import Foundation

final class Diary {
    let folder: URL
    private let lock = NSLock()
    private var request = 0

    static let home = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Chama")
    init(_ folder: URL = home) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent("diary"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private static func form(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        (d.locale, d.dateFormat) = (Locale(identifier: "en_US_POSIX"), f)
        return d
    }
    private let day = form("yyyy-MM-dd"), time = form("yyyy-MM-dd'T'HH:mm:ss.SSSZ"), spoken = form("EEEE d MMMM yyyy, HH:mm")
    var now: String { spoken.string(from: Date()) }

    /// Everything until the next one belongs to the same request.
    func newRequest() { lock.lock(); request += 1; lock.unlock() }

    func write(_ kind: String, _ what: [String: Any] = [:]) {
        lock.lock(); defer { lock.unlock() }
        let at = Date()
        var line = what.mapValues { v -> Any in
            if let s = v as? String { return Rules.redact(s) }
            if let d = v as? Double { return (d * 10000).rounded() / 10000 }
            return v
        }
        (line["kind"], line["at"], line["request"]) = (kind, time.string(from: at), request)
        guard var d = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
        d.append(10)
        append(d, to: folder.appendingPathComponent("diary/\(day.string(from: at)).jsonl"))
    }

    private func append(_ d: Data, to file: URL) {
        guard let h = try? FileHandle(forWritingTo: file) else {
            FileManager.default.createFile(atPath: file.path, contents: d, attributes: [.posixPermissions: 0o600])
            return
        }
        _ = try? h.seekToEnd()
        h.write(d)
        try? h.close()
    }

    // -- to read yourself ---------------------------------------------------------------------

    /// The last seven days as a page that reads like a chat, newest at the bottom. Made new every time you open it.
    func page() -> URL? {
        func safe(_ s: Any?) -> String { "\(s ?? "")".replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        var body = ""
        for file in days().prefix(7).reversed() {
            body += "<h2>\(file.deletingPathExtension().lastPathComponent)</h2>\n"
            for l in ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n") {
                guard let e = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any], let kind = e["kind"] as? String, let at = e["at"] as? String else { continue }
                let row: (String, String)? = switch kind {
                case "heard": ("you", safe(e["text"]))
                case "said": ("me", safe(e["text"]))
                case "asked", "asked again": ("me ask", (kind == "asked" ? "" : "Asked again: ") + safe(e["text"]))
                case "answered": ("note", "Your answer counted as: \((e["taken as"] as? String) == "something else" ? "neither yes nor no" : safe(e["taken as"]))")
                case "go": ("note", "You agreed to the plan")
                case "did": ("did", safe(e["what"]) + ((e["ok"] as? Bool) == false ? " <b>didn’t work</b> \(safe(e["why"]))" : ""))
                case "decided" where e["decision"] as? String != "must ask": ("note", "Not done: \(safe(e["what"])) (\(safe(e["decision"])))")
                case "microphone": ("note", (e["off"] as? Bool) == true ? "Microphone off" : "Microphone on")
                case "ignored": ("note", "Not for me, so I did nothing")
                case "stopped": ("note", "You stopped me")
                case "error": ("note", "Problem: \(safe(e["text"]))")
                case "started": ("note", "Started, version \(safe(e["version"]))")
                default: nil
                }
                if let (look, text) = row { body += "<p class='\(look)'><i>\(at.dropFirst(11).prefix(8))</i>\(text)</p>\n" }
            }
        }
        let html = """
        <!doctype html><meta charset="utf-8"><title>Chama’s log</title><style>
        body{margin:0 auto;max-width:860px;padding:24px 20px 80px;background:#070a12;color:#e9edf7;font:16px/1.45 ui-rounded,-apple-system,sans-serif}
        h2{position:sticky;top:0;margin:30px 0 14px;padding:12px 0;background:#070a12;font-size:22px}
        p{width:fit-content;max-width:76%;margin:7px 0;padding:10px 16px;border-radius:20px;white-space:pre-wrap;overflow-wrap:anywhere;background:#182036}
        p i{display:block;font-style:normal;font-size:12px;opacity:.65}
        .you{margin-left:auto;background:#1c4bff}.ask{background:#6b4a00}.did{background:none;border:1px solid #2c3757}.note{background:none;padding:2px 16px;font-size:14px;color:#a9b4cf}.note i{display:inline;margin-right:8px}
        b{color:#ff8a5c}</style><body><h1>Chama’s log</h1>What it heard, said and did in the last seven days, newest at the bottom. It stays on this Mac.
        \(body)<script>scrollTo(0, 1e9)</script>
        """
        let page = folder.appendingPathComponent("Log.html")
        guard (try? Data(html.utf8).write(to: page, options: .atomic)) != nil else { return nil }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: page.path)
        return page
    }

    // -- looking back -----------------------------------------------------------------------

    private func days() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder.appendingPathComponent("diary"), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "jsonl" }.sorted { $0.path > $1.path }
    }

    /// The newest lines about all these words. A date counts as a word: "2026-03-05 claude".
    func recall(_ words: String, limit: Int = 25) -> [String] {
        let want = words.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
        var found: [String] = []
        for file in days() {
            for l in ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").reversed() {
                guard let e = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any], let kind = e["kind"] as? String,
                      ["heard", "did", "said", "asked", "note"].contains(kind), let at = e["at"] as? String else { continue }
                let text = [kind, e["app"], e["text"], e["what"], (e["ok"] as? Bool) == false ? "(failed)" : nil].compactMap { $0 as? String }.joined(separator: " ")
                let line = "\(at.prefix(16)) \(text.prefix(400))"
                if want.allSatisfy(line.lowercased().contains) { found.append(line) }
                if found.count == limit { return found.reversed() }
            }
        }
        return found.reversed()
    }

    /// How the last requests ended, so a restart doesn't wipe Chama's memory.
    func recap() -> [String] {
        var out: [String] = []
        for file in days().prefix(2) {
            for l in ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n").reversed() where l.contains("\"kind\":\"result\"") {
                if let e = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any], let r = e["text"] as? String { out.append(r) }
                if out.count == 25 { return out.reversed() }
            }
        }
        return out.reversed()
    }

    // -- what you told it to remember, and the names you use ----------------------------------

    private func lines(_ name: String) -> [String] {
        ((try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }
    var notes: [String] { lines("notes.txt") }
    var names: [String] { lines("names.txt") }
    /// Only the name, without how it sounds: for the speech recogniser.
    var spokenNames: [String] { names.map { ($0.components(separatedBy: " (").first ?? $0) } }
    func learn(_ name: String) -> Bool {
        let new = Rules.redact(name).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces), bare = new.components(separatedBy: " (")[0].lowercased()
        guard bare.count > 1, new.count < 60, names.count < 200 else { return false }
        if let i = spokenNames.firstIndex(where: { $0.lowercased() == bare }) {  // it knows the name: is there a new way it sounds?
            var all = names
            let sounds = { (n: String) in (n.components(separatedBy: "(sounds like ").dropFirst().first ?? "").split(whereSeparator: { ",)".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) } }
            let old = sounds(all[i]), more = sounds(new).filter { s in !old.contains { $0.lowercased() == s.lowercased() } }
            guard !more.isEmpty, old.count + more.count <= 8 else { return false }
            all[i] = "\(spokenNames[i]) (sounds like \((old + more).joined(separator: ", ")))"
            return (try? Data(all.map { $0 + "\n" }.joined().utf8).write(to: folder.appendingPathComponent("names.txt"), options: .atomic)) != nil
        }
        append(Data((new + "\n").utf8), to: folder.appendingPathComponent("names.txt"))
        return true
    }
    /// Every chat it saw in the Claude app during the last seven days: the list there shows only the ones in view.
    private var seen: [String: Double] = [:]
    private let seenLock = NSLock()
    var chats: [String] { seenLock.lock(); defer { seenLock.unlock() }; loadChats(); return Array(seen.keys) }
    private func loadChats() {
        guard seen.isEmpty, let old = try? JSONDecoder().decode([String: Double].self, from: Data(contentsOf: folder.appendingPathComponent("chats.json"))) else { return }
        seen = old.filter { $0.value > Date().timeIntervalSince1970 - 7 * 86400 }
    }
    func saw(_ titles: [String]) {
        seenLock.lock(); defer { seenLock.unlock() }
        loadChats()
        let now = Date().timeIntervalSince1970, news = titles.contains { now - (seen[$0] ?? 0) > 3600 }
        for t in titles where t.count > 1 { seen[t] = now }
        if news, let j = try? JSONEncoder().encode(seen) { try? j.write(to: folder.appendingPathComponent("chats.json"), options: .atomic) }
    }
    var risky: [String] { lines("risky.txt") }
    func markRisky(_ what: String) { append(Data((what.replacingOccurrences(of: "\n", with: " ") + "\n").utf8), to: folder.appendingPathComponent("risky.txt")) }
    func markSafe(_ what: String) {
        try? Data(risky.filter { !$0.lowercased().contains(what.lowercased()) && !what.lowercased().contains($0.lowercased()) }.map { $0 + "\n" }.joined().utf8).write(to: folder.appendingPathComponent("risky.txt"))
    }
    func remember(_ note: String) { append(Data((Rules.redact(note).replacingOccurrences(of: "\n", with: " ") + "\n").utf8), to: folder.appendingPathComponent("notes.txt")) }
    func forget(_ words: String) -> Int {
        let all = notes, keep = all.filter { !$0.lowercased().contains(words.lowercased()) }
        try? Data(keep.map { $0 + "\n" }.joined().utf8).write(to: folder.appendingPathComponent("notes.txt"))
        return all.count - keep.count
    }
}
