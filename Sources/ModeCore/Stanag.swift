import Foundation
import CWCore
import Vectors

/// STANAG 4285: 2400 symbols/s, frame of 256 = 80 of sync + 32 data, 16 known, 32, 16, 32, 16, 32.
enum Stanag {
    static let sync: [Float] = { var s = [1, 1, 0, 1, 0], o: [Float] = []; for _ in 0..<80 { o.append(s[4] == 1 ? -1 : 1); s = [s[2] ^ s[4]] + s[0..<4] }; return o }()
    /// Rotation of each symbol after the sync, in eighths of a turn.
    static let scramble: [Int] = { var s = [Int](repeating: 1, count: 9), o: [Int] = []; for _ in 0..<176 { o.append(s[6] * 4 + s[7] * 2 + s[8]); for _ in 0..<3 { s = [s[4] ^ s[8]] + s[0..<8] } }; return o }()
    static func isKnown(_ n: Int) -> Bool { n < 80 || (n - 80) % 48 >= 32 }
    static func turn(_ k: Int) -> C { let a = Float(k) * .pi / 4; return C(re: cos(a), im: sin(a)) }

    /// Where the frame begins (in half symbols) and how far the carrier is from `r`; q = peak relative to the average.
    static func find(_ r: [C], hz: [Double]) -> (at: Int, hz: Double, q: Float) {
        let frames = min(60, r.count / 512 - 1); guard frames > 4 else { return (0, 0, 0) }
        var best: (at: Int, hz: Double, q: Float) = (0, 0, 0)
        for f in hz {
            let p = (0..<80).map { j -> C in let a = -2 * Double.pi * f * Double(j) / 2400; return C(re: Float(cos(a)) * sync[j], im: Float(sin(a)) * sync[j]) }
            var sum = [Float](repeating: 0, count: 512)
            for k in 0..<512 { for n in 0..<frames {
                let o = k + 512 * n; if o + 160 > r.count { break }
                var s = C(), e: Float = 1e-20; for j in 0..<80 { let v = r[o + 2 * j]; s = s + v * p[j]; e += v.mag2 }
                sum[k] += s.mag2 / e
            } }
            let m = sum.reduce(0, +) / 512, top = sum.indices.max { sum[$0] < sum[$1] }!
            if sum[top] / m > best.q { best = (top, f, sum[top] / m) }
        }
        return best
    }

    /// Rate 1/2 code of length 7 with no known initial state. `fit` = share of the received bits that the code explains.
    static func viterbi(_ s: [Float]) -> (bits: [UInt8], fit: Float) {
        let n = s.count / 2; guard n > 64 else { return ([], 0) }
        let A = 0x6d, B = 0x4f
        let oa = (0..<128).map { Float(($0 & A).nonzeroBitCount & 1 == 1 ? 1 : -1) }, ob = (0..<128).map { Float(($0 & B).nonzeroBitCount & 1 == 1 ? 1 : -1) }
        var m = [Float](repeating: 0, count: 64), w = m, from = [UInt8](repeating: 0, count: n * 64)
        for i in 0..<n {
            let x = s[2 * i], y = s[2 * i + 1]; var t = -Float.infinity
            for st in 0..<64 {
                let p0 = st >> 1, r0 = st, r1 = st | 64
                let a = m[p0] + oa[r0] * x + ob[r0] * y, b = m[p0 + 32] + oa[r1] * x + ob[r1] * y
                if a >= b { w[st] = a } else { w[st] = b; from[i * 64 + st] = 1 }
                t = max(t, w[st])
            }
            for st in 0..<64 { m[st] = w[st] - t }
        }
        var st = m.indices.max { m[$0] < m[$1] }!, bits = [UInt8](repeating: 0, count: n), ok = 0, all = 0
        for i in stride(from: n - 1, through: 0, by: -1) {
            bits[i] = UInt8(st & 1); let r = st | (from[i * 64 + st] == 1 ? 64 : 0)
            for (v, o) in [(s[2 * i], oa[r]), (s[2 * i + 1], ob[r])] where v != 0 { all += 1; if v * o > 0 { ok += 1 } }
            st = r >> 1
        }
        return (bits, Float(ok) / Float(max(1, all)))
    }
    /// How sure each bit of `viterbi` is: by how much the best path with that bit beats the best one with the opposite bit. About twenty times the strength of the received bits
    /// when all is well, next to nothing where the signal was missing and the code made the bit up.
    static func margins(_ s: [Float]) -> [Float] {
        let n = s.count / 2, w = n * 64; guard n > 0 else { return [] }
        let sign = (0..<128).map { r -> (Float, Float) in ((r & 0x6d).nonzeroBitCount & 1 == 1 ? 1 : -1, (r & 0x4f).nonzeroBitCount & 1 == 1 ? 1 : -1) }
        // both polynomials have the oldest and the newest bit: the four branches between a pair of states and the next pair differ only in sign
        let sa = (0..<32).map { sign[2 * $0].0 }, sb = (0..<32).map { sign[2 * $0].1 }
        var ahead = [Float](repeating: 0, count: w), m = [Float](repeating: 0, count: 64), q = m, out = [Float](repeating: 0, count: n)
        s.withUnsafeBufferPointer { s in ahead.withUnsafeMutableBufferPointer { f in sa.withUnsafeBufferPointer { sa in sb.withUnsafeBufferPointer { sb in
            for i in 0..<n {
                let x = s[2 * i], y = s[2 * i + 1]; var t = -Float.infinity
                for j in 0..<32 { let d = sa[j] * x + sb[j] * y, a = m[j], b = m[j + 32]; q[2 * j] = max(a + d, b - d); q[2 * j + 1] = max(a - d, b + d); t = max(t, q[2 * j], q[2 * j + 1]) }
                for k in 0..<64 { m[k] = q[k] - t; f[i * 64 + k] = m[k] }
            }
            for k in 0..<64 { m[k] = 0 }
            for i in stride(from: n - 1, through: 0, by: -1) {
                var zero = -Float.infinity, one = zero, t = zero
                for j in 0..<32 { zero = max(zero, f[i * 64 + 2 * j] + m[2 * j]); one = max(one, f[i * 64 + 2 * j + 1] + m[2 * j + 1]) }
                out[i] = abs(one - zero)
                let x = s[2 * i], y = s[2 * i + 1]
                for j in 0..<32 { let d = sa[j] * x + sb[j] * y, a = m[2 * j], b = m[2 * j + 1]; q[j] = max(a + d, b - d); q[j + 32] = max(a - d, b + d); t = max(t, q[j], q[j + 32]) }
                for k in 0..<64 { m[k] = q[k] - t }
            }
        } } } }
        return out
    }
    /// 32-row interleaver: row i delays by i·step rounds, and the bits enter it in the order 0, 9, 18…
    static func unweave(_ s: [Float], step: Int) -> [Float] {
        let rounds = s.count / 32 - 31 * step; guard rounds > 0 else { return [] }
        var o = [Float](repeating: 0, count: rounds * 32)
        for t in 0..<rounds { for k in 0..<32 { let row = 9 * k % 32; o[t * 32 + k] = s[(t + row * step) * 32 + row] } }
        return o
    }
}

/// Baseband half symbols, continuously: mixer and three-phase filter (8000 → 4800 samples/s; with `slow`, for 1200 baud, → 2400).
final class HalfSymbols {
    private let step: Double, taps: [[Float]]
    private var a: [Float] = [], b: [Float] = [], base = 0, k = 0, n = 0
    private let L: Int, up: Int, order: [Int]
    init(_ fc: Double, slow: Bool = false) {
        step = 2 * Double.pi * fc / FS; let L = slow ? 85 : 43; self.L = L; up = slow ? 10 : 5; order = slow ? [0, 1, 2] : [0, 2, 1]       // 5k/3 has remainder 0, 2/3, 1/3
        taps = (0..<3).map { ph in
            let w = (0..<L).map { i -> Float in
                let u = Double(i - L / 2) - Double(ph) / 3, c = 2 * Double.pi * (slow ? 700 : 1400) / FS, s = abs(u) < 1e-9 ? 1 : sin(c * u) / (c * u)
                return Float(s * (0.54 + 0.46 * cos(2 * .pi * u / Double(L + 1))))
            }
            let g = w.reduce(0, +); return w.map { $0 / g }
        }
    }
    func push(_ x: [Float]) -> [C] {
        for v in x { let p = (step * Double(n)).truncatingRemainder(dividingBy: 2 * .pi); a.append(v * Float(cos(p))); b.append(-v * Float(sin(p))); n += 1 }
        var o: [C] = []
        while true {
            let i = k * up / 3 - base, ph = order[k % 3]
            guard i + L <= a.count else { break }
            var z = C(); vDSP_dotpr(Array(a[i..<i + L]), 1, taps[ph], 1, &z.re, vDSP_Length(L)); vDSP_dotpr(Array(b[i..<i + L]), 1, taps[ph], 1, &z.im, vDSP_Length(L))
            o.append(z); k += 1
        }
        let d = min(a.count, k * up / 3 - base); if d > 4000 { a.removeFirst(d); b.removeFirst(d); base += d }
        return o
    }
}

/// Frame for the equaliser: `known` = value of the symbol where known; `rot` = scrambling to remove from the data.
struct SymbolFrame {
    let known: [C?], rot: [C]
    static let stanag = SymbolFrame(known: (0..<256).map { m in m < 80 ? C(re: Stanag.sync[m]) : Stanag.isKnown(m) ? Stanag.turn(Stanag.scramble[m - 80]) : nil },
                                    rot: (0..<256).map { $0 < 80 ? C(re: 1) : Stanag.turn(Stanag.scramble[$0 - 80]) })
}
/// Decision-feedback equaliser (RLS), trained by the known symbols of each frame.
final class StanagDemod {
    private static let F = 21, D = 4, N = 25
    private let M: Int, lam: Float
    private let frame: (Int) -> SymbolFrame
    private var r: [C], n = 0, turn = 0, scale: Float
    private var h = [C](repeating: C(), count: N), P = [C](repeating: C(), count: N * N), u = [C](repeating: C(), count: N), k = [C](repeating: C(), count: N), past = [C](repeating: C(), count: D)
    private var phase: Float = 0, dphase: Float = 0, seed: UInt32 = 1
    private(set) var noise: Float = 0.5
    /// Error on the known symbols alone: with many levels the decisions look good even on noise.
    private(set) var known: Float = 0.5
    private let points: [C]
    /// `r` begins at the start of a frame. `M` = phases used for the decisions; 0 = it learns only from the known symbols. `points`: the places of the data, when they are not phases.
    init(_ r: [C], _ M: Int, lam: Float = 0.997, points: [C] = [], frame: @escaping (Int) -> SymbolFrame = { _ in .stanag }) {
        self.M = M; self.points = points; self.frame = frame; self.lam = lam; self.r = [C](repeating: C(), count: Self.F / 2 + 2) + r
        scale = 1 / max(r.map { $0.mag2 }.reduce(0, +) / Float(max(1, r.count)), 1e-20).squareRoot()
        loosen()
    }
    private func loosen() { for i in P.indices { P[i] = C() }; for i in 0..<Self.N { P[i * Self.N + i].re = 10 } }
    private func dither() -> Float { seed = seed &* 1664525 &+ 1013904223; return (Float(seed >> 8) / Float(1 << 24) - 0.5) * (points.count > 8 ? 0.08 : 0.3) }

    /// Data symbols without scrambling (128 per frame in 4285), whole frames only.
    func push(_ new: [C]) -> [(z: C, noise: Float)] {
        r += new
        let F = Self.F, D = Self.D, N = Self.N, lam = self.lam
        var out: [(z: C, noise: Float)] = [], o = 2
        while true {
            let f = frame(turn), len = f.rot.count; guard o + 2 * len + F + 2 <= r.count else { break }
            turn += 1
            let pw = r[o..<o + 2 * len].reduce(Float(0)) { $0 + $1.mag2 } / Float(2 * len); scale = turn == 1 ? 1 / max(pw, 1e-20).squareRoot() : 0.8 * scale + 0.2 / max(pw, 1e-20).squareRoot()
            for m in 0..<len {
                let rot = f.rot[m], c = cos(phase) * scale, s = -sin(phase) * scale
                for i in 0..<F { u[i] = r[o + 2 * m + i] * C(re: c, im: s) + C(re: dither(), im: dither()) }
                for i in 0..<D { u[F + i] = past[i] }
                var z = C(); for i in 0..<N { z = z + h[i].conj * u[i] }
                var d: C, learn = true
                if let k = f.known[m] { d = k }
                else {
                    let y = z * rot.conj; out.append((y, noise)); learn = M > 0
                    if learn, !points.isEmpty { var b = (Float.infinity, C()); for p in points { let e = C(re: p.re - y.re, im: p.im - y.im).mag2; if e < b.0 { b = (e, p) } }; d = b.1 * rot }
                    else if learn { let q = Float(M), a = (atan2(y.im, y.re) / (2 * .pi) * q).rounded() / q * 2 * .pi; d = C(re: cos(a), im: sin(a)) * rot } else { d = z }
                }
                past.insert(d, at: 0); past.removeLast()
                n += 1
                if n > 60 { phase += dphase; if phase > .pi { phase -= 2 * .pi } else if phase < -.pi { phase += 2 * .pi } }
                guard learn else { continue }
                let e = C(re: d.re - z.re, im: d.im - z.im); noise = 0.98 * noise + 0.02 * min(2, e.mag2); if f.known[m] != nil { known = 0.97 * known + 0.03 * min(2, e.mag2) }
                if n > 60 { let pe = z * d.conj, err = atan2(pe.im, pe.re); dphase = max(-0.05, min(0.05, dphase + 0.0005 * err)); phase += 0.03 * err }
                var den = lam
                for i in 0..<N { var s = C(); for j in 0..<N { s = s + P[i * N + j] * u[j] }; k[i] = s }
                for i in 0..<N { den += (u[i].conj * k[i]).re }
                let ke = e.conj, inv = 1 / den, il = 1 / lam
                for i in 0..<N { h[i] = h[i] + C(re: k[i].re * inv, im: k[i].im * inv) * ke }
                for i in 0..<N {
                    let ki = C(re: k[i].re * inv, im: k[i].im * inv)
                    for j in i..<N { let v = ki * k[j].conj, c = C(re: (P[i * N + j].re - v.re) * il, im: i == j ? 0 : (P[i * N + j].im - v.im) * il); P[i * N + j] = c; P[j * N + i] = c.conj }
                }
            }
            o += 2 * len
            // the clocks are not equal: when the signal slides in the filter, the reading moves by half a symbol
            var g: Float = 0, w: Float = 0; for i in 0..<F { let v = h[i].mag2; g += v * Float(i - F / 2); w += v }
            if n > 2560, w > 0, abs(g / w) > 3 {
                if g > 0 { for i in 0..<F - 1 { h[i] = h[i + 1] }; h[F - 1] = C(); o += 1 } else { for i in stride(from: F - 1, to: 0, by: -1) { h[i] = h[i - 1] }; h[0] = C(); o -= 1 }
                loosen()
            }
        }
        r.removeFirst(o - 2)
        return out
    }
}

/// Continuously reads a STANAG 4285, or a STANAG 4529, which is the same thing at half the speed (`slow`): finds speed and interleaver by itself, then shows the text or says what is going by.
final class StanagReader {
    /// `step` 0 = no correction and no interleaver; `cut` = one bit in four is not transmitted (rate 2/3 code).
    struct Plan { let bits: Int, step: Int, rep: Int, rate: Int, long: Bool; var cut = false; var raw: Bool { step == 0 } }
    /// 2400 bit/s: the second T2 is suppressed at the interleaver output, as in MIL-STD-188-110, 5.3.2.3.3 a.
    static let plans: [Plan] = [(1, 12, 1, 600, true), (1, 1, 1, 600, false), (1, 12, 2, 300, true), (1, 1, 2, 300, false), (1, 12, 4, 150, true), (1, 1, 4, 150, false), (1, 12, 8, 75, true), (1, 1, 8, 75, false), (2, 24, 1, 1200, true), (2, 2, 1, 1200, false)]
        .map { Plan(bits: $0.0, step: $0.1, rep: $0.2, rate: $0.3, long: $0.4) } + [Plan(bits: 3, step: 48, rep: 1, rate: 2400, long: true, cut: true), Plan(bits: 3, step: 4, rep: 1, rate: 2400, long: false, cut: true)]
        + (1...3).map { Plan(bits: $0, step: 0, rep: 1, rate: 1200 * $0, long: false) }
    static let modes = ["STANAG 4285", "STANAG 4529"]
    /// Three bits → eighths of a turn: 001 000 010 011 111 110 100 101 around from symbol 0.
    static let tribit = [1, 0, 2, 3, 6, 7, 5, 4]
    /// Puts a zero back in place of the suppressed bits.
    static func patch(_ s: [Float], _ p: Plan) -> [Float] { p.cut ? stride(from: 0, through: s.count - 3, by: 3).flatMap { [s[$0], s[$0 + 1], s[$0 + 2], 0] } : s }
    let id: Int, slow: Bool
    private(set) var hz = 0.0, plan: Plan?, over = false, detail = "modem PSK 2400 baud, trama riscontrata", text = ""
    private var half: HalfSymbols, wait: [C] = [], demod: StanagDemod?, tryAt = 0, soft: [Float] = [], coded: [Float] = [], bits: [UInt8] = [], badFor = 0

    /// `audio` is what has already gone by. Nil if the framing is not really there.
    init?(id: Int, audio: [Float], slow: Bool = false) {
        self.id = id; self.slow = slow; let pace = slow ? 0.5 : 1
        guard audio.count >= Int(8 * FS) else { return nil }
        // the radio may be tuned to one side: the carrier is searched across the whole band
        let probe = Array(audio.suffix(Int(10 * FS))), lock = NSLock(); var top: (fc: Double, q: Float) = (0, 0)
        DispatchQueue.concurrentPerform(iterations: slow ? 35 : 25) { i in
            let fc = 600 + Double(i) * 100 * (slow ? 0.55 : 1), b = Stanag.find(HalfSymbols(fc, slow: slow).push(probe), hz: stride(from: -48.0, through: 48, by: 12).map { $0 })
            lock.lock(); if b.q > top.q { top = (fc + b.hz * pace, b.q) }; lock.unlock()
        }
        guard top.q > 3.5 else { return nil }
        let fine = Stanag.find(HalfSymbols(top.fc, slow: slow).push(probe), hz: stride(from: -8.0, through: 8, by: 2).map { $0 })
        hz = top.fc + fine.hz * pace; half = HalfSymbols(hz, slow: slow); if slow { detail = "modem PSK 1200 baud, trama riscontrata" }
        let r = half.push(audio), at = Stanag.find(r, hz: [0]).at
        wait = Array(r[at...]); hunt()
    }

    func push(_ x: [Float]) {
        let r = half.push(x)
        if let d = demod {
            take(d.push(r)); read()
            badFor = d.noise > 0.8 ? badFor + x.count : 0; if badFor > Int(20 * FS) { over = true }
        } else { wait += r; if wait.count - tryAt > (slow ? 4800 : 4800 * 4) { hunt() } }
    }

    static func bitsOf(_ z: C, _ noise: Float, _ n: Int) -> [Float] {
        let w = 1 / max(noise, 0.03)
        if n == 3 { return Mil110.soft(z, noise, 3, tribit) }
        // 00 → 0°, 01 → 90°, 11 → 180°, 10 → 270°
        return n == 1 ? [-z.re * w] : [-(z.re + z.im) * w, (z.im - z.re) * w]
    }
    private func take(_ s: [(z: C, noise: Float)]) {
        guard let p = plan else { return }
        let n = s.flatMap { Self.bitsOf($0.z, $0.noise, p.bits) }
        if p.raw { bits += n.map { $0 > 0 ? 1 : 0 }; return }
        soft += Self.patch(n, p)
        let u = Stanag.unweave(soft, step: p.step); guard !u.isEmpty else { return }
        soft.removeFirst(u.count); coded += Self.fold(u, p.rep)
    }
    static func fold(_ u: [Float], _ rep: Int) -> [Float] {
        guard rep > 1 else { return u }
        return stride(from: 0, through: u.count - 2 * rep, by: 2 * rep).flatMap { b in (0..<2).map { q in (0..<rep).reduce(Float(0)) { $0 + u[b + q + 2 * $1] } } }
    }
    /// Tries the speeds on what has arrived: the right one is the only one in which the code explains the bits.
    private func hunt() {
        tryAt = wait.count
        if wait.count > 4800 * 60 { detail = "velocità non riconosciuta, contenuto non leggibile"; wait.removeFirst(512 * 280); tryAt = 0 }
        let see = StanagDemod(wait, 0).push([]).dropFirst(128 * 8).map { $0.z.unit }; guard see.count > 128 * 20 else { return }
        func moment(_ p: Int) -> Float { var s = C(); for v in see { var w = v; for _ in 1..<p { w = w * v }; s = s + w }; return s.mag / Float(see.count) }
        let n = moment(2) > 0.25 ? 1 : moment(4) > 0.2 ? 2 : 3
        if n == 3, see.count > 128 * 90 { detail = moment(8) > 0.12 ? "8 fasi, codice non riconosciuto: contenuto non leggibile" : "segnale debole: contenuto non leggibile" }
        let d = StanagDemod(wait, 1 << n), z = d.push([]), s = z.flatMap { Self.bitsOf($0.z, $0.noise, n) }
        var best: (fit: Float, plan: Plan)?, second: Float = 0, idle = false
        for p in Self.plans where p.bits == n && !p.raw && !(slow && p.rep == 8) {
            // the equaliser's start-up does not count
            let c = Self.fold(Stanag.unweave(Self.patch(Array(s.dropFirst(n == 3 ? 768 : 256)), p), step: p.step), p.rep); guard c.count > 600 else { continue }
            let v = Stanag.viterbi(Array(c.suffix(4000))), ones = v.bits.reduce(0) { $0 + Int($1) }
            // all equal: it is idle, and then every speed fits
            guard ones > v.bits.count / 50, ones < v.bits.count * 49 / 50 else { idle = idle || v.fit > 0.97; continue }
            if v.fit > best?.fit ?? 0 { second = best?.fit ?? 0; best = (v.fit, p) } else { second = max(second, v.fit) }
        }
        if idle, best?.fit ?? 0 < 0.94 { detail = "a riposo, nessun dato in transito"; return }
        guard let b = best, b.fit > 0.94, b.fit - second > 0.02 else {
            // without correction there is no code to check: it counts only if the bits, just as they are, give characters or a cipher's sync
            guard let p = Self.plans.first(where: { $0.bits == n && $0.raw }), s.count > 6000 else { return }
            let (what, _) = StanagText.read(s.dropFirst(256 * n).map { $0 > 0 ? 1 : 0 }); guard ["telescrivente", "ASCII", "cifrato"].contains(where: { what.hasPrefix($0) }) else { return }
            plan = p; demod = d; wait = []; take(z); read(); return
        }
        // while the long interleaver fills up, its rows of zeros agree with every short one: wait until they are gone, or until the long one can be tried
        let last = s.suffix(2560 * n), ones = last.reduce(0) { $0 + ($1 > 0 ? 1 : 0) }, far = Self.plans.first { $0.bits == n && $0.long }!
        if !b.plan.long, s.count * (far.cut ? 4 : 3) / 3 < 31 * 32 * far.step + 4000, ones * 10 < last.count * 4 || ones * 10 > last.count * 6 { return }
        plan = b.plan; demod = d; wait = []; take(z); read()
    }
    private func read() {
        guard let p = plan else { return }
        defer { if bits.count > 40_000 { bits.removeFirst(bits.count - 30_000) } }
        let rate = slow ? p.rate / 2 : p.rate
        if p.raw { let (what, t) = StanagText.read(bits); text = String(t.suffix(4000)); detail = "\(rate) bit/s senza correzione" + (what.isEmpty ? "" : ", " + what); return }
        guard coded.count > 400 else { return }
        // decoding includes a bit of the past, and the bits far from the end are kept
        let v = Stanag.viterbi(coded), from = bits.isEmpty ? 0 : 100, to = v.bits.count - 60
        guard to > from else { return }
        bits += v.bits[from..<to]; coded.removeFirst(2 * (to - 100))
        let (what, t) = StanagText.read(bits)
        text = String(t.suffix(4000)); detail = "\(rate) bit/s, intercalatore \(p.long ? "lungo" : "corto")" + (what.isEmpty ? "" : ", " + what)
    }
}

/// What the bits carry: teleprinter characters, ASCII, idle or cipher.
enum StanagText {
    static func read(_ b: [UInt8]) -> (String, String) {
        guard b.count > 300 else { return ("", "") }
        let ones = b.reduce(0) { $0 + Int($1) }
        if ones > b.count * 199 / 200 || ones < b.count / 200 { return ("a riposo", "") }
        var best: (bad: Double, n: Int, c: [Int])?
        for n in [5, 8, 7] {
            let (c, bad) = frames(b, n), q = Double(bad) / Double(max(1, c.count + bad))
            if c.count >= 20, q < best?.bad ?? 0.06 { best = (q, n, c) }
        }
        if let g = best {
            if g.n == 5 { return ("telescrivente a 5 bit", baudot(g.c)) }
            let t = g.c.map { $0 & 127 }, good = t.filter { $0 >= 32 && $0 < 127 || $0 == 10 || $0 == 13 }.count
            if good * 10 > t.count * 9 { return ("ASCII a \(g.n) bit", String(String.UnicodeScalarView(t.compactMap { $0 == 13 || $0 != 10 && ($0 < 32 || $0 == 127) ? nil : UnicodeScalar($0) }))) }
        }
        if let p = keyed(b) { return ("cifrato (sincronismo KW-46 ogni \(p) bit): il contenuto non si può leggere", "") }
        return ("flusso senza caratteri riconoscibili, probabilmente cifrato", "")
    }
    /// Asynchronous characters: a start bit at 0, n bits least significant first, at least one stop bit at 1.
    static func frames(_ b: [UInt8], _ n: Int) -> ([Int], Int) {
        var i = 0, o: [Int] = [], bad = 0
        // start after an idle, if there is one: in mid-character the lock would be random
        var run = 0; for (k, v) in b.enumerated() { run = v == 1 ? run + 1 : 0; if run == n + 3 { i = k; break } }
        while i + n + 2 <= b.count {
            if b[i] == 1 { i += 1; continue }
            if b[i + n + 1] == 1 { o.append((0..<n).reduce(0) { $0 | Int(b[i + 1 + $1]) << $1 }); i += n + 2 } else { bad += 1; i += 1 }
        }
        return (o, bad)
    }
    static func baudot(_ c: [Int]) -> String {
        let l = Array("\0E\nA SIU\rDRJNFCKTZLWHYPQOBG\0MXV\0"), f = Array("\03\n- '87\r$4\0,!:(5+)2#6019?&\0./;\0")
        var fig = false, t = ""
        for v in c {
            if v == 27 { fig = true; continue }; if v == 31 { fig = false; continue }
            let x = (fig ? f : l)[v]
            // a new line returns to letters: senders often take it for granted
            if x == "\n" { fig = false }; if x != "\r", x != "\0" { t.append(x) }
        }
        return t
    }
    /// KW-46: one bit in every 7 (or 8) follows the public register x³¹ + x³ + 1. Used only to say that it is a cipher.
    static func keyed(_ b: [UInt8]) -> Int? {
        for p in [7, 8] { for o in 0..<p {
            let s = stride(from: o, to: b.count, by: p).map { b[$0] }; guard s.count > 100 else { continue }
            // bits that are almost all equal follow any register: KW-46 is balanced
            let ones = s.reduce(0) { $0 + Int($1) }; guard ones * 10 > s.count * 3, ones * 10 < s.count * 7 else { continue }
            for lag in [3, 28] { let n = s.count - 31, hit = (31..<s.count).filter { s[$0] == s[$0 - lag] ^ s[$0 - 31] }.count; if Double(hit) > 0.85 * Double(n) { return p } }
        } }
        return nil
    }
}
public enum StanagProbe {
    /// Transmitter for the bench: text → 5N1 → code → interleaver → frame → 8 kHz audio.
    public static func make(_ bits: [UInt8], plan k: Int, fc: Double, slow: Bool = false) -> [Float] {
        let p = StanagReader.plans[k]; var reg = 0, c: [UInt8] = []
        for b in bits { reg = (reg << 1 | Int(b)) & 127; let q = [UInt8((reg & 0x6d).nonzeroBitCount & 1), UInt8((reg & 0x4f).nonzeroBitCount & 1)]; for _ in 0..<p.rep { c += q } }
        if p.raw { c = bits }
        let rounds = c.count / 32; var o = [UInt8](repeating: 0, count: (rounds + 31 * p.step) * 32)
        for t in 0..<rounds { for j in 0..<32 { let row = 9 * j % 32; o[(t + row * p.step) * 32 + row] = c[t * 32 + j] } }
        if p.raw { o = c }; if p.cut { o = o.indices.filter { $0 % 4 != 3 }.map { o[$0] } }
        var sym: [C] = [], i = 0
        while i + 128 * p.bits <= o.count { for m in 0..<256 {
            if m < 80 { sym.append(C(re: Stanag.sync[m])); continue }
            var d = 0; if !Stanag.isKnown(m) { d = p.bits == 3 ? StanagReader.tribit[Int(o[i]) * 4 + Int(o[i + 1]) * 2 + Int(o[i + 2])] : p.bits == 1 ? Int(o[i]) * 4 : [0, 2, 6, 4][Int(o[i]) * 2 + Int(o[i + 1])]; i += p.bits }
            sym.append(Stanag.turn(d + Stanag.scramble[m - 80]))
        } }
        return (0..<sym.count * (slow ? 20 : 10) / 3).map { n in
            let u = Double(n) * (slow ? 0.15 : 0.3); var z = C()
            for j in max(0, Int(u) - 6)...min(sym.count - 1, Int(u) + 6) { let t = u - Double(j), w = Float((abs(t) < 1e-9 ? 1 : sin(.pi * t) / (.pi * t)) * (0.5 + 0.5 * cos(.pi * t / 7))); z.re += sym[j].re * w; z.im += sym[j].im * w }
            let a = 2 * Double.pi * fc * Double(n) / 8000; return 0.2 * (z.re * Float(cos(a)) - z.im * Float(sin(a)))
        }
    }
    /// Every speed, at several noise levels and with an echo: how much of the text comes back right.
    public static func bench() {
        let msg = "THE QUICK BROWN FOX JUMPS OVER THE LAZY DOG ", l = Array("\0E\nA SIU\rDRJNFCKTZLWHYPQOBG\0MXV\0")
        var rng: UInt64 = 7; func u() -> Double { rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17; return (Double(rng >> 11) + 1) / 9007199254740994 }
        func noise() -> Float { Float((-2 * log(u())).squareRoot() * cos(2 * .pi * u())) }
        let slow = CommandLine.arguments.contains("--4529"), only = CommandLine.arguments.firstIndex(of: "--phases").flatMap { Int(CommandLine.arguments[$0 + 1]) }
        for (k, p) in StanagReader.plans.enumerated() where (only == nil || p.bits == only) && !(slow && p.rep == 8) {
            let chars = p.rate * (slow ? 45 : 60) / 7
            var b = [UInt8](repeating: 1, count: 20); for i in 0..<chars { let v = l.firstIndex(of: Array(msg)[i % msg.count])!; b.append(0); for j in 0..<5 { b.append(UInt8(v >> j & 1)) }; b.append(1) }
            let clean = make(b, plan: k, fc: 1735, slow: slow)
            // noise measured in 2500 Hz: signal power 0.02
            var row = "\(slow ? p.rate / 2 : p.rate) \(p.raw ? "nudo" : p.long ? "lungo" : "corto"):"
            for snr in (p.bits == 3 ? [20.0, 15, 12, 10, 8] : [20.0, 8, 4, 1, -2]) {
                let sg = Float((0.02 * 4000 / 2500 / pow(10, snr / 10)).squareRoot())
                let x = clean.indices.map { i in clean[i] + (i > 12 ? 0.35 * clean[i - 12] : 0) + sg * noise() }
                var t = ""; if let r = StanagReader(id: 0, audio: Array(x.prefix(80_000)), slow: slow) { for i in stride(from: 80_000, to: x.count, by: 20_000) { r.push(Array(x[i..<min(x.count, i + 20_000)])) }; t = r.text }
                let words = t.split(separator: " "), good = words.filter { msg.contains($0) }.count
                row += String(format: "  %.0f dB %d%%(%d)", snr, words.isEmpty ? 0 : good * 100 / words.count, words.count)
            }
            print(row)
        }
        var r = [UInt8](); for _ in 0..<20_000 { r.append(UInt8(rng >> 20 & 1)); _ = u() }
        print("caso:", StanagText.read(r).0)
        var s = [UInt8](repeating: 1, count: 31); while s.count < 3000 { s.append(s[s.count - 28] ^ s[s.count - 31]) }
        print("KW-46:", StanagText.read(r.indices.map { $0 % 7 == 3 ? s[$0 / 7] : r[$0] }).0)
    }
    /// Bench: reads a whole file in 2.5 s steps.
    public static func run(_ x: [Float], _ rate: Double, slow: Bool = false) {
        var y: [Float] = []; let r = Resampler(inRate: rate); x.withUnsafeBufferPointer { r.process($0) { y.append($0) } }
        let t0 = Date(); guard let d = StanagReader(id: 0, audio: Array(y.prefix(80_000)), slow: slow) else { print("nessuna trama"); return }
        var worst = Date().timeIntervalSince(t0); print(String(format: "portante %.0f Hz, avvio %.2f s", d.hz, worst)); worst = 0
        for i in stride(from: 80_000, to: y.count, by: 20_000) { let t = Date(); d.push(Array(y[i..<min(y.count, i + 20_000)])); worst = max(worst, Date().timeIntervalSince(t)) }
        print(d.detail, String(format: "passo peggiore %.2f s", worst)); print(d.text)
    }
}
