import Foundation

/// Continuous-phase FSK demodulator, on several centres and sampling instants together.
/// Each bit is decided by looking also at the two before and the two after: continuous phase ties the neighbouring tones and is worth about 3 dB over the single bit.
final class FskBank {
    struct Lane { var bits: [Float] = [], first = 0 }        // decisions −1…1 (positive = high tone); `first`: number of the first bit
    let rate: Double, T: Double, shift: Double, centers: [Double], phases: Int, gains: [Float]        // gain 0: single bits, each tone referred to its own level
    private var level: [(Float, Float)]
    var lanes: [Lane]                                        // centre · gain · phase
    private var buf: [Float] = [], base = 0, next = 2
    /// `gains`: weights of the high tone to try, for FM audio with the wrong emphasis.
    init(rate: Double, baud: Double, shift: Double, centers: [Double], phases: Int, gains: [Float] = [1]) {
        self.rate = rate; T = rate / baud; self.shift = shift; self.centers = centers; self.phases = phases; self.gains = gains
        lanes = Array(repeating: Lane(), count: centers.count * gains.count * phases)
        level = Array(repeating: (0, 0), count: lanes.count)
        for i in lanes.indices { lanes[i].first = 2 }
    }
    func index(_ c: Int, _ g: Int, _ p: Int) -> Int { (c * gains.count + g) * phases + p }
    /// Sample at which bit `i` begins in phase `p`.
    func at(_ p: Int, _ i: Int) -> Double { (Double(i) + Double(p) / Double(phases)) * T }

    func push(_ x: [Float]) {
        buf += x
        let end = base + buf.count, last = Int(floor(Double(end - 2) / T)) - 4      // last bit with all its surroundings
        guard last >= next else { return }
        let n = last - next + 1, m = n + 4, from = next - 2                          // two bits on each side are correlated too
        // running sums of each tone: the correlation over any stretch is a difference
        var tones: [Double] = []; for c in centers { for f in [c - shift / 2, c + shift / 2] where !tones.contains(where: { abs($0 - f) < 0.01 }) { tones.append(f) } }
        let of = centers.map { c in [c - shift / 2, c + shift / 2].map { f in tones.firstIndex { abs($0 - f) < 0.01 }! } }
        var cor = [C](repeating: C(), count: tones.count * phases * m)
        var pr = [Float](repeating: 0, count: buf.count + 1), pi = pr
        for (k, f) in tones.enumerated() {
            let w = 2 * Double.pi * f / rate; var a: Float = 0, b: Float = 0
            // the phase rotation restarts from an exact value every 64 samples
            let d = C(re: Float(cos(w)), im: Float(-sin(w))); var r = C()
            buf.withUnsafeBufferPointer { q in for i in 0..<q.count {
                if i & 63 == 0 { let t = (w * Double(base + i)).truncatingRemainder(dividingBy: 2 * .pi); r = C(re: Float(cos(t)), im: Float(-sin(t))) }
                a += q[i] * r.re; b += q[i] * r.im; pr[i + 1] = a; pi[i + 1] = b; r = r * d
            } }
            for p in 0..<phases {
                var was = C()
                for i in 0...m {
                    let u = at(p, from + i) - Double(base), j = Int(u), h = Float(u - Double(j))
                    let v = C(re: pr[j] + (pr[j + 1] - pr[j]) * h, im: pi[j] + (pi[j + 1] - pi[j]) * h)
                    if i > 0 { cor[(k * phases + p) * m + i - 1] = C(re: v.re - was.re, im: v.im - was.im) }
                    was = v
                }
            }
        }
        let half = Double.pi * shift / rate, turn = half * T, ep = C(re: Float(cos(turn)), im: Float(sin(turn))), em = ep.conj      // phase advance in one bit
        var u0 = [C](repeating: C(), count: m), u1 = u0, L = [C](repeating: C(), count: m * 4), R = L
        for c in centers.indices { for p in 0..<phases { for g in gains.indices {
            let k0 = (of[c][0] * phases + p) * m, k1 = (of[c][1] * phases + p) * m, w = gains[g]
            for i in 0..<m {
                let t = (half * at(p, from + i)).truncatingRemainder(dividingBy: 2 * .pi), e = C(re: Float(cos(t)), im: Float(sin(t)))
                u0[i] = cor[k0 + i] * e.conj; let v = cor[k1 + i] * e; u1[i] = C(re: v.re * w, im: v.im * w)
            }
            if w == 0 {
                // with selective fading one tone can arrive much weaker than the other: the threshold follows the two levels
                let q = index(c, g, p); var (h1, h0) = level[q]
                for i in 2..<m - 2 {
                    let a = cor[k1 + i].mag, b = cor[k0 + i].mag; if h1 == 0 { h1 = a; h0 = b }
                    let d = (a - h1 / 2) - (b - h0 / 2)
                    if d > 0 { h1 += 0.06 * (a - h1); h0 = max(h0, 0.08 * h1) } else { h0 += 0.06 * (b - h0); h1 = max(h1, 0.08 * h0) }
                    lanes[q].bits.append(max(-1, min(1, d / max(h1 + h0, 1e-12) * 2)))
                }
                level[q] = (h1, h0); continue
            }
            // sums of the two bits before and the two after, for the four combinations
            for i in 1..<m - 1 {
                L[4 * i] = em * (u0[i] + em * u0[i - 1]); L[4 * i + 1] = em * (u0[i] + ep * u1[i - 1])
                L[4 * i + 2] = ep * (u1[i] + em * u0[i - 1]); L[4 * i + 3] = ep * (u1[i] + ep * u1[i - 1])
                R[4 * i] = u0[i] + ep * u0[i + 1]; R[4 * i + 1] = u0[i] + ep * u1[i + 1]
                R[4 * i + 2] = u1[i] + em * u0[i + 1]; R[4 * i + 3] = u1[i] + em * u1[i + 1]
            }
            let q = index(c, g, p)
            for i in 2..<m - 2 {
                var m0: Float = 0, m1: Float = 0
                for b in 0..<4 {
                    let r0 = u0[i] + ep * R[4 * (i + 1) + b], r1 = u1[i] + em * R[4 * (i + 1) + b]
                    for a in 0..<4 { let l = L[4 * (i - 1) + a]; m0 = max(m0, (l + r0).mag2); m1 = max(m1, (l + r1).mag2) }
                }
                let a = m0.squareRoot(), b = m1.squareRoot()
                lanes[q].bits.append((b - a) / max(a + b, 1e-12))
            }
        } } }
        next = last + 1
        let keep = Int(floor(Double(next - 2) * T)) - 2 - base
        if keep > 0 { buf.removeFirst(keep); base += keep }
    }
}

/// AX.25: HDLC frames at 300 baud (200 Hz shift, any centre) and at 1200 baud Bell 202, from tones to text.
final class PacketDecoder {
    struct Frame { var bytes: [UInt8], start: Double, end: Double, freq: Double, quality: Float, fixed: Int, raw: Int }
    private struct Lane { var flags: [Int] = [], reg = 0, prev = false, done = 2 }
    private let hf = FskBank(rate: FS, baud: 300, shift: 200, centers: stride(from: 400, through: 3000, by: 20).map { Double($0) }, phases: 5, gains: [1, 0])
    private let vhf = FskBank(rate: 3 * FS, baud: 1200, shift: 1000, centers: [1700], phases: 8, gains: [1, 2, 0.5])
    private var states: [[Lane]] = [], tail = [Float](repeating: 0, count: 24), origin: Double?
    private var told: [(bytes: [UInt8], start: Double, end: Double, freq: Double)] = [], id = 20_000_000
    private static let up: [Float] = (0..<48).map { i in let t = (Double(i) - 23.5) / 3; return Float((abs(t) < 1e-9 ? 1 : sin(.pi * t * 0.95) / (.pi * t * 0.95)) * (0.5 - 0.5 * cos(2 * .pi * (Double(i) + 0.5) / 48))) }
    init() { states = [hf, vhf].map { Array(repeating: Lane(), count: $0.lanes.count) } }

    /// `x` ends at time `now` (seconds).
    func push(_ x: [Float], now: Double) -> [Reading] {
        if origin == nil { origin = now - Double(x.count) / FS }
        hf.push(x)
        // three samples for one: at 1200 baud a bit lasts less than seven of them
        let y = tail + x; var z = [Float](repeating: 0, count: 3 * x.count)
        for i in x.indices { for k in 0..<3 { var s: Float = 0; for j in 0..<16 { s += y[i + 23 - j] * Self.up[3 * j + k] }; z[3 * i + k] = s } }
        tail = Array(y.suffix(24)); vhf.push(z)
        var out: [Reading] = []
        for (b, bank) in [hf, vhf].enumerated() { out += choose(scan(bank, b), b == 0 ? "Packet 300" : "Packet 1200") }
        return out
    }

    /// Looks for the 01111110 flags and tries what lies between one and the next.
    private func scan(_ bank: FskBank, _ b: Int) -> [Frame] {
        var out: [Frame] = []
        for c in bank.centers.indices { for g in bank.gains.indices { for p in 0..<bank.phases {
            let q = bank.index(c, g, p); var s = states[b][q]
            let first = bank.lanes[q].first, n = bank.lanes[q].bits.count
            bank.lanes[q].bits.withUnsafeBufferPointer { v in
                for i in (s.done - first)..<n {
                    let l = v[i] > 0; s.reg = (s.reg << 1 | (l == s.prev ? 1 : 0)) & 0xFF; s.prev = l
                    guard s.reg == 0x7E else { continue }
                    let e = first + i                                   // last bit of the flag
                    for f in s.flags where e - f >= 144 {
                        // between f and e: the data bits run from f+1 to e-8; the level before is needed too
                        let d = UnsafeBufferPointer(rebasing: v[(f - first)...(e - 8 - first)])
                        guard let (by, q0, fixed) = Self.frame(d, last: f == s.flags.last, gate: bank.gains[g] == 0 ? 0.46 : 0.25) else { continue }
                        var h = Hasher(); for x in d { h.combine(x > 0) }
                        out.append(Frame(bytes: by, start: (origin ?? 0) + bank.at(p, f - 7) / bank.rate, end: (origin ?? 0) + bank.at(p, e + 1) / bank.rate, freq: bank.centers[c], quality: q0, fixed: fixed, raw: h.finalize()))
                    }
                    s.flags = s.flags.suffix(2).filter { e - $0 < 3400 } + [e]
                }
            }
            s.done = first + n
            let keep = min(n - 1, max(0, (s.flags.first { s.done - $0 < 3400 } ?? s.done) - first))
            if keep > 400 { bank.lanes[q].bits.removeFirst(keep); bank.lanes[q].first += keep; s.flags.removeAll { $0 < first + keep } }
            states[b][q] = s
        } } }
        return out
    }

    /// From levels to bytes; if the CRC does not match, one or two of the least certain bits are flipped.
    private static func frame(_ v: UnsafeBufferPointer<Float>, last: Bool, gate: Float) -> ([UInt8], Float, Int)? {
        var by = [UInt8](); by.reserveCapacity(v.count / 8)
        /// nil if the frame is not whole; the CRC is checked later
        func read(_ a: Int, _ b: Int) -> Bool {
            by.removeAll(keepingCapacity: true)
            var was = (v[0] > 0) != (a == 0 || b == 0), ones = 0, w = 0, k = 0
            for i in 1..<v.count {
                let l = (v[i] > 0) != (i == a || i == b), bit = l == was; was = l
                if bit { ones += 1; if ones > 5 { return false }; w |= 1 << k; k += 1 }
                else { let stuffed = ones == 5; ones = 0; if stuffed { continue }; k += 1 }
                if k == 8 {
                    by.append(UInt8(w)); w = 0; k = 0
                    // addresses are recognised at once: no point in reading the rest if they are not addresses
                    if by.count == 14, !Ax25.address(by[0..<14]) { return false }
                }
            }
            return k == 0 && by.count >= 17 && Ax25.crc(by)
        }
        var q: Float = 0; for x in v { q += abs(x) }; q /= Float(v.count)
        if last, read(-1, -1) { return (by, q, 0) }
        // noise averages 0.15 (0.36 with single bits), a frame at -2 dB is above 0.38 (0.5): no time is wasted on noise
        guard q > gate else { return nil }
        let weak = v.indices.sorted { abs(v[$0]) < abs(v[$1]) }.prefix(12)
        for a in weak where read(a, -1) && Ax25.sure(by) { return (by, q, 1) }
        for (i, a) in weak.enumerated() { for b in weak.prefix(i) where read(a, b) && Ax25.sure(by) { return (by, q, 2) } }
        return nil
    }

    /// The same frame arrives from many centres and instants: one is delivered.
    /// A corrected frame counts only if two different readings, corrected at different points, give the same bytes: the CRC alone can match by chance.
    private func choose(_ f: [Frame], _ mode: String) -> [Reading] {
        var groups: [(f: [Frame], bytes: [UInt8])] = []
        for x in f { if let i = groups.firstIndex(where: { $0.bytes == x.bytes && abs($0.f[0].start - x.start) < 0.3 }) { groups[i].f.append(x) } else { groups.append(([x], x.bytes)) } }
        groups = groups.filter { g in g.f.contains { $0.fixed == 0 } || Set(g.f.map(\.raw)).count >= 2 }
        groups.sort { a, b in let x = a.f.contains { $0.fixed == 0 }, y = b.f.contains { $0.fixed == 0 }; return x != y ? x : a.f.count > b.f.count }
        var out: [Reading] = []
        for g in groups {
            let top = g.f.max { ($0.fixed == 0 ? 1 : 0, $0.quality) < ($1.fixed == 0 ? 1 : 0, $1.quality) }!
            // two stations can transmit together on different frequencies; not on the same one
            guard !told.contains(where: { $0.start < top.end - 0.1 && $0.end > top.start + 0.1 && ($0.bytes == g.bytes || abs($0.freq - top.freq) < 200) }), let a = Ax25(g.bytes) else { continue }
            told.append((g.bytes, top.start, top.end, top.freq)); told.removeAll { top.start - $0.end > 60 }
            var w: Float = 0, s = 0.0; for x in g.f { let k = x.quality * x.quality; w += k; s += Double(k) * x.freq }
            id += 1
            let (text, grid, to) = a.readable
            var r = Reading(id: id, mode: mode, start: top.start, freq: s / Double(max(w, 1e-9)), snr: nil, text: text, from: a.from, to: to, grid: grid)
            r.checked = top.fixed == 0; r.detail = r.checked ? "" : "\(top.fixed) bit corretti"
            out.append(r)
        }
        return out.sorted { $0.start < $1.start }
    }
}

/// An AX.25 frame split into its fields.
struct Ax25 {
    var from = "", dest = "", via: [String] = [], kind = "UI", ui = true, pid: UInt8 = 0xF0, info: [UInt8] = []

    /// CRC-16 CCITT at the end of the bytes.
    static func crc(_ b: [UInt8]) -> Bool { Fsk.crc(b.dropLast(2)) == UInt16(b[b.count - 2]) | UInt16(b[b.count - 1]) << 8 }
    /// A possible address field: six letters, digits and trailing spaces, with the end bit at zero.
    private static func call(_ b: ArraySlice<UInt8>) -> String? {
        var s = "", blank = false
        for x in b.prefix(6) {
            let c = x >> 1
            if x & 1 == 1 { return nil }
            if c == 32 { blank = true; continue }
            guard !blank, c >= 48 && c <= 57 || c >= 65 && c <= 90 else { return nil }
            s.unicodeScalars.append(UnicodeScalar(c))
        }
        return s.count >= 3 ? s : nil
    }
    static func address(_ b: ArraySlice<UInt8>) -> Bool { call(b.prefix(7)) != nil && call(b.dropFirst(7)) != nil && b[b.startIndex + 6] & 1 == 0 }
    /// Stricter conditions for a frame repaired by hand: real callsign and readable text.
    static func sure(_ b: [UInt8]) -> Bool {
        guard let a = Ax25(b), a.ui, a.pid == 0xF0, Qso.isCall(String(a.from.prefix { $0 != "-" })), !a.info.isEmpty else { return false }
        let micE = [0x60, 0x27, 0x1C, 0x1D].contains(a.info[0])
        return a.info.dropFirst(micE ? 9 : 0).allSatisfy { $0 >= 32 && $0 != 127 || $0 == 13 || $0 == 10 }
    }

    /// Whole frame, CRC included.
    init?(_ b: [UInt8]) {
        var i = 0, a: [String] = [], ended = false
        while !ended, i + 7 <= b.count - 2, a.count < 10 {
            guard let c = Self.call(b[i..<i + 7]) else { return nil }
            let s = b[i + 6], n = s >> 1 & 15
            // the asterisk marks who has already repeated the frame
            a.append(c + (n == 0 ? "" : "-\(n)") + (i >= 14 && s & 0x80 != 0 ? "*" : "")); ended = s & 1 == 1; i += 7
        }
        guard ended, a.count >= 2, i < b.count - 2 else { return nil }
        dest = a[0]; from = a[1]; via = Array(a[2...])
        let c = b[i]; i += 1
        if c & 1 == 0 { kind = "I\(c >> 5)\(c >> 1 & 7)"; ui = false }
        else if c & 3 == 1 { kind = ["RR", "RNR", "REJ", "SREJ"][Int(c >> 2 & 3)] + "\(c >> 5)"; ui = false }
        else {
            guard let k = [0x03: "UI", 0x2F: "SABM", 0x6F: "SABME", 0x43: "DISC", 0x63: "UA", 0x0F: "DM", 0x87: "FRMR", 0xAF: "XID", 0xE3: "TEST"][Int(c & 0xEF)] else { return nil }
            kind = k; ui = k == "UI"
        }
        if ui || c & 1 == 0 { guard i < b.count - 2 else { return nil }; pid = b[i]; i += 1 }
        info = Array(b[i..<b.count - 2])
    }
    /// Text for the user, locator, addressee.
    var readable: (text: String, grid: String?, to: String) {
        let head = from + ">" + ([dest] + via).joined(separator: ",")
        guard ui else { return (head + " <" + kind + ">" + (info.isEmpty ? "" : " " + (pid == 0xF0 ? Aprs.clean(info[...]) : String(format: "PID %02X", pid))), nil, dest) }
        guard pid == 0xF0 else { return (head + String(format: " <UI PID %02X, %d byte>", pid, info.count), nil, dest) }
        let a = Aprs.read(info, dest: dest)
        return (head + ": " + (a.text.isEmpty ? "-" : a.text), a.grid, a.to ?? dest)
    }
}

/// APRS content (specification 1.0.1): positions, messages, status, weather, objects.
enum Aprs {
    struct Item { var text: String, grid: String?, to: String? }

    /// Text as it is, without control characters.
    static func clean(_ b: ArraySlice<UInt8>) -> String {
        let s = String(bytes: b, encoding: .utf8) ?? String(b.map { Character(UnicodeScalar($0)) })
        return String(String.UnicodeScalarView(s.unicodeScalars.map { $0.value < 32 || $0.value >= 127 && $0.value < 160 ? " " : $0 })).trimmingCharacters(in: .whitespaces)
    }
    static func locator(_ lat: Double, _ lon: Double, _ n: Int = 6) -> String {
        let a = min(359.9999, max(0, lon + 180)), b = min(179.9999, max(0, lat + 90)), l = Array("ABCDEFGHIJKLMNOPQRSTUVWX")
        let s = "\(l[Int(a / 20)])\(l[Int(b / 10)])\(Int(a / 2) % 10)\(Int(b) % 10)"
        return n == 4 ? s : s + "\(l[Int(a * 12) % 24])\(l[Int(b * 24) % 24])".lowercased()
    }
    private static func place(_ lat: Double, _ lon: Double) -> String { String(format: "%.4f°%@ %.4f°%@", abs(lat), lat < 0 ? "S" : "N", abs(lon), lon < 0 ? "W" : "E") }
    private static func moving(_ knots: Double, _ course: Int) -> String { String(format: "%.0f km/h %d°", knots * 1.852, course) }
    private static func join(_ p: [String]) -> String { p.filter { !$0.isEmpty }.joined(separator: " · ") }

    static func read(_ b: [UInt8], dest: String) -> Item {
        guard let t = b.first else { return Item(text: "") }
        let plain = Item(text: clean(b[...])), body = b[1...]
        switch t {
        case 0x21, 0x3D: return position(body) ?? plain                                                 // ! =
        case 0x2F, 0x40: return b.count > 8 ? position(b[8...]) ?? plain : plain                         // / @ with the time
        case 0x60, 0x27, 0x1C, 0x1D: return micE(b, dest) ?? plain                                       // ` '
        case 0x3A:                                                                                       // : messages
            guard b.count >= 11, b[10] == 0x3A else { return plain }
            let who = clean(b[1..<10]); var m = clean(b[11...]), n = ""
            if let k = m.lastIndex(of: "{"), m.distance(from: k, to: m.endIndex) <= 6 { n = String(m[m.index(after: k)...]); m = String(m[..<k]) }
            return Item(text: "→ \(who): \(m)" + (n.isEmpty ? "" : " [\(n)]"), to: who)
        case 0x3E:                                                                                       // > status
            let s = clean(body); var u = Substring(s)
            if s.count >= 7, s.prefix(6).allSatisfy(\.isNumber), Array(s)[6] == "z" { u = s.dropFirst(7) }
            let g = s.prefix(6).uppercased(), k = Array(g)
            let isGrid = k.count >= 4 && ("A"..."R").contains(k[0]) && ("A"..."R").contains(k[1]) && k[2].isNumber && k[3].isNumber
            if isGrid {
                let six = k.count == 6 && ("A"..."X").contains(k[4]) && ("A"..."X").contains(k[5]), q = Array(s), e = six ? 6 : 4
                if q.count >= e + 2, q[e] == "/" || q[e] == "\\", q.count == e + 2 || q[e + 2] == " " { return Item(text: String(s.dropFirst(e + 2)).trimmingCharacters(in: .whitespaces), grid: six ? String(g.prefix(4)) + g.suffix(2).lowercased() : String(g.prefix(4))) }
            }
            return Item(text: String(u))
        case 0x5F: return b.count > 9 ? weather(clean(b[9...])).map { Item(text: $0) } ?? plain : plain   // _ weather without position
        case 0x3B:                                                                                       // ; objects
            guard b.count > 18, b[10] == 0x2A || b[10] == 0x5F, let p = position(b[18...]) else { return plain }
            return Item(text: "[" + clean(b[1..<10]) + (b[10] == 0x5F ? " ✕" : "") + "] " + p.text, grid: nil)
        case 0x29:                                                                                       // ) fixed points
            guard let e = body.firstIndex(where: { $0 == 0x21 || $0 == 0x5F }), e >= 4, e <= 10, let p = position(b[(e + 1)...]) else { return plain }
            return Item(text: "[" + clean(b[1..<e]) + "] " + p.text, grid: nil)
        case 0x7D: return Item(text: clean(body))                                                        // } third-party traffic
        default:
            // some repeaters put the position after a header
            if let i = b.prefix(40).firstIndex(of: 0x21), let p = position(b[(i + 1)...]) { return Item(text: join([clean(b[..<i]), p.text]), grid: p.grid) }
            return plain
        }
    }

    /// Normal position (`DDMM.mmN/DDDMM.mmE$`) or base-91 compressed.
    static func position(_ s: ArraySlice<UInt8>) -> Item? {
        let b = Array(s); guard let f = b.first else { return nil }
        if f >= 48 && f <= 57 || f == 32 {
            guard b.count >= 19, b[4] == 0x2E, b[14] == 0x2E else { return nil }
            // spaces in place of the last digits say that the position is approximate: the centre is taken
            func deg(_ r: Range<Int>, _ d: Int) -> (Double, Int)? {
                var v = Array(b[r]).filter { $0 != 0x2E }; let blank = v.filter { $0 == 32 }.count
                guard v.dropLast(blank).allSatisfy({ $0 >= 48 && $0 <= 57 }), blank <= 4 else { return nil }
                if blank > 0 { v[v.count - blank] = blank == 4 ? 51 : 53; for i in v.indices where v[i] == 32 { v[i] = 48 } }
                let n = v.map { Double($0 - 48) }, g = n[0..<d].reduce(0) { $0 * 10 + $1 }, m = n[d] * 10 + n[d + 1] + n[d + 2] / 10 + n[d + 3] / 100
                return m < 60 ? (g + m / 60, blank) : nil
            }
            guard let (la, x) = deg(0..<7, 2), let (lo, _) = deg(9..<17, 3), la <= 90, lo <= 180 else { return nil }
            guard [78, 83, 110, 115].contains(b[7]), [69, 87, 101, 119].contains(b[17]) else { return nil }
            let lat = b[7] & 0xDF == 83 ? -la : la, lon = b[17] & 0xDF == 87 ? -lo : lo
            return finish(lat, lon, symbol: b[18], rest: b[19...], exact: x < 2, extra: "")
        }
        // compressed: symbol, 4 + 4 base-91 digits, symbol, course and speed
        guard b.count >= 13, f == 0x2F || f == 0x5C || f >= 65 && f <= 90 || f >= 97 && f <= 106, b[1...8].allSatisfy({ $0 >= 33 && $0 <= 123 }) else { return nil }
        func num(_ i: Int) -> Double { b[i..<i + 4].reduce(0.0) { $0 * 91 + Double($1 - 33) } }
        let lat = 90 - num(1) / 380926, lon = -180 + num(5) / 190463
        guard abs(lat) <= 90, abs(lon) <= 180 else { return nil }
        var extra = "", wind: (Int, Double)?
        if b[10] != 32, b[11] >= 33, b[12] >= 33 {
            let c = Int(b[10]) - 33, s = Double(b[11]) - 33
            if (b[12] - 33) >> 3 & 3 == 2 { extra = String(format: "%.0f m", pow(1.002, Double(c) * 91 + s) * 0.3048) }
            else if c == 90 { extra = String(format: "raggio %.0f km", 2 * pow(1.08, s) * 1.609) }
            else if c >= 0, c < 90 { wind = (c * 4, pow(1.08, s) - 1); if b[9] != 0x5F { extra = moving(wind!.1, wind!.0) } }
        }
        return finish(lat, lon, symbol: b[9], rest: b[13...], exact: true, extra: extra, wind: wind)
    }
    private static func finish(_ lat: Double, _ lon: Double, symbol: UInt8, rest: ArraySlice<UInt8>, exact: Bool, extra: String, wind: (Int, Double)? = nil) -> Item {
        var t = clean(rest), e = [extra]; let g = locator(lat, lon, exact ? 6 : 4)
        if symbol == 0x5F, let w = weather(t, wind: wind) { return Item(text: join([place(lat, lon), w]), grid: g) }
        let a = Array(t)
        if a.count >= 7, a[3] == "/", let c = Int(String(a[0..<3])), let s = Int(String(a[4..<7])), c <= 360 { t = String(a[7...]); if c > 0 || s > 0 { e.append(moving(Double(s), c)) } }
        if let r = t.range(of: "/A=[0-9]{6}", options: .regularExpression) { e.append(String(format: "%.0f m", Double(t[r].dropFirst(3))! * 0.3048)); t.removeSubrange(r) }
        if t.hasPrefix("/") { t.removeFirst() }
        return Item(text: join([place(lat, lon)] + e + [t.trimmingCharacters(in: .whitespaces)]), grid: g)
    }

    /// Weather measurements: wind `ddd/sss`, then a letter and the digits. Nil if there are none.
    static func weather(_ s: String, wind: (Int, Double)? = nil) -> String? {
        var a = Array(s)[...], out: [String] = [], dir: Int?, speed: Double?, gust: Double?
        if a.count >= 7, a[a.startIndex + 3] == "/" { dir = Int(String(a.prefix(3))); speed = Double(String(a.dropFirst(4).prefix(3))); a = a.dropFirst(7) }
        else if let w = wind { dir = w.0; speed = w.1 * 1.15078 }                     // knots → miles
        while let k = a.first {
            let n = k == "b" ? 5 : k == "h" ? 2 : "csgtrpPlLs#".contains(k) ? 3 : 0
            guard n > 0, a.count > n else { break }
            let f = String(a.dropFirst().prefix(n)); guard f.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "-" || $0 == "." || $0 == " ") }) else { break }
            a = a.dropFirst(n + 1); guard let v = Double(f) else { continue }        // dots: instrument absent
            switch k {
            case "c": dir = Int(v)
            case "s": if speed == nil { speed = v }
            case "g": gust = v
            case "t": out.append(String(format: "%.0f °C", (v - 32) / 1.8))
            case "h": out.append(String(format: "umidità %.0f%%", v == 0 ? 100 : v))
            case "b": out.append(String(format: "%.1f hPa", v / 10))
            case "r": if v > 0 { out.append(String(format: "pioggia %.1f mm/h", v * 0.254)) }
            case "p": if v > 0 { out.append(String(format: "pioggia 24 h %.1f mm", v * 0.254)) }
            default: break
            }
        }
        guard !out.isEmpty || speed != nil else { return nil }
        if let v = speed { out.insert("vento " + (dir.map { "\($0)° " } ?? "") + String(format: "%.0f km/h", v * 1.609) + (gust.map { $0 > 0 ? String(format: ", raffiche %.0f", $0 * 1.609) : "" } ?? ""), at: 0) }
        let rest = String(a).trimmingCharacters(in: .whitespaces)
        return join(out + [rest])
    }

    /// Mic-E: the latitude is in the destination, the rest in nine bytes.
    static func micE(_ b: [UInt8], _ dest: String) -> Item? {
        let d = Array(dest.prefix { $0 != "-" }.utf8); guard d.count == 6, b.count >= 9 else { return nil }
        var v: [Int] = []
        for (i, c) in d.enumerated() {
            switch c {
            case 48...57: v.append(Int(c) - 48)
            case 65...74 where i < 3: v.append(Int(c) - 65)
            case 80...89: v.append(Int(c) - 80)
            case 75 where i < 3: v.append(-1)
            case 76, 90: v.append(-1)
            default: return nil
            }
        }
        let blank = v.filter { $0 < 0 }.count
        guard v.dropLast(blank).allSatisfy({ $0 >= 0 }), blank <= 4 else { return nil }
        if blank > 0 { v[6 - blank] = blank == 4 ? 3 : 5; for i in v.indices where v[i] < 0 { v[i] = 0 } }
        let lm = Double(v[2] * 10 + v[3]) + Double(v[4] * 10 + v[5]) / 100; var lat = Double(v[0] * 10 + v[1]) + lm / 60
        guard lm < 60, lat <= 90, b[1...6].allSatisfy({ $0 >= 28 && $0 <= 127 }) else { return nil }
        if d[3] < 80 { lat = -lat }
        var g = Int(b[1]) - 28; if d[4] >= 80 { g += 100 }; if (180...189).contains(g) { g -= 80 } else if (190...199).contains(g) { g -= 190 }
        var m = Int(b[2]) - 28; if m >= 60 { m -= 60 }; let h = Int(b[3]) - 28
        guard g >= 0, g < 180, m < 60, h < 100 else { return nil }
        var mm = Double(m) + Double(h) / 100
        switch blank { case 1: mm = (floor(mm * 10) + 0.5) / 10; case 2: mm = floor(mm) + 0.5; case 3: mm = floor(mm / 10) * 10 + 5; case 4: mm = 30; default: break }
        var lon = Double(g) + mm / 60; if d[5] >= 80 { lon = -lon }
        let dc = Int(b[5]) - 28; var speed = (Int(b[4]) - 28) * 10 + dc / 10, course = dc % 10 * 100 + Int(b[6]) - 28
        if speed >= 800 { speed -= 800 }; if course >= 400 { course -= 400 }
        // short message chosen by the operator: bits at 1 with letters P-Z (standard) or A-K (custom)
        let bits = d[0..<3].reduce(0) { $0 << 1 | ($1 >= 80 || $1 >= 65 && $1 <= 75 ? 1 : 0) }, own = d[0..<3].contains { $0 >= 65 && $0 <= 75 }
        let word = bits == 0 ? "EMERGENCY" : own ? "Custom \(7 - bits)" : ["", "Priority", "Special", "Committed", "Returning", "In service", "En route", "Off duty"][bits]
        var rest = b.count > 9 ? b[9...] : [], alt = ""
        // type of equipment, then optional altitude "xxx}" in base 91
        if let c = rest.first, [0x3E, 0x5D, 0x60, 0x27].contains(c) { rest = rest.dropFirst() }
        if let k = rest.firstIndex(of: 0x7D), k >= rest.startIndex + 3, k <= rest.startIndex + 4, rest[(k - 3)..<k].allSatisfy({ $0 >= 33 && $0 <= 123 }) {
            alt = "\(rest[(k - 3)..<k].reduce(0) { $0 * 91 + Int($1) - 33 } - 10000) m"; rest = rest[(k + 1)...]
        }
        return Item(text: join([place(lat, lon), speed > 0 ? moving(Double(speed), course) : "", alt, word, clean(rest)]), grid: locator(lat, lon, blank < 2 ? 6 : 4))
    }
}
extension Aprs.Item { init(text: String, grid: String? = nil) { self.init(text: text, grid: grid, to: nil) }; init(text: String, to: String) { self.init(text: text, grid: nil, to: to) } }
