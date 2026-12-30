// How Heart and the other Kokoro voices say things. Their speech library looks every word up in a dictionary and guesses the
// rest from the spelling: "Opensky" became oh-PEN-ski, "minutes" min-oots, "a" was read as the letter. This prepares each
// sentence: names from a table and from what Claude and you taught it, plurals and past forms built from the base word, and the
// right one of two readings ("your resume", "I've read it"). Rules for endings and small words follow Misaki, the
// dictionary's own project (github.com/hexgrad/misaki, Apache 2.0). Sounds are in its alphabet: A I O W Y are the vowels
// of day, my, go, now, boy; the stress mark stands right before the vowel.
import Foundation
import NaturalLanguage

enum Sounds {
    /// Names whose spelling misleads, all lower case. Checked by listening back with a speech recogniser.
    static let table = [
        "opensky": "ˈOpᵊn skˈI", "github": "ɡˈɪthˌʌb", "linkedin": "lˈɪŋktˌɪn",
        "chama": "ʃˈɑmə", "opencode": "ˈOpᵊn kˌOd",
        "miro": "mˈɪɹO", "postgres": "pˈOstɡɹˌɛs", "ollama": "Olˈɑmə", "résumé": "ɹˈɛzəmˌA", "résumés": "ɹˈɛzəmˌAz", "signup": "sˈInˌʌp",
        "gmail": "ʤˈimˌAl", "json": "ʤˈAsən", "wifi": "wˈIfˌI", "cmd": "kəmˈænd", "ctrl": "kəntɹˈOl", "llm": "ˈɛl ˌɛl ˈɛm", "cpu": "sˈi pˌi jˈu",
        "id": "ˌIdˈi", "ids": "ˌIdˈiz", "os": "ˌOˈɛs", "macos": "mˈækˌOˈɛs", "eta": "ˌiˌtiˈA", "html": "ˌAʧˌtiˌɛmˈɛl", "css": "sˌiˌɛsˈɛs", "js": "ʤˌAˈɛs",
        "readme": "ɹˈidmˌi", "cowork": "kˈOwˌɜɹk", "drawing": "dɹˈɔɪŋ", "drawings": "dɹˈɔɪŋz", "thawing": "θˈɔɪŋ", "gnawing": "nˈɔɪŋ", "aviv": "əvˈiv", "ms": "mˈɪz", "jr": "ʤˈunjəɹ", "re": "ɹˌi", "catan": "kətˈɑn",
    ]
    /// Letters only when written in capitals: "9 AM", but "I am".
    private static let capitals = ["AM": "ˌAˈɛm", "IT": "ˌItˈi", "LA": "ˌɛlˈA"]

    // -- what was learned ---------------------------------------------------------------------

    private static let lock = NSLock()
    private static var learned: [String: String] = [:], file: URL?
    /// Everything taught so far is in *folder*, one line each: "Opensky = ˈOpᵊn skˈI".
    static func open(_ folder: URL) {
        lock.lock(); defer { lock.unlock() }
        file = folder.appendingPathComponent("sounds.txt")
        (learned, written) = ([:], [])
        for l in ((try? String(contentsOf: file!, encoding: .utf8)) ?? "").split(separator: "\n") {
            let p = l.components(separatedBy: " = ")
            if p.count == 2, p[0].contains(where: \.isLetter), !p[1].contains(" ") || fits(p[0], p[1]) { learned[p[0].lowercased()] = p[1]; if p[0].first?.isUppercase == true { written.append(p[0]) } }
        }
    }
    /// The names in it, as they were written.
    static var names: [String] { lock.lock(); defer { lock.unlock() }; return written }
    private static var written: [String] = []
    private static func taught(_ w: String) -> String? { lock.lock(); defer { lock.unlock() }; return learned[w.lowercased()] ?? table[w.lowercased()] }

    private static let note = try! NSRegularExpression(pattern: "([\\p{L}\\p{N}][\\p{L}\\p{N}'’-]*) ?\\[/?([^\\[\\]]{1,60}?)/?\\]")
    /// Claude writes "Opensky [ˈoʊpən skaɪ] is free": remembers the sound and gives the sentence back without it.
    /// *correction*: you said so, and that beats everything it knew.
    static func take(_ text: String, correction: Bool = false) -> String {
        guard text.contains("[") else { return text }
        var out = text
        for m in note.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let all = Range(m.range, in: text), let w = Range(m.range(at: 1), in: text), let s = Range(m.range(at: 2), in: text), case let sound = kokoro(String(text[s])), sound != nil || text[s].contains(where: { "ˈˌ".contains($0) }) else { continue }
            out.replaceSubrange(all, with: text[w])  // also sounds this voice doesn't have: "Ørsted [ˈɶɐ̯sdɛð]"
            for (word, sound) in sound.map({ owners($0, String(text[..<w.upperBound])) }) ?? [] where word.count > 1 {
                let parts = word.split(separator: "-").map(String.init)  // "twenty-four" is ordinary too
                if correction ? plain(self.sound(word) ?? parts.compactMap(self.sound).joined()) != plain(sound) : taught(word) == nil && parts.contains(where: { known($0) == nil }) { learn(word, sound) }
            }
        }
        return out
    }
    private static func learn(_ word: String, _ sound: String) {
        lock.lock(); defer { lock.unlock() }
        learned[word.lowercased()] = sound
        if word.first?.isUppercase == true { written.append(word) }
        guard let file, learned.count < 2000 else { return }
        let line = Data("\(word) = \(sound)\n".utf8)
        if let h = try? FileHandle(forWritingTo: file) { _ = try? h.seekToEnd(); h.write(line); try? h.close() } else { FileManager.default.createFile(atPath: file.path, contents: line, attributes: [.posixPermissions: 0o600]) }
    }
    private static func plain(_ s: String?) -> String? { s?.filter { !"ˈˌ ".contains($0) } }

    /// Whose sound it is: "now Mira Tal 24" [ˈmiːrə tɑl ˌtwɛntiˈfɔr] is three words with a part each, "with GardenCam" [ˈɡɑrdən kæm] is one word.
    /// All of it went to the last word before, so every "24" was said as the whole name.
    private static func owners(_ sound: String, _ before: String) -> [(String, String)] {
        let parts = sound.split(separator: " ").map(String.init), words = Self.words(Voices.spoken(before)).suffix(parts.count)
        func off(_ n: Int) -> Int { apart(words.suffix(n).joined(separator: " "), sound) }
        guard let n = (1...max(1, words.count)).min(by: { off($0) < off($1) }), let last = words.last else { return [] }
        if n < parts.count { return n == 1 && fits(last, sound) ? [(last, sound)] : [] }
        return zip(words.suffix(n), parts.map { n == 1 || $0.contains("ˈ") ? $0 : $0.replacingOccurrences(of: "ˌ", with: "ˈ") }).map { word, part in
            // Claude wrote it behind "Trelawna's": the name itself has no z at the end.
            let name = word.replacingOccurrences(of: "['’]s$", with: "", options: .regularExpression)
            return (name, name.range(of: "([szx]|[csz]e)$", options: [.regularExpression, .caseInsensitive]) != nil ? part : part.replacingOccurrences(of: "(ᵻz|[sz])$", with: "", options: .regularExpression))
        }
    }
    /// Not if it is the sound of more than this word: then its last part alone fits better.
    private static func fits(_ word: String, _ sound: String) -> Bool {
        let w = Voices.spoken(word), whole = apart(w, sound), last = String(sound.split(separator: " ").last ?? "")
        return whole * 2 < bones(sound).count && !(apart(w, last) < whole && bones(last).first == bones(w.lowercased()).first)
    }
    private static func apart(_ words: String, _ sound: String) -> Int { bones(words.lowercased()).difference(from: bones(sound)).count }
    /// The consonants, the ones that sound alike as one (as in Soundex): what a spelling and its sound have in common.
    private static func bones(_ s: String) -> [Int] {
        var out: [Int] = [], last: Int?
        for c in s where !"hˈˌ'’-".contains(c) {
            let k = ["bfpv", "cgjkqsxzɡʃʒʧʤ", "dtTðθ", "l", "mnŋ", "rɹ"].firstIndex { $0.contains(c) }
            if let k, k != last { out.append(k) }
            last = k
        }
        return out
    }

    /// Ordinary IPA in the voice's own alphabet; nil if it isn't IPA.
    static func kokoro(_ ipa: String) -> String? {
        var s = ipa.replacingOccurrences(of: "[.ː͜͡/‿]", with: "", options: .regularExpression)
        for (a, b) in [("eɪ", "A"), ("aɪ", "I"), ("oʊ", "O"), ("əʊ", "O"), ("aʊ", "W"), ("ɔɪ", "Y"), ("tʃ", "ʧ"), ("dʒ", "ʤ"), ("ɝ", "ɜɹ"), ("ɚ", "əɹ"), ("r", "ɹ"), ("ɾ", "T"), ("g", "ɡ"), ("ɜɹɹ", "ɜɹ"), ("n̩", "ᵊn"), ("l̩", "ᵊl"),
                       ("ɫ", "l"), ("ʍ", "w"), ("ɒ", "ɑ"), ("a", "ɑ"), ("e", "ɛ"), ("o", "O"), ("'", "ˈ"), ("x", "h"), ("-", " ")] { s = s.replacingOccurrences(of: a, with: b) }
        let vowels = "AIOWYiuæɑɔəɛɜɪʊʌᵻᵊɐ"
        // IPA puts the stress before the syllable, this voice right before its vowel.
        var words: [String] = []
        for w in s.split(separator: " ") {
            var stress: Character?, out = ""
            for c in w { if "ˈˌ".contains(c) { stress = c } else { if vowels.contains(c), let k = stress { out.append(k); stress = nil }; out.append(c) } }
            guard out.contains(where: vowels.contains), out.allSatisfy({ (vowels + "ˈˌTbdfhjklmnpstvwzðŋɡɹʃʒʤʧθʔ").contains($0) }) else { return nil }
            words.append(out)
        }
        guard !words.isEmpty else { return nil }
        // A word of one syllable is written without its stress: beside a stressed one it gets the weaker mark.
        let mark: Character = words.contains { $0.contains("ˈ") } ? "ˌ" : "ˈ"
        return words.map { w in
            guard !w.contains(where: { "ˈˌ".contains($0) }), let i = w.firstIndex(where: { vowels.dropLast(3).contains($0) && $0 != "ə" }) else { return w }
            return w[..<i] + String(mark) + w[i...]
        }.joined(separator: " ")
    }

    // -- the voice's dictionary ---------------------------------------------------------------

    /// Its 187,000 words, about 30 MB once read. Empty before the voice is downloaded: then nothing below but the names applies.
    private static let dictionary: [String: String] = {
        let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/fluidaudio/Models/kokoro/us_lexicon_cache.json")
        guard let d = try? Data(contentsOf: f, options: .mappedIfSafe) else { return [:] }
        var all: [String: String] = [:], key = "", sound: [UInt8] = [], i = 0
        all.reserveCapacity(190_000)
        d.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
            while i < b.count {  // "word":["w","ˈ","ɜ"],
                if b[i] == 34, let end = (i + 1..<b.count).first(where: { b[$0] == 34 }) {
                    if end + 1 < b.count, b[end + 1] == 58 { (key, sound) = (String(decoding: b[i + 1..<end], as: UTF8.self), []) } else { sound += b[i + 1..<end] }
                    i = end
                } else if b[i] == 93, !sound.isEmpty { all[key] = String(decoding: sound, as: UTF8.self) }
                i += 1
            }
        }
        return all
    }()
    static func warm() { _ = (dictionary.count, common?.contains("the")) }
    private static func known(_ w: String) -> String? { dictionary[w] ?? dictionary[w.lowercased()] }

    /// "minutes" from "minute", "created" from "create", "should've" from "should", "Paintbarn" from "paint" and "barn".
    private static func built(_ word: String) -> String? {
        let w = word.replacingOccurrences(of: "’", with: "'"), n = w.count
        func base(_ drop: Int, _ add: String = "") -> String? { n - drop < 2 ? nil : { taught($0) ?? known($0) }(String(w.dropLast(drop)) + add) }
        let l = w.lowercased(), soft = "AIOWYiuæɑəɛɪɹʊʌ"
        func flap(_ s: String, _ end: String) -> String { s.last == "t" && s.dropLast().last.map(soft.contains) == true ? s.dropLast() + "T" + end : s + end }
        if l.hasSuffix("'ve"), let s = base(3) { return s + "əv" }
        if l.hasSuffix("'ll"), let s = base(3) { return s + "ᵊl" }
        if l.hasSuffix("'d"), let s = base(2) { return s + ("td".contains(s.last!) ? "ᵻd" : "d") }
        if l.hasSuffix("s"), !l.hasSuffix("ss"), !l.hasSuffix("'s"), n > 2, let s = base(1) ?? (l.hasSuffix("ies") ? base(3, "y") : l.hasSuffix("es") ? base(2) : nil), let e = s.last {
            return s + ("ptkfθ".contains(e) ? "s" : "szʃʒʧʤ".contains(e) ? "ᵻz" : "z")
        }
        let twice = n > 5 && Array(l)[max(0, n - 4)] == Array(l)[max(0, n - 3)]  // stopped; for -ing one letter further
        if l.hasSuffix("ed"), !l.hasSuffix("eed"), n > 3, let s = base(1) ?? base(2) ?? (l.hasSuffix("ied") ? base(3, "y") : nil) ?? (twice ? base(3) : nil), let e = s.last {
            return e == "t" ? flap(s, "ᵻd") : s + (e == "d" ? "ᵻd" : "pkfθʃsʧ".contains(e) ? "t" : "d")
        }
        let twiceIng = n > 6 && Array(l)[n - 5] == Array(l)[n - 4]
        if l.hasSuffix("ing"), n > 5, let s = base(3) ?? base(3, "e") ?? (twiceIng ? base(4) : nil) { return flap(s, "ɪŋ") }
        guard let p = pieces(word), p.count == 2, let a = taught(p[0]) ?? known(p[0]), let b = taught(p[1]) ?? known(p[1]) else { return nil }
        return a + (a.contains("ˈ") ? b.replacingOccurrences(of: "ˈ", with: "ˌ") : b)
    }
    private static func sound(_ w: String) -> String? { taught(w) ?? known(w) ?? built(w) }
    private static func isLetters(_ w: String) -> Bool { (2...5).contains(w.count) && w.allSatisfy { $0.isASCII && $0.isUppercase } }

    // -- one sentence ---------------------------------------------------------------------------

    /// The other reading of a word, by what it is in the sentence. The dictionary's own reading serves every other case.
    private static let verbs = ["close": "klˈOz", "record": "ɹəkˈɔɹd", "records": "ɹəkˈɔɹdz", "object": "əbʤˈɛkt", "objects": "əbʤˈɛkts", "present": "pɹəzˈɛnt", "presents": "pɹəzˈɛnts",
                                "separate": "sˈɛpəɹˌAt", "duplicate": "dˈupləkˌAt", "lives": "lˈɪvz"]
    private static let nouns = ["use": "jˈus", "uses": "jˈusᵻz", "resume": "ɹˈɛzəmˌA", "resumes": "ɹˈɛzəmˌAz", "estimate": "ˈɛstəmət", "estimates": "ˈɛstəməts", "import": "ˈɪmpˌɔɹt", "imports": "ˈɪmpˌɔɹts", "increase": "ˈɪnkɹˌis"]

    private static let word = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}]+(?:['’-][\\p{L}\\p{N}]+)*")
    private static func words(_ t: String) -> [String] { word.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { Range($0.range, in: t).map { String(t[$0]) } } }
    /// The sentence as the voice should get it, and the sounds it needs for that.
    static func prepare(_ sentence: String) -> (text: String, sounds: [String: String]) {
        let text = mended(split(Voices.spoken(sentence))), tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text
        let at = word.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
        var out = "", from = text.startIndex, sounds: [String: String] = [:]
        for (i, r) in at.enumerated() {
            let w = String(text[r]), l = w.lowercased(), next = i + 1 < at.count ? String(text[at[i + 1]]) : "", before = at[max(0, i - 3)..<i].map { text[$0].lowercased() }
            let joined = i + 1 < at.count && text[r.upperBound..<at[i + 1].lowerBound].allSatisfy(\.isWhitespace)
            var say = capitals[w]  // this once, for this place in the sentence
            switch l {
            case "a" where joined && (w == "a" || i == 0 || ".!?:".contains(text[..<r.lowerBound].last { !$0.isWhitespace } ?? ".")): say = "ɐ"
            case "an" where joined: say = "ɐn"
            case "the" where joined: say = vowel(next) ? "ði" : "ðə"
            case "to" where joined: say = vowel(next) ? "tʊ" : "tə"
            case "i" where joined && w == "I": say = "ˌI"
            case "content": say = "kˈɑntˌɛnt"
            case "read" where !["to", "can", "will", "only", "and", "could", "would", "i'll", "you"].contains(before.last ?? "") && before.contains(where: { $0.hasSuffix("'ve") || $0.hasSuffix("n't") && $0.hasPrefix("ha") || ["have", "has", "had", "already", "been", "was", "were", "just"].contains($0) }): say = "ɹˈɛd"
            case "used" where next.lowercased() == "to" && !["is", "are", "was", "were", "be", "been", "being", "get", "getting"].contains(before.last ?? ""): say = "jˈust"
            case "live" where ["i", "you", "we", "they", "who", "people", "customers"].contains(before.last ?? "") && ["in", "at", "with", "near", "here", "there", "on"].contains(next.lowercased()): say = "lˈɪv"
            default:
                let tag = verbs[l] == nil && nouns[l] == nil ? nil : tagger.tag(at: r.lowerBound, unit: .word, scheme: .lexicalClass).0
                say = say ?? (tag == .verb ? verbs[l] : tag == .noun ? nouns[l] : nil)
            }
            out += text[from..<r.lowerBound]
            from = r.upperBound
            if let say {
                let stand = l + "Qq" + (say == "ði" || say == "tʊ" ? "v" : "")  // a word of its own, so the other reading stays what it is
                sounds[stand] = say
                out += stand
                continue
            }
            out += w
            let stem = l.replacingOccurrences(of: "['’]s$", with: "", options: .regularExpression)
            if let s = taught(l) { sounds[l] = s } else if let s = taught(stem) { sounds[stem] = s } else if known(w) == nil, !isLetters(w), let s = built(w) ?? (known(stem) == nil ? built(stem) : nil) { sounds[built(w) == nil ? stem : l] = s }
        }
        return (out + text[from...], sounds)
    }

    /// "GardenCam" is two words, "voice-first" too unless the dictionary has it, and "ontheroad" is three.
    private static func split(_ text: String) -> String {
        var out = text
        for m in word.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let r = Range(m.range, in: text), dictionary.count > 0 else { continue }
            let w = String(text[r])
            if sound(w) != nil || sound(w.replacingOccurrences(of: "['’]s$", with: "", options: .regularExpression)) != nil { continue }
            let parts = w.replacingOccurrences(of: "-", with: " ").split(separator: " ").flatMap { p in
                sound(String(p)) != nil || p.hasPrefix("Mc") ? [String(p)] : p.replacingOccurrences(of: "(?<=\\p{Ll})(?=\\p{Lu})|(?<=\\p{Lu})(?=\\p{Lu}\\p{Ll})", with: " ", options: .regularExpression).split(separator: " ").flatMap { q in
                    let q = String(q)
                    if sound(q) != nil { return [q] }  // below: pdf and txt are letters
                    return q.count < 6 && q.allSatisfy { $0.isASCII && $0.isLowercase } && !q.contains(where: "aeiouy".contains) ? [q.uppercased()] : pieces(q) ?? [q]
                }
            }
            out.replaceSubrange(r, with: parts.joined(separator: " "))
        }
        return out
    }

    private static let common = NLEmbedding.wordEmbedding(for: .english)  // 57,000 words people really use: the dictionary's odd ones would cut names to pieces
    private static let small: Set = ["a", "i", "ai", "am", "an", "as", "at", "be", "by", "do", "go", "he", "if", "in", "is", "it", "me", "my", "no", "of", "on", "or", "so", "to", "up", "us", "we"]
    /// The fewest everyday words a handle in small letters is made of: "dontpayrent" is "dont pay rent". Nil for a name that isn't made of words.
    private static func pieces(_ w: String) -> [String]? {
        let c = Array(w.lowercased())
        guard c.count > 5, w.dropFirst().allSatisfy(\.isLowercase) else { return nil }
        var best: [[String]?] = [[]] + Array(repeating: nil, count: c.count)
        for i in 1...c.count {
            for j in 0..<i {
                guard let b = best[j], b.count + 1 < best[i]?.count ?? 9, case let p = String(c[j..<i]), small.contains(p) || p.count > 2 && (taught(p) != nil || known(p) != nil && common?.contains(p) == true || mended(p) != p) else { continue }
                best[i] = b + [p]
            }
        }
        return best[c.count]
    }

    /// A handle can't hold an apostrophe, and without it "Dont" was said as "dot". Not where it would be another word: its, were, well, ill, id.
    private static func mended(_ text: String) -> String {
        [("\\b(do|did|does|is|are|was|were|has|have|had|could|would|should|must|ca|wo|ai)(nt)\\b", "$1n't"), ("\\b([Ii])(m|ve)\\b", "$1'$2"), ("\\b(you|they)(re|ve|ll)\\b", "$1'$2"),
         ("\\b(we)(ve)\\b", "$1'$2"), ("\\b(it|that)(ll)\\b", "$1'$2"), ("\\b(that|what|where|there|here|who|how|he|she)(s)\\b", "$1'$2")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: [.regularExpression, .caseInsensitive]) }
    }

    private static func vowel(_ w: String) -> Bool {
        if isLetters(w) && known(w) == nil || w.count == 1 { return "AEFHILMNORSX".contains(w.uppercased().prefix(1)) }
        guard let s = sound(w)?.first(where: { !"ˈˌ".contains($0) }) else { return "aeiou".contains(w.lowercased().prefix(1)) }
        return "AIOWYiuæɑɔəɛɜɪʊʌᵻɐ".contains(s)
    }

    /// Names it would have to guess from the spelling.
    static func guesses(_ text: String) -> [String] {
        dictionary.isEmpty ? [] : words(mended(split(Voices.spoken(text)))).map { $0.replacingOccurrences(of: "['’]s$", with: "", options: .regularExpression) }
            .filter { $0.count > 1 && sound($0) == nil && !isLetters($0) }
    }
}
