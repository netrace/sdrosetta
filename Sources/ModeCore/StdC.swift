import Accelerate
import Foundation

/// Inmarsat-C (STD-C), 1.5 GHz: the broadcast channel with the safety messages for ships (SafetyNET). BPSK at 1200 baud, frames of 8.64 s.
/// Only what is addressed to everybody: the messages to a single ship or to the subscribers of a service are skipped.
final class StdC {
    static let word: [Float] = "0000011111101010110011011101101001001110001011110010100011000010".map { $0 == "1" ? 1 : -1 }, size = 10368, rate = 12000.0
    let out = DigitalVoice.Out()
    private let a = Fir(Fir.low(3600, rate: 48000, taps: 65)), b = Fir(Fir.low(3600, rate: 48000, taps: 65)), fft = vDSP_create_fftsetup(13, FFTRadix(kFFTRadix2))!
    private var skip = 0, past: [C] = [], fresh = 0
    private var phase = 0.0, w = 0.0, w0 = 0.0, ring = [C](repeating: C(), count: 10), turn = 0, sum = (0.0, 0.0), y: [C] = [], next = 12.0, before = C(), power: Float = 0, lock: Float = 0, soft: [Float] = []
    deinit { vDSP_destroy_fftsetup(fft) }

    /// Raw signal at 48 kHz.
    func push(_ i: [Float], _ q: [Float]) {
        let u = a.push(i), v = b.push(q); var k = skip
        while k < u.count { sample(C(re: u[k], im: v[k])); k += 4 }; skip = k - u.count
    }
    private func sample(_ x: C) {
        past.append(x); fresh += 1; if past.count > 16384 { past.removeFirst(8192) }
        if fresh >= 8192 { fresh = 0; if lock < 0.25 { seek() } }
        let z = x * C(re: Float(cos(phase)), im: Float(-sin(phase))); phase += w; if phase > .pi { phase -= 2 * .pi } else if phase < -.pi { phase += 2 * .pi }
        let o = ring[turn]; ring[turn] = z; turn = (turn + 1) % 10; sum.0 += Double(z.re - o.re); sum.1 += Double(z.im - o.im); y.append(C(re: Float(sum.0), im: Float(sum.1)))
        guard Double(y.count) > next + 2 else { return }
        func at(_ t: Double) -> C { let n = Int(t), f = Float(t - Double(n)); return C(re: y[n].re + (y[n + 1].re - y[n].re) * f, im: y[n].im + (y[n + 1].im - y[n].im) * f) }
        let s = at(next), m = at(next - 5); power += (s.mag2 - power) * 0.02; let p = max(power, 1e-20)
        let late = max(-1, min(1, ((s.re - before.re) * m.re + (s.im - before.im) * m.im) / p)), e = max(-1, min(1, s.re * s.im / p))
        lock += ((s.re * s.re - s.im * s.im) / max(s.mag2, 1e-20) - lock) * 0.005
        phase += 0.05 * Double(e); w += 0.0001 * Double(e); if abs(w - w0) > 0.03 { w = w0 }
        next += 10 - 0.15 * Double(late); before = s
        if y.count > 4000 { y.removeFirst(3900); next -= 3900 }
        soft.append(s.re / p.squareRoot()); if soft.count > 2 * Self.size { soft.removeFirst(soft.count - Self.size) }
        if soft.count >= Self.size { search() }
    }
    /// The squared signal is a pure tone at twice the carrier.
    private func seek() {
        guard past.count >= 8192 else { return }; let n = 8192, t = past.suffix(n); var re = [Float](), im = [Float](), e = [Float](repeating: 0, count: n); re.reserveCapacity(n); im.reserveCapacity(n)
        for v in t { let s = v * v; re.append(s.re); im.append(s.im) }
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in var s = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!); vDSP_fft_zip(fft, &s, 1, 13, FFTDirection(FFT_FORWARD)); vDSP_zvmags(&s, 1, &e, 1, vDSP_Length(n)) } }
        let k = e.indices.max { e[$0] < e[$1] }!, mean = e.reduce(0, +) / Float(n); guard e[k] > 25 * mean else { return }
        w = Double(k < n / 2 ? k : k - n) / Double(n) * .pi; w0 = w; soft = []
    }
    private func search() {
        let o = soft.count - Self.size; var c: Float = 0, n: Float = 1e-9
        for r in 0..<64 { let u = soft[o + 162 * r], v = soft[o + 162 * r + 1]; c += (u + v) * Self.word[r]; n += abs(u) + abs(v) }
        guard abs(c) > 0.5 * n else { return }
        // the carrier may turn over in the middle of a frame: each stretch follows the sign of its own marks
        let mark = (0..<64).map { (soft[o + 162 * $0] + soft[o + 162 * $0 + 1]) * Self.word[$0] }, sign = (0..<64).map { r in mark[max(0, r - 5)...min(63, r + 5)].reduce(0, +) < 0 ? Float(-1) : 1 }
        var d = [Float](repeating: 0, count: 10240); for r in 0..<64 { let f = r * 23 % 64; for k in 0..<160 { d[64 * k + r] = soft[o + 162 * f + 2 + k] * sign[f] } }
        if frame(Self.open(d)) { soft = [] }
    }
    static func open(_ d: [Float]) -> [UInt8] {
        var b = Bits.bytes(Bits.viterbi(d, polys: (0x6D, 0x4F), k: 7)).map { x in (0..<8).reduce(UInt8(0)) { $0 << 1 | x >> UInt8($1) & 1 } }
        for (k, v) in veil.enumerated() where v { for j in 0..<4 { b[4 * k + j] = ~b[4 * k + j] } }; return b
    }
    static let veil: [Bool] = { var r = 0x80; return (0..<160).map { _ in defer { let n = (r ^ r >> 2 ^ r >> 3 ^ r >> 4) & 1; r = r >> 1 | n << 7 }; return r & 1 == 1 } }()
    static func check(_ b: ArraySlice<UInt8>) -> (UInt8, UInt8) { var x = 0, y = 0; for v in b { x += Int(v); y += x }; y += 2 * x; return (UInt8(truncatingIfNeeded: x - y), UInt8(truncatingIfNeeded: y - 2 * x)) }

    private var long: [UInt8] = [], parts: [Int: [Int: String]] = [:], order: [Int] = [], net = ""
    private static func length(_ b: ArraySlice<UInt8>) -> Int? { let s = b.startIndex; guard b.count > 1 else { return nil }; return b[s] < 0x80 ? Int(b[s] & 15) + 1 : b[s] < 0xC0 ? Int(b[s + 1]) + 2 : nil }
    /// True if at least one packet of the frame has the right check.
    @discardableResult func frame(_ f: [UInt8]) -> Bool {
        var k = 0, good = 0
        while k < 638, f[k] != 0, let n = Self.length(f[k...]), n > 2, k + n <= 640 {
            let p = Array(f[k..<(k + n)]), c = Self.check(p[..<(n - 2)][...]); k += n
            if c == (p[n - 2], p[n - 1]) { good += 1; packet(p) } else if good == 0 { return false }
        }
        if good > 0 { out.beat?("Inmarsat-C") }; return good > 0
    }
    private func packet(_ p: [UInt8]) {
        let n = p.count
        switch p[0] {
        case 0x7D where n >= 12:
            let sea = ["Atlantico ovest", "Atlantico est", "Pacifico", "Indiano"][Int(p[7] >> 6)], t = "\(sea) · stazione \(p[7] & 63)"; if t != net { net = t; out.emit?(DigitalCall(mode: "Inmarsat-C", key: "stdcnet", text: t, detail: "dati della rete")) }
        case 0xBD: long = Array(p[2..<(n - 2)])
        case 0xBE where !long.isEmpty:
            long += p[2..<(n - 2)]; guard let m = Self.length(long[...]), m > 2 else { long = []; return }
            if long.count >= m { let q = Array(long[..<m]); long = []; if Self.check(q[..<(m - 2)]) == (q[m - 2], q[m - 1]), q[0] != 0xBD, q[0] != 0xBE { packet(q) } }
        case 0xB1, 0xB2: if n > 12 { broadcast(p) }
        default: break
        }
    }
    static let kinds: [UInt8: (String, Int)] = [0x00: ("a tutte le navi", 3), 0x04: ("avviso per una zona", 7), 0x13: ("avviso costiero", 6), 0x14: ("soccorso, da terra alle navi", 7), 0x24: ("avviso per una zona", 7), 0x31: ("avviso NAVAREA o meteo", 4), 0x34: ("ricerca e soccorso", 7), 0x44: ("ricerca e soccorso", 7)]
    private func broadcast(_ p: [UInt8]) {
        guard let (kind, skip) = Self.kinds[p[2]] else { return }      // the rest is for subscribers or for the terminals
        let id = Int(p[2]) << 16 | Int(p[4]) << 8 | Int(p[5]), n = p.count, from = 8 + skip; guard from < n - 2, p[7] == 0 else { return }
        let t = String(p[from..<(n - 2)].map { let c = $0 & 127; return c >= 32 && c < 127 ? Character(UnicodeScalar(c)) : " " })
        if parts[id] == nil { parts[id] = [:]; order.append(id); if order.count > 60 { parts[order.removeFirst()] = nil } }
        guard parts[id]![Int(p[6])] == nil else { return }; parts[id]![Int(p[6])] = t
        let all = parts[id]!, first = min(1, all.keys.min()!), text = (first...all.keys.max()!).map { all[$0] ?? " […] " }.joined().split(whereSeparator: { $0 == " " }).joined(separator: " ")
        out.emit?(DigitalCall(mode: "Inmarsat-C", key: "stdc\(id)", text: text, detail: [kind, ["", "sicurezza", "urgenza", "soccorso"][Int(p[3] >> 5 & 3)]].filter { !$0.isEmpty }.joined(separator: ", ")))
    }
}
