// From what was heard to what you meant: which of the two listeners to believe, your names spelled your way, and the same
// sentence without "um" and without what you said twice. No model and no waiting: it takes a few milliseconds.
import Foundation
import NaturalLanguage

enum Words {
    // -- whom to believe ----------------------------------------------------------------------

    /// *quick*: what speech recognition had, word by word. *good*: what the second listener made of the whole sound. In 43 of the
    /// user's own sentences the good one was right eleven times where the quick one wasn't ("write to her how the new oven
    /// works", "SQL was who writes to her the new often works"). The quick one was right four times: "stop" and names, and once
    /// the good one took "Yeah, do that" for Spanish.
    static func best(quick: String, good: String) -> String {
        if good.isEmpty || quick.isEmpty { return quick.isEmpty ? good : quick }
        let q = split(quick).map(plain), g = split(good).map(plain), more = g.count > q.count && g.starts(with: q)  // "yes" and "Yes, both.", "no" and "No problem.": the good one just heard all of it
        if isOrder(quick), !more, isOrder(good) || g.count <= q.count + 1 { return quick }
        return isForeign(good) ? quick : good
    }
    static func count(_ t: String) -> Int { split(t).count }
    /// The good one has these words already, also if it heard them differently.
    static func holds(_ good: String, _ quick: String) -> Bool {
        let g = split(good), q = split(clean(quick))
        return g.count > q.count || g.count > q.count - 3 && g.suffix(4).map(plain).contains(plain(q.last ?? ""))
    }
    /// The other one's words, if they say something else. Claude gets them too.
    static func differs(_ a: String, _ b: String) -> Bool { !a.isEmpty && !b.isEmpty && keys(split(clean(a))).flatMap(\.0) != keys(split(clean(b))).flatMap(\.0) }

    /// Short and with one meaning: what has worked with the quick listener from the start stays with it.
    private static func isOrder(_ t: String) -> Bool {
        [Rules.isYes, Rules.isStop, Rules.onlyStops, Rules.onlyNo, Rules.isHush, Rules.isMute, Rules.isUnmute, Rules.isGoodbye, Rules.isListen, Rules.isSendNow].contains { $0(t) } || Rules.instant(t) != nil
    }
    /// It knows 25 languages and now and then takes the wrong one.
    static func isForeign(_ t: String) -> Bool {
        let r = NLLanguageRecognizer()
        r.processString(String(t.prefix(300)))
        guard let (l, p) = r.languageHypotheses(withMaximum: 1).first else { return false }
        return l != .english && p > 0.8
    }

    // -- said once, and without "um" --------------------------------------------------------------

    private static let fillers: Set = ["um", "umm", "uhm", "uh", "uhh", "erm", "hm", "hmm", "mm", "mmm"]
    /// Said twice on purpose.
    private static let twice: Set = ["no", "yes", "yeah", "stop", "very", "really", "so", "go", "bye", "ha", "haha", "la", "blah", "knock", "that", "had", "wait", "okay", "ok", "please", "way", "much", "far", "long", "never", "again"]
    private static let numbers: Set = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "oh", "double", "hundred", "thousand", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    /// "…the pictures for Anna. Um": there is more to come.
    static func hesitates(_ said: String) -> Bool { split(said).last.map { fillers.contains(plain($0)) } ?? false }
    /// "we we gonna we gonna paint, um, the doors" is "we gonna paint, the doors". It leaves out, it never writes a word of its own.
    static func clean(_ said: String) -> String {
        var w = split(said)
        let had = w.first?.first?.isUppercase == true
        guard w.contains(where: { !fillers.contains(plain($0)) }) else { return said }
        for i in w.indices.reversed() where fillers.contains(plain(w[i])) || i > 0 && i + 1 < w.count && w[i].lowercased() == "like," && w[i - 1].hasSuffix(",") { take(&w, i..<(i + 1)) }
        for i in w.indices.dropLast().reversed() where i + 1 < w.count && w[i].lowercased() == "you" && w[i + 1].lowercased() == "know," && (i == 0 || w[i - 1].hasSuffix(",")) { take(&w, i..<(i + 2)) }
        // The longest first; "we're gonna begin with we're going to begin with" is the same thing twice, too.
        var again = true
        while again {
            again = false
            let k = keys(w), all = k.flatMap { key in key.0.map { ($0, key.1) } }  // each word, and which piece of the sentence it belongs to
            search: for n in stride(from: min(12, all.count / 2), to: 0, by: -1) {
                for i in 0...(all.count - 2 * n) {
                    let a = all[i..<(i + n)], b = all[(i + n)..<(i + 2 * n)], from = all[i].1, next = all[i + n].1
                    guard zip(a, b).allSatisfy({ $0.0 == $1.0 }), i == 0 || all[i - 1].1 != from, all[i + n - 1].1 != next, i + 2 * n == all.count || all[i + 2 * n].1 != all[i + 2 * n - 1].1,
                          !a.allSatisfy({ twice.contains($0.0) }), !a.contains(where: { numbers.contains($0.0) || $0.0.contains(where: \.isNumber) || $0.0.count == 1 && !["i", "a"].contains($0.0) }) else { continue }
                    if plain(w[from]) == plain(w[next]) || w[from].first?.isUppercase == true { w[next] = like(w[from], w[next]) }  // "So we wanna. We want to": the second begins no sentence now
                    w.removeSubrange(from..<next)
                    again = true
                    break search
                }
            }
        }
        let t = w.joined(separator: " ")
        return had ? t.prefix(1).uppercased() + t.dropFirst() : t
    }
    /// Takes words out. A full stop behind them stays, and what comes next begins the sentence if they did; the commas around them go.
    private static func take(_ w: inout [String], _ r: Range<Int>) {
        let first = w[r.lowerBound], end = w[r.upperBound - 1].last!
        if r.upperBound < w.count, first.first?.isUppercase == true { w[r.upperBound] = like(first, w[r.upperBound]) }
        if r.lowerBound > 0, case let before = w[r.lowerBound - 1], ".?!,".contains(end), !".?!".contains(before.last!) {
            w[r.lowerBound - 1] = (before.last == "," ? String(before.dropLast()) : before) + (end == "," ? "" : String(end))
        }
        w.removeSubrange(r)
    }
    /// *w* with a capital, or without one, like *a*.
    private static func like(_ a: String, _ w: String) -> String { (a.first?.isUppercase == true ? w.prefix(1).uppercased() : w.prefix(1).lowercased()) + w.dropFirst() }
    private static let short = ["wanna": ["want", "to"], "gonna": ["going", "to"], "gotta": ["got", "to"], "ok": ["okay"]]
    private static func keys(_ w: [String]) -> [([String], Int)] { w.enumerated().map { let p = plain($1); return (short[p] ?? [p], $0) } }
    private static func split(_ s: String) -> [String] { s.split(whereSeparator: \.isWhitespace).map(String.init) }
    private static func plain(_ w: String) -> String { w.lowercased().filter { $0.isLetter || $0.isNumber } }

    // -- your names ---------------------------------------------------------------------------

    private struct Name { let text: String, letters: String, words: [String], bones: [Character], plain: Bool, capitals: Bool }
    private static var known: [Name] = [], met: [String: String] = [:]  // met: words it has looked at before, and what became of them ("": nothing)
    private static let lock = NSLock()
    /// *names* as you write them. Whatever sounds like one and is no ordinary word is spelled that way from now on.
    static func learn(_ names: [String]) {
        var seen = Set<String>()
        let all = names.map { ($0.components(separatedBy: " (")[0]).trimmingCharacters(in: .whitespaces) }.filter { $0.count > 2 && seen.insert($0.lowercased()).inserted }
            .map { n in Name(text: n, letters: plain(n), words: split(n).map(plain), bones: bones(n), plain: split(n).allSatisfy(isOrdinary), capitals: n.allSatisfy(\.isUppercase)) }
        lock.lock(); (known, met) = (all, [:]); lock.unlock()
    }
    private static let common = NLEmbedding.wordEmbedding(for: .english)  // 57,000 words people really use, and hardly any names
    private static var asked: [String: Bool] = [:]  // a look-up takes longer than all the rest
    static func isOrdinary(_ w: String) -> Bool {
        let p = plain(w)
        guard p.count > 2, !p.allSatisfy(\.isNumber) else { return true }
        lock.lock(); defer { lock.unlock() }
        if let known = asked[p] { return known }
        let is_ = common?.contains(p) != false  // without the list nothing is a name
        asked[p] = is_
        return is_
    }
    private static let small: Set = ["a", "an", "and", "as", "at", "be", "by", "do", "for", "from", "go", "he", "i", "if", "in", "is", "it", "me", "my", "no", "of", "on", "or", "so", "the", "to", "up", "us", "we", "with", "you"]

    static func spelled(_ said: String) -> String {
        lock.lock(); let names = known; lock.unlock()
        guard !names.isEmpty else { return said }
        var w = split(said), i = 0
        while i < w.count {
            for n in stride(from: min(5, w.count - i), to: 0, by: -1) {
                let piece = w[i..<(i + n)], key = piece.joined(separator: " ")
                lock.lock(); let before = met[key]; lock.unlock()  // while you talk it gets the same words again and again
                if let before { if before.isEmpty { continue }; w.replaceSubrange(i..<(i + n), with: [before]); break }
                var now = ""
                defer { lock.lock(); if met.count > 50_000 { met = [:] }; met[key] = now; lock.unlock() }
                guard !piece.dropLast().contains(where: { ".?!,;:".contains($0.last!) }), case let bare = piece.map(plain), !bare.contains("") else { continue }
                // "Dustly's" and "Claude," keep what is behind the name.
                let last = piece.last!, end = last.lastIndex { $0.isLetter || $0.isNumber }.map { last[last.index(after: $0)...] } ?? "", core = String(last.dropLast(end.count)), own = core.range(of: "['’]s$", options: .regularExpression)
                let words = Array(bare.dropLast()) + [plain(own.map { String(core[..<$0.lowerBound]) } ?? core)]
                guard let name = names.first(where: { fits(words, $0) }) else { continue }
                now = name.text + (own.map { String(core[$0]) } ?? "") + end
                w.replaceSubrange(i..<(i + n), with: [now])
                break
            }
            i += 1
        }
        return w.joined(separator: " ")
    }
    private static func fits(_ w: [String], _ n: Name) -> Bool {
        let number = n.letters.contains(where: \.isNumber), letters = (number ? w.map { digits[$0] ?? $0 } : w).joined()
        guard letters.first == n.letters.first || w.count <= n.words.count else { return false }
        var odd: Bool { w.contains { !isOrdinary($0) } }
        // Written apart or together: "garden cam", "G notes", "Helperbot". But "it was built from wood", and "a piece of paper".
        if letters == n.letters { return !n.plain && (w.count == 1 || odd || !w.contains(where: small.contains) || w.count > 2 && letters.count > 9) }
        if once(letters) == once(n.letters), n.capitals && w.count == 1 && letters.count > 2 || letters.count > 7 { return odd }  // SQQL, "Mira Tall 24"
        guard !number || w.count > 1, !n.plain, w.count <= n.words.count, n.bones.count > 1, let a = letters.first, let b = n.letters.first, "aeiou".contains(a) == "aeiou".contains(b) else { return false }
        guard w.count == 1 || w.allSatisfy({ !bones($0).isEmpty }) else { return false }  // "how Glimmerdash": the first one is no part of it
        let heard = bones(w.joined(separator: " ")), shares = n.words.contains(where: w.contains)
        if heard == n.bones { return w.count == 1 ? odd && abs(letters.count - n.letters.count) < 4 && (heard.count > 2 || near(letters, n.letters)) : heard.count > 4 && (odd || shares) }
        // One sound lost on the way: "Glim Dash".
        return heard.count > 4 && n.bones.count > 5 && w.count == n.words.count && shares && isShorter(heard, n.bones)
    }
    private static let digits = ["zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10"]
    private static func once(_ s: String) -> String { s.reduce(into: "") { if $0.last != $1 { $0.append($1) } } }
    /// All of the one, in order, in the other, which has one more.
    private static func isShorter(_ a: [Character], _ b: [Character]) -> Bool {
        guard a.count + 1 == b.count else { return false }
        var i = 0
        for c in b where i < a.count && a[i] == c { i += 1 }
        return i == a.count
    }
    /// With two sounds or less the vowels have to be close: "Shahma" is Chama, "Schemm" isn't.
    private static func near(_ a: String, _ b: String) -> Bool {
        let v = { (s: String) in once(s.map { "aeiouy".contains($0) ? ($0 == "y" ? "i" : $0) : " " }.map(String.init).joined()).split(separator: " ").map(String.init) }
        let x = v(a), y = v(b)
        return x.count == y.count && zip(x, y).allSatisfy { !Set($0).isDisjoint(with: Set($1)) }
    }
    /// What a word sounds like without its vowels: "Shahma" and "Chama" are both XM, "Zorbicks" and "Zorbix" SRPKS, "Quinn" and "Qwen" KFN.
    static func bones(_ s: String) -> [Character] {
        var out: [Character] = []
        for w in s.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            let c = Array(w.folding(options: .diacriticInsensitive, locale: nil))
            var i = 0
            while i < c.count {
                let next = i + 1 < c.count ? c[i + 1] : " "
                var k: Character?
                switch c[i] {
                case "c" where next == "h", "s" where next == "h": k = "X"; i += 1
                case "s" where next == "c" && i + 2 < c.count && c[i + 2] == "h": k = "X"; i += 2
                case "t" where next == "c": break
                case "j": k = "X"
                case "p" where next == "h": k = "F"; i += 1
                case "g" where next == "h": i += 1
                case "k" where next == "n" && i == 0: break
                case "c": k = "eiy".contains(next) ? "S" : "K"
                case "k", "q", "g": k = "K"
                case "x": out.append("K"); k = "S"
                case "s", "z": k = "S"
                case "b", "p": k = "P"
                case "f", "v": k = "F"
                case "w": k = i == 0 && next == "r" || !"aeiouyh".contains(next) ? nil : "F"
                case "u" where i > 0 && c[i - 1] == "q" && "aeio".contains(next): k = "F"
                case "d", "t": k = "T"
                case "l": k = next == "d" && i > 1 && c[i - 1] == "u" && c[i - 2] == "o" || i > 0 && c[i - 1] == "a" && "kmfv".contains(next) ? nil : "L"  // could, talk, half
                case "r": k = "R"
                case "m": k = "M"
                case "n": k = "N"; if next == "g", i + 2 == c.count { i += 1 }
                default: break
                }
                if let k, out.last != k { out.append(k) } else if k == nil, "aeiouy".contains(c[i]), let l = out.last, l != "-" { out.append("-") }
                i += 1
            }
        }
        return out.filter { $0 != "-" }
    }
}
