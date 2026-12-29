import Foundation

/// What a digital voice system says about a call. The same `key` returns with more details until `done`.
public struct DigitalCall: Equatable, Sendable {
    var mode: String, key: String, from: String? = nil, to: String? = nil, text: String, detail = "", done = false
    var grid: String? = nil
    var name: String? = nil           // what the station says of itself, beside the number
    /// Callsign, only if it looks like one: DMR, NXDN and P25 transmit numbers.
    var call: String? {
        for s in [from, name] { if let w = s?.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).first.map({ String($0).uppercased() }), Qso.isCall(w) { return w } }
        return nil
    }
}

/// Digital voice systems with four-level or GMSK modulation at 4800 and 2400 symbols/s, from the frequency waveform at 48 kHz.
/// Here who calls whom, the short texts and the pieces of voice, which `Vocoder` turns into sound.
final class DigitalVoice {
    static let rate = 48000.0
    var onCall: ((DigitalCall) -> Void)?, onBeat: ((String) -> Void)?, onVoice: (([VoiceFrame], String) -> Void)?
    private let fast: SyncFinder, slow: SyncFinder, plain: SyncFinder
    private let fastShape = Fir(Fir.rrc(0.2, sps: 10)), slowShape = Fir(Fir.rrc(0.2, sps: 20)), box = Fir([Float](repeating: 1.0 / 8, count: 8))
    private let dmr = Dmr(), ysf = Ysf(), dstar = DStar(), nxdn = [Nxdn(true), Nxdn(false)], p25 = P25(), m17 = M17(), dpmr = Dpmr()

    private static func hex(_ s: String) -> [UInt8] { s.flatMap { c in let v = UInt8(c.hexDigitValue!); return (0..<4).map { v >> (3 - $0) & 1 } } }
    init() {
        func w(_ n: String, _ h: String, _ limit: Float, _ a: Int, _ b: Int) -> SyncFinder.Word { .init(name: n, levels: Bits.levels(Self.hex(h)), limit: limit, before: a, after: b) }
        func two(_ n: String, _ bits: String, _ limit: Float, _ b: Int) -> SyncFinder.Word { .init(name: n, levels: bits.map { $0 == "1" ? 1 : -1 }, limit: limit, before: 72, after: b) }
        // the data words of DMR are the voice ones upside down: the finder looks for one of each pair
        fast = SyncFinder(sps: 10, words: [w("DMR BS", "755FD7DF75F7", 0.86, 70, 1530), w("DMR MS", "7F7D5DD57DFD", 0.86, 70, 1530), w("DMR 1", "5D577F7757FF", 0.88, 70, 1530), w("DMR 2", "7DFFD5F55D5F", 0.88, 70, 1530),
                                          w("YSF", "D471C9634D", 0.88, 0, 482), w("P25", "5575F5FF77FF", 0.88, 0, 866), w("M17 LSF", "55F7", 0.93, 0, 194), w("M17", "FF5D", 0.93, 0, 194), w("NXDN 96", "CDF59", 0.93, 0, 194)])
        slow = SyncFinder(sps: 20, words: [w("NXDN 48", "CDF59", 0.93, 0, 194), w("dPMR", "5FF77D", 0.93, 0, 386)])
        plain = SyncFinder(sps: 10, words: [two("D-STAR", "01010101010101010" + "111011001010000", 0.85, 32 + 662), two("D-STAR D", "101010101011010001101000", 0.85, 24 + 96 * 21)])
        for d in [dmr.out, ysf.out, dstar.out, nxdn[0].out, nxdn[1].out, p25.out, m17.out, dpmr.out] { d.emit = { [weak self] in self?.onCall?($0) }; d.beat = { [weak self] in self?.onBeat?($0) }; d.voice = { [weak self] in self?.onVoice?($0, $1) } }
    }
    func push(_ hz: [Float]) {
        let f = fastShape.push(hz)
        fast.push(f) { h in
            let get = { (k: Int) in self.fast.level(h, k) }
            switch self.fast.words[h.word].name {
            case "YSF": self.ysf.frame(get)
            case "P25": self.p25.frame(get)
            case "M17 LSF" where h.gain > 0: self.m17.header(get, at: h.at)
            case "M17 LSF": self.m17.stream({ -get($0) }, at: h.at)                      // FF5D is 55F7 upside down
            case "M17": break
            case "NXDN 96": self.nxdn[0].frame(get, at: h.at)
            default: self.dmr.burst(get, up: h.gain > 0, kind: h.word, at: h.at)
            }
        }
        slow.push(slowShape.push(hz)) { h in
            let get = { (k: Int) in self.slow.level(h, k) }
            if h.word == 0 { self.nxdn[1].frame(get, at: h.at) } else if h.gain > 0 { self.dpmr.frame(get, at: h.at) }
        }
        plain.push(box.push(hz)) { h in
            let get = { (k: Int) in self.plain.level(h, k) }
            if h.word == 0 { self.dstar.header(get, at: h.at) } else { self.dstar.block(get, at: h.at) }
        }
    }
    final class Out { var emit: ((DigitalCall) -> Void)?, beat: ((String) -> Void)?, voice: (([VoiceFrame], String) -> Void)? }      // `beat`: a frame of that mode has just been checked
    static func text(_ b: [UInt8]) -> String { String(decoding: b.map { $0 >= 32 && $0 < 127 ? $0 : 32 }, as: UTF8.self).trimmingCharacters(in: .whitespaces) }
}

/// DMR: two time slots, 132 symbols each 30 ms. Addresses come from the header of a call or, piece by piece, from the middle of the voice.
final class Dmr {
    let out = DigitalVoice.Out()
    private var calls: [Int: DigitalCall] = [:], alias: [Int: [Int: [UInt8]]] = [:], gone: [Int: String] = [:], colour: Int?, secret = Set<Int>()
    private static let row = [[0, 1, 2, 3, 5, 7, 8], [1, 2, 3, 4, 6, 8, 9], [2, 3, 4, 5, 7, 9, 10], [0, 1, 2, 4, 6, 7, 10]], col = [[0, 1, 3, 5, 6], [0, 1, 2, 4, 6, 7], [0, 1, 2, 3, 5, 7, 8], [0, 2, 4, 5, 8]]

    static func bptc(_ b: [UInt8]) -> [UInt8] {
        var d = (0..<196).map { b[$0 * 181 % 196] }
        for _ in 0..<3 {
            for c in 0..<15 { _ = Bits.hamming(&d, (0..<13).map { 1 + c + 15 * $0 }, col) }
            for r in 0..<9 { _ = Bits.hamming(&d, (0..<15).map { 1 + 15 * r + $0 }, row) }
        }
        return Array(d[4...11]) + (1..<9).flatMap { r in d[(15 * r + 1)...(15 * r + 11)] }
    }
    private static func mul(_ a: Int, _ b: Int) -> Int { var a = a, b = b, r = 0; while b > 0 { if b & 1 == 1 { r ^= a }; a <<= 1; if a > 255 { a ^= 0x11D }; b >>= 1 }; return r }
    static func parity(_ m: ArraySlice<UInt8>) -> [UInt8] {
        var p = [0, 0, 0]; for x in m { let d = Int(x) ^ p[2]; p = [mul(64, d), p[0] ^ mul(56, d), p[1] ^ mul(14, d)] }
        return [UInt8(p[2]), UInt8(p[1]), UInt8(p[0])]
    }
    func burst(_ get: @escaping (Int) -> Float, up: Bool, kind: Int, at: Int) {
        // `get` follows the sign of the match: for a data word the levels must be turned back
        let level = up ? get : { -get($0) }
        func bits(_ a: Int, _ n: Int) -> [UInt8] { (0..<n).flatMap { k -> [UInt8] in let s = Bits.soft(level(a + k)); return [s.0 > 0 ? 1 : 0, s.1 > 0 ? 1 : 0] } }
        let slot: Int
        switch kind {
        case 0: let c = bits(-66, 12); slot = Int(c[4]) + 1                          // the repeater tells it in the gap before each burst
        case 2: slot = 1
        case 3: slot = 2
        default: slot = 0
        }
        if !up {
            // half burst · slot type · word · slot type · half burst
            guard let (t, _) = Bits.golay20(bits(-5, 5) + bits(24, 5)) else { return }
            let cc = t >> 4, type = t & 15, d = Self.bptc(bits(-54, 49) + bits(29, 49))
            var b = Bits.bytes(d)
            if type == 1 || type == 2 {
                let m: UInt8 = type == 1 ? 0x96 : 0x99; for i in 9..<12 { b[i] ^= m }
                guard Self.parity(b[..<9]) == Array(b[9...]) else { return }
                link(slot, cc, Array(b[..<9]), end: type == 2)
            } else if type == 3 || type == 6 {
                let m: UInt8 = type == 3 ? 0xA5 : 0xCC; b[10] ^= m; b[11] ^= m
                guard ~Bits.ccitt(b[..<10], start: 0) == UInt16(b[10]) << 8 | UInt16(b[11]) else { return }
                data(slot, cc, b, header: type == 6)
            } else if type == 0 { secret.insert(slot) } else if type == 9 { seen(cc) }       // type 0 announces the encryption
            return
        }
        if let (c, b) = address(bits) { link(slot, c, b, end: false) }
        // six bursts with three pieces of voice each, the second one split around the middle; never the encrypted ones
        guard !secret.contains(slot) else { return }
        var f: [VoiceFrame] = []
        for n in 0..<6 {
            let o = 288 * n, b: [[UInt8]] = [bits(o - 54, 36), bits(o - 18, 18) + bits(o + 24, 18), bits(o + 42, 36)]
            for x in b { f.append(VoiceFrame(kind: .half, bits: x)) }
        }
        out.voice?(f, "DMR\(slot)")
    }
    /// The four bursts after the first one of a voice group carry the address in place of the word.
    private func address(_ bits: (Int, Int) -> [UInt8]) -> (Int, [UInt8])? {
        var raw: [UInt8] = [], cc: Int?
        for n in 1...4 {
            let o = n * 288; guard let (e, _) = Bits.qr16(bits(o, 4) + bits(o + 20, 4)) else { return nil }
            if let c = cc, c != e >> 3 { return nil }
            cc = e >> 3; raw += bits(o + 4, 16)
        }
        var d = (0..<128).map { raw[$0 / 16 + ($0 % 16) * 8] }
        let row16 = Self.row + [[0, 2, 5, 6, 8, 9, 10]]
        for r in 0..<7 { guard Bits.hamming(&d, (0..<16).map { 16 * r + $0 }, row16) else { return nil } }
        var lc = Array(d[0..<11]) + Array(d[16..<27]); for r in 2..<7 { lc += d[(16 * r)..<(16 * r + 10)] }
        let b = Bits.bytes(lc), sum = b.reduce(0) { $0 + Int($1) } % 31, got = (2..<7).reduce(0) { $0 << 1 | Int(d[16 * $1 + 10]) }
        return sum == got ? (cc!, b) : nil
    }
    private func seen(_ cc: Int) {
        out.beat?("DMR")
        guard colour != cc, calls.isEmpty else { return }
        colour = cc; out.emit?(DigitalCall(mode: "DMR", key: "cc\(cc)", text: "CC \(cc)", detail: "ripetitore senza traffico", done: true))
    }
    private func link(_ slot: Int, _ cc: Int, _ b: [UInt8], end: Bool) {
        out.beat?("DMR")
        let head = (slot > 0 ? "Slot \(slot) · " : "") + "CC \(cc) · ", op = b[0] & 63
        var c = calls[slot] ?? DigitalCall(mode: "DMR", key: "dmr\(slot)", text: "")
        if op == 0 || op == 3 {
            let to = Int(b[3]) << 16 | Int(b[4]) << 8 | Int(b[5]), from = Int(b[6]) << 16 | Int(b[7]) << 8 | Int(b[8])
            guard from > 0 else { return }
            let t = op == 0 ? "TG \(to)" : "\(to)", f = "\(from)"
            if end, calls[slot] == nil, gone[slot] == f + t { return }                       // the repeater goes on sending the end of the last call
            if c.from != nil, c.from != f || c.to != t { finish(slot); c = DigitalCall(mode: "DMR", key: "dmr\(slot)", text: ""); alias[slot] = nil }
            if b[2] & 0x40 != 0 { secret.insert(slot); c.detail = "cifrato" } else { secret.remove(slot) }
            c.from = f; c.to = t; c.text = "\(head)\(f) → \(t)"
        } else if (4...7).contains(op), b[1] == 0 || b[1] == 0x10 || b[1] == 0x68 || op > 0 {
            alias[slot, default: [:]][Int(op) - 4] = Array(b[2...8])
        } else if op == 8 {
            let lon = Double(Int32(bitPattern: UInt32(b[2] & 1) << 31 | UInt32(b[3]) << 23 | UInt32(b[4]) << 15 | UInt32(b[5]) << 7) >> 7) * 360 / 33554432
            let lat = Double(Int32(bitPattern: UInt32(b[6]) << 24 | UInt32(b[7]) << 16 | UInt32(b[8]) << 8) >> 8) * 180 / 16777216
            if abs(lat) > 0.01 || abs(lon) > 0.01 { c.detail = String(format: "%.4f, %.4f", lat, lon) }
        } else { return }
        if c.from != nil, let n = name(slot) { c.name = n; c.text = "\(head)\(c.from!) (\(n)) → \(c.to!)" }
        let old = calls[slot]; calls[slot] = c
        if c.from != nil, c != old { out.emit?(c) }
        if end { finish(slot) }
    }
    /// The station's own name, spread over up to four frames.
    private func name(_ slot: Int) -> String? {
        guard let a = alias[slot], let h = a[0] else { return nil }
        let form = h[0] >> 6, n = Int(h[0] >> 1 & 31); guard n > 0 else { return nil }
        var all = h; for i in 1...3 { guard let x = a[i] else { break }; all += x }
        let need = form == 0 ? (n * 7 + 7) / 8 : form == 3 ? n * 2 : n
        guard all.count >= min(need, 27) + (form == 0 ? 0 : 1) else { return nil }
        if form == 0 { let b = Bits.of(all).dropFirst(7); return clean(Data(stride(from: b.startIndex, to: b.endIndex - 6, by: 7).prefix(n).map { UInt8(Bits.int(b[$0..<$0 + 7])) }), .utf8) }
        return clean(Data(all[1...].prefix(need)), form == 3 ? .utf16BigEndian : form == 1 ? .isoLatin1 : .utf8)
    }
    private func clean(_ d: Data, _ e: String.Encoding) -> String? {
        let s = (String(data: d, encoding: e) ?? "").trimmingCharacters(in: .controlCharacters.union(.whitespaces)); return s.isEmpty ? nil : s
    }
    private func finish(_ slot: Int) { if var c = calls.removeValue(forKey: slot), c.from != nil { gone[slot] = c.from! + (c.to ?? ""); c.done = true; out.emit?(c) }; alias[slot] = nil; secret.remove(slot) }
    private func data(_ slot: Int, _ cc: Int, _ b: [UInt8], header: Bool) {
        if header, b[0] & 15 != 0 || b[0] & 0x80 != 0 {
            let to = Int(b[2]) << 16 | Int(b[3]) << 8 | Int(b[4]), from = Int(b[5]) << 16 | Int(b[6]) << 8 | Int(b[7]); guard from > 0 else { return }
            let t = b[0] & 0x80 != 0 ? "TG \(to)" : "\(to)"
            out.emit?(DigitalCall(mode: "DMR", key: "data\(slot)\(from)\(to)", from: "\(from)", to: t, text: (slot > 0 ? "Slot \(slot) · " : "") + "CC \(cc) · \(from) → \(t)", detail: "dati", done: true))
        } else { seen(cc) }
    }
}

/// System Fusion (C4FM): frames of 480 symbols, callsigns in clear in the data part.
final class Ysf {
    let out = DigitalVoice.Out()
    private var who = [String?](repeating: nil, count: 4), told: DigitalCall?
    private static let white: [UInt8] = [0x93, 0xD7, 0x51, 0x21, 0x9C, 0x2F, 0x6C, 0xD0, 0xEF, 0x0F, 0xF8, 0x3D, 0xF1, 0x73, 0x20, 0x94, 0xED, 0x1E, 0x7C, 0xD8]
    /// Dibits written by columns of 20, then a convolutional code.
    private static func read(_ s: [Float], cols: Int) -> [UInt8] {
        var b: [Float] = []; for r in 0..<20 { for c in 0..<cols { let i = 2 * (r + 20 * c); b += [s[i], s[i + 1]] } }
        return Bits.viterbi(b, polys: (0b11001, 0b10111), k: 5)
    }
    private static func sound(_ b: [UInt8]) -> Bool { let n = b.count - 2; return ~Bits.ccitt(b[..<n], start: 0) == UInt16(b[n]) << 8 | UInt16(b[n + 1]) }
    func frame(_ get: (Int) -> Float) {
        func soft(_ a: Int, _ n: Int) -> [Float] { (a..<a + n).flatMap { k -> [Float] in let s = Bits.soft(get(k)); return [s.0, s.1] } }
        let f = Self.read(soft(20, 100), cols: 5); var h: [UInt8] = []
        for i in 0..<4 { guard let (d, _) = Bits.golay24(f[(24 * i)..<(24 * i + 24)]) else { return }; h += (0..<12).map { UInt8(d >> (11 - $0) & 1) } }
        let fich = Bits.bytes(h); guard Self.sound(fich) else { return }; out.beat?("C4FM")
        let fi = fich[0] >> 6, fn = Int(fich[1] >> 3 & 7), dt = fich[2] & 3
        func block(_ first: Int, _ syms: Int, _ n: Int) -> [UInt8]? {
            let b = Bits.bytes(Self.read((0..<5).flatMap { soft(120 + 72 * $0 + first, syms) }, cols: syms / 4)); let c = Array(b.prefix(n + 2)); guard Self.sound(c) else { return nil }
            return zip(c, Self.white).map { $0 ^ $1 }.prefix(n).map { $0 }
        }
        if fi == 0 || fi == 2 {
            if let a = block(0, 36, 20) { set(0, a[0..<10]); set(1, a[10..<20]) }
            if let a = block(36, 36, 20) { set(2, a[0..<10]); set(3, a[10..<20]) }
        } else if dt == 2, fn < 4, let a = block(0, 20, 10) { set(fn, a[0..<10]) }
        else if dt == 0, let a = block(0, 36, 20) { if fn == 0 { set(0, a[0..<10]); set(1, a[10..<20]) } else if fn == 1 { set(2, a[0..<10]); set(3, a[10..<20]) } }
        if fi == 1 { voice(get, Int(dt)) }
        let kind = ["voce e dati", "dati", "voce e dati", "voce a banda intera"][Int(dt)]
        if who[1] != nil || told == nil {
            var c = DigitalCall(mode: "C4FM", key: "ysf", from: who[1], to: who[0], text: who[1].map { "\($0) → \(who[0] ?? "?")" } ?? "System Fusion", detail: kind)
            let via = [who[2], who[3]].compactMap { $0 }; if !via.isEmpty { c.text += " · via " + via.joined(separator: ", ") }
            if c != told { told = c; out.emit?(c) }
        }
        if fi == 2 { if var c = told { c.done = true; out.emit?(c) }; told = nil; who = [nil, nil, nil, nil] }
    }
    private func voice(_ get: (Int) -> Float, _ kind: Int) {
        func hard(_ a: Int, _ n: Int) -> [UInt8] { (a..<a + n).flatMap { k -> [UInt8] in let s = Bits.soft(get(k)); return [s.0 > 0 ? 1 : 0, s.1 > 0 ? 1 : 0] } }
        var f: [VoiceFrame] = []
        switch kind {
        case 0: f = (0..<5).map { VoiceFrame(kind: .half, bits: hard(156 + 72 * $0, 36)) }
        case 2:
            let pn = Bits.of(Array(Self.white[..<13]))
            for n in 0..<5 {
                let r = hard(140 + 72 * n, 52); var b = [UInt8](repeating: 0, count: 104); for i in 0..<104 { let j = i % 4 * 26 + i / 4; b[j] = r[i] ^ pn[j] }
                // the first 27 bits are sent three times
                var first: [UInt8] = [], wrong = 0
                for i in 0..<27 { let s: UInt8 = b[3 * i] + b[3 * i + 1] + b[3 * i + 2]; first.append(s > 1 ? 1 : 0); if s == 1 || s == 2 { wrong += 1 } }
                f.append(VoiceFrame(kind: .bare, bits: first + Array(b[81..<103]), errors: wrong / 3))
            }
        case 3:
            // the first frame of a call may carry data in place of the first three pieces
            let d = Bits.bytes(Self.read(soft5(get), cols: 9)); let late = Self.sound(Array(d.prefix(22)))
            f = (late ? 3..<5 : 0..<5).map { VoiceFrame(kind: .fusion, bits: hard(120 + 72 * $0, 72)) }
        default: return
        }
        out.voice?(f, "C4FM")
    }
    private func soft5(_ get: (Int) -> Float) -> [Float] { (120..<300).flatMap { k -> [Float] in let s = Bits.soft(get(k)); return [s.0, s.1] } }
    private func set(_ i: Int, _ b: ArraySlice<UInt8>) {
        let s = b.prefix(5).allSatisfy { $0 == 0x2A } ? "CQ" : DigitalVoice.text(Array(b)); guard !s.isEmpty else { return }
        if i == 1, let o = who[1], o != s { if var c = told { c.done = true; out.emit?(c) }; told = nil; who = [who[0], nil, nil, nil] }
        who[i] = s
    }
}

/// D-STAR: a header with four callsigns, repeated slowly under the voice together with a 20 letter text.
final class DStar {
    let out = DigitalVoice.Out()
    private var told: DigitalCall?, last = -1_000_000, note = [String?](repeating: nil, count: 4), slow: [UInt8] = []
    static let mix: [UInt8] = {      // x⁷ + x⁴ + 1
        var r = 0x7F; return (0..<720).map { _ in let b = (r >> 3 ^ r >> 6) & 1; r = (r << 1 | b) & 0x7F; return UInt8(b) }
    }()
    static func crc(_ b: ArraySlice<UInt8>) -> UInt16 { ~b.reduce(UInt16(0xFFFF)) { c, x in (0..<8).reduce(c ^ UInt16(x)) { r, _ in r & 1 == 1 ? r >> 1 ^ 0x8408 : r >> 1 } } }
    static let order: [Int] = { var k = 0; return (0..<660).map { _ in let o = k; k += 24; if k >= 672 { k -= 671 } else if k >= 660 { k -= 647 }; return o } }()
    func header(_ get: (Int) -> Float, at: Int) {
        var s = [Float](repeating: 0, count: 660)
        for i in 0..<660 { let v = max(-1.5, min(1.5, get(32 + i))); s[Self.order[i]] = Self.mix[i] == 1 ? -v : v }
        let b = Bits.viterbi(s, polys: (0b111, 0b101), k: 3)
        read(stride(from: 0, to: 328, by: 8).map { i in (0..<8).reduce(UInt8(0)) { $0 | b[i + $1] << $1 } }, at)
    }
    private func read(_ h: [UInt8], _ at: Int) {
        guard h.count >= 41, Self.crc(h[..<39]) == UInt16(h[39]) | UInt16(h[40]) << 8 else { return }
        out.beat?("D-STAR")
        let f = { (a: Int, n: Int) in DigitalVoice.text(Array(h[a..<a + n]).map { $0 & 127 }) }
        let my = f(27, 8), tag = f(35, 4), ur = f(19, 8); guard my.contains(where: \.isLetter) else { return }
        var c = DigitalCall(mode: "D-STAR", key: "dstar", from: my, to: ur.hasPrefix("CQCQCQ") ? "CQ" : ur, text: my + (tag.isEmpty ? "" : "/\(tag)") + " → \(ur)")
        let via = [f(11, 8), f(3, 8)].filter { !$0.isEmpty && $0 != "DIRECT" }; if !via.isEmpty { c.text += " · via " + via.joined(separator: " → ") }
        if at - last > 96000 || told?.from != c.from { close(); note = [nil, nil, nil, nil] } else { c.detail = told?.detail ?? "" }
        last = at; if c != told { told = c; out.emit?(c) }
    }
    private func close() { if var c = told { c.done = true; out.emit?(c); told = nil } }
    /// The twenty frames after a synchronisation: 72 voice bits and 24 of data each.
    func block(_ get: (Int) -> Float, at: Int) {
        let gap = at - last, near = gap % 20160, follows = gap < 96000 && (told != nil || min(near, 20160 - near) < 30)      // 24 bits alone turn up in noise too
        if at - last > 96000 { close(); slow = []; note = [nil, nil, nil, nil] }; last = at; if told != nil { out.beat?("D-STAR") }
        var f: [VoiceFrame] = []
        if follows { for n in -1..<20 { let o = n < 0 ? -72 : 24 + 96 * n; var b: [UInt8] = []; for k in 0..<72 { b.append(get(o + k) > 0 ? 1 : 0) }; f.append(VoiceFrame(kind: .star, bits: b)) } }
        out.voice?(f, "D-STAR")
        var got: [[UInt8]] = []
        for n in 0..<20 {
            let o = 24 + 96 * n + 72, b = (0..<24).map { UInt8(get(o + $0) > 0 ? 1 : 0) }
            got.append((0..<3).map { i in (0..<8).reduce(UInt8(0)) { $0 | b[8 * i + $1] << $1 } ^ [0x70, 0x4F, 0x93][i] })
        }
        for p in stride(from: 0, to: 20, by: 2) {
            let u = got[p] + got[p + 1]
            switch u[0] >> 4 {
            case 4 where u[0] & 15 < 4: note[Int(u[0] & 15)] = String(decoding: u[1...].map { let c = $0 & 127; return c < 32 ? 32 : c }, as: UTF8.self)
            case 5:
                slow += u[1...5]
                for a in stride(from: max(0, slow.count - 45), through: slow.count - 41, by: 1) where a >= 0 { read(Array(slow[a..<a + 41]), at) }
                if slow.count > 90 { slow.removeFirst(45) }
            default: break
            }
        }
        guard var c = told, note.allSatisfy({ $0 != nil }) else { return }
        let t = note.compactMap { $0 }.joined().trimmingCharacters(in: .whitespaces)
        if !t.isEmpty, t != c.detail { c.detail = t; told = c; out.emit?(c) }
    }
}

/// NXDN at 4800 and 9600 bit/s: the call comes in four pieces, one per frame.
final class Nxdn {
    let out = DigitalVoice.Out(); private let wide: Bool
    private var parts: [Int: [UInt8]] = [:], ran = -1, last = -1_000_000, told: DigitalCall?, open = false
    static let mix: [UInt8] = {      // x⁹ + x⁴ + 1, on the sign of each symbol after the first ten
        var r = 0xE4; return [UInt8](repeating: 0, count: 20) + (0..<182).flatMap { _ -> [UInt8] in let b = r & 1; r = r >> 1 | ((r ^ r >> 4) & 1) << 8; return [UInt8(b), 0] }
    }()
    init(_ wide: Bool) { self.wide = wide }
    static func crc6(_ b: ArraySlice<UInt8>) -> Int { b.reduce(0x3F) { c, x in let t = Int(x) ^ c >> 5 & 1; return (c << 1 & 0x3F) ^ (t == 1 ? 0x27 : 0) } }
    func frame(_ get: (Int) -> Float, at: Int) {
        let s = (0..<48).flatMap { k -> [Float] in let v = Bits.soft(get(k)); return [Self.mix[2 * k] == 1 ? -v.0 : v.0, Self.mix[2 * k + 1] == 1 ? -v.1 : v.1] }
        let l = (0..<8).map { UInt8(s[20 + 2 * $0] > 0 ? 1 : 0) }; guard (l[0] ^ l[1] ^ l[2] ^ l[3]) == l[7] else { return }
        var b: [Float] = [], n = 0
        for i in 0..<60 { if n % 6 == 5, n < 72 { b.append(0); n += 1 }; b.append(s[36 + (i / 12) + (i % 12) * 5]); n += 1 }
        b += [Float](repeating: 0, count: 80 - b.count)
        let d = Bits.viterbi(b, polys: (0b11001, 0b10111), k: 5); guard Self.crc6(d[..<26]) == Bits.int(d[26..<32]) else { return }
        // six bits of check are few: at least two frames in a row at the right distance
        let step = 192 * (wide ? 10 : 20), near = (at - last) % step, follows = at - last < 9 * step && min(near, step - near) < 12
        if at - last > 48000 * 3 { close() }
        if !follows { parts = [:] }; last = at
        if follows, told != nil, open, l[4] == 1, l[5] == 1 {
            var f: [VoiceFrame] = []
            for n in 0..<4 {
                var b: [UInt8] = []; for i in (48 + 36 * n)..<(84 + 36 * n) { let v = Bits.soft(get(i)), top: UInt8 = v.0 > 0 ? 1 : 0; b.append(top ^ Self.mix[2 * i]); b.append(v.1 > 0 ? 1 : 0) }
                f.append(VoiceFrame(kind: .half, bits: b))
            }
            out.voice?(f, "NXDN\(wide)")
        }
        let r = Bits.int(d[2..<8]), part = 3 - Bits.int(d[0..<2]); if r != ran { parts = [:]; ran = r }
        parts[part] = Array(d[8..<26]); guard parts.count == 4 else { return }; out.beat?("NXDN")
        let m = Bits.bytes((0..<4).flatMap { parts[$0]! }); parts = [:]
        guard m[0] & 63 == 1 else { if m[0] & 63 == 8 { close() }; return }
        let from = Int(m[3]) << 8 | Int(m[4]), to = Int(m[5]) << 8 | Int(m[6]), g = m[2] & 0x80 == 0
        let c = DigitalCall(mode: "NXDN", key: "nxdn\(wide)", from: "\(from)", to: (g ? "TG " : "") + "\(to)", text: "RAN \(r) · \(from) → \(g ? "TG " : "")\(to)", detail: (wide ? "9600 bit/s" : "4800 bit/s") + (m[7] >> 6 == 0 ? "" : " · cifrato"))
        open = m[7] >> 6 == 0 && m[2] & 7 != 3                  // 3: the full rate codec, which nobody has published
        if c != told { close(); told = c; out.emit?(c) }
    }
    private func close() { if var c = told { c.done = true; out.emit?(c); told = nil } }
}

/// APCO P25 phase 1: network code in every frame, addresses in the voice frames.
final class P25 {
    let out = DigitalVoice.Out(); private var told: DigitalCall?, nac = -1, secret = false, clear = false, held: [VoiceFrame] = []
    static let gen: [UInt64] = {        // BCH (63,16): one row per data bit
        let g: UInt64 = 0o6331141367235453
        return (0..<16).map { b in var r = UInt64(1) << (62 - b); for i in stride(from: 62, through: 47, by: -1) where r >> UInt64(i) & 1 == 1 { r ^= g << UInt64(i - 47) }; return UInt64(1) << (62 - b) | r }
    }()
    static func nid(_ d: Int) -> UInt64 { (0..<16).reduce(0) { d >> (15 - $1) & 1 == 1 ? $0 ^ gen[$1] : $0 } }
    private static func mul(_ a: Int, _ b: Int) -> Int { var a = a, b = b, r = 0; while b > 0 { if b & 1 == 1 { r ^= a }; a <<= 1; if a > 63 { a ^= 0x43 }; b >>= 1 }; return r }
    /// Remainders of the Reed-Solomon word at the first `n` powers: all zero if it is right.
    static func right(_ w: [Int], _ n: Int) -> Bool { var a = 1; for _ in 0..<n { a = mul(a, 2); if w.reduce(0, { mul($0, a) ^ $1 }) != 0 { return false } }; return true }
    func frame(_ get: (Int) -> Float) {
        // two status bits every 70: they are skipped
        func bits(_ a: Int, _ b: Int) -> [UInt8] { (a / 2..<b / 2).flatMap { k -> [UInt8] in if k % 36 == 35 { return [] }; let s = Bits.soft(get(k)); return [s.0 > 0 ? 1 : 0, s.1 > 0 ? 1 : 0] } }
        let raw = bits(48, 114); guard raw.count == 64 else { return }
        let x = raw[..<63].reduce(UInt64(0)) { $0 << 1 | UInt64($1) }; var best = (64, 0)
        for n in 0..<4096 { for u in [0, 3, 5, 7, 10, 12, 15] { let e = (Self.nid(n << 4 | u) ^ x).nonzeroBitCount; if e < best.0 { best = (e, n << 4 | u) } } }
        guard best.0 <= 8 else { return }; out.beat?("P25")
        let code = best.1 >> 4, unit = best.1 & 15; if code != nac { close(); nac = code; secret = false; clear = false; held = [] }
        if unit == 5 || unit == 10 {
            // nine pieces of voice; they wait for the half that says whether they are encrypted
            if !secret { held += [114, 262, 452, 640, 830, 1020, 1208, 1398, 1578].map { VoiceFrame(kind: .full, bits: bits($0, $0 + 148)) } }
            defer { if clear { out.voice?(held, "P25"); held = [] } else if held.count > 27 { held = [] } }
            var w: [Int] = []
            for a in [410, 600, 788, 978, 1168, 1356] {
                var b = bits(a, a + 44); guard b.count >= 40 else { return }; b = Array(b[..<40])
                for i in 0..<4 { _ = Bits.hamming(&b, (0..<10).map { 10 * i + $0 }, [[0, 1, 2, 5], [0, 1, 3, 5], [0, 2, 3, 4], [1, 2, 3, 4]]); w.append(Bits.int(b[(10 * i)..<(10 * i + 6)])) }
            }
            if unit == 10 { if Self.right(w, 8) { let alg = w[12] << 2 | w[13] >> 4; if alg != 0x80, !secret { secret = true; clear = false; held = []; again() } else if alg == 0x80 { secret = false; clear = true } }; return }
            guard Self.right(w, 12) else { return }
            let b = Bits.bytes(w[..<12].flatMap { v in (0..<6).map { UInt8(v >> (5 - $0) & 1) } }), from = Int(b[6]) << 16 | Int(b[7]) << 8 | Int(b[8])
            let to = b[0] == 0 ? "TG \(Int(b[4]) << 8 | Int(b[5]))" : "\(Int(b[3]) << 16 | Int(b[4]) << 8 | Int(b[5]))"; guard b[0] == 0 || b[0] == 3, from > 0 else { return }
            tell(DigitalCall(mode: "P25", key: "p25", from: "\(from)", to: to, text: String(format: "NAC %03X · ", code) + "\(from) → \(to)", detail: secret ? "cifrato" : ""))
        } else if unit == 3 || unit == 15 { close(); held = []; clear = false; secret = false } else if told == nil { tell(DigitalCall(mode: "P25", key: "p25", text: String(format: "NAC %03X", code))) }
    }
    private func again() { if var c = told { c.detail = "cifrato"; tell(c) } }
    private func tell(_ c: DigitalCall) { if c != told { if let o = told, o.from != nil, o.from != c.from { close() }; told = c; out.emit?(c) } }
    private func close() { if var c = told { c.done = true; out.emit?(c); told = nil } }
}

/// M17: open source digital voice, callsigns in the first frame and again in every group of six.
final class M17 {
    let out = DigitalVoice.Out(); private var parts: [Int: [UInt8]] = [:], told: DigitalCall?, last = -1_000_000, kind = 0
    static let mix: [UInt8] = Bits.of([0xD6, 0xB5, 0xE2, 0x30, 0x82, 0xFF, 0x84, 0x62, 0xBA, 0x4E, 0x96, 0x90, 0xD8, 0x98, 0xDD, 0x5D, 0x0C, 0xC8, 0x52, 0x43, 0x91, 0x1D, 0xF8, 0x6E, 0x68, 0x2F, 0x35, 0xDA, 0x14, 0xEA, 0xCD, 0x76, 0x19, 0x8D, 0xD5, 0x80, 0xD1, 0x33, 0x87, 0x13, 0x57, 0x18, 0x2D, 0x29, 0x78, 0xC3])
    private func soft(_ get: (Int) -> Float) -> [Float] {
        let r = (0..<184).flatMap { k -> [Float] in let v = Bits.soft(get(8 + k)); return [v.0, v.1] }
        return (0..<368).map { i in let j = (45 * i + 92 * i * i) % 368; return Self.mix[j] == 1 ? -r[j] : r[j] }
    }
    func header(_ get: (Int) -> Float, at: Int) {
        let s = soft(get); var b: [Float] = [], n = 0
        for i in 0..<488 { if i % 61 % 4 == 2 || n >= 368 { b.append(0) } else { b.append(s[n]); n += 1 } }
        if lsf(Bits.bytes(Array(Bits.viterbi(b, polys: (0b11001, 0b10111), k: 5)[..<240]))) { last = at }
    }
    func stream(_ get: (Int) -> Float, at: Int) {
        let all = soft(get), h = Bits.hard(all); var d: [UInt8] = []
        for i in 0..<4 { guard let (v, _) = Bits.golay24(h[(24 * i)..<(24 * i + 24)]) else { return }; d += (0..<12).map { UInt8(v >> (11 - $0) & 1) } }
        let b = Bits.bytes(d), n = Int(b[5] >> 5); guard n < 6 else { return }
        // the word is short and the code forgiving: noise passes now and then, but not in step with the frames
        let near = (at - last) % 1920, follows = at - last < 48000 && min(near, 1920 - near) < 12; if at - last > 48000 { kind = 0; parts = [:]; last = at } else if follows { last = at }
        if follows, kind == 2 || kind == 3 {
            var c: [Float] = [], n = 96; for i in 0..<296 { if i % 12 == 11 { c.append(0) } else { c.append(all[n]); n += 1 } }
            let v = Bits.viterbi(c, polys: (0b11001, 0b10111), k: 5), one = Array(v[16..<80])
            out.voice?(kind == 2 ? [VoiceFrame(kind: .m17, bits: one), VoiceFrame(kind: .m17, bits: Array(v[80..<144]))] : [VoiceFrame(kind: .m17Slow, bits: one)], "M17")
        }
        parts[n] = Array(b[..<5]); if parts.count == 6 { lsf((0..<6).flatMap { parts[$0]! }); parts = [:] }
    }
    static func call(_ b: ArraySlice<UInt8>) -> String {
        var v = b.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }; if v == 0xFFFF_FFFF_FFFF { return "ALL" }
        let a = Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-/."); var s = ""; guard v < 262_144_000_000_000 else { return "#" + String(v - 262_144_000_000_000, radix: 16).uppercased() }
        while v > 0 { s.append(a[Int(v % 40)]); v /= 40 }; return s.trimmingCharacters(in: .whitespaces)
    }
    @discardableResult private func lsf(_ b: [UInt8]) -> Bool {
        guard Bits.ccitt(b[..<28], start: 0xFFFF, poly: 0x5935) == UInt16(b[28]) << 8 | UInt16(b[29]) else { return false }; out.beat?("M17")
        let to = Self.call(b[0..<6]), from = Self.call(b[6..<12]), type = b[13] >> 1 & 3, safe = b[13] >> 3 & 3; guard !from.isEmpty else { return false }; kind = safe == 0 ? Int(type) : 0
        let c = DigitalCall(mode: "M17", key: "m17" + from, from: from, to: to, text: "\(from) → \(to)", detail: ["", "dati", "voce", "voce e dati"][Int(type)] + (safe == 0 ? "" : " · cifrato"))
        if c != told { if var o = told { o.done = true; out.emit?(o) }; told = c; out.emit?(c) }
        return true
    }
}
