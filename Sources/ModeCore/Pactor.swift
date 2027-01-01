import Foundation

/// Amplitude of tones every 25 Hz, every 1.25 ms, with windows of 10 and 5 ms: used by all the packet FSK modes, which must be searched across the whole band.
final class ToneBank {
    static let low = 250, step = 25, count = 120, hop = 10          // from 250 to 3225 Hz
    static let keep = 1000                                          // steps kept from the previous round
    private var tail = [Float](repeating: 0, count: 80), at = 0
    private static let table: [C] = (0..<320).map { let a = -2 * Double.pi * Double($0) / 320; return C(re: Float(cos(a)), im: Float(sin(a))) }
    private(set) var slow = [[Float]](repeating: [], count: count), fast = [[Float]](repeating: [], count: count)
    private(set) var base = 0                                       // absolute step of the first element
    var end: Int { base + slow[0].count }

    func push(_ x: [Float]) {
        let y = tail + x, n = (y.count - 80) / Self.hop; guard n > 0 else { tail = y; return }
        let drop = max(0, slow[0].count - Self.keep), lock = NSLock(); var a = slow, b = fast
        DispatchQueue.concurrentPerform(iterations: 8) { part in
            for t in stride(from: part, to: Self.count, by: 8) {
                let m = (Self.low + t * Self.step) / 25; var s = [C](repeating: C(), count: y.count + 1), z = C()
                for i in y.indices { let w = Self.table[(at + i) * m % 320]; z.re += y[i] * w.re; z.im += y[i] * w.im; s[i + 1] = z }
                var p = [Float](), q = [Float](); p.reserveCapacity(n); q.reserveCapacity(n)
                for k in 0..<n {
                    let o = k * Self.hop; p.append(C(re: s[o + 80].re - s[o].re, im: s[o + 80].im - s[o].im).mag)
                    q.append(C(re: s[o + 40].re - s[o].re, im: s[o + 40].im - s[o].im).mag)
                }
                lock.lock(); a[t] = Array(a[t].dropFirst(drop)) + p; b[t] = Array(b[t].dropFirst(drop)) + q; lock.unlock()
            }
        }
        slow = a; fast = b; base += drop
        tail = Array(y[(n * Self.hop)...]); at = (at + n * Self.hop) % 8000
    }
    static func hz(_ t: Int) -> Double { Double(low + t * step) }
}

/// PACTOR-1 listening: 0.96 s packets (96 bits at 100 baud or 192 at 200) every 1.25 s, 200 Hz shift, CRC-16.
/// Source: ARRL, "PACTOR" (protocol specification); Huffman table compared with T. Sailer's hf (hfkernel/fsk/pactor.c).
final class PactorReader {
    static let mode = "PACTOR-1"
    /// Length and code (the first bit sent is the least significant) of each character.
    static let huffman: [(len: Int, code: Int)] = """
        15:31cf 15:51cf 15:11cf 15:61cf 15:21cf 15:41cf 15:1cf 15:7f0f 15:3f0f 15:5f0f 6:2c 15:1f0f 15:6f0f 6:c 15:2f0f 15:4f0f
        15:770f 15:370f 15:570f 15:170f 15:670f 15:270f 15:470f 15:70f 15:7b0f 15:3b0f 15:71cf 15:5b0f 10:263 15:1b0f 15:f0f 15:7f63
        2:1 11:5cf 12:363 13:1b14 13:13a8 12:b63 12:9cf 12:763 9:1b3 9:73 12:314 12:7cf 7:53 11:7a8 7:13 11:3cf
        8:0e3 9:14 10:168 10:368 10:0e8 10:2a8 10:2e8 10:1e8 10:3e8 10:128 11:714 14:b0f 13:ba8 10:10f 12:fcf 10:2b3
        13:3a8 8:94 8:f3 8:8f 7:58 8:3 8:33 11:728 10:114 8:4f 10:183 10:b3 9:173 9:af 9:f 9:28
        9:68 10:3af 9:83 7:6f 8:2f 10:383 10:63 10:a8 13:1ba8 14:2b14 9:cf 15:b14 14:2b0f 15:4b14 15:3f63 12:30f
        15:5f63 5:2 7:30 6:32 5:1c 3:6 7:70 6:38 6:8 4:b 11:328 7:54 6:10 6:34 4:a 6:12
        8:43 10:1af 4:7 5:4 5:0 5:1f 8:c3 7:18 10:163 10:1a8 7:23 15:1f63 15:6f63 15:2f63 15:4f63 15:f63
        """.split { $0 == " " || $0 == "\n" }.map { let p = $0.split(separator: ":"); return (Int(p[0])!, Int(p[1], radix: 16)!) }
    private static let codes: [Int: Int] = Dictionary(uniqueKeysWithValues: huffman.indices.map { (huffman[$0].len << 16 | huffman[$0].code, $0) })
    static let accents: [Int: Character] = [0x84: "ä", 0x94: "ö", 0x81: "ü", 0x8E: "Ä", 0x99: "Ö", 0x9A: "Ü", 0xE1: "ß"]
    private static let short: [Int: Int] = [14: 0x84, 15: 0x94, 16: 0x81, 20: 0x8E, 21: 0x99, 22: 0x9A, 23: 0xE1]

    struct Packet { let step: Int, tone: Int, baud: Int, data: [UInt8], status: UInt8, breakIn: Bool, power: Float; var sure = false }

    /// Data → character codes. Nil: unknown compression.
    static func unpack(_ d: [UInt8], _ status: UInt8) -> [Int]? {
        switch status & 0x0C {
        case 0: return d.filter { $0 != 0x1E }.map(Int.init)
        case 4:
            var o: [Int] = [], v = 0, n = 0
            for i in 0..<d.count * 8 {
                v |= Int(d[i >> 3] >> (i & 7) & 1) << n; n += 1
                if let c = codes[n << 16 | v] { if c != 0x1E { o.append(short[c] ?? c) }; v = 0; n = 0 } else if n > 15 { break }
            }
            return o
        default: return nil
        }
    }
    /// In the codes of a conversation, where one or more packets were lost: " … " in the text.
    static let lost = -1
    static func show(_ c: [Int]) -> String {
        var t = ""
        for i in c.indices where !(c[i] == 10 && i > 0 && c[i - 1] == 13) {
            let v = c[i]; if v == lost { t += " … " } else if v != 0, v != 7 { t.append(v == 10 || v == 13 ? "\n" : v >= 32 && v < 127 ? Character(UnicodeScalar(UInt8(v))) : accents[v] ?? "·") }
        }
        return t
    }

    // MARK: search
    private var from = 80, packets: [Packet] = [], sessions: [Session] = [], ids = 7_500_000, calls: [(String, Double)] = []
    private struct Session {
        let id: Int, start: Double; var tone: Double, last: Double, count = -1, codes: [Int] = [], prev: [Int] = [], from: String? = nil, to: String? = nil, baud = 100, odd = false, fresh = true, ended = false, lost = false      // `ended`: the end of the link was heard, and nothing was lost after the last letter
        var step = -1, cycle = 768                  // step of the last packet heard; steps from one packet to the next (1000 ARQ, 1120 long path, 768 broadcast), the shortest until seen
    }

    /// `now` = time of the end of the audio given to the bank.
    func push(_ b: ToneBank, now: Double) -> (hits: [Hit], reads: [Reading]) {
        let time = { (s: Int) in now - Double(b.end - s) * 0.00125 }
        var found: [Packet] = [], called: [(step: Int, tone: Int, to: String)] = []; let lock = NSLock()
        let first = max(from, b.base), end = b.end - 800; guard end > first else { return ([], []) }
        from = end
        DispatchQueue.concurrentPerform(iterations: ToneBank.count - 8) { t in
            let lo = b.slow[t], hi = b.slow[t + 8], lo2 = b.fast[t], hi2 = b.fast[t + 8]; var mine: [Packet] = [], ring: [(Int, Int, String)] = []
            for s in first..<end {
                let o = s - b.base
                // the first bits alternate: 0x55 straight or inverted, or the CS3 of whoever takes over
                for baud in [100, 200] {
                    let gap = baud == 100 ? 8 : 4, x = baud == 100 ? lo : lo2, y = baud == 100 ? hi : hi2
                    let bit = { (k: Int) -> Bool in y[o + k * gap] > x[o + k * gap] }
                    let p0 = bit(0); var k = 1; while k < 8, bit(k) == (p0 != (k & 1 == 1)) { k += 1 }
                    if k == 8 {
                        if baud == 100, let c = Self.call(lo, hi, lo2, hi2, o, p0) { ring.append((s, t, c)) }
                        if let p = Self.packet(x, y, o + 8 * gap, gap, baud == 100 ? 11 : 23) { mine.append(Packet(step: s, tone: t, baud: baud, data: p.0, status: p.1, breakIn: false, power: p.2)) }
                    }
                }
                let q0 = hi[o] > lo[o]; var k = 1
                while k < 12, (hi[o + k * 8] > lo[o + k * 8]) == (q0 != ((0x34B >> k & 1) != (0x34B & 1))) { k += 1 }
                if k == 12 {
                    if let p = Self.packet(lo, hi, o + 128, 8, 10) { mine.append(Packet(step: s, tone: t, baud: 100, data: p.0, status: p.1, breakIn: true, power: p.2)) }
                    if let p = Self.packet(lo2, hi2, o + 96, 4, 21) { mine.append(Packet(step: s, tone: t, baud: 200, data: p.0, status: p.1, breakIn: true, power: p.2)) }
                }
            }
            lock.lock(); found += mine; called += ring; lock.unlock()
        }
        // the same packet can be read from several instants and, if strong, also from distant tones: the most intense counts
        var new: [Packet] = []
        for g in Self.groups(found, { ($0.step, $0.tone) }, same: { $0.data == $1.data && $0.status == $1.status && $0.baud == $1.baud }) {
            let q = g.max { $0.power < $1.power }!, tone = q.tone
            new.append(Packet(step: g.reduce(0) { $0 + $1.step } / g.count, tone: tone, baud: q.baud, data: q.data, status: q.status, breakIn: q.breakIn, power: q.power))
        }
        var hits: [Hit] = [], reads: [Reading] = []
        for g in Self.groups(called, { ($0.step, $0.tone) }, same: { $0.to == $1.to }) {
            let q = g[g.count / 2], at = time(q.step), f = ToneBank.hz(q.tone) + 100; hits.append(hit(f))
            guard !calls.contains(where: { $0.0 == q.to && at - $0.1 < 30 }) else { continue }     // the call repeats at every round
            calls.append((q.to, at)); calls.removeAll { at - $0.1 > 120 }; ids += 1
            var r = Reading(id: ids, mode: Self.mode, start: at, freq: f, snr: nil, text: q.to, from: nil, to: q.to, grid: nil); r.detail = "chiamata"; reads.append(r)
        }
        packets += new; packets.sort { $0.step < $1.step }
        // the 16-bit CRC matches by chance now and then, and here it is tried everywhere: two are needed, correctly spaced, on the same frequency
        for i in packets.indices where !packets[i].sure {
            packets[i].sure = packets.indices.contains { j in
                let a = packets[i], c = packets[j], d = abs(a.step - c.step)
                // same format and same speed; same counter only if it is the same thing repeated
                guard a.status & 0x3C == c.status & 0x3C, a.baud == c.baud, a.status & 3 != c.status & 3 || a.data == c.data else { return false }
                guard j != i, abs(packets[i].tone - packets[j].tone) <= 1, d > 700, d < 10_500 else { return false }
                return [1000, 1120, 768].contains { c in let r = d % c; return min(r, c - r) <= 6 }      // short, long, FEC
            }
        }
        for p in packets where p.sure { let t = time(p.step); if take(p, t) { hits.append(hit(ToneBank.hz(p.tone) + 100)) } }
        packets.removeAll { b.end - $0.step > 12_000 }
        for i in sessions.indices where sessions[i].fresh {
            if sessions[i].from == nil { sessions[i].from = Streamed.sender(Self.show(sessions[i].codes), ended: sessions[i].ended) }
            sessions[i].fresh = false; let s = sessions[i]; guard !s.codes.isEmpty else { continue }
            let plain = s.codes.filter { $0 >= 32 && $0 < 127 || $0 == 10 || $0 == 13 || $0 == Self.lost || Self.accents[$0] != nil }.count, clear = plain * 10 >= s.codes.count * 9
            var r = Reading(id: s.id, mode: Self.mode, start: s.start, freq: s.tone, snr: nil, text: clear ? Self.show(s.codes) : "", from: s.from, to: s.to, grid: nil)
            r.detail = "\(s.baud) baud, " + (s.odd ? "compressione sconosciuta" : clear ? "CRC corretto" : "dati compressi o binari, CRC corretto"); r.done = false; r.ended = s.ended; if clear { reads.append(r) }
            hits.append({ var h = hit(s.tone); h.detail = r.detail; return h }())
        }
        sessions.removeAll { now - $0.last > 60 }
        return (hits, reads)
    }
    private func hit(_ f: Double) -> Hit { Hit(mode: Self.mode, lo: f - 150, hi: f + 150, certainty: .verified, score: 2, detail: "pacchetti letti, CRC corretto") }

    private var used = Set<Int>()
    /// Puts the packet in its conversation; false if already seen.
    private func take(_ p: Packet, _ t: Double) -> Bool {
        let key = p.step * 128 + p.tone; guard used.insert(key).inserted else { return false }
        if used.count > 500 { used = Set(used.sorted().suffix(200)) }
        let f = ToneBank.hz(p.tone) + 100
        let i: Int
        if let k = sessions.firstIndex(where: { abs($0.tone - f) <= 40 }) { i = k } else { ids += 1; sessions.append(Session(id: ids, start: t, tone: f, last: t)); i = sessions.count - 1 }
        if t - sessions[i].last > 2 { sessions[i].lost = true }; sessions[i].last = max(t, sessions[i].last); sessions[i].baud = p.baud; sessions[i].fresh = true
        // packets lost since the last one heard (ticket #6): the counter tells one to three, the time tells four, or a multiple of four
        let n = Int(p.status & 3), d = p.step - sessions[i].step, heard = sessions[i].step >= 0 && d > 0, a = (n - sessions[i].count) & 3
        if heard { sessions[i].step = p.step; if let c = [1000, 1120, 768].first(where: { abs(d - $0) <= 8 }) { sessions[i].cycle = c } } else if sessions[i].step < 0 { sessions[i].step = p.step }
        let missed = heard ? max(0, Int((Double(d) / Double(sessions[i].cycle)).rounded()) - 1) : 0, counted = heard && sessions[i].count >= 0
        if p.status & 0x80 != 0 {
            if counted, a >= 2 { sessions[i].lost = true }
            if !sessions[i].lost { sessions[i].ended = true }
            // end of the link: callsign backwards, at 200 baud with each bit doubled
            var b = p.data; if p.baud == 200 { b = stride(from: 0, to: b.count - 1, by: 2).map { k in (0..<8).reduce(UInt8(0)) { v, j in v | ((UInt16(p.data[k + 1]) << 8 | UInt16(p.data[k])) >> UInt16(2 * j) & 1 == 1 ? 1 << UInt8(j) : 0) } } }
            let c = String(b.reversed().compactMap { $0 >= 47 && $0 < 91 ? Character(UnicodeScalar($0)) : nil }).drop { $0 == "U" && b.last == 0x55 }
            if SpokenCalls.valid(String(c)), sessions[i].from == nil { sessions[i].from = String(c) }
            return true
        }
        guard let c = Self.unpack(p.data, p.status) else { sessions[i].odd = true; return true }
        sessions[i].odd = false
        let old = sessions[i].prev, again = n == sessions[i].count && (p.breakIn ? old == c : c.starts(with: old) || old.starts(with: c))
        // the same counter with other letters is a new packet only if three were lost before it, four cycles; sooner, it is a repetition that matched the CRC by chance (seen in fading)
        if counted, !p.breakIn, a == 0, !again, missed < 3 { return true }
        // a repetition comes back a cycle later, or more if the ones between were not heard: after four cycles it may also be a new packet, with three lost before it.
        // Whoever breaks in has a counter of its own, and starts right after the last packet of the other station.
        let gone = p.breakIn ? !again && heard && d > 1400 : counted && (again ? missed >= 3 : a != 1 || missed >= 4)
        if gone { sessions[i].lost = true; if let l = sessions[i].codes.last, l != Self.lost { sessions[i].codes.append(Self.lost) } }
        if again {
            // repetition; it may carry more if the speed has changed
            if c.count > old.count { sessions[i].codes += c[old.count...]; sessions[i].prev = c }
            if !gone, sessions[i].prev == c { sessions[i].lost = false }
            return true
        }
        if !c.isEmpty { sessions[i].ended = false; sessions[i].lost = false }
        if p.breakIn, sessions[i].codes.last.map({ $0 != 10 && $0 != 13 }) ?? false { sessions[i].codes.append(10) }
        // the caller's first packet: level, its callsign, new line
        if sessions[i].codes.isEmpty, let cr = c.firstIndex(of: 13), cr > 3 {
            let w = Self.show(Array(c[1..<cr])); if let q = c.first, q >= 48, q < 58, SpokenCalls.valid(w) { sessions[i].from = w }
        }
        sessions[i].count = n; sessions[i].prev = c; sessions[i].codes += c
        if sessions[i].codes.count > 6000 { sessions[i].codes.removeFirst(2000) }
        if sessions[i].to == nil { sessions[i].to = calls.last { t - $0.1 < 60 }?.0 }
        return true
    }

    /// `n` octets with the CRC, straight or inverted; first with the amplitudes as they are, then levelled if one tone is attenuated.
    private static func packet(_ x: [Float], _ y: [Float], _ o: Int, _ gap: Int, _ n: Int) -> ([UInt8], UInt8, Float)? {
        var a: Float = 0, b: Float = 0; var weak: Float = 0
        for i in 0..<n * 8 { let k = o + i * gap; if y[k] > x[k] { b += y[k]; weak += x[k] } else { a += x[k]; weak += y[k] } }
        // in noise the two tones share the energy: (strong − weak)/(sum) = 0.41
        guard a + b - weak > 0.5 * (a + b + weak) else { return nil }
        for g in a > 0 && b > 0 ? [Float(1), sqrt(a / b)] : [] {
            var d = [UInt8](repeating: 0, count: n); for i in 0..<n * 8 where y[o + i * gap] * g > x[o + i * gap] { d[i >> 3] |= 1 << UInt8(i & 7) }
            for inv in [UInt8(0), 255] {
                let e = d.map { $0 ^ inv }, c = Fsk.crc(e.dropLast(2))
                if UInt8(c & 255) == e[n - 2], UInt8(c >> 8) == e[n - 1], Set(e).count > 2 { return (Array(e.dropLast(3)), e[n - 3], a + b) }
            }
        }
        return nil
    }
    /// Call: callsign in 8 octets at 100 baud and the first 6 again at 200 baud. They count only if they say the same thing.
    private static func call(_ x: [Float], _ y: [Float], _ x2: [Float], _ y2: [Float], _ o: Int, _ high: Bool) -> String? {
        let byte = { (k: Int) -> UInt8 in (0..<8).reduce(UInt8(0)) { v, j in let p = o + 64 + (k * 8 + j) * 8; return (y[p] > x[p]) == high ? v | 1 << UInt8(j) : v } }
        var c = [UInt8](); let up = { (v: UInt8) in v >= 65 && v <= 90 || v >= 47 && v <= 57 }
        for k in 0..<8 { var v = byte(k); if k == 0, !up(v) { v = ~v }; guard up(v) || k > 2 && v == 15 else { return nil }; c.append(v) }
        let w = c.prefix { $0 != 15 }; guard c.dropFirst(w.count).allSatisfy({ $0 == 15 }) else { return nil }
        let s = String(decoding: w, as: UTF8.self); guard SpokenCalls.valid(s) else { return nil }
        var same = 0; for i in 0..<48 { let p = o + 576 + i * 4; let bit = c[i >> 3] >> UInt8(i & 7) & 1 == 1, seen = (y2[p] > x2[p]) == high; if bit == seen { same += 1 } }
        return same >= 38 ? s : nil
    }
    private static func groups<T>(_ v: [T], _ at: (T) -> (Int, Int), same: (T, T) -> Bool) -> [[T]] {
        var g: [[T]] = []
        for p in v.sorted(by: { at($0) < at($1) }) {
            if let i = g.lastIndex(where: { q in q.contains { abs(at($0).0 - at(p).0) <= 12 && abs(at($0).1 - at(p).1) <= 20 && same($0, p) } }) { g[i].append(p) } else { g.append([p]) }
        }
        return g
    }
}

/// The packet FSK modes, always listening on the same tone bank.
final class ArqReaders {
    private let bank = ToneBank(), pactor = PactorReader(), sitor = SitorAReader()
    func push(_ x: [Float], now: Double) -> (hits: [Hit], reads: [Reading]) {
        bank.push(x); let a = pactor.push(bank, now: now), b = sitor.push(bank, now: now); return (a.hits + b.hits, a.reads + b.reads)
    }
}
