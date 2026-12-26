import Foundation
import Accelerate

/// JT4 from A to G: 206 four-tone symbols in 47 seconds, 72-bit message like JT65, convolutional code like WSPR.
/// The low bit of each tone is a known sequence (inverted in messages with a negative report), the high one carries the data.
final class Jt4Decoder {
    static let sym = FS / 4.375, wide = [1, 2, 4, 9, 18, 36, 72]           // distance between the tones, in steps of 4.375 Hz
    static let mark = "00011000110110010100000001100000000000010110110101111101000100100111110001010001111011001000110101010101111101010110101011100101101111000011011000111011101110010001101100100011111100110000110001011011110101".map { $0 == "1" ? 1 : 0 }
    private static let order = Conv.order(206)

    static func tones(_ b: [UInt8], flip: Bool = false) -> [Int] {
        let c = Conv.encode(b); var s = [Int](repeating: 0, count: 206)
        for (i, p) in order.enumerated() { s[p] = 2 * Int(c[i]) + (mark[p] ^ (flip ? 1 : 0)) }
        return s
    }
    static func width(_ detail: String) -> Double { 4 * 4.375 * Double(wide[max(0, min(6, Int(detail.last?.asciiValue ?? 65) - 65))]) }

    private struct Place { var sub: Int, at: Double, f: Double, score: Float }
    private static let div = 2, span = 205 * div + 1, lo = 200.0, half = 4.375 / 2, cols = Int(3000 / half)
    private let spec = Spec.fitting(Int(Jt4Decoder.sym), pad: 2), idx: [Int]
    private var acc: [[Float]] = wide.map { [Float](repeating: 0, count: Jt4Decoder.span * (Jt4Decoder.cols - 6 * $0)) }
    private var buf: [Float] = [], base = 0, row = 0, told: [(String, Double)] = [], seen: [(f: Double, at: Double)] = [], nextID = 8_000_001
    private let keep = Int(208 * Jt4Decoder.sym + 3 * FS)
    init() { buf.reserveCapacity(keep + 40000); let hz = spec.hz; idx = (0..<Self.cols).map { Int(((Self.lo + Double($0) * Self.half) / hz).rounded()) } }

    func push(_ x: [Float]) -> [Reading] {
        buf += x
        if buf.count > keep { base += buf.count - keep; buf.removeFirst(buf.count - keep) }
        let places = search(); var rms: Float = 0, out: [Reading] = [], tries = 0; vDSP_rmsqv(x, 1, &rms, vDSP_Length(x.count))
        guard rms > 1e-6 else { return [] }
        for p in places {
            if seen.contains(where: { abs($0.f - p.f) < 12 && abs($0.at - p.at) < 6 * Self.sym }) { continue }
            tries += 1; if tries > 6 { break }
            guard let r = attempt(p) else { continue }
            seen.append((p.f, p.at))
            if !told.contains(where: { $0.0 == r.text && abs($0.1 - r.start) < 20 }) { told.append((r.text, r.start)); out.append(r) }
        }
        let now = Double(base + buf.count)
        told.removeAll { now / FS - $0.1 > 300 }; seen.removeAll { now - $0.at > 100 * FS }
        return out
    }

    /// Each spectrum row is added at once to all the possible starts, for each of the seven widths.
    private func search() -> [Place] {
        var out: [Place] = []; let len = Int(Self.sym)
        while true {
            let at = Int(Double(row) * Self.sym / Double(Self.div)) - base
            guard at + len <= buf.count else { break }
            guard at >= 0 else { row += 1; continue }
            let p = buf.withUnsafeBufferPointer { spec.power($0.baseAddress! + at, len) }, v = idx.map { p[$0] }, first = row - Self.span + 1
            for (m, w) in Self.wide.enumerated() {
                let c = Self.cols - 6 * w, n = vDSP_Length(c)
                var up = [Float](repeating: 0, count: c), dn = up, sum = [Float](repeating: 1e-20, count: c)
                v.withUnsafeBufferPointer { b in
                    let q = b.baseAddress!
                    vDSP_vmax(q + 2 * w, 1, q + 6 * w, 1, &up, 1, n); vDSP_vmax(q, 1, q + 4 * w, 1, &dn, 1, n)
                    for k in 0..<4 { vDSP_vadd(sum, 1, q + 2 * k * w, 1, &sum, 1, n) }
                }
                vDSP_vsub(dn, 1, up, 1, &up, 1, n); vDSP_vdiv(sum, 1, up, 1, &up, 1, n)
                acc[m].withUnsafeMutableBufferPointer { a in
                    for k in 0..<206 { let s = row - k * Self.div; if s < 0 { break }; let q = a.baseAddress! + (s % Self.span) * c; if Self.mark[k] == 1 { vDSP_vadd(q, 1, up, 1, q, 1, n) } else { vDSP_vsub(up, 1, q, 1, q, 1, n) } }
                    guard first >= 0 else { return }
                    let q = a.baseAddress! + (first % Self.span) * c
                    for i in 0..<c where abs(q[i]) > 0.13 * 206 { out.append(Place(sub: m, at: Double(first) * Self.sym / Double(Self.div), f: Self.lo + Double(i) * Self.half, score: q[i] / 206)) }
                    vDSP_vclr(q, 1, n)
                }
            }
            row += 1
        }
        var best: [Place] = []
        for p in out.sorted(by: { abs($0.score) > abs($1.score) }) where !best.contains(where: { abs($0.f - p.f) < 4 && abs($0.at - p.at) < 0.8 * Self.sym }) { best.append(p); if best.count >= 20 { break } }
        return best
    }

    private func attempt(_ p: Place) -> Reading? {
        let space = 4.375 * Double(Self.wide[p.sub]), step = 57, rate = FS / Double(step), T = Self.sym / Double(step), len = Int(T), w = 3 * step, flip = p.score < 0 ? 1 : 0
        let a = Int(p.at - Self.sym) - base - w / 2, n = Int(208 * Self.sym) + w + step
        var x = [Float](repeating: 0, count: n)
        for i in max(0, -a)..<max(max(0, -a), min(n, buf.count - a)) { x[i] = buf[a + i] }
        let win = hann(w).map { $0 * 2 / Float(w) }, lead = Self.sym + Double(w / 2)
        let z = (0..<4).map { t -> [C] in baseband(x, p.f + Double(t) * space, win, step: step) }, mark = Self.mark.map { $0 ^ flip }
        /// the four tones of each symbol, with the phase measured from the start of the message
        func symbols(_ d: Int, _ df: Double, _ dr: Double) -> [[C]] {
            (0..<206).map { k in
                let i = Int(((Self.sym + Double(k) * Self.sym) / Double(step)).rounded()) + d, u = Double(k) / 205 - 0.5; guard i >= 0, i + len <= z[0].count else { return [C](repeating: C(), count: 4) }
                let q = -2 * Double.pi * (df + dr * u) / rate, s = C(re: Float(cos(q)), im: Float(sin(q))), g = -2 * Double.pi * (df + dr * (u - 0.5) / 2) * Double(k) / 4.375
                let back = C(re: Float(cos(g)), im: Float(sin(g)))
                return (0..<4).map { t in var r = back, c = C(); for j in i..<i + len { c = c + z[t][j] * r; r = r * s }; return c }
            }
        }
        func score(_ s: [[C]]) -> Float {
            var y: Float = 0, all: Float = 1e-20
            for k in 0..<206 { let e = s[k].map(\.mag2), m = mark[k]; y += e[m] + e[m + 2] - e[1 - m] - e[3 - m]; all += e[0] + e[1] + e[2] + e[3] }
            return y / all
        }
        var best: (Float, Int, Double, Double) = (-1, 0, 0, 0)
        func go(_ a: [Int], _ b: [Double], _ c: [Double]) { for r in c { for d in a { for f in b { let v = score(symbols(d, f, r)); if v > best.0 { best = (v, d, f, r) } } } } }
        go([-8, 0, 8], [-1, 0, 1], [0]); go([-4, 0, 4].map { best.1 + $0 }, [-0.5, 0, 0.5].map { best.2 + $0 }, [0])
        if Tune.on { Tune.note(String(format: "prova JT4%@ %.1f Hz griglia %.2f sinc %.2f", String(UnicodeScalar(UInt8(65 + p.sub))), p.f + best.2, p.score, best.0)) }
        guard best.0 > 0.27 else { return nil }
        go([best.1], [best.2], [-2, -1, 1, 2]); go([-2, 2].map { best.1 + $0 }, [-0.25, 0.25].map { best.2 + $0 }, [best.3])
        // the starting phase of each tone depends on where the message begins
        let from = lead + Double(best.1 * step), turn = (0..<4).map { t -> C in let q = 2 * Double.pi * Double(t) * space * from / FS; return C(re: Float(cos(q)), im: Float(sin(q))) }
        let s = symbols(best.1, best.2, best.3).map { v in (0..<4).map { v[$0] * turn[$0] } }
        for g in 1...(p.sub < 2 ? 3 : 1) {
            var soft = [Float](repeating: 0, count: 206), k = 0
            while k < 206 {
                let n = min(g, 206 - k); var one = [Float](repeating: 0, count: n), nul = one
                for v in 0..<(1 << n) {
                    var c = C(); for j in 0..<n { c = c + s[k + j][mark[k + j] + 2 * (v >> j & 1)] }
                    let m = c.mag; for j in 0..<n { if v >> j & 1 == 1 { one[j] = max(one[j], m) } else { nul[j] = max(nul[j], m) } }
                }
                for j in 0..<n { soft[k + j] = one[j] - nul[j] }
                k += n
            }
            guard let d = Conv.decode(Self.order.map { soft[$0] }, bits: 72) else { continue }
            let tn = Self.tones(d.bits, flip: flip == 1); var sg: Float = 0, no: Float = 1e-20
            for i in 0..<206 { sg += s[i][tn[i]].mag2; no += s[i][tn[i] ^ 2].mag2 }
            // with tones far apart, one millisecond of error on the start is enough to turn the phase from one tone to the next: every possible turn is tried
            let c = (0..<(p.sub == 0 ? 1 : 16)).map { h -> Float in
                let u = (0..<4).map { t -> C in let q = 2 * Double.pi * Double(h * t) / 16; return C(re: Float(cos(q)), im: Float(sin(q))) }, line = (0..<206).map { s[$0][tn[$0]] * u[tn[$0]] }
                return Slow.coherence(line, 7) + Slow.coherence(line, 3)
            }.max()!, share = sg / (sg + no)
            // synchronisation measures the strength on its own: the data cannot look much clearer
            let force = max(0, 2 * share - 1) / max(1 - share, 1e-6), even = best.0 > 0.72 * force / (force + 4), m = JtText.parse(d.bits)
            if Tune.on { Tune.note(String(format: "JT4%@ %d sinc %.2f fit %.2f coer %.2f quota %.2f %@ %@", String(UnicodeScalar(UInt8(65 + p.sub))), g, best.0, d.fit, c, share, even ? "pari" : "-", m?.text ?? "?")) }
            guard even, c > 0.95, d.fit > 0.85 || (d.fit > 0.80 && c > 1.1), let m, !m.free || d.fit > 0.9 && (p.sub < 2 || c > 1.4) else { continue }      // in the wide submodes a random free text reaches 1.2
            // a signal this clear makes no symbol errors: real ones give 0.98 or more, two arbitrary tones never above 0.96
            guard share < 0.85 || d.fit > 0.97 else { continue }
            guard share < 0.99 || d.fit > 0.99 || c > 1.4 else { continue }
            let snr = Int((10 * log10(max(Double(sg / no) - 1, 0.01)) - 10 * log10(2500 / 4.375)).rounded())
            defer { nextID += 1 }
            var r = Reading(id: nextID, mode: "JT4", start: (p.at + Double(best.1 * step)) / FS, freq: p.f + best.2, snr: snr, text: m.text, from: m.from, to: m.to, grid: m.grid)
            r.detail = "JT4" + String(UnicodeScalar(UInt8(65 + p.sub))); return r
        }
        return nil
    }
}
