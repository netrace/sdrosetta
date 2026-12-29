import Foundation

/// Reed-Solomon over bytes, field 0x187: `n` roots from `first`, `skip` apart.
struct ReedSolomon {
    let n: Int, first: Int, skip: Int
    static let vdl2 = ReedSolomon(n: 6, first: 120, skip: 1), ccsds = ReedSolomon(n: 32, first: 112, skip: 11)
    static let exp: [UInt8] = { var v = 1; return (0..<510).map { _ in defer { v <<= 1; if v > 255 { v ^= 0x187 } }; return UInt8(v) } }()
    static let log: [Int] = { var l = [Int](repeating: 0, count: 256); for i in 0..<255 { l[Int(exp[i])] = i }; return l }()
    static func mul(_ a: UInt8, _ b: UInt8) -> UInt8 { a == 0 || b == 0 ? 0 : exp[log[Int(a)] + log[Int(b)]] }
    static func inv(_ a: UInt8) -> UInt8 { exp[255 - log[Int(a)]] }
    func syndromes(_ w: [UInt8]) -> [UInt8] { (0..<n).map { j in let r = Self.exp[(first + j) * skip % 255]; return w.reduce(UInt8(0)) { Self.mul($0, r) ^ $1 } } }
    /// Corrects in place; `missing`: how many of the last bytes were never transmitted. Returns the bytes corrected, nil if it cannot be done.
    func repair(_ w: inout [UInt8], missing: Int) -> Int? {
        typealias R = ReedSolomon; let s = syndromes(w); if s.allSatisfy({ $0 == 0 }) { return 0 }
        // place `i` of the word is the power 254 − i
        var lost: [UInt8] = [1]; for i in 0..<missing { let x = R.exp[i * skip % 255]; var n = lost + [0]; for (k, c) in lost.enumerated() { n[k + 1] ^= R.mul(c, x) }; lost = n }
        // Berlekamp-Massey, starting from the places already known
        var c = lost, b = lost, l = missing
        for r in missing..<n {
            var d: UInt8 = 0; for (k, v) in c.enumerated() where k <= r { d ^= R.mul(v, s[r - k]) }
            b.insert(0, at: 0)
            if d != 0 {
                var t = c + [UInt8](repeating: 0, count: max(0, b.count - c.count)); for (k, v) in b.enumerated() { t[k] ^= R.mul(d, v) }
                if 2 * l <= r + missing { l = r + 1 - l + missing; b = c.map { R.mul($0, R.inv(d)) } }
                c = t
            }
        }
        while c.last == 0 { c.removeLast() }
        let m = c.count - 1; guard m > 0, m <= n, 2 * (m - missing) <= n - missing else { return nil }
        var o = [UInt8](repeating: 0, count: n); for i in 0..<n { for (k, v) in c.enumerated() where k <= i { o[i] ^= R.mul(v, s[i - k]) } }
        var found = 0, good = 0
        for i in 0..<255 {
            let x = i * skip % 255, z = (255 - x) % 255       // the inverse of the place
            var v: UInt8 = 0; for (k, u) in c.enumerated() { v ^= R.mul(u, R.exp[z * k % 255]) }; guard v == 0 else { continue }
            found += 1; var top: UInt8 = 0, low: UInt8 = 0
            for (k, u) in o.enumerated() { top ^= R.mul(u, R.exp[z * k % 255]) }
            for (k, u) in c.enumerated() where k % 2 == 1 { low ^= R.mul(u, R.exp[z * (k - 1) % 255]) }
            guard low != 0 else { return nil }
            let e = R.mul(R.mul(top, R.inv(low)), R.exp[(x * (1 - first) % 255 + 255) % 255]); if i >= missing, e != 0 { good += 1 }; w[254 - x] ^= e
        }
        return found == m && syndromes(w).allSatisfy { $0 == 0 } ? good : nil
    }
}
