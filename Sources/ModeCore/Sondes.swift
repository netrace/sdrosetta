import Foundation

/// The weather balloons other than the RS41: Meteomodem M10 and M20, Graw DFM and InterMet iMet-1, iMet-1-AB, iMet-4 and iMet-54.
/// Formats studied on the rs1729 and radiosonde_auto_rx projects, tried on real recordings of M20 and DFM; M10 and iMet only on generated signals.
final class Sondes {
    let out = DigitalVoice.Out()
    private let m = Meteomodem(), d = Graw(), i = Imet(), j = ImetDigital(), k = ImetAb()
    init() { for o in [m.out, d.out, i.out, j.out, k.out] { o.emit = { [weak self] in self?.out.emit?($0) }; o.beat = { [weak self] in self?.out.beat?($0) } } }
    func push(_ hz: [Float]) { m.push(hz); d.push(hz); i.push(hz); j.push(hz); k.push(hz) }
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

/// iMet-54 (and the simpler iMet-50): 4800 bit/s FSK, bytes with start and stop bits, highest bit first; Hamming (8,4) words woven eight by eight, then a CRC-32.
private final class ImetDigital {
    let out = DigitalVoice.Out()
    // the bytes 00 AA 24 24 of the start, framed
    private let finder = SyncFinder(sps: 10, words: [.init(name: "iMet-54", levels: Sondes.chips("0000000001010101010100010010010001001001"), limit: 0.8, before: 0, after: 70 + 2160)]), shape = Fir([Float](repeating: 1 / 8, count: 8))
    /// The 16 words, first bit sent = lowest bit.
    static let words = [0x00, 0x87, 0x99, 0x1E, 0xAA, 0x2D, 0x33, 0xB4, 0x4B, 0xCC, 0xD2, 0x55, 0xE1, 0x66, 0x78, 0xFF]
    private static let levels: [[Float]] = words.map { w in (0..<8).map { w >> $0 & 1 == 1 ? 1 : -1 } }
    private var last: (h: Double, t: Double)?
    func push(_ hz: [Float]) {
        finder.push(shape.push(hz)) { h in
            // after the start come 24 24 42, then 27 blocks of 64 bits
            let s = (0..<216).flatMap { b in (0..<8).map { self.finder.level(h, 71 + 10 * b + $0) } }; var f = [UInt8](), bad = 0
            for b in 0..<27 { var v = 0; for w in 0..<8 {
                let c = (0..<8).map { s[64 * b + 8 * $0 + w] }; var best = (Float(-99), 0)
                for (k, l) in Self.levels.enumerated() { var q: Float = 0; for i in 0..<8 { q += max(-1.5, min(1.5, c[i])) * l[i] }; if q > best.0 { best = (q, k) } }
                if b < 13 { for i in 0..<8 where (c[i] > 0) != (Self.levels[best.1][i] > 0) { bad += 1 } }
                v = v << 4 | best.1
            }; for i in 0..<4 { f.append(UInt8(v >> (24 - 8 * i) & 255)) } }
            guard Self.right(f) || bad == 0 else { return }; self.read(f)
        }
    }
    static func be(_ f: [UInt8], _ a: Int, _ n: Int = 4) -> UInt32 { (0..<n).reduce(0) { $0 << 8 | UInt32(f[a + $1]) } }
    static func crc(_ words: [UInt32], _ start: UInt32) -> UInt32 { words.reduce(start) { c, w in (0..<32).reduce(c ^ w) { r, _ in r >> 31 == 1 ? r << 1 ^ 0x04C11DB7 : r << 1 } } }
    /// Two kinds of frame: the short one is closed after 52 bytes; the long one has the sum scattered in its last eight bytes.
    static func right(_ f: [UInt8]) -> Bool {
        func w(_ k: Int) -> UInt32 { f[4 * k..<4 * k + 4].reversed().reduce(0) { $0 << 8 | UInt32($1) } }
        if crc((0..<13).map(w), 0) ^ 0x63D60875 == be(f, 52) { return true }
        var weight: UInt32 = 0x1ACA48EB, sum: UInt32 = 0
        for k in stride(from: 26, through: 0, by: -1) { for b in 0..<32 {
            let n = 4 * k + b / 8; if n < 100 || n > 101 && n < 106, f[n] >> (b % 8) & 1 == 1 { sum ^= weight }
            weight = weight >> 31 == 1 ? weight << 1 ^ 0x04C11DB7 : weight << 1
        } }
        return sum >> 16 == be(f, 106, 2) ^ 0x1DAD && (sum ^ be(f, 100, 2) ^ 0x5000) & 0xF000 == 0
    }
    private func read(_ f: [UInt8]) {
        func i(_ a: Int) -> Double { Double(Int32(bitPattern: Self.be(f, a))) }
        func angle(_ a: Int) -> Double { let v = i(a) / 1e6, d = v.rounded(.towardZero); return d + (v - d) * 100 / 60 }        // degrees and minutes
        func f32(_ a: Int) -> Double? { let v = Double(Float(bitPattern: Self.be(f, a))); return v > -120 && v < 101 ? v : nil }
        let time = Int(i(4)), la = angle(8), lo = angle(12), h = i(16) / 10; guard time >= 0, time <= 235_959_999, Self.be(f, 0) != 0, abs(la) <= 90, abs(lo) <= 180, h > -400, h < 60000 else { return }
        let sec = Double(time / 10_000_000 * 3600 + time / 100_000 % 100 * 60) + Double(time % 100_000) / 1000
        var up: Double?; if let l = last, sec > l.t, sec - l.t < 20 { up = (h - l.h) / (sec - l.t) }; last = (h, sec)
        var air = ["iMet-54"]; if let t = f32(28) {
            air.append(String(format: "%+.1f °C", t))
            // the humidity sensor has its own temperature: brought back to that of the air with the saturation pressure (Hyland and Wexler)
            func p(_ c: Double) -> Double { let k = c + 273.15; return exp(-5800.2206 / k + 1.3914993 + 6.5459673 * log(k) - 0.048640239 * k + 4.1764768e-5 * k * k - 1.4452093e-8 * k * k * k) }
            if let r = f32(32), r >= 0, let own = f32(36) { air.append(String(format: "%.0f %%", max(0, min(100, r * p(own) / p(t))))) }
        }
        out.beat?("iMet"); out.emit?(Sondes.say("iMet", String(Self.be(f, 0)), nil, la, lo, h, up, air.joined(separator: " · ")))
    }
}

/// iMet-1-AB: bits as whole cycles of 2400 Hz (0) or 4800 Hz (1) inside the FM audio, one slow cycle before every byte.
private final class ImetAb {
    let out = DigitalVoice.Out()
    static func cycles(_ b: UInt8) -> String { "11110000" + (0..<8).map { b >> $0 & 1 == 1 ? "1010" : "1100" }.joined() }
    private let finder = SyncFinder(sps: 5, words: [.init(name: "iMet-1-AB", levels: Sondes.chips([0x69, 0x10, 0xB9].map(cycles).joined()), limit: 0.75, before: 0, after: 40 * 192)]), shape = Fir([Float](repeating: 1 / 4, count: 4))
    func push(_ hz: [Float]) {
        finder.push(shape.push(hz)) { h in
            // the word begins at byte 4 of the frame; bytes 5 to 194 are covered by the sum
            var f = [UInt8](repeating: 0, count: 195), slow = 0; f[4] = 0x69
            for n in 5..<195 {
                let o = 40 * (n - 4), v = (0..<40).map { self.finder.level(h, o + $0) }
                if v[0] + v[1] + v[2] + v[3] - v[4] - v[5] - v[6] - v[7] > 3 { slow += 1 }
                for b in 0..<8 { let k = 8 + 4 * b; if v[k] - v[k + 1] + v[k + 2] - v[k + 3] > v[k] + v[k + 1] - v[k + 2] - v[k + 3] { f[n] |= 1 << b } }
            }
            // 0x10 is doubled when it is data, so it does not change the sum
            guard slow > 180, f[5] == 0x10, f[6] == 0xB9, f[5..<194].reduce(UInt8(0), { $1 == 0x10 ? $0 : $0 ^ $1 }) == f[194] else { return }
            func u(_ a: Int, _ c: Int) -> Int { (0..<c).reduce(0) { $0 | Int(f[a + $1]) << (8 * $1) } }
            func i(_ a: Int) -> Double { Double(Int32(truncatingIfNeeded: u(a, 4))) }
            func id(_ a: Int) -> String { let s = f[a..<a + 7].prefix { $0 != 0 }; return s.allSatisfy { $0 > 0x20 && $0 < 0x7F } ? String(decoding: s, as: UTF8.self) : "" }
            let k = Double(0xB60B60), name = id(0x12).isEmpty ? id(0x2C) : id(0x12)
            self.out.beat?("iMet"); self.out.emit?(Sondes.say("iMet", name, u(8, 2), i(0x8E) / k, i(0x92) / k, i(0x96) / 1000, Double(Int16(truncatingIfNeeded: u(0x88, 2))) / 200, "iMet-1-AB"))
        }
    }
}
