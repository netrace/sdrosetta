import Foundation

/// A reader that follows a signal and accumulates its text.
protocol LiveText: AnyObject {
    var mode: String { get }
    var band: (Double, Double) { get }
    var over: Bool { get }
    func push(_ x: [Float]) -> Reading?
}
extension OliviaReader: LiveText {}

/// Modes whose text grows in a single entry, instead of one message per row.
public enum Streamed {
    static let families = ["Olivia", "Contestia", "MFSK", "THOR", "DominoEX", "MT63", "Throb", "PSK63R", "PSK125R", "PSK250R", "PSK500R", "PSK63F", "MIL-188-110A", "STANAG 4539", "PACTOR", "SITOR-A", "SITOR-B", "FreeDV"]
    public static func has(_ m: String) -> Bool { families.contains { m.hasPrefix($0) } }
    /// ADIF mode of a family.
    public static func adif(_ m: String) -> String { m.hasPrefix("FreeDV") ? "DIGITALVOICE" : m.hasPrefix("Olivia") ? "OLIVIA" : m.hasPrefix("Contestia") ? "CONTESTI" : m.hasPrefix("DominoEX") ? "DOMINO" : m.hasPrefix("THOR") ? "THOR" : m.hasPrefix("MT63") ? "MT63" : m.hasPrefix("Throb") ? "THRB" : m.hasPrefix("PSK") ? "PSK" : m.hasPrefix("PACTOR") ? "PAC" : m.hasPrefix("SITOR") ? "TOR" : "MFSK" }
    private static func sign(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "/" }
    /// The text without its last word, if nothing follows it: while a text grows that word may be cut, and a cut callsign often looks like a good one.
    static func closed(_ t: String) -> String { t.last.map(sign) == true ? String(t[..<(t.lastIndex { !sign($0) }.map { t.index(after: $0) } ?? t.startIndex)]) : t }
    /// Who has transmitted, from every "DE callsign", the last one at the end, and how many times each callsign is in the text. A callsign counts only if something received shows
    /// that it is whole: no hole in the reading ("·" one character, " … " nobody knows how much) touches it, and a sign follows it, or an end that was heard (`ended`).
    /// Between "DE" and the callsign at most one "·": alone, or inside the same callsign sent just before. Never " … ": others may have been named in there. Before "DE" a hole does no harm.
    /// With `twice` the callsign must appear at least twice: without error correction one wrong letter makes another, valid but false. The last word then needs nothing after it,
    /// since it only counts if it is the same as one already there.
    public static func heard(_ text: String, ended: Bool = false, twice: Bool = false) -> [(call: String, times: Int)] {
        var c = Array(text.uppercased()); if ended { while let l = c.last, "·… ".contains(l) { c.removeLast() } }      // noise after the end
        var w: [(text: String, whole: Bool, far: Bool)] = [], i = 0, far = false      // `text` with its "·"; `far`: " … " between this word and the one before
        func dot(_ k: Int) -> Bool { c.indices.contains(k) && c[k] == "·" }
        /// " … ", or " […]" in place of a file, touches the word: the space before it was added by the reader. A received one makes two.
        func torn(_ k: Int, _ step: Int) -> Bool { let n = c.indices.contains(k + step) && c[k + step] == "[" ? k + 2 * step : k + step; return c.indices.contains(k) && c[k] == " " && c.indices.contains(n) && c[n] == "…" }
        /// A sign other than a space, read right beside a hole or as the last thing so far, may be a "/" read wrong: it closes nothing until something is read after it.
        func loose(_ k: Int) -> Bool { c.indices.contains(k) && !c[k].isWhitespace && !ended && (k + 1 == c.count || dot(k + 1) || torn(k + 1, 1)) }
        while i < c.count {
            guard sign(c[i]) || dot(i) else { if c[i] == "…" { far = true }; i += 1; continue }
            var j = i; while j < c.count, sign(c[j]) || dot(j) { j += 1 }
            var a = i; let shut = !torn(j, 1) && !loose(j) && (j < c.count || ended || twice), clear = !torn(i - 1, -1)
            // "DE·CALL": the unread character is probably the space
            if j - i > 2, c[i] == "D", c[i + 1] == "E", dot(i + 2) { w.append(("DE", true, far)); far = false; a = i + 2 }
            let s = String(c[a..<j]); w.append((s, clear && shut && !s.contains("·"), far)); i = j; far = false
        }
        /// The same callsign with one character unread, which may also be nothing.
        func same(_ s: String, _ call: String) -> Bool { let p = s.split(separator: "·", omittingEmptySubsequences: false); return p.count == 2 && (s.count == call.count || s.count == call.count + 1) && call.hasPrefix(p[0]) && call.hasSuffix(p[1]) }
        var out: [(call: String, times: Int)] = []
        for k in w.indices where w[k].text == "DE" || w[k].text.hasSuffix("·DE") {
            var n = k + 1; guard n < w.count, !w[n].far else { continue }
            if w[n].text.contains("·") {
                let s = w[n].text; n += 1
                guard n < w.count, !w[n].far, w[n].whole, s == "·" || same(s, w[n].text) else { continue }
            }
            guard w[n].whole, SpokenCalls.sent(w[n].text) else { continue }
            let s = w[n].text, times = w.filter { $0.whole && $0.text == s }.count; out.removeAll { $0.call == s }
            if !twice || times > 1 { out.append((s, times)) }
        }
        return out
    }
    /// Modes whose own reader says who transmits (SITOR-B has only the recogniser's text for that).
    public static func reports(_ m: String) -> Bool { has(m) && !m.hasPrefix("SITOR") }
    static func sender(_ t: String, ended: Bool = false, twice: Bool = false) -> String? { heard(t, ended: ended, twice: twice).last?.call }
    static func clean(_ c: Int) -> String { c == 13 ? "" : c == 10 ? "\n" : c >= 32 && c < 127 || c > 160 && c < 256 ? String(UnicodeScalar(UInt32(c))!) : "" }
}

/// Whether the station closed its last word with a sign that is not in the text: the end of a line or of the transmission. Idle is no such sign, however long: whoever types pauses inside
/// words too, and a signal lost during a pause looks the same as one that has finished.
struct Closing {
    private(set) var ended = false
    private var lost = false                   // something was not read after the last letter
    /// `c`: code received; nil, one or more could not be read.
    mutating func push(_ c: Int?) {
        guard let c else { lost = lost || !ended; return }
        if c == 4 || c == 13 { ended = !lost } else if c < 256, !Streamed.clean(c).isEmpty { ended = false; lost = false }
    }
}

/// Convolutional code (K=7) read in pieces: a bit of the past is decoded again and the bits far from the end are kept.
struct ConvStream {
    /// Below this, in units of the strength of the received bits, a bit is not sure (`Stanag.margins`). At 0.5 a loud crash of static still changed a letter now and then; from 1 up right letters go in fading signals.
    private static let least: Float = 0.75
    private var s: [Float] = [], begun = false, level: Float = 0, marks: Bool
    /// `marks`: say also which bits are not sure.
    init(marks: Bool = true) { self.marks = marks }
    /// New certain bits and quality of the stretch; with `end` all of them come out. `blank`: that bit is not sure, as where the signal was lost and just before: the code made it up.
    mutating func push(_ x: [Float], end: Bool = false) -> (bits: [UInt8], fit: Float, blank: [Bool]) {
        s += x; let head = begun ? 80 : 0, tail = end ? 0 : 50
        guard s.count / 2 > max(head + tail + 40, end ? 0 : tail + 80) else { return ([], 1, []) }
        let n = s.count / 2, v = Stanag.viterbi(Array(s[..<(2 * n)])); guard !v.bits.isEmpty else { return ([], 1, []) }
        let out = Array(v.bits[head..<(n - tail)])
        guard marks else { s.removeFirst(2 * max(0, n - tail - 80)); begun = true; return (out, v.fit, []) }
        let now = s.reduce(0) { $0 + abs($1) } / Float(s.count); level = level == 0 ? now : max(0.9 * level + 0.1 * now, now)
        let sure = Stanag.margins(Array(s[..<(2 * n)])), blank = (head..<(n - tail)).map { sure[$0] < Self.least * level }
        s.removeFirst(2 * max(0, n - tail - 80)); begun = true
        return (out, v.fit, blank)
    }
}
/// Bits → letters with the MFSK alphabet: a code ends when a one arrives after two zeros. "·": a letter that is not sure; "··": two or more, however many, also across two calls.
/// Unsure bits may hide the end of a code: a stretch longer than any code is more than one letter.
struct MfskText {
    private var reg = 1, hole = false, dots = 0, size = 1       // `dots`: marks written since the last letter; `size`: bits of the code so far
    private(set) var closing = Closing()
    mutating func push(_ bits: [UInt8], blank: [Bool] = []) -> (text: String, good: Int, bad: Int) {
        var t = "", good = 0, bad = 0
        for (i, b) in bits.enumerated() {
            reg = (reg << 1 | Int(b)) & 0xFFFFFF; size += 1; if !blank.isEmpty, blank[i] { hole = true }
            if reg & 7 == 1 {
                let c = hole ? nil : Varicode.fromMfsk[reg >> 1], many = size - 1 > Varicode.longest; reg = 1; size = 1; hole = false
                closing.push(c)
                if let c { good += 1; let s = c < 256 ? Streamed.clean(c) : ""; if !s.isEmpty { dots = 0; t += s } }
                else { bad += 1; if !blank.isEmpty { let n = min(2, dots + (many ? 2 : 1)); t += String(repeating: "·", count: n - dots); dots = n } }
            }
        }
        return (t, good, bad)
    }
    mutating func reset() { reg = 1; size = 1; dots = 0; closing.push(nil) }
}
