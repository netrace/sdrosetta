import Foundation
@testable import ModeCore

/// Trasmettitore di prova per MFSK, DominoEX e THOR. I toni sono stati confrontati con quelli che escono dalle classi di fldigi:
/// `modebench --toni MODO "TESTO"` li stampa.
struct ChatTx {
    let bps: Int, depth: Int, ifk: Bool
    private var shift = 0, bits: [Int] = [], sent: [[Int]] = [], prev = 0
    private(set) var tones: [Int] = []

    init(_ bps: Int, _ depth: Int, ifk: Bool) { self.bps = bps; self.depth = depth; self.ifk = ifk }
    mutating func symbol(_ v: Int) {
        if ifk { prev = (prev + 2 + v) % 18; tones.append(prev) }
        else { var t = v, k = v >> 1; while k > 0 { t ^= k; k >>= 1 }; tones.append(t) }
    }
    /// Un bit nel codice K=7, poi nell'intercalatore: il bit i di ogni gruppo esce i·depth simboli dopo.
    mutating func bit(_ b: Int) {
        shift = (shift << 1 | b) & 127
        for p in [0x6d, 0x4f] { bits.append((shift & p).nonzeroBitCount & 1) }
        while bits.count >= bps {
            sent.append(Array(bits.prefix(bps))); bits.removeFirst(bps); let u = sent.count - 1
            symbol((0..<bps).reduce(0) { a, i in a << 1 | (u >= i * depth ? sent[u - i * depth][i] : 0) })
        }
    }
    mutating func code(_ c: Int) { for b in String(c, radix: 2) { bit(b == "1" ? 1 : 0) } }
    mutating func skip(_ n: Int) { bits = [Int](repeating: 0, count: n) }

    static func mfsk(_ m: String, _ t: String, head: Bool = true, picture: Bool = false) -> [Int] {
        let p = ToneReader.plan(m)!, pre = m == "MFSK64" ? 180 : m == "MFSK128" ? 214 : 107
        var x = ChatTx(p.tones.trailingZeroBitCount, p.depth, ifk: false); x.skip(2 * pre % x.bps)
        if head { for _ in 0..<pre / 3 { x.bit(0) }; for c in [13, 2, 13] { x.code(Varicode.mfsk[c]) } }
        for c in t.unicodeScalars { x.code(Varicode.mfsk[Int(c.value)]) }
        do { if !picture { for c in [13, 4, 13] { x.code(Varicode.mfsk[c]) } }; x.bit(1); for _ in 0..<pre { x.bit(0) } }
        return x.tones
    }
    static func thor(_ t: String, second: String = "") -> [Int] {
        var x = ChatTx(4, 10, ifk: true); for _ in 0..<16 { x.symbol(0) }
        for c in [0, 13, 2, 13] { x.code(Varicode.mfsk[c]) }
        for c in t.unicodeScalars { x.code(Varicode.mfsk[Int(c.value)]) }
        for c in second.unicodeScalars { x.code(Varicode.thor[Int(c.value) - 32]) }
        for c in [13, 4, 13, 0, 0, 0, 0] { x.code(Varicode.mfsk[c]) }
        return x.tones
    }
    static func domino(_ t: String, second: String = "") -> [Int] {
        var x = ChatTx(4, 0, ifk: true)
        func put(_ c: Int, _ x: inout ChatTx) { let v = Varicode.domino[c]; x.symbol(v >> 8); if v >> 4 & 8 != 0 { x.symbol(v >> 4 & 15); if v & 8 != 0 { x.symbol(v & 15) } } }
        for c in [256, 13, 2, 13] { put(c, &x) }
        for c in t.unicodeScalars { put(Int(c.value), &x) }
        for c in second.unicodeScalars { put(256 + Int(c.value), &x) }
        for c in [13, 4, 13, 256, 256, 256, 256] { put(c, &x) }
        return x.tones
    }
    static func make(_ m: String, _ t: String, second: String = "") -> [Int] { m.hasPrefix("MFSK") ? mfsk(m, t) : m.hasPrefix("THOR") ? thor(t, second: second) : domino(t, second: second) }
    /// Velocità e passo.
    static func rate(_ m: String) -> (baud: Double, spacing: Double, tones: Int) {
        if let p = ToneReader.plan(m) { return (p.baud, p.spacing, p.tones) }
        let s = Mfsk.speeds.first { m.hasSuffix(" " + $0.2) }!; return (s.0, s.1, 18)
    }
    static func wave(_ m: String, _ s: [Int], center f: Double, reversed: Bool = false) -> [Float] {
        let r = rate(m); return modebench.tones(reversed ? s.map { r.tones - 1 - $0 } : s, 1 / r.baud, r.spacing, f - Double(r.tones - 1) * r.spacing / 2)
    }
}
