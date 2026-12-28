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
        let lock = NSLock(), gate = DispatchSemaphore(value: 4); var good = 0
        DispatchQueue.concurrentPerform(iterations: files.count) { k in
            gate.wait(); defer { gate.signal() }
            let b = file(files[k], to: 960_000, usual: 250_000, shift: 240_000); var l: [String] = []
            guard let r = SensorReader(rate: 960_000) else { print("rtl_433 is missing"); return }
            r.onCall = { c in let t = c.mode + "  " + c.text; if !l.contains(t) { l.append(t) } }
            for a in stride(from: 0, to: b.count, by: 65536) { r.wait(); r.push(Array(b[a..<min(b.count, a + 65536)]), turned: true) }
            for _ in 0..<4 { r.wait(); r.push([UInt8](repeating: 127, count: 65536), turned: true) }
            r.finish()
            lock.lock(); if !l.isEmpty { good += 1 }; print((files[k] as NSString).lastPathComponent.prefix(44), "→", l.isEmpty ? "-" : l.prefix(3).joined(separator: " | ")); lock.unlock()
        }
        print("read \(good) of \(files.count)")
    }
}
