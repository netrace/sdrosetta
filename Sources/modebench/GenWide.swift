import Foundation
@testable import ModeCore

/// Recordings of 8 bit pairs taken with a stick, brought to the rate and to the offset at which the app receives.
/// --wide sensors|aircraft FILE…: the rate comes from the file name (…_1024k.cu8), else 250k (sensors) or 2000k (aircraft).
enum GenWide {
    static func file(_ p: String, to rate: Double, usual: Double, shift: Double) -> [UInt8] {
        guard let d = FileManager.default.contents(atPath: p) else { return [] }
        let b = [UInt8](d), name = (p as NSString).lastPathComponent
        var from = usual; if let r = name.range(of: #"\d+k(?=[_.])"#, options: .regularExpression), let v = Double(name[r].dropLast()), v >= 100 { from = v * 1000 }
        return resample(b, from: from, to: rate, shift: shift)
    }
    static func resample(_ b: [UInt8], from: Double, to: Double, shift: Double) -> [UInt8] {
        let n = b.count / 2, m = Int(Double(n - 1) * to / from); guard m > 0 else { return [] }
        var o = [UInt8](repeating: 127, count: m * 2); var s = SystemRandomNumberGenerator()
        for k in 0..<m {
            let t = Double(k) * from / to, i = min(n - 2, Int(t)), f = t - Double(i)
            let x = (Double(b[2 * i]) * (1 - f) + Double(b[2 * i + 2]) * f) - 127.4, y = (Double(b[2 * i + 1]) * (1 - f) + Double(b[2 * i + 3]) * f) - 127.4
            let p = 2 * Double.pi * (shift * Double(k) / to).truncatingRemainder(dividingBy: 1), c = cos(p), d = sin(p), r = Double(UInt8.random(in: 0...255, using: &s)) / 256
            o[2 * k] = UInt8(max(0, min(255, x * c - y * d + 127.4 + r))); o[2 * k + 1] = UInt8(max(0, min(255, x * d + y * c + 127.4 + r)))
        }
        return o
    }
    static func run(_ kind: String, _ files: [String]) {
        if kind == "aircraft" {
            // published example: 52.2572, 3.9194
            let t = ModeS(); for h in ["8D40621D58C386435CC412692AD6", "8D40621D58C382D690C8AC2863A7"] { print(t.read(Bits.bytes(GenVhf.hex(h)))?.text ?? "nothing") }
            for f in files {
                let r = ModeS(), b = file(f, to: 2_400_000, usual: 2_000_000, shift: 0), t = Date(); var n = 0
                for a in stride(from: 0, to: b.count, by: 65536) { for c in r.push(Array(b[a..<min(b.count, a + 65536)])) { n += 1; if n <= 25 { print("  ", c.text) } } }
                print(String(format: "%@: %d frames with a good check, %.2f s of computing for %.2f s", (f as NSString).lastPathComponent, r.frames, Date().timeIntervalSince(t), Double(b.count) / 4.8e6))
            }
            return
        }
        if kind == "lora", files.isEmpty { GenLora.bench(12); return }
        if kind == "lora" {
            for f in files {
                for off in stride(from: -400_000.0, through: 400_000, by: 50_000) { let b = file(f, to: 960_000, usual: 1_000_000, shift: 240_000 + off), t = Date(), r = LoraReader(rate: 960_000, kHz: 868_300); let name = (f as NSString).lastPathComponent
                r.onCall = { print("  ", name, Int(off / 1000), "kHz", $0.mode, $0.text, $0.detail) }
                for a in stride(from: 0, to: b.count, by: 65536) { r.push(Array(b[a..<min(b.count, a + 65536)]), turned: true); r.finish() }
                for _ in 0..<3 { r.push([UInt8](repeating: 127, count: 65536), turned: true) }; r.finish()
                if off == 0 { print(name, String(format: "%.2f s of computing for %.2f s", Date().timeIntervalSince(t), Double(b.count) / 1.92e6)) } }
            }
            return
        }
        let lock = NSLock(), gate = DispatchSemaphore(value: 4); var good = 0
        DispatchQueue.concurrentPerform(iterations: files.count) { k in
            gate.wait(); defer { gate.signal() }
            let b = file(files[k], to: 960_000, usual: 250_000, shift: 240_000); var l: [String] = []
            let narrow = kind == "narrow"; var tuner = Tuner(rate: 960_000)      // narrow: what a 48 kHz channel lets through
            guard let r = narrow ? SensorReader(rate: 48_000, wide: true) : SensorReader(rate: 960_000) else { print("rtl_433 is missing"); return }
            r.onCall = { c in let t = c.mode + "  " + c.text; if !l.contains(t) { l.append(t) } }
            for a in stride(from: 0, to: b.count, by: 65536) { r.wait(); let c = Array(b[a..<min(b.count, a + 65536)]); if narrow { let (i, q) = tuner.push(c); r.push(i.map { $0 / 128 }, q.map { $0 / 128 }) } else { r.push(c, turned: true) } }
            if narrow { for _ in 0..<4 { r.wait(); r.push([Float](repeating: 0, count: 12000), [Float](repeating: 0, count: 12000)) } } else { for _ in 0..<4 { r.wait(); r.push([UInt8](repeating: 127, count: 65536), turned: true) } }
            r.finish()
            lock.lock(); if !l.isEmpty { good += 1 }; print((files[k] as NSString).lastPathComponent.prefix(44), "→", l.isEmpty ? "-" : l.prefix(3).joined(separator: " | ")); lock.unlock()
        }
        print("read \(good) of \(files.count)")
    }
}

/// LoRa transmitter for the bench.
enum GenLora {
    static func nibbles(_ d: [UInt8], cr: Int) -> (head: [UInt8], body: [UInt8]) {
        let n = d.count, a = [n >> 4, n & 15, cr << 1 | 1], p = { (v: Int) in v.nonzeroBitCount & 1 }
        let c4 = p(a[0]), c3 = p(a[0] & 8) ^ p(a[1] & 14) ^ p(a[2] & 1), c2 = p(a[0] & 4) ^ p(a[1] & 9) ^ p(a[2] & 10), c1 = p(a[0] & 2) ^ p(a[1] & 5) ^ p(a[2] & 7), c0 = p(a[0] & 1) ^ p(a[1] & 2) ^ p(a[2] & 15)
        var w: UInt8 = 0xFF, b: [UInt8] = []; for x in d { let v = x ^ w; b += [v & 15, v >> 4]; w = w << 1 | UInt8((w & 0xB8).nonzeroBitCount & 1) }
        let c = Bits.ccitt(d[..<(n - 2)], start: 0) ^ UInt16(d[n - 1]) ^ UInt16(d[n - 2]) << 8; for s in [0, 4, 8, 12] { b.append(UInt8(c >> UInt16(s) & 15)) }
        return ([UInt8(a[0]), UInt8(a[1]), UInt8(a[2]), UInt8(c4), UInt8(c3 << 3 | c2 << 2 | c1 << 1 | c0)], b)
    }
    static func symbols(_ d: [UInt8], sf: Int, width: Int, cr: Int) -> [Int] {
        let (h, b) = nibbles(d, cr: cr); var nib = h + b, out: [Int] = []; let low = Double(1 << sf) / Double(width) > 0.016
        while !nib.isEmpty {
            let first = out.isEmpty, bits = first || low ? sf - 2 : sf, len = first ? 8 : cr + 4; var w = Array(nib.prefix(bits)); nib.removeFirst(min(bits, nib.count)); while w.count < bits { w.append(0) }
            let code = w.map { v -> [UInt8] in      // data from the lowest bit, then the parities
                let d0 = v & 1, d1 = v >> 1 & 1, d2 = v >> 2 & 1, d3 = v >> 3 & 1, x = [d0 ^ d1 ^ d2, d1 ^ d2 ^ d3, d0 ^ d1 ^ d3, d0 ^ d2 ^ d3]
                return len == 5 ? [d0, d1, d2, d3, d0 ^ d1 ^ d2 ^ d3] : Array(([d0, d1, d2, d3] + x).prefix(len))
            }
            for k in 0..<len {
                var g = 0; for j in 0..<bits { g = g << 1 | Int(code[((k - j - 1) % bits + bits) % bits][k]) }
                var v = g; var s = g >> 1; while s > 0 { v ^= s; s >>= 1 }      // inverse of the Gray code
                out.append(((bits < sf ? v * 4 : v) + 1) % (1 << sf))
            }
        }
        return out
    }
    /// 8 bit pairs at `rate`, `shift` Hz from the centre; `ppm`: error of the transmitter's clock at 868 MHz.
    static func signal(_ d: [UInt8], sf: Int, width: Int, cr: Int, sync: Int, rate: Double, shift: Double, ppm: Double, snr: Double) -> [UInt8] {
        let n = Double(1 << sf), w = Double(width) * (1 + ppm / 1e6), s = [0, 0, 0, 0, 0, 0, 0, 0, 8 * (sync >> 4), 8 * (sync & 15)], data = symbols(d, sf: sf, width: width, cr: cr)
        let all: [(Int, Bool, Double)] = s.map { ($0, false, 1) } + [(0, true, 1), (0, true, 1), (0, true, 0.25)] + data.map { ($0, false, 1) }
        var o: [UInt8] = [], p = 0.0, t = 0.0, k = 0, start = 0.0; let step = w / rate, noise = pow(10, -snr / 20) * (rate / Double(width) / 2).squareRoot(), a = 20.0, lead = Int(rate * 0.05)
        func put(_ on: Bool) { let r = (-2 * log(Double.random(in: 1e-12..<1))).squareRoot() * noise * a, z = Double.random(in: 0..<2 * .pi); for v in [(on ? cos(p) * a : 0) + r * cos(z), (on ? sin(p) * a : 0) + r * sin(z)] { o.append(UInt8(max(0, min(255, v + 127.5)))) } }
        for _ in 0..<lead { put(false) }
        while k < all.count {
            let (v, down, len) = all[k], c = t - start; if c >= n * len { start += n * len; k += 1; continue }
            let x = (c + Double(v)).truncatingRemainder(dividingBy: n) / n - 0.5; p += 2 * .pi * ((down ? -x : x) * w + shift + ppm * 868) / rate; p = p.truncatingRemainder(dividingBy: 2 * .pi); put(true); t += step
        }
        for _ in 0..<lead { put(false) }
        return o
    }
    static func varint(_ v: UInt64) -> [UInt8] { v < 128 ? [UInt8(v)] : [UInt8(v & 127) | 128] + varint(v >> 7) }
    static func mesh(_ t: String) -> [UInt8] {
        let id: [UInt8] = [1, 2, 3, 4], from: [UInt8] = [0x78, 0x56, 0x34, 0x12], load = [0x08, 1, 0x12] + varint(UInt64(t.utf8.count)) + Array(t.utf8)
        return [255, 255, 255, 255] + from + id + [0x63, 8, 0, 0] + LoraFrame.turn(load, id: id, from: from)
    }
    static func bench(_ tries: Int) {
        let lock = NSLock()
        for (sf, width, cr) in [(7, 125_000, 1), (8, 250_000, 4), (9, 125_000, 2), (11, 250_000, 1), (12, 125_000, 1)] {
            var row = "SF\(sf) \(width / 1000) kHz 4/\(cr + 4)".padding(toLength: 20, withPad: " ", startingAt: 0)
            let floor = [7: -7.5, 8: -10, 9: -12.5, 11: -17.5, 12: -20][sf]!
            for snr in [10, floor + 6, floor + 3, floor] {
                var ok = 0; let gate = DispatchSemaphore(value: 4)
                DispatchQueue.concurrentPerform(iterations: tries) { k in
                    gate.wait(); defer { gate.signal() }
                    let text = "Prova \(k) da IU2VTP", b = signal(mesh(text), sf: sf, width: width, cr: cr, sync: 0x2B, rate: 960_000, shift: 240_000, ppm: Double.random(in: -12...12), snr: snr)
                    let r = LoraReader(rate: 960_000, kHz: 868_000); var got = false; r.onCall = { if $0.text.hasSuffix(text) { got = true } }
                    for a in stride(from: 0, to: b.count, by: 65536) { r.push(Array(b[a..<min(b.count, a + 65536)]), turned: true); r.finish() }
                    lock.lock(); if got { ok += 1 }; lock.unlock()
                }
                row += String(format: "%6.1f dB %3d%%  ", snr, ok * 100 / tries)
            }
            print(row)
        }
        // noise only
        let r = LoraReader(rate: 960_000, kHz: 868_000); var bad = 0; r.onCall = { print("false:", $0.text); bad += 1 }; let t = Date()
        for _ in 0..<440 { r.push((0..<65536).map { _ in UInt8.random(in: 100...155) }, turned: true); r.finish() }; print(String(format: "noise 15 s: %d false, %.1f s", bad, Date().timeIntervalSince(t)))
    }
}

#if canImport(Network)
/// Pretends to be `rtl_tcp` with a stick: --rtltcp PORT [--air FILE.bin] [--fm FILE.s16|.adpcm…] [sensor FILE.cu8…]. What it sends depends on the frequency asked for.
import Network
enum FakeStick {
    static func fm(_ f: String) -> [UInt8] {      // a 48 kHz channel → 960 kHz, a quarter of the rate above the centre
        let (i, q) = loadIq(f), k = 20; var top: Float = 1e-6; for v in i { top = max(top, abs(v)) }
        var a = [Float](repeating: 0, count: i.count * k), b = a; for n in i.indices { a[n * k] = i[n] / top * Float(k) * 90; b[n * k] = q[n] / top * Float(k) * 90 }
        let t = Fir.low(18000, rate: 960_000, taps: 201); a = Fir(t).push(a); b = Fir(t).push(b); var o = [UInt8](); o.reserveCapacity(a.count * 2)
        for n in a.indices { let (x, y): (Float, Float); switch n & 3 { case 0: (x, y) = (a[n], b[n]); case 1: (x, y) = (-b[n], a[n]); case 2: (x, y) = (-a[n], -b[n]); default: (x, y) = (b[n], -a[n]) }; for v in [x, y] { o.append(UInt8(max(0, min(255, v + 127 + Float.random(in: 0...1))))) } }
        return o
    }
    static func serve(_ port: UInt16) {
        let sky = opt("--sky").map { GenLrpt.stick($0) } ?? []
        let same = opt("--raw").flatMap { FileManager.default.contents(atPath: $0) }.map { [UInt8]($0) }      // sent as it is, whatever the frequency
        let rest = { (d: [UInt8], sec: Double, rate: Double) in d + (0..<Int(sec * rate) * 2).map { _ in UInt8.random(in: 126...129) } }
        let air = opt("--air").map { rest(GenWide.file($0, to: 2_400_000, usual: 2_000_000, shift: 0), 0.5, 2.4e6) } ?? [], voice = opt("--fm").map { fm($0) } ?? []
        var ism: [UInt8] = []; for f in args.dropFirst() where f.hasSuffix(".cu8") { ism += rest(GenWide.file(f, to: 960_000, usual: 250_000, shift: 240_000), 0.5, 960_000) }
        ism += GenLora.signal(GenLora.mesh("Ciao dalla rete Meshtastic"), sf: 11, width: 250_000, cr: 1, sync: 0x2B, rate: 960_000, shift: 240_000, ppm: 3, snr: 5)
        let q = DispatchQueue(label: "stick"), l = try! NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!)
        l.newConnectionHandler = { c in
            var kHz = 0.0, rate = 960_000.0, at = 0, sent = 0.0; let t0 = Date(); c.start(queue: q); c.send(content: Data("RTL0".utf8) + Data([0, 0, 0, 5, 0, 0, 0, 29]), completion: .idempotent); print("client")
            func hear() { c.receive(minimumIncompleteLength: 5, maximumLength: 5) { d, _, end, e in guard let d, d.count == 5, !end, e == nil else { c.cancel(); return }; let v = d.dropFirst().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }; print("command", d.first!, v); if d.first == 1 { kHz = Double(v) / 1000; at = 0 }; if d.first == 2 { rate = Double(v); sent = Date().timeIntervalSince(t0) }; hear() } }
            func give() {
                let s = same ?? (kHz > 1_000_000 ? air : (137_000...138_000).contains(kHz) && !sky.isEmpty ? sky : (300_000...930_000).contains(kHz) && !(435_000...440_000).contains(kHz) ? ism : voice)
                if c.state != .ready && c.state != .preparing && c.state != .setup { return }
                while sent < Date().timeIntervalSince(t0) { var b = [UInt8](repeating: 127, count: 16384); if !s.isEmpty { for k in b.indices { b[k] = s[at]; at = (at + 1) % s.count } }; c.send(content: Data(b), completion: .idempotent); sent += 8192 / rate }
                q.asyncAfter(deadline: .now() + 0.02) { give() }
            }
            hear(); give()
        }
        l.start(queue: q); print("ready on \(port)"); dispatchMain()
    }
}
#endif
