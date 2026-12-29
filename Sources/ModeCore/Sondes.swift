import Foundation

/// The weather balloons other than the RS41: Meteomodem M10 and M20, Graw DFM and InterMet iMet-1 and iMet-4.
/// Formats studied on the rs1729 and radiosonde_auto_rx projects, tried on real recordings of M20 and DFM; M10 and iMet only on generated signals.
/// The older iMet-1-AB (2400 baud) is another format and is not read.
final class Sondes {
    let out = DigitalVoice.Out()
    private let m = Meteomodem(), d = Graw(), i = Imet()
    init() { for o in [m.out, d.out, i.out] { o.emit = { [weak self] in self?.out.emit?($0) }; o.beat = { [weak self] in self?.out.beat?($0) } } }
    func push(_ hz: [Float]) { m.push(hz); d.push(hz); i.push(hz) }
    static func chips(_ s: String) -> [Float] { s.map { $0 == "1" ? 1 : -1 } }
    /// The same sentence as the RS41: name, number of the frame, place, height, climb.
    static func say(_ mode: String, _ name: String, _ n: Int?, _ la: Double, _ lo: Double, _ h: Double, _ up: Double?, _ more: String = "") -> DigitalCall {
        let there = abs(la) <= 90 && abs(lo) <= 180 && h > -500 && h < 60000 && !(la == 0 && lo == 0)
        var t = [name + (n.map { " #\($0)" } ?? "")].filter { !$0.isEmpty }
        if there { t.append(String(format: "%.4f, %.4f · %.0f m", la, lo, h)); if let up, abs(up) < 200 { t.append(String(format: "%+.1f m/s", up)) } } else { t.append("senza posizione") }
        if !more.isEmpty { t.append(more) }
        return DigitalCall(mode: mode, key: mode + name, from: name.isEmpty ? nil : name, text: t.joined(separator: " · "), detail: "radiosonda")
    }
}

/// M10 and M20: 4800 bit/s, differential Manchester, one frame a second closed by a 16 bit check.
private final class Meteomodem {
    let out = DigitalVoice.Out()
    private let finder = SyncFinder(sps: 5, words: [.init(name: "M10", levels: Sondes.chips("10011001100110010100110010011001"), limit: 0.75, before: 0, after: 32 + 1616 + 8)]), shape = Fir([Float](repeating: 0.25, count: 4))
    func push(_ hz: [Float]) {
        finder.push(shape.push(hz)) { h in
            // the clock of an M10 is a little faster than that of an M20
            for sps in [48000 / 9600.0, 48000 / 9615.0, 48000 / 9607.0, 48000 / 9593.0] {
                let half = { (k: Int) -> Float in self.finder.level(h, at: Double(32 + k) * sps) - self.finder.level(h, at: Double(33 + k) * sps) }
                func bytes(_ n: Int) -> [UInt8] {
                    var was = half(0) > 0
                    return (0..<n).map { b in (0..<8).reduce(UInt8(0)) { v, j in let k = 8 * b + j; if k == 0 { return 0 }; let now = half(2 * k) > 0; defer { was = now }; return v << 1 | (now == was ? 1 : 0) } }
                }
                let b = bytes(2), n = Int(b[0])
                guard (n == 0x64 && [0x9F, 0xAF].contains(b[1])) || ([0x43, 0x45].contains(n) && b[1] == 0x20) else { continue }
                let f = bytes(n + 1); if Self.check(f[0..<(n - 1)]) == Int(f[n - 1]) << 8 | Int(f[n]) { self.read(f); return }
            }
        }
    }
    static func check(_ d: ArraySlice<UInt8>) -> Int {
        d.reduce(0) { c, x in
            var b = Int(x >> 1 | x << 7); b ^= b >> 2
            let t = (c & 0x3F) | ((c ^ c >> 2 ^ c >> 4) & 1) << 6 | ((c >> 1 ^ c >> 3 ^ c >> 5) & 1) << 7
            var s = c >> 7 & 0xFF; s ^= s >> 2
            return (c & 0xFF) << 8 | (b ^ t ^ s) & 0xFF
        }
    }
    private func read(_ f: [UInt8]) {
        func u(_ a: Int, _ n: Int) -> Int { f[a..<(a + n)].reduce(0) { $0 << 8 | Int($1) } }
        func i(_ a: Int, _ n: Int) -> Double { let v = u(a, n); return Double(v >> (8 * n - 1) == 1 ? v - 1 << (8 * n) : v) }
        if f[1] == 0x20 {
            let s = u(0x14, 1) << 16 | u(0x13, 1) << 8 | u(0x12, 1), ym = s & 0x7F
            let name = s == 0 ? "" : String(format: "%d%02d-%d-%d%04d", ym / 12, ym % 12 + 1, (s >> 7 & 7) + 1, s >> 23 & 1, s >> 10 & 0x1FFF)
            out.beat?("M20"); out.emit?(Sondes.say("M20", name, Int(f[0x15]), i(0x1C, 4) / 1e6, i(0x20, 4) / 1e6, i(8, 3) / 100, i(0x18, 2) / 100)); return
        }
        let s = Int(f[0x60]) | Int(f[0x61]) << 8, name = String(format: "%X%02d-%X-%d%04d", f[0x5F] >> 4, f[0x5F] & 15, f[0x5D] & 15, s >> 13, s & 0x1FFF), k = Double(1 << 30) / 90
        out.beat?("M10")
        if f[1] == 0xAF { out.emit?(Sondes.say("M10", name, Int(f[0x62]), i(4, 4) / 1e6, i(8, 4) / 1e6, i(12, 3) / 100, i(0x13, 2) / 100)) }
        else { out.emit?(Sondes.say("M10", name, Int(f[0x62]), i(0x0E, 4) / k, i(0x12, 4) / k, i(0x16, 4) / 1000, i(8, 2) / 200)) }
    }
}

/// DFM-06, 09 and 17: 1250 bit/s in Manchester, Hamming (8,4) words and no overall check: a frame counts only if nearly every word is right.
private final class Graw {
    let out = DigitalVoice.Out()
    private let finder = SyncFinder(sps: 19.2, words: [.init(name: "DFM", levels: Sondes.chips("10011010100110010101101001010101"), limit: 0.75, before: 0, after: 562)]), shape = Fir([Float](repeating: 1 / 16, count: 16))
    private var got: [Int: (at: Int, bits: [UInt8])] = [:], top = 0, zero = 0, half: [Int: Int] = [:], maybe = "", name = "", nameAt = 0, frames = 0
    static let words: [[Float]] = (0..<16).map { v in
        let a = (0..<4).map { v >> (3 - $0) & 1 }, p = [a[1] ^ a[2] ^ a[3], a[0] ^ a[2] ^ a[3], a[0] ^ a[1] ^ a[3], a[0] ^ a[1] ^ a[2]]
        return (a + p).map { $0 == 1 ? 1 : -1 }
    }
    func push(_ hz: [Float]) {
        finder.push(shape.push(hz)) { h in
            let s = (0..<280).map { self.finder.level(h, 2 * $0 + 1) - self.finder.level(h, 2 * $0) }; var bad = 0
            func block(_ at: Int, _ n: Int) -> [UInt8] {
                (0..<n).flatMap { i -> [UInt8] in
                    let v = (0..<8).map { s[at + n * $0 + i] }; var best = (Float(-99), 0)
                    for (k, w) in Self.words.enumerated() { let q = zip(v, w).reduce(Float(0)) { $0 + $1.0 * $1.1 }; if q > best.0 { best = (q, k) } }
                    let wrong = zip(v, Self.words[best.1]).filter { ($0 > 0) != ($1 > 0) }.count; bad += wrong > 1 ? 4 : wrong
                    return (0..<4).map { UInt8(best.1 >> (3 - $0) & 1) }
                }
            }
            let c = block(16, 7), a = block(72, 13), b = block(176, 13); guard bad <= 6 else { return }
            self.frames += 1; self.out.beat?("DFM"); self.serial(c, h.at); for x in [a, b] { self.data(x, h.at) }
        }
    }
    /// The serial number travels in the last of the measurement channels, half at a time.
    private func serial(_ b: [UInt8], _ now: Int) {
        let id = Bits.int(b[0..<4]); if id > 4, Bits.int(b[8..<28]) == 0 { zero = Bits.int(b[0..<8]) }
        if id > 5, id > top, Bits.int(b[4..<8]) == 0xC { top = id; half = [:] }
        guard id > 5, id == zero >> 4 + 1 || id == top else { return }
        var s = ""
        if zero & 0x58 == 0x58 { s = String(format: "%06X", Bits.int(b[4..<28])); if !s.allSatisfy(\.isNumber) { return } }
        else if [0, 12].contains(Bits.int(b[4..<8])) {
            let v = Bits.int(b[8..<28]); guard v & 15 < 2 else { return }; half[v & 15] = v >> 4
            guard half.count == 2 else { return }; s = String(half[0]! << 16 | half[1]!); half = [:]
        } else { return }
        if s == maybe { name = s }; maybe = s
    }
    private func data(_ b: [UInt8], _ now: Int) {
        let id = Bits.int(b[48..<52]); guard id <= 8 else { return }; got[id] = (now, b)
        guard id == 8, let z = got[0] else { return }
        defer { got = [:] }
        func v(_ k: Int, _ a: Int, _ n: Int) -> Double? { guard let g = got[k] else { return nil }; let x = Bits.int(g.bits[a..<(a + n)]); return Double(x >> (n - 1) == 1 ? x - 1 << n : x) }
        let kind = Bits.int(z.bits[16..<24]), at = kind <= 2 ? (2, 3, 4, 4) : (1, 2, 3, 2)      // the packets changed order with the newer GPS
        guard let la = v(at.0, 0, 32), let lo = v(at.1, 0, 32), let h = v(at.2, 0, 32) else { return }
        out.emit?(Sondes.say("DFM", name, Bits.int(z.bits[24..<32]), la / 1e7, lo / 1e7, h / 100, v(at.3, 32, 16).map { $0 / 100 }))
    }
}

/// iMet-1 and iMet-4: Bell 202 tones at 1200 baud inside the FM audio, bytes with start and stop bits, packets closed by a CRC.
private final class Imet {
    let out = DigitalVoice.Out()
    // idle, then the start bit and the byte 0x01
    private let finder = SyncFinder(sps: 20, words: [.init(name: "iMet", levels: Sondes.chips("111111111110100000001"), limit: 0.8, before: 0, after: 20 + 10 * 70)])
    private let low = Fir(Fir.low(3500, rate: 48000, taps: 61)), fm = FmDiscriminator(rate: 24000, half: 1500), shape = Fir([Float](repeating: 1 / 16, count: 16)); private var turn = 0, odd = 0, number: Int?, air = ""
    func push(_ hz: [Float]) {
        let l = low.push(hz); var i: [Float] = [], q: [Float] = [], k = odd; i.reserveCapacity(l.count / 2 + 1); q.reserveCapacity(l.count / 2 + 1)
        while k < l.count { let a = 2 * Float.pi * 1700 * Float(turn) / 24000; i.append(l[k] * cos(a)); q.append(-l[k] * sin(a)); turn = (turn + 1) % 24000; k += 2 }
        odd = k - l.count
        finder.push(shape.push(fm.push(i, q))) { h in
            var b: [UInt8] = []
            while b.count < 70 {
                let k = 11 + 10 * b.count; guard self.finder.level(h, k) <= 0, self.finder.level(h, k + 9) > 0 else { break }
                b.append((0..<8).reduce(UInt8(0)) { $0 | (self.finder.level(h, k + 1 + $1) > 0 ? 1 : 0) << $1 })
            }
            self.read(b)
        }
    }
    private func read(_ b: [UInt8]) {
        var p = 0; let sizes = [1: 14, 2: 18, 4: 20, 5: 30]
        while p + 14 <= b.count, b[p] == 1 {
            let n = b[p + 1] == 3 ? Int(b[p + 2]) + 5 : sizes[Int(b[p + 1])] ?? 0; guard n > 4, p + n <= b.count else { return }
            guard Bits.ccitt(b[p..<(p + n - 2)], start: 0x1D0F) == UInt16(b[p + n - 2]) << 8 | UInt16(b[p + n - 1]) else { return }
            func u(_ a: Int, _ c: Int) -> Int { (0..<c).reduce(0) { $0 | Int(b[p + a + $1]) << (8 * $1) } }
            func f(_ a: Int) -> Double { Double(Float(bitPattern: UInt32(u(a, 4)))) }
            func t(_ a: Int) -> Double { Double(Int16(truncatingIfNeeded: u(a, 2))) / 100 }
            out.beat?("iMet")
            switch b[p + 1] {
            case 1, 4: number = u(2, 2); air = String(format: "%.1f hPa · %+.1f °C · %.0f %%", Double(u(4, 3)) / 100, t(7), Double(u(9, 2)) / 100)
            case 2, 5: let up = b[p + 1] == 5 ? f(0x15) : nil, la = f(2), lo = f(6); guard la.isFinite, lo.isFinite else { return }
                // it does not say its own serial number
                out.emit?(Sondes.say("iMet", "", number, la, lo, Double(u(10, 2)) - 5000, up, air)); air = ""; number = nil
            default: break
            }
            p += n
        }
    }
}
