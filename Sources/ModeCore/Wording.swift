import Foundation

/// Tells text written by someone from what a decoder pulls out of the noise.
/// Each letter carries a score: how much more likely it is after the previous one in a text than among random bits.
/// Then stretches of text are separated from stretches of garbage; changing one's mind has a cost, so an isolated error does not break the text.
struct Wording {
    /// Where the letter comes from: used to know how often chance produces it.
    enum Alphabet { case mfsk, domino }
    struct Glyph { var c: Int, d: Float }                        // c: code; 256 and above secondary alphabet; -1 non-existent code
    private var tail: [Glyph] = [], fixed = "", inText = false, last = -2, same = 0
    private var closing = Closing()                               // up to where `tail` begins
    private let chance: [Float]
    static let turn: Float = 8                                   // price for going from garbage to text and vice versa

    init(_ a: Alphabet) { chance = a == .mfsk ? Self.mfsk : Self.domino }

    // MARK: probability
    // chance: equally likely bits for MFSK, sixteen equally likely groups for DominoEX
    private static let mfsk: [Float] = ((0..<512).map { c in
        let v = c < 256 ? Varicode.mfsk[c] : (288..<288 + Varicode.thor.count).contains(c) ? Varicode.thor[c - 288] : 0
        return v == 0 ? 0 : pow(2, -Float(Int.bitWidth - v.leadingZeroBitCount)) }).map { max(1e-7, $0) }
    private static let domino: [Float] = Varicode.domino.map { v in v & 0x88 == 0x88 ? 1 / 4096.0 : v & 0x80 != 0 ? 1 / 256.0 : 1 / 16.0 }
    /// lower case, capitals, digits, spaces, punctuation, other
    private static func kind(_ c: Int) -> Int { c >= 97 && c <= 122 ? 0 : c >= 65 && c <= 90 ? 1 : c >= 48 && c <= 57 ? 2 : c == 32 || c == 10 || c == 13 ? 3 : c > 32 && c < 127 ? 4 : 5 }
    private static let next: [[Float]] = [[0.80, 0.01, 0.01, 0.14, 0.035, 0.005], [0.10, 0.55, 0.14, 0.17, 0.035, 0.005], [0.03, 0.22, 0.35, 0.32, 0.075, 0.005],
                                          [0.36, 0.32, 0.15, 0.09, 0.075, 0.005], [0.15, 0.15, 0.15, 0.45, 0.095, 0.005], [0.30, 0.20, 0.10, 0.20, 0.10, 0.10]]
    private static let share: [Float] = {
        var p = [Float](repeating: 1 / 130.0, count: 256)
        let f: [Float] = [8.5, 1.4, 3.4, 4.3, 12, 1.8, 1.9, 4, 7.5, 0.4, 1.4, 4.2, 2.6, 7, 8.2, 2.2, 0.6, 6.3, 6, 8, 2.7, 1.2, 1.7, 0.5, 1.5, 0.6]
        for i in 0..<26 { p[97 + i] = f[i] / 100; p[65 + i] = (f[i] + 2) / 152 }
        for i in 48..<58 { p[i] = 0.1 }
        for i in 33..<127 where kind(i) == 4 { p[i] = 0.01 }
        for (c, v) in [(".", 0.25), (",", 0.15), ("?", 0.08), ("!", 0.05), ("/", 0.08), ("-", 0.08), ("'", 0.06), (":", 0.05), ("=", 0.04), ("(", 0.02), (")", 0.02), ("*", 0.02)] as [(Character, Float)] { p[Int(c.asciiValue!)] = v }
        p[32] = 0.84; p[10] = 0.08; p[13] = 0.08
        return p
    }()
    /// Score of `c` after `b`, in natural logarithms.
    func score(_ c: Int, after b: Int, same: Int = 0) -> Float {
        if c < 0 { return -4 }
        if c == 0 || c == 2 || c == 4 || c == 256 { return 0.5 }                                      // idle, start and end of transmission
        if c > 255 { return log((b > 255 ? 0.5 : 0.004) / 95 / chance[c]) }
        if c == b, same > 1 { return -1.5 }                                                           // rows of identical signs: idle, or a regular disturbance
        let k = b < 0 || b > 255 ? 3 : Self.kind(b)
        return max(-7, log((b > 255 ? 0.05 : 1) * Self.next[k][Self.kind(c)] * Self.share[c] / chance[c]))
    }
    /// How likely a letter is in a text, regardless of what precedes it (for DominoEX path reading).
    static let prior: [Float] = (0..<512).map { c in
        if c == 0 || c == 256 { return log(0.01) }
        if c > 255 { return log(0.01 / 95) }
        let w: [Float] = [0.40, 0.23, 0.12, 0.19, 0.05, 0.01]
        return log(w[kind(c)] * share[c])
    }

    // MARK: text
    /// `bonus`: how much the signal itself assures that the letter is good.
    mutating func add(_ c: Int, bonus: Float = 0) { tail.append(Glyph(c: c, d: score(c, after: last, same: same) + bonus)); same = c == last ? same + 1 : 1; if c >= 0 { last = c }; if tail.count > 500 { freeze() } }
    /// A new transmission: what follows must prove from scratch that it is text.
    /// If the one before had not said that it was finished, something may be missing in between.
    mutating func pause() { freeze(all: true); inText = false; last = -2; if !closing.ended, !fixed.isEmpty, !fixed.hasSuffix("… ") { fixed += " … " } }
    private func paths() -> [Bool] {
        var a: Float = inText ? 0 : -Self.turn, b: Float = inText ? -Self.turn : 0, back: [(Bool, Bool)] = []          // a text, b garbage
        for (i, g) in tail.enumerated() {
            // after the end-of-transmission mark start from scratch
            if i > 1, tail[i - 1].c == 13, tail[i - 2].c == 4 { b = max(a, b); a = b - Self.turn; back.append((b - Self.turn > a, true)); a += g.d; continue }
            let stayA = a >= b - Self.turn, stayB = b >= a - Self.turn
            back.append((stayA, !stayB)); (a, b) = ((stayA ? a : b - Self.turn) + g.d, stayB ? b : a - Self.turn)
        }
        var s = a > b, o = [Bool](repeating: false, count: tail.count)
        for i in tail.indices.reversed() { o[i] = s; s = s ? back[i].0 : back[i].1 }
        return o
    }
    private func write(_ g: ArraySlice<Glyph>, _ ok: ArraySlice<Bool>, _ t: inout String) {
        for i in g.indices { if ok[i] { if g[i].c >= 0, g[i].c < 256 { t += Streamed.clean(g[i].c) } else if g[i].c < 0, !t.isEmpty, !t.hasSuffix("··"), !t.hasSuffix("… ") { t += "·" } } else if i > g.startIndex ? ok[i - 1] : inText { if !t.isEmpty, !t.hasSuffix("… ") { t += " … " } } }
    }
    private mutating func freeze(all: Bool = false) {
        guard !tail.isEmpty else { return }
        let ok = paths()
        let n = all ? tail.count : tail.count - 200; write(tail[..<n], ok[..<n], &fixed); close(tail[..<n], ok[..<n], &closing); inText = ok[n - 1]; tail.removeFirst(n)
    }
    /// Good text so far.
    var text: String {
        var t = fixed; write(tail[...], paths()[...], &t)
        while t.hasSuffix(" … ") || t.hasSuffix("·") { t.removeLast(t.hasSuffix("·") ? 1 : 3) }
        return t
    }
    private func close(_ g: ArraySlice<Glyph>, _ ok: ArraySlice<Bool>, _ c: inout Closing) { for i in g.indices { c.push(ok[i] && g[i].c >= 0 ? g[i].c : nil) } }
    /// The station closed its last word, with a sign that the text does not show.
    var ended: Bool { var c = closing; close(tail[...], paths()[...], &c); return c.ended }
    /// Is the last thing heard text?
    var good: Bool { tail.isEmpty ? inText : paths().last! }
    /// Score of the best stretch of text.
    static func weigh(_ c: [(Int, Float)], _ a: Alphabet) -> Float {
        let w = Wording(a); var b = -2, same = 0, run: Float = 0, top: Float = 0
        for (x, bonus) in c { run = max(0, run + w.score(x, after: b, same: same) + bonus); same = x == b ? same + 1 : 1; if x >= 0 { b = x }; top = max(top, run) }
        return top
    }
}
