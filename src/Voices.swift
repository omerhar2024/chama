import Foundation

/// Which Claude thinks for Chama. Say "use Opus" or "use Sonnet" to change it.
enum Model {
    static let all = ["sonnet": ("claude-sonnet-5-6", "Claude Sonnet 5.6"), "opus": ("claude-opus-5-6", "Claude Opus 5.6")]
    static var name: String {
        get { UserDefaults.standard.string(forKey: "model").flatMap { all[$0] == nil ? nil : $0 } ?? "opus" }
        set { UserDefaults.standard.set(newValue, forKey: "model") }
    }
}

enum Voices {
    /// The voices worth offering: Caramel's two, then Kokoro's by its own published quality grades.
    static let all: KeyValuePairs = [
        "caramel-2-male": "Caramel, American man (most human)", "caramel-2-female": "Caramel, American woman (most human)",
        "af_heart": "Heart, warm American woman (Kokoro, like all below)", "af_bella": "Bella, lively American woman",
        "af_nicole": "Nicole, soft whispery American woman", "bf_emma": "Emma, British woman",
        "am_michael": "Michael, American man", "am_fenrir": "Fenrir, deep American man", "am_puck": "Puck, upbeat American man",
        "bm_george": "George, British man", "bm_fable": "Fable, British storyteller, man",
    ]

    /// One sentence at a time, so the first is heard while the next is still being made.
    static func sentences(_ text: String) -> [String] {
        var out: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { s, _, _, _ in
            if let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { out.append(s) }
        }
        return out
    }

    /// The sentences you haven't heard when *share* of the text is out. One that was nearly over counts as heard.
    static func left(_ text: String, heard share: Double) -> [String] {
        var at = Double(text.count) * share
        return sentences(text).filter { s in defer { at -= Double(s.count + 1) }; return at < Double(s.count) * 0.8 }
    }

    /// Between two sentences. Heart puts 0.3 s of silence before each one and 0.5 s behind it: more than a second in all,
    /// and every point sounded like the last one.
    static let pause = 0.35
    static func trimmed(_ wav: Data) -> Data {
        guard wav.count > 2000, wav[22] == 1, wav[34] == 16, wav[36..<40].elementsEqual("data".utf8) else { return wav }  // one channel, 16 bits
        let x = Data(wav[44...]).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }, rate = Int(wav[24]) | Int(wav[25]) << 8, step = rate / 100
        let loud = stride(from: 0, to: x.count - step, by: step).filter { s in x[s..<(s + step)].reduce(0.0) { $0 + Double($1) * Double($1) } / Double(step) > 130 * 130 }
        guard let first = loud.first, let last = loud.last else { return wav }
        let from = max(0, first - rate * 6 / 100), to = min(x.count, last + step + Int(pause * Double(rate)))  // a soft "h" or "f" stays
        func size(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).littleEndian) { Data($0) } }
        let n = (to - from) * 2
        return Data(wav[..<4]) + size(36 + n) + wav[8..<40] + size(n) + wav[(44 + from * 2)..<(44 + to * 2)]
    }

    /// Names it stumbles over, written the way they sound. ponytail: a fixed list; correcting it by voice is a wish for later.
    private static let sounds = ["Chama": "Shama", "Greenhouse": "Green House", "Notebrowser": "Note Browser", "Qwen": "Kwen", "SQL": "S.Q.L.", "Ollama": "Oh lama"]
    /// What Caramel gets to say: numbers and awkward names as they sound.
    static func sounded(_ text: String) -> String {
        // It stumbles when a very short line begins with an unusual name (measured: 1 of 7 right, with "Okay," 7 of 7).
        let shy = (Array(sounds.keys) + ["Anthropic"]).contains { text.range(of: "^\($0)\\b", options: [.regularExpression, .caseInsensitive]) != nil }
        let text = text == "Sent." ? "It's sent." : shy && text.split(separator: " ").count < 6 ? "Okay, " + text : text
        return sounds.reduce(spoken(text)) { $0.replacingOccurrences(of: "\\b\($1.key)\\b", with: $1.value, options: $1.key == "SQL" ? .regularExpression : [.regularExpression, .caseInsensitive]) }
    }

    /// Speech can begin before it is finished if the rest will be made in time.
    static func enough(made: Double, took: Double, text: String) -> Bool {
        let left = max(0, Double(text.count) * 0.072 - made)
        return made > 0 && made >= left * (took / made - 1)
    }

    private static let speller: NumberFormatter = { let f = NumberFormatter(); (f.numberStyle, f.locale) = (.spellOut, Locale(identifier: "en_US")); return f }()
    private static func words(_ n: Int) -> String { speller.string(from: NSNumber(value: n)) ?? "\(n)" }
    private static func swap(_ pattern: String, in text: String, _ make: ([String]) -> String?) -> String {
        var out = text
        for m in try! NSRegularExpression(pattern: pattern).matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            let g = (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
            if let r = Range(m.range, in: text), let new = make(g) { out.replaceSubrange(r, with: new) }
        }
        return out
    }
    /// Signs and shorthand as people say them: "example.org" as "example dot org", "9 a.m.", "$10K", "Chrome vs Safari".
    private static let signs = [("https?://(?:www\\.)?", ""), ("(?<=[\\p{L}\\d])@(?=[\\p{L}\\d])", " at "), ("(?<=[\\p{L}\\d]{2})\\.(?=\\p{Ll}{2})", " dot "), ("\\bVS Code\\b", "V S Code"), ("(?i)\\bvs\\b\\.?", "versus"),
                                ("\\s*&\\s*", " and "), ("\\be\\.g\\.,?", "for example"), ("\\bi\\.e\\.,?", "that is"), ("\\b([ap])\\.m\\.(?=\\s+\\p{Lu}|$)", "$1m."), ("\\b([ap])\\.m\\.", "$1m"), ("(?<=\\d)( ?)(?i:am)\\b", " AM"), ("(?<=\\d)( ?)(?i:pm)\\b", " PM"),
                                ("(\\$\\d[\\d,.]*)[kK]\\b", "$1 thousand"), ("(\\$\\d[\\d,.]*)[mM]\\b", "$1 million"), ("(\\$\\d[\\d,.]*)[bB]\\b", "$1 billion")]
    /// Digits as people say them: "42", "F5", "8:28", "2026", "21st", "$9.99".
    static func spoken(_ text: String) -> String {
        var t = signs.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
        t = swap("\\$(\\d+(?:,\\d{3})*)(\\.\\d+)?( (?:thousand|million|billion))?", in: t) { g in
            if g[3].isEmpty, g[2].count == 3 { return "\(g[1]) dollar\(g[1] == "1" ? "" : "s") and \(Int(g[2].dropFirst()) ?? 0) cents" }
            return g[1] + g[2] + g[3] + (g[1] == "1" && g[2].isEmpty && g[3].isEmpty ? " dollar" : " dollars")
        }
        t = swap("(?<!\\d)\\(?(\\d{3})\\)?[ .-](\\d{3})[ .-](\\d{4})(?!\\d)", in: t) { g in g.dropFirst().map { $0.map(String.init).joined(separator: " ") }.joined(separator: ", ") }  // a phone number
        t = swap("(?<![\\d:])(\\d{1,2}):([0-5]\\d)(?![\\d:])( ?[AaPp]\\.?[Mm]\\b)?", in: t) { g in
            guard let h = Int(g[1]), let m = Int(g[2]), h < 25 else { return nil }
            return words(h) + (m == 0 ? (g[3].isEmpty ? " o'clock" : "") : m < 10 ? " oh " + words(m) : " " + words(m)) + (g[3].isEmpty ? "" : g[3].uppercased().contains("P") ? " PM" : " AM")
        }
        t = swap("\\b(\\d+)(?:st|nd|rd|th)\\b", in: t) { g in
            guard let n = Int(g[1]) else { return nil }
            let w = words(n), cut = w.lastIndex(where: { "- ".contains($0) }).map { w.index(after: $0) } ?? w.startIndex, last = String(w[cut...])
            return w[..<cut] + (["one": "first", "two": "second", "three": "third", "five": "fifth", "eight": "eighth", "nine": "ninth", "twelve": "twelfth"][last] ?? (last.hasSuffix("y") ? last.dropLast() + "ieth" : last + "th"))
        }
        t = t.replacingOccurrences(of: "(?<=\\p{L})(?=\\d)|(?<=\\d)(?=\\p{L})(?!s\\b)", with: " ", options: .regularExpression)
        t = swap("(?<![\\d.,])(20|19)(\\d\\d)(?![\\d,]|\\.\\d)(?! (?:dollar|percent|token|megabyte|gigabyte))", in: t) { g in
            let c = Int(g[1])!, y = Int(g[2])!
            return c == 20 && y < 10 ? words(2000 + y) : words(c) + (y == 0 ? " hundred" : y < 10 ? " oh " + words(y) : " " + words(y))
        }
        t = swap("\\d{1,3}(?:,\\d{3})+(?:\\.\\d+)?|\\d+(?:\\.\\d+)?", in: t) { g in
            let p = g[0].replacingOccurrences(of: ",", with: "").split(separator: ".").map(String.init)
            let one = { (s: String) in s.compactMap { $0.wholeNumberValue }.map(words).joined(separator: " ") }
            guard let n = Int(p[0]), n < 1_000_000_000_000 else { return one(p[0]) }
            return (p[0].count > 1 && p[0].hasPrefix("0") ? one(p[0]) : words(n)) + (p.count > 1 ? " point " + one(p[1]) : "")
        }
        return t.replacingOccurrences(of: "%", with: " percent")
    }
}

extension KeyValuePairs where Key == String, Value == String {
    subscript(key: String) -> String? { first { $0.key == key }?.value }
}
