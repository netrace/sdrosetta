import Foundation

/// ARDOP: who calls whom, and the identification with callsign and locator. These frames are always sent with four tones 50 Hz apart at 50 baud, whatever speed the data use.
/// The data themselves (from four tones to 16QAM, with an agreed number for each session) are not read.
final class Ardop {
    static let mode = "ARDOP", kinds: [UInt8] = [0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x3E], count = 74, step = 40, side = 160      // samples at 8 kHz
    static let heads: [(kind: UInt8, tones: [Int])] = kinds.map { k in (k, four(k) + [parity(k)] + four(k ^ 0xFF) + [parity(k)]) }
    static func four(_ b: UInt8) -> [Int] { [6, 4, 2, 0].map { (s: UInt8) -> Int in Int((b >> s) & 3) } }
    static func parity(_ b: UInt8) -> Int { Int((b >> 6 ^ b >> 4 ^ b >> 2 ^ b ^ 1) & 3) }
    private static let low = 1200.0, grid = 12.5, bins = 49
    private var sum: [[(Double, Double)]] = .init(repeating: [(0, 0)], count: Ardop.bins), base = 0, next = 0, id = 29_000_000, busy = -1
    private let mix: [[(Double, Double)]] = (0..<Ardop.bins).map { b in (0..<640).map { let w = -2 * Double.pi * (Ardop.low + Double(b) * Ardop.grid) * Double($0) / 8000; return (cos(w), sin(w)) } }

    // Reed-Solomon (16, 12) in the field 0x11D, the first byte with the lowest power: up to two wrong bytes
    static let exp: [Int] = { var v = 1; return (0..<512).map { _ in defer { v <<= 1; if v > 255 { v ^= 0x11D } }; return v } }()
    // on a line of its own: declared together, the compiler gives both the first closure
    static let log: [Int] = { var l = [Int](repeating: 0, count: 256); for i in 0..<255 { l[exp[i]] = i }; return l }()
    static func mul(_ a: Int, _ b: Int) -> Int { a == 0 || b == 0 ? 0 : exp[log[a] + log[b]] }
    static func div(_ a: Int, _ b: Int) -> Int { a == 0 ? 0 : exp[log[a] + 255 - log[b]] }
    static func repair(_ w: [UInt8]) -> (data: [UInt8], fixed: Int)? {
        let s = (1...4).map { r in w.enumerated().reduce(0) { $0 ^ mul(Int($1.element), exp[$1.offset * r % 255]) } }; if s.allSatisfy({ $0 == 0 }) { return (Array(w[..<12]), 0) }
        for i in 0..<16 { let e = div(s[0], exp[i]); if e != 0, (1...4).allSatisfy({ mul(e, exp[i * $0]) == s[$0 - 1] }) { var o = w; o[i] ^= UInt8(e); return (Array(o[..<12]), 1) } }
        for i in 0..<15 { for j in (i + 1)..<16 {
            // e·x + f·y = s1, e·x² + f·y² = s2
            let x = exp[i], y = exp[j], f = div(s[1] ^ mul(s[0], x), mul(y, x ^ y)), e = div(s[0] ^ mul(f, y), x); if e == 0 || f == 0 { continue }
            if (3...4).allSatisfy({ mul(e, exp[i * $0]) ^ mul(f, exp[j * $0]) == s[$0 - 1] }) { var o = w; o[i] ^= UInt8(e); o[j] ^= UInt8(f); return (Array(o[..<12]), 2) }
        } }
        return nil
    }
    static func text(_ b: ArraySlice<UInt8>) -> [Character] { let v = Bits.of(Array(b)); return stride(from: 0, to: 48, by: 6).map { Character(UnicodeScalar(UInt8(Bits.int(v[$0..<($0 + 6)]) + 32))) } }
    /// Seven letters and the number of the station: nil if it cannot be a callsign.
    static func call(_ b: ArraySlice<UInt8>) -> String? {
        let t = text(b), c = String(t[..<7]).trimmingCharacters(in: .whitespaces); guard Qso.isCall(c) else { return nil }
        guard let n = t[7].asciiValue, n >= 48, n <= 90, n != 64 else { return nil }; return n == 48 ? c : c + "-" + (n < 64 ? "\(n - 48)" : String(t[7]))
    }

    func push(_ x: [Float], now: Double) -> [Reading] {
        let from = base + sum[0].count - 1, end = from + x.count
        for b in 0..<Self.bins {
            var (u, v) = sum[b].last!; var o: [(Double, Double)] = []; o.reserveCapacity(x.count); let m = mix[b]
            for k in x.indices { let p = m[(from + k) % 640], s = Double(x[k]); u += s * p.0; v += s * p.1; o.append((u, v)) }; sum[b] += o
        }
        func power(_ b: Int, _ t: Int) -> Float { let s = sum[b][t - base], e = sum[b][t - base + Self.side], u = e.0 - s.0, v = e.1 - s.1; return Float(u * u + v * v) }
        var out: [Reading] = []; let last = end - Self.count * Self.side - 2 * Self.step
        while next <= last {
            defer { next += Self.step }; if next < busy { continue }
            var best: (score: Float, bin: Int, kind: UInt8, at: Int) = (0, 0, 0, 0)
            func head(_ b: Int, _ t: Int) -> (Float, UInt8) {
                let e = (0..<10).map { j -> [Float] in let p = (0..<4).map { power(b + 4 * $0, t + j * Self.side) }, s = max(p.reduce(0, +), 1e-12); return p.map { $0 / s } }
                var top: (Float, UInt8) = (0, 0); for h in Self.heads { let s = (0..<10).reduce(Float(0)) { $0 + e[$1][h.tones[$1]] } / 10; if s > top.0 { top = (s, h.kind) } }; return top
            }
            for b in 0..<(Self.bins - 12) { let (s, k) = head(b, next); if s > best.score { best = (s, b, k, next) } }
            guard best.score > 0.6 else { continue }
            // the best place is within a quarter of a symbol
            for t in [next + Self.step, next + 2 * Self.step] { for b in max(0, best.bin - 1)...min(Self.bins - 13, best.bin + 1) { let (s, k) = head(b, t); if s > best.score { best = (s, b, k, t) } } }
            let tones = (10..<Self.count).map { j -> Int in let p = (0..<4).map { power(best.bin + 4 * $0, best.at + j * Self.side) }; return p.indices.max { p[$0] < p[$1] }! }
            let w = (0..<16).map { k in (0..<4).reduce(UInt8(0)) { $0 << 2 | UInt8(tones[4 * k + $1]) } }
            guard let r = Self.repair(w), let who = Self.call(r.data[0..<6]) else { continue }
            let hz = Self.low + Double(best.bin) * Self.grid + 75, start = now - Double(end - best.at) / 8000; var g: Reading
            if best.kind == 0x30 {
                let l = String(Self.text(r.data[6..<12])).trimmingCharacters(in: .whitespaces), up = l.uppercased(), ok = up.count >= 4 && up.prefix(2).allSatisfy { $0 >= "A" && $0 <= "R" } && up.dropFirst(2).prefix(2).allSatisfy(\.isNumber)
                guard ok || l.isEmpty || up == "NO GS" else { continue }
                g = Reading(id: id, mode: Self.mode, start: start, freq: hz, snr: nil, text: who + (ok ? " " + up : "") + " · identificativo", from: who, to: nil, grid: ok ? String(up.prefix(6)) : nil)
            } else {
                guard let to = Self.call(r.data[6..<12]) else { continue }
                g = Reading(id: id, mode: Self.mode, start: start, freq: hz, snr: nil, text: who + " → " + to + (best.kind == 0x3E ? " · prova di collegamento" : " · chiamata"), from: who, to: to, grid: nil)
            }
            g.done = true; id += 1; out.append(g); busy = best.at + Self.count * Self.side
        }
        let old = min(next, last) - base; if old > 16000 { for b in 0..<Self.bins { sum[b].removeFirst(old); let z = sum[b][0]; for k in sum[b].indices { sum[b][k].0 -= z.0; sum[b][k].1 -= z.1 } }; base += old }
        return out
    }
}
