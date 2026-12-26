import Foundation

/// Drawn Feld Hell text: each column lasts 2/35 s. Lines are printed twice, as on real terminals:
/// if the clocks are not aligned one of the two copies is still whole.
public struct HellImage: Equatable, Sendable {
    public var width: Int, height: Int
    public var pixels: [UInt8]          // by rows, 0 = black
    static let rows = 28, column = 2 / 35.0, rate = 500.0

    /// x: 8 kHz audio ending at time end (s); columns are anchored to absolute time, so the image does not jump.
    static func draw(_ x: [Float], end: Double, f: Double) -> HellImage? {
        let L = 40, begin = end - Double(x.count) / FS
        let e = baseband(x, f, hann(L), step: Int(FS / rate)).map { $0.mag }
        let c0 = Int((begin / column).rounded(.up)), c1 = Int(((begin + Double(e.count) / rate) / column).rounded(.down))
        guard c1 - c0 > 20 else { return nil }
        // levels: background over the whole stretch, local peak to follow the fading
        let s = e.sorted(), floor = s[s.count * 3 / 10], top = s[s.count * 98 / 100], hop = 125
        guard top > floor * 1.5 else { return nil }
        let peaks = stride(from: 0, to: e.count, by: hop).map { k -> Float in
            let w = e[max(0, k - 500)..<min(e.count, k + 500 + hop)].sorted()
            return max(w[w.count * 95 / 100], floor + 0.35 * (top - floor))
        }
        var cols: [[Float]] = (c0..<c1).map { c in
            (0..<rows).map { y in
                let p = ((Double(c) + (Double(y) + 0.5) / Double(rows)) * column - begin) * rate - Double(L) / 2 / (FS / rate)
                let i = min(e.count - 1, max(0, Int(p.rounded())))
                return min(1, max(0, (e[i] - floor) / (peaks[i / hop] - floor)))
            }
        }
        // trim the blank before and after
        let ink = cols.map { $0.filter { $0 > 0.6 }.count >= 3 }
        guard let a = ink.firstIndex(of: true), let b = ink.lastIndex(of: true), b - a > 10 else { return nil }
        cols = Array(cols[max(0, a - 3)...min(cols.count - 1, b + 3)])
        var o = HellImage(width: cols.count, height: 2 * rows, pixels: [UInt8](repeating: 255, count: cols.count * 2 * rows))
        for (c, v) in cols.enumerated() { for y in 0..<rows {      // transmitted from bottom to top
            let g = UInt8(255 - 255 * v[y])
            o.pixels[(rows - 1 - y) * o.width + c] = g; if c + 1 < o.width { o.pixels[(2 * rows - 1 - y) * o.width + c + 1] = g }     // below, the first copy continues the previous column
        } }
        return o
    }
}
