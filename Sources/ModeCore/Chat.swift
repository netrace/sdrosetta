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
    /// Who has transmitted, from every "DE callsign", the last one at the end, and how many times each callsign is in the text. Only whole callsigns count: neither the last word
    /// while nothing follows it (`ended`: the station had finished it) nor one that touches a hole in the reading ("·", " … "). Between "DE" and the callsign there must be no hole:
    /// others may have been named in there. Before "DE" there may be one: the callsign is whole all the same.
    /// With `twice` the callsign must appear at least twice: without error correction one wrong letter makes another, valid but false. The last word then needs nothing after it,
    /// since it only counts if it is the same as one already there.
    public static func heard(_ text: String, ended: Bool = false, twice: Bool = false) -> [(call: String, times: Int)] {
        var t = text.uppercased(); if ended || twice { while t.hasSuffix(" … ") { t.removeLast(3) } } else { t = closed(t) }
        let c = Array(t); var w: [(text: String, whole: Bool, gap: Bool)] = [], i = 0, gap = false       // `gap`: a hole between this word and the one before
        func hole(_ k: Int, _ step: Int) -> Bool { c.indices.contains(k) && ("·…".contains(c[k]) || c[k] == " " && c.indices.contains(k + step) && c[k + step] == "…") }
        while i < c.count {
            guard sign(c[i]) else { if "·…".contains(c[i]) { gap = true }; i += 1; continue }
            var j = i; while j < c.count, sign(c[j]) { j += 1 }
            w.append((String(c[i..<j]), !hole(i - 1, -1) && !hole(j, 1), gap)); i = j; gap = false
        }
        var out: [(call: String, times: Int)] = []
        for k in w.indices.dropFirst() where w[k - 1].text == "DE" && w[k].whole && !w[k].gap && SpokenCalls.valid(w[k].text) {
            let s = w[k].text, n = w.filter { $0.whole && $0.text == s }.count; out.removeAll { $0.call == s }
            if !twice || n > 1 { out.append((s, n)) }
        }
        return out
    }
    /// Modes whose own reader says who transmits (SITOR-B has only the recogniser's text for that).
    public static func reports(_ m: String) -> Bool { has(m) && !m.hasPrefix("SITOR") }
    static func sender(_ t: String, ended: Bool = false, twice: Bool = false) -> String? { heard(t, ended: ended, twice: twice).last?.call }
    /// Codes sent while there is nothing to write: after them a word is over, if nothing else comes.
    static func idle(_ c: Int) -> Bool { c > 255 || [0, 2, 4, 10, 13].contains(c) }
    static func clean(_ c: Int) -> String { c == 13 ? "" : c == 10 ? "\n" : c >= 32 && c < 127 || c > 160 && c < 256 ? String(UnicodeScalar(UInt32(c))!) : "" }
}

/// When a station has finished its last word although no other sign follows: the transmission is over, or it has gone on for a while with nothing to write.
/// Not at the first idle: whoever types by hand pauses inside words too.
struct Rest {
    static let pause = 5.0
    private var size = -1, since = 0.0
    private(set) var ended = false
    /// `now` in seconds of audio, `size` of the text. True when it has just become so.
    mutating func push(_ size: Int, idle: Bool, over: Bool = false, now: Double) -> Bool {
        if size != self.size { self.size = size; since = now }
        let was = ended; ended = size > 0 && idle && (over || now - since >= Self.pause); return ended && !was
    }
}

/// Convolutional code (K=7) read in pieces: a bit of the past is decoded again and the bits far from the end are kept.
struct ConvStream {
    private var s: [Float] = [], begun = false
    init() {}
    /// New certain bits and quality of the stretch; with `end` all of them come out.
    mutating func push(_ x: [Float], end: Bool = false) -> (bits: [UInt8], fit: Float) {
        s += x; let head = begun ? 80 : 0, tail = end ? 0 : 50
        guard s.count / 2 > max(head + tail + 40, end ? 0 : tail + 80) else { return ([], 1) }
        let n = s.count / 2, v = Stanag.viterbi(Array(s[..<(2 * n)])); guard !v.bits.isEmpty else { return ([], 1) }
        let out = Array(v.bits[head..<(n - tail)]); s.removeFirst(2 * max(0, n - tail - 80)); begun = true
        return (out, v.fit)
    }
}
/// Bits → letters with the MFSK alphabet: a code ends when a one arrives after two zeros.
struct MfskText {
    private var reg = 1
    private(set) var idle = false              // the last code read was no letter
    mutating func push(_ bits: [UInt8], secondary: Bool = false) -> (text: String, good: Int, bad: Int) {
        var t = "", good = 0, bad = 0
        for b in bits {
            reg = (reg << 1 | Int(b)) & 0xFFFFFF; if [0, 0xFFFF].contains(reg & 0xFFFF) { idle = true }
            if reg & 7 == 1 {
                let c = Varicode.fromMfsk[reg >> 1]; reg = 1
                if let c { idle = Streamed.idle(c); good += 1; if c < 256 { t += Streamed.clean(c) } } else { bad += 1 }
            }
        }
        return (t, good, bad)
    }
    mutating func reset() { reg = 1 }
}
