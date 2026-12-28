import Foundation
@testable import ModeCore

/// Raw OpenWebRX signal saved as it arrives.
func loadIq(_ p: String) -> ([Float], [Float]) {
    guard let d = FileManager.default.contents(atPath: p).map({ [UInt8]($0) }) else { return ([], []) }
    if p.contains("adpcm") { var a = SyncAdpcmPair(); return a.decode(d[...]) }
    let v = stride(from: 0, to: d.count - 3, by: 4)
    let s = { (k: Int) in Float(Int16(bitPattern: UInt16(d[k + 1]) << 8 | UInt16(d[k]))) / 32768 }
    return (v.map { s($0) }, v.map { s($0 + 2) })
}
func iqFiles() {
    for f in args.dropFirst().filter({ $0.contains(".s16") || $0.contains(".adpcm") }) {
        let (i, q) = loadIq(f), t0 = Date(), dv = ChannelReader(), ism = args.contains("--sensors") ? SensorReader(rate: 48000, wide: true) : nil; var at = 0
        ism?.onCall = { print("   ", $0.mode, $0.text) }; ism?.push(i, q); ism?.finish()
        print("==", (f as NSString).lastPathComponent, i.count / 48000, "s")
        dv.onCall = { c in print(String(format: "%6.2f  ", Double(at) / 48000), c.mode, c.done ? "■" : "▶", c.text, c.detail) }
        while at < i.count { let e = min(i.count, at + 4800); dv.push(Array(i[at..<e]), Array(q[at..<e])); at = e }
        print(String(format: "   %.2f s of computing", Date().timeIntervalSince(t0)))
    }
}
/// Noise only: whatever is read is false. Eight pieces at once, each with its own seed.
func iqNoise(_ sec: Double) {
    let lock = NSLock(); var n = 0; let t0 = Date()
    DispatchQueue.concurrentPerform(iterations: 6) { k in
        let c = ChannelReader(); var s = UInt64(k + 1) &* 0x9E37_79B9_7F4A_7C15
        func r() -> Float { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Float(s >> 40) / Float(1 << 24) }
        c.onCall = { x in lock.lock(); n += 1; print("false:", x.mode, x.text, x.detail); lock.unlock() }
        for _ in 0..<Int(sec / 6 * 10) {
            var a = [Float](repeating: 0, count: 4800), b = a
            for i in a.indices { let m = (-2 * log(r() + 1e-9)).squareRoot(), p = 2 * Float.pi * r(); a[i] = m * cos(p); b[i] = m * sin(p) }
            c.push(a, b)
        }
    }
    print("noise \(Int(sec)) s: \(n) false, \(Int(Date().timeIntervalSince(t0))) s of computing")
}

/// Generated signals for the readers of raw FM: every encoder follows the public description of the system, not the reader.
enum GenVhf {
    static func conv(_ b: [UInt8], _ g: (Int, Int), _ k: Int) -> [UInt8] {
        var r = 0; return b.flatMap { x -> [UInt8] in r = (r << 1 | Int(x)) & (1 << k - 1); return [UInt8((r & g.0).nonzeroBitCount & 1), UInt8((r & g.1).nonzeroBitCount & 1)] }
    }
    static func bits(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> (n - 1 - $0) & 1) } }
    static func hex(_ s: String) -> [UInt8] { s.flatMap { bits($0.hexDigitValue!, 4) } }
    static func four(_ b: [UInt8]) -> [Double] { Bits.levels(b).map(Double.init) }

    static func pocsag(_ text: String, address: Int, kind: Int) -> [Double] {
        func word(_ d: Int) -> [UInt8] {      // division by hand of the 21 bits by x¹⁰+x⁹+x⁸+x⁶+x⁵+x³+1
            var m = bits(d, 21) + [UInt8](repeating: 0, count: 10); let g: [UInt8] = [1, 1, 1, 0, 1, 1, 0, 1, 0, 0, 1]
            for i in 0..<21 where m[i] == 1 { for j in 0..<11 { m[i + j] ^= g[j] } }
            let w = bits(d, 21) + m[21...]; return w + [w.reduce(0, ^)]
        }
        var letters = text.utf8.flatMap { c in (0..<7).map { c >> $0 & 1 } }; while letters.count % 20 != 0 { letters.append(0) }
        var words = [[UInt8]](repeating: hex("7A89C197"), count: (address & 7) * 2)
        words.append(word((address >> 3) << 2 | kind)); for i in stride(from: 0, to: letters.count, by: 20) { words.append(word(1 << 20 | Bits.int(letters[i..<i + 20]))) }
        while words.count % 16 != 0 || words.count < 16 { words.append(hex("7A89C197")) }
        var out = (0..<576).map { UInt8($0 & 1 ^ 1) }; for (i, w) in words.enumerated() { if i % 16 == 0 { out += hex("7CD215D8") }; out += w }
        return out.map { $0 == 1 ? -1 : 1 }
    }
    static func m17(_ from: String, _ to: String) -> [Double] {
        func call(_ s: String) -> [UInt8] { let a = Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-/."); let v = s.reversed().reduce(0) { $0 * 40 + a.firstIndex(of: $1)! }; return bits(v, 48) }
        let d = call(to) + call(from) + bits(5, 16) + bits(0, 112), crc = Bits.ccitt(Bits.bytes(d)[...], start: 0xFFFF, poly: 0x5935)
        let c = conv(d + bits(Int(crc), 16) + [0, 0, 0, 0], (0b11001, 0b10111), 5); var p: [UInt8] = []; for (i, x) in c.enumerated() where i % 61 % 4 != 2 { p.append(x) }
        var o = [UInt8](repeating: 0, count: 368); for i in 0..<368 { let j = (45 * i + 92 * i * i) % 368; o[j] = p[i] ^ M17.mix[j] }
        return four(hex("7777777777777777777777777777777777777777777777777777777777777777") + hex("55F7") + o)
    }
    static func nxdn(_ from: Int, _ to: Int, ran: Int) -> [Double] {
        let l3 = bits(1, 8) + bits(0, 8) + bits(0x20, 8) + bits(from, 16) + bits(to, 16) + bits(0, 16); var out: [Double] = []
        for f in 0..<12 {
            let part = f % 4, d = bits(3 - part, 2) + bits(ran, 6) + l3[(18 * part)..<(18 * part + 18)]
            var c = 0x3F; for b in d { let t = Int(b) ^ c >> 5 & 1; c = c << 1 & 0x3F; if t == 1 { c ^= 0x27 } }
            let e = conv(d + bits(c, 6) + [0, 0, 0, 0], (0b11001, 0b10111), 5).enumerated().filter { $0.offset % 6 != 5 }.map(\.element)
            var o = [UInt8](repeating: 0, count: 60); for i in 0..<60 { o[(i % 12) * 5 + i / 12] = e[i] }
            let lich: [UInt8] = [1, 0, 1, 0, 1, 1, 1], par = lich[0] ^ lich[1] ^ lich[2] ^ lich[3]
            var b = (lich + [par]).flatMap { [$0, 1] } + o; b += (0..<288).map { _ in UInt8.random(in: 0...1) }
            let all = hex("CDF59") + b; out += four(all.enumerated().map { $0.offset < 20 ? $0.element : $0.element ^ Nxdn.mix[$0.offset] })
        }
        return out
    }
    static func p25(_ from: Int, _ group: Int, nac: Int) -> [Double] {
        func mul(_ a: Int, _ b: Int) -> Int { var a = a, b = b, r = 0; while b > 0 { if b & 1 == 1 { r ^= a }; a <<= 1; if a > 63 { a ^= 0x43 }; b >>= 1 }; return r }
        let lc = bits(0, 8) + bits(0, 8) + bits(0, 8) + bits(0, 8) + bits(group, 16) + bits(from, 24), w = (0..<12).map { Bits.int(lc[(6 * $0)..<(6 * $0 + 6)]) }
        var g = [1], a = 1; for _ in 0..<12 { a = mul(a, 2); var n = [Int](repeating: 0, count: g.count + 1); for (i, x) in g.enumerated() { n[i] ^= x; n[i + 1] ^= mul(x, a) }; g = n }
        var r = w + [Int](repeating: 0, count: 12); for i in 0..<12 { let k = r[i]; for j in 0..<13 { r[i + j] ^= mul(g[j], k) } }
        let code = w + r[12...]
        var f = (0..<1728).map { _ in UInt8.random(in: 0...1) }; let free = (0..<1728).filter { $0 % 72 < 70 }      // two status bits every 72
        func put(_ b: [UInt8], _ from: Int) { for (i, p) in free.filter({ $0 >= from }).prefix(b.count).enumerated() { f[p] = b[i] } }
        put(hex("5575F5FF77FF"), 0); put(bits(Int(P25.nid(nac << 4 | 5)), 63) + [0], 48)
        for (i, s) in [410, 600, 788, 978, 1168, 1356].enumerated() {
            put(code[(4 * i)..<(4 * i + 4)].flatMap { v -> [UInt8] in let d = bits(v, 6); return d + [d[0] ^ d[1] ^ d[2] ^ d[5], d[0] ^ d[1] ^ d[3] ^ d[5], d[0] ^ d[2] ^ d[3] ^ d[4], d[1] ^ d[2] ^ d[3] ^ d[4]] }, s)
        }
        let one = four(f); return one + one
    }
    static func sonde(_ name: String, _ x: Double, _ y: Double, _ z: Double) -> [Double] {
        var f = [UInt8](repeating: 0, count: 320); func le(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }
        func put(_ p: Int, _ t: UInt8, _ d: [UInt8]) { let c = Bits.ccitt(d[...], start: 0xFFFF); f.replaceSubrange(p..<(p + d.count + 4), with: [t, UInt8(d.count)] + d + le(Int(c), 2)) }
        put(0x39, 0x79, le(1234, 2) + Array(name.utf8) + [UInt8](repeating: 0, count: 0x28 - 10)); put(0x65, 0x7A, [UInt8](repeating: 1, count: 0x2A)); put(0x93, 0x7C, [UInt8](repeating: 2, count: 0x1E)); put(0xB5, 0x7D, [UInt8](repeating: 3, count: 0x59))
        put(0x112, 0x7B, [x, y, z].flatMap { le(Int($0 * 100), 4) } + le(300, 2) + le(50, 2) + le(300, 2) + [9, 1, 1]); put(0x12B, 0x76, [UInt8](repeating: 0, count: 0x11))
        var b = f.enumerated().flatMap { n, v in (0..<8).map { ((v ^ Sonde.mask[n % 64]) >> $0) & 1 } }; b.replaceSubrange(0..<64, with: Sonde.start.map { $0 == "1" ? 1 : 0 })
        return (0..<320).map { $0 & 1 == 0 ? 1 : -1 } + b.map { $0 == 1 ? 1 : -1 }
    }
    /// Levels → raw signal with noise: `dev` is the deviation of level 1, `snr` is in the 12.5 kHz channel.
    static func iq(_ l: [Double], baud: Double, dev: Double, snr: Double, off: Double, shape: Bool) -> ([Float], [Float]) {
        let sps = 48000 / baud, n = Int(Double(l.count) * sps) + 4800
        var x = [Float](repeating: 0, count: n)
        if shape { for (k, v) in l.enumerated() { x[2400 + Int(Double(k) * sps)] = Float(v * sps) }; x = Fir(Fir.rrc(0.2, sps: sps)).push(x) }
        else { for i in 2400..<(n - 2400) { x[i] = Float(l[min(l.count - 1, Int(Double(i - 2400) / sps))]) }; x = Fir([Float](repeating: 1 / Float(Int(sps / 3) + 1), count: Int(sps / 3) + 1)).push(x) }
        var p = 0.0, i = [Float](repeating: 0, count: n + 9600), q = i; let s = pow(10, -snr / 20) * (48000.0 / 12500).squareRoot() / 2.0.squareRoot()
        for k in i.indices {
            if k < n { p += 2 * .pi * (Double(x[k]) * dev + off) / 48000 }; let m = (-2 * log(Double.random(in: 1e-12..<1))).squareRoot() * s, a = Double.random(in: 0..<2 * .pi), on = k >= 1200 && k < n - 1200 ? 1.0 : 0
            i[k] = Float((cos(p) * on + m * cos(a)) * 0.2); q[k] = Float((sin(p) * on + m * sin(a)) * 0.2)
        }
        return (i, q)
    }
    static let all: [(String, String, Double, Double, Bool, () -> [Double])] = [
        ("POCSAG 512", "PROVA CERCAPERSONE 123", 512, 4500, false, { pocsag("PROVA CERCAPERSONE 123", address: 1234567, kind: 3) }),
        ("POCSAG 1200", "PROVA CERCAPERSONE 123", 1200, 4500, false, { pocsag("PROVA CERCAPERSONE 123", address: 1234567, kind: 3) }),
        ("POCSAG 2400", "PROVA CERCAPERSONE 123", 2400, 4500, false, { pocsag("PROVA CERCAPERSONE 123", address: 2004, kind: 3) }),
        ("M17", "IU2VTP → ALL", 4800, 800, true, { let a = m17("IU2VTP", "IK2XYZ"); return a }),
        ("NXDN 4800", "RAN 5 · 1234 → TG 77", 2400, 350, true, { nxdn(1234, 77, ran: 5) }), ("NXDN 9600", "RAN 5 · 1234 → TG 77", 4800, 800, true, { nxdn(1234, 77, ran: 5) }),
        ("P25", "NAC 293 · 654321 → TG 4321", 4800, 600, true, { p25(654321, 4321, nac: 0x293) }),
        ("RS41", "45.0000, 9.0000 · 12000 m", 4800, 2400, false, { let a = 6378137.0, e = 0.00669437999014, f = 45 * Double.pi / 180, g = 9 * Double.pi / 180, r = a / (1 - e * sin(f) * sin(f)).squareRoot()
            return sonde("T1234567", (r + 12000) * cos(f) * cos(g), (r + 12000) * cos(f) * sin(g), (r * (1 - e) + 12000) * sin(f)) })
    ]
    /// Percentage read at several strengths, with the transmitter 400 Hz off.
    static func bench(_ tries: Int) {
        for (n, want, baud, dev, shape, make) in all {
            var row = n.padding(toLength: 14, withPad: " ", startingAt: 0), seen = ""
            for snr in [30.0, 15, 12, 9, 6] {
                let lock = NSLock(); var ok = 0
                DispatchQueue.concurrentPerform(iterations: tries) { _ in
                    let (i, q) = iq(make(), baud: baud, dev: dev, snr: snr, off: 400, shape: shape), c = ChannelReader(); var got = false, last = ""
                    c.onCall = { last = $0.text; if $0.text.contains(n == "M17" ? "IU2VTP → IK2XYZ" : want) { got = true } }
                    for a in stride(from: 0, to: i.count, by: 4800) { let e = min(i.count, a + 4800); c.push(Array(i[a..<e]), Array(q[a..<e])) }
                    lock.lock(); if got { ok += 1 } else if snr == 30 { seen = last }; lock.unlock()
                }
                row += String(format: "%4.0f dB %3d%%  ", snr, ok * 100 / tries)
            }
            print(row, seen)
        }
    }
}
