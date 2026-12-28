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
