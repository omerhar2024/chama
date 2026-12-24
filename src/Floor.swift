// Who has the floor while Chama talks. A noise or an "OK" doesn't take it; your words do, at once. What you then
// didn't hear is kept: Claude is told, and if your words asked for nothing, Chama goes on from there by itself.
import Foundation

final class Floor {
    private let voice: Voice
    /// The part of its answer you didn't hear, and whether you wanted it to stop.
    private(set) var missed: (text: String, at: Date, stopped: Bool)?
    /// When your words last broke in.
    private(set) var taken = Date.distantPast
    var noted: (String, [String: Any]) -> Void = { _, _ in }
    private var loud = 0, holds = 0, again = 0, fooled = false, soundAt = Date.distantPast, passing = ""

    init(_ voice: Voice) { self.voice = voice }

    func changed(talking: Bool) { if talking { (fooled, loud) = (false, 0) } }

    /// How loud the microphone is, 24 times a second. Your voice over its own: its own leaves at most 0.27 there (measured).
    func sound(_ level: Float) {
        if level > 0.3 { soundAt = Date() }
        loud = voice.speaking && level > 0.45 ? loud + 1 : 0
        guard loud == 4, !fooled else { return }
        voice.hold()
        holds += 1
        let mine = holds
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in  // words would mostly have come by now
            guard let self, mine == holds, voice.held else { return }
            fooled = true  // only a noise: in this answer the next one no longer makes it pause, words still do
            voice.release()
        }
    }

    /// New words. False: they don't take the floor and need no answer. *asking*: it waits for your yes, so an "OK" counts.
    func takes(_ words: String, asking: Bool) -> Bool {
        guard voice.speaking else { passing = ""; return true }
        let faint = Date().timeIntervalSince(soundAt) > 2.5  // its own voice, misheard, or somebody far away
        let answer = asking || voice.asks
        if !answer, Rules.isNod(words) || faint && Rules.isScrap(words) {
            passing = words
            voice.release()
            return false
        }
        passing = ""
        breakOff(words)
        if answer { missed = nil }  // you heard enough of the question to answer it
        return true
    }
    func passes(_ words: String) -> Bool { !passing.isEmpty && Rules.same(passing, words) }

    /// "Stop", one tap or Esc: silent, and it stays silent.
    func silence(_ why: String) {
        if voice.speaking { breakOff(why) }
        missed?.stopped = true
    }

    private func breakOff(_ why: String) {
        taken = Date()
        let left = voice.stop()
        missed = left.isEmpty ? nil : (left, taken, false)
        if !left.isEmpty { noted("cut off", ["by": why, "not heard": left]) }
    }

    /// For Claude, with your next words.
    var unheard: String { missed.map { Date().timeIntervalSince($0.at) < 120 ? $0.text : "" } ?? "" }
    /// To go on with, once: your words asked for nothing. Three times in one answer at most: then the room is too loud for it.
    func rest() -> String? {
        guard let m = missed, !m.stopped, again < 3, Date().timeIntervalSince(m.at) < 60 else { return nil }
        (missed, again) = (nil, again + 1)
        noted("went on", ["text": m.text])
        return m.text
    }
    /// The first sentence of an answer that is still being written. It sounds already.
    private var first: (text: String, at: Date)?
    func begins(_ text: String) { answered(); first = (text, Date()) }
    /// All of it is there: what is left to say. Nil if that is nothing, or if you broke in meanwhile: then you missed the rest too.
    func ends(_ text: String) -> String? {
        guard let f = first, text.hasPrefix(f.text) else { answered(); return text }
        let rest = text.dropFirst(f.text.count).trimmingCharacters(in: .whitespacesAndNewlines)
        first = nil
        guard !rest.isEmpty, taken > f.at else { return rest.isEmpty ? nil : rest }
        missed = ([missed?.text, rest].compactMap { $0 }.joined(separator: " "), missed?.at ?? Date(), missed?.stopped ?? false)
        return nil
    }
    /// Claude has answered, knowing what you missed.
    func answered() { (missed, again, first) = (nil, 0, nil) }
}
