import Foundation

/// Continuous text of Olivia and Contestia. Starts when the recogniser finds the Walsh code and recovers from memory what has already gone by.
final class OliviaReader {
    let mode: String
    private let cont: Bool, n: Int, bps: Int, T: Double, spacing: Double, id: Int
    private var f0: Double, buf: [Float], base: Int, at = 0.0, first = 0.0, parts: [String] = [], bad = 0, sum: Float = 0, count = 0, idle = false, rest = Rest()
    private(set) var over = false
    var band: (Double, Double) { (f0, f0 + Double(n) * spacing) }
    private var L: Int { cont ? 32 : 64 }
    private var limit: Float { cont ? 0.36 : 0.26 }             // on noise alone 0.19 and 0.11

    /// `audio` ends at time `now`.
    init?(_ hit: Hit, id: Int, audio: [Float], now: Int) {
        let p = hit.mode.split(whereSeparator: { $0 == " " || $0 == "/" }); guard p.count == 3, let n = Int(p[1]), let bw = Double(p[2]) else { return nil }
        mode = hit.mode; cont = p[0] == "Contestia"; self.n = n; bps = n.trailingZeroBitCount; spacing = bw / Double(n); T = FS / spacing; self.id = id
        f0 = hit.lo + spacing / 2; buf = audio; base = now - audio.count
        let B = Double(L) * T, blocks = 3; guard Double(audio.count) > Double(blocks + 1) * B + T else { return nil }
        // alignment: tone, quarter of a symbol and place in the block
        let from = Double(now) - Double(blocks + 1) * B - T; var best: (Float, Double, Double) = (0, 0, 0)
        for d in [-1.0, -0.75, -0.25, 0, 0.25, 0.75, 1] { for q in 0..<4 {
            let f = f0 + d * spacing, s0 = from + Double(q) * T / 4, soft = (0..<(blocks + 1) * L).map { bits(s0 + Double($0) * T, f) }
            for o in 0..<L {
                var m: Float = 0; for b in 0..<blocks { for fb in 0..<bps { m += Mfsk.char(fb, cont) { soft[o + b * L + $0][(fb + $0) % bps] }.q } }
                if m > best.0 { best = (m, f, s0 + Double(o) * T) }
            }
        } }
        guard best.0 / Float(blocks * bps) > limit + 0.04 else { return nil }
        f0 = best.1; at = best.2
        // backwards as long as it can be read
        var miss = 0, back = at, good = at
        while back - B > Double(base), miss < 3 { let (_, q, a, _) = block(back - B); back = q > limit ? a : back - B; if q > limit { miss = 0; good = back } else { miss += 1 } }
        first = good; at = good
    }
    /// Soft bits of a symbol.
    private func bits(_ p: Double, _ f: Double) -> [Float] {
        let i = Int(p.rounded()) - base, len = Int(T); var v = [Float](repeating: 0, count: bps), s: Float = 1e-20
        guard i >= 0, i + len <= buf.count else { return v }
        for t in 0..<n {
            let w = 2 * Double.pi * (f + Double(t) * spacing) / FS, d = C(re: Float(cos(w)), im: Float(sin(w))); var r = C(re: 1, im: 0), a: Float = 0, b: Float = 0
            for k in i..<i + len { a += buf[k] * r.re; b += buf[k] * r.im; r = r * d }
            let e = a * a + b * b, g = JtDecoder.ungray(t); s += e
            for b in 0..<bps { v[b] += g >> b & 1 == 1 ? -e : e }
        }
        return v.map { $0 / s }
    }
    /// One block: text, quality, start corrected by an eighth of a symbol if needed, and whether it ends with no letter.
    private func block(_ p: Double) -> (String, Float, Double, Bool) {
        var top: (String, Float, Double, Bool) = ("", 0, p, false)
        for d in [0, -0.125, 0.125] {
            let soft = (0..<L).map { bits(p + (Double($0) + d) * T, f0) }; var q: Float = 0, s = "", none = false
            for fb in 0..<bps { let c = Mfsk.char(fb, cont) { soft[$0][(fb + $0) % bps] }; q += c.q / Float(bps); s += c.q > 0.7 * limit ? Mfsk.letter(c.code, cont) : "·"; none = c.q > 0.7 * limit && c.code == 0 }
            if q > top.1 * (d == 0 ? 1 : 1.03) { top = (s, q, p + d * T, none) }
        }
        return top
    }
    func push(_ x: [Float]) -> Reading? {
        buf += x; var new = false; let B = Double(L) * T
        while at + B + T < Double(base + buf.count), !over {
            let (s, q, a, none) = block(at)
            if q > limit { if bad > 0 { parts.append(" … ") }; parts.append(s); at = a + B; bad = 0; new = true; sum += q; count += 1; idle = none } else { at += B; bad += 1; over = Double(bad) * B > 10 * FS }
        }
        let k = Int(at - T) - base; if k > 80_000 { buf.removeFirst(k); base += k }
        guard new || over, count > 0 else { return nil }
        let text = parts.joined(); _ = rest.push(text.count, idle: idle, over: over, now: Double(base + buf.count) / FS); let ended = rest.ended
        var r = Reading(id: id, mode: mode, start: first / FS, freq: f0 + Double(n - 1) * spacing / 2, snr: nil, text: text, from: Streamed.sender(text, ended: ended), to: nil, grid: nil)
        r.checked = sum / Float(count) > limit + 0.08; r.done = over; r.ended = ended
        return r
    }
}
