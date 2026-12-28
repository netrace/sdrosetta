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
        let (i, q) = loadIq(f), t0 = Date(), dv = ChannelReader(); var at = 0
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
