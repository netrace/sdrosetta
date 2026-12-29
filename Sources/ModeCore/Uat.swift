import Foundation

/// UAT at 978 MHz (small aircraft in the United States): positions of the aircraft, and the weather sent by the ground stations. 1.041667 Mbit/s, read from 8 bit pairs at twice that rate.
final class Uat {
    static let rate = 2_083_334.0, sync: UInt64 = 0xE_ACDD_A4E2, mask: UInt64 = 0xF_FFFF_FFFF, long = ReedSolomon(n: 14, first: 120, skip: 1), short = ReedSolomon(n: 12, first: 120, skip: 1), ground = ReedSolomon(n: 20, first: 120, skip: 1)
    private struct Plane { var name = "", alt = "", speed = "", place = "", told = "", seen = 0.0 }
    private var planes: [Int: Plane] = [:], i: [Float] = [], q: [Float] = [], time = 0.0, told = Set<String>()
    private(set) var frames = 0
    /// Corrects a shortened word. Its missing beginning is zero, and a correction there means that the word was not one.
    static func repair(_ b: [UInt8], _ r: ReedSolomon) -> [UInt8]? {
        let gap = 255 - b.count; var w = [UInt8](repeating: 0, count: gap) + b
        guard r.repair(&w, missing: 0) != nil, !w[..<gap].contains(where: { $0 != 0 }) else { return nil }; return Array(w[gap..<(255 - r.n)])
    }
    func push(_ d: [UInt8]) -> [DigitalCall] {
        let n = d.count / 2, a = i.count; i += [Float](repeating: 0, count: n); q += [Float](repeating: 0, count: n)
        for k in 0..<n { i[a + k] = Float(d[2 * k]) - 127.4; q[a + k] = Float(d[2 * k + 1]) - 127.4 }
        time += Double(n) / Self.rate; var out: [DigitalCall] = [], reg: (UInt64, UInt64) = (0, 0), k = 0, seen = (0, 0); let stop = i.count - 2 * 4460
        guard stop > 0 else { return [] }
        /// Turn of the phase over one bit: the frequency.
        func turn(_ k: Int) -> Float { atan2(q[k + 2] * i[k] - i[k + 2] * q[k], i[k + 2] * i[k] + q[k + 2] * q[k]) }
        while k < stop + 72 {
            let one: UInt64 = q[k + 2] * i[k] - i[k + 2] * q[k] > 0 ? 1 : 0, r: UInt64, have: Int
            if k & 1 == 0 { reg.0 = (reg.0 << 1 | one) & Self.mask; r = reg.0; seen.0 += 1; have = seen.0 } else { reg.1 = (reg.1 << 1 | one) & Self.mask; r = reg.1; seen.1 += 1; have = seen.1 }
            let e = (r ^ Self.sync).nonzeroBitCount
            if have >= 36, e <= 3 || e >= 33 {
                let first = k - 70; var high: Float = 0, low: Float = 0, up = 0, down = 0
                for b in 0..<36 { let v = turn(first + 2 * b); if r >> UInt64(35 - b) & 1 == 1 { high += v; up += 1 } else { low += v; down += 1 } }
                let mid = (high / Float(max(1, up)) + low / Float(max(1, down))) / 2
                func bytes(_ m: Int) -> [UInt8] { (0..<m).map { y in (0..<8).reduce(UInt8(0)) { $0 << 1 | (turn(k + 2 + 2 * (8 * y + $1)) > mid ? 1 : 0) } } }
                if e <= 3 {
                    let b = bytes(48); if let f = Self.repair(b, Self.long), f[0] >> 3 != 0 { frames += 1; if let c = plane(f) { out.append(c) }; k += 2 * 384; reg = (0, 0); seen = (0, 0); continue }
                    if let f = Self.repair(Array(b[..<30]), Self.short), f[0] >> 3 == 0 { frames += 1; if let c = plane(f) { out.append(c) }; k += 2 * 240; reg = (0, 0); seen = (0, 0); continue }
                } else {
                    let b = bytes(552), f = (0..<6).map { n in Self.repair((0..<92).map { b[6 * $0 + n] }, Self.ground) }
                    if !f.contains(where: { $0 == nil }) { frames += 1; out += station(f.flatMap { $0! }); k += 2 * 4416; reg = (0, 0); seen = (0, 0); continue }
                }
            }
            k += 1
        }
        // a synchronisation cut by the end is found whole next time
        let gone = max(0, min(k, i.count) - 72) & ~1; i.removeFirst(gone); q.removeFirst(gone); planes = planes.filter { time - $0.value.seen < 300 }; return out
    }
    static func place(_ f: ArraySlice<UInt8>) -> (Double, Double) {
        let b = Bits.of(Array(f)); var la = Double(Bits.int(b[0..<23])) * 360 / 16777216, lo = Double(Bits.int(b[23..<47])) * 360 / 16777216
        if la > 90 { la -= 180 }; if lo > 180 { lo -= 360 }; return (la, lo)
    }
    func plane(_ f: [UInt8]) -> DigitalCall? {
        let id = Int(f[1]) << 16 | Int(f[2]) << 8 | Int(f[3]), kind = f[0] & 7; var p = planes[id << 3 | Int(kind)] ?? Plane(); p.seen = time
        let (la, lo) = Self.place(f[4..<10]); if f[11] & 15 != 0 || la != 0 || lo != 0 { p.place = String(format: "%.4f, %.4f", la, lo) }
        let alt = Int(f[10]) << 4 | Int(f[11] >> 4); if alt > 0 { p.alt = "\((alt - 1) * 25 - 1000) ft" }
        if f[12] >> 6 < 2 {
            let k = f[12] >> 6 == 1 ? 4.0 : 1, n = Int(f[12] & 31) << 6 | Int(f[13] >> 2), e = Int(f[13] & 3) << 9 | Int(f[14]) << 1 | Int(f[15] >> 7), v = Int(f[15] & 127) << 4 | Int(f[16] >> 4)
            if n & 1023 != 0, e & 1023 != 0 {
                let y = Double((n & 1023) - 1) * (n & 1024 != 0 ? -k : k), x = Double((e & 1023) - 1) * (e & 1024 != 0 ? -k : k), c = (atan2(x, y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
                p.speed = String(format: "%.0f kn %03.0f°", (x * x + y * y).squareRoot(), c) + (v & 511 > 1 ? String(format: " %+d ft/min", ((v & 511) - 1) * 64 * (v & 512 != 0 ? -1 : 1)) : "")
            }
        } else if f[12] >> 6 == 2 { p.speed = "a terra" }
        if f.count > 26, [1, 3].contains(f[0] >> 3) {
            let a = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ    "), w = [17, 19, 21].map { Int(f[$0]) << 8 | Int(f[$0 + 1]) }
            let s = String(w.enumerated().flatMap { n, v in (n == 0 ? [] : [a[v / 1600 % 40]]) + [a[v / 40 % 40], a[v % 40]] }).trimmingCharacters(in: .whitespaces); if !s.isEmpty { p.name = f[26] & 2 != 0 ? s : "squawk " + s }
        }
        // 2 and 3: aircraft seen by the radar and repeated from the ground; the others say their own address
        let t = [String(format: "%06X", id), p.name, p.alt, p.speed, p.place].filter { !$0.isEmpty }.joined(separator: " · ")
        defer { planes[id << 3 | Int(kind)] = p }; guard t != p.told else { return nil }; p.told = t
        return DigitalCall(mode: "UAT", key: "uat\(id).\(kind)", text: t, detail: kind == 2 || kind == 3 ? "ripetuto da terra" : kind == 4 ? "veicolo" : "")
    }
    /// Six bits a letter; 28 is a tab, followed by its length.
    static func letters(_ d: ArraySlice<UInt8>) -> String {
        let b = Bits.of(Array(d)), a = Array("\u{3}ABCDEFGHIJKLMNOPQRSTUVWXYZ\u{1A}\t\u{1E}\n| !\"#$%&'()*+,-./0123456789:;<=>?"); var s = "", tab = false
        for k in stride(from: 0, to: b.count - 5, by: 6) { let c = Bits.int(b[k..<(k + 6)]); if tab { s += String(repeating: " ", count: c); tab = false } else if c == 28 { tab = true } else { s.append(a[c]) } }
        return s
    }
    func station(_ f: [UInt8]) -> [DigitalCall] {
        let (la, lo) = Self.place(f[0..<6]), at = String(format: "%.4f, %.4f", la, lo); var out: [DigitalCall] = [], k = 8
        func say(_ key: String, _ text: String, _ detail: String) { if told.count > 3000 { told = [] }; guard told.insert(text).inserted else { return }; out.append(DigitalCall(mode: "UAT", key: "uat" + key, text: text, detail: detail)) }
        say("base" + at, at, "stazione a terra")
        while f[6] & 0x20 != 0, k + 2 <= 432 {
            let n = Int(f[k]) << 1 | Int(f[k + 1] >> 7), type = f[k + 1] & 15; if n == 0 && type == 0 || k + 2 + n > 432 { break }
            let d = f[(k + 2)..<(k + 2 + n)]; k += 2 + n; guard type == 0, n >= 6 else { continue }; let s = d.startIndex
            let product = Int(d[s] & 31) << 6 | Int(d[s + 1] >> 2), head = [4, 5, 5, 6][Int(d[s + 1] & 1) << 1 | Int(d[s + 2] >> 7)]
            guard product == 413 else { continue }      // the others are maps of rain and lightning
            for r in Self.letters(d[(s + head)...]).split(whereSeparator: { $0 == "\u{1E}" || $0 == "\u{3}" }) {
                let t = r.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "), w = t.split(separator: " "); guard w.count > 2 else { continue }
                say(w[0] + " " + w[1], t, "meteo per gli aerei")
            }
        }
        return out
    }
}
