import Foundation
import Accelerate

/// Streaming FIR filter on real samples (symmetric taps).
final class Fir {
    let taps: [Float]; private var tail: [Float]
    init(_ t: [Float]) { taps = t; tail = [Float](repeating: 0, count: t.count - 1) }
    func push(_ x: [Float]) -> [Float] {
        guard !x.isEmpty else { return [] }
        let b = tail + x; var y = [Float](repeating: 0, count: x.count)
        vDSP_conv(b, 1, taps, 1, &y, 1, vDSP_Length(x.count), vDSP_Length(taps.count))
        tail = Array(b.suffix(taps.count - 1)); return y
    }
    static func low(_ cut: Double, rate: Double, taps n: Int) -> [Float] {
        let m = Double(n - 1) / 2, f = cut / rate
        var h = (0..<n).map { k -> Double in
            let t = Double(k) - m, w = 0.54 - 0.46 * cos(2 * Double.pi * Double(k) / Double(n - 1))
            return (t == 0 ? 2 * f : sin(2 * Double.pi * f * t) / (Double.pi * t)) * w
        }
        let g = h.reduce(0, +); h = h.map { $0 / g }; return h.map(Float.init)
    }
    /// Root raised cosine, unit gain at zero frequency.
    static func rrc(_ alpha: Double, sps: Double, span: Int = 8) -> [Float] {
        let half = Int(Double(span) * sps / 2)
        let h = (-half...half).map { k -> Double in
            let t = Double(k) / sps, d = 1 - pow(4 * alpha * t, 2)
            if t == 0 { return 1 - alpha + 4 * alpha / .pi }
            if abs(d) < 1e-9 { return alpha / 2.0.squareRoot() * ((1 + 2 / .pi) * sin(.pi / 4 / alpha) + (1 - 2 / .pi) * cos(.pi / 4 / alpha)) }
            let a: Double = sin(.pi * t * (1 - alpha)), b: Double = 4 * alpha * t * cos(.pi * t * (1 + alpha))
            return (a + b) / (.pi * t * d)
        }
        let g = h.reduce(0, +); return h.map { Float($0 / g) }
    }
}

/// Raw complex signal → frequency in Hz, after a channel filter ±`half` Hz wide.
public final class FmDiscriminator {
    private let a: Fir, b: Fir, k: Float; private var last = (Float(0), Float(0))
    public init(rate: Double, half: Double) {
        let t = Fir.low(half, rate: rate, taps: 2 * Int(1.6 * rate / half) + 1)
        a = Fir(t); b = Fir(t); k = Float(rate / 2 / .pi)
    }
    public func push(_ i: [Float], _ q: [Float]) -> [Float] {
        let x = a.push(i), y = b.push(q); var out = [Float](repeating: 0, count: x.count), (p, r) = last
        for n in x.indices { let u = x[n], v = y[n]; out[n] = atan2(v * p - u * r, u * p + v * r) * k; p = u; r = v }
        last = (p, r); return out
    }
}

/// Finds known words of symbols in a frequency waveform. Each match gives timing, centre and deviation by itself, so there is no clock to recover.
final class SyncFinder {
    struct Word { let name: String, levels: [Float], limit: Float, before: Int, after: Int }      // `before`, `after`: symbols needed around it (from its first symbol)
    struct Hit { let word: Int, at: Int, score: Float, gain: Float, shift: Float }                // `at`: absolute sample of the first symbol
    let sps: Double, words: [Word]
    private(set) var wave: [Float] = [], base = 0
    private var next: [Int], best: [Hit?], waiting: [Hit] = []
    private let flat: [(t: [Float], norm: Float, sum: Float)], off: [[Int]]
    init(sps: Double, words: [Word]) {
        self.sps = sps; self.words = words; best = words.map { _ in nil }; next = words.map { _ in 0 }
        flat = words.map { w in let m = w.levels.reduce(0, +) / Float(w.levels.count), t = w.levels.map { $0 - m }; return (t, t.map { $0 * $0 }.reduce(0, +).squareRoot(), m) }
        off = words.map { w in w.levels.indices.map { Int((Double($0) * sps).rounded()) } }
    }
    private var before: Int { Int(Double(words.map(\.before).max() ?? 0) * sps) + 4 }
    /// Level of symbol `k` counted from the beginning of the word, in the word's own units.
    func level(_ h: Hit, _ k: Int) -> Float { level(h, at: Double(k) * sps) }
    /// The same, `d` samples after the first symbol.
    func level(_ h: Hit, at d: Double) -> Float {
        let u = Double(h.at - base) + d, i = Int(u.rounded(.down)), f = Float(u - Double(i))
        guard i >= 0, i + 1 < wave.count else { return 0 }
        return (wave[i] + (wave[i + 1] - wave[i]) * f - h.shift) / h.gain
    }
    func push(_ x: [Float], _ found: (Hit) -> Void) {
        wave += x
        let end = base + wave.count
        wave.withUnsafeBufferPointer { w in
            for k in words.indices {
                let (t, norm, mean) = flat[k], o = off[k], n = t.count, stop = end - o[n - 1] - 1
                var p = next[k]; let hold = Int(sps)
                while p < stop {
                    var s: Float = 0, ss: Float = 0, c: Float = 0; let z = p - base
                    for j in 0..<n { let v = w[z + o[j]]; s += v; ss += v * v; c += v * t[j] }
                    let e = max(1e-9, ss - s * s / Float(n)).squareRoot(), r = c / (e * norm)
                    if abs(r) > words[k].limit, e > 30, abs(r) > abs(best[k]?.score ?? 0) || p - best[k]!.at > hold {
                        if let b = best[k], p - b.at > hold { waiting.append(b) }
                        let g = c / (norm * norm); best[k] = Hit(word: k, at: p, score: r, gain: g, shift: s / Float(n) - g * mean)
                    } else if let b = best[k], p - b.at > hold { waiting.append(b); best[k] = nil }
                    p += 1
                }
                next[k] = p
            }
        }
        waiting.sort { $0.at < $1.at }
        while let i = waiting.firstIndex(where: { $0.at + Int(Double(words[$0.word].after) * sps) + 4 < end }) { let h = waiting.remove(at: i); if h.at - before >= base || base == 0 { found(h) } }
        let first = next.min() ?? end, oldest = min(first, waiting.map(\.at).min() ?? first, best.compactMap { $0?.at }.min() ?? first) - before
        if oldest - base > 48000 { wave.removeFirst(oldest - base); base = oldest }
    }
}

/// Codes shared by the digital voice systems.
enum Bits {
    static func of(_ bytes: [UInt8]) -> [UInt8] { bytes.flatMap { b in (0..<8).map { b >> (7 - $0) & 1 } } }
    static func bytes(_ b: [UInt8]) -> [UInt8] { stride(from: 0, to: b.count / 8 * 8, by: 8).map { i in b[i..<i + 8].reduce(0) { $0 << 1 | $1 } } }
    static func int(_ b: ArraySlice<UInt8>) -> Int { b.reduce(0) { $0 << 1 | Int($1) } }
    /// Four-level symbols of a sequence of bytes: 01 = +3, 00 = +1, 10 = −1, 11 = −3.
    static func levels(_ b: [UInt8]) -> [Float] { stride(from: 0, to: b.count, by: 2).map { i in (b[i] == 1 ? -1 : 1) * (b[i + 1] == 1 ? 3 : 1) } }
    /// Soft bits (positive = 1) of a four-level symbol.
    static func soft(_ v: Float) -> (Float, Float) { (max(-2, min(2, -v)), max(-1.5, min(1.5, abs(v) - 2))) }
    static func hard(_ s: [Float]) -> [UInt8] { s.map { $0 > 0 ? 1 : 0 } }

    /// CRC-CCITT, highest bit first.
    static func ccitt(_ d: ArraySlice<UInt8>, start: UInt16, poly: UInt16 = 0x1021) -> UInt16 {
        d.reduce(start) { c, b in (0..<8).reduce(c ^ UInt16(b) << 8) { r, _ in r & 0x8000 != 0 ? r << 1 ^ poly : r << 1 } }
    }
    /// Maximum likelihood decoding of a rate 1/2 code; `polys` with the newest bit lowest. Missing bits have weight 0.
    static func viterbi(_ s: [Float], polys: (Int, Int), k: Int) -> [UInt8] {
        let n = s.count / 2, states = 1 << (k - 1)
        var cost = [Float](repeating: 1e9, count: states), back = [UInt8](repeating: 0, count: n * states); cost[0] = 0
        let sign = (0..<states * 2).map { r -> (Float, Float) in ((r & polys.0).nonzeroBitCount & 1 == 1 ? 1 : -1, (r & polys.1).nonzeroBitCount & 1 == 1 ? 1 : -1) }
        for i in 0..<n {
            var new = [Float](repeating: 1e9, count: states)
            for t in 0..<states {
                for h in 0..<2 {
                    let r = t | h << (k - 1), c = cost[r >> 1] - s[2 * i] * sign[r].0 - s[2 * i + 1] * sign[r].1      // register: previous state above, new bit below
                    if c < new[t] { new[t] = c; back[i * states + t] = UInt8(h) }
                }
            }
            cost = new
        }
        var t = cost.indices.min { cost[$0] < cost[$1] }!, out = [UInt8](repeating: 0, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) { out[i] = UInt8(t & 1); t = (t | Int(back[i * states + t]) << (k - 1)) >> 1 }
        return out
    }
    /// Golay codes of generator C75: 12 data bits in 24, or 8 in 20.
    static func golay(_ d: Int) -> Int {
        var r = d << 11; for i in stride(from: 22, through: 11, by: -1) where r >> i & 1 == 1 { r ^= 0xC75 << (i - 11) }
        let c = d << 11 | r; return c << 1 | c.nonzeroBitCount & 1
    }
    private static let golayWords = (0..<4096).map(golay)
    static func golay24(_ b: ArraySlice<UInt8>) -> (Int, Int)? { near(int(b), golayWords, 3) }
    static func golay20(_ b: [UInt8]) -> (Int, Int)? { near(int(b[...]), Array(golayWords[..<256]), 2) }
    private static let qrWords = (0..<128).map { d -> Int in
        var r = d << 8; for i in stride(from: 14, through: 8, by: -1) where r >> i & 1 == 1 { r ^= 0x139 << (i - 8) }
        let c = d << 8 | r; return c << 1 | c.nonzeroBitCount & 1
    }
    static func qr16(_ b: [UInt8]) -> (Int, Int)? { near(int(b[...]), qrWords, 1) }
    private static func near(_ x: Int, _ words: [Int], _ most: Int) -> (Int, Int)? {
        for (i, w) in words.enumerated() { let e = (w ^ x).nonzeroBitCount; if e <= most { return (i, e) } }; return nil
    }
    /// Hamming codes given as the data bits that enter each check bit. Corrects one error, false if it cannot.
    static func hamming(_ b: inout [UInt8], _ at: [Int], _ checks: [[Int]]) -> Bool {
        let k = at.count - checks.count; var syn = 0
        for (i, c) in checks.enumerated() where c.reduce(b[at[k + i]], { $0 ^ b[at[$1]] }) == 1 { syn |= 1 << i }
        if syn == 0 { return true }
        for j in 0..<at.count { let s = j < k ? checks.enumerated().reduce(0) { $1.element.contains(j) ? $0 | 1 << $1.offset : $0 } : 1 << (j - k); if s == syn { b[at[j]] ^= 1; return true } }
        return false
    }
}

/// Any sample rate → 48 kHz, by cubic interpolation: enough for audio that is already band limited.
struct Stretch {
    let step: Double; private var buf: [Float] = [0, 0], pos = 1.0
    init(from r: Double) { step = r / 48000 }
    mutating func push(_ x: [Float]) -> [Float] {
        if step == 1 { return x }
        buf += x; var y: [Float] = []; y.reserveCapacity(Int(Double(x.count) / step) + 2)
        while Int(pos) + 2 < buf.count {
            let i = Int(pos), t = Float(pos - Double(i)), a = buf[i - 1], b = buf[i], c = buf[i + 1], d = buf[i + 2]
            let p: Float = (c - a) / 2, q: Float = a - 2.5 * b + 2 * c - d / 2, r: Float = (d - a) / 2 + 1.5 * (b - c)
            y.append(((r * t + q) * t + p) * t + b); pos += step
        }
        let k = Int(pos) - 1; if k > 0 { buf.removeFirst(k); pos -= Double(k) }
        return y
    }
}
