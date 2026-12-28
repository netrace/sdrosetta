import Foundation

/// SITOR-B and NAVTEX (ITU-R M.476/M.540): 100 baud, 170 Hz shift, 4-of-7 code. Every character is sent twice, the second time 35 bits later.
/// The recogniser reads 10 s at a time and only strong signals; this one follows the signal and adds up the two copies before deciding, so it also reads the weak ones.
/// A character that remains in doubt is written `*`, as NAVTEX receivers do.
final class SitorBReader: LiveText {
    static let name = "SITOR-B / NAVTEX"
    static func handles(_ m: String) -> Bool { m == name }
    let mode = SitorBReader.name
    var band: (Double, Double) { (f - shift / 2 - 50, f + shift / 2 + 50) }
    var over: Bool { lost > 30 }
    /// Locked on to the rhythm of the characters, with something readable coming out.
    var synced: Bool { pos >= 0 && shown }

    // steps of 1.25 ms: 8 per bit, 112 per pair of characters (one new, one repeated), 280 between the two copies
    private static let bit = 8, pair = 112, echo = 280, hop = 10, long = 80
    private let id: Int, f: Double, shift: Double, start: Double
    private var raw: [Float] = [], means: [(Float, Float)] = [], d: [Float] = [], base = 0
    private var pos = -1, up = true, weak = 0, lost = 0.0, figures = false, odd = 0, text = "", good = 0, all = 0, shown = false, gap = false, kinds = Set<Int>()

    init(_ h: Hit, id: Int, audio: [Float], now: Int) { self.id = id; f = h.center; shift = 170; start = Double(now - audio.count) / FS; raw = audio }

    func push(_ x: [Float]) -> Reading? {
        raw += x; let was = text
        // one second at a time: each tone is measured against its own average, which cancels fading and fixed carriers
        while raw.count >= Int(FS) + Self.long {
            let y = Array(raw[..<(Int(FS) + Self.long)]); raw.removeFirst(Int(FS))
            let w = [Float](repeating: 1 / Float(Self.long), count: Self.long)
            let a = baseband(y, f + shift / 2, w, step: Self.hop).map { $0.re * $0.re + $0.im * $0.im }, b = baseband(y, f - shift / 2, w, step: Self.hop).map { $0.re * $0.re + $0.im * $0.im }
            let n = min(a.count, b.count); guard n > 0 else { continue }
            means.append((a.reduce(0, +) / Float(n), b.reduce(0, +) / Float(n))); if means.count > 3 { means.removeFirst() }
            let m = Float(means.count), ma = max(1e-12, means.reduce(0) { $0 + $1.0 } / m), mb = max(1e-12, means.reduce(0) { $0 + $1.1 } / m)
            for i in 0..<n { d.append(max(-3, min(3, a[i] / ma - b[i] / mb))) }
            if (base + d.count) / 800 % 2 == 0 { advance() }
        }
        if d.count > 32000 { let k = d.count - 24000; d.removeFirst(k); base += k }
        guard text != was, shown else { return nil }
        // doubts at the very end are the signal fading out: they come back if other letters follow
        var said = text.trimmingCharacters(in: .whitespacesAndNewlines); while said.hasSuffix("*") || said.hasSuffix(" ") { said.removeLast() }
        var r = Reading(id: id, mode: mode, start: start, freq: f, snr: nil, text: said, from: nil, to: nil, grid: nil)
        r.checked = good * 10 >= all * 8; r.detail = "due copie di ogni lettera confrontate"; r.done = false; return r
    }

    /// The seven bits of a character, sum of its two copies.
    private func seven(_ p: Int) -> [Float] { (0..<7).map { j in let i = p - base + j * Self.bit; return (d[i] + d[i + Self.echo]) * (up ? 1 : -1) } }
    /// The two copies are both clear but different: between one line and the next some transmitters fill in with signs that are not text.
    private func apart(_ p: Int) -> Bool {
        func one(_ q: Int) -> Int? {
            let v = (0..<7).map { d[q - base + $0 * Self.bit] * (up ? 1 : -1) }, o = (0..<7).sorted { v[$0] > v[$1] }
            return v[o[3]] - v[o[4]] > 1.2 ? o[..<4].reduce(0) { $0 | 1 << $1 } : nil
        }
        guard let a = one(p), let b = one(p + Self.echo) else { return false }; return a != b
    }
    /// How much the characters found with this start look like valid ones: any four bits of seven are.
    private func score(_ from: Int, _ up: Bool, _ end: Int) -> Float {
        var p = from, s: Float = 0, n: Float = 0
        while p + Self.echo + 7 * Self.bit <= end {
            var v = (Float(0), Float(0), Float(0), Float(0), Float(0), Float(0), Float(0)), tot: Float = 0
            withUnsafeMutableBytes(of: &v) { q in
                let q = q.bindMemory(to: Float.self)
                for j in 0..<7 {
                    let i = p - base + j * Self.bit; var z = d[i] + d[i + Self.echo]; if !up { z = -z }
                    tot += z; var k = j; while k > 0, q[k - 1] < z { q[k] = q[k - 1]; k -= 1 }; q[k] = z
                }
                s += 2 * (q[0] + q[1] + q[2] + q[3]) - tot
            }
            n += 1; p += Self.pair
        }
        return n > 0 ? s / n : 0
    }
    private func advance() {
        let end = base + d.count, span = min(9600, d.count); guard span >= 6400 else { return }
        let from = end - span
        var s = [Float](repeating: 0, count: 2 * Self.pair)
        for i in s.indices { s[i] = score(from + i % Self.pair, i < Self.pair, end) }
        let top = s.indices.max { s[$0] < s[$1] }!, mid = s.median, spread = max(0.05, s.map { abs($0 - mid) }.median), z = (s[top] - mid) / spread
        let ok = z > Self.least && s[top] > mid * 1.14
        if Self.debug { print("SB", f, Double(end) / 800, "z", z, "ratio", s[top] / max(mid, 1e-6), "pos", pos, up, "good", good, all, text.suffix(50).replacingOccurrences(of: "\n", with: "¶")) }
        if ok {
            let t = from + top % Self.pair, u = top < Self.pair
            if pos < 0 { pos = t; up = u; figures = false; lost = 0 }
            else {
                var e = ((t - pos) % Self.pair + Self.pair) % Self.pair; if e > Self.pair / 2 { e -= Self.pair }
                if u == up, abs(e) <= 3 { pos += e.signum() } else { pos = max(pos, t); while pos - base < 0 { pos += Self.pair }; let r = ((t - pos) % Self.pair + Self.pair) % Self.pair; pos += r; up = u; figures = false; gap = true }
            }
            weak = 0; lost = 0
        } else { weak += 1; lost += 2; if weak > 3 { pos = -1 } }
        guard pos >= 0 else { return }
        if pos < base { pos += (base - pos + Self.pair - 1) / Self.pair * Self.pair }
        var piece = "", sure = 0, n = 0
        while pos + Self.echo + 7 * Self.bit <= end {
            let v = seven(pos), o = (0..<7).sorted { v[$0] > v[$1] }, margin = v[o[3]] - v[o[4]]
            var c = 0; for k in 0..<4 { c |= 1 << o[k] }
            pos += Self.pair; n += 1; let certain = margin > Self.doubt; if !certain, apart(pos - Self.pair) { sure += 1; continue }; if certain { sure += 1; kinds.insert(c) }
            switch c {
            case 0x36: if margin > 1.3 * Self.doubt { figures = true; odd = 0 }     // taken by mistake it would turn all the letters into figures
            case 0x5A: figures = false
            case 0x0F, 0x66, 0x33: break                                    // idle and phasing
            default:
                guard let ch = (figures ? Fsk.ccirF : Fsk.ccir)[c] else { if !certain { piece += "*" }; continue }      // bell, blank tape
                // in figures nobody writes a dozen signs with hardly a digit: the change of case was a mistake
                if figures, certain { odd = ch.isNumber || " \r\n".contains(ch) ? max(0, odd - 2) : odd + 1; if odd > 9 { figures = false; odd = 0 } }
                if ch != "\r" { piece.append(certain ? ch : "*") }
            }
        }
        // the signal went away or is covered: no text rather than false text
        guard n > 0, Double(sure) >= 0.6 * Double(n) else { if !piece.isEmpty { gap = true }; return }
        good += sure; all += n
        if gap, !text.isEmpty, !text.hasSuffix(" … ") { text += " … " }; gap = false
        text += piece; if kinds.count >= 8, text.count >= 12 { shown = true }
    }
    static let debug = ProcessInfo.processInfo.environment["SITORB"] != nil
    static var least: Float = 2.8, doubt: Float = 1.2
}
