import Foundation
import Accelerate
import CommonCrypto

/// LoRa: chirps 125 or 250 kHz wide, spreading factors 7 to 12, around the tuned frequency. Header, parity and CRC are checked before showing anything.
/// Bit order and whitening as described by gr-lora_sdr (EPFL, GPL-3) and by the papers it is based on.
final class LoraReader {
    var onCall: ((DigitalCall) -> Void)?
    private let half: LoraHalf, shape: LoraNarrow
    private var wide: [LoraFinder], tight: [LoraFinder]; private let queue = DispatchQueue(label: "lora", qos: .userInitiated), lock = NSLock(); private var waiting = 0, turn = 0
    /// `rate`: 960 kHz from the stick. `kHz`: tuned frequency, to know how fast the two clocks drift apart.
    init(rate: Double, kHz: Double) {
        half = LoraHalf(rate: rate); shape = LoraNarrow()
        wide = (7...12).map { LoraFinder(sf: $0, width: 250_000, carrier: kHz * 1000) }; tight = (7...12).map { LoraFinder(sf: $0, width: 125_000, carrier: kHz * 1000) }
        for f in wide + tight { f.onFrame = { [weak self] in self?.got($0) } }
    }
    private func got(_ f: LoraFrame) { let c = f.call(); lock.lock(); defer { lock.unlock() }; onCall?(c) }
    /// 8 bit pairs; `turned`: the tuned frequency is a quarter of the rate above the centre.
    func push(_ d: [UInt8], turned: Bool) {
        lock.lock(); let late = waiting > 12; if !late { waiting += 1 }; lock.unlock(); guard !late else { return }
        queue.async { [self] in
            let n = d.count / 2; var i = [Float](repeating: 0, count: n), q = i
            for k in 0..<n {
                let u = Float(d[2 * k]) - 127.4, v = Float(d[2 * k + 1]) - 127.4
                switch turned ? (turn + k) & 3 : 0 { case 0: i[k] = u; q[k] = v; case 1: i[k] = v; q[k] = -u; case 2: i[k] = -u; q[k] = -v; default: i[k] = -v; q[k] = u }
            }
            turn = (turn + n) & 3; feed(i, q); lock.lock(); waiting -= 1; lock.unlock()
        }
    }
    func finish() { queue.sync {} }
    private func feed(_ i: [Float], _ q: [Float]) {
        let (a, b) = half.push(i, q); guard !a.isEmpty else { return }; let (c, d) = shape.push(a, b), all = wide + tight
        DispatchQueue.concurrentPerform(iterations: all.count) { k in k < wide.count ? all[k].push(a, b) : all[k].push(c, d) }
    }
}
/// Any rate → 500 kHz.
final class LoraHalf {
    private let step: Double, a: Fir, b: Fir; private var i: [Float] = [0, 0], q: [Float] = [0, 0], pos = 1.0
    init(rate: Double) { step = rate / 500_000; let t = Fir.low(150_000, rate: rate, taps: 25); a = Fir(t); b = Fir(t) }
    func push(_ x: [Float], _ y: [Float]) -> ([Float], [Float]) {
        i += a.push(x); q += b.push(y); var u: [Float] = [], v: [Float] = []; u.reserveCapacity(Int(Double(x.count) / step) + 2); v.reserveCapacity(u.capacity)
        func at(_ s: UnsafeBufferPointer<Float>, _ k: Int, _ t: Float) -> Float {
            let a = s[k - 1], b = s[k], c = s[k + 1], d = s[k + 2], p: Float = (c - a) / 2, q: Float = a - 2.5 * b + 2 * c - d / 2, r: Float = (d - a) / 2 + 1.5 * (b - c); return ((r * t + q) * t + p) * t + b
        }
        i.withUnsafeBufferPointer { s in q.withUnsafeBufferPointer { w in while Int(pos) + 2 < s.count { let k = Int(pos), t = Float(pos - Double(k)); u.append(at(s, k, t)); v.append(at(w, k, t)); pos += step } } }
        let k = Int(pos) - 1; if k > 0 { i.removeFirst(k); q.removeFirst(k); pos -= Double(k) }
        return (u, v)
    }
}
/// 500 → 250 kHz, for the chirps of 125.
final class LoraNarrow {
    private let taps = Fir.low(75_000, rate: 500_000, taps: 31); private var i: [Float] = [], q: [Float] = []
    func push(_ x: [Float], _ y: [Float]) -> ([Float], [Float]) {
        i += x; q += y; guard i.count >= taps.count + 1 else { return ([], []) }
        let m = (i.count - taps.count) / 2 + 1; var a = [Float](repeating: 0, count: m), b = a
        vDSP_desamp(i, 2, taps, &a, vDSP_Length(m), vDSP_Length(taps.count)); vDSP_desamp(q, 2, taps, &b, vDSP_Length(m), vDSP_Length(taps.count)); i.removeFirst(2 * m); q.removeFirst(2 * m); return (a, b)
    }
}

struct LoraFrame {
    var sf: Int, width: Int, sync: Int, data: [UInt8], crc: Bool
    /// The channel that every Meshtastic device has when it leaves the shop: its key is published by the project.
    private static let open: [UInt8] = [0xD4, 0xF1, 0xBB, 0x3A, 0x20, 0x29, 0x07, 0x59, 0xF0, 0xBC, 0xFF, 0xAB, 0xCF, 0x4E, 0x69, 0x01]
    private var form: String { "SF\(sf) · \(width / 1000) kHz" }
    private static func le(_ d: ArraySlice<UInt8>) -> UInt64 { d.reversed().reduce(0) { $0 << 8 | UInt64($1) } }
    private static func text(_ d: [UInt8]) -> String? { guard !d.isEmpty, let s = String(bytes: d, encoding: .utf8), s.unicodeScalars.allSatisfy({ $0.value >= 32 || $0.value == 10 || $0.value == 13 }) else { return nil }; return s.replacingOccurrences(of: "\n", with: " ") }
    func call() -> DigitalCall {
        if sync == 0x2B, data.count > 16 { return mesh() }
        if data.count > 3, data[0] == 0x3C, data[1] == 0xFF, data[2] == 1, let t = Self.text(Array(data[3...])), let g = t.firstIndex(of: ">") {
            let from = String(t[..<g]); return DigitalCall(mode: "LoRa APRS", key: "lora\(UUID())", from: from, text: t, detail: form, done: true)
        }
        if sync == 0x34, data.count >= 12 {
            let type = Int(data[0] >> 5), hex = { (r: Range<Int>) in data[r].reversed().map { String(format: "%02X", $0) }.joined() }
            if type == 0, data.count == 23 { return DigitalCall(mode: "LoRaWAN", key: "lora\(UUID())", text: "richiesta di accesso · \(hex(9..<17))", detail: form, done: true) }
            if (2...5).contains(type) { return DigitalCall(mode: "LoRaWAN", key: "lora\(UUID())", text: "dispositivo \(hex(1..<5)) · " + (type & 1 == 0 ? "dal dispositivo" : "dalla rete") + " · \(data.count) byte · cifrato", detail: form, done: true) }
        }
        return DigitalCall(mode: "LoRa", key: "lora\(UUID())", text: Self.text(data) ?? data.prefix(48).map { String(format: "%02X", $0) }.joined(separator: " "), detail: form, done: true)
    }
    private func mesh() -> DigitalCall {
        let to = UInt32(Self.le(data[0..<4])), from = UInt32(Self.le(data[4..<8])), name = { (v: UInt32) in v == .max ? "tutti" : String(format: "!%08x", v) }
        var c = DigitalCall(mode: "Meshtastic", key: "mesh\(from)-\(Self.le(data[8..<12]))", to: name(to), text: "\(name(from)) → \(name(to))", detail: form, done: true)
        let plain = Self.turn(Array(data[16...]), id: Array(data[8..<12]), from: Array(data[4..<8])), f = Self.fields(plain)
        guard let f, let port = f.first(where: { $0.0 == 1 })?.1, port > 0, port < 512, let load = f.first(where: { $0.0 == 2 })?.2 else { c.text += " · cifrato"; return c }
        switch port {
        case 1: if let t = Self.text(load) { c.text += " · " + t }
        case 3: if let p = Self.fields(load), let a = p.first(where: { $0.0 == 1 })?.1, let o = p.first(where: { $0.0 == 2 })?.1 { c.text += String(format: " · %.4f, %.4f", Double(Int32(truncatingIfNeeded: a)) / 1e7, Double(Int32(truncatingIfNeeded: o)) / 1e7) } else { c.text += " · posizione" }
        case 4: let u = Self.fields(load) ?? []; c.text += " · " + [2, 3].compactMap { n in u.first { $0.0 == n }.flatMap { Self.text($0.2) } }.joined(separator: " · ")
        case 67: c.text += " · telemetria"
        default: c.text += " · tipo \(port)"
        }
        return c
    }
    static func turn(_ d: [UInt8], id: [UInt8], from: [UInt8]) -> [UInt8] {
        let iv = id + [0, 0, 0, 0] + from + [0, 0, 0, 0]; var c: CCCryptorRef?, o = [UInt8](repeating: 0, count: d.count), n = 0
        guard CCCryptorCreateWithMode(CCOperation(kCCEncrypt), CCMode(kCCModeCTR), CCAlgorithm(kCCAlgorithmAES), CCPadding(ccNoPadding), iv, open, 16, nil, 0, 0, CCModeOptions(kCCModeOptionCTR_BE), &c) == 0 else { return [] }
        CCCryptorUpdate(c, d, d.count, &o, o.count, &n); CCCryptorRelease(c); return o
    }
    /// Protocol Buffers: number, value, bytes. Nil if it does not add up to the end.
    static func fields(_ d: [UInt8]) -> [(Int, UInt64, [UInt8])]? {
        var p = 0, o: [(Int, UInt64, [UInt8])] = []
        func num() -> UInt64? { var v: UInt64 = 0, s: UInt64 = 0; while p < d.count, s < 64 { let b = d[p]; p += 1; v |= UInt64(b & 127) << s; s += 7; if b < 128 { return v } }; return nil }
        while p < d.count {
            guard let t = num(), t >> 3 > 0, t >> 3 < 1000 else { return nil }; let n = Int(t >> 3)
            switch t & 7 {
            case 0: guard let v = num() else { return nil }; o.append((n, v, []))
            case 1, 5: let k = t & 7 == 1 ? 8 : 4; guard p + k <= d.count else { return nil }; o.append((n, le(d[p..<(p + k)]), [])); p += k
            case 2: guard let l = num(), l <= UInt64(d.count - p) else { return nil }; o.append((n, 0, Array(d[p..<(p + Int(l))]))); p += Int(l)
            default: return nil
            }
        }
        return o
    }
}

/// One spreading factor and one width, at two samples per chip.
final class LoraFinder {
    let sf: Int, n: Int, width: Int, carrier: Double; var onFrame: ((LoraFrame) -> Void)?
    private let setup: FFTSetup, log2n: vDSP_Length; private var up: DSPSplitComplex, work: DSPSplitComplex, room: [UnsafeMutablePointer<Float>] = []
    private var i: [Float] = [], q: [Float] = [], base = 0, at = 0, run = 0, seen: Double = 0
    private var m: Int { 2 * n }
    init(sf: Int, width: Int, carrier: Double) {
        self.sf = sf; self.width = width; self.carrier = carrier; n = 1 << sf; log2n = vDSP_Length(sf + 1); setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        let c = 2 * n; for _ in 0..<4 { room.append(.allocate(capacity: c)) }
        up = DSPSplitComplex(realp: room[0], imagp: room[1]); work = DSPSplitComplex(realp: room[2], imagp: room[3])
        for k in 0..<c { let t = Double(k) / 2, p = Double.pi * (t * t / Double(n) - t); up.realp[k] = Float(cos(p)); up.imagp[k] = Float(sin(p)) }
    }
    deinit { vDSP_destroy_fftsetup(setup); room.forEach { $0.deallocate() } }
    /// Tone of a symbol that starts at sample `s` (absolute): chip from −n/2 to n/2, and how much of the power it gathers.
    private func look(_ s: Double, down: Bool = false, turn: Double = 0) -> (bin: Double, share: Float, power: Float)? {
        let a = Int(s.rounded(.down)) - base, f = Float(s - s.rounded(.down)); guard a >= 0, a + m + 1 <= i.count else { return nil }
        for k in 0..<m {
            let x = i[a + k] + (i[a + k + 1] - i[a + k]) * f, y = q[a + k] + (q[a + k + 1] - q[a + k]) * f, c = up.realp[k], d = down ? up.imagp[k] : -up.imagp[k]
            work.realp[k] = x * c - y * d; work.imagp[k] = x * d + y * c
        }
        if turn != 0 { let w = -2 * Double.pi * turn / Double(m); for k in 0..<m { let c = Float(cos(w * Double(k))), d = Float(sin(w * Double(k))), x = work.realp[k], y = work.imagp[k]; work.realp[k] = x * c - y * d; work.imagp[k] = x * d + y * c } }
        vDSP_fft_zip(setup, &work, 1, log2n, FFTDirection(FFT_FORWARD))
        var p = [Float](repeating: 0, count: m); vDSP_zvmags(&work, 1, &p, 1, vDSP_Length(m)); var tot: Float = 0; vDSP_sve(p, 1, &tot, vDSP_Length(m))
        // the chirp folds over once: its tone is at k and at k − n
        var best: Float = 0, b = 0; for k in 0..<n { let v = p[k] + p[k + n]; if v > best { best = v; b = k } }
        let l = p[(b + n - 1) % n] + p[(b + n - 1) % n + n], r = p[(b + 1) % n] + p[(b + 1) % n + n], a1 = l.squareRoot(), b1 = best.squareRoot(), c1 = r.squareRoot()
        var v = Double(b) + Double(r > l ? c1 / (b1 + c1) : -a1 / (a1 + b1)); if v >= Double(n) / 2 { v -= Double(n) }
        return (v, best / max(tot, 1e-9), best)
    }
    private func wrap(_ v: Double) -> Double { v - Double(n) * (v / Double(n)).rounded() }
    func push(_ x: [Float], _ y: [Float]) {
        i += x; q += y
        while at + m + 1 <= base + i.count {
            guard let l = look(Double(at)) else { break }
            // pure noise spreads over every bin
            if l.share > 8 / Float(n) { run = run > 0 && abs(wrap(l.bin - seen)) < 1.6 ? run + 1 : 1; seen = l.bin } else { run = 0 }
            if run >= 5 {
                switch follow() { case .wait: trim(); return; case .no: run = 0; at += m; case .done(let e): run = 0; at = max(at + m, e) }
            } else { at += m }
        }
        trim()
    }
    private func trim() { let k = at - 8 * m - base; if k > 1 << 15 { i.removeFirst(k); q.removeFirst(k); base += k } }
    private enum End { case wait, no, done(Int) }
    private func follow() -> End {
        // lined up with the chirps of the preamble, forward to the two that go down
        var s = Double(at) - 2 * seen + Double(m), turned: (Double, Double)?
        for _ in 0..<28 {
            guard let u = look(s), let d = look(s, down: true) else { return .wait }
            if d.power > 1.5 * u.power { guard let e = look(s + Double(m), down: true) else { return .wait }; turned = e.power > d.power * 0.5 ? (s, abs(wrap(e.bin - d.bin)) < 3 ? (e.bin + d.bin) / 2 : d.bin) : nil; if turned == nil { return .no }; break }
            if abs(u.bin) < 1.5 { s -= 0.6 * u.bin }; s += Double(m)
        }
        guard let (t, d) = turned else { return .no }
        let off = d / 2, start = t + d, hz = off * Double(width) / Double(n), drift = hz / carrier; guard abs(off) < Double(n) / 4 else { return .no }
        // the preamble again, now that time and frequency are apart
        guard let a = look(start - Double(2 * m), turn: off), let b = look(start - Double(m), turn: off) else { return .no }
        let h = Int((a.bin / 8).rounded()) & (n / 8 - 1), l = Int((b.bin / 8).rounded()) & (n / 8 - 1); guard abs(a.bin / 8 - (a.bin / 8).rounded()) < 0.26, abs(b.bin / 8 - (b.bin / 8).rounded()) < 0.26, h < 16, l < 16, h + l > 0 else { return .no }
        let data = start + 2.25 * Double(m); var got: [Int] = [], slip = 0.0
        func symbol(_ k: Int, low: Bool) -> Int?? {
            while got.count <= k {
                guard let r = look(data + Double(got.count * m) * (1 - drift) - 2 * slip, turn: off) else { return .some(nil) }
                let v = r.bin, step = got.count < 8 || low ? 4.0 : 1, e = v - 1 - ((v - 1) / step).rounded() * step; slip += 0.15 * max(-0.5, min(0.5, e)); got.append((Int((v - 1).rounded()) + 2 * n) % n)
            }
            return got[k]
        }
        func block(_ from: Int, _ count: Int, _ bits: Int, low: Bool) -> [UInt8]?? {      // `count` symbols → `bits` words
            var w = [UInt8](repeating: 0, count: bits)
            for k in 0..<count {
                guard case .some(.some(let v)) = symbol(from + k, low: low) else { return .some(nil) }
                let r = bits < sf ? ((v + 2) / 4) % (n / 4) : v, g = r ^ r >> 1
                for j in 0..<bits { let row = ((k - j - 1) % bits + bits) % bits; w[row] = w[row] << 1 | UInt8(g >> (bits - 1 - j) & 1) }
            }
            return w
        }
        guard case .some(.some(let head)) = block(0, 8, sf - 2, low: false) else { return .wait }
        var nib = head.map { Self.fix($0, 4) }; guard nib.count >= 5 else { return .no }
        let a0 = Int(nib[0]), a1 = Int(nib[1]), a2 = Int(nib[2]), len = a0 << 4 | a1, hasCrc = a2 & 1 == 1, cr = a2 >> 1
        func p(_ v: Int) -> Int { v.nonzeroBitCount & 1 }
        let check = p(a0) << 4 | (p(a0 & 8) ^ p(a1 & 14) ^ p(a2 & 1)) << 3 | (p(a0 & 4) ^ p(a1 & 9) ^ p(a2 & 10)) << 2 | (p(a0 & 2) ^ p(a1 & 5) ^ p(a2 & 7)) << 1 | (p(a0 & 1) ^ p(a1 & 2) ^ p(a2 & 15))
        guard check == Int(nib[3] & 1) << 4 | Int(nib[4]), (1...4).contains(cr), len > 0 else { return .no }
        let low = Double(n) / Double(width) > 0.016, bits = low ? sf - 2 : sf, need = 2 * (len + (hasCrc ? 2 : 0)) + 5; var from = 8
        while nib.count < need { guard case .some(.some(let w)) = block(from, cr + 4, bits, low: low) else { return .wait }; nib += w.map { Self.fix($0, cr) }; from += cr + 4 }
        let end = Int(data) + from * m; nib.removeFirst(5); var out: [UInt8] = [], w: UInt8 = 0xFF
        for k in 0..<len { out.append((nib[2 * k + 1] << 4 | nib[2 * k]) ^ w); w = w << 1 | UInt8((w & 0xB8).nonzeroBitCount & 1) }
        if hasCrc {
            guard len > 2 else { return .done(end) }
            let c = Bits.ccitt(out[..<(len - 2)], start: 0) ^ UInt16(out[len - 1]) ^ UInt16(out[len - 2]) << 8, r = UInt16(nib[2 * len + 1] << 4 | nib[2 * len]) | UInt16(nib[2 * len + 3] << 4 | nib[2 * len + 2]) << 8
            guard c == r else { return .done(end) }
        }
        // without a CRC the header alone is a weak proof: shown only if it is one of the known kinds of network
        if hasCrc || [0x12, 0x34, 0x2B].contains(h << 4 | l) && len > 6 { onFrame?(LoraFrame(sf: sf, width: width, sync: h << 4 | l, data: out, crc: hasCrc)) }
        return .done(end)
    }
    /// Hamming word (first bit on top) → four bits.
    private static func fix(_ w: UInt8, _ cr: Int) -> UInt8 {
        let c = (0..<(cr + 4)).map { w >> UInt8(cr + 3 - $0) & 1 }; var v = c[3] << 3 | c[2] << 2 | c[1] << 1 | c[0]; guard cr >= 3 else { return v }
        if cr == 4, w.nonzeroBitCount & 1 == 0 { return v }
        switch (c[0] ^ c[1] ^ c[2] ^ c[4]) | (c[1] ^ c[2] ^ c[3] ^ c[5]) << 1 | (c[0] ^ c[1] ^ c[3] ^ c[6]) << 2 { case 5: v ^= 1; case 7: v ^= 2; case 3: v ^= 4; case 6: v ^= 8; default: break }
        return v
    }
}
