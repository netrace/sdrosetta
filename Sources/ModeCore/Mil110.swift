import Foundation
import Vectors

/// Single-tone MIL-STD-188-110A (text in MIL-STD-188-110C, 5.3.2): 2400 symbols/s on 1800 Hz, 8 phases, from 75 to 4800 bit/s.
/// The preamble (0.2 s segments) declares speed and interleaver; then 20 data symbols and 20 known ones, or 32 and 16.
enum Mil110 {
    struct Plan: Equatable {
        let rate: Int, long: Bool, bits: Int, rep: Int, data: Int, probe: Int, d1: Int, d2: Int, rows: Int, cols: Int, voice: Bool
        var block: Int { long ? 11520 : 1440 }                      // symbols between one boundary and the next
        var phases: Int { bits == 1 ? 2 : bits == 2 ? 4 : 8 }
        var size: Int { rows * cols }                               // bits per block, 0 = no interleaver
        var name: String { voice ? "2400 bit/s, voce digitale" : "\(rate) bit/s" + (rate == 4800 ? ", senza correzione" : ", intercalatore \(long ? "lungo" : "corto")") }
    }
    /// Tables VI, VII and XI.
    static let plans: [Plan] = {
        func p(_ r: Int, _ l: Bool, _ b: Int, _ rep: Int, _ d: Int, _ k: Int, _ d1: Int, _ d2: Int, _ rows: Int, _ cols: Int, _ v: Bool = false) -> Plan { Plan(rate: r, long: l, bits: b, rep: rep, data: d, probe: k, d1: d1, d2: d2, rows: rows, cols: cols, voice: v) }
        return [p(4800, false, 3, 1, 32, 16, 7, 6, 0, 0), p(2400, false, 3, 1, 32, 16, 7, 7, 0, 0, true),
                p(2400, false, 3, 1, 32, 16, 6, 4, 40, 72), p(2400, true, 3, 1, 32, 16, 4, 4, 40, 576), p(1200, false, 2, 1, 20, 20, 6, 5, 40, 36), p(1200, true, 2, 1, 20, 20, 4, 5, 40, 288),
                p(600, false, 1, 1, 20, 20, 6, 6, 40, 18), p(600, true, 1, 1, 20, 20, 4, 6, 40, 144), p(300, false, 1, 2, 20, 20, 6, 7, 40, 18), p(300, true, 1, 2, 20, 20, 4, 7, 40, 144),
                p(150, false, 1, 4, 20, 20, 7, 4, 40, 18), p(150, true, 1, 4, 20, 20, 5, 4, 40, 144), p(75, false, 2, 1, 32, 0, 7, 5, 10, 9), p(75, true, 2, 1, 32, 0, 5, 5, 20, 36)]
    }()
    /// Table XIII: the channel symbol becomes eight eighths of a turn, 0 or 4, repeated.
    static let walsh: [[Int]] = ["00000000", "04040404", "00440044", "04400440", "00004444", "04044040", "00444400", "04404004"].map { $0.map { Int(String($0))! } }
    static let head: [Int] = [7, 4, 3, 0, 5, 1, 5, 0, 2, 2, 1, 1, 5, 7, 4, 3, 5, 0, 2, 6, 2, 1, 6, 2, 0, 0, 5, 0, 5, 2, 6, 6]
    static let fixed = [0, 1, 3, 0, 1, 3, 1, 2, 0]
    /// Figure 6: 12-cell register loaded with BAD, eight steps per symbol, reloaded every 160.
    static let scramble: [Int] = {
        var s = 0xBAD
        return (0..<160).map { _ in for _ in 0..<8 { let c = s >> 11 & 1; s = (s << 1 | c) & 0xFFF; if c == 1 { s ^= 0b1010010 } }; return s & 7 }
    }()
    /// Bits (the first is the highest) → eighths of a turn, tables VIII and IX.
    static let map: [[Int]] = [[], [0, 4], [0, 2, 6, 4], [0, 1, 3, 2, 7, 6, 4, 5]]
    static let turns: [C] = (0..<8).map(Stanag.turn)

    /// For each transmitted bit, its place before the interleaver.
    static func order(_ p: Plan) -> [Int] {
        let up = p.rate == 75 ? 7 : 9, down = p.rate == 75 ? 7 : 17
        var at = [Int](repeating: 0, count: p.rows); for n in 0..<p.rows { at[n * up % p.rows] = n }
        return (0..<p.cols).flatMap { s in (0..<p.rows).map { r in ((s - down * r) % p.cols + p.cols) % p.cols * p.rows + at[r] } }
    }
    /// Preamble segment with countdown `count`: 480 symbols in eighths of a turn.
    static func segment(_ p: Plan, _ count: Int) -> [Int] {
        (fixed + [p.d1, p.d2, 4 + (count >> 4 & 3), 4 + (count >> 2 & 3), 4 + (count & 3), 0]).flatMap { d in (0..<32).map { (walsh[d][$0 & 7] + head[$0]) & 7 } }
    }
    /// Value of a known symbol at `g` symbols from the start of the data; nil if it is data.
    static func known(_ p: Plan, _ g: Int) -> Int? {
        let q = g % p.block, P = p.data + p.probe, j = q % P - p.data; guard p.probe > 0, j >= 0 else { return nil }
        let left = p.block / P - q / P, w = j < 16 && left <= 2 ? walsh[left == 2 ? p.d1 : p.d2][j & 7] : 0
        return (w + scramble[g % 160]) & 7
    }
    /// Frame of 480 symbols, the `f`-th of the data (negative too).
    static func frame(_ p: Plan, _ f: Int) -> SymbolFrame {
        let n = p.block / 480, k = (f % n + n) % n * 480
        return SymbolFrame(known: (0..<480).map { known(p, k + $0).map { turns[$0] } }, rot: (0..<480).map { turns[scramble[(k + $0) % 160]] })
    }
    /// Soft bits (positive = 1) of an `n`-bit symbol, according to the layout `map`.
    static func soft(_ z: C, _ noise: Float, _ n: Int, _ map: [Int]) -> [Float] {
        let w = 1 / max(noise, 0.03)
        if n == 1 { return [-z.re * w] }
        let v = map.map { let t = turns[$0]; return z.re * t.re + z.im * t.im }
        return (0..<n).map { b in
            var one = -Float.infinity, zero = one
            for i in v.indices { if i >> (n - 1 - b) & 1 == 1 { one = max(one, v[i]) } else { zero = max(zero, v[i]) } }
            return (one - zero) * w
        }
    }

    // MARK: preamble
    struct Start { var at: Int, hz: Double, plan: Plan, count: Int, score: Float }
    /// Searches the half symbols `r` for a whole preamble segment; `hz` = offsets to try. Starts within `range` count.
    static func find(_ r: [C], _ range: Range<Int>, hz: [Double]) -> Start? {
        let end = min(range.upperBound, r.count - 960); guard end > range.lowerBound else { return nil }
        var e = [Double](repeating: 0, count: r.count + 1); for i in r.indices { e[i + 1] = e[i] + Double(r[i].mag2) }
        var top: (s: Float, at: Int, f: Double) = (0, 0, 0)
        for f in hz {
            let p = refs(f), n = end - range.lowerBound + 8 * 64
            var c = [[C]](repeating: [C](repeating: C(), count: n), count: 4)
            for w in 0..<4 { for i in 0..<n { var z = C(); let o = range.lowerBound + i; for j in 0..<32 { z = z + r[o + 2 * j] * p[w][j] }; c[w][i] = z } }
            for o in range.lowerBound..<end {
                var s: Float = 0; for k in 0..<9 { let a = o + 64 * k; s += c[fixed[k]][a - range.lowerBound].mag2 / Float(max(e[a + 64] - e[a], 1e-9 * e[a + 64], 1e-18)) }
                s /= 144        // each group weighs the same: at the start of the transmission half the window is silence
                if s > top.s { top = (s, o, f) }
            }
        }
        guard top.s > 0.14 else { return nil }
        // frequency from the rotation between one group of 32 and the next
        let p = refs(top.f); var z = C(), last = C()
        for k in 0..<9 { var c = C(); for j in 0..<32 { c = c + r[top.at + 64 * k + 2 * j] * p[fixed[k]][j] }; if k > 0 { z = z + c * last.conj }; last = c }
        let turn = Double(atan2(z.im, z.re)) / (2 * .pi) * 75, f = turn + ((top.f - turn) / 75).rounded() * 75, q = refs(f)
        var d: [Int] = []
        for k in 9..<15 { d.append((0..<8).max { a, b in corr(r, top.at + 64 * k, q[a]) < corr(r, top.at + 64 * k, q[b]) }!) }
        guard d[5] == 0, d[2] > 3, d[3] > 3, d[4] > 3, let plan = plans.first(where: { $0.d1 == d[0] && $0.d2 == d[1] }) else { return nil }
        let count = (d[2] & 3) << 4 | (d[3] & 3) << 2 | d[4] & 3; guard count < (plan.long ? 24 : 3) else { return nil }
        return Start(at: top.at, hz: f, plan: plan, count: count, score: top.s)
    }
    private static func refs(_ f: Double) -> [[C]] {
        walsh.map { w in (0..<32).map { j in let a = -2 * Double.pi * f * Double(j) / 2400; return C(re: Float(cos(a)), im: Float(sin(a))) * turns[(w[j & 7] + head[j]) & 7].conj } }
    }
    static func corr(_ r: [C], _ o: Int, _ p: [C]) -> Float { var z = C(); for j in p.indices { z = z + r[o + 2 * j] * p[j] }; return z.mag2 }

    // MARK: locking on to a transmission already under way
    /// Without a preamble: the known symbols give the rhythm, and those before each block tell speed and interleaver.
    static func late(_ audio: [Float]) -> (plan: Plan, hz: Double, r: [C], first: Int)? {
        guard audio.count >= Int(8 * FS) else { return nil }
        let probe = Array(audio.suffix(Int(6 * FS))), lock = NSLock(); var best: (q: Float, fc: Double, kind: Int, at: Int) = (0, 0, 0, 0)
        DispatchQueue.concurrentPerform(iterations: 23) { i in
            let fc = 700 + Double(i) * 100, r = HalfSymbols(fc).push(probe)
            for kind in 0..<3 { for h in [-37.5, -12.5, 12.5, 37.5] { let v = rhythm(r, kind, h); lock.lock(); if v.q > best.q { best = (v.q, fc + h, kind, v.at) }; lock.unlock() } }
        }
        guard best.q > 0 else { return nil }
        var fine: (q: Float, hz: Double) = (0, best.fc); let r0 = HalfSymbols(best.fc).push(probe)
        for h in stride(from: -15.0, through: 15, by: 3) { let v = rhythm(r0, best.kind, h, pieces: 4); if v.q > fine.q { fine = (v.q, best.fc + h) } }
        let r = HalfSymbols(fine.hz).push(audio), t = rhythm(r, best.kind, 0), P = [40, 48, 32][best.kind]
        // measured values of each group of known symbols (or of each group of 32 at 75 bit/s), for each of the eight patterns
        let len = best.kind == 2 ? 32 : 16, skip = P - (best.kind == 0 ? 20 : best.kind == 1 ? 16 : 32), n = (r.count - t.at - 2 * P) / (2 * P); guard n > 60 else { return nil }
        let e: [[Float]] = (0..<n).map { k in
            let o = t.at + 2 * (P * k + skip); var s: Float = 1e-20; for j in 0..<len { s += r[o + 2 * j].mag2 }
            return (0..<8).map { w in corr(r, o, (0..<len).map { turns[(walsh[w][$0 & 7] + scramble[(P * k + skip + $0) % 160]) & 7].conj }) / (s * Float(len)) }
        }
        var top: (s: Float, plan: Plan, first: Int)?, second: Float = -1
        for p in plans where (p.probe == 20 ? 0 : p.probe == 16 ? 1 : 2) == best.kind {
            let K = p.block / P; guard n >= 2 * K else { continue }
            for f in 0..<K {
                var s: Float = 0, c: Float = 0
                for b in stride(from: f, to: n - 1, by: K) {
                    if best.kind == 2 { s += e[b][4...].max()! - e[b][..<4].max()! } else { s += (e[b][p.d1] + e[b + 1][p.d2] - e[b][0] - e[b + 1][0]) / 2 }
                    c += 1
                }
                s /= c; if s > top?.s ?? -1 { second = top?.s ?? -1; top = (s, p, f) } else { second = max(second, s) }
            }
        }
        guard let g = top, g.s > 0.25, g.s > second + 0.08 else { return nil }
        // the block begins after the two marked groups; at 75 bit/s the marked group is the last one
        // before the signal there may be only noise: start from the first block in which the framing is visible
        let lv = e.map { $0.max()! }, mid = lv.sorted()[lv.count * 3 / 4], K = g.plan.block / P; var f = g.first
        while f + 2 * K < n, lv[f..<f + 12].reduce(0, +) / 12 < 0.7 * mid { f += K }
        return (g.plan, fine.hz, r, t.at + 2 * P * (f + (best.kind == 2 ? 1 : 2)))
    }
    /// Where the round of 160 (or 480) symbols begins. `kind`: 0 = 20 data and 20 known, 1 = 32 and 16, 2 = 75 bit/s.
    private static func rhythm(_ r: [C], _ kind: Int, _ hz: Double, pieces: Int = 1) -> (q: Float, at: Int) {
        let P = [40, 48, 32][kind], len = [20, 16, 32][kind], skip = P - len, turn = kind == 1 ? 480 : 160, n = min(kind == 1 ? 200 : 240, (r.count - 2 * turn - 200) / (2 * P)) / pieces * pieces
        guard n > 40 else { return (0, 0) }
        let rot = (0..<P * pieces).map { j -> C in let a = -2 * Double.pi * hz * Double(j) / 2400; return C(re: Float(cos(a)), im: Float(sin(a))) }
        let base = (0..<turn).map { turns[scramble[$0 % 160]].conj }
        var sum = [Float](repeating: 0, count: 2 * turn)
        for o in 0..<2 * turn {
            var s: Float = 0, held = C()
            for k in 0..<n {
                let g = P * k + skip; var e: Float = 1e-20
                if kind == 2 {
                    var q = [C](repeating: C(), count: 4)       // the four places of the figure of four
                    for j in 0..<32 { let v = r[o + 2 * (g + j)]; e += v.mag2; q[j & 3] = q[j & 3] + v * base[(g + j) % turn] * rot[j] }
                    let a = q[0] + q[1], b = q[2] + q[3], c = q[0] + C(re: -q[1].re, im: -q[1].im), d = q[2] + C(re: -q[3].re, im: -q[3].im)
                    s += max((a + b).mag2, (a + C(re: -b.re, im: -b.im)).mag2, (c + d).mag2, (c + C(re: -d.re, im: -d.im)).mag2) / (e * 32)
                } else {
                    var z = C(); for j in 0..<len { let v = r[o + 2 * (g + j)]; e += v.mag2; z = z + v * base[(g + j) % turn] * rot[(k % pieces) * P + skip + j] }
                    let w = 1 / e.squareRoot(); held = held + C(re: z.re * w, im: z.im * w)
                    if k % pieces == pieces - 1 { s += held.mag2 / Float(len * pieces); held = C() }
                }
            }
            sum[o] = s * Float(pieces) / Float(n)
        }
        let at = sum.indices.max { sum[$0] < sum[$1] }!, m = sum.reduce(0, +) / Float(sum.count), sd = (sum.reduce(Float(0)) { $0 + ($1 - m) * ($1 - m) } / Float(sum.count)).squareRoot()
        return pieces > 1 ? (sum[at], at) : sum[at] - m > 0.1 && sum[at] - m > 6 * sd ? (sum[at] - m, at) : (0, 0)
    }
}

/// 75 bit/s: each pair of bits is one of four 32-symbol patterns. The energies of all the echoes are added, without an equaliser.
final class MilWalsh {
    private let p: Mil110.Plan; private var r: [C], set = 0, w = [Float](repeating: 1, count: 15), slope: Float = 0, turn: Float = 0
    private(set) var noise: Float = 0.5
    static let lead = 6
    init(_ r: [C], _ p: Mil110.Plan) { self.p = p; self.r = [C](repeating: C(), count: Self.lead) + r }
    /// Two soft bits for each group.
    func push(_ new: [C]) -> [Float] {
        r += new; var out: [Float] = [], o = 0
        while o + 64 + 16 <= r.count {
            let g = set * 32, last = (set + 1) % (p.block / 32) == 0; set += 1
            let ref = (0..<32).map { j -> C in let a = -slope * (Float(j) - 15.5); return C(re: cos(a), im: sin(a)) * Mil110.turns[Mil110.scramble[(g + j) % 160]].conj }
            var m = [Float](repeating: 0, count: 4), prof = [[Float]](), halves = [[C]](), e: Float = 1e-20
            for j in 0..<64 { e += r[o + Self.lead + j].mag2 / 2 }
            for d in 0..<15 {
                var a = [C](repeating: C(), count: 8)       // four patterns, first and second half
                for j in 0..<32 { let v = r[o + d + 2 * j] * ref[j]; for k in 0..<4 { let t = Mil110.walsh[last ? k + 4 : k][j & 7]; let i = k + (j < 16 ? 0 : 4); a[i] = t == 0 ? a[i] + v : a[i] + C(re: -v.re, im: -v.im) } }
                let q = (0..<4).map { (a[$0] + a[$0 + 4]).mag2 / (32 * e) }
                prof.append(q); halves.append(a); for k in 0..<4 { m[k] += w[d] * q[k] }
            }
            let win = m.indices.max { m[$0] < m[$1] }!, tot = w.reduce(0, +); for k in 0..<4 { m[k] /= max(tot, 1e-6) }
            // 00, 01, 11, 10 (table IX)
            let v = [m[0], m[1], m[3], m[2]]; out += [(max(v[2], v[3]) - max(v[0], v[1])) * 32, (max(v[1], v[3]) - max(v[0], v[2])) * 32]
            var z = C(); for d in 0..<15 { let rest = (prof[d].reduce(0, +) - prof[d][win]) / 3; w[d] = 0.9 * w[d] + 0.1 * max(0, prof[d][win] - rest) * 8; z = z + halves[d][win + 4] * halves[d][win].conj }
            slope = max(-0.05, min(0.05, slope + 0.03 * atan2(z.im, z.re) / 16))
            noise = 0.97 * noise + 0.03 * (1 - prof.map { $0[win] }.max()!)
            o += 64
            let c = w.indices.reduce(Float(0)) { $0 + Float($1 - Self.lead) * w[$1] } / max(w.reduce(0, +), 1e-6)
            if set > 20, abs(c) > 3 { let k = c > 0 ? 1 : -1; w = k > 0 ? Array(w.dropFirst()) + [0] : [0] + w.dropLast(); o += k }
        }
        if o > 0 { r.removeFirst(min(o, r.count)) }
        return out
    }
}

/// One transmission: from half symbols to text.
final class MilMessage {
    let id: Int, plan: Mil110.Plan, start: Double, hz: Double
    private(set) var over = false, text = "", kind = "", good = 0, blocks = 0
    private let src: HalfSymbols?, order: [Int], fresh: Bool
    private var eq: StanagDemod?, tones: MilWalsh?, spin: Double, phase = 0.0, skip: Int, soft: [Float] = [], conv = ConvStream(marks: false), bits: [UInt8] = [], bad = 0, ended = false

    /// `r` begins with preamble segment `s`.
    init(id: Int, r: [C], s: Mil110.Start, base: Double, at: Double) {
        self.id = id; plan = s.plan; start = at; hz = base + s.hz; src = nil; spin = s.hz; fresh = true; order = plan.size > 0 ? Mil110.order(plan) : []
        let p = s.plan, lead = s.count + 1
        if p.rate == 75 { skip = lead * 960; tones = MilWalsh([], p) }
        else {
            skip = 0
            eq = StanagDemod([], p.phases, lam: 0.99) { f in
                guard f < lead else { return Mil110.frame(p, f - lead) }
                let v = Mil110.segment(p, s.count - f).map { Mil110.turns[$0] }; return SymbolFrame(known: v, rot: v)
            }
        }
        feed(r)
    }
    /// Locked on midway: `first` is the start of a block in `r`; `src` keeps giving half symbols already centred.
    init(id: Int, r: [C], plan p: Mil110.Plan, first: Int, src: HalfSymbols, hz: Double, at: Double) {
        self.id = id; plan = p; start = at; self.hz = hz; self.src = src; spin = 0; fresh = false; order = p.size > 0 ? Mil110.order(p) : []
        if p.rate == 75 { skip = first; tones = MilWalsh([], p) }
        else {
            // start before the block, to train the equaliser; those data are thrown away
            let lead = first / 960; skip = first - 960 * lead; eq = StanagDemod([], p.phases, lam: 0.99) { Mil110.frame(p, $0 - lead) }; toss = lead * 480 * p.data / (p.data + p.probe)
        }
        feed(r)
    }
    private var toss = 0
    /// Audio (only when locked on midway) or half symbols.
    func push(_ x: [Float], _ r: [C]) { feed(src?.push(x) ?? r) }
    private func feed(_ n: [C]) {
        var r = n; if skip > 0 { let k = min(skip, r.count); r.removeFirst(k); skip -= k; phase -= 2 * .pi * spin * Double(k) / 4800 }
        if spin != 0 { for i in r.indices { r[i] = r[i] * C(re: Float(cos(phase)), im: Float(sin(phase))); phase -= 2 * .pi * spin / 4800; if phase < -.pi { phase += 2 * .pi } } }
        guard !over, !r.isEmpty else { return }
        if let t = tones { soft += t.push(r) }
        else if let q = eq {
            var z = q.push(r); if toss > 0 { let k = min(toss, z.count); z.removeFirst(k); toss -= k }
            for v in z { soft += Mil110.soft(v.z, v.noise, plan.bits, Mil110.map[plan.bits]) }
        }
        take()
    }
    private func take() {
        let had = bits.count
        if plan.size == 0 { bits += soft.map { $0 > 0 ? 1 : 0 }; soft = [] }
        while plan.size > 0, soft.count >= plan.size, !ended {
            var u = [Float](repeating: 0, count: plan.size); for i in 0..<plan.size { u[order[i]] = soft[i] }
            soft.removeFirst(plan.size); let v = conv.push(StanagReader.fold(u, plan.rep)); add(v)
        }
        let noise = tones?.noise ?? eq?.noise ?? 0
        bad = noise > (plan.rate == 75 ? 0.93 : 0.85) ? bad + 1 : 0
        if ended || bad > 2 { finish() } else if bits.count != had { read() }
    }
    private func add(_ v: (bits: [UInt8], fit: Float, blank: [Bool])) {
        guard !v.bits.isEmpty else { return }
        blocks += 1; if v.fit > 0.92 { good += 1 }
        bits += v.bits
        // the end of the message is a fixed 32-bit mark
        let from = max(0, bits.count - v.bits.count - 32); var w: UInt32 = 0
        for i in from..<bits.count { w = w << 1 | UInt32(bits[i]); if i - from >= 31, w == 0x4B65A5B2 { bits.removeLast(bits.count - (i - 31)); ended = true; break } }
    }
    func finish() {
        guard !over else { return }
        if plan.size > 0, !ended { add(conv.push([], end: true)) }
        over = true; read()
    }
    private func read() {
        guard !plan.voice else { kind = "voce digitale: non leggibile"; return }
        guard plan.size == 0 || good * 10 >= blocks * 7 else { kind = "segnale debole"; return }
        // whoever sends octets without start bits begins from the first bit of the message
        for o in fresh ? [0] : Array(0..<8) { for up in [false, true] {
            if let t = Self.octets(bits, o, up, least: fresh ? 8 : 24) { kind = "ottetti ASCII"; text = t; return }
        } }
        let (k, t) = StanagText.read(bits); if !k.isEmpty { kind = k; text = t }
    }
    static func octets(_ b: [UInt8], _ from: Int, _ up: Bool, least: Int) -> String? {
        var t = "", ok = 0, n = 0, tail = 0
        for i in stride(from: from, through: b.count - 8, by: 8) {
            var c = 0; for j in 0..<8 { c |= Int(b[i + j]) << (up ? 7 - j : j) }
            n += 1; if c == 0 { tail += 1; continue }
            if c >= 32 && c < 127 || c == 10 || c == 13 || c == 9 { ok += 1; if c != 13 { t.unicodeScalars.append(UnicodeScalar(UInt8(c))) } } else { t += "·" }
        }
        n -= tail; return ok >= least && ok * 100 >= n * 95 && tail <= n ? t : nil
    }
    var detail: String { plan.name + (kind.isEmpty ? "" : ", " + kind) }
}

/// Always listening: a short message lasts less than one window and the preamble goes by only once.
final class MilReader {
    static let mode = "MIL-188-110A"
    private let half = HalfSymbols(1800); private var r: [C] = [], base = 0, from = 0, id = 7_000_000, tries = 0, tryAt = -99.0
    private(set) var now: MilMessage?

    /// `x` ends at time `t`.
    func push(_ x: [Float], now t: Double) -> (hits: [Hit], reads: [Reading]) {
        let n = half.push(x); r += n
        var reads: [Reading] = [], hits: [Hit] = [], fed = false
        // a segment starts anywhere; only where it has already arrived in full is examined
        while r.count - from > 960 {
            let end = min(from + 960, r.count - 960); defer { from = end }
            guard let s = Mil110.find(r, from..<end, hz: [-75, -50, -25, 0, 25, 50, 75]) else { continue }
            let at = t - Double(r.count - s.at) / 4800
            // the same preamble, segment after segment
            if let m = now, !m.over { if at < busy { continue }; m.finish(); if let q = reading(m) { reads.append(q) } }
            id += 1; now = MilMessage(id: id, r: Array(r[s.at...]), s: s, base: 1800, at: at); fed = true; busy = at + 0.2 * Double(s.count + 1) + 0.1
        }
        if from > 40_000 { let k = from - 2000; r.removeFirst(k); from -= k }
        if let m = now {
            if !fed { m.push(x, n) }
            var h = Hit(mode: Self.mode, lo: m.hz - 1200, hi: m.hz + 1200, certainty: .verified, score: 2, detail: m.detail); h.lo = max(200, h.lo); h.hi = min(3300, h.hi); hits.append(h)
            if let q = reading(m) { reads.append(q) }
            if m.over { now = nil }
        }
        return (hits, reads)
    }
    private var busy = -1.0, told = ""
    private func reading(_ m: MilMessage) -> Reading? {
        guard !m.text.isEmpty, m.text + "\(m.over)" != told else { return nil }; told = m.text + "\(m.over)"
        var q = Reading(id: m.id, mode: Self.mode, start: m.start, freq: m.hz, snr: nil, text: m.text, from: nil, to: nil, grid: nil)
        q.detail = m.detail; q.checked = m.good * 10 >= m.blocks * 8 && m.blocks > 0; q.done = m.over; return q
    }
    /// The recogniser sees the framing but the preamble has already gone: `audio` ends at time `t`.
    @discardableResult func late(_ audio: [Float], now t: Double) -> Bool {
        guard now == nil, t - tryAt > 12 else { return false }; tryAt = t
        guard let l = Mil110.late(audio) else { return false }
        let src = HalfSymbols(l.hz), r = src.push(audio); id += 1
        now = MilMessage(id: id, r: r, plan: l.plan, first: l.first, src: src, hz: l.hz, at: t - Double(r.count - l.first) / 4800); return true
    }
}
