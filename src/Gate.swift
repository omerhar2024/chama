// Only you: a TV or a guest in the room must not give orders, or get mixed into yours. This decides, a quarter of a second at a
// time, which sound reaches speech recognition. What a voice is like comes from outside as 192 numbers (Owner.swift), so all of
// it can be checked with sound files and without a microphone.
import Foundation

typealias Print = [Float]
/// Whom Chama listens to: everyone, or only the voice it was taught.
enum Hears {
    static var known = false
    static var onlyYou: Bool { get { UserDefaults.standard.bool(forKey: "onlyYou") } set { UserDefaults.standard.set(newValue, forKey: "onlyYou") } }
    static var line: String { known ? onlyYou ? ". You know the user's voice and hear only them" : ". You know the user's voice, but hear everyone" : "" }
}
func alike(_ a: Print, _ b: Print) -> Float { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }
func blend(_ a: Print, _ b: Print, _ share: Float) -> Print {
    let v = zip(a, b).map { $0 * (1 - share) + $1 * share }, n = max(alike(v, v).squareRoot(), 1e-9)
    return v.map { $0 / n }
}

/// A voice as it was taught, and what was heard of it since: the microphone, the hour and the mood change it. *usual*: how well its
/// snippets fit it, 0...1. Some people stay closer to themselves than others, so every line is drawn as a part of that.
struct Known: Codable {
    var taught: Print, grown: Print, usual: Float
    var print: Print { blend(taught, grown, 0.5) }
    mutating func heard(_ p: Print, fits s: Float) {
        if s > 0.6 * usual { usual = min(max(usual + (s - usual) * 0.02, 0.35), 0.9) }
        if s > 0.7 * usual { grown = blend(grown, p, 0.02) }
    }

    /// From some seconds of speech without its pauses. *apart*: how alike its least alike parts are. Of 16 people alone none fell
    /// below 0.41; with a second voice in it nine of ten did.
    static func taught(by x: [Float], print: ([Float]) -> Print?) -> (voice: Known, apart: Float)? {
        func parts(_ long: Int) -> [(at: Int, print: Print)] { stride(from: 0, through: x.count - long, by: long / 2).compactMap { s in print(Array(x[s..<(s + long)])).map { (s, $0) } } }
        func mean(_ p: [Print]) -> Print { let sum = p.reduce(Print(repeating: 0, count: p[0].count)) { zip($0, $1).map(+) }; return blend(sum, sum, 0) }
        let long = parts(48000), pairs = long.indices.flatMap { i in long[..<i].map { alike($0.print, long[i].print) } }.sorted()
        // Every short part against the long ones it isn't in: with 16 voices that told within 0.03 how well they fitted later.
        let fits = parts(24000).compactMap { s -> Float? in
            let others = long.filter { $0.at >= s.at + 24000 || $0.at + 48000 <= s.at }.map(\.print)
            return others.count < 2 ? nil : alike(s.print, mean(others))
        }
        guard !pairs.isEmpty, !fits.isEmpty else { return nil }
        let all = mean(long.map(\.print)), usual = 0.95 * fits.reduce(0, +) / Float(fits.count)
        return (Known(taught: all, grown: all, usual: min(max(usual, 0.35), 0.9)), pairs[pairs.count / 10])
    }
}

/// In a quiet room everything passes at once. Once somebody else has been talking, all sound waits for a second, until it is clear
/// whose it is. In doubt it is you: a word too many goes to Claude, who leaves it out; a word of yours that is lost is lost.
/// The numbers come from three real people and five made voices, each with a TV, music, a fan or a party behind them.
/// ponytail: one voice for the whole room, and your words are not freed from what sounds at the same moment; that would take a
/// model that pulls voices apart.
struct Gate<Piece> {
    static var rate: Int { 16000 }
    private static var step: Int { 4000 }  // a quarter second

    private(set) var known: Known
    /// What this room sounds like without you: other voices, music, a fan. Nil: quiet so far.
    private var room: Print?
    /// Somebody else is talking here.
    private(set) var waits = false
    /// It just noticed them: the seconds since you, or the silence, ended.
    private(set) var stranger: Double?
    /// How well the last sounds fitted you, for the diary.
    private(set) var match: Float?

    private let print: ([Float]) -> Print?
    private var sound: [Float] = [], gone = 0, steps = 0  // *gone*: samples no longer kept
    private var soundSince: Int?, notYou: Int?, theirWord: Int?, lastWord = 0
    private var line: [(piece: Piece, middle: Int)] = [], mine: [Int: Bool] = [:], was = false, lastOther = 0

    init(_ known: Known, print: @escaping ([Float]) -> Print?) { (self.known, self.print) = (known, print) }

    /// While it doesn't wait, the piece has already passed (you forward it first) and this only listens along. While it waits, this
    /// gives back the pieces that are decided by now. *talking*: Chama speaks; what is left of its own voice in the microphone is no
    /// stranger. *late*: this Mac is so busy that the sound is behind; then the last decision stands and nothing is looked at.
    mutating func hear(_ piece: Piece, _ x: [Float], talking: Bool = false, late: Bool = false) -> [(piece: Piece, mine: Bool)] {
        stranger = nil
        sound += x
        if waits { line.append((piece, gone + sound.count - x.count / 2)) }
        while gone + sound.count >= (steps + 1) * Self.step {
            steps += 1
            if waits { decide(talking, late) } else if !talking, !late { listen() }
        }
        let keep = 13 * Self.step
        if sound.count > 2 * keep { gone += sound.count - keep; sound.removeFirst(sound.count - keep) }
        guard waits else { defer { line = [] }; return line.map { ($0.piece, true) } }
        // A step beside one of yours is yours: the first and the last sound of a word are too short to be known. A pause is
        // nobody's: it passes, but nothing beside it does because of that.
        func isMine(_ i: Int) -> Bool { mine[i] ?? true || mine[i - 1] == true || mine[i + 1] == true }
        let ready = line.prefix { let i = $0.middle / Self.step; return i < steps - 3 || (i == steps - 3 && isMine(i)) }
        line.removeFirst(ready.count)
        mine = mine.filter { $0.key >= steps - 12 }
        return ready.map { ($0.piece, isMine($0.middle / Self.step)) }
    }

    /// Speech recognition made a word of it, so it isn't music or a fan. Those close nothing.
    mutating func word() {
        lastWord = steps
        if theirWord == nil, let n = notYou, steps > n { theirWord = steps }  // your own last word comes sooner than that
    }

    /// The parts with a sound in them, a fiftieth of a second each: louder than -50 decibels.
    static func voiced(_ x: ArraySlice<Float>) -> [Float] {
        var out: [Float] = []
        for s in stride(from: x.startIndex, through: x.endIndex - 320, by: 320) {
            let part = x[s..<(s + 320)]
            var sum: Float = 0
            for v in part { sum += v * v }
            if sum / 320 > 1e-5 { out += part }
        }
        return out
    }
    private func voiced(_ from: Int, _ to: Int) -> [Float] {
        let a = max(0, from * Self.step - gone), b = min(sound.count, to * Self.step - gone)
        return a < b ? Self.voiced(sound[a..<b]) : []
    }

    private func fit(_ p: Print) -> Float { alike(p, known.print) / known.usual }
    /// Is it closer to you than to the room?
    private func yours(_ p: Print, _ more: Float = 0) -> Bool {
        fit(p) >= max(0.35, 2 * (room.map { alike(p, $0) } ?? 0) - (waits ? 0.3 : 0.5)) + more
    }
    private mutating func learn(_ p: Print) { room = room.map { blend($0, p, 0.15) } ?? p }

    /// Everything passes; is there anybody else?
    private mutating func listen() {
        let now = steps, x = voiced(now - 6, now)
        if voiced(now - 3, now).count < 640 { (soundSince, notYou, theirWord) = (nil, nil, nil) } else if soundSince == nil { soundSince = now - 1 }
        guard x.count >= 16000, let p = print(x) else { return }
        match = alike(p, known.print)
        if yours(p) {
            if room == nil { known.heard(p, fits: match!) }
            (notYou, theirWord) = (nil, nil)
            return
        }
        if fit(p) < 0.35 { learn(p) }
        let first = notYou ?? now
        notYou = first
        // Their words must keep coming for a second, and three seconds together must not sound like you either.
        guard let w = theirWord, now - w >= 3, lastWord - w >= 3, let long = print(voiced(now - 12, now)), fit(long) < 0.35 else { return }
        // A voice that began after a silence never was yours. Otherwise your last word can reach a little into the first of these looks.
        let began = soundSince ?? 0
        stranger = began > first - 8 ? Double(now - began + 1) / 4 : Double(now - first + 6) / 4 - 0.4
        (waits, was, lastOther, mine, line) = (true, false, now, [:], [])
    }

    /// Whose is the step in the middle of the last second and a half?
    private mutating func decide(_ talking: Bool, _ late: Bool) {
        let now = steps, i = now - 3, x = voiced(now - 6, now)
        defer { if now - lastOther > 480 { (waits, soundSince, notYou, theirWord) = (false, nil, nil, nil) } }  // two minutes without them
        guard x.count >= 5600 else { was = false; return }
        guard !late, let p = print(x) else { mine[i] = was; return }
        var yes = yours(p, was ? -0.1 : 0)
        if !yes {  // "stop" is over in half a second
            let y = voiced(i - 1, i + 2)
            if y.count >= 5600, let q = print(y) { yes = yours(q, 0.1) }
        }
        if yes { match = alike(p, known.print) } else if !talking { lastOther = now; if fit(p) < 0.25 { learn(p) } }
        (mine[i], was) = (yes, yes)
    }
}
