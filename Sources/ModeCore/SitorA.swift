import Foundation

/// SITOR-A (AMTOR ARQ, ITU-R M.476): blocks of 3 characters in 210 ms every 450 ms, 100 baud, 170 Hz shift, 4-of-7 code.
/// A listener does not know what the other side has acknowledged: a block identical to the previous one is a repetition.
final class SitorAReader {
    static let mode = "SITOR-A"
    private static let cycle = 360, depth = 16, gap = 7                // 1.25 ms steps; rounds examined; tones at 175 Hz
    private static let letters = 0x5A, figures = 0x36, rest = [0x33, 0x0F], again = 0x66
    // for each pair of tones, sense and phase: the latest rounds (0 = invalid block)
    private var rows = [[UInt32]](repeating: [UInt32](repeating: 0, count: 2 * cycle * depth), count: ToneBank.count - gap)
    private var sum = [[UInt8]](repeating: [UInt8](repeating: 0, count: 2 * cycle), count: ToneBank.count - gap)
    private var from = 80, ids = 7_700_000, talks: [Talk] = []
    private final class Talk {
        let id: Int, start: Double; var tone: Int, up: Bool, phase: Int, next: Int, seen: Double, misses = 0
        var text = "", figs = false, prev: UInt32 = 0, hole = false, call = "", half = "", fresh = false, good = 0, all = 0, power: Float = 0
        init(id: Int, start: Double, tone: Int, up: Bool, phase: Int, next: Int, seen: Double) { self.id = id; self.start = start; self.tone = tone; self.up = up; self.phase = phase; self.next = next; self.seen = seen }
    }

    func push(_ b: ToneBank, now: Double) -> (hits: [Hit], reads: [Reading]) {
        let first = max(from, b.base), end = b.end - 168; guard end > first else { return ([], []) }
        from = end; let lock = NSLock(); var tops: [(power: Float, tone: Int, up: Bool, step: Int)] = []
        let C = Self.cycle, D = Self.depth
        DispatchQueue.concurrentPerform(iterations: rows.count) { t in
            let lo = b.slow[t], hi = b.slow[t + Self.gap]; var row = self.rows[t], tot = self.sum[t], best = (n: 0, up: false, step: 0)
            for s in first..<end {
                let o = s - b.base, w = Self.block(lo, hi, o), slot = s / C % D
                for up in 0..<2 {
                    let v = up == 1 ? w : ~w & 0x1FFFFF, ok = Self.valid(v), i = (up * C + s % C), k = i * D + slot
                    if row[k] != 0 { tot[i] -= 1 }; row[k] = ok ? v : 0; if ok { tot[i] += 1 }
                    if Int(tot[i]) > best.n { best = (Int(tot[i]), up == 1, s) }
                }
            }
            var kinds = 0, share: Float = 0, power: Float = 0
            if best.n >= 10 {
                let i = ((best.up ? 1 : 0) * C + best.step % C) * D; kinds = Set(row[i..<i + D].filter { $0 != 0 }).count
                let o = best.step - b.base; for j in 0..<21 { let p = o + 8 * j; share += abs(hi[p] - lo[p]) / max(hi[p] + lo[p], 1e-12) / 21; power += max(hi[p], lo[p]) }
                // between blocks there are 240 ms, in which at most a 70 ms reply goes by: SITOR-B transmits all the time
                var on: Float = 0, off: Float = 0, n: Float = 0
                for c in 0..<5 { let q = o - c * C; guard q >= 0, q + 168 + 184 < lo.count else { continue }; n += 1; for j in 0..<21 { on += max(hi[q + 8 * j], lo[q + 8 * j]); off += max(hi[q + 176 + 8 * j], lo[q + 176 + 8 * j]) } }
                if n < 2 || off > 0.7 * on { kinds = 0 }
            }
            lock.lock(); self.rows[t] = row; self.sum[t] = tot; if kinds >= 3, share > 0.35 { tops.append((power, t, best.up, best.step)) }; lock.unlock()
        }
        // regular pulses always give the same block: that is why at least three different ones are needed
        for q in tops.sorted(by: { $0.power > $1.power }) {
            if talks.contains(where: { abs($0.tone - q.tone) <= 12 && now - $0.seen < 3 }) { continue }
            // the side lines of a strong signal repeat the same blocks at the same instants
            if talks.contains(where: { let d = abs($0.next - q.step) % C; return now - $0.seen < 6 && q.power < 0.2 * $0.power && min(d, C - d) < 40 }) { continue }
            let old = talks.first { abs($0.tone - q.tone) <= 3 }        // the other station has taken over
            let t = old ?? { ids += 1; let t = Talk(id: ids, start: now - Double(b.end - q.step + (D - 1) * C) * 0.00125, tone: q.tone, up: q.up, phase: 0, next: 0, seen: now); talks.append(t); return t }()
            if old != nil, !t.text.isEmpty, !t.text.hasSuffix("\n") { t.text += "\n" }
            t.tone = q.tone; t.up = q.up; t.prev = 0; t.figs = false; t.hole = false; t.misses = 0; t.seen = now; t.next = q.step + C; t.power = q.power
            // the blocks already gone by are in the recognition memory
            let i = ((q.up ? 1 : 0) * C + q.step % C) * D, slot = q.step / C
            for k in (0..<D).reversed() where slot - k >= 0 { add(t, rows[q.tone][i + (slot - k) % D]) }
        }
        var hits: [Hit] = [], reads: [Reading] = []
        for t in talks {
            while t.next < end, now - t.seen < 8 {
                // clocks slide: one step before and one after are tried too
                var v: UInt32 = 0
                for d in [0, -1, 1, -2, 2] where t.next + d >= b.base && t.next + d + 168 < b.end {
                    let w = Self.block(b.slow[t.tone], b.slow[t.tone + Self.gap], t.next + d - b.base), x = t.up ? w : ~w & 0x1FFFFF
                    if Self.valid(x) { v = x; if t.all > 3 { t.next += d.signum() }; break }
                }
                add(t, v); t.misses = v == 0 ? t.misses + 1 : 0; if t.misses < 4, v != 0 { t.seen = now }
                t.next += C
            }
            let f = ToneBank.hz(t.tone) + 87.5
            if now - t.seen < 3 {
                hits.append(Hit(mode: Self.mode, lo: f - 135, hi: f + 135, certainty: .verified, score: 2, detail: "blocchi da 3 caratteri ogni 450 ms" + (t.call.isEmpty ? "" : ", chiamata selettiva \(t.call)")))
            }
            guard t.fresh, !t.text.isEmpty || !t.call.isEmpty else { continue }; t.fresh = false
            var r = Reading(id: t.id, mode: Self.mode, start: t.start, freq: f, snr: nil, text: t.text.isEmpty ? t.call : t.text, from: nil, to: nil, grid: nil)
            r.detail = t.call.isEmpty ? "codice 4 su 7 valido" : "chiamata selettiva \(t.call)"; r.checked = t.good * 10 >= t.all * 8; r.done = false; reads.append(r)
        }
        talks.removeAll { now - $0.seen > 60 }
        return (hits, reads)
    }
    private static func block(_ lo: [Float], _ hi: [Float], _ o: Int) -> UInt32 { var w: UInt32 = 0; for j in 0..<21 where hi[o + 8 * j] > lo[o + 8 * j] { w |= 1 << UInt32(j) }; return w }
    private static func valid(_ v: UInt32) -> Bool { (v & 127).nonzeroBitCount == 4 && (v >> 7 & 127).nonzeroBitCount == 4 && (v >> 14).nonzeroBitCount == 4 }

    private func add(_ t: Talk, _ v: UInt32) {
        t.all += 1; guard v != 0 else { t.hole = true; return }
        t.good += 1; guard v != t.prev else { return }
        let c = (0..<3).map { Int(v >> UInt32(7 * $0) & 127) }; t.prev = v
        // call: letter RQ letter, then letter letter RQ
        if c[1] == Self.again, let a = Fsk.ccir[c[0]], let b = Fsk.ccir[c[2]] { t.half = String([a, b]); t.hole = false; return }
        if c[2] == Self.again, t.half.count == 2, let a = Fsk.ccir[c[0]], let b = Fsk.ccir[c[1]] { t.call = t.half + String([a, b]); t.fresh = true; t.hole = false; return }
        if c.contains(Self.again) { return }
        if t.hole, !t.text.isEmpty { t.text += "·" }; t.hole = false
        for k in c {
            if k == Self.letters { t.figs = false } else if k == Self.figures { t.figs = true }
            else if !Self.rest.contains(k), let ch = (t.figs ? Fsk.ccirF : Fsk.ccir)[k], ch != "\r" { t.text.append(ch); t.fresh = true }
        }
        if t.text.count > 6000 { t.text.removeFirst(2000) }
    }
}
