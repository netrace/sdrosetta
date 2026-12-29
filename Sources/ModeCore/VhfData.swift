import Foundation

/// POCSAG pagers at 512, 1200 and 2400 bit/s, whatever the polarity.
final class Pocsag {
    let out = DigitalVoice.Out()
    private struct Page { var address: Int, kind: Int, bits: [UInt8] = [], bad = 0 }
    private let finders: [(SyncFinder, Fir, Int)]
    private var open: [Int: Page] = [:], last: [Int: Int] = [:], serial = 0
    static let word: UInt32 = 0x7CD2_15D8, idle: UInt32 = 0x7A89_C197
    init() {
        let levels = (0..<32).map { Self.word >> (31 - $0) & 1 == 1 ? Float(1) : -1 }
        finders = [512, 1200, 2400].map { b in
            let sps = 48000 / Double(b), n = Int(sps * 0.8)
            return (SyncFinder(sps: sps, words: [.init(name: "POCSAG", levels: levels, limit: 0.8, before: 0, after: 545)]), Fir([Float](repeating: 1 / Float(n), count: n)), b)
        }
    }
    func push(_ hz: [Float]) {
        for (f, shape, baud) in finders { f.push(shape.push(hz)) { h in self.batch({ f.level(h, $0) }, baud, h.at, f.sps) } }
        for (b, t) in last where open[b] != nil { let f = finders.first { $0.2 == b }!.0; if f.base + f.wave.count - t > Int(f.sps * 1300) { close(b) } }
    }
    static func parity(_ d: UInt32) -> UInt32 {        // 21 bits → whole word
        var r = d << 10; for i in stride(from: 30, through: 10, by: -1) where r >> UInt32(i) & 1 == 1 { r ^= 0x769 << UInt32(i - 10) }
        let c = d << 10 | r; return c << 1 | UInt32(c.nonzeroBitCount & 1)
    }
    private static let fixes: [UInt32: UInt32] = {
        var m: [UInt32: UInt32] = [:]; for i in 0..<32 { for j in i..<32 { let e = UInt32(1) << i | UInt32(1) << j; m[wrong(e)] = m[wrong(e)] ?? e } }; return m
    }()
    /// A whole word with at most two errors put right.
    static func repair(_ w: UInt32) -> UInt32? { let e = wrong(w); return e == 0 ? w : fixes[e].map { w ^ $0 } }
    private static func wrong(_ w: UInt32) -> UInt32 { (parity(w >> 11) ^ w) & 0x7FF }
    private func batch(_ get: (Int) -> Float, _ baud: Int, _ at: Int, _ sps: Double) {
        if let t = last[baud], at - t > Int(sps * 560) { close(baud) }; last[baud] = at
        // at least five words without a single error, or it is noise that looks like a beginning
        let words = (0..<16).map { n in (0..<32).reduce(UInt32(0)) { $0 << 1 | (get(32 + 32 * n + $1) > 0 ? 1 : 0) } }
        guard words.filter({ $0 != 0 && $0 != ~0 && Self.wrong($0) == 0 }).count >= 5 else { return }; out.beat?("POCSAG")
        for n in 0..<16 {
            var w = words[n], bad = false
            let e = Self.wrong(w); if w == ~0 { bad = true } else if e != 0 { if let f = Self.fixes[e] { w ^= f } else { bad = true } }
            if bad { if open[baud] != nil { open[baud]!.bad += 1; open[baud]!.bits += [UInt8](repeating: 0, count: 20) }; continue }
            if w == Self.idle { close(baud); continue }
            if w >> 31 == 0 { close(baud); open[baud] = Page(address: Int(w >> 13 & 0x3FFFF) << 3 | n / 2, kind: Int(w >> 11 & 3)) }
            else if open[baud] != nil { open[baud]!.bits += (0..<20).map { UInt8(w >> (30 - $0) & 1) } }
        }
    }
    static func letters(_ b: [UInt8]) -> String {
        var s = stride(from: 0, to: b.count - 6, by: 7).map { i in (0..<7).reduce(UInt8(0)) { $0 | b[i + $1] << $1 } }
        while let l = s.last, l < 32 { s.removeLast() }
        return String(decoding: s.map { $0 == 10 || $0 == 13 ? 32 : $0 < 32 || $0 > 126 ? 0xFF : $0 }, as: UTF8.self)
    }
    static func digits(_ b: [UInt8]) -> String {
        let a = Array("0123456789*U -)("); return String(stride(from: 0, to: b.count - 3, by: 4).map { i in a[(0..<4).reduce(0) { $0 | Int(b[i + $1]) << $1 }] }).trimmingCharacters(in: .whitespaces)
    }
    private func close(_ baud: Int) {
        guard let p = open.removeValue(forKey: baud), p.bad * 40 <= max(20, p.bits.count) else { return }
        var a = Self.letters(p.bits); let d = Self.digits(p.bits), odd = a.filter { $0 == "\u{FFFD}" }.count
        if p.address == 4520, p.kind == 3, a.count > 2 { a = String(decoding: a.utf8.dropFirst(2).map { $0 > 32 && $0 < 127 ? $0 - 1 : 32 }, as: UTF8.self) }      // Skyper news: a number, then letters moved by one
        let numeric = d.allSatisfy { $0.isNumber || " -".contains($0) } && (p.kind == 0 || odd > 0), text = p.bits.isEmpty ? "" : numeric || odd * 8 > a.count ? d : a
        serial += 1
        out.emit?(DigitalCall(mode: "POCSAG", key: "pocsag\(serial)", to: "\(p.address)", text: "\(p.address)\(["A", "B", "C", "D"][p.kind])" + (text.isEmpty ? " · solo avviso" : " · " + text.split(separator: " ").joined(separator: " ")), detail: "\(baud) bit/s" + (p.bad > 0 ? " · incompleto" : ""), done: true))
    }
}

/// AIS: ships and shore stations on 161.975 and 162.025 MHz.
final class Ais {
    let out = DigitalVoice.Out(); private let finder: SyncFinder, shape = Fir([0.12, 0.23, 0.3, 0.23, 0.12]); private var names: [Int: String] = [:], parts: [Int: [UInt8]] = [:]
    init() {
        var v: Float = 1; let l = (0..<20).map { $0 & 1 } + [0, 1, 1, 1, 1, 1, 1, 0]      // alternating bits, then the flag: a zero changes frequency
        finder = SyncFinder(sps: 5, words: [.init(name: "AIS", levels: l.map { if $0 == 0 { v = -v }; return v }, limit: 0.8, before: 0, after: 28 + 540)])
    }
    func push(_ hz: [Float]) {
        finder.push(shape.push(hz)) { h in
            var b: [UInt8] = [], ones = 0, was = self.finder.level(h, 27) > 0
            for k in 28..<568 {
                let v = self.finder.level(h, k) > 0, bit: UInt8 = v == was ? 1 : 0; was = v
                if bit == 1 { ones += 1; if ones > 6 { return }; b.append(1) } else { if ones == 6 { b.removeLast(min(7, b.count)); self.frame(b); return }; if ones != 5 { b.append(0) }; ones = 0 }
            }
        }
    }
    private func frame(_ b: [UInt8]) {
        guard b.count >= 56, b.count % 8 == 0 else { return }
        let d = stride(from: 0, to: b.count, by: 8).map { i in (0..<8).reduce(UInt8(0)) { $0 | b[i + $1] << $1 } }, n = d.count - 2
        guard DStar.crc(d[..<n]) == UInt16(d[n]) | UInt16(d[n + 1]) << 8 else { return }; out.beat?("AIS")
        read(Bits.of(Array(d[..<n])))
    }
    func read(_ b: [UInt8]) {
        func u(_ a: Int, _ n: Int) -> Int { a + n <= b.count ? Bits.int(b[a..<a + n]) : 0 }
        func s(_ a: Int, _ n: Int) -> Int { let v = u(a, n); return v >> (n - 1) == 1 ? v - 1 << n : v }
        func t(_ a: Int, _ n: Int) -> String { String(decoding: (0..<n).map { let c = u(a + 6 * $0, 6); return UInt8(c < 32 ? c + 64 : c) }.prefix { $0 != 64 }, as: UTF8.self).trimmingCharacters(in: .whitespaces) }
        let type = u(0, 6), id = u(8, 30); guard (1...27).contains(type), id > 0 else { return }
        var bits: [String] = []
        func place(_ a: Int) { let lo = Double(s(a, 28)) / 600000, la = Double(s(a + 28, 27)) / 600000; if abs(la) <= 90, abs(lo) <= 180 { bits.append(String(format: "%.4f, %.4f", la, lo)) } }
        func move(_ sp: Int, _ co: Int) { if u(sp, 10) < 1023 { bits.append(String(format: "%.1f kn", Double(u(sp, 10)) / 10)) }; if u(co, 12) < 3600 { bits.append("\(u(co, 12) / 10)°") } }
        switch type {
        case 1, 2, 3: place(61); move(50, 116)
        case 4: place(79); if u(38, 14) > 0 { bits.append(String(format: "%04d-%02d-%02d %02d:%02d UTC", u(38, 14), u(52, 4), u(56, 5), u(61, 5), u(66, 6))) }
        case 5: let n = t(112, 20); if !n.isEmpty { names[id] = n }; let c = t(70, 7), to = t(302, 20); if !c.isEmpty { bits.append(c) }; if !to.isEmpty { bits.append("→ " + to) }
        case 18, 19: place(57); move(46, 112); if type == 19 { let n = t(143, 20); if !n.isEmpty { names[id] = n } }
        case 21: let n = t(43, 20); if !n.isEmpty { names[id] = n }; place(164)
        case 24: if u(38, 2) == 0 { let n = t(40, 20); if !n.isEmpty { names[id] = n } } else { let c = t(90, 7); if !c.isEmpty { bits.append(c) } }
        default: bits.append("tipo \(type)")
        }
        let who = "MMSI \(String(format: "%09d", id))" + (names[id].map { " \($0)" } ?? "")
        out.emit?(DigitalCall(mode: "AIS", key: "ais\(id)", from: names[id] ?? "\(id)", text: ([who] + bits).joined(separator: " · "), detail: type == 4 ? "stazione costiera" : type == 21 ? "boa o faro" : id / 1_000_000 == 111 ? "aereo di soccorso" : "nave", done: true))
    }
}

/// Weather balloons of the RS41 type, on 400-406 MHz.
final class Sonde {
    let out = DigitalVoice.Out(); private let finder: SyncFinder, shape = Fir([Float](repeating: 1 / 8, count: 8)); private var name = "", number = 0
    static let mask: [UInt8] = [0x96, 0x83, 0x3E, 0x51, 0xB1, 0x49, 0x08, 0x98, 0x32, 0x05, 0x59, 0x0E, 0xF9, 0x44, 0xC6, 0x26, 0x21, 0x60, 0xC2, 0xEA, 0x79, 0x5D, 0x6D, 0xA1, 0x54, 0x69, 0x47, 0x0C, 0xDC, 0xE8, 0x5C, 0xF1,
                                0xF7, 0x76, 0x82, 0x7F, 0x07, 0x99, 0xA2, 0x2C, 0x93, 0x7C, 0x30, 0x63, 0xF5, 0x10, 0x2E, 0x61, 0xD0, 0xBC, 0xB4, 0xB6, 0x06, 0xAA, 0xF4, 0x23, 0x78, 0x6E, 0x3B, 0xAE, 0xBF, 0x7B, 0x4C, 0xC1]
    static let start = "0000100001101101010100111000100001000100011010010100100000011111"
    init() { finder = SyncFinder(sps: 10, words: [.init(name: "RS41", levels: Self.start.map { $0 == "1" ? 1 : -1 }, limit: 0.75, before: 0, after: 320 * 8 + 2)]) }
    func push(_ hz: [Float]) {
        finder.push(shape.push(hz)) { h in
            let f = (0..<320).map { n in (0..<8).reduce(UInt8(0)) { $0 | (self.finder.level(h, 8 * n + $1) > 0 ? 1 : 0) << $1 } ^ Self.mask[n % 64] }
            self.read(f)
        }
    }
    /// The frame is a row of blocks: type, length, data, check.
    func read(_ f: [UInt8]) {
        func i(_ a: Int, _ n: Int) -> Int { let v = (0..<n).reduce(0) { $0 | Int(f[a + $1]) << (8 * $1) }; return v >> (8 * n - 1) == 1 ? v - 1 << (8 * n) : v }
        var p = 0x39, fresh = false, place = "", extra = ""
        while p + 4 < f.count {
            let n = Int(f[p + 1]), a = p + 2; guard a + n + 2 <= f.count else { break }
            if Bits.ccitt(f[a..<a + n], start: 0xFFFF) == UInt16(f[a + n]) | UInt16(f[a + n + 1]) << 8, n > 0 {
                if f[p] == 0x79, n >= 10 { let s = DigitalVoice.text(Array(f[(a + 2)..<(a + 10)])); if s.count == 8 { name = s; number = Int(f[a]) | Int(f[a + 1]) << 8; fresh = true } }
                if (f[p] == 0x7B || f[p] == 0x82), n >= 18 {
                    let x = Double(i(a, 4)) / 100, y = Double(i(a + 4, 4)) / 100, z = Double(i(a + 8, 4)) / 100
                    let v = (0..<3).map { Double(i(a + 12 + 2 * $0, 2)) / 100 }
                    if let g = Self.ground(x, y, z), g.2 > -500, g.2 < 60000 {
                        place = String(format: "%.4f, %.4f · %.0f m", g.0, g.1, g.2)
                        let la = g.0 * .pi / 180, lo = g.1 * .pi / 180, up = cos(la) * cos(lo) * v[0] + cos(la) * sin(lo) * v[1] + sin(la) * v[2]
                        extra = String(format: "%+.1f m/s", up)
                    }
                }
            } else if f[p] == 0x79 || n == 0 { return }
            p = a + n + 2
        }
        guard fresh else { return }; out.beat?("RS41")
        out.emit?(DigitalCall(mode: "RS41", key: "rs41" + name, from: name, text: "\(name) #\(number)" + (place.isEmpty ? " · senza posizione" : " · " + place + " · " + extra), detail: "radiosonda"))
    }
    /// Earth-centred metres → latitude, longitude, height (WGS84).
    static func ground(_ x: Double, _ y: Double, _ z: Double) -> (Double, Double, Double)? {
        let a = 6378137.0, b = 6356752.31424518, e2 = (a * a - b * b) / (a * a), e1 = (a * a - b * b) / (b * b), p = (x * x + y * y).squareRoot(); guard p > 1000 else { return nil }
        let t = atan2(z * a, p * b), la = atan2(z + e1 * b * pow(sin(t), 3), p - e2 * a * pow(cos(t), 3)), r = a / (1 - e2 * sin(la) * sin(la)).squareRoot()
        return (la * 180 / .pi, atan2(y, x) * 180 / .pi, p / cos(la) - r)
    }
}

/// Everything that is read from a raw narrow channel at 48 kHz: `narrow` and `wide` are the frequency after a filter of ±7 and ±12 kHz.
public final class ChannelReader {
    let line = VoiceLine()
    private let voice = DigitalVoice(), pager = Pocsag(), ais = Ais(), sonde = Sonde(), sondes = Sondes(), vdl = Vdl2(), flex = Flex(), fast = Packet9600(), tetra = Tetra(), edacs = Edacs(), ships = StdC()
    private let tight = FmDiscriminator(rate: 48000, half: 7000), loose = FmDiscriminator(rate: 48000, half: 12000)
    var onCall: ((DigitalCall) -> Void)?
    private var calls: [DigitalCall] = [], ids: [String: Int] = [:], count = 0, beats = Set<String>()
    init() {
        voice.onCall = { [weak self] in self?.got($0) }; voice.onBeat = { [weak self] in self?.beats.insert($0) }; voice.onVoice = { [weak self] in self?.line.take($0, $1) }
        for o in [pager.out, ais.out, sonde.out, sondes.out, vdl.out, flex.out, fast.out, tetra.out, edacs.out, ships.out] { o.emit = { [weak self] in self?.got($0) }; o.beat = { [weak self] in self?.beats.insert($0) } }
    }
    private func got(_ c: DigitalCall) { onCall?(c); calls.append(c); if calls.count > 500 { calls.removeFirst(100) } }
    func note(_ c: DigitalCall) { beats.insert(c.mode); got(c) }
    /// Modes heard and messages read since the last time. A call that goes on keeps its `id`.
    func take(now: Double) -> (modes: Set<String>, reads: [Reading]) {
        defer { calls = []; beats = [] }
        var out: [Int: Reading] = [:]
        for c in calls {
            let id = ids[c.key] ?? { count += 1; return 6_000_000 + count }(); ids[c.key] = c.done ? nil : id
            var r = Reading(id: id, mode: c.mode, start: now, freq: 0, snr: nil, text: c.text + (c.detail.isEmpty ? "" : " · " + c.detail), from: c.call, to: c.to, grid: c.grid); r.done = c.done; out[id] = r
        }
        return (beats, out.values.sorted { $0.id < $1.id })
    }
    /// Raw signal. Returns the frequency waveform (Hz) of the ±7 kHz channel, that is the FM audio before de-emphasis.
    @discardableResult func push(_ i: [Float], _ q: [Float]) -> [Float] { let n = tight.push(i, q), w = loose.push(i, q); feed(n, w); vdl.push(i, q); tetra.push(i, q); ships.push(i, q); return n }
    /// Audio straight from the discriminator of a radio, at 48 kHz: the scale does not matter.
    func push(audio x: [Float]) { let y = x.map { $0 * 5000 }; feed(y, y) }
    /// Decoded voice since the last time, at 8 kHz.
    func takeVoice() -> [Float] { line.collect() }
    private func feed(_ n: [Float], _ w: [Float]) { line.pass(n.count); voice.push(n); pager.push(w); ais.push(w); sonde.push(w); sondes.push(w); flex.push(w); fast.push(w); edacs.push(w) }
}
