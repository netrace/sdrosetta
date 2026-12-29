import Foundation

/// FM broadcasting from a 240 kHz wide channel: the sound, and the RDS data beside it (name of the station, text, time).
final class Broadcast {
    let out = DigitalVoice.Out(); private let fm = FmDiscriminator(rate: 240_000, half: 108_000), rds = Rds(), low = Fir(Fir.low(15000, rate: 240_000, taps: 121)); private var skip = 0, soft: Float = 0
    init() { rds.emit = { [weak self] in self?.out.emit?($0) } }
    /// Mono sound at 48 kHz, with the 50 µs of de-emphasis used everywhere but in America (there 75: a slightly brighter sound).
    func push(_ i: [Float], _ q: [Float]) -> [Float] {
        let m = fm.push(i, q); rds.push(m); let l = low.push(m); var y: [Float] = []; y.reserveCapacity(l.count / 5 + 1); var k = skip
        while k < l.count { soft += (l[k] / 75000 * 0.4 - soft) * 0.341; y.append(max(-1, min(1, soft))); k += 5 }
        skip = k - l.count; return y
    }
}

/// RDS (IEC 62106): 1187.5 bit/s on 57 kHz. Bits are differential, so neighbouring ones are compared and no carrier is needed.
final class Rds {
    var emit: ((DigitalCall) -> Void)?
    private struct Lane { var before = 0.0, reg: UInt64 = 0, high: UInt64 = 0 }
    private let rate = 20000.0, a = Fir(Fir.low(2400, rate: 240_000, taps: 241)), b = Fir(Fir.low(2400, rate: 240_000, taps: 241)), phases = 12
    private var turn = 0, skip = 0, i: [Float] = [0], q: [Float] = [0], base = 0, next: [Double], regs: [(UInt64, UInt64)], bits = 0
    private var best: (blocks: [Int?], good: Int, at: Double)?, last = -1e9
    static let offsets = [0x0FC, 0x198, 0x168, 0x1B4], other = 0x350
    static func check(_ d: Int) -> Int { var r = d << 10; for k in stride(from: 25, through: 10, by: -1) where r >> k & 1 == 1 { r ^= 0x5B9 << (k - 10) }; return r }
    private let bit: Double
    init() { bit = rate / 1187.5; next = (0..<12).map { 20 + 20000 / 1187.5 * (1 + Double($0) / 12) }; regs = .init(repeating: (0, 0), count: 12) }
    private var sumI: [Double] = [0, 0], sumQ: [Double] = [0, 0]
    func push(_ m: [Float]) {
        var x = m, y = m
        for k in m.indices { let w = 2 * Float.pi * Float((turn + k) * 19 % 80) / 80; x[k] = m[k] * cos(w); y[k] = -m[k] * sin(w) }      // 57 / 240 = 19 / 80
        turn = (turn + m.count) % 80; x = a.push(x); y = b.push(y); var k = skip
        while k < x.count { sumI.append(sumI.last! + Double(x[k])); sumQ.append(sumQ.last! + Double(y[k])); k += 12 }; skip = k - x.count
        let end = Double(base + sumI.count - 2)
        // a bit is one half against the other: the area of the first less that of the second
        func area(_ s: [Double], _ t: Double) -> Double { let u = t - Double(base), k = Int(u), f = u - Double(k); return s[k] + (s[k + 1] - s[k]) * f }
        func value(_ t: Double) -> (Double, Double) { let h = bit / 2; return (2 * area(sumI, t - h) - area(sumI, t) - area(sumI, t - 2 * h), 2 * area(sumQ, t - h) - area(sumQ, t) - area(sumQ, t - 2 * h)) }
        for p in 0..<phases {
            while next[p] < end {
                let t = next[p], u = value(t), v = value(t - bit), one: UInt64 = u.0 * v.0 + u.1 * v.1 < 0 ? 1 : 0
                regs[p].1 = regs[p].1 << 1 | regs[p].0 >> 63; regs[p].0 = regs[p].0 << 1 | one; next[p] += bit; group(regs[p], t)
            }
        }
        if let g = best, end - g.at > bit * 6 { best = nil; last = g.at; read(g.blocks) }
        let old = Int((next.min() ?? end) - 3 * bit) - base; if old > 4000 { sumI.removeFirst(old); sumQ.removeFirst(old); base += old }
        if sumI.last!.magnitude > 1e12 { let u = sumI[0], v = sumQ[0]; sumI = sumI.map { $0 - u }; sumQ = sumQ.map { $0 - v } }
    }
    /// The last 104 bits, if they are a group: each of the four blocks has its own check.
    private func group(_ r: (UInt64, UInt64), _ t: Double) {
        if let b = best { guard t - b.at < bit * 6 else { return } } else if t - last < bit * 90 { return }
        var got = [Int?](repeating: nil, count: 4), good = 0
        for n in 0..<4 {
            let s = 78 - 26 * n, w = Int((s >= 64 ? r.1 >> UInt64(s - 64) : s == 0 ? r.0 : r.0 >> UInt64(s) | r.1 << UInt64(64 - s)) & 0x3FFFFFF), c = Self.check(w >> 10) ^ (w & 0x3FF)
            if c == Self.offsets[n] || n == 2 && c == Self.other { got[n] = w >> 10; good += 1 }
        }
        guard good >= 3, got[1] != nil, good > best?.good ?? 0 else { return }; best = (got, good, t)
    }

    private var pi = 0, name = [UInt8](repeating: 32, count: 8), seen = [Int: Int](), shown = "", text = [UInt8](repeating: 0, count: 64), full = "", flag = -1, time = "", type = 0, told: DigitalCall?, maybe = 0
    private static let types = ["", "notiziari", "attualità", "informazione", "sport", "istruzione", "teatro", "cultura", "scienza", "varietà", "pop", "rock", "musica leggera", "classica leggera", "classica", "altra musica", "meteo", "economia", "bambini", "società", "religione", "telefonate", "viaggi", "tempo libero", "jazz", "country", "musica nazionale", "oldies", "folk", "documentari", "prova di allarme", "allarme"]
    private static let more = Array("áàéèíìóòúùÑÇŞßiĲâäêëîïôöûüñçşğıĳªα©‰Ğěňőπ€£$←↑→↓º¹²³±İńűµ¿÷°¼½¾§ÁÀÉÈÍÌÓÒÚÙŘČŠŽĐĿÂÄÊËÎÏÔÖÛÜřčšžđŀÃÅÆŒŷÝÕØÞŊŔĆŚŹŦðãåæœŵýõøþŋŕćśźŧ")
    private static func string(_ b: [UInt8]) -> String { String(b.map { $0 < 32 ? " " : $0 < 127 ? Character(UnicodeScalar($0)) : $0 >= 128 && Int($0) - 128 < more.count ? more[Int($0) - 128] : " " }).split(separator: " ").joined(separator: " ") }
    func read(_ g: [Int?]) {
        guard let b = g[1] else { return }; let kind = b >> 12, second = b >> 11 & 1 == 1
        if let p = g[0], p != pi { if p != maybe { maybe = p; return }; pi = p; name = .init(repeating: 32, count: 8); seen = [:]; shown = ""; text = .init(repeating: 0, count: 64); full = ""; flag = -1; time = "" }
        guard pi != 0 else { return }; type = b >> 5 & 31
        switch kind {
        case 0:
            guard let d = g[3] else { break }; let k = b & 3
            // a piece of the name counts when it comes twice the same
            if seen[k] == d { name[2 * k] = UInt8(d >> 8); name[2 * k + 1] = UInt8(d & 255) }; seen[k] = d
            if (0..<4).allSatisfy({ k in seen[k] == Int(name[2 * k]) << 8 | Int(name[2 * k + 1]) }) { shown = Self.string(name) }
        case 2:
            if b >> 4 & 1 != flag { flag = b >> 4 & 1; text = .init(repeating: 0, count: 64) }
            let k = b & 15, w = second ? [g[3]] : [g[2], g[3]], at = second ? 2 * k : 4 * k
            for (n, x) in w.enumerated() { if let x { text[at + 2 * n] = UInt8(x >> 8); text[at + 2 * n + 1] = UInt8(x & 255) } }
            let end = text.firstIndex(of: 13) ?? 64; if !text[..<end].contains(0), end > 0 { full = Self.string(Array(text[..<end])) }
        case 4 where !second:
            guard let c = g[2], let d = g[3] else { break }
            let day = Double((b & 3) << 15 | c >> 1), h = (c & 1) << 4 | d >> 12, m = d >> 6 & 63, off = (d & 31) * (d >> 5 & 1 == 1 ? -30 : 30); guard h < 24, m < 60 else { break }
            let at = Date(timeIntervalSince1970: (day - 40587) * 86400 + Double(h * 3600 + m * 60 + off * 60)), f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd HH:mm"; time = f.string(from: at)
        default: break
        }
        guard !shown.isEmpty || !full.isEmpty || !time.isEmpty else { return }
        let bits = [shown.isEmpty ? nil : shown, String(format: "PI %04X", pi), full.isEmpty ? nil : full, time.isEmpty ? nil : time].compactMap { $0 }
        let c = DigitalCall(mode: "RDS", key: "rds\(pi)", text: bits.joined(separator: " · "), detail: Self.types[type]); if c != told { told = c; emit?(c) }
    }
}
