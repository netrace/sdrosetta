import Foundation
import Vectors

/// Many-tone modes: for each speed/spacing pair, measures how much of the energy, at the right time, sits in a single tone.
enum Mfsk {
    struct Hyp { var baud: Double, spacing: Double, sizes: [Int]
        /// columns per tone: the grid advances by half a line width
        var st: Int { Int((2 * spacing / baud).rounded()) } }
    static let hyps: [Hyp] = [
        Hyp(baud: 7.8125, spacing: 7.8125, sizes: [32]), Hyp(baud: 15.625, spacing: 15.625, sizes: [8, 16, 18, 32, 64]),
        Hyp(baud: 31.25, spacing: 31.25, sizes: [4, 8, 16, 32, 64]), Hyp(baud: 62.5, spacing: 62.5, sizes: [4, 8, 16, 32]),
        Hyp(baud: 125, spacing: 125, sizes: [4, 8, 16]), Hyp(baud: 11025 / 1024.0, spacing: 11025 / 1024.0, sizes: [18]),
        Hyp(baud: 11025 / 512.0, spacing: 11025 / 512.0, sizes: [18]), Hyp(baud: 7.8125, spacing: 15.625, sizes: [18]),
        Hyp(baud: 11025 / 2048.0, spacing: 11025 / 1024.0, sizes: [18]), Hyp(baud: 3.90625, spacing: 7.8125, sizes: [18]),
        Hyp(baud: 125, spacing: 250, sizes: [8]),
    ]
    static let speeds: [(Double, Double, String)] = [(3.90625, 7.8125, "4"), (11025 / 2048.0, 11025 / 1024.0, "5"), (7.8125, 15.625, "8"), (11025 / 1024.0, 11025 / 1024.0, "11"), (15.625, 15.625, "16"), (11025 / 512.0, 11025 / 512.0, "22")]
    /// expected maximum over N tones of noise alone (mean of the exponentials)
    static func expected(_ n: Int) -> Float { (1...n).reduce(Float(0)) { $0 + 1 / Float($1) } / Float(n) }

    struct Best { var q: Float, n: Int, col: Int, ph: Int, contrast: Float, rows: [[Float]], h: Hyp }

    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        var bests: [Best] = []
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: hyps.count) { i in
            if let b = scan(x, hyps[i]) { lock.lock(); bests.append(b); lock.unlock() }
        }
        // the hypothesis with the most concentrated energy explains the signal; the others on the same band are its shadows
        var out: [Hit] = [], taken: [(Double, Double)] = []
        for b in bests.sorted(by: { $0.q > $1.q }) {
            let lo = 200 + Double(b.col) * b.h.baud / 2 - b.h.spacing / 2, hi = lo + Double(b.n) * b.h.spacing
            if taken.contains(where: { min($0.1, hi) - max($0.0, lo) > 0.3 * min(hi - lo, $0.1 - $0.0) }) { continue }
            // a half-speed hypothesis almost as concentrated, and just as wide, is the right one
            if bests.contains(where: { o in
                let l = 200 + Double(o.col) * o.h.baud / 2, w = Double(o.n) * o.h.spacing
                return abs(o.h.baud * 2 - b.h.baud) < 0.01 && o.contrast > 0.07 && o.q > (o.h.spacing == b.h.spacing ? 0.75 : 0.6) * b.q
                    && o.n * 10 >= b.n * 9 && min(l + w, hi) - max(l, lo) > 0.3 * min(w, hi - lo) }) { continue }
            if let h = name(b, lo, hi, psd) { out.append(h); taken.append((lo, hi)) }
        }
        return out
    }

    static func scan(_ x: [Float], _ h: Hyp) -> Best? {
        let T = FS / h.baud, len = Int(T.rounded()), spec = Spec.fitting(len, pad: 4)
        let cols = Int(3100 / (h.baud / 2)), st = h.st
        let nsym = Int((Double(x.count - len)) / T)
        guard nsym >= 24 else { return nil }
        let bins = (0..<cols).map { min(spec.n / 2 - 1, Int(((200 + Double($0) * h.baud / 2) / spec.hz).rounded())) }
        var rows = [[Float]](); rows.reserveCapacity(nsym * 4)
        x.withUnsafeBufferPointer { b in
            for r in 0..<nsym * 4 {
                let p = spec.power(b.baseAddress! + Int(Double(r) * T / 4), len)
rows.append([Float](unsafeUninitializedCapacity: cols) { o, n in for c in 0..<cols { o[c] = p[bins[c]] }; n = cols })
            }
        }
        // sum and maximum over the tones, vectorised: growing sizes reuse the work done
        let sizes = h.sizes.filter { cols > st * $0 }
        guard let nmax = sizes.max() else { return nil }
        var acc = [[Float]](repeating: [Float](repeating: 0, count: cols), count: sizes.count * 4)
        var S = [Float](repeating: 0, count: cols), M = S, Q = S
        for r in 0..<nsym * 4 {
            vDSP_vclr(&S, 1, vDSP_Length(cols)); vDSP_vclr(&M, 1, vDSP_Length(cols))
            rows[r].withUnsafeBufferPointer { p in
                var z = 0
                for t in 0..<nmax {
                    let m = vDSP_Length(cols - st * t), q = p.baseAddress! + st * t
                    vDSP_vadd(S, 1, q, 1, &S, 1, m); vDSP_vmax(M, 1, q, 1, &M, 1, m)
                    if z < sizes.count, t + 1 == sizes[z] {
                        vDSP_vdiv(S, 1, M, 1, &Q, 1, m)
                        let k = z * 4 + (r & 3)
                        vDSP_vadd(acc[k], 1, Q, 1, &acc[k], 1, m); z += 1
                    }
                }
            }
        }
        var best: Best?
        for (z, n) in sizes.enumerated() {
            let en = expected(n)
            for c in 0..<(cols - st * (n - 1)) {
                var ph = 0
                for k in 1..<4 where acc[z * 4 + k][c] > acc[z * 4 + ph][c] { ph = k }
                let top = acc[z * 4 + ph][c] / Float(nsym), q = (top - en) / (1 - en)
                guard q > 0.16, q > (best?.q ?? 0) else { continue }
                // tone usage, counted only on clear symbols
                var hist = [Int](repeating: 0, count: n), conf = 0, r = ph
                while r < rows.count {
                    var m: Float = 0, k = 0, s: Float = 1e-20
                    for t in 0..<n { let v = rows[r][c + st * t]; s += v; if v > m { m = v; k = t } }
                    if m > 0.4 * s { hist[k] += 1; conf += 1 }
                    r += 4
                }
                guard conf >= 16 else { continue }
                let ent = hist.reduce(0.0) { let p = Double($1) / Double(conf); return p > 0 ? $0 - p * log(p) : $0 }
                guard exp(ent) > (n >= 16 ? 0.62 : 0.55) * min(Double(n), Double(conf) * 0.8), hist.max()! < conf * 2 / 5 + (n == 4 ? conf / 10 : 0) else { continue }
                let e = max(1, n / 8)
                guard hist.prefix(e).contains(where: { $0 > 0 }), hist.suffix(e).contains(where: { $0 > 0 }) else { continue }
                best = Best(q: q, n: n, col: c, ph: ph, contrast: top - acc[z * 4 + ((ph + 2) & 3)][c] / Float(nsym), rows: [], h: h)
            }
        }
        if best != nil { best!.rows = rows }
        return best
    }

    static func name(_ b: Best, _ lo: Double, _ hi: Double, _ psd: Psd) -> Hit? {
        let bw = Int((Double(b.n) * b.h.spacing).rounded()), nsym = b.rows.count / 4
        let sym = (0..<nsym).map { b.rows[b.ph + 4 * $0] }
        var h = Hit(mode: "", lo: lo, hi: hi, certainty: .probable, score: Double(b.q))
        h.snr = psd.snr(lo, hi)
        // Olivia / Contestia: Walsh code
        if b.h.baud == b.h.spacing, b.n != 18, let w = walsh(sym, b.n, b.col) {
            h.mode = "\(w.contestia ? "Contestia" : "Olivia") \(b.n)/\(bw)"; h.certainty = .verified; h.score = w.metric
            h.text = w.text; h.detail = "codice di Walsh valido"
            return h
        }
        guard b.contrast > 0.07, b.q > 0.3 else { return nil }
        let tones = sym.map { r -> (Int, Float) in
            var m: Float = 0, k = 0, s: Float = 1e-20
            for t in 0..<b.n { let v = r[b.col + b.h.st * t]; s += v; if v > m { m = v; k = t } }
            return (k, m / s)
        }
        if b.h.baud == 125, b.h.spacing == 250 {
            let gray = [0, 1, 3, 2, 6, 7, 5, 4]
            let bits = tones.flatMap { t -> [Int] in let g = gray[t.0]; return [g >> 2, (g >> 1) & 1, g & 1] }
            var ag = 0; for i in 0..<bits.count - 49 where bits[i] == bits[i + 49] { ag += 1 }
            let r = Double(ag) / Double(bits.count - 49)
            h.mode = "ALE 2G"; h.score = r
            if r > 0.68 { h.certainty = .verified; h.detail = "parole ripetute tre volte" } else { return nil }
            return h
        }
        // DominoEX/THOR: each symbol is at least two tones above the previous one (modulo 18)
        var zero = 0, plus = 0, minus = 0, n = 0
        for i in 1..<tones.count where tones[i].1 > 0.5 && tones[i - 1].1 > 0.5 {
            n += 1
            switch tones[i].0 - tones[i - 1].0 { case 0: zero += 1; case 1, -17: plus += 1; case -1, 17: minus += 1; default: break }
        }
        let domino = n >= 20 && Double(zero + min(plus, minus)) / Double(n) < 0.035
        if let s = speeds.first(where: { $0.0 == b.h.baud && $0.1 == b.h.spacing }), domino, b.n >= 16, b.n <= 18 {
            h.mode = "DominoEX / THOR " + s.2; h.detail = "salti di tono tipici della famiglia"
            return h
        }
        if b.n == 18 && b.h.spacing != 15.625 { return nil }
        let known: [String: String] = ["7.8125/32": "MFSK8", "15.625/16": "MFSK16", "15.625/18": "MFSK16", "31.25/8": "MFSK31", "125.0/16": "MFSK128", "31.25/16": "MFSK32", "62.5/16": "MFSK64"]
        if b.h.baud == b.h.spacing, let k = known["\(b.h.baud)/\(b.n)"] { h.mode = k; h.detail = "\(k == "MFSK31" ? 8 : 16) toni, \(b.h.baud) baud"; if k == "MFSK8" { h.detail = "32 toni, 7,8 baud" }; return h }
        h.mode = "MFSK \(b.n) toni"; h.certainty = .described
        h.detail = String(format: "%.1f baud, passo %.1f Hz", b.h.baud, b.h.spacing)
        return h
    }

    /// An Olivia or Contestia character: place of the strongest Walsh coefficient and share of energy it collects.
    static func char(_ fb: Int, _ cont: Bool, _ bit: (Int) -> Float) -> (code: Int, q: Float, clear: Bool) {
        let L = cont ? 32 : 64, shift = cont ? 5 : 13, key: UInt64 = cont ? 0xEDB88320 : 0xE257E6D0291574EC
        var v = [Float](repeating: 0, count: L)
        for t in 0..<L { let s = bit(t); v[t] = (key >> UInt64((fb * shift + t) & (L - 1))) & 1 == 1 ? -s : s }
        let raw = v; var w = 1; while w < L { var i = 0; while i < L { for j in i..<i + w { let a = v[j], b = v[j + w]; v[j] = a + b; v[j + w] = a - b }; i += 2 * w }; w *= 2 }
        var m: Float = 0, k = 0, e: Float = 1e-20
        for i in 0..<L { e += v[i] * v[i]; if abs(v[i]) > m { m = abs(v[i]); k = i } }
        // in Olivia's transform each one bit of the index inverts the sign (confirmed on a real signal: "SP6SG de M1VPN SK")
        // if half of the block was lost two sequences match almost equally well, and the one chosen owes it all to the other half: the letter is not known
        var next: Float = 0; for i in 0..<L where i != k { next = max(next, abs(v[i])) }
        var part: (Float, Float, Float, Float) = (0, 0, 0, 0); let q = L / 4
        for t in 0..<L { let x = (k & t).nonzeroBitCount & 1 == 1 ? -raw[t] : raw[t]; if t < q { part.0 += x } else if t < 2 * q { part.1 += x } else if t < 3 * q { part.2 += x } else { part.3 += x } }
        let up: Float = v[k] < 0 ? -1 : 1, least = min(up * (part.0 + part.1), up * (part.2 + part.3), up * (part.1 + part.2), up * (part.0 + part.3))
        return ((v[k] < 0) != (k.nonzeroBitCount & 1 == 1) ? k + L : k, m * m / e, next * next < 0.8 * m * m && least > 0.35 * m / 2)
    }
    static func letter(_ c: Int, _ cont: Bool) -> String {
        if cont { return c == 59 ? " " : c == 60 ? "\n" : c == 0 || c == 61 ? "" : String(UnicodeScalar(UInt8(min(126, c + 32)))) }
        return c >= 32 && c < 127 ? String(UnicodeScalar(UInt8(c))) : c == 13 ? "\n" : ""
    }

    /// Tries to read the signal as Olivia or Contestia. Metric: share of energy in the best Walsh coefficient.
    static func walsh(_ sym: [[Float]], _ n: Int, _ col: Int) -> (contestia: Bool, metric: Double, text: String)? {
        let bps = n.trailingZeroBitCount
        guard 1 << bps == n else { return nil }
        var top: (contestia: Bool, metric: Double, text: String)?
        for off in [0, -2, 2] where col + off >= 0 && col + off + 2 * (n - 1) < sym[0].count {
            // soft bits: tone → inverse Gray
            let soft: [[Float]] = sym.map { r in
                var v = [Float](repeating: 0, count: bps), s: Float = 1e-20
                for t in 0..<n {
                    let p = r[col + off + 2 * t]; s += p
                    var g = t, k = t >> 1; while k > 0 { g ^= k; k >>= 1 }
                    for b in 0..<bps { v[b] += (g >> b) & 1 == 1 ? -p : p }
                }
                return v.map { $0 / s }
            }
            for cont in [false, true] {
                let L = cont ? 32 : 64
                let minChars = cont ? 14 : 8
                guard sym.count >= L * ((minChars + bps - 1) / bps) else { continue }
                for start in 0..<L {
                    var tot = 0.0, cnt = 0, text = "", at = start
                    while at + L <= sym.count {
                        for fb in 0..<bps {
                            let c = char(fb, cont) { soft[at + $0][(fb + $0) % bps] }
                            tot += Double(c.q); cnt += 1; text += c.q > (cont ? 0.25 : 0.18) && c.clear ? letter(c.code, cont) : "·"
                        }
                        at += L
                    }
                    guard cnt >= minChars else { continue }
                    let q = tot / Double(cnt)
                    while text.hasSuffix("·") { text.removeLast() }; while text.hasPrefix("·") { text.removeFirst() }      // half blocks before and after the signal
                    if q > (cont ? 0.44 : 0.32) + 0.6 / Double(cnt), q > (top?.metric ?? 0) { top = (cont, q, text) }
                }
            }
        }
        return top
    }
}
