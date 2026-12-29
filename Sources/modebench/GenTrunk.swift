import Foundation
@testable import ModeCore

/// Generated signals for pagers, trunked networks, fast packet and RDS.
enum GenTrunk {
    static func bits(_ v: Int, _ n: Int) -> [UInt8] { GenVhf.bits(v, n) }
    /// One FLEX frame: `baud` and `levels` choose the kind, the same page in every phase.
    static func flex(_ text: String, cap: Int, baud: Int, levels: Int) -> [Double] {
        func word(_ d: Int) -> [UInt8] {      // 21 bits, the lowest first, then the ten of the code and parity
            let b = (0..<21).map { UInt8(d >> $0 & 1) }; var m = b + [UInt8](repeating: 0, count: 10); let g: [UInt8] = [1, 1, 1, 0, 1, 1, 0, 1, 0, 0, 1]
            for i in 0..<21 where m[i] == 1 { for j in 0..<11 { m[i + j] ^= g[j] } }
            let w = b + m[21...]; return w + [w.reduce(0, ^)]
        }
        func sum(_ v: Int) -> Int { v | (15 - (stride(from: 4, to: 24, by: 4).reduce(0) { $0 + (v >> $1 & 15) } & 15)) }
        var chars = Array(text.utf8).map(Int.init); while chars.count % 3 != 2 { chars.append(3) }
        var body = [chars[0] << 7 | chars[1] << 14]; for i in stride(from: 2, to: chars.count, by: 3) { body.append(chars[i] | chars[i + 1] << 7 | chars[i + 2] << 14) }
        let data = [sum(2 << 10), cap + 0x8000, 5 << 4 | 3 << 7 | (body.count + 1) << 14, 3 << 11] + body
        let words = (0..<88).map { word($0 < data.count ? data[$0] : $0 & 1 == 0 ? 0 : 0x1FFFFF) }
        var stream: [UInt8] = []; for b in 0..<11 { for i in 0..<32 { for w in 0..<8 { stream.append(words[8 * b + w][i]) } } }
        let code = Flex.kinds.first { $0.baud == baud && $0.levels == levels }!.code, n = baud / 1600
        let head = bits(Int(code), 16) + bits(0xA6C6AAAA, 32) + bits(Int(~code), 16)
        var out: [Double] = (0..<960).map { $0 & 1 == 0 ? 1 : -1 } + head.map { $0 == 1 ? -1 : 1 }
        out += (0..<16).map { $0 & 1 == 0 ? 1 : -1 } + word(sum(3 << 4 | 77 << 8)).map { $0 == 1 ? 1 : -1 }; out = out.flatMap { [Double](repeating: $0, count: n) }
        out += (0..<(40 * n)).map { $0 & 1 == 0 ? 1 : -1 }
        for b in stream { for _ in 0..<n { let v: Double = levels == 4 && b == 1 ? 1.0 / 3 : 1; out.append(b == 1 ? v : -v) } }      // both phases of a pair carry the same bit: 1 → +⅓, 0 → −1
        return out + [Double](repeating: 1, count: 40 * n)
    }
    static func ax25(_ from: String, _ to: String, _ text: String) -> [UInt8] {
        func call(_ s: String, _ end: Bool) -> [UInt8] { Array(s.padding(toLength: 6, withPad: " ", startingAt: 0).utf8).map { $0 << 1 } + [0x60 | (end ? 1 : 0)] }
        let d = call(to, false) + call(from, true) + [0x03, 0xF0] + Array(text.utf8), c = Fsk.crc(d[...]); return d + [UInt8(c & 255), UInt8(c >> 8)]
    }
    /// A frame with its flags, stuffed, differential and scrambled by hand.
    static func g3ruh(_ text: String) -> [Double] {
        let flag: [UInt8] = [0, 1, 1, 1, 1, 1, 1, 0]; var b = (0..<40).flatMap { _ in flag }, ones = 0
        for x in ax25("IU2VTP", "APRS", text) { for i in 0..<8 { let v = x >> i & 1; b.append(v); ones = v == 1 ? ones + 1 : 0; if ones == 5 { b.append(0); ones = 0 } } }
        b += (0..<10).flatMap { _ in flag }; var level: UInt8 = 0, past = [UInt8](repeating: 0, count: 17)
        return b.map { v in if v == 0 { level ^= 1 }; let s = level ^ past[11] ^ past[16]; past = [s] + past.dropLast(); return s == 1 ? 1 : -1 }
    }
    static func dpmr(_ from: Int, _ to: Int, colour: Int, voice: [[UInt8]] = []) -> [Double] {
        func number(_ v: Int) -> Int { String(format: "%07d", v).reduce(0) { $0 * 11 + $1.wholeNumberValue! } }
        let rows: [[UInt8]] = [[1, 1, 1, 0], [0, 1, 1, 1], [1, 0, 1, 0], [0, 1, 0, 1], [1, 0, 1, 1], [1, 1, 0, 0], [0, 1, 1, 0], [0, 0, 1, 1]]
        func control(_ n: Int, _ id: Int) -> [UInt8] {
            var d = bits(n, 2) + bits(id, 12) + bits(0, 27), c = 0; for x in d { let t = c >> 6 & 1 ^ Int(x); c = c << 1 & 0x7F; if t == 1 { c ^= 9 } }; d += bits(c, 7)
            let w = (0..<6).map { j -> [UInt8] in let x = Array(d[(8 * j)..<(8 * j + 8)]); return x + (0..<4).map { k in (0..<8).reduce(0) { $0 ^ x[$1] & rows[$1][k] } } }
            var o = (0..<72).map { w[$0 % 6][$0 / 6] }, s = [UInt8](repeating: 1, count: 9); for i in 0..<72 { o[i] ^= s[0]; let t = s[4] ^ s[0]; s = Array(s.dropFirst()) + [t] }; return o
        }
        var out: [UInt8] = []; let f = number(from), t = number(to), ids = [t >> 12, t & 4095, f >> 12, f & 4095]; var v = 0
        func speech() -> [UInt8] { (0..<4).flatMap { _ -> [UInt8] in defer { v += 1 }; return voice.isEmpty ? (0..<72).map { _ in UInt8.random(in: 0...1) } : voice[v % voice.count] } }
        for n in 0..<12 { out += n & 1 == 0 ? GenVhf.hex("5FF77D") : bits(Dpmr.colours[colour], 24); out += control(n % 4, ids[n % 4]) + speech() }
        return GenVhf.four(out)
    }
    static func noisy(_ x: inout [Float], _ y: inout [Float], _ s: Double) {
        for k in x.indices { let m = (-2 * log(Double.random(in: 1e-12..<1))).squareRoot() * s, a = Double.random(in: 0..<2 * .pi); x[k] = (x[k] + Float(m * cos(a))) * 0.2; y[k] = (y[k] + Float(m * sin(a))) * 0.2 }
    }
    /// Synchronisation bursts of a base station with random traffic between them. `snr` in 25 kHz.
    static func tetra(snr: Double, off: Double) -> ([Float], [Float]) {
        func block(_ d: [UInt8], step: Int, key: UInt32) -> [UInt8] {
            var c: UInt16 = 0xFFFF; for b in d { let t = c >> 15 ^ UInt16(b); c <<= 1; if t == 1 { c ^= 0x1021 } }
            let t = d + bits(Int(~c), 16) + [0, 0, 0, 0], e = GenVhf.conv(t, (0b10011, 0b11101), 5).enumerated().filter { $0.offset % 4 != 3 }.map(\.element), k = e.count
            var o = [UInt8](repeating: 0, count: k); for i in 1...k { o[step * i % k] = e[i - 1] }; return zip(o, Tetra.veil(key, k)).map { $0 ^ $1 }
        }
        let sync = bits(1, 4) + bits(17, 6) + bits(1, 2) + bits(18, 5) + bits(9, 6) + bits(0, 8) + bits(222, 10) + bits(77, 14) + bits(0, 5), key = UInt32(222 << 20 | 77 << 6 | 17) << 2 | 3
        let info = bits(0b1000, 4) + bits(1520, 12) + bits(3, 4) + bits(3, 2) + bits(0, 60) + bits(1234, 14) + bits(0xFFFF, 16) + bits(0b111100101110, 12)
        var all: [UInt8] = []
        for n in 0..<8 {
            if n % 4 != 1 { all += (0..<510).map { _ in UInt8.random(in: 0...1) }; continue }
            all += [0, 0, 0, 1, 1, 0, 1, 0, 1, 1, 0, 1, 0, 0] + [UInt8](repeating: 1, count: 8) + [UInt8](repeating: 0, count: 64) + [UInt8](repeating: 1, count: 8)
            all += block(sync, step: 11, key: 3) + Tetra.word + (0..<30).map { _ in UInt8.random(in: 0...1) } + block(info, step: 101, key: key) + [0, 0, 1, 0, 1, 1, 0, 1, 1, 1, 0, 0]
        }
        var p = 0.0, x = [Float](repeating: 0, count: all.count / 2 * 8 + 400), y = x
        for (k, v) in Bits.levels(all).enumerated() { p += Double(v) * .pi / 4; x[200 + 8 * k] = Float(cos(p) * 8); y[200 + 8 * k] = Float(sin(p) * 8) }
        let f = Fir.rrc(0.35, sps: 8); x = Fir(f).push(x); y = Fir(f).push(y)
        var i = stride(from: 0, to: x.count, by: 3).map { x[$0] }, q = stride(from: 0, to: y.count, by: 3).map { y[$0] }
        for k in i.indices { let w = 2 * Double.pi * off * Double(k) / 48000, c = Float(cos(w)), s = Float(sin(w)); (i[k], q[k]) = (i[k] * c - q[k] * s, i[k] * s + q[k] * c) }
        noisy(&i, &q, pow(10, -snr / 20) * (48000.0 / 25000).squareRoot() / 2.0.squareRoot()); return (i, q)
    }
    /// Control channel in audio at 8 kHz, with noise in 3 kHz.
    static func trunk(snr: Double) -> [Float] {
        func word(_ d: UInt64) -> [UInt8] { let c = Mpt1327.check(d); return (0..<48).map { UInt8(d >> UInt64(47 - $0) & 1) } + (0..<16).map { UInt8(c >> UInt64(15 - $0) & 1) } }
        var system: UInt64 = 0; for s in UInt64(0)..<65536 { let d = 0x2B1C << 32 | s << 16 | 0xAAAA; if Mpt1327.check(d) == 0xC4D7 { system = d } }
        func pack(_ f: [(Int, Int)]) -> UInt64 { f.reduce(UInt64(0)) { $0 << UInt64($1.1) | UInt64($1.0) } }
        let go = pack([(1, 1), (42, 7), (1234, 13), (0, 1), (0, 1), (87, 10), (2345, 13), (0, 2)]), hail = pack([(1, 1), (42, 7), (0, 13), (1, 1), (0, 3), (0, 2), (0, 3), (0, 4), (0, 3), (0, 2), (0, 5), (1, 4)])
        let b = (0..<80).map { UInt8($0 & 1 ^ 1) } + [hail, hail, go, hail].flatMap { word(system) + word($0) } + (0..<40).map { UInt8($0 & 1) }; var p = 0.0, x: [Float] = [Float](repeating: 0, count: 4000)
        for k in 0..<Int(Double(b.count) * fs / 1200) { p += 2 * .pi * (b[min(b.count - 1, Int(Double(k) * 1200 / fs))] == 1 ? 1200 : 1800) / fs; x.append(Float(sin(p))) }
        x += [Float](repeating: 0, count: 8000); let s = pow(10, -snr / 20) * (4000.0 / 3000).squareRoot() / 2.0.squareRoot()
        return x.map { ($0 + Float((-2 * log(Double.random(in: 1e-12..<1))).squareRoot() * cos(Double.random(in: 0..<2 * .pi)) * s)) * 0.2 }
    }
    /// A broadcasting station, raw at 240 kHz. `snr` in 200 kHz; `ppm` is the error of the stick.
    static func radio(snr: Double, seconds: Double, ppm: Double) -> ([Float], [Float]) {
        func block(_ d: Int, _ o: Int) -> [UInt8] { bits(d << 10 | (Rds.check(d) ^ o), 26) }
        func text(_ s: String, _ n: Int) -> [Int] { let b = Array(s.padding(toLength: n, withPad: " ", startingAt: 0).utf8); return stride(from: 0, to: n, by: 2).map { Int(b[$0]) << 8 | Int(b[$0 + 1]) } }
        let name = text("ROSETTA", 8), long = text("Prova di radiotesto\r", 64); var b: [UInt8] = [], n = 0
        while Double(b.count) < seconds * 1187.5 + 10 {
            let k = n / 2; let g = n % 23 == 22 ? [0x4000 | 10 << 5 | 1, (61403 & 0x7FFF) << 1 | 0, 12 << 12 | 34 << 6] : n & 1 == 0 ? [10 << 5 | k % 4, 0xE0E0, name[k % 4]] : [0x2000 | 10 << 5 | k % 16, long[k % 16 * 2], long[k % 16 * 2 + 1]]
            b += block(0x5ABC, 0x0FC) + block(g[0], 0x198) + block(g[1], 0x168) + block(g[2], 0x1B4); n += 1
        }
        var l: UInt8 = 0; let d = b.map { v -> Double in l ^= v; return l == 1 ? 1 : -1 }
        let r = 240_000 * (1 + ppm * 1e-6), count = Int(seconds * 240_000); var i = [Float](repeating: 0, count: count), q = i, p = 0.0, m = [Float](repeating: 0, count: count)
        for k in 0..<count { let t = Double(k) / r * 1187.5, s = Int(t); m[k] = Float(d[s] * (t - Double(s) < 0.5 ? 1 : -1)) }
        m = Fir(Fir.low(2400, rate: 240_000, taps: 241)).push(m)
        for k in 0..<count {
            let t = Double(k) / r, w = sin(2 * .pi * 1000 * t) * 0.45, z = sin(2 * .pi * 19000 * t) * 0.09, side = sin(2 * .pi * 700 * t) * sin(2 * .pi * 38000 * t) * 0.35
            p += 2 * .pi * 75000 * (w + z + side + Double(m[k]) * 0.04 * sin(2 * .pi * 57000 * t + 0.7)) / 240_000; i[k] = Float(cos(p)); q[k] = Float(sin(p))
        }
        noisy(&i, &q, pow(10, -snr / 20) * (240.0 / 200).squareRoot() / 2.0.squareRoot()); return (i, q)
    }
    static let levels: [(String, String, Double, Double, Bool, () -> [Double])] = [
        ("FLEX 1600", "1234567 · PROVA CERCAPERSONE", 1600, 4800, false, { flex("PROVA CERCAPERSONE", cap: 1234567, baud: 1600, levels: 2) }), ("FLEX 3200/4", "1234567 · PROVA CERCAPERSONE", 1600, 4800, false, { flex("PROVA CERCAPERSONE", cap: 1234567, baud: 1600, levels: 4) }),
        ("FLEX 3200/2", "1234567 · PROVA CERCAPERSONE", 3200, 4800, false, { flex("PROVA CERCAPERSONE", cap: 1234567, baud: 3200, levels: 2) }), ("FLEX 6400", "1234567 · PROVA CERCAPERSONE", 3200, 4800, false, { flex("PROVA CERCAPERSONE", cap: 1234567, baud: 3200, levels: 4) }),
        ("Packet 9600", "PROVA A 9600", 9600, 3000, false, { g3ruh(">PROVA A 9600 " + String(repeating: "abcdefghij", count: 8)) }), ("dPMR", "CC 21 · 1234567 → 7654321", 2400, 350, true, { dpmr(1234567, 7654321, colour: 21) })]
    /// How many out of `tries` are read at each strength.
    static func bench(_ tries: Int) {
        func row(_ name: String, _ all: [Double], _ one: @escaping (Double) -> Bool) {
            var r = name.padding(toLength: 14, withPad: " ", startingAt: 0)
            for s in all { let lock = NSLock(); var ok = 0; DispatchQueue.concurrentPerform(iterations: tries) { _ in if one(s) { lock.lock(); ok += 1; lock.unlock() } }; r += String(format: "%4.0f dB %3d%%  ", s, ok * 100 / tries) }
            print(r)
        }
        func read(_ i: [Float], _ q: [Float], _ want: String) -> Bool { let c = ChannelReader(); var got = false; c.onCall = { if $0.text.contains(want) { got = true } }; for a in stride(from: 0, to: i.count, by: 4800) { let e = min(i.count, a + 4800); c.push(Array(i[a..<e]), Array(q[a..<e])) }; return got }
        row("TETRA", [30, 15, 12, 9, 6]) { let (i, q) = tetra(snr: $0, off: 400); return read(i, q, "MCC 222 · MNC 77 · CC 17 · LA 1234 · 338.0125 MHz") }
        row("MPT1327", [30, 15, 9, 6, 3]) { let d = Mpt1327(), x = trunk(snr: $0); var t = 0.0, got = false; for a in stride(from: 0, to: x.count, by: 1600) { t += 0.2; if d.push(Array(x[a..<min(x.count, a + 1600)]), now: t).contains(where: { $0.text == "SYS 2B1C · 42/2345 → 42/1234 · canale 87" }) { got = true } }; return got }
        row("RDS 30 s", [40, 20, 15, 12, 9]) { let (i, q) = radio(snr: $0, seconds: 30, ppm: 60), d = Broadcast(); var last = ""; d.out.emit = { last = $0.text }
            for a in stride(from: 0, to: i.count, by: 24000) { _ = d.push(Array(i[a..<(a + 24000)]), Array(q[a..<(a + 24000)])) }; return last == "ROSETTA · PI 5ABC · Prova di radiotesto · 2026-12-29 12:34" }
        for (n, want, baud, dev, shape, make) in levels { row(n, [30, 15, 12, 9, 6]) { let (i, q) = GenVhf.iq(make(), baud: baud, dev: dev, snr: $0, off: 400, shape: shape); return read(i, q, want) } }
        // bits of the voice through dPMR
        let a = (0..<48).map { _ in (0..<49).map { _ in UInt8.random(in: 0...1) } }, (i, q) = GenVhf.iq(dpmr(1234567, 7654321, colour: 21, voice: a.map(GenVhf.half)), baud: 2400, dev: 350, snr: 20, off: 200, shape: true), c = ChannelReader(); var ok = 0, all = 0
        c.line.trace = { _, d, _ in all += 1; if a.contains(d) { ok += 1 } }; for x in stride(from: 0, to: i.count, by: 4800) { let e = min(i.count, x + 4800); c.push(Array(i[x..<e]), Array(q[x..<e])) }
        print("dPMR voice: \(ok) right of \(all) read, \(a.count) sent")
    }
}
