// Someone talking to Chama, with pauses: the same clockwork as Ears and App in main.swift, without a microphone.
// And a pretend Claude that answers from a list, so timing can be checked without using the plan.
import Foundation

final class Talker {
    let brain: Brain, work = DispatchQueue(label: "talker")
    private var draft: Draft?, text = "", stamp = 0
    private(set) var lastWord = Date(), over = 0, handed: Date?
    init(_ b: Brain) { brain = b }

    /// Says these words now; what comes next belongs to the same sentence.
    func say(_ words: String) {
        text = text.isEmpty ? words : text + " " + words
        lastWord = Date()
        stamp += 1
        if let d = draft { draft = nil; brain.drop(d) }
        let (now, t) = (stamp, text)
        DispatchQueue.main.asyncAfter(deadline: .now() + Rules.thinkAfter(t)) { if now == self.stamp, self.draft == nil { self.think(t) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + Rules.pause(after: t)) { if now == self.stamp { self.deliver() } }
    }
    private func think(_ t: String) {
        let d = Draft(t, lastWord: lastWord)
        draft = d
        d.decided = { acts in DispatchQueue.main.async { if self.draft === d {
            let now = self.stamp, left = Rules.pause(after: t, decided: true, acts: acts) - Date().timeIntervalSince(self.lastWord)
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, left)) { if now == self.stamp { self.deliver() } }
        } } }
        work.async { self.brain.hear(d); DispatchQueue.main.async { if !d.dropped { self.over += 1 } } }
    }
    private func deliver() {
        if draft == nil { think(text) }
        (handed, text) = (Date(), "")
        stamp += 1
        let d = draft
        draft = nil
        d?.finish()
    }
    /// Lets time pass; true once the request is over.
    @discardableResult func wait(_ most: Double, until done: () -> Bool = { false }) -> Bool {
        let end = Date().addingTimeInterval(most)
        while Date() < end { if done() { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return done()
    }
}

extension Claude {
    /// The other side is gone, and nobody has noticed yet.
    func hangUp() { let deaf = Pipe(); try? deaf.fileHandleForReading.close(); input = deaf.fileHandleForWriting }
}

/// Answers by itself: the first rule whose words are in the message. Everything it was sent is in *heard*.
enum PretendClaude {
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pretend-claude-\(getpid())")
    static func start(_ rules: [(words: String, after: Double, reply: String)]) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let list = rules.map { [$0.words, $0.after, $0.reply] as [Any] }, json = String(decoding: try! JSONSerialization.data(withJSONObject: list), as: UTF8.self)
        let script = """
        #!/usr/bin/python3 -I
        import json, sys, threading, time, queue, os
        rules = json.loads(r'''\(json)''')
        log = open("\(folder.path)/heard", "a"); lock = threading.Lock(); cut = threading.Event(); q = queue.Queue()
        def out(o):
            with lock: print(json.dumps(o), flush=True)
        def text(t): out({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": t}}})
        def answer():
            while True:
                m = q.get(); m = m[max(0, m.rfind("The user said:")):]; cut.clear()  # not what the diary says about earlier
                rule = next((r for r in rules if r[0].lower() in m.lower()), ["", 0, "ignore"])
                tried = "\(folder.path)/tried"
                if rule[2] == "!login" and (not os.path.exists(tried) or os.path.getsize(tried) < 2):  # the first two times
                    with open(tried, "a") as f: f.write(".")
                    out({"type": "result", "is_error": True, "result": "Not logged in"}); continue
                if not cut.wait(rule[1]):
                    for l in rule[2].replace("!login", 'done "There."').replace("!slow", "").split("\\n"):
                        if cut.is_set(): break
                        for n, part in enumerate(l.split("~")):  # ~ : it needs a second for the rest of the line
                            if n and cut.wait(1): break
                            text(part)
                        text("\\n")
                if cut.is_set() and rule[2].endswith("!slow"): time.sleep(1.6)  # it takes its time to stop
                out({"type": "result", "is_error": cut.is_set(), "result": "", "usage": {}})
        threading.Thread(target=answer, daemon=True).start()
        for l in sys.stdin:
            o = json.loads(l)
            if o["type"] == "control_request": cut.set(); continue
            m = o["message"]["content"][0]["text"]; log.write(json.dumps(m) + "\\n"); log.flush(); q.put(m)
        """
        let file = folder.appendingPathComponent("claude")
        try? script.write(to: file, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("heard"))
        Claude.path = file.path
    }
    static var heard: [String] {
        ((try? String(contentsOf: folder.appendingPathComponent("heard"), encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8), options: .fragmentsAllowed) as? String }
    }
}
