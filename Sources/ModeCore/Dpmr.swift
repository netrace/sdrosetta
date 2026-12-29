import Foundation

/// dPMR (ETSI TS 102 658, and the licence-free dPMR446): 4800 bit/s in 6.25 kHz. The addresses come in halves with each voice frame.
final class Dpmr {
    let out = DigitalVoice.Out(); private var told: DigitalCall?, called: Int?, calling: Int?, last = -1_000_000, code = -1
    static let mix: [UInt8] = { var r = 0x1FF; return (0..<72).map { _ in let b = r & 1; r = r >> 1 | ((r >> 4 ^ r) & 1) << 8; return UInt8(b) } }()       // x⁹ + x⁵ + 1
    static let checks = [[0, 2, 4, 5], [0, 1, 3, 5, 6], [0, 1, 2, 4, 6, 7], [1, 3, 4, 7]]
    static func crc7(_ b: ArraySlice<UInt8>) -> Int { b.reduce(0) { c, x in (c << 1 & 0x7F) ^ ((c >> 6 & 1) != Int(x) ? 0x09 : 0) } }
    /// The 24 bits between one half and the other say the colour, 0…63: in every pair the second bit is one.
    static let colours: [Int] = [0x575F77, 0x577577, 0x57DD75, 0x57F775, 0x55577D, 0x557D7D, 0x55D57F, 0x55FF7F, 0x5F555F, 0x5F7F5F, 0x5FD75D, 0x5FFD5D, 0x5D5D55, 0x5D7755, 0x5DDF57, 0x5DF557,
        0x775DD7, 0x7777D7, 0x77DFD5, 0x77F5D5, 0x7555DD, 0x757FDD, 0x75D7DF, 0x75FDDF, 0x7F57FF, 0x7F7DFF, 0x7FD5FD, 0x7FFFFD, 0x7D5FF5, 0x7D75F5, 0x7DDDF7, 0x7DF7F7,
        0xD755F7, 0xD77FF7, 0xD7D7F5, 0xD7FDF5, 0xD55DFD, 0xD577FD, 0xD5DFFF, 0xD5F5FF, 0xDF5FDF, 0xDF75DF, 0xDFDDDD, 0xDFF7DD, 0xDD57D5, 0xDD7DD5, 0xDDD5D7, 0xDDFFD7]
    static func name(_ v: Int) -> String { var v = v, s = ""; for _ in 0..<7 { let d = v % 11; s = (d == 10 ? "*" : "\(d)") + s; v /= 11 }; return s }
    private func control(_ get: (Int) -> Float, _ at: Int) -> [UInt8]? {
        let s = (0..<36).flatMap { k -> [UInt8] in let v = Bits.soft(get(at + k)); return [v.0 > 0 ? 1 : 0, v.1 > 0 ? 1 : 0] }, d = zip(s, Self.mix).map { $0 ^ $1 }
        var o: [UInt8] = []
        for j in 0..<6 { var w = (0..<12).map { d[6 * $0 + j] }; guard Bits.hamming(&w, Array(0..<12), Self.checks) else { return nil }; o += w[..<8] }
        return Self.crc7(o[..<41]) == Bits.int(o[41..<48]) ? o : nil
    }
    func frame(_ get: (Int) -> Float, at: Int) {
        guard let a = control(get, 12), let b = control(get, 204) else { return }
        let n = Bits.int(a[0..<2]); guard n & 1 == 0, Bits.int(b[0..<2]) == n + 1, a[14..<23] == b[14..<23] else { return }
        if at - last > 48000 * 2 { close(); called = nil; calling = nil }; last = at; out.beat?("dPMR")
        let who = Bits.int(a[2..<14]) << 12 | Bits.int(b[2..<14]); if n == 0 { called = who } else { calling = who }
        let c = (0..<12).reduce(0) { let v = get(192 + $1); return $0 << 2 | (v < 0 ? 2 : 0) | 1 }; code = Self.colours.firstIndex(of: c) ?? code
        let mode = Bits.int(a[14..<17]), version = Bits.int(a[17..<19]), voice = [0, 1, 5].contains(mode)
        if voice, version != 3 {
            out.voice?([48, 84, 120, 156, 240, 276, 312, 348].map { i in VoiceFrame(kind: .half, bits: (i..<(i + 36)).flatMap { k -> [UInt8] in let v = Bits.soft(get(k)); return [v.0 > 0 ? 1 : 0, v.1 > 0 ? 1 : 0] }) }, "dPMR")
        }
        guard let called, let calling else { return }
        let f = Self.name(calling), t = Self.name(called)
        let x = DigitalCall(mode: "dPMR", key: "dpmr", from: f, to: t, text: (code < 0 ? "" : "CC \(code) · ") + "\(f) → \(t)", detail: (voice ? "voce" : "dati") + (version == 3 ? " · cifrato" : "") + (a[21] == 1 ? " · emergenza" : ""))
        if x != told { if told?.from != f || told?.to != t { close() }; told = x; out.emit?(x) }
    }
    private func close() { if var c = told { c.done = true; out.emit?(c); told = nil } }
}
