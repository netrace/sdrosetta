import Foundation

/// CHU (Ottawa): from second 31 to 39 ten characters at 300 baud, tones 2025/2225 Hz.
/// Frame A: `6 ddd hh mm ss` sent twice the same; frame B: `x d aaaa tt cc`, the second time with inverted bits. The two digits of each byte are swapped.
final class ChuDecoder {
    struct Frame { var digits: [Int], b: Bool, errors: Int, start: Double, freq: Double, quality: Float }
    private let bank = FskBank(rate: FS, baud: 300, shift: 200, centers: stride(from: 2045, through: 2205, by: 20).map { Double($0) }, phases: 5)
    private var origin: Double?, done: [Int]
    private var last = -99.0, id = 22_000_000, sent = ""
    private var minute: (at: Double, day: Int, h: Int, m: Int, s: Int, n: Int, clean: Bool)?, extra: (at: Double, year: Int, dut: Int, tai: Int, leap: Int)?
    init() { done = Array(repeating: 2, count: bank.lanes.count) }

    func push(_ x: [Float], now: Double) -> [Reading] {
        if origin == nil { origin = now - Double(x.count) / FS }
        bank.push(x)
        var f: [Frame] = []
        for c in bank.centers.indices { for p in 0..<bank.phases {
            let q = bank.index(c, 0, p), first = bank.lanes[q].first, n = bank.lanes[q].bits.count
            bank.lanes[q].bits.withUnsafeBufferPointer { v in
                var i = done[q] - first
                while i + 110 <= n { if var g = Self.frame(v, i) { g.start = origin! + bank.at(p, first + i) / FS; g.freq = bank.centers[c]; f.append(g) }; i += 1 }
                done[q] = first + i
            }
            let k = done[q] - first; if k > 0 { bank.lanes[q].bits.removeFirst(k); bank.lanes[q].first += k }
        } }
        var best: [Frame] = []
        for g in f.sorted(by: { ($0.errors, -$0.quality) < ($1.errors, -$1.quality) }) where !best.contains(where: { abs($0.start - g.start) < 0.5 }) { best.append(g) }
        for g in best.sorted(by: { $0.start < $1.start }) where g.start - last > 0.5 { last = g.start; take(g) }
        return reading(best.first?.freq ?? 2125)
    }
    /// 30 known start and stop bits, 40 repeated data bits: noise does not look like it.
    static func frame(_ v: UnsafeBufferPointer<Float>, _ i: Int) -> Frame? {
        var bad = 0, q: Float = 0
        for c in 0..<10 {
            let s = v[i + 11 * c], a = v[i + 11 * c + 9], b = v[i + 11 * c + 10]
            if s > 0 { bad += 1 }; if a < 0 { bad += 1 }; if b < 0 { bad += 1 }; q += a + b - s
            if bad > 3 { return nil }
        }
        var same: Float = 0, opp: Float = 0
        for c in 0..<5 { for b in 1...8 { let x = v[i + 11 * c + b], y = v[i + 11 * (c + 5) + b]; same += abs(x + y); opp += abs(x - y) } }
        let isB = opp > same; var d: [Int] = [], miss = 0
        for c in 0..<5 {
            var w = 0
            for b in 0..<8 { let x = v[i + 11 * c + b + 1], y = isB ? -v[i + 11 * (c + 5) + b + 1] : v[i + 11 * (c + 5) + b + 1]; if (x > 0) != (y > 0) { miss += 1 }; if x + y > 0 { w |= 1 << b } }
            d += [w & 15, w >> 4]
        }
        guard miss <= 6 else { return nil }
        func n(_ r: ClosedRange<Int>) -> Int? { r.allSatisfy { d[$0] < 10 } ? r.reduce(0) { $0 * 10 + d[$1] } : nil }
        if isB { guard d[0].nonzeroBitCount & 1 == 0, d[1] < 10, let y = n(2...5), y >= 1990, y < 2100, let t = n(6...7), t >= 30, t < 60, n(8...9) != nil else { return nil } }
        else { guard d[0] == 6, let g = n(1...3), g >= 1, g <= 366, let h = n(4...5), h < 24, let m = n(6...7), m < 60, let s = n(8...9), s >= 31, s <= 39 else { return nil } }
        return Frame(digits: d, b: isB, errors: bad + miss, start: 0, freq: 0, quality: q / 30)
    }
    private func take(_ f: Frame) {
        let d = f.digits
        // the first bit starts 133 ms after the second
        if f.b { extra = (f.start - 31.133, d[2] * 1000 + d[3] * 100 + d[4] * 10 + d[5], (d[0] & 1 == 1 ? -1 : 1) * d[1], d[6] * 10 + d[7], d[0] & 6); return }
        let s = d[8] * 10 + d[9], at = f.start - 0.133 - Double(s), day = d[1] * 100 + d[2] * 10 + d[3], h = d[4] * 10 + d[5], m = d[6] * 10 + d[7]
        if let o = minute, abs(at - o.at) < 0.2 {
            if o.day == day, o.h == h, o.m == m { minute = (o.at, day, h, m, s, o.n + 1, o.clean || f.errors == 0) } else if !o.clean, f.errors == 0 || o.n < 2 { minute = (at, day, h, m, s, 1, f.errors == 0) }
        } else { minute = (at, day, h, m, s, 1, f.errors == 0) }
    }
    private func reading(_ f: Double) -> [Reading] {
        // one frame alone can be found in a voice; the station sends eight in a row, all saying the same minute
        guard let t = minute, t.n > 1 else { return [] }
        var s = "CHU · ", note = "", ok = true
        // the year arrives once a minute and is valid for the following minutes too
        let e = extra.flatMap { abs(($0.at - t.at) / 60 - (($0.at - t.at) / 60).rounded()) < 0.005 && t.at - $0.at < 3600 && t.at - $0.at > -1 ? $0 : nil }
        if let e {
            let leap = e.year % 4 == 0 && e.year % 100 != 0 || e.year % 400 == 0
            var m = 0, g = t.day; let l = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
            while m < 12, g > l[m] { g -= l[m]; m += 1 }
            if m < 12 { s += String(format: "%04d-%02d-%02d ", e.year, m + 1, g) } else { ok = false }
            note = String(format: " · DUT1 %+.1f s · TAI-UTC %d s", Double(e.dut) / 10, e.tai) + (e.leap == 2 ? " · secondo intercalare in arrivo" : "")
        }
        s += String(format: "%02d:%02d:%02d UTC", t.h, t.m, t.s) + (e == nil ? " · giorno \(t.day) dell'anno" : "") + note
        guard s != sent else { return [] }
        sent = s
        var r = Reading(id: id, mode: "CHU", start: t.at + Double(t.s), freq: f, snr: nil, text: s, from: nil, to: nil, grid: nil)
        r.detail = "ora campione dal Canada"; r.checked = ok; return [r]
    }
}

/// Ticks every second of time and frequency stations: very short pulses exactly one second apart.
final class TickFinder {
    private static let step = 20, per = 400                                   // 2.5 ms; 400 steps per second
    private let bands = stride(from: 400.0, through: 2600, by: 100).map { $0 }, win = hann(80)
    private var env: [[Float]], tail: [Float] = [], base = 0
    init() { env = Array(repeating: [], count: 23) }

    func push(_ x: [Float]) -> [Hit] {
        let y = tail + x
        var n = 0
        for (i, f) in bands.enumerated() {
            let b = baseband(y, f, win, step: Self.step); n = b.count
            env[i] += b.map { $0.mag2 }; let d = env[i].count - 30 * Self.per; if d > 0 { env[i].removeFirst(d) }
        }
        tail = Array(y[(n * Self.step)...])
        let secs = env[0].count / Self.per; guard secs >= 15 else { return [] }
        let folds = env.map { Self.fold($0.suffix(secs * Self.per)) }
        guard let i = folds.indices.max(by: { folds[$0].max()! < folds[$1].max()! }) else { return [] }
        let g = folds[i], p = g.max()!, k = g.firstIndex(of: p)!
        // probability that noise gets there, over all instants and bands: 5 in a hundred thousand at 15 s, 2 in ten thousand at 25 s
        guard p > (secs >= 25 ? 3.5 : 5) else { return [] }
        func far(_ a: Int, _ b: Int) -> Int { let d = abs(a - b); return min(d, Self.per - d) }
        var a = 0, b = 0; while a < 150, g[(k - a - 1 + Self.per) % Self.per] > p / 4 { a += 1 }; while b < 150, g[(k + b + 1) % Self.per] > p / 4 { b += 1 }
        let ms = Double(a + b + 1) * 2.5 - 5                                      // window broadening removed
        // WWV 5 ms, BPM 10; PD240 has a 20 ms sync at 1200 Hz exactly every second and is not a time signal
        guard ms <= 10 || ms > 85 && ms < 120 || ms > 280 && ms < 325 else { return [] }
        let mid = (k + (b - a) / 2 + Self.per) % Self.per
        // a single pulse per second; within 0.1 s there may be the echo or another station
        guard g.indices.allSatisfy({ far($0, mid) <= 40 + (a + b) / 2 || g[$0] < p / 4 }) else { return [] }
        // a coastal radar sweeps the band once a second and touches each frequency at a different instant; a static crash touches them all at once
        for j in folds.indices where abs(bands[j] - bands[i]) >= 400 { guard folds[j].max()! < max(4, p / 4) else { return [] } }
        // the interval is exactly one second: the first and second half fall on the same point
        let e = Array(env[i].suffix(secs * Self.per)), h = secs / 2 * Self.per, u = Self.fold(e[0..<h]), v = Self.fold(e[(e.count - h)...])
        guard far(u.firstIndex(of: u.max()!)!, k) <= 1 + a + b, far(v.firstIndex(of: v.max()!)!, k) <= 1 + a + b, Self.shift(u, v) <= 1 else { return [] }
        // how many times the pulse is really there, second by second
        let e2 = Array(env[i].suffix(secs * Self.per)), seen = (0..<secs).filter { q in let r = e2[(q * Self.per)..<((q + 1) * Self.per)], fl = Array(r).median; return (-1...1).contains { d in let z = q * Self.per + k + d; return e2.indices.contains(z) && e2[z] > 3 * fl } }.count
        // real ones are there at least three times out of four, and if some are missing it is because fading touches a very strong signal; random tones do not exceed 70%
        guard Double(seen) >= (p > 100 ? 0.65 : 0.78) * Double(secs) else { return [] }
        let f = bands[i], short = ms <= 10
        let who = short ? (abs(f - 1000) <= 100 ? ", come WWV e BPM" : f == 1200 ? ", come WWVH" : "") : ms > 280 ? ", come CHU" : ", come RWM"
        var o = Hit(mode: "Segnale orario", lo: f - 60, hi: f + 60, certainty: p > 8 ? .verified : .probable, score: 1.5, detail: "un impulso al secondo" + who)
        o.snr = 10 * log10(Double(p)) - 14; return [o]                             // pulse bandwidth about 100 Hz
    }
    /// For each instant of the second, the median over all the seconds, each referred to its own background.
    private static func fold(_ e: ArraySlice<Float>) -> [Float] {
        let n = e.count / per, s = e.startIndex
        let floor = (0..<n).map { i in max(Array(e[(s + i * per)..<(s + (i + 1) * per)]).median, 1e-20) }
        return (0..<per).map { k in (0..<n).map { e[s + $0 * per + k] / floor[$0] }.median }
    }
    /// Shift, in steps, that best overlaps the two halves.
    private static func shift(_ a: [Float], _ b: [Float]) -> Int {
        func c(_ d: Int) -> Float { a.indices.reduce(Float(0)) { $0 + min(a[$1], 50) * min(b[($1 + d + per) % per], 50) } }
        return abs((-8...8).max { c($0) < c($1) }!)
    }
}
