import Foundation
import Accelerate

/// Slotted modes (WSJT family and JS8): the sync sequence is searched, which is known and different for each mode.
struct SyncMode {
    var name: String, sym: Double, spacing: Double, tones: Int, nsym: Int
    var sync: [(Int, [Int])]           // (symbol index, allowed tones)
    var rival: [(Int, [Int])] = []     // sync of a twin mode: 3 tones out of 7 coincide, shifted by one tone
    var contrast = false               // the sync tone does NOT appear in the other symbols
    var threshold: Float, lo = 200.0, hi = 3300.0
    var width: Double { Double(tones) * spacing }

    static func costas(_ a: [[Int]], _ at: [Int]) -> [(Int, [Int])] {
        zip(a, at).flatMap { c, p in c.enumerated().map { (p + $0.offset, [$0.element]) } }
    }
    static let wspr: [Int] = [1,1,0,0,0,0,0,0,1,0,0,0,1,1,1,0,0,0,1,0,0,1,0,1,1,1,1,0,0,0,0,0,0,0,1,0,0,1,0,1,0,0,0,0,0,0,1,0,1,1,0,0,1,1,0,1,0,0,0,1,1,0,1,0,0,0,0,1,1,0,1,0,1,0,1,0,1,0,0,1,0,0,1,0,1,1,0,0,0,1,1,0,1,0,1,0,0,0,1,0,0,0,0,0,1,0,0,1,0,0,1,1,1,0,1,1,0,0,1,1,0,1,0,0,0,1,1,1,0,0,0,0,0,1,0,1,0,0,1,1,0,0,0,0,0,0,0,1,1,0,1,0,1,1,0,0,0,1,1,0,0,0]
    static let jt65: [Int] = [1,0,0,1,1,0,0,0,1,1,1,1,1,1,0,1,0,1,0,0,0,1,0,1,1,0,0,1,0,0,0,1,1,1,0,0,1,1,1,1,0,1,1,0,1,1,1,1,0,0,0,1,1,0,1,0,1,0,1,1,0,0,1,1,0,1,0,1,0,1,0,0,1,0,0,0,0,0,0,1,1,0,0,0,0,0,0,0,1,1,0,1,0,0,1,0,1,1,0,1,0,1,0,1,0,0,1,1,0,0,1,0,0,1,0,0,0,0,1,1,1,1,1,1,1,1]
    static let jt9 = [1,2,5,10,16,23,33,35,51,52,55,60,66,73,83,85]
    static let ft8c = [3,1,4,0,6,5,2], js8o = [4,2,5,6,1,3,0]
    static let js8m = [[0,6,2,3,5,4,1],[1,5,0,2,3,6,4],[2,5,0,6,4,1,3]]
    static let ft4c = [[0,1,3,2],[1,0,2,3],[2,3,1,0],[3,2,0,1]]

    static let all: [SyncMode] = {
        func js(_ n: String, _ t: Double, _ c: [[Int]]) -> SyncMode {
            SyncMode(name: n, sym: t, spacing: 1 / t, tones: 8, nsym: 79, sync: costas(c, [0, 36, 72]), threshold: 0.40)
        }
        var ft8 = js("FT8", 0.16, [ft8c, ft8c, ft8c]), js8 = js("JS8 normale", 0.16, [js8o, js8o, js8o])
        ft8.rival = js8.sync; js8.rival = ft8.sync
        var turbo = js("JS8 turbo", 0.05, js8m); turbo.threshold = 0.45      // FT4 has almost the same tones and symbols
        return [
            ft8, js8,
            js("JS8 veloce", 0.10, js8m), turbo, js("JS8 lento", 0.32, js8m),
            SyncMode(name: "FT4", sym: 0.048, spacing: 1 / 0.048, tones: 4, nsym: 105, sync: costas(ft4c, [1, 34, 67, 100]), threshold: 0.62),
            SyncMode(name: "WSPR", sym: 8192 / 12000.0, spacing: 12000 / 8192.0, tones: 4, nsym: 162,
                     sync: wspr.enumerated().map { ($0.offset, [$0.element, $0.element + 2]) }, threshold: 0.70),
            SyncMode(name: "JT65", sym: 4096 / 11025.0, spacing: 11025 / 4096.0, tones: 9, nsym: 126,
                     sync: jt65.enumerated().filter { $0.element == 1 }.map { ($0.offset, [4]) }, contrast: true, threshold: 0.27),
            SyncMode(name: "JT9", sym: 6912 / 12000.0, spacing: 12000 / 6912.0, tones: 9, nsym: 85,
                     sync: jt9.map { ($0 - 1, [0]) }, contrast: true, threshold: 0.42),
        ]
    }()
}

/// Incremental correlator for one mode: keeps only the spectrum rows it needs.
final class SyncSearch {
    let m: SyncMode
    private let len: Int, step: Double, spec: Spec, cols: Int
    private var rows: [[Float]] = [], sums: [[Float]] = []     // power and sum over the tones, step = half a tone
    private var pending: [Float] = [], base = 0, nextRow = 0, firstRow = 0
    private static let div = 4
    struct Found { var f: Double; var score: Float; var end: Double }
    private var recent: [Found] = []
    /// Places, even weak ones, to try to read: whoever uses them sets the threshold in `weakLimit`.
    var weakLimit: Float = 9
    private(set) var weak: [Found] = []

    init(_ m: SyncMode) {
        self.m = m; len = Int((m.sym * FS).rounded()); step = m.sym * FS / Double(Self.div)
        spec = Spec.fitting(len, pad: 4)
        cols = Int((m.hi - m.lo) / (m.spacing / 2))
    }
    var need: Int { (m.nsym - 1) * Self.div + 1 }

    func push(_ x: [Float]) -> [Found] {
        pending += x
        var out: [Found] = []
        let full = cols + 2 * m.tones
        while true {
            let at = Int(Double(nextRow) * step) - base
            guard at + len <= pending.count else { break }
            let p = pending.withUnsafeBufferPointer { spec.power($0.baseAddress! + at, len) }
            var r = [Float](repeating: 0, count: full)
            for c in 0..<full { let b = Int(((m.lo + Double(c) * m.spacing / 2) / spec.hz).rounded()); r[c] = b < p.count ? p[b] : 0 }
            var s = [Float](repeating: 0, count: cols)
            for t in 0..<m.tones { for c in 0..<cols { s[c] += r[c + 2 * t] } }
            for c in 0..<cols { s[c] = 1 / max(s[c], 1e-20) }
            rows.append(r); sums.append(s); nextRow += 1
            if rows.count >= need { out += score(rows.count - need) }
            if rows.count > need + 8 { rows.removeFirst(); sums.removeFirst(); firstRow += 1 }
        }
        let drop = Int(Double(nextRow) * step) - base
        if drop > 0 { pending.removeFirst(min(drop, pending.count)); base += drop }
        // local maxima in time and frequency
        let now = Double(nextRow) * step / FS
        weak = []
        if weakLimit < m.threshold {
            for h in out.sorted(by: { $0.score > $1.score }) where !weak.contains(where: { abs($0.f - h.f) < 1.1 * m.spacing && abs($0.end - h.end) < 1.1 * m.sym }) { weak.append(h); if weak.count >= 60 { break } }
            out.removeAll { $0.score <= m.threshold }
        }
        var fresh: [Found] = []
        for h in out.sorted(by: { $0.score > $1.score }) {
            let near = { (o: Found) in abs(o.f - h.f) < self.m.width * 0.8 && abs(o.end - h.end) < Double(self.m.nsym) * self.m.sym * 0.6 }
            if recent.contains(where: near) { continue }
            recent.append(h); fresh.append(h)
        }
        recent.removeAll { now - $0.end > 200 }
        return fresh
    }

    /// True if at the same point the twin mode explains the signal better.
    private func beaten(_ v: Float, _ r0: Int, _ c: Int) -> Bool {
        for dr in -2...2 where r0 + dr >= 0 && r0 + dr + need <= rows.count {
            for d in -4...4 where c + d >= 0 && c + d < cols {
                var a: Float = 0
                for (sym, t) in m.rival { let k = r0 + dr + sym * Self.div; a += rows[k][c + d + 2 * t[0]] * sums[k][c + d] }
                if a / Float(m.rival.count) > v { return true }
            }
        }
        return false
    }

    private func score(_ r0: Int) -> [Found] {
        var acc = [Float](repeating: 0, count: cols), non = acc
        let ns = Float(m.sync.count)
        for (sym, tones) in m.sync {
            let r = rows[r0 + sym * Self.div], s = sums[r0 + sym * Self.div]
            for t in tones { r.withUnsafeBufferPointer { vDSP_vma($0.baseAddress! + 2 * t, 1, s, 1, acc, 1, &acc, 1, vDSP_Length(cols)) } }
        }
        if m.contrast {
            let set = Set(m.sync.map { $0.0 }), t = m.sync[0].1[0]
            for sym in 0..<m.nsym where !set.contains(sym) {
                let r = rows[r0 + sym * Self.div], s = sums[r0 + sym * Self.div]
                r.withUnsafeBufferPointer { vDSP_vma($0.baseAddress! + 2 * t, 1, s, 1, non, 1, &non, 1, vDSP_Length(cols)) }
            }
        }
        let nn = Float(max(1, m.nsym - m.sync.count))
        let end = (Double(firstRow + r0) * step) / FS + Double(m.nsym) * m.sym
        var out: [Found] = []
        for c in 0..<cols {
            let v = acc[c] / ns - (m.contrast ? non[c] / nn : 0)
            if v > m.threshold, !m.rival.isEmpty, beaten(v, r0, c) { continue }
            if v > min(m.threshold, weakLimit) { out.append(Found(f: m.lo + Double(c) * m.spacing / 2, score: v, end: end)) }
        }
        return out
    }
}
