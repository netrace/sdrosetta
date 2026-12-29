import Foundation

/// VDL Mode 2 (136.6–136.975 MHz): aircraft and ground stations at 31500 bit/s, differential 8-phase, in short bursts protected by Reed-Solomon and by a CRC on every frame.
/// Needs the raw signal: an FM or AM radio throws the phase away. Protocol studied on dumpvdl2 by Tomasz Lemiech.
final class Vdl2 {
    let out = DigitalVoice.Out()
    private static let sps = 48000 / 10500.0
    /// Phase steps, in eighths of a turn, between the 16 symbols of the preamble.
    private static let steps: [Int] = { let p = [0, 3, -3, 1, 1, 2, 0, 4, -3, 4, -2, 3, 1, -2, -3, 0]; return (1..<16).map { (p[$0] - p[$0 - 1] + 16) % 8 } }()
    private static let turn: [(Float, Float)] = (0..<8).map { (cos(Float($0) * .pi / 4), sin(Float($0) * .pi / 4)) }
    private static let gray: [UInt8] = [0, 1, 3, 2, 6, 7, 5, 4]
    private let a: Fir, b: Fir
    private var re: [Float] = [], im: [Float] = [], base = 0, next = 0, serial = 0, last: (q: Float, at: Int)?
    init() { let t = Fir.low(7500, rate: 48000, taps: 41); a = Fir(t); b = Fir(t) }

    func push(_ i: [Float], _ q: [Float]) {
        re += a.push(i); im += b.push(q)
        let off = (0..<16).map { Int((Double($0) * Self.sps).rounded()) }, end = re.count - 90
        var p = max(0, next - base)
        scan: while p < end {
            var cr: Float = 0, ci: Float = 0, e: Float = 1e-12
            re.withUnsafeBufferPointer { r in im.withUnsafeBufferPointer { m in
                var x = r[p], y = m[p]; e += x * x + y * y
                for k in 1..<16 {
                    let u = r[p + off[k]], v = m[p + off[k]], (c, s) = Self.turn[Self.steps[k - 1]]; let a = u * x + v * y, b = v * x - u * y
                    cr += a * c + b * s; ci += b * c - a * s; x = u; y = v; e += u * u + v * v
                }
            } }
            let z = (cr * cr + ci * ci).squareRoot() / e
            if z > 0.7, z > last?.q ?? 0 { last = (z, base + p) }
            else if let l = last, base + p - l.at > 4 {
                switch burst(l.at - base) {
                case .wait: next = l.at; last = nil; break scan
                case .end(let n): p = max(p, l.at - base + n)
                }
                last = nil
            }
            p += 1; next = base + p
        }
        let drop = min(next, last?.at ?? next) - base - 32
        if drop > 24000 { re.removeFirst(drop); im.removeFirst(drop); base += drop }
        if re.count > 96000 { next = max(next, base + 48000) }
    }
    /// The signal between two samples (cubic).
    private func at(_ t: Double) -> (Float, Float) {
        let i = Int(t.rounded(.down)), f = Float(t - Double(i)); guard i >= 1, i + 2 < re.count else { return (0, 0) }
        func c(_ w: [Float]) -> Float { let a = w[i - 1], b = w[i], c = w[i + 1], d = w[i + 2]; return b + f / 2 * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a))) }
        return (c(re), c(im))
    }
    private enum Next { case wait, end(Int) }
    private func burst(_ p: Int) -> Next {
        // exact timing and frequency
        var best = (Float(-1), 0.0, Float(0))
        for k in -12...12 {
            let t = Double(p) + Double(k) / 8; var cr: Float = 0, ci: Float = 0, e: Float = 1e-12, w = at(t); e += w.0 * w.0 + w.1 * w.1
            for n in 1..<16 { let z = at(t + Double(n) * Self.sps), (c, s) = Self.turn[Self.steps[n - 1]], a = z.0 * w.0 + z.1 * w.1, b = z.1 * w.0 - z.0 * w.1; cr += a * c + b * s; ci += b * c - a * s; w = z; e += z.0 * z.0 + z.1 * z.1 }
            let q = (cr * cr + ci * ci).squareRoot() / e; if q > best.0 { best = (q, t, atan2(ci, cr)) }
        }
        var drift = best.2; let t0 = best.1 + 15 * Self.sps
        // the reference is an average of the symbols already read, turned to where the next one should be
        var ref = (Float(0), Float(0)), phase = 0
        for n in 0..<16 { let z = at(best.1 + Double(n) * Self.sps), k = -Self.steps[n..<15].reduce(0, +), r = -Float(15 - n) * drift + Float(k) * .pi / 4, (c, s) = (cos(r), sin(r)); ref.0 += z.0 * c + z.1 * s; ref.1 += z.1 * c - z.0 * s }
        var bits: [UInt8] = [], n = 0, reg: UInt32 = 0x6959
        func more(_ want: Int) -> Bool {
            while bits.count < want {
                n += 1; let t = t0 + Double(n) * Self.sps; guard Int(t) + 3 < re.count else { return false }
                let z = at(t), (c, s) = (cos(drift), sin(drift)); ref = (ref.0 * c - ref.1 * s, ref.1 * c + ref.0 * s)
                let u = z.0 * ref.0 + z.1 * ref.1, v = z.1 * ref.0 - z.0 * ref.1, g = atan2(v, u), k = (Int((g / (.pi / 4)).rounded()) + 8) % 8
                var err = g - Float(k) * .pi / 4; if err < -.pi { err += 2 * .pi }; drift += 0.01 * err
                let step = (k - phase + 8) % 8; phase = k; let w = Self.gray[step]
                for j in [2, 1, 0] { let f = (reg ^ reg >> 14) & 1; reg = reg >> 1 | f << 14; bits.append((w >> UInt8(j) & 1) ^ UInt8(f)) }
                let (rc, rs) = Self.turn[k]; ref = (ref.0 * 0.85 + z.0 * rc + z.1 * rs, ref.1 * 0.85 + z.1 * rc - z.0 * rs)
            }
            return true
        }
        let skip = Next.end(4); guard more(25) else { return .wait }
        guard let (len, clean) = Self.header(bits[0..<25]), len > 0, len <= (clean ? 0x3FFF : 0x1FFF) else { return skip }
        let bytes = (len + 7) / 8, rows = (bytes + 248) / 249, tail = bytes - 249 * (rows - 1), check = Self.parity(tail), fec = 6 * (rows - 1) + check
        guard fec > 0 else { return skip }
        guard more(25 + 8 * (bytes + fec)) else { return .wait }
        let d = (0..<(bytes + fec)).map { k in (0..<8).reduce(UInt8(0)) { $0 | bits[25 + 8 * k + $1] << UInt8($1) } }
        // written by columns: the last row is shorter
        var table = [[UInt8]](repeating: [UInt8](repeating: 0, count: 255), count: rows), k = 0, fixed = 0
        for c in 0..<249 { for r in 0..<rows where r < rows - 1 || c < tail { table[r][c] = d[k]; k += 1 } }
        for c in 0..<6 { for r in 0..<rows where r < rows - 1 || c < check { table[r][249 + c] = d[k]; k += 1 } }
        var stream: [UInt8] = []
        for r in 0..<rows {
            let have = r < rows - 1 ? 6 : check, size = r < rows - 1 ? 249 : tail
            if have > 0 { guard let f = ReedSolomon.vdl2.repair(&table[r], missing: 6 - have) else { return skip }; fixed += f }
            for c in 0..<size { for k in 0..<8 { stream.append(table[r][c] >> UInt8(k) & 1) } }
        }
        frames(Array(stream.prefix(len))); return .end(Int(Double(n + 15) * Self.sps))
    }
    static func parity(_ n: Int) -> Int { n < 3 ? 0 : n < 31 ? 2 : n < 68 ? 4 : 6 }
    /// 17 bits of length and 5 of check, after three reserved bits.
    private static let rows: [UInt32] = [0x001FFF0, 0x07E1FE8, 0x18E61E4, 0x1B6A662, 0x0D3CAA1]
    private static func syndrome(_ v: UInt32) -> Int { rows.reduce(0) { $0 << 1 | (v & $1).nonzeroBitCount & 1 } }
    static func header(_ b: ArraySlice<UInt8>) -> (Int, Bool)? {
        var v = b.reduce(UInt32(0)) { $0 << 1 | UInt32($1) } & 0x3FFFFF; let s = syndrome(v)
        if s != 0 { guard let k = (0..<22).first(where: { syndrome(1 << UInt32($0)) == s }) else { return nil }; v ^= 1 << UInt32(k) }
        v >>= 5; return ((0..<17).reduce(0) { $0 | Int(v >> UInt32(16 - $1) & 1) << $1 }, s == 0)
    }
    /// Frames between flags, with the zeros that follow five ones taken away.
    private func frames(_ b: [UInt8]) {
        var one = 0, f: [UInt8] = []
        for x in b {
            if x == 0, one == 5 { one = 0; continue }
            f.append(x)
            if x == 1 { one += 1; if one > 6 { return } } else { if one == 6 { f.removeLast(min(8, f.count)); if f.count >= 88, f.count % 8 == 0 { frame(f) }; f = [] }; one = 0 }
        }
    }
    private func frame(_ b: [UInt8]) {
        let d = stride(from: 0, to: b.count, by: 8).map { k in (0..<8).reduce(UInt8(0)) { $0 | b[k + $1] << UInt8($1) } }
        guard let c = Self.crc(d) else { return }; out.beat?("VDL2")
        func who(_ a: Int) -> (Int, Int, Int) {       // 28 bits, the first transmitted is the highest
            let v = (0..<4).reduce(0) { r, k in (1..<8).reduce(r) { $0 << 1 | Int(d[a + k] >> UInt8($1) & 1) } }; return (v & 0xFFFFFF, v >> 24 & 7, v >> 27)
        }
        let to = who(0), from = who(4), plane = from.1 == 1 ? from : to, hex = String(format: "%06X", plane.0)
        func name(_ a: (Int, Int, Int)) -> String { a.1 == 7 ? "tutti" : a.1 == 1 ? String(format: "%06X", a.0) : String(format: "terra %06X", a.0) }
        let path = name(from) + " → " + name(to), body = Array(d[9..<(d.count - 2)]); _ = c
        if d[8] & 1 == 0 {
            if body.count > 3, body[0] == 255, body[1] == 255, body[2] == 1 { say(hex, Self.acars(Array(body[2...]).map { $0 & 127 }, down: from.1 == 1), path) }
            else if body.count > 3 { say(hex, "rete ATN, \(body.count) byte", path) }
        } else if d[8] & 0xEF == 0xAF, let t = Self.link(body) { say(hex, t, path) }      // XID: who I am, where I go, where the station is
    }
    private func say(_ hex: String, _ t: String, _ path: String) { serial += 1; out.emit?(DigitalCall(mode: "VDL2", key: "vdl2-\(serial)", text: t, detail: path, done: true)) }
    static func crc(_ d: [UInt8]) -> UInt16? { let c = d.reduce(UInt16(0xFFFF)) { c, b in (0..<8).reduce(c ^ UInt16(b)) { r, _ in r & 1 == 1 ? r >> 1 ^ 0x8408 : r >> 1 } }; return c == 0xF0B8 ? c : nil }
    /// An ACARS message, from its first byte.
    static func acars(_ c: [UInt8], down: Bool) -> String {
        guard c.count > 13 else { return "ACARS" }
        let s = { (r: ArraySlice<UInt8>) in String(decoding: r.map { $0 < 32 || $0 == 127 ? 32 : $0 }, as: UTF8.self).split(separator: " ").joined(separator: " ") }
        let reg = s(c[2..<9]).trimmingCharacters(in: CharacterSet(charactersIn: ". ")), label = c[11] == 127 ? "_d" : s(c[10..<12])
        var body: ArraySlice<UInt8> = [], flight = "", more = false
        if c.count > 14, c[13] == 2 { body = c[14...]; if let e = body.firstIndex(where: { $0 == 3 || $0 == 23 }) { more = c[e] == 23; body = body[..<e] } }
        if down, body.count >= 10 { flight = s(body.dropFirst(4).prefix(6)); body = body.dropFirst(10) }
        let what = HfdlLog.labels[label].map { "\(label) \($0)" } ?? label, t = s(body)
        return [reg, flight, what, t + (more ? " …" : "")].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    /// What the parameters of a link message say in clear.
    static func link(_ b: [UInt8]) -> String? {
        guard b.first == 0x82 else { return nil }; var p = 1, t: [String] = []
        while p + 3 <= b.count {
            let group = b[p], n = Int(b[p + 1]) << 8 | Int(b[p + 2]); p += 3; let end = p + n; guard end <= b.count else { break }
            while p + 2 <= end {
                let id = b[p], m = Int(b[p + 1]), v = Array(b[min(b.count, p + 2)..<min(end, p + 2 + m)]); p += 2 + m; guard p <= end, m > 0, group == 0xF0 else { break }
                func place(_ k: Int) -> String { func s(_ x: Int) -> Double { Double(x > 2047 ? x - 4096 : x) / 10 }; return String(format: "%.1f, %.1f", s(Int(v[k]) << 4 | Int(v[k + 1]) >> 4), s(Int(v[k + 1] & 15) << 8 | Int(v[k + 2]))) }
                func text(_ a: [UInt8]) -> String? { a.allSatisfy { (48...57).contains($0) || (65...90).contains($0) } ? String(decoding: a, as: UTF8.self) : nil }
                switch id {
                case 0x83: if v.count == 4, let s = text(v) { t.append("destinazione \(s)") }
                case 0x84: if v.count >= 3 { t.append("posizione " + place(0) + (v.count > 3 ? " · \(Int(v[3]) * 1000) ft" : "")) }
                case 0xC1, 0xC3: if v.count % 4 == 0, let s = text(v) { t.append((id == 0xC1 ? "aeroporti " : "aeroporto ") + stride(from: 0, to: v.count, by: 4).map { k in String(s.dropFirst(k).prefix(4)) }.joined(separator: " ")) }
                case 0xC8: if v.count >= 3 { t.append("stazione a " + place(0)) }
                default: break
                }
            }
            p = end
        }
        return t.isEmpty ? nil : t.joined(separator: " · ")
    }
}
