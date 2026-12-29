import Foundation
@testable import ModeCore

/// Meteor weather satellites. --lrpt FILE.wav…: raw stereo recordings (I and Q); --lrpt alone: invented passes in the three known shapes, at several strengths.
enum GenLrpt {
    struct Shape { var name: String, baud: Double, offset: Bool, diff: Bool, spread: Bool }
    static let shapes = [Shape(name: "N2: QPSK 72k", baud: 72000, offset: false, diff: false, spread: false), Shape(name: "N2-3/N2-4: OQPSK 72k", baud: 72000, offset: true, diff: true, spread: false),
                         Shape(name: "N2-3/N2-4: OQPSK 80k", baud: 80000, offset: true, diff: true, spread: true)]

    static func run(_ files: [String]) {
        for f in files {
            guard let (i, q, rate) = wav(f) else { print("cannot read", f); continue }
            read((f as NSString).lastPathComponent, i, q, rate, flip: args.contains("--flip"))
        }
        if files.isEmpty { bench() }
    }
    static func wav(_ f: String) -> ([Float], [Float], Double)? {
        guard let d = FileManager.default.contents(atPath: f), d.count > 100 else { return nil }
        let rate = Double(d[24..<28].enumerated().reduce(0) { $0 + Int($1.element) << (8 * $1.offset) }), b = [UInt8](d[44...]), n = b.count / 4
        let i = (0..<n).map { Float(Int16(bitPattern: UInt16(b[4 * $0]) | UInt16(b[4 * $0 + 1]) << 8)) / 32768 }, q = (0..<n).map { Float(Int16(bitPattern: UInt16(b[4 * $0 + 2]) | UInt16(b[4 * $0 + 3]) << 8)) / 32768 }
        return (i, q, rate)
    }
    /// The recording as the simulated stick sends it: 8 bit pairs at 960 kHz, a quarter of the rate above the centre.
    static func stick(_ f: String) -> [UInt8] {
        guard let (i, q, rate) = wav(f) else { return [] }; let top = i.reduce(0) { max($0, abs($1)) }
        var b = [UInt8](repeating: 127, count: i.count * 2); for k in i.indices { b[2 * k] = UInt8(max(0, min(255, i[k] / top * 110 + 127.4))); b[2 * k + 1] = UInt8(max(0, min(255, q[k] / top * 110 + 127.4))) }
        return GenWide.resample(b, from: rate, to: 960_000, shift: 240_000)
    }
    @discardableResult static func read(_ name: String, _ i: [Float], _ q: [Float], _ rate: Double, flip: Bool = false) -> Int {
        let r = LrptReader(rate: rate), t = Date(); var last = "", pics: [Int: RadioImage] = [:]; r.onCall = { last = $0.text + ($0.done ? " ■" : "") }; r.onImage = { pics[$0.id] = $0 }
        for a in stride(from: 0, to: i.count, by: 32768) { let e = min(i.count, a + 32768); r.push(Array(i[a..<e]), flip ? q[a..<e].map { -$0 } : Array(q[a..<e])) }
        r.finish(); print(String(format: "%@: %d frames, %@ | %@ | %.1f s of computing for %.1f s", name, r.count, r.shape, last, Date().timeIntervalSince(t), Double(i.count) / rate))
        if let o = opt("--out") { for p in pics.values { save(p, "\(o)/lrpt-\(p.id).\(p.color ? "ppm" : "pgm")") } }
        return r.count
    }
    static func save(_ p: RadioImage, _ f: String) { try? (Data("P\(p.color ? 6 : 5) \(p.width) \(p.height) 255\n".utf8) + Data(p.pixels)).write(to: URL(fileURLWithPath: f)) }

    // MARK: transmitter
    /// Strip of 14 squares compressed as on the satellite.
    static func squeeze(_ grey: (Int, Int) -> Float, quality: Int) -> [UInt8] {
        var bits: [UInt8] = [], last = 0; let t = Jpeg.table(quality), dc = Jpeg.codes(Jpeg.dcCount, Jpeg.dcValue), ac = Jpeg.codes(Jpeg.acCount, Jpeg.acValue)
        func put(_ v: Int, _ n: Int) { for k in stride(from: n - 1, through: 0, by: -1) { bits.append(UInt8(v >> k & 1)) } }
        func size(_ v: Int) -> Int { v == 0 ? 0 : Int.bitWidth - abs(v).leadingZeroBitCount }
        func value(_ v: Int, _ n: Int) { put(v > 0 ? v : v + (1 << n) - 1, n) }
        for s in 0..<14 {
            var c = [Int](repeating: 0, count: 64)
            for v in 0..<8 { for u in 0..<8 {
                var a: Float = 0; for y in 0..<8 { for x in 0..<8 { a += (grey(8 * s + x, y) - 128) * cos(Float(2 * x + 1) * Float(u) * .pi / 16) * cos(Float(2 * y + 1) * Float(v) * .pi / 16) } }
                let e = Float(0.5).squareRoot(), k: Float = (u == 0 ? e : 1) * (v == 0 ? e : 1) / 4; c[8 * v + u] = Int((a * k / t[8 * v + u]).rounded())
            } }
            let d = c[0] - last; last = c[0]; let n = size(d), h = dc.first { $0.value == n }!; put(h.code, h.bits); value(d, n); var zero = 0
            for k in 1..<64 {
                let v = c[Jpeg.zigzag[k]]; if v == 0 { zero += 1; continue }
                while zero > 15 { let h = ac.first { $0.value == 0xF0 }!; put(h.code, h.bits); zero -= 16 }
                let n = size(v), h = ac.first { $0.value == zero << 4 | n }!; put(h.code, h.bits); value(v, n); zero = 0
            }
            if zero > 0 { let h = ac.first { $0.value == 0 }!; put(h.code, h.bits) }
        }
        while bits.count % 8 != 0 { bits.append(1) }; return Bits.bytes(bits)
    }
    static func scene(_ ch: Int, _ x: Int, _ y: Int) -> Float { let r = hypot(Float(x) - 784, Float(y % 400) - 200); return r < 120 ? 230 : 90 + 50 * sin(Float(x) / 60 + Float(ch)) + 40 * cos(Float(y) / 23) }
    static func frames(lines: Int) -> [[UInt8]] {
        var stream: [UInt8] = [], starts: [Int] = [], seq = 0
        func pack(_ id: Int, _ ms: Int, _ d: [UInt8]) {
            starts.append(stream.count); let n = 8 + d.count - 1
            stream += [0x08, UInt8(id), 0xC0 | UInt8(seq >> 8 & 63), UInt8(seq & 255), UInt8(n >> 8), UInt8(n & 255), 0, 0, UInt8(ms >> 24), UInt8(ms >> 16 & 255), UInt8(ms >> 8 & 255), UInt8(ms & 255), 0, 0] + d; seq = (seq + 1) & 16383
        }
        for l in 0..<lines {
            let ms = 43_200_000 + Int((Double(l) * LrptPicture.period).rounded())
            for c in 0..<3 { for s in 0..<14 { pack(64 + c, ms, [UInt8(14 * s), 0, 0, 0xFF, 0xF0, 80] + squeeze({ x, y in scene(c, x + 112 * s, y + 8 * l) }, quality: 80)) } }
            pack(70, ms, [UInt8](repeating: 0, count: 12) + [0x40] + [UInt8](repeating: 0, count: 50))
        }
        let rs = parity(); var out: [[UInt8]] = []
        for (k, a) in stride(from: 0, to: stream.count - 882, by: 882).enumerated() {
            let p = starts.first { $0 >= a && $0 < a + 882 }.map { $0 - a } ?? 0x7FF
            var f: [UInt8] = [0x4E, 0x45, UInt8(k >> 16 & 255), UInt8(k >> 8 & 255), UInt8(k & 255), 0, 0, 0, UInt8(p >> 8), UInt8(p & 255)] + stream[a..<(a + 882)] + [UInt8](repeating: 0, count: 128)
            for i in 0..<4 { let w = rs((0..<223).map { f[4 * $0 + i] }); for (j, v) in w.enumerated() { f[892 + 4 * j + i] = v } }
            var s: UInt8 = 255; for j in 0..<1020 { var v: UInt8 = 0; for _ in 0..<8 { v = v << 1 | s & 1; s = s >> 1 | ((s >> 7 ^ s >> 5 ^ s >> 3 ^ s) & 1) << 7 }; f[j] ^= v; if j % 255 == 254 { s = 255 } }
            out.append([0x1A, 0xCF, 0xFC, 0x1D] + f)
        }
        return out
    }
    private static func parity() -> ([UInt8]) -> [UInt8] {
        var g: [UInt8] = [1]; for j in 0..<32 { let r = ReedSolomon.exp[(112 + j) * 11 % 255]; var n = g + [0]; for (k, c) in g.enumerated() { n[k + 1] ^= ReedSolomon.mul(c, r) }; g = n }
        return { d in var w = d + [UInt8](repeating: 0, count: 32); for i in 0..<223 where w[i] != 0 { let c = w[i]; for (k, v) in g.enumerated() { w[i + k] ^= ReedSolomon.mul(v, c) } }; return Array(w[223...]) }
    }
    /// One soft bit per coordinate, in the order in which they are sent.
    static func symbols(_ s: Shape, lines: Int) -> [Float] {
        var b = Bits.of(frames(lines: lines).flatMap { $0 }); if s.diff { var v: UInt8 = 0; for k in b.indices { v ^= b[k]; b[k] = v } }
        var c = LrptFrames.code(b); guard s.spread else { return c }
        // the message fills the last delay with nothing useful
        let step = 36 * 2048, n = c.count; var out = (0..<((n + 35 * step) / 72 * 72 + 72)).map { _ in Bool.random() ? Float(1) : -1 }
        for k in 0..<n { out[k + k % 36 * step] = c[k] }; c = []
        let mark: [Float] = (0..<8).map { 0x27 >> (7 - $0) & 1 == 1 ? 1 : -1 }
        for a in stride(from: 0, to: out.count, by: 72) { c += mark; c += out[a..<(a + 72)] }
        return c
    }
    static func signal(_ s: Shape, lines: Int, rate: Double, db: Double, error hz: Double, doppler: Double = 30) -> ([Float], [Float]) {
        let c = symbols(s, lines: lines), sps = rate / s.baud, n = Int(Double(c.count / 2) * sps) + 200, half = Int(6 * sps), parts = 256
        var i = [Float](repeating: 0, count: n + 2 * half), q = i
        let pulse = (0...parts).map { p in (0..<(2 * half)).map { k in LrptModem.rrc((Double(k - half) - Double(p) / Double(parts)) / sps) } }
        for k in c.indices { let t = (Double(k / 2) + (s.offset && k & 1 == 1 ? 0.5 : 0)) * sps, a = Int(t), h = pulse[Int((t - Double(a)) * Double(parts))]
            if k & 1 == 0 { for j in 0..<(2 * half) { i[a + j] += c[k] * h[j] } } else { for j in 0..<(2 * half) { q[a + j] += c[k] * h[j] } } }
        // `db` is Es/N0: energy of a symbol (2·sps with unit pulses) over the density of the noise
        let sigma = Float((2 * sps / pow(10, db / 10) / 2).squareRoot()); var g = SystemRandomNumberGenerator()
        for k in i.indices {
            let t = Double(k) / rate, p = 2 * Double.pi * (hz * t + doppler * t * t / 2).truncatingRemainder(dividingBy: 1), c = Float(cos(p)), d = Float(sin(p)), r = (-2 * log(Float.random(in: 1e-9..<1, using: &g))).squareRoot() * sigma, w = Float.random(in: 0..<(2 * .pi), using: &g)
            (i[k], q[k]) = (i[k] * c - q[k] * d + r * cos(w), i[k] * d + q[k] * c + r * sin(w))
        }
        return (i, q)
    }
    static func bench() {
        let low = Double(opt("--low") ?? "3")!, high = Double(opt("--high") ?? "12")!, lines = Int(opt("--lines") ?? "20")!; var jobs: [(Shape, Double)] = []
        for s in shapes where opt("--shape").map({ s.name.contains($0) }) ?? true { for d in stride(from: low, through: high, by: Double(opt("--step") ?? "3")!) { jobs.append((s, d)) } }
        let all = frames(lines: lines).count, lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: jobs.count) { k in
            let (s, d) = jobs[k], (i, q) = signal(s, lines: lines, rate: 240_000, db: d, error: 2300), n = read("\(s.name) Es/N0 \(Int(d)) dB", i, q, 240_000); lock.lock(); print("   →", s.name, Int(d), "dB:", n, "of", all); lock.unlock()
        }
        var g = SystemRandomNumberGenerator(); let w = { (0..<(240_000 * 60)).map { _ in Float.random(in: -1...1, using: &g) } }; read("noise alone", w(), w(), 240_000)
    }
}
