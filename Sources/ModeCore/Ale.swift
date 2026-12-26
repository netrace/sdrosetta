import Foundation

/// Second-generation ALE (MIL-STD-188-141): 8 tones at 125 baud, 24-bit words in Golay (24,12) sent three times.
/// Works continuously and does not wait for the recogniser: a call can last less than one window.
final class AleDecoder {
    struct Word { var kind: Int, text: [UInt8], errors: Int, fit: Float }
    static let kinds = ["DATA", "THRU", "TO", "TWAS", "FROM", "TIS", "CMD", "REP"]
    static let step = 16, perWord = 196                 // a quarter of a symbol; 49 symbols
    private static let offsets = [-80.0, -40, 0, 40, 80]
    /// tone → three bits, the first one sent is the highest
    static let gray = [0, 1, 3, 2, 6, 7, 5, 4]

    // MARK: Golay
    static func golay(_ d: Int) -> Int {
        var r = d << 11; for b in stride(from: 22, through: 11, by: -1) where r >> b & 1 == 1 { r ^= 0xAE3 << (b - 11) }
        let c = d << 11 | r; return c << 1 | (c.nonzeroBitCount & 1)
    }
    /// syndrome → correctable errors (three at most)
    private static let fix: [Int32] = {
        var t = [Int32](repeating: -1, count: 4096); t[0] = 0
        func put(_ e: Int) { let s = (golay(e >> 12) ^ e) & 0xFFF; if t[s] < 0 { t[s] = Int32(e) } }
        for a in 0..<24 { put(1 << a) }
        for a in 0..<24 { for b in 0..<a { put(1 << a | 1 << b) } }
        for a in 0..<24 { for b in 0..<a { for c in 0..<b { put(1 << a | 1 << b | 1 << c) } } }
        return t
    }()
    static func correct(_ w: Int) -> (data: Int, errors: Int)? {
        let e = fix[(golay(w >> 12) ^ w) & 0xFFF]; return e < 0 ? nil : ((w ^ Int(e)) >> 12, Int(e).nonzeroBitCount)
    }
    /// The 49 transmitted bits of a word (for the tests).
    static func encode(_ kind: Int, _ s: String) -> [Int] {
        var w = kind; for c in s.utf8 { w = w << 7 | Int(c) }
        let a = golay(w >> 12), b = golay(w & 0xFFF) ^ 0xFFF
        return (0..<24).flatMap { [a >> (23 - $0) & 1, b >> (23 - $0) & 1] } + [0]
    }

    // MARK: Listening
    private var buf: [Float] = [], base = 0                         // base: absolute sample of buf[0]
    private var soft: [[[Float]]] = [[[Float]]](repeating: [], count: 5), at0 = 0   // per offset, one value every quarter of a symbol
    private var next = 0, lock: (t: Int, o: Int)?, words: [Word] = [], since = 0, lastAt = 0, id = 6_000_000, off = 0.0
    private(set) var heard = -99.0                                   // time of the last word read

    /// Soft bits of a symbol starting at `p`.
    private func bits(_ p: Int, _ off: Double) -> [Float] {
        var e = [Float](repeating: 0, count: 8), s: Float = 1e-12
        for t in 0..<8 {
            let w = 2 * Double.pi * (750 + 250 * Double(t) + off) / FS, d = C(re: Float(cos(w)), im: Float(sin(w))); var r = C(re: 1, im: 0), a: Float = 0, b: Float = 0
            for k in p..<p + 64 { a += buf[k] * r.re; b += buf[k] * r.im; r = r * d }
            e[t] = (a * a + b * b).squareRoot(); s += e[t]
        }
        return [2, 1, 0].map { b in
            var one: Float = 0, zero: Float = 0
            for t in 0..<8 { if Self.gray[t] >> b & 1 == 1 { one = max(one, e[t]) } else { zero = max(zero, e[t]) } }
            return (one - zero) / s
        }
    }
    /// The word starting at quarter symbol `t`.
    private func word(_ t: Int, _ o: Int) -> Word? {
        let k = t - at0; guard k >= 0, k + Self.perWord <= soft[o].count else { return nil }
        var a = 0, b = 0, agree: Float = 0, all: Float = 1e-9
        for i in 0..<48 {
            var s: Float = 0
            for c in 0..<3 { let n = i + 49 * c, v = soft[o][k + 4 * (n / 3)][n % 3]; s += v; all += abs(v) }
            agree += abs(s)
            if i & 1 == 0 { a = a << 1 | (s > 0 ? 1 : 0) } else { b = b << 1 | (s > 0 ? 1 : 0) }
        }
        guard let x = Self.correct(a), let y = Self.correct(b ^ 0xFFF) else { return nil }
        let w = x.data << 12 | y.data, t = [w >> 14 & 127, w >> 7 & 127, w & 127].map { UInt8($0) }
        return Word(kind: w >> 21, text: t, errors: x.errors + y.errors, fit: agree / all)
    }
    private static func address(_ c: UInt8) -> Bool { c >= 48 && c <= 57 || c >= 65 && c <= 90 || c == 64 || c == 63 }
    /// Possible content for that type of word.
    private static func sane(_ w: Word) -> Bool {
        switch w.kind { case 6: true; case 0, 7: w.text.allSatisfy { $0 >= 32 && $0 < 96 }; default: w.text.allSatisfy(address) && w.text[0] != 64 }
    }

    /// `x` ends at time `now` (seconds).
    func push(_ x: [Float], now: Double) -> [Reading] {
        if buf.isEmpty { base = Int((now * FS).rounded()) - x.count; at0 = 0; base0 = base }
        buf += x
        let from = at0 + soft[0].count, to = (base + buf.count - 64 - base0) / Self.step
        if to > from {
            for o in 0..<5 { for t in from..<to { soft[o].append(bits(base0 + t * Self.step - base, Self.offsets[o])) } }
        }
        let used = base0 + to * Self.step - base; if used > 0, used < buf.count { buf.removeFirst(used); base += used }
        var out: [Reading] = []
        // the word after must be seen too, so as not to trust chance
        let end = at0 + soft[0].count - 2 * Self.perWord - 8
        while next < end {
            if let l = lock {
                if next < l.t { next = l.t }
                guard next < end else { break }
                var best: (Word, Int)?
                for d in -2...2 { if let w = word(next + d, l.o), Self.sane(w), w.errors <= 5, w.fit > (w.errors <= 2 ? 0.66 : 0.72) + (w.kind == 6 ? 0.08 : 0), w.fit > (best?.0.fit ?? 0) + (d == 0 ? -0.01 : 0) { best = (w, next + d) } }
                if let (w, t) = best { take(w, t); lock = (t + Self.perWord, l.o); next = t + Self.perWord; if let r = reading(false) { out.append(r) } }
                else if next - lastAt > 2 * Self.perWord { lock = nil; if let r = reading(true) { out.append(r) }; words = [] }
                else { next += Self.perWord; lock = (next, l.o) }
                continue
            }
            var best: (Word, Int, Int)?
            for o in 0..<5 { if let w = word(next, o), w.errors <= 2, w.fit > 0.7, Self.sane(w), w.fit > best?.0.fit ?? 0 { best = (w, next, o) } }
            if best != nil {
                // out-of-step copies and shifted tones give apparent words: within the span of one word the clearest one that has a follow-up wins
                // (the code is almost cyclic: a repeated and rotated word looks like another word, but the following ones do not)
                var top: (w: Word, t: Int, o: Int, run: Int)?
                for t in next..<min(next + Self.perWord, end) { for o in 0..<5 {
                    guard let w = word(t, o), w.errors <= 2, w.fit > max(0.7, (top?.w.fit ?? 0) - 0.12), Self.sane(w) else { continue }
                    var run = 0; while run < 5, (-1...1).contains(where: { d in word(t + (run + 1) * Self.perWord + d, o).map { Self.sane($0) && $0.errors <= 4 && $0.fit > 0.65 } ?? false }) { run += 1 }
                    if run > 0, top == nil || run > top!.run || run == top!.run && w.fit > top!.w.fit { top = (w, t, o, run) }
                } }
                if let p = top {
                    if p.w.kind == 6, p.w.fit < 0.9 { next += 1; continue }       // the CMD type accepts any content
                    words = []; since = p.t; id += 1; off = Self.offsets[p.o]; lock = (p.t, p.o); lastAt = p.t; next = p.t; continue
                }
            }
            next += 1
        }
        let drop = next - 8 - at0
        if drop > 2000 { for o in 0..<5 { soft[o].removeFirst(drop) }; at0 += drop }
        return out
    }
    private var base0 = 0
    private func take(_ w: Word, _ t: Int) { words.append(w); lastAt = t; heard = (Double(base0) + Double(t) * Double(Self.step)) / FS }

    /// From words to the call: who calls whom, and any text.
    static func compose(_ w: [Word]) -> (text: String, from: String?, to: String?)? {
        var items: [(kind: Int, bytes: [UInt8])] = []
        for x in w {
            if x.kind == 0 || x.kind == 7, !items.isEmpty { items[items.count - 1].bytes += x.text } else { items.append((x.kind, x.text)) }
        }
        func str(_ b: [UInt8]) -> String { String(decoding: b, as: UTF8.self).replacingOccurrences(of: "@", with: "").trimmingCharacters(in: .whitespaces) }
        /// the most repeated one: an address cut in half must not win
        func pick(_ k: [Int]) -> [String] {
            var n: [String: Int] = [:], order: [String] = []
            for i in items where k.contains(i.kind) { let s = str(i.bytes); if !s.isEmpty { if n[s] == nil { order.append(s) }; n[s, default: 0] += 1 } }
            return order.filter { a in !order.contains { $0 != a && $0.hasPrefix(a) && n[$0]! >= n[a]! } }
        }
        let to = pick([2]) + pick([1]).filter { !pick([2]).contains($0) }, from = pick([5, 3, 4])
        var notes: [String] = []
        for i in items where i.kind == 6 {
            let f = i.bytes[0]
            // plain message: it already starts in the command word
            let s = f >= 32 && f < 96 ? "AMD: " + str(i.bytes) : f == 97 ? "LQA" : "CMD " + String(UnicodeScalar(max(33, min(126, f))))
            if !notes.contains(s) { notes.append(s) }
        }
        guard !to.isEmpty || !from.isEmpty || !notes.isEmpty else { return nil }
        var t = to.isEmpty ? (from.isEmpty ? "" : "SOUNDING " + from[0]) : "TO " + to.joined(separator: ", ") + (from.isEmpty ? "" : " DE " + from[0])
        for n in notes { t += (t.isEmpty ? "" : " · ") + n }
        return (t, from.first, to.first)
    }
    private var sent = ""
    private func reading(_ done: Bool) -> Reading? {
        guard let c = Self.compose(words), done || c.text != sent else { return nil }
        sent = done ? "" : c.text
        var r = Reading(id: id, mode: "ALE 2G", start: (Double(base0) + Double(since * Self.step)) / FS, freq: 1625 + off, snr: nil, text: c.text, from: c.from, to: c.to, grid: nil)
        r.done = done; return r
    }
}

public enum AleBench {
    public static func make(_ words: [(Int, String)]) -> [Int] {
        let bits = words.flatMap { let w = AleDecoder.encode($0.0, $0.1); return w + w + w }, inv = [0, 1, 3, 2, 7, 6, 4, 5]
        return stride(from: 0, to: bits.count, by: 3).map { inv[bits[$0] * 4 + bits[$0 + 1] * 2 + bits[$0 + 2]] }
    }
    public static func check() -> Bool { AleDecoder.golay(0x800) & 0xFFF == 0xAE3 && AleDecoder.golay(0x400) & 0xFFF == 0xF92 && AleDecoder.golay(0x200) & 0xFFF == 0xD2B }
}
