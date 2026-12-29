import Foundation
@testable import ModeCore

/// Transmitter of appendix C (STANAG 4539), written from the text of the standard: octets → block code → interleaver → symbols → audio.
enum Gen110C {
    static func make(_ text: String, rate: Int, length: Int, fc: Double, opening: Bool = true) -> [Float] {
        let p = Mil110C.plan(rate, length)!, K = p.step == 0 ? p.size : p.size * 3 / 4
        var b = Array(text.utf8).flatMap { c in (0..<8).map { UInt8(c >> $0 & 1) } } + (0..<32).map { UInt8(0x4B65A5B2 >> (31 - $0) & 1) }; while b.count % K != 0 { b.append(0) }
        var sent: [UInt8] = []
        for o in stride(from: 0, to: b.count, by: K) {
            let d = Array(b[o..<o + K]); if p.step == 0 { sent += d; continue }
            var c: [UInt8] = []
            // T1 = x6+x4+x3+x+1, T2 = x6+x5+x4+x3+1; the newest bit is x6
            for k in 0..<K { func x(_ e: Int) -> UInt8 { d[(k + e) % K] }; let t1 = x(6) ^ x(4) ^ x(3) ^ x(1) ^ x(0), t2 = x(6) ^ x(5) ^ x(4) ^ x(3) ^ x(0); switch k % 3 { case 0: c += [t1, t2]; case 1: c.append(t1); default: c.append(t2) } }
            var w = [UInt8](repeating: 0, count: p.size); for n in 0..<p.size { w[n * p.step % p.size] = c[n] }; sent += w
        }
        let marks = Mil110C.marks(Mil110C.triple(rate, length)).map(Stanag.turn), pts = Mil110C.points(p.bits), scr = Mil110C.scramble(p.bits)
        var sym = (opening ? Mil110C.head.map(Stanag.turn) : []) + marks
        for f in 0..<sent.count / (256 * p.bits) {
            for m in 0..<256 { let v = (0..<p.bits).reduce(0) { $0 << 1 | Int(sent[(f * 256 + m) * p.bits + $1]) }; sym.append(p.bits < 4 ? pts[v] * Stanag.turn(scr[m]) : pts[v ^ scr[m]]) }
            let n = f % 72 + 1; sym += (0..<31).map { Stanag.turn(Mil110C.probe[$0 % 16] + (Mil110C.minus(n, rate, length) ? 4 : 0)) }; if n == 72 { sym += marks.dropFirst(31) }
        }
        return [Float](repeating: 0, count: 6000) + (0..<sym.count * 10 / 3).map { n in
            let u = Double(n) * 0.3; var z = C()
            for j in max(0, Int(u) - 8)...min(sym.count - 1, Int(u) + 8) { let t = u - Double(j), a = 0.35, d = 1 - 16 * a * a * t * t
                let h = abs(t) < 1e-6 ? 1 - a + 4 * a / .pi : abs(d) < 1e-6 ? 0.8 : (sin(.pi * t * (1 - a)) + 4 * a * t * cos(.pi * t * (1 + a))) / (.pi * t * d); z.re += sym[j].re * Float(h); z.im += sym[j].im * Float(h) }
            let a = 2 * Double.pi * fc * Double(n) / 8000; return 0.2 * (z.re * Float(cos(a)) - z.im * Float(sin(a)))
        } + [Float](repeating: 0, count: 12000)
    }
    static func read(_ x: [Float]) -> (text: String, detail: String) {
        let d = Mil110CReader(); var t = "", k = ""
        for i in stride(from: 0, to: x.count, by: 20000) { let c = Array(x[i..<min(x.count, i + 20000)]), o = d.push(c, now: Double(i + c.count) / 8000); if let r = o.reads.last { t = r.text }; if let h = o.hits.last { k = h.detail } }
        return (t, k)
    }
    /// Letters in place, following the slips of a lost letter.
    static func alike(_ t: String, _ m: String) -> Int {
        let a = Array(t), b = Array(m); var i = 0, j = 0, n = 0
        while i < a.count, j < b.count { if a[i] == b[j] { n += 1; i += 1; j += 1 } else if i + 1 < a.count, a[i + 1] == b[j] { i += 1 } else if j + 1 < b.count, a[i] == b[j + 1] { j += 1 } else { i += 1; j += 1 } }
        return n
    }
    /// Every speed and interleaver at several strengths (in 3 kHz), with an echo of 1.5 ms.
    static func bench() {
        let msg = String(repeating: "THE QUICK BROWN FOX JUMPS OVER THE LAZY DOG 0123456789 ", count: 40)
        let jobs = (1...6).flatMap { r in (1...6).compactMap { l in Mil110C.plan(r, l).map { (r, l, $0) } } }; var rows = [String](repeating: "", count: jobs.count); let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: jobs.count) { k in
            let (r, l, p) = jobs[k], x = make(msg, rate: r, length: l, fc: 1817, opening: k % 2 == 0); var row = "\(p.rate) × \(p.frames)".padding(toLength: 12, withPad: " ", startingAt: 0)
            for snr in [30.0, 24, 21, 18, 15, 12] {
                let power = x[6000..<x.count - 12000].reduce(0.0) { $0 + Double($1 * $1) } / Double(x.count - 18000), sg = (power * 4000 / 3000 / pow(10, snr / 10)).squareRoot()
                let y = x.indices.map { i in x[i] + (i > 12 ? 0.25 * x[i - 12] : 0) + Float(sg * (-2 * log(Double.random(in: 1e-12..<1))).squareRoot() * cos(2 * .pi * Double.random(in: 0..<1))) }
                let t = read(y).text; row += String(format: "  %2.0f dB %3d%%", snr, alike(t, msg) * 100 / msg.count)
            }
            lock.lock(); rows[k] = row; lock.unlock()
        }
        rows.forEach { print($0) }
    }
}
