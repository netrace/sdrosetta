import Foundation
import Vectors

/// MSK144: contacts on meteor trails, the same 77 bits as FT8 in 72 ms, repeated for as long as the trail lasts. 2000 baud around 1500 Hz.
final class Msk144 {
    static let n = 576, word: [Float] = [-1, 1, 1, 1, -1, -1, 1, -1]
    /// For each bit of the word its three checks, from the public description of the code (128, 90).
    private static let map = """
        21 34 36 1 8 28 2 9 37 3 7 19 4 16 32 2 5 22 6 13 25 10 31 33 11 24 27 12 15 23 14 18 26 17 20 29 17 30 34 6 34 35 1 10 30 3 18 23 4 12 25 5 28 36 7 14 21 8 15 31 9 27 32
        11 19 35 13 16 37 20 24 38 21 22 26 12 29 33 1 17 35 2 28 30 3 10 32 4 8 36 5 19 29 6 20 27 7 22 37 9 11 33 13 24 26 14 31 34 15 16 25 13 18 38 8 20 23 1 32 33 2 17 19 3
        24 34 4 7 38 5 11 31 6 18 21 9 15 36 10 16 28 12 26 30 14 27 29 22 25 35 23 30 32 4 11 37 1 14 23 2 8 25 3 13 27 5 10 37 6 16 31 7 15 18 9 22 24 12 19 36 17 26 38 20 21
        33 20 28 35 4 29 34 1 26 36 2 23 34 3 9 38 5 6 17 7 27 35 8 14 32 10 15 22 11 18 29 12 13 28 16 19 33 21 25 31 24 30 37 1 3 21 2 18 31 4 6 9 5 8 33 7 29 32 10 13 19 11 22
        23 12 27 34 14 15 30 16 27 38 17 28 37 20 25 26 5 24 35 3 6 36 1 12 31 2 4 33 3 16 30 1 2 24 5 23 27 6 28 32 7 17 36 8 22 38 9 18 20 10 21 29 11 13 34 4 14 20 11 30 38 14
        35 37 15 19 26 3 28 29 7 8 9 5 18 34 13 15 17 12 16 35 10 23 25 19 21 37 17 27 31 24 25 36 1 18 19 6 26 33 22 31 32 3 20 22 4 21 27 2 13 29 6 7 12 15 24 32 9 25 30 23 37
        38 5 16 26 11 14 28 33 36 38 8 10 35
        """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map { Int($0)! - 1 }
    static let checks: [[Int]] = { var c = [[Int]](repeating: [], count: 38); for (k, v) in map.enumerated() { c[v].append(k / 3) }; return c }()
    static func crc(_ b: ArraySlice<UInt8>) -> Int {      // 77 bits and six zeros
        (Array(b) + [UInt8](repeating: 0, count: 6)).reduce(0) { r, x in (r << 1 & 0x1FFF) ^ ((r >> 12 & 1) != Int(x) ? 0x15D7 : 0) }
    }
    private static let code = Ldpc(checks, bits: 128) { b in b[..<77].contains(1) && crc(b[..<77]) == Bits.int(b[77..<90]) }
    static let pulse = (0..<8).map { Float(sin(Double($0) * .pi / 8)) }
    private static let mark: ([Float], [Float]) = {
        let s = word, p = pulse
        let i = p.map { $0 * s[1] } + p.map { $0 * s[3] } + p.map { $0 * s[5] } + p[..<4].map { $0 * s[7] }, q = p[4...].map { $0 * s[0] } + p.map { $0 * s[2] } + p.map { $0 * s[4] } + p.map { $0 * s[6] }
        return (i, q)
    }()
    private let a = Fir(Fir.low(1250, rate: FS, taps: 41)), b = Fir(Fir.low(1250, rate: FS, taps: 41)), text = FtText(), lines: [(re: [Float], im: [Float])]
    private var turn = 0, i: [Float] = [], q: [Float] = [], base = 0, told: [(text: String, at: Double)] = [], id = 28_000_000
    init() {
        // the squared signal has two lines, 1000 Hz above and below twice the error of the centre
        lines = (-60...60).flatMap { k in [1000.0, -1000].map { s in
            let w = 2 * Double.pi * (Double(k) * 7 + s) / FS; return ((0..<Self.n).map { Float(cos(w * Double($0))) }, (0..<Self.n).map { Float(sin(w * Double($0))) })
        } }
    }
    func push(_ x: [Float], now: Double) -> [Reading] {
        var u = x, v = x
        for k in x.indices { let w = Float((turn + k) * 3 % 16) * .pi / 8; u[k] = x[k] * cos(w); v[k] = -x[k] * sin(w) }
        turn = (turn + x.count) % 16; i += a.push(u); q += b.push(v)
        let n = Self.n, step = 144, end = base + i.count; var found: [(at: Int, off: Double, score: Float)] = [], sr = [Float](repeating: 0, count: n), si = sr, at = n
        while at + 2 * n <= i.count {
            for k in 0..<n { let c = i[at + k], d = q[at + k]; sr[k] = c * c - d * d; si[k] = 2 * c * d }
            var p = [Float](repeating: 0, count: 121)
            for (j, l) in lines.enumerated() {
                var rr: Float = 0, ii: Float = 0, ri: Float = 0, ir: Float = 0
                vDSP_dotpr(sr, 1, l.re, 1, &rr, vDSP_Length(n)); vDSP_dotpr(si, 1, l.im, 1, &ii, vDSP_Length(n)); vDSP_dotpr(sr, 1, l.im, 1, &ri, vDSP_Length(n)); vDSP_dotpr(si, 1, l.re, 1, &ir, vDSP_Length(n))
                let c = rr + ii, d = ir - ri; p[j / 2] += c * c + d * d
            }
            let top = p.indices.max { p[$0] < p[$1] }!, rest = (p.reduce(0, +) - p[max(0, top - 2)...min(120, top + 2)].reduce(0, +)) / 116
            if p[top] > 5 * rest { found.append((at, Double(top - 60) * 3.5, p[top] / max(rest, 1e-20))) }
            at += step
        }
        var out: [Reading] = [], busy = -1_000_000
        found.sort { $0.score > $1.score }
        for f in found.prefix(max(6, x.count / 1600)) where abs(f.at - busy) >= n {
            guard let (l, off, db) = read(f.at, f.off) else { continue }; busy = f.at
            let t = now - Double(end - base - f.at) / FS; if told.contains(where: { $0.text == l.text && t - $0.at < 12 }) { continue }
            told.append((l.text, t)); id += 1
            out.append(Reading(id: id, mode: "MSK144", start: t, freq: 1500 + off, snr: db, text: l.text, from: l.from, to: l.to, grid: l.grid))
        }
        told.removeAll { now - $0.at > 30 }
        let keep = max(0, at - n); if keep > 0 { let c = min(keep, i.count); i.removeFirst(c); q.removeFirst(c); base += c }
        return out
    }
    private func read(_ at: Int, _ off: Double) -> (FtText.Line, Double, Int)? {
        let n = Self.n, (mi, mq) = Self.mark, len = mi.count
        for mask in [[1], [0], [2], [0, 1], [1, 2], [0, 1, 2]] {
            var best: [(p: Float, s: Int, f: Double, c: ([Float], [Float]))] = []
            for df in stride(from: -8.0, through: 8, by: 2) {
                let w = 2 * Double.pi * (off + df) / FS; var x = [Float](repeating: 0, count: n), y = x
                for m in mask { for k in 0..<n { let j = m * n + k, u = i[at - n + j], v = q[at - n + j], c = Float(cos(w * Double(j))), s = Float(sin(w * Double(j))); x[k] += u * c + v * s; y[k] += v * c - u * s } }
                let xx = x + x[..<(len)], yy = y + y[..<(len)]; var p = [Float](repeating: 0, count: n), re = p, im = p, t = p
                // both words, half a frame apart, added with their phase
                vDSP_conv(xx, 1, mi, 1, &re, 1, vDSP_Length(n), vDSP_Length(len)); vDSP_conv(yy, 1, mq, 1, &t, 1, vDSP_Length(n), vDSP_Length(len)); vDSP_vadd(re, 1, t, 1, &re, 1, vDSP_Length(n))
                vDSP_conv(yy, 1, mi, 1, &im, 1, vDSP_Length(n), vDSP_Length(len)); vDSP_conv(xx, 1, mq, 1, &t, 1, vDSP_Length(n), vDSP_Length(len)); vDSP_vsub(t, 1, im, 1, &im, 1, vDSP_Length(n))
                for k in 0..<n { let g = (k + 224) % n, u = re[k] + re[g], v = im[k] + im[g]; p[k] = u * u + v * v }
                let one = p.indices.max { p[$0] < p[$1] }!; best.append((p[one], one, off + df, (x, y)))
                if let two = p.indices.filter({ min(abs($0 - one), n - abs($0 - one)) > 7 }).max(by: { p[$0] < p[$1] }) { best.append((p[two], two, off + df, (x, y))) }
            }
            best.sort { $0.p > $1.p }; var used = Set<Int>()
            for b in best where used.count < 2 && !used.contains(b.s) {
                used.insert(b.s)
                for d in [0, -1, 1] { if let (l, db) = decode(b.c, (b.s + d + n) % n, mask.count) { return (l, b.f, db) } }
            }
        }
        return nil
    }
    private func decode(_ c: ([Float], [Float]), _ s: Int, _ frames: Int) -> (FtText.Line, Int)? {
        let n = Self.n, (mi, mq) = Self.mark, p = Self.pulse; var u: Float = 0, v: Float = 0
        for o in [0, 224] { for k in mi.indices { let j = (s + o + k) % n; u += c.0[j] * mi[k] + c.1[j] * mq[k]; v += c.1[j] * mi[k] - c.0[j] * mq[k] } }
        let g = max(1e-9, (u * u + v * v).squareRoot()), cs = u / g, sn = v / g; var soft = [Float](repeating: 0, count: 144)
        for b in 0..<144 { let o = s + 4 * b - 4; var t: Float = 0; for k in 0..<8 { let j = (o + k + n) % n; t += p[k] * (b & 1 == 0 ? c.1[j] * cs - c.0[j] * sn : c.0[j] * cs + c.1[j] * sn) }; soft[b] = t }
        guard (0..<8).filter({ soft[$0] * Self.word[$0] < 0 }).count + (0..<8).filter({ soft[56 + $0] * Self.word[$0] < 0 }).count <= 4 else { return nil }
        let e = max(1e-9, (soft.reduce(0) { $0 + $1 * $1 } / 144).squareRoot()), l = (Array(soft[8..<56]) + soft[64...]).map { $0 / e * 5.5 }
        guard let r = Self.code.decode(l, rounds: 12) else { return nil }
        let bad = r.indices.filter { (l[$0] > 0) != (r[$0] == 1) }.count; guard bad < 18, let t = text.read(Array(r[..<77]), sure: bad < 6) else { return nil }
        let m = l.map(abs).reduce(0, +) / 128, z = max(0.02, l.reduce(0) { $0 + $1 * $1 } / 128 - m * m)
        return (t, Int((10 * log10(Double(m * m / z / 2) * 0.8 / Double(frames))).rounded()))
    }
}
