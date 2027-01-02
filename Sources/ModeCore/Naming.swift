import Foundation

/// Modems that can be named but not read. A name is given only when the exact durations of its signal match.
/// Left out for lack of published parameters to check: VARA HF. Left out because the measurement is not enough: PACTOR-2 (only two carriers: a radar looks like it) and ARDOP.
enum Nomi {
    // MARK: what repeats inside a symbol or a frame
    /// A stretch of `guardia` ms comes back identical after `dopo` ms, and this happens every `giro` ms.
    struct Echo { let mode: String, after: Double, guardMs: Double, turn: Double, lo: Double, hi: Double, pilot: Double, sure: Bool, detail: String }
    static let echoes: [Echo] = [
        // codec2 1.2.0, ofdm_mode.c: useful symbol, cyclic prefix, identical pilot symbols every `Ns` symbols
        Echo(mode: "FreeDV 700D", after: 18, guardMs: 2, turn: 20, lo: 700, hi: 1300, pilot: 160, sure: true, detail: "OFDM a 17 portanti, voce digitale"),
        Echo(mode: "FreeDV 700E", after: 14, guardMs: 6, turn: 20, lo: 1100, hi: 1900, pilot: 80, sure: true, detail: "OFDM a 21 portanti, voce digitale"),
        Echo(mode: "FreeDV 2020", after: 20.5, guardMs: 2, turn: 22.5, lo: 1200, hi: 2000, pilot: 180, sure: true, detail: "OFDM a 31 portanti, voce digitale"),
        // STANAG 4539 and MIL-STD-188-110B, appendix C: 256 data and 31 known symbols, which are 16 repeated (C.5.2.2), at 2400 baud
        Echo(mode: "STANAG 4539 / MIL-110B", after: 16 / 2.4, guardMs: 15 / 2.4, turn: 287 / 2.4, lo: 1700, hi: 3100, pilot: 0, sure: true, detail: "trama di 287 simboli a 2400 baud"),
        // STANAG 4529: STANAG 4285 at 1200 baud, 213.33 ms frame; the 80-symbol synchronisation repeats after 31
        Echo(mode: "STANAG 4529", after: 31 / 1.2, guardMs: 49 / 1.2, turn: 256 / 1.2, lo: 800, hi: 1700, pilot: 0, sure: true, detail: "trama di 213,3 ms a 1200 baud"),
        // sigidwiki.com, "CIS-45": useful duration and guard interval of the three Russian OFDM modems
        Echo(mode: "CIS-45", after: 16, guardMs: 9, turn: 25, lo: 2000, hi: 3100, pilot: 0, sure: false, detail: "OFDM a 45 portanti, 40 baud, di solito cifrato: contenuto non leggibile"),
        Echo(mode: "CIS-45", after: 16, guardMs: 14, turn: 30, lo: 2000, hi: 3100, pilot: 0, sure: false, detail: "OFDM a 45 portanti, 33,3 baud, di solito cifrato: contenuto non leggibile"),
        Echo(mode: "CIS-60", after: 22.5, guardMs: 5.625, turn: 28.125, lo: 2000, hi: 3100, pilot: 0, sure: false, detail: "OFDM a 60 portanti, 35,6 baud, di solito cifrato: contenuto non leggibile"),
        Echo(mode: "CIS-93", after: 32, guardMs: 13, turn: 45, lo: 2000, hi: 3100, pilot: 0, sure: false, detail: "OFDM a 93 portanti, 22,2 baud, di solito cifrato: contenuto non leggibile"),
        // ETSI ES 201 980, OFDM parameters: useful part Tu and guard interval Tg of the four robustness modes of DRM (elementary period 1/12000 s)
        Echo(mode: "DRM", after: 24, guardMs: 32 / 12, turn: 320 / 12, lo: 1800, hi: 3200, pilot: 0, sure: true, detail: "radio digitale (DRM), modo A: nome della stazione non ancora letto, audio non decodificato"),
        Echo(mode: "DRM", after: 256 / 12, guardMs: 64 / 12, turn: 320 / 12, lo: 1800, hi: 3200, pilot: 0, sure: true, detail: "radio digitale (DRM), modo B: nome della stazione non ancora letto, audio non decodificato"),
        Echo(mode: "DRM", after: 176 / 12, guardMs: 64 / 12, turn: 240 / 12, lo: 1800, hi: 3200, pilot: 0, sure: true, detail: "radio digitale (DRM), modo C: nome della stazione non ancora letto, audio non decodificato"),
        Echo(mode: "DRM", after: 112 / 12, guardMs: 88 / 12, turn: 200 / 12, lo: 1800, hi: 3200, pilot: 0, sure: true, detail: "radio digitale (DRM), modo D: nome della stazione non ancora letto, audio non decodificato"),
    ]
    /// Inside = coherence of the repeated stretch; outside = that of the rest of the round. Samples at 4000 per second.
    static func echo(_ u: [C], after: Double, guardMs: Double, turn: Double) -> (inside: Float, outside: Float, sigma: Float) {
        let l = after * 4, i = Int(l), f = Float(l - Double(i)), T = turn * 4, B = Int(T.rounded(.up)), n = u.count - i - 1
        guard n > Int(8 * T) else { return (0, 1, 1) }
        var s = [C](repeating: C(), count: B), c = [Float](repeating: 0, count: B)
        for j in 0..<n {
            let q = C(re: u[j + i].re * (1 - f) + u[j + i + 1].re * f, im: u[j + i].im * (1 - f) + u[j + i + 1].im * f), k = min(B - 1, Int(Double(j).truncatingRemainder(dividingBy: T)))
            s[k] = s[k] + u[j] * q.conj; c[k] += 1
        }
        let g = max(3, Int(guardMs * 4) - 2); var best: (Float, Float) = (0, 1)
        for a in 0..<B {
            var z = C(), y = C(), m: Float = 0, o: Float = 0
            for k in 0..<B { let p = (a + k) % B; if k < g { z = z + s[p]; m += c[p] } else if k > g + 4, k < B - 4 { y = y + s[p]; o += c[p] } }
            let v = z.mag / max(m, 1); if v > best.0 { best = (v, y.mag / max(o, 1)) }
        }
        return (best.0, best.1, 1 / (Float(n) * Float(g) / Float(B)).squareRoot())
    }

    /// The reference frequency of a DRM channel in the audio, from its three frequency pilots at 750, 2250 and 3000 Hz above it (ES 201 980, clause 8.4.2.1),
    /// searched on the untouched spectrum. All three must stand out as lines: two alone can be read the other way round, because in LSB the pilots
    /// arrive mirrored (x, x + 750, x + 2250) and any two of them fit two of the pattern. If the mirrored pattern fits as well, nothing is given:
    /// a false centre is worse than none.
    static func reference(_ p: Psd) -> Double? {
        let pilots = [750.0, 2250, 3000], mirrored = [0.0, 750, 2250], lo = 250.0, hi = 3350.0
        func line(_ f: Double) -> (ratio: Float, at: Double)? {
            let k = p.bin(f); guard f > lo, f < hi, k > 2, k + 2 < p.p.count, p.pass[k] else { return nil }
            var m = k; for j in k - 1...k + 1 where p.p[j] > p.p[m] { m = j }
            // a line is a peak: at the edge of the three bins the spectrum may still be rising, and the parabola would then throw the peak far away
            let a = p.p[m - 1], b = p.p[m], c = p.p[m + 1], d = a - 2 * b + c; guard b >= a, b >= c else { return nil }
            return (b / max(p.floor[m], 1e-20), (Double(m) + (d < 0 ? Double(max(-0.5, min(0.5, 0.5 * (a - c) / d))) : 0)) * p.hz)
        }
        func strong(_ at: Double, _ pattern: [Double]) -> [(ratio: Float, at: Double)]? {
            let l = pattern.compactMap { line(at + $0) }; return l.count == pattern.count && l.allSatisfy({ $0.ratio > 6 }) ? l : nil
        }
        var best: (score: Float, dc: Double)?
        for dc in stride(from: lo - 750, through: hi - 3000, by: p.hz) {
            guard let l = strong(dc, pilots) else { continue }
            // the three pilots must say the same centre
            let each = zip(pilots, l).map { $1.at - $0 }, s = l.map(\.ratio).reduce(0, +); guard each.max()! - each.min()! < 2 * p.hz else { continue }
            if s > best?.score ?? 0 { best = (s, each.reduce(0, +) / 3) }
        }
        guard let found = best else { return nil }
        for x in stride(from: lo, through: hi - 2250, by: p.hz) where strong(x, mirrored) != nil { return nil }
        return found.dc
    }

    // MARK: DPSK carriers at fixed spacing
    struct Comb { let mode: String, baud: Double, window: Int, gap: Double, count: ClosedRange<Int>, sure: Bool, detail: String }
    static let combs: [Comb] = [
        // codec2 1.2.0, fdmdv_internal.h: 50 baud, 75 Hz spacing, 16 DQPSK carriers and one BPSK in the centre
        Comb(mode: "FreeDV 1600", baud: 50, window: 160, gap: 75, count: 13...17, sure: true, detail: "17 portanti a 50 baud, voce digitale"),
        // Wavecom, "PACTOR-3": carriers at 480 + 120·n Hz, 100 baud, DBPSK or DQPSK, from 6 to 18 from the second level up
        Comb(mode: "PACTOR-3", baud: 100, window: 80, gap: 120, count: 6...18, sure: true, detail: "portanti ogni 120 Hz a 100 baud"),
        // sigidwiki.com, "CIS-12": 12 carriers every 200 Hz, 120 baud
        Comb(mode: "CIS-12", baud: 120, window: 40, gap: 200, count: 9...12, sure: false, detail: "12 portanti ogni 200 Hz a 120 baud, di solito cifrato: contenuto non leggibile"),
    ]
    /// For each frequency (six per spacing) and four symbol instants: how well the phase jumps sit on four points. Steady carriers count as zero.
    /// `x` in baseband around 1725 Hz, 4000 samples per second.
    static func dpsk(_ x: [C], _ m: Comb) -> [[Float]] {
        let T = 4000 / m.baud, W = m.window / 2, S = Int(Double(x.count - W) / T) - 1, n = Int(2950 / m.gap * 6); guard S > 60 else { return [] }
        var out = [[Float]](repeating: [Float](repeating: 0, count: 4), count: n)
        for q in 0..<n {
            let w = -2 * Double.pi * (250 + m.gap / 6 * Double(q) - 1725) / 4000, d = C(re: Float(cos(w)), im: Float(sin(w))); var r = C(re: 1), z = C(), p = [C](repeating: C(), count: x.count + 1)
            p.withUnsafeMutableBufferPointer { p in x.withUnsafeBufferPointer { x in for i in 0..<x.count { z = z + x[i] * r; p[i + 1] = z; r = r * d; if i & 255 == 255 { r = r.unit } } } }
            for h in 0..<4 {
                var last = C(), one = C(), four = C(), all: Float = 1e-20
                for s in 0..<S {
                    let a = Int((Double(s) + Double(h) / 4) * T), v = C(re: p[a + W].re - p[a].re, im: p[a + W].im - p[a].im)
                    if s > 0 { let e = v * last.conj, g = e.mag, u = e.unit, k = u * u, f = k * k; four = four + C(re: f.re * g, im: f.im * g); one = one + C(re: u.re * g, im: u.im * g); all += g }
                    last = v
                }
                out[q][h] = one.mag / all > 0.6 ? 0 : four.mag / all
            }
        }
        return out
    }
    static func comb(_ x: [C], _ m: Comb) -> (n: Int, lo: Double, hi: Double, q: Float)? {
        let v = dpsk(x, m); guard !v.isEmpty else { return nil }
        let at = { (k: Int, h: Int) -> Float in k >= 0 && k < v.count ? v[k][h] : 0 }
        let lim: Float = 0.25; var best: (n: Int, lo: Double, hi: Double, q: Float)?
        for h in 0..<4 { for o in 0..<6 {
            let c = stride(from: o, to: v.count, by: 6).map { (250 + m.gap / 6 * Double($0), at($0, h), at($0, (h + 2) & 3), max(at($0 - 3, h), at($0 + 3, h))) }
            // the phase is clean only at the centre of the symbol, and halfway between two carriers there is nothing
            let on = c.map { $0.1 > lim && $0.1 > $0.2 + 0.08 }, n = on.filter { $0 }.count; guard m.count.contains(n) else { continue }
            let a = on.firstIndex(of: true)!, z = on.lastIndex(of: true)!; guard z - a + 1 <= m.count.upperBound, n * 4 >= (z - a + 1) * 3 else { continue }
            let mid = c[a...z].map(\.3).reduce(0, +) / Float(z - a + 1), q = (a...z).filter { on[$0] }.map { c[$0].1 }.reduce(0, +) / Float(n)
            guard mid < 0.6 * q else { continue }
            if n > best?.n ?? 0 || n == best?.n && q > best!.q { best = (n, c[a].0, c[z].0, q) }
        } }
        return best
    }

    // MARK: search
    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        // occupied width, background removed: where the spectrum exceeds an eighth of its high part
        var e = stride(from: 250.0, to: 3300, by: 50).map { ($0, psd.avg($0, $0 + 50)) }; let up = e.map(\.1).sorted(), base = up[up.count / 6]
        if base * 2 < up[up.count - 6] { for i in e.indices { e[i].1 = max(0, e[i].1 - base) } }
        let lim = e.map(\.1).sorted(by: >).prefix(10).reduce(0, +) / 80
        let on = e.filter { $0.1 > lim }.map(\.0); guard let a = on.first, let z = on.last else { return [] }
        let wide = z + 50 - a
        func hit(_ m: String, _ lo: Double, _ hi: Double, _ sure: Bool, _ q: Double, _ d: String) -> Hit {
            var h = Hit(mode: m, lo: lo, hi: hi, certainty: sure ? .verified : .probable, score: q, detail: d); h.snr = psd.snr(lo, hi); return h
        }
        if wide > 650 {
            var w = hann(6); let g = 1 / w.reduce(0, +); for i in w.indices { w[i] *= g }
            let u = baseband(x, (a + z + 50) / 2, w, step: 2).map { $0.unit }
            var top: (q: Float, m: Echo)?
            for m in echoes where wide > m.lo && wide < m.hi {
                let r = echo(u, after: m.after, guardMs: m.guardMs, turn: m.turn)
                guard r.inside > max(0.14, 9 * r.sigma), r.outside < 0.3 * r.inside, r.inside > top?.q ?? 0 else { continue }
                // nearby durations must not fit equally well
                let near = [0.93, 1.07].map { echo(u, after: m.after * $0, guardMs: m.guardMs, turn: m.turn).inside }.max()!, slow = echo(u, after: m.after, guardMs: m.guardMs, turn: m.turn * 1.04).inside
                guard near < 0.6 * r.inside, slow < 0.6 * r.inside else { continue }
                if m.pilot > 0 { let p = echo(u, after: m.pilot, guardMs: m.after, turn: m.pilot); guard p.inside > 0.4 * r.inside, p.outside < 0.6 * p.inside else { continue } }
                top = (r.inside, m)
            }
            if let t = top { return [hit(t.m.mode, a, z + 50, t.m.sure, Double(min(1, t.q * 2)), t.m.detail)] }
        }
        var w = hann(4); let g = 1 / w.reduce(0, +); for i in w.indices { w[i] *= g }
        let tail = baseband(Array(x.suffix(Int(6 * FS))), 1725, w, step: 2)
        // multi-carrier modems transmit almost continuously: short pulses and sweeps have regular lines too, but are silent most of the time
        let bits = stride(from: 0, to: tail.count - 199, by: 200).map { i in tail[i..<i + 200].reduce(Float(0)) { $0 + $1.mag2 } }, all = bits.reduce(0, +)
        guard bits.sorted(by: >).prefix(bits.count / 5).reduce(0, +) < 0.55 * all else { return [] }
        for m in combs where wide > m.gap * Double(m.count.lowerBound - 2) {
            if let c = comb(tail, m) { return [hit(m.mode, c.lo - m.gap / 2, c.hi + m.gap / 2, m.sure, Double(c.q), m.detail)] }
        }
        return []
    }
}
