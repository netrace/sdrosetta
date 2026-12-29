import Foundation

/// STANAG 4539 and MIL-STD-188-110B/C, appendix C: 2400 symbols/s on 1800 Hz, from 3200 to 12800 bit/s with 4, 8, 16, 32 or 64 levels.
/// 256 data symbols and 31 known ones; every 72 frames 103 known symbols come back, which say speed and interleaver and where the block begins.
/// Text: MIL-STD-188-110C with change 1, appendix C.
enum Mil110C {
    static let mode = "STANAG 4539 / MIL-110B"
    struct Plan: Equatable {
        let rate: Int, frames: Int, bits: Int, step: Int      // `step`: interleaver increment, table C-XVI; 0 = no correction
        var size: Int { frames * 256 * bits }
        var name: String { "\(rate) bit/s" + (step == 0 ? ", senza correzione" : ", intercalatore di \(frames) \(frames == 1 ? "trama" : "trame")") }
    }
    static let lengths = [1, 3, 9, 18, 36, 72]
    static let steps = [[97, 229, 805, 1393, 3281, 6985], [145, 361, 1045, 2089, 5137, 10273], [189, 481, 1393, 3281, 6985, 11141], [201, 601, 1741, 3481, 8561, 14441], [229, 805, 2089, 5137, 10273, 17329]]
    /// `rate` and `length`: the two groups of three bits of table C-X.
    static func plan(_ rate: Int, _ length: Int) -> Plan? {
        guard (1...6).contains(rate), (1...6).contains(length) else { return nil }
        if rate == 6 { return length == 1 ? Plan(rate: 12800, frames: 1, bits: 6, step: 0) : nil }
        return Plan(rate: [3200, 4800, 6400, 8000, 9600][rate - 1], frames: lengths[length - 1], bits: rate + 1, step: steps[rate - 1][length - 1])
    }
    /// Table C-III and its inverse: two bits → eighths of a turn.
    static let dibit = [0, 2, 6, 4], tribit = [1, 0, 2, 3, 6, 7, 5, 4]
    static let probe = [0, 0, 0, 0, 0, 2, 4, 6, 0, 4, 0, 4, 0, 6, 4, 2]
    static let barker = [0, 4, 0, 4, 0, 0, 4, 4, 0, 0, 0, 0, 0]
    /// The 184 symbols that open a transmission, table C-VIII.
    static let head: [Int] = "1513613116377354366454022260757407571610522623600514222340627433720264417620623674361374657201114400577473541656646343071347014333511146106013141776300727202611127753360533107110304073".map { Int(String($0))! }
    /// The 103 known symbols, for the three values of table C-IX.
    static func marks(_ d: [Int]) -> [Int] { probe + probe + d.flatMap { v in barker.map { ($0 + v) & 7 } } + [6] + (0..<31).map { (probe[$0 % 16] + 4) & 7 } }
    static func triple(_ rate: Int, _ length: Int) -> [Int] { (0..<3).map { dibit[(rate >> (2 - $0) & 1) << 1 | length >> (2 - $0) & 1] } }

    private static func table(_ s: String) -> [C] { let v = s.split(separator: " ").map { Float($0)! / 1e6 }; return stride(from: 0, to: v.count, by: 2).map { C(re: v[$0], im: v[$0 + 1]) } }
    static let qam16 = table("866025 500000 500000 866025 1000000 0 258819 258819 -500000 866025 0 1000000 -866025 500000 -258819 258819 500000 -866025 0 -1000000 866025 -500000 258819 -258819 -866025 -500000 -500000 -866025 -1000000 0 -258819 -258819")
    static let qam32 = table("866380 499386 984849 173415 499386 866380 173415 984849 520246 520246 520246 173415 173415 520246 173415 173415 -866380 499386 -984849 173415 -499386 866380 -173415 984849 -520246 520246 -520246 173415 -173415 520246 -173415 173415 866380 -499386 984849 -173415 499386 -866380 173415 -984849 520246 -520246 520246 -173415 173415 -520246 173415 -173415 -866380 -499386 -984849 -173415 -499386 -866380 -173415 -984849 -520246 -520246 -520246 -173415 -173415 -520246 -173415 -173415")
    static let qam64 = table("1000000 0 822878 568218 821137 152996 932897 360142 0 -1000000 822878 -568218 821137 -152996 932897 -360142 568218 822878 588429 588429 588429 117686 588429 353057 568218 -822878 588429 -588429 588429 -117686 588429 -353057 152996 821137 117686 588429 117686 117686 117686 353057 152996 -821137 117686 -588429 117686 -117686 117686 -353057 360142 932897 353057 588429 353057 117686 353057 353057 360142 -932897 353057 -588429 353057 -117686 353057 -353057 0 1000000 -822878 568218 -821137 152996 -932897 360142 -1000000 0 -822878 -568218 -821137 -152996 -932897 -360142 -568218 822878 -588429 588429 -588429 117686 -588429 353057 -568218 -822878 -588429 -588429 -588429 -117686 -588429 -353057 -152996 821137 -117686 588429 -117686 117686 -117686 353057 -152996 -821137 -117686 -588429 -117686 -117686 -117686 -353057 -360142 932897 -353057 588429 -353057 117686 -353057 353057 -360142 -932897 -353057 -588429 -353057 -117686 -353057 -353057")
    /// Number formed by the data bits → point, before the scrambling.
    static func points(_ bits: Int) -> [C] {
        switch bits { case 2: return dibit.map(Stanag.turn); case 3: return tribit.map(Stanag.turn); case 4: return qam16; case 5: return qam32; default: return qam64 }
    }
    /// The scrambling number of each of the 256 data symbols: the last `bits` cells of a register x⁹ + x⁴ + 1 started at 1.
    static func scramble(_ bits: Int) -> [Int] {
        var s = [0, 0, 0, 0, 0, 0, 0, 0, 1], o: [Int] = []; let k = bits == 2 ? 3 : bits
        for _ in 0..<256 { o.append(s.suffix(k).reduce(0) { $0 << 1 | $1 }); for _ in 0..<k { s = [s[4] ^ s[8]] + s[0..<8] } }
        return o
    }
    /// Sign of the `n`-th group of known symbols (1 to 72) after the marks: true = turned over.
    static func minus(_ n: Int, _ rate: Int, _ length: Int) -> Bool {
        let k = (n - 1) % 18; if k < 7 { return true }; if k == 7 || k == 17 { return false }
        let v = [rate >> 2, rate >> 1, rate, length >> 2, length >> 1, length], set = [0, 1, 2, 3][(n - 1) / 18]
        return (k < 14 ? v[k - 8] : [[0, 0, 1], [0, 1, 0], [0, 1, 1], [1, 0, 0]][set][k - 14]) & 1 == 1
    }

    static let span = 2 * (359 + 287 + 31)      // half symbols needed after the start of the marks
    struct Start { let at: Int, hz: Double, rate: Int, length: Int, score: Float }
    /// Searches the half symbols `r` for the 103 marks. `range`: possible starts.
    static func find(_ r: [C], _ range: Range<Int>, hz: [Double]) -> Start? {
        let end = min(range.upperBound, r.count - span); guard end > range.lowerBound else { return nil }
        var e = [Double](repeating: 0, count: r.count + 1); for i in r.indices { e[i + 1] = e[i] + Double(r[i].mag2) }
        var top: (s: Float, at: Int, f: Double) = (0, 0, 0)
        for f in hz {
            let p = refs(f)
            for o in range.lowerBound..<end {
                let w = Float(max(e[o + 206] - e[o], 1e-18)) / 2 * 103
                var a = C(); for j in 0..<16 { a = a + r[o + 2 * j] * p[j] }
                // half of the first group is enough to discard almost everything
                guard a.mag2 * 64 > 0.02 * w * 16 else { continue }
                let s = parts(r, o, p), v = (s[0] + s[4]).mag + s[1].mag + s[2].mag + s[3].mag, q = v * v / w
                // every group must be there: the 31 symbols between the data are equal to the first one; with strong echoes each keeps only a part of its strength
                if q > top.s, q > 0.12, zip(s, spans).allSatisfy({ z, k in z.mag2 > 0.08 * Float(k.count) * Float(e[o + 2 * k.upperBound] - e[o + 2 * k.lowerBound]) / 2 }) { top = (q, o, f) }
            }
        }
        guard top.s > 0 else { return nil }
        // and the next two groups of known symbols must be where they are due
        var due: Float = 0
        for k in 0..<2 {
            let o = top.at + 2 * (359 + 287 * k); var z = C()
            for j in 0..<31 { let a = -2 * Double.pi * top.f * Double(j) / 2400; z = z + r[o + 2 * j] * C(re: Float(cos(a)), im: Float(sin(a))) * Stanag.turn(probe[j % 16]).conj }
            due += z.mag2 / (31 * Float(max(e[o + 62] - e[o], 1e-18)) / 2) / 2
        }
        guard due > 0.15 else { return nil }
        let c = parts(r, top.at, refs(top.f)), z = c[4] * c[0].conj, f = top.f + Double(atan2(z.im, z.re)) / (2 * .pi) * 2400 / 71
        let g = parts(r, top.at, refs(f)), base = (g[0] + g[4]).conj; var bits = [0, 0]
        for k in 1...3 { let u = g[k] * base, d = Int((atan2(u.im, u.re) / (.pi / 2)).rounded() + 4) & 3, v = [0, 1, 3, 2][d]; bits[0] = bits[0] << 1 | v >> 1; bits[1] = bits[1] << 1 | v & 1 }
        guard plan(bits[0], bits[1]) != nil else { return nil }
        return Start(at: top.at, hz: f, rate: bits[0], length: bits[1], score: top.s)
    }
    private static let spans = [0..<32, 32..<45, 45..<58, 58..<71, 71..<103]
    private static let base = marks([0, 0, 0])
    private static func refs(_ f: Double) -> [C] { base.indices.map { j in let a = -2 * Double.pi * f * Double(j) / 2400; return C(re: Float(cos(a)), im: Float(sin(a))) * Stanag.turn(base[j]).conj } }
    private static func parts(_ r: [C], _ o: Int, _ p: [C]) -> [C] {
        spans.map { w in var z = C(); for j in w { z = z + r[o + 2 * j] * p[j] }; return z }
    }
    /// How much the opening of a transmission is there, before the marks at `o`.
    static func opening(_ r: [C], _ o: Int, _ hz: Double) -> Float {
        guard o >= 368 else { return 0 }; var z = C(), e: Float = 1e-20
        for j in 0..<184 { let v = r[o - 368 + 2 * j], a = -2 * Double.pi * hz * Double(j) / 2400; e += v.mag2; z = z + v * C(re: Float(cos(a)), im: Float(sin(a))) * Stanag.turn(head[j]).conj }
        return z.mag2 / (e * 184)
    }

    /// One block: soft bits (positive = 1) → data. The code has neither beginning nor end: it closes on itself.
    static func block(_ s: [Float], _ p: Plan) -> (bits: [UInt8], fit: Float) {
        let K = p.size * 3 / 4; var c = [Float](repeating: 0, count: 2 * K), at = 0
        for n in 0..<p.size { c[n / 4 * 6 + [0, 1, 2, 5][n & 3]] = s[at]; at = (at + p.step) % p.size }
        let w = 96, v = Stanag.viterbi(Array(c[(2 * (K - w))...]) + c + Array(c[..<(2 * w)])); guard v.bits.count == K + 2 * w else { return ([], 0) }
        // the first pair comes out with the seventh bit already in
        return ((0..<K).map { v.bits[w + ($0 + K - 6) % K] }, v.fit)
    }
}

/// One transmission, from the marks onwards.
final class Mil110CMessage {
    let id: Int, plan: Mil110C.Plan, start: Double, hz: Double, first: Int
    private(set) var over = false, text = "", kind = "", good = 0, blocks = 0
    private let eq: StanagDemod, scr: [Int], pts: [C], spin: Double
    private var phase = 0.0, sym = 0, soft: [Float] = [], bits: [UInt8] = [], ended = false
    init(id: Int, r: [C], s: Mil110C.Start, base: Double, first: Int, at: Double) {
        let p = Mil110C.plan(s.rate, s.length)!; self.id = id; plan = p; start = at; hz = base + s.hz; spin = s.hz; self.first = first
        scr = Mil110C.scramble(p.bits); pts = Mil110C.points(p.bits)
        let marks = Mil110C.marks(Mil110C.triple(s.rate, s.length)), rot = p.bits < 4 ? scr.map(Stanag.turn) : [C](repeating: C(re: 1), count: 256)
        func all(_ k: [Int]) -> SymbolFrame { let v = k.map(Stanag.turn); return SymbolFrame(known: v, rot: v) }
        // the equaliser hears the opening, if there is one, or the marks twice
        let whole = Mil110C.opening(r, s.at, s.hz) > 0.2, lead = whole ? [all(Mil110C.head), all(marks)] : [all(marks), all(marks)]
        let frames = (1...72).map { n -> SymbolFrame in
            let g = (0..<31).map { Stanag.turn(Mil110C.probe[$0 % 16] + (Mil110C.minus(n, s.rate, s.length) ? 4 : 0)) }, more = n == 72 ? marks.dropFirst(31).map(Stanag.turn) : []
            return SymbolFrame(known: [C?](repeating: nil, count: 256) + g + more, rot: rot + g + more)
        }
        eq = StanagDemod([], 8, lam: 0.995, points: pts) { $0 < 2 ? lead[$0] : frames[($0 - 2) % 72] }
        let from = whole ? s.at - 368 : s.at; phase = 0
        var y = turned(Array(r[from...])); if !whole { y = Array(y[..<206]) + y }
        take(eq.push(y))
    }
    private func turned(_ r: [C]) -> [C] { r.map { v in let o = v * C(re: Float(cos(phase)), im: Float(sin(phase))); phase -= 2 * .pi * spin / 4800; if abs(phase) > .pi { phase += phase < 0 ? 2 * .pi : -2 * .pi }; return o } }
    func push(_ r: [C]) { if !over { take(eq.push(turned(r))) } }

    private func take(_ z: [(z: C, noise: Float)]) {
        let n = plan.bits
        for v in z {
            let w = 1 / max(v.noise, 0.01), x = scr[sym]; sym = (sym + 1) & 255
            var one = [Float](repeating: .infinity, count: n), zero = one
            for i in pts.indices { let d = C(re: pts[i].re - v.z.re, im: pts[i].im - v.z.im).mag2; for b in 0..<n { if i >> (n - 1 - b) & 1 == 1 { one[b] = min(one[b], d) } else { zero[b] = min(zero[b], d) } } }
            for b in 0..<n { let q = max(-20, min(20, (zero[b] - one[b]) * w)); soft.append(n > 3 && x >> (n - 1 - b) & 1 == 1 ? -q : q) }
        }
        let had = blocks
        while soft.count >= plan.size, !ended {
            let s = Array(soft[..<plan.size]); soft.removeFirst(plan.size); blocks += 1
            if plan.step == 0 { bits += s.map { $0 > 0 ? 1 : 0 }; good += 1; end(plan.size) }
            else { let v = Mil110C.block(s, plan); if v.fit > 0.93 { good += 1; bits += v.bits; end(v.bits.count) } }
        }
        if ended || eq.known > 0.75 && sym >= 0 && !z.isEmpty { over = true }
        if blocks != had || over { read() }
    }
    /// The message is closed by a fixed 32-bit mark.
    private func end(_ n: Int) {
        let from = max(0, bits.count - n - 32); var w: UInt32 = 0
        for i in from..<bits.count { w = w << 1 | UInt32(bits[i]); if i - from >= 31, w == 0x4B65A5B2 { bits.removeLast(bits.count - (i - 31)); ended = true; break } }
    }
    func finish() { over = true }
    private func read() {
        guard good > 0 else { kind = blocks > 0 ? "segnale debole" : ""; return }
        if bits.count > 400_000 { bits.removeFirst((bits.count - 300_000) / 8 * 8) }
        let b = bits
        for up in [false, true] { if let t = MilMessage.octets(b, 0, up, least: 12) { kind = "ottetti ASCII"; text = String(t.suffix(4000)); return } }
        // the packets of the military data link all begin with the same two bytes
        for up in [true, false] {
            var n = 0, w = 0; for (i, v) in b.enumerated() { w = up ? (w << 1 | Int(v)) & 0xFFFF : w >> 1 | Int(v) << 15; if i % 8 == 7, w == (up ? 0x90EB : 0xEB90) { n += 1 } }
            if n >= 2 { kind = "pacchetti STANAG 5066, dati binari"; text = ""; return }
        }
        let (k, t) = StanagText.read(Array(b.suffix(60_000))); if !k.isEmpty { kind = k; text = String(t.suffix(4000)) }
    }
    var detail: String { plan.name + (kind.isEmpty ? "" : ", " + kind) }
}

/// Always listening, like `MilReader`: the marks go by at the start and then every 8.6 s.
final class Mil110CReader {
    private let half = HalfSymbols(1800); private var r: [C] = [], from = 0, gone = 0, id = 7_800_000, told = ""
    private(set) var now: Mil110CMessage?
    func push(_ x: [Float], now t: Double) -> (hits: [Hit], reads: [Reading]) {
        let n = half.push(x); r += n; var reads: [Reading] = [], hits: [Hit] = [], fed = false
        while r.count - from > Mil110C.span {
            let end = min(from + 960, r.count - Mil110C.span); defer { from = end }
            guard let s = Mil110C.find(r, from..<end, hz: stride(from: -75.0, through: 75, by: 12.5).map { $0 }) else { continue }
            if let m = now, !m.over {
                // the same transmission, 72 frames later
                let d = (gone + s.at - m.first) % 41472; if d < 60 || d > 41412 { continue }
                if m.good * 2 >= m.blocks, s.score < 0.5 { continue }
                m.finish(); if let q = reading(m) { reads.append(q) }
            }
            id += 1; now = Mil110CMessage(id: id, r: Array(r[max(0, s.at - 368)...]), s: .init(at: min(368, s.at), hz: s.hz, rate: s.rate, length: s.length, score: s.score), base: 1800, first: gone + s.at, at: t - Double(r.count - s.at) / 4800); fed = true
        }
        if from > 40_000 { let k = from - 2000; r.removeFirst(k); from -= k; gone += k }
        if let m = now {
            if !fed { m.push(n) }
            // the marks alone are 103 symbols: they count as certain once the code confirms them
            if m.good > 0 || !m.over { hits.append(Hit(mode: Mil110C.mode, lo: max(200, m.hz - 1200), hi: min(3300, m.hz + 1200), certainty: m.good > 0 ? .verified : .probable, score: 2, detail: m.detail)) }
            if let q = reading(m) { reads.append(q) }
            if m.over { now = nil }
        }
        return (hits, reads)
    }
    private func reading(_ m: Mil110CMessage) -> Reading? {
        guard !m.text.isEmpty, m.text + "\(m.over)" != told else { return nil }; told = m.text + "\(m.over)"
        var q = Reading(id: m.id, mode: Mil110C.mode, start: m.start, freq: m.hz, snr: nil, text: m.text, from: nil, to: nil, grid: nil)
        q.detail = m.detail; q.checked = m.good * 10 >= m.blocks * 8; q.done = m.over; return q
    }
}
