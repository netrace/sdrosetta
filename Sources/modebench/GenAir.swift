import Foundation
@testable import ModeCore

/// Generated signals for UAT, ARDOP, Inmarsat-C and EDACS. UAT can also be made from frames really received (text of dump978).
enum GenAir {
    static func gauss() -> Double { (-2 * log(Double.random(in: 1e-12..<1))).squareRoot() * cos(Double.random(in: 0..<2 * .pi)) }
    static func protect(_ d: [UInt8], _ r: ReedSolomon) -> [UInt8] {
        var g: [UInt8] = [1]; for j in 0..<r.n { let x = ReedSolomon.exp[(r.first + j) * r.skip % 255]; var n = g + [0]; for (k, c) in g.enumerated() { n[k + 1] ^= ReedSolomon.mul(c, x) }; g = n }
        var w = d + [UInt8](repeating: 0, count: r.n); for i in d.indices where w[i] != 0 { let c = w[i]; for (k, v) in g.enumerated() { w[i + k] ^= ReedSolomon.mul(c, v) } }
        return d + w[d.count...]
    }
    /// Frames → 8 bit pairs. `snr` in 1 MHz, `off` error of the carrier in Hz.
    static func uat(_ frames: [[UInt8]], snr: Double, off: Double) -> [UInt8] {
        var out: [UInt8] = [], p = 0.0; let s = 40.0, noise = s * pow(10, -snr / 20) * (Uat.rate / 1e6).squareRoot() / 2.0.squareRoot(), w = 2 * Double.pi / Uat.rate
        func put(_ a: Double) { out.append(UInt8(max(0, min(255, (127.4 + a * cos(p) + noise * gauss()).rounded())))); out.append(UInt8(max(0, min(255, (127.4 + a * sin(p) + noise * gauss()).rounded())))) }
        for f in frames {
            for _ in 0..<Int.random(in: 300...900) { put(0) }
            let up = f.count > 48, bytes = up ? { () -> [UInt8] in let b = (0..<6).map { protect(Array(f[(72 * $0)..<(72 * $0 + 72)]), Uat.ground) }; return (0..<552).map { b[$0 % 6][$0 / 6] } }() : protect(f, f.count > 20 ? Uat.long : Uat.short)
            let bits = (0..<36).map { UInt8((up ? ~Uat.sync : Uat.sync) >> UInt64(35 - $0) & 1) } + Bits.of(bytes), lead = Double.random(in: 0..<2), n = Int(lead + 2 * Double(bits.count))
            for k in 0..<n { let b = max(0, Int((Double(k) - lead) / 2)); p += w * (off + (bits[min(b, bits.count - 1)] == 1 ? 312_500 : -312_500)); put(s) }
        }
        for _ in 0..<10000 { put(0) }; return out
    }
    static let small: [UInt8] = {
        func b(_ v: Int, _ n: Int) -> [UInt8] { GenVhf.bits(v, n) }
        let la = Int(45.5 / 360 * 16777216), lo = Int(9.25 / 360 * 16777216)
        return Bits.bytes(b(1, 5) + b(0, 3) + b(0x30ABCD, 24) + b(la, 23) + b(lo, 24) + b(0, 1) + b((3500 + 1000) / 25 + 1, 12) + b(9, 4) + b(0, 2) + b(0, 1) + b(101, 11) + b(1, 11) + b(0, 11) + b(8, 4) + b(1 * 1600 + 18 * 40 + 30, 16) + b(2 * 1600 + 31 * 40 + 29, 16) + b(25 * 1600 + 36 * 40 + 36, 16) + b(0, 24) + b(2, 8) + b(0, 56))
    }()
    static func feed(_ d: [UInt8]) -> (Uat, [DigitalCall]) { let u = Uat(); var o: [DigitalCall] = []; for a in stride(from: 0, to: d.count, by: 65536) { o += u.push(Array(d[a..<min(d.count, a + 65536)])) }; return (u, o) }
    static func frames(_ path: String) {
        let f = (try? String(contentsOfFile: path, encoding: .utf8))?.split(separator: "\n").compactMap { l -> [UInt8]? in
            let h = Array(l.dropFirst().prefix { $0.isHexDigit }.utf8); let b = stride(from: 0, to: h.count - 1, by: 2).map { UInt8(String(decoding: h[$0...($0 + 1)], as: UTF8.self), radix: 16)! }; return [18, 34, 432].contains(b.count) ? b : nil
        } ?? []
        for s in [20.0, 12, 10, 8] { let (u, o) = feed(uat(f, snr: s, off: 20000)); print(String(format: "%3.0f dB: %d of %d frames", s, u.frames, f.count)); if s == 20 { for c in o { print("  ", c.text, "|", c.detail) } } }
    }

    /// One ARDOP frame at 8 kHz, with noise in 3 kHz. 0x30 = identification.
    static func ardop(_ kind: UInt8, _ a: String, _ b: String, snr: Double, off: Double) -> [Float] {
        func pack(_ s: String) -> [UInt8] { Bits.bytes(s.padding(toLength: 8, withPad: " ", startingAt: 0).utf8.flatMap { GenVhf.bits(Int($0) - 32, 6) }) }
        func station(_ s: String) -> [UInt8] { pack(s.padding(toLength: 7, withPad: " ", startingAt: 0) + "0") }
        let d = station(a) + (kind == 0x30 ? pack(b) : station(b))
        // the data sit at the top of a word of 251, with zeros below; parity: the four bytes that make zero the four sums, found one power at a time
        var g = [1]; for r in 1...4 { var n = [0] + g; for (k, c) in g.enumerated() { n[k] ^= Ardop.mul(c, Ardop.exp[r]) }; g = n }
        var bb = [0, 0, 0, 0]; for x in d.reversed() + [UInt8](repeating: 0, count: 239) { let f = Int(x) ^ bb[3]; bb = [Ardop.mul(g[0], f), bb[0] ^ Ardop.mul(g[1], f), bb[1] ^ Ardop.mul(g[2], f), bb[2] ^ Ardop.mul(g[3], f)] }
        let w = d + bb.map { UInt8($0) }, head = Ardop.heads.first { $0.kind == kind }!.tones, tones = head + w.flatMap { x in (0..<4).map { Int(x >> UInt8(6 - 2 * $0) & 3) } }
        var x = [Float](repeating: 0, count: 4000 + Int.random(in: 0..<160)), p = 0.0
        for k in 0..<1920 { x.append(Float((sin(2 * .pi * (1475 + off) * Double(k) / FS) + (k / 160 % 2 == 0 ? 1 : -1) * sin(2 * .pi * (1525 + off) * Double(k) / FS)) * 0.5)) }
        for t in tones { for _ in 0..<160 { p += 2 * .pi * (1425 + off + 50 * Double(t)) / FS; x.append(Float(sin(p))) } }
        x += [Float](repeating: 0, count: 4000); let s = pow(10, -snr / 20) * (4000.0 / 3000).squareRoot() / 2.0.squareRoot(); return x.map { ($0 + Float(gauss() * s)) * 0.2 }
    }

    /// Two Inmarsat-C frames with a safety message in two pieces, raw at 48 kHz. `snr` is Es/N0.
    static func stdc(snr: Double, off: Double, shaped: Bool) -> ([Float], [Float]) {
        func packet(_ b: [UInt8]) -> [UInt8] { let c = StdC.check(b[...]); return b + [c.0, c.1] }
        func frame(_ body: [UInt8]) -> [Float] {
            var b = body + [UInt8](repeating: 0, count: 640 - body.count); for (k, v) in StdC.veil.enumerated() where v { for j in 0..<4 { b[4 * k + j] = ~b[4 * k + j] } }
            let bits = b.flatMap { x in (0..<8).map { x >> UInt8($0) & 1 } }; var r = 0, c: [Float] = []
            for v in bits { r = (r << 1 | Int(v)) & 127; c.append((r & 0x6D).nonzeroBitCount & 1 == 1 ? 1 : -1); c.append((r & 0x4F).nonzeroBitCount & 1 == 1 ? 1 : -1) }
            var rows = [[Float]](repeating: [], count: 64); for n in 0..<64 { let f = n * 23 % 64; rows[f] = [StdC.word[f], StdC.word[f]] + (0..<160).map { c[64 * $0 + n] } }; return rows.flatMap { $0 }
        }
        let board = packet([0x7D, 1, 0, 9, 0, 0, 0x20, 0xC0 | 44, 0xE0, 0, 0, 0]), t = Array("NAVAREA III 0123/26 CENTRAL MEDITERRANEAN DERELICT VESSEL ADRIFT 36-10N 015-20E.".utf8)
        func piece(_ n: UInt8, _ s: ArraySlice<UInt8>) -> [UInt8] { let b = [0xB1, UInt8(8 + 4 + s.count), 0x31, 0x20, 0x12, 0x34, n, 0, 0, 3, 0, 0] + s; return packet(b) }
        let one = piece(1, t[..<40]), two = piece(2, t[40...]), cut = packet([0xBD, UInt8(2 + 30)] + two[..<30]), rest = packet([0xBE, UInt8(2 + two.count - 30)] + two[30...])
        let bits = (0..<3000).map { _ in Bool.random() ? Float(1) : -1 } + frame(board + one + cut) + frame(board + rest) + (0..<200).map { _ in Float(1) }
        var x = [Float](repeating: 0, count: bits.count * 40 + 200); if shaped { for (k, v) in bits.enumerated() { x[40 * k + 100] = v * 40 } } else { for (k, v) in bits.enumerated() { for j in 0..<40 { x[40 * k + j] = v } } }
        if shaped { x = Fir(Fir.rrc(0.6, sps: 40)).push(x) }
        var i = x, q = x; let s = (40 / pow(10, snr / 10) / 2).squareRoot()
        for k in x.indices { let a = 2 * .pi * off * Double(k) / 48000 + 1; i[k] = Float((Double(x[k]) * cos(a) + gauss() * s) * 0.05); q[k] = Float((Double(x[k]) * sin(a) + gauss() * s) * 0.05) }
        return (i, q)
    }
    static func edacs(_ site: Int, _ lcn: Int) -> [Double] {
        func word(_ m: Int) -> [UInt8] { let a = GenVhf.bits(m << 12 | Edacs.check(m), 40); return a + a.map { $0 ^ 1 } + a }
        let m = 0b111111010 << 19 | lcn << 12 | site, idle = 0x7123456, one = Edacs.word.map(Double.init) + (word(m) + word(idle)).map { $0 == 1 ? 1.0 : -1 }; return (0..<5).flatMap { _ in one }
    }

    /// What a stick would give: "rds" at 960 kHz with the station a quarter of the rate above the middle, "uat" from the invented aircraft.
    static func file(_ kind: String, _ path: String) {
        if kind == "uat" { try? Data(uat((0..<200).map { _ in small }, snr: 20, off: 10000)).write(to: URL(fileURLWithPath: path)); return }
        let (i, q) = GenTrunk.radio(snr: 30, seconds: 20, ppm: 30); var x = [Float](repeating: 0, count: 4 * i.count), y = x; for k in i.indices { x[4 * k] = 4 * i[k]; y[4 * k] = 4 * q[k] }
        let l = Fir.low(110_000, rate: 960_000, taps: 65); x = Fir(l).push(x); y = Fir(l).push(y); var out = [UInt8](); out.reserveCapacity(2 * x.count)
        for k in x.indices { let (u, v) = [(x[k], y[k]), (-y[k], x[k]), (-x[k], -y[k]), (y[k], -x[k])][k & 3]; for z in [u, v] { out.append(UInt8(max(0, min(255, 127.4 + 250 * z)))) } }
        try? Data(out).write(to: URL(fileURLWithPath: path))
    }
    static func bench(_ tries: Int) {
        if CommandLine.arguments.contains("-v") {
            print(feed(uat([small], snr: 30, off: 0)).1.map(\.text)); let d = Ardop(), x = ardop(0x32, "IU2VTP", "IK2ABC", snr: 30, off: 0); print(d.push(x, now: Double(x.count) / FS).map(\.text), Ardop.heads[2])
        }
        func row(_ name: String, _ all: [Double], _ one: @escaping (Double) -> Bool) {
            var r = name.padding(toLength: 14, withPad: " ", startingAt: 0)
            for s in all { let lock = NSLock(); var ok = 0; DispatchQueue.concurrentPerform(iterations: tries) { _ in if one(s) { lock.lock(); ok += 1; lock.unlock() } }; r += String(format: "%4.0f dB %3d%%  ", s, ok * 100 / tries) }
            print(r)
        }
        func read(_ i: [Float], _ q: [Float], _ want: String) -> Bool { let c = ChannelReader(); var got = false; c.onCall = { if $0.text.contains(want) { got = true } }; for a in stride(from: 0, to: i.count, by: 4800) { let e = min(i.count, a + 4800); c.push(Array(i[a..<e]), Array(q[a..<e])) }; return got }
        row("UAT", [20, 12, 10, 8, 6]) { feed(uat([small], snr: $0, off: 20000)).1.first?.text == "30ABCD · IU2VTP · 3500 ft · 100 kn 000° · 45.5000, 9.2500" }
        for (n, k, a, b, want) in [("ARDOP call", UInt8(0x32), "IU2VTP", "IK2ABC", "IU2VTP → IK2ABC · chiamata"), ("ARDOP ident", 0x30, "IU2VTP", "JN45", "IU2VTP JN45 · identificativo")] {
            row(n, [10, 0, -3, -6, -9]) { let d = Ardop(), x = ardop(k, a, b, snr: $0, off: Double.random(in: -150...150)); var t = 0.0, got = false; for a in stride(from: 0, to: x.count, by: 1600) { t += 0.2; if d.push(Array(x[a..<min(x.count, a + 1600)]), now: t).contains(where: { $0.text == want }) { got = true } }; return got }
        }
        for s in [false, true] { row("Inmarsat-C" + (s ? " rrc" : ""), [12, 6, 4, 3, 2]) { let (i, q) = stdc(snr: $0, off: 1234, shaped: s); return read(i, q, "NAVAREA III 0123/26 CENTRAL MEDITERRANEAN DERELICT VESSEL ADRIFT 36-10N 015-20E.") } }
        row("EDACS", [30, 15, 12, 9, 6]) { let (i, q) = GenVhf.iq(edacs(17, 5), baud: 9600, dev: 2400, snr: $0, off: 400, shape: false); return read(i, q, "Sito 17 · canale di controllo 5") }
    }
    /// False readings and computing time of the readers that listen to ordinary audio, and of UAT.
    static func noise(_ secs: Double) {
        let n = 10, l = NSLock(), names = ["MPT1327", "MSK144", "ARDOP"]; var t = [0.0, 0, 0], bad = 0
        DispatchQueue.concurrentPerform(iterations: n) { i in
            let a = Mpt1327(), b = Msk144(), c = Ardop()
            for j in 1...Int(secs / 2.5) {
                // half white, half with bursts of tones: the worst case for whoever looks for a rhythm
                let f = Double.random(in: 500...2500), x = (0..<20000).map { k in Float(0.1 * gauss() + (i & 1 == 0 && k / 800 % 3 == 0 ? 0.3 * sin(2 * .pi * f * Double(k) / FS) : 0)) }, now = Double(j) * 2.5
                for (k, r) in [{ a.push(x, now: now) }, { b.push(x, now: now) }, { c.push(x, now: now) }].enumerated() { let z = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), o = r(), e = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - z) / 1e9; l.lock(); t[k] += e; bad += o.count; for v in o { print("FALSE", v.mode, v.text) }; l.unlock() }
            }
        }
        print("audio noise \(Int(secs) * n) s: \(bad) false;", zip(names, t).map { String(format: "%@ %.1f ms", $0, $1 / secs / Double(n) * 1000) }.joined(separator: ", "), "per second")
        let z = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), (u, o) = feed((0..<Int(4 * Uat.rate)).map { _ in UInt8.random(in: 90...165) }); print("UAT noise 4 s: \(u.frames) false \(o.count),", String(format: "%.0f ms per second", Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - z) / 4e6))
    }
}
