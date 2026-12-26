import Foundation
import Accelerate

/// Throb and ThrobX: each letter is a pair of tones (or a single one) that rises and dies within the symbol.
/// There is no error correction: the signal is believed when it pulses at the right rate, sits on two tones and the letters look like a language.
enum Throb {
    struct Plan { var name: String, n: Int, gap: Double, T: Int, full: Bool, x: Bool
        var width: Double { Double(n - 1) * gap } }
    static let plans = [Plan(name: "Throb 1", n: 9, gap: 8, T: 8192, full: false, x: false), Plan(name: "Throb 2", n: 9, gap: 8, T: 4096, full: false, x: false), Plan(name: "Throb 4", n: 9, gap: 16, T: 2048, full: true, x: false),
                        Plan(name: "ThrobX 1", n: 11, gap: 7.8125, T: 8192, full: false, x: true), Plan(name: "ThrobX 2", n: 11, gap: 7.8125, T: 4096, full: false, x: true), Plan(name: "ThrobX 4", n: 11, gap: 15.625, T: 2048, full: true, x: true)]
    static func plan(_ m: String) -> Plan? { plans.first { $0.name == m } }
    /// Pairs of tones (from 1, in base 16) and letters: ␀ idle, ⇧ capitals.
    static let pairs = table("55 45 12 13 14 46 15 16 17 37 18 23 24 28 25 56 26 29 34 35 19 36 89 38 33 22 11 39 47 48 49 57 58 59 67 68 69 78 79 88 77 66 44 99 27", "␀ABCD⇧FGHIJKLMNOPQRSTUVWXYZ1234567890,.'/)(E ")
    static let pairsX = table("6B 16 26 25 27 28 56 29 2A 48 46 2B 34 35 36 69 6A 37 38 39 68 67 3A 3B 45 47 49 4A 12 13 14 15 17 18 19 1A 23 24 4B 57 58 59 5A 5B 78 79 7A 7B 89 8A 8B 9A 9B AB 1B", "␀ ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890,.'/)(#\"+-;:?!@=\n")
    static let shifted: [Int: String] = [0x19: "?", 0x28: "@", 0x37: "-", 0x55: "\n"]
    private static func table(_ p: String, _ c: String) -> [Int: Character] { Dictionary(uniqueKeysWithValues: zip(p.split(separator: " ").map { Int($0, radix: 16)! }, c)) }
    static func pulse(_ p: Plan, _ n: Int) -> [Float] {
        (0..<n).map { i in
            let t = (Double(i) + 0.5) / Double(n); if p.full { return Float(0.5 - 0.5 * cos(2 * .pi * t)) }
            let e = min(t, 1 - t); return e >= 0.2 ? 1 : Float(0.5 - 0.5 * cos(.pi * e / 0.2))
        }
    }
    /// How much more likely a letter is in a text than by chance (bits).
    static func taste(_ c: Character, _ all: Int) -> Double {
        let f: [Character: Double] = [" ": 17, "E": 9, "T": 6, "A": 6.5, "O": 6.5, "I": 6, "N": 6, "S": 5, "R": 5.5, "H": 3, "L": 3.5, "D": 3.5, "C": 3.5, "U": 2.5, "M": 2.8, "P": 2, "F": 1.5, "G": 1.5, "W": 1.3, "Y": 1.2, "B": 1.2, "V": 1, "K": 1.5, "X": 0.5, "Q": 1, "J": 0.3, "Z": 0.7, "9": 1, "5": 1, ".": 1, ",": 0.7, "?": 0.3, "\n": 0.8]
        return log2((f[c] ?? (c.isNumber ? 0.7 : 0.15)) / 100 * Double(all))
    }
    /// One symbol: energy of the tones with two guard ones on each side → pair, and share in the two tones.
    static func pick(_ e: [Float], _ p: Plan) -> (key: Int, share: Float) {
        var a = 2, b = -1; for j in 3..<p.n + 2 where e[j] > e[a] { a = j }
        for j in 2..<p.n + 2 where j != a && (b < 0 || e[j] > e[b]) { b = j }
        let tot = max(e.reduce(0, +), 1e-20)
        if e[a] > 5 * e[b] {
            // a single tone is valid in Throb; in ThrobX there are always two
            return p.x ? (0, 0.3) : ((a - 1) * 17, e[a] / tot)
        }
        let lo = min(a, b) - 1, hi = max(a, b) - 1
        return (lo << 4 | hi, (e[a] + e[b]) / tot)
    }
    static func flip(_ k: Int, _ n: Int) -> Int { (n + 1 - (k & 15)) << 4 | (n + 1 - (k >> 4)) }

    struct Found { var plan: Plan, f: Double, at: Int, share: Float, taste: Double, rev: Bool }      // f: centre; at: start of a symbol
    static func test(_ x: [Float], _ f0: Double, _ p: Plan) -> Found? {
        let step = p.gap > 10 ? 16 : 32, L = 8 * step, N = p.T / step, cut = Double(3 * step) / 4 / Double(step) / Double(step)
        var win = hann(L); for i in 0..<L { let t = Double(i) - Double(L - 1) / 2, a = .pi * cut * t; win[i] *= abs(a) < 1e-9 ? 1 : Float(sin(a) / a) }
        let g = 1 / win.reduce(0, +); win = win.map { $0 * g }
        let b = baseband(x, f0, win, step: step); guard b.count > 15 * N else { return nil }
        // the power must pulse at the symbol rate
        let cap = 8 * b.map(\.mag2).median; var s = C(), q: Float = 0, m: Float = 0
        for i in b.indices { m += min(b[i].mag2, cap) }; m /= Float(b.count)
        var slow = C()
        for i in b.indices {
            let v = min(b[i].mag2, cap) - m, a = -2 * Float.pi * Float(i % N) / Float(N), h = -Float.pi * Float(i % (2 * N)) / Float(N)
            s.re += v * cos(a); s.im += v * sin(a); q += v * v; slow.re += v * cos(h); slow.im += v * sin(h)
        }
        // if it also pulses at half the rate it is a slower Throb
        guard slow.mag < 0.6 * s.mag else { return nil }
        guard s.mag > 3 * (q / 2).squareRoot() else { return nil }
        // maximum power at mid-symbol
        let mid = Int((Double(atan2(-s.im, s.re)) / (2 * .pi) + 1.5) * Double(N)) % N
        let w = pulse(p, N), fft = Fold(1024), hz = FS / Double(step) / 1024, gap = p.gap / hz, side = Double(p.n - 1) / 2
        var best: Found?, top = 0.0
        for d in -2...2 {
            let from = (mid + d * N / 16 + N) % N, K = (b.count - from) / N; let least = p.T > 5000 ? 14 : 22; guard K >= least else { continue }
            let rows = (0..<K).map { fft.power(b, from + $0 * N, N, w) }
            for o in stride(from: -1.6 * gap, through: 1.6 * gap, by: gap / 16) {
                let e = rows.map { r in (-2..<p.n + 2).map { r[Int((512 + o + (Double($0) - side) * gap).rounded())] } }, got = e.map { pick($0, p) }
                let share = got.map(\.share).mean; guard share > 0.56 else { continue }
                // all symbols doubled: it is a slower Throb read at half the step
                let twin = zip(got, got.dropFirst()).filter { $0.key == $1.key && $0.key != 0x55 }.count; guard twin * 10 < 3 * got.count else { continue }
                let real = got.filter { $0.share > 0.5 }; guard real.count >= least, Set(real.map(\.key)).count >= 6 else { continue }
                for rev in [false, true] {
                    let c = letters(real.map(\.key), p, rev), t = c.reduce(0.0) { $0 + taste($1, p.x ? 55 : 45) } / Double(max(1, c.count))
                    guard c.count >= least - 4, genuine(real.map(\.key), p, rev) else { continue }
                    let v = Double(share) + 0.1 * t
                    if v > top { top = v; best = Found(plan: p, f: f0 + o * hz, at: (from + (K - 1) * N) * step + L / 2, share: share, taste: t, rev: rev) }
                }
            }
        }
        return best
    }
    /// Without error correction any pulsation gives letters: the name is given only if there is a radio-call word among them,
    /// and if the pairs are not almost all of neighbouring tones, as with a single blurred tone (CW, FSK, radar).
    private static let words = ["CQ CQ", " DE ", " THE ", " TNX ", " RST ", "599 ", " NAME ", " QTH ", " 73 ", " UR ", " CALL ", " TEST ", " ANT ", " PSE ", " CPY", " RIG ", " AND ", " FER ", " QSO ", " BTU ", " TU ", " HW ", " OP ", " WX ", " IS ", " DI ", " IL ", " CHE ", " UND ", " DER "]
    static func genuine(_ k: [Int], _ p: Plan, _ rev: Bool) -> Bool {
        let k = k.filter { $0 != 0x55 }, side = k.filter { ($0 & 15) - ($0 >> 4) < 2 }.count, often = Dictionary(k.map { ($0, 1) }, uniquingKeysWith: +).values
        guard often.count >= 8, side * 5 <= 2 * k.count, often.max()! * 10 <= 3 * k.count else { return false }
        var t = ""; for c in k.compactMap({ (p.x ? pairsX : pairs)[rev ? flip($0, p.n) : $0] }) where c != "⇧" { t.append(c == "␀" || c == "\n" ? " " : c) }
        return words.contains { t.contains($0) }
    }
    /// Real letters among the pairs, without idle and capitals.
    static func letters(_ k: [Int], _ p: Plan, _ rev: Bool) -> [Character] {
        k.map { rev ? flip($0, p.n) : $0 }.compactMap { (p.x ? pairsX : pairs)[$0] }.filter { $0 != "␀" && $0 != "⇧" }
    }
    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        var best: [Found] = []
        for p in plans {
            let w = p.width / 2 + p.gap / 2, side = max(20, p.gap * 2); var c: [(Double, Double)] = []
            for f in stride(from: 250 + w, to: 3200 - w, by: psd.hz) {
                let r = psd.avg(f - w, f + w) / max(psd.avg(f - w - 2 * side, f - w - side / 2), psd.avg(f + w + side / 2, f + w + 2 * side), 1e-20)
                if r > 1.5 { c.append((f, r)) }
            }
            var used: [Double] = []
            for (f, _) in c.sorted(by: { $0.1 > $1.1 }) where used.count < 4 && !used.contains(where: { abs($0 - f) < w }) {
                used.append(f)
                if let g = test(p.T > 5000 ? x : Array(x.suffix(p.T * 40)), f, p), good(g) { best.append(g) }
            }
        }
        func worth(_ g: Found) -> Double { Double(g.share) + 0.1 * g.taste }
        guard let g = best.max(by: { worth($0) < worth($1) }) else { return [] }
        // Throb and ThrobX have almost equal spacings: if a few symbols cannot tell them apart, wait
        if best.contains(where: { $0.plan.name != g.plan.name && abs($0.f - g.f) < g.plan.width && worth($0) > worth(g) - 0.03 }) { return [] }
        var h = Hit(mode: g.plan.name, lo: g.f - g.plan.width / 2 - g.plan.gap / 2, hi: g.f + g.plan.width / 2 + g.plan.gap / 2, certainty: g.share > 0.75 ? .verified : .probable, score: 1 + Double(g.share), detail: "coppie di toni a tempo")
        h.snr = psd.snr(h.lo, h.hi)
        return [h]
    }
    static func good(_ g: Found) -> Bool { g.taste > 0.55 && Double(g.share) + 0.1 * g.taste > 0.68 }
}
/// Power spectrum of complex samples, with zero in the centre.
final class Fold {
    private let n: Int, lg: vDSP_Length, setup: FFTSetup
    init(_ n: Int) { self.n = n; lg = vDSP_Length(n.trailingZeroBitCount); setup = vDSP_create_fftsetup(lg, FFTRadix(kFFTRadix2))! }
    deinit { vDSP_destroy_fftsetup(setup) }
    func power(_ x: [C], _ at: Int, _ len: Int, _ w: [Float]) -> [Float] {
        var re = [Float](repeating: 0, count: n), im = re, out = re
        for i in 0..<len { let s: Float = i & 1 == 0 ? 1 : -1; re[i] = x[at + i].re * w[i] * s; im[i] = x[at + i].im * w[i] * s }
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in
            var s = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!)
            vDSP_fft_zip(setup, &s, 1, lg, FFTDirection(FFT_FORWARD)); vDSP_zvmags(&s, 1, &out, 1, vDSP_Length(n))
        } }
        return out
    }
}

final class ThrobReader: LiveText {
    let mode: String; private(set) var over = false
    var band: (Double, Double) { (f - p.width / 2 - p.gap / 2, f + p.width / 2 + p.gap / 2) }
    private let id: Int, p: Throb.Plan, rev: Bool, f0: Double, fine: Double, group: Int, pulse: [Float]
    private var f: Double, drift = 0, waves: [Int: [(c: [Float], s: [Float])]] = [:]
    private var buf: [Float], base: Int, at = 0, first = 0
    private static let look = 3
    private var near: [(key: Int, share: Float)] = [], weak = 0, text = "", up = false, blank = false

    init?(_ hit: Hit, id: Int, audio: [Float], now: Int) {
        guard let p = Throb.plan(hit.mode) else { return nil }
        let tail = min(audio.count, p.T > 5000 ? 240_000 : 40 * p.T)
        guard let g = Throb.test(Array(audio.suffix(tail)), hit.center, p), Throb.good(g) else { return nil }
        self.id = id; self.p = p; mode = p.name; rev = g.rev; f0 = g.f; f = g.f; pulse = Throb.pulse(p, p.T); buf = audio; base = now - audio.count
        fine = 0.15 * FS / Double(p.T); group = p.T > 5000 ? 4 : 8
        at = now - tail + g.at
        var back: [[(key: Int, share: Float)]] = [], q = at, miss = 0
        while q - group * p.T - p.T / 16 >= base, miss < 3 {
            q -= group * p.T; let b = best(q)
            if b.share > 0.6 { q = b.at; drift = b.drift; miss = 0 } else { miss += 1 }
            back.append(b.got)
        }
        // restart from the oldest point with the tone on the other side
        first = q; past = back.reversed().flatMap { $0 }
        drift = 0; advance()
    }
    private var past: [(key: Int, share: Float)] = []
    private func wave(_ m: Int) -> [(c: [Float], s: [Float])] {
        if let w = waves[m] { return w }
        let w = (-2..<p.n + 2).map { j -> (c: [Float], s: [Float]) in
            let a = 2 * Double.pi * (f0 + Double(m) * fine + (Double(j) - Double(p.n - 1) / 2) * p.gap) / FS
            return ((0..<p.T).map { pulse[$0] * Float(cos(a * Double($0))) }, (0..<p.T).map { pulse[$0] * Float(sin(a * Double($0))) })
        }
        if waves.count > 6 { waves = [:] }
        waves[m] = w; return w
    }
    private func symbols(_ q: Int, _ m: Int) -> [(key: Int, share: Float)] {
        let w = wave(m)
        return (0..<group).map { k in
            let i = q + k * p.T - base; guard i >= 0, i + p.T <= buf.count else { return (0, 0) }
            return buf.withUnsafeBufferPointer { b in
                Throb.pick(w.map { t in var x: Float = 0, y: Float = 0; vDSP_dotpr(b.baseAddress! + i, 1, t.c, 1, &x, vDSP_Length(p.T)); vDSP_dotpr(b.baseAddress! + i, 1, t.s, 1, &y, vDSP_Length(p.T)); return x * x + y * y }, p)
            }
        }
    }
    private func best(_ q: Int) -> (got: [(key: Int, share: Float)], share: Float, at: Int, drift: Int) {
        var g = symbols(q, drift), s = g.map(\.share).mean, a = q, d = drift; let s0 = s
        for (e, m) in [(-p.T / 32, 0), (p.T / 32, 0), (0, -1), (0, 1)] { let v = symbols(q + e, drift + m), t = v.map(\.share).mean; if t > s, t > s0 + 0.01 { g = v; s = t; a = q + e; d = drift + m } }
        return (g, s, a, d)
    }
    private func advance() {
        while at + group * p.T + p.T / 16 < base + buf.count {
            let b = best(at); past += b.got
            if b.share > 0.6 { at = b.at; drift = b.drift; f = f0 + Double(drift) * fine; weak = 0 } else { weak += group }
            at += group * p.T
        }
        let k = at - 2 * p.T - base; if k > 80_000 { buf.removeFirst(k); base += k }
    }
    func push(_ x: [Float]) -> Reading? {
        buf += x; if !x.isEmpty { advance() }
        let had = text.count, look = Self.look; over = Double(weak * p.T) > 8 * FS
        for g in past { near.append(g); if near.count > 2 * look + 1 { near.removeFirst() }; if near.count > look { emit(near.count - 1 - look) } }
        past = []
        if over { for i in max(0, near.count - look)..<near.count { emit(i) } }
        guard text.count != had || over, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var r = Reading(id: id, mode: mode, start: Double(first) / FS, freq: f, snr: nil, text: text, from: Streamed.sender(text), to: nil, grid: nil)
        r.checked = false; r.done = over           // without correction nothing guarantees the letters
        return r
    }
    private func emit(_ i: Int) {
        let g = near[max(0, i - Self.look)...min(near.count - 1, i + Self.look)].map(\.share)
        guard g.count > Self.look, g.mean > 0.6 else { up = false; return }
        guard near[i].share > 0.58 else { text += "·"; up = false; return }
        let k = rev ? Throb.flip(near[i].key, p.n) : near[i].key
        if up { up = false; text += Throb.shifted[k] ?? "·"; return }
        guard let c = (p.x ? Throb.pairsX : Throb.pairs)[k] else { return }
        if c == "⇧" { up = true; return }
        // in ThrobX idle and space swap at every use: after a letter it is a space, alone it is idle
        if p.x, c == "␀" || c == " " { if !text.isEmpty, !blank { text += " " }; blank = true; return }
        blank = false; if c != "␀" { text.append(c) }
    }
}
