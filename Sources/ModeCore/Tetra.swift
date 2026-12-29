import Foundation

/// TETRA: only what every base station broadcasts about its own network (country, network, area, main carrier).
/// The traffic of the emergency services and of the companies that use it is neither read nor played.
final class Tetra {
    let out = DigitalVoice.Out(); private let a: Fir, b: Fir, finder: SyncFinder; private var pre = ([Float](repeating: 0, count: 8), [Float](repeating: 0, count: 8)), cell: DigitalCall?, last = 0
    /// Training sequence of the synchronisation burst.
    static let word: [UInt8] = [1, 1, 0, 0, 0, 0, 0, 1, 1, 0, 0, 1, 1, 1, 0, 0, 1, 1, 1, 0, 1, 0, 0, 1, 1, 1, 0, 0, 0, 0, 0, 1, 1, 0, 0, 1, 1, 1]
    init() {
        let t = Fir.rrc(0.35, sps: 8).map { $0 * 3 }; a = Fir(t); b = Fir(t)
        finder = SyncFinder(sps: 8, words: [.init(name: "TETRA", levels: Bits.levels(Self.word), limit: 0.85, before: 62, after: 19 + 15 + 108 + 2)])
    }
    /// Raw signal at 48 kHz: three samples for one, so a symbol lasts exactly eight; then the turn of the phase from one symbol to the next.
    func push(_ i: [Float], _ q: [Float]) {
        var x = [Float](repeating: 0, count: 3 * i.count), y = x; for k in i.indices { x[3 * k] = i[k]; y[3 * k] = q[k] }
        x = pre.0 + a.push(x); y = pre.1 + b.push(y); pre = (Array(x.suffix(8)), Array(y.suffix(8)))
        var w = [Float](repeating: 0, count: x.count - 8)
        for k in w.indices { let u = x[k + 8], v = y[k + 8], p = x[k], r = y[k]; w[k] = atan2(v * p - u * r, u * p + v * r) * 4000 / .pi }
        finder.push(w) { h in guard h.gain > 0 else { return }; self.burst(h) }
    }
    static func veil(_ start: UInt32, _ n: Int) -> [UInt8] {
        var r = start; return (0..<n).map { _ in let b = [0, 6, 9, 10, 16, 20, 21, 22, 24, 25, 27, 28, 30, 31].reduce(UInt32(0)) { $0 ^ r >> UInt32($1) } & 1; r = r >> 1 | b << 31; return UInt8(b) }
    }
    /// A block of the air → its bits, if the check is right.
    private func block(_ h: SyncFinder.Hit, _ from: Int, symbols n: Int, step: Int, key: UInt32) -> [UInt8]? {
        let v = Self.veil(key, 2 * n), s = (0..<n).flatMap { k -> [Float] in let z = Bits.soft(finder.level(h, from + k)); return [z.0, z.1] }.enumerated().map { v[$0.offset] == 1 ? -$0.element : $0.element }
        let k = 2 * n, d = (1...k).map { s[step * $0 % k] }; var full: [Float] = []
        for i in stride(from: 0, to: k, by: 3) { full += [d[i], d[i + 1], d[i + 2], 0] }      // of four bits the last is not sent
        let t = Bits.viterbi(full, polys: (0b10011, 0b11101), k: 5), m = t.count - 20
        let c = t[..<(m + 16)].reduce(UInt16(0xFFFF)) { r, x in (r >> 15) ^ UInt16(x) == 1 ? r << 1 ^ 0x1021 : r << 1 }
        return c == 0x1D0F ? Array(t[..<m]) : nil
    }
    private func burst(_ h: SyncFinder.Hit) {
        guard let s = block(h, -60, symbols: 60, step: 11, key: 3) else { return }
        func u(_ b: [UInt8], _ a: Int, _ n: Int) -> Int { Bits.int(b[a..<(a + n)]) }
        let colour = u(s, 4, 6), mcc = u(s, 31, 10), mnc = u(s, 41, 14); guard mcc > 0 else { return }
        out.beat?("TETRA")
        var c = DigitalCall(mode: "TETRA", key: "tetra", text: "MCC \(mcc) · MNC \(mnc) · CC \(colour)", detail: "dati della rete")
        let key = UInt32(mcc << 20 | mnc << 6 | colour) << 2 | 3
        if let p = block(h, 34, symbols: 108, step: 101, key: key), u(p, 0, 4) == 0b1000 {
            let hz = u(p, 16, 4) * 100_000_000 + u(p, 4, 12) * 25000 + [0, 6250, -6250, 12500][u(p, 20, 2)], area = u(p, 82, 14), secret = p[82 + 14 + 16 + 10] == 1
            c.text += String(format: " · LA %d · %.4f MHz", area, Double(hz) / 1e6); c.detail += secret ? " · rete cifrata" : " · senza cifratura"
        } else if let o = cell, o.text.hasPrefix(c.text) { return }
        if c != cell { cell = c; out.emit?(c) }
    }
}
