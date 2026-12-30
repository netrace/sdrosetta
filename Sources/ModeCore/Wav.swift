import Foundation

/// A WAV file (16, 24 or 32 bit, whole numbers or floating point) read a piece at a time, on any system.
public final class WavFile {
    public let rate: Double, channels: Int
    /// Frames in all.
    public let count: Int
    private let d: [UInt8], from: Int, wide: Int, real: Bool; private var at = 0
    public init(_ u: URL) throws {
        let d = [UInt8](try Data(contentsOf: u)); var i = 12, c = 0, r = 0.0, w = 0, f = false, a = 0, l = 0
        func n(_ i: Int, _ k: Int) -> Int { (0..<k).reduce(0) { $0 | Int(d[i + $1]) << (8 * $1) } }
        let ok = d.count > 44 && d[0..<4].elementsEqual("RIFF".utf8) && d[8..<12].elementsEqual("WAVE".utf8)
        while ok, i + 8 <= d.count {
            let k = String(decoding: d[i..<i + 4], as: UTF8.self), s = min(n(i + 4, 4), d.count - i - 8)
            if k == "fmt ", s >= 16 { let t = n(i + 8, 2), kind = t == 0xFFFE && s >= 26 ? n(i + 32, 2) : t; c = n(i + 10, 2); r = Double(n(i + 12, 4)); w = n(i + 22, 2) / 8; f = kind == 3; if kind != 1, kind != 3 { c = 0 } }
            if k == "data" { a = i + 8; l = s; break }
            i += 8 + s + s % 2
        }
        guard c > 0, r > 0, l > 0, f ? w == 4 : (2...4).contains(w) else { throw CocoaError(.fileReadCorruptFile) }
        self.d = d; from = a; wide = w; real = f; rate = r; channels = c; count = l / (w * c)
    }
    /// Interleaved, nil at the end.
    public func next(_ frames: Int) -> [Float]? {
        let n = min(frames, count - at); guard n > 0 else { return nil }
        let o = from + at * channels * wide; at += n
        return d.withUnsafeBytes { b in
            (0..<n * channels).map { k in
                let p = o + k * wide
                if real { return Float(bitPattern: UInt32(littleEndian: b.loadUnaligned(fromByteOffset: p, as: UInt32.self))) }
                var v: UInt32 = 0; for j in 0..<wide { v |= UInt32(b[p + j]) << (8 * (4 - wide + j)) }
                return Float(Int32(bitPattern: v)) / 2_147_483_648
            }
        }
    }
    /// 16 bits, one channel.
    public static func save(_ x: [Float], rate: Double, to u: URL) throws {
        var d = Data(); func put(_ v: Int, _ n: Int) { for k in 0..<n { d.append(UInt8(truncatingIfNeeded: v >> (8 * k))) } }
        d.append(contentsOf: "RIFF".utf8); put(36 + 2 * x.count, 4); d.append(contentsOf: "WAVEfmt ".utf8); put(16, 4); put(1, 2); put(1, 2); put(Int(rate), 4); put(Int(rate) * 2, 4); put(2, 2); put(16, 2)
        d.append(contentsOf: "data".utf8); put(2 * x.count, 4); for v in x { put(Int((max(-1, min(1, v)) * 32767).rounded()), 2) }
        try d.write(to: u)
    }
}
