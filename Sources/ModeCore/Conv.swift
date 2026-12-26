import Foundation

/// Convolutional code of WSPR and JT9 (memory 32, rate one half). Read by keeping the best paths in the race.
enum Conv {
    static let a: UInt32 = 0xF2D05351, b: UInt32 = 0xE4613C47
    /// Positions after bit-reversed shuffling, for `n` bits out of 256.
    static func order(_ n: Int) -> [Int] {
        (0..<256).map { i in (0..<8).reduce(0) { $0 | (i >> $1 & 1) << (7 - $1) } }.filter { $0 < n }
    }
    static func encode(_ m: [UInt8]) -> [UInt8] {
        var r: UInt32 = 0, o: [UInt8] = []
        for x in m + [UInt8](repeating: 0, count: 31) {
            r = r << 1 | UInt32(x)
            o.append(UInt8((r & a).nonzeroBitCount & 1)); o.append(UInt8((r & b).nonzeroBitCount & 1))
        }
        return o
    }
    private struct Path { var r: UInt32 = 0, hi: UInt64 = 0, lo: UInt64 = 0, s: Float = 0 }

    /// `soft` > 0 means 1. Returns the bits and how well the code explains the symbols (1 = everything).
    static func decode(_ soft: [Float], bits n: Int, keep: Int = 3000) -> (bits: [UInt8], fit: Float)? {
        guard soft.count == 2 * (n + 31) else { return nil }
        var live = [Path()], next: [Path] = []
        next.reserveCapacity(2 * keep)
        for k in 0..<(n + 31) {
            let u = soft[2 * k], v = soft[2 * k + 1]
            next.removeAll(keepingCapacity: true)
            for p in live {
                for x in 0..<(k < n ? UInt32(2) : 1) {
                    var q = p; q.r = p.r << 1 | x
                    if k < n { q.hi = p.hi << 1 | p.lo >> 63; q.lo = p.lo << 1 | UInt64(x) }
                    q.s += (q.r & a).nonzeroBitCount & 1 == 1 ? u : -u
                    q.s += (q.r & b).nonzeroBitCount & 1 == 1 ? v : -v
                    next.append(q)
                }
            }
            // with few trials, discarding happens only when needed; in the tail the race narrows by itself
            let cap = k < n ? keep : max(1, keep >> min(12, (k - n) / 2))
            if next.count > cap {
                let cut = next.map(\.s).pct(1 - Double(cap) / Double(next.count))
                next.removeAll { $0.s < cut }
            }
            swap(&live, &next)
        }
        guard let w = live.max(by: { $0.s < $1.s }) else { return nil }
        let tot = soft.reduce(Float(0)) { $0 + abs($1) }
        return ((0..<n).map { i in let j = n - 1 - i; return UInt8((j < 64 ? w.lo >> UInt64(j) : w.hi >> UInt64(j - 64)) & 1) }, w.s / max(tot, 1e-20))
    }
}
