import Foundation
import Accelerate

/// Parts shared by the slow modes (WSPR, JT65, JT9): audio memory and places where the sync emerges.
class SlowReader {
    let m: SyncMode, search: SyncSearch, tail: Int
    private(set) var buf: [Float] = [], base = 0
    private var tried: [(f: Double, end: Double, score: Float)] = []
    var dur: Int { Int(Double(m.nsym) * m.sym * FS) }

    init(_ name: String, weak: Float) {
        m = SyncMode.all.first { $0.name == name }!; search = SyncSearch(m); search.weakLimit = weak; tail = Int(6 * FS)
    }
    /// Returns what the sync finds on its own; `read` receives the places to try, strongest first.
    func push(_ x: [Float], _ read: (SyncSearch.Found) -> Bool) -> [SyncSearch.Found] {
        buf += x
        let keep = dur + tail
        if buf.count > keep { base += buf.count - keep; buf.removeFirst(buf.count - keep) }
        let found = search.push(x), now = Double(base + buf.count) / FS
        tried.removeAll { now - $0.end > 60 }
        var got: [SyncSearch.Found] = []
        for w in search.weak {
            if got.contains(where: { abs($0.f - w.f) < 0.8 * m.width && abs($0.end - w.end) < 5 }) { continue }
            // the same place returns at every step: it is retried only if the sync has grown
            if tried.contains(where: { abs($0.f - w.f) < 1.1 * m.spacing && abs($0.end - w.end) < 1.1 * m.sym && w.score < $0.score + 0.01 }) { continue }
            tried.append((w.f, w.end, w.score))
            if read(w) { got.append(w) }
        }
        return found
    }
    /// Baseband around `f`, with `lead` extra seconds before and after. Samples at FS/step.
    func cut(_ f: Double, from: Double, seconds: Double, step: Int, win: [Float]) -> [C] {
        let a = Int(from * FS) - base - win.count / 2, n = Int(seconds * FS) + win.count
        var x = [Float](repeating: 0, count: n)
        for i in max(0, -a)..<max(max(0, -a), min(n, buf.count - a)) { x[i] = buf[a + i] }
        return baseband(x, f, win, step: step)
    }
}

enum Slow {
    /// Proof that does not depend on the code: if the tones are the right ones, `n` neighbouring symbols add up in phase (1); with invented tones they do not (1/n).
    static func coherence(_ c: [C], _ n: Int) -> Float {
        var a: Float = 0, b: Float = 1e-20, k = 0
        while k + n <= c.count { var s = C(); for j in k..<k + n { s = s + c[j]; b += c[j].mag2 }; a += s.mag2; k += n }
        return a / (Float(n) * b)
    }
}

/// WSPR: 50 bits in 110 seconds. The code has no CRC, so only what explains all the symbols well is accepted.
final class WsprDecoder: SlowReader {
    private static let order = Conv.order(162), rate = 100.0
    private var heard: [Int: String] = [:]                       // compound callsigns, by code
    private var told: [(String, Double)] = []
    private var nextID = 5_000_001            // each mode has its own numbers: the interface puts them in a single list
    init() { super.init("WSPR", weak: 0.572) }

    func push(_ x: [Float]) -> (found: [SyncSearch.Found], read: [Reading]) {
        var out: [Reading] = []
        let f = push(x) { w in
            guard let r = attempt(w) else { return false }
            if !told.contains(where: { $0.0 == r.text && abs($0.1 - r.start) < 30 }) { told.append((r.text, r.start)); out.append(r) }
            return true
        }
        told.removeAll { Double(base) / FS - $0.1 > 300 }
        return (f, out)
    }

    private func attempt(_ w: SyncSearch.Found) -> Reading? {
        let T = m.sym * Self.rate, lead = 2.0, t0 = w.end - Double(m.nsym) * m.sym, len = Int(T)
        let z = cut(w.f + 1.5 * m.spacing, from: t0 - lead, seconds: Double(m.nsym) * m.sym + 2 * lead, step: 80, win: hann(120).map { $0 / 60 })
        guard z.count > Int(Double(m.nsym) * T) else { return nil }
        // tones of each symbol, with offset `df` and drift `dr` (Hz from one end to the other)
        func symbols(_ dt: Int, _ df: Double, _ dr: Double) -> [[C]] {
            var ph = 0.0
            return (0..<m.nsym).map { k in
                let f = df + dr * (Double(k) / Double(m.nsym - 1) - 0.5), at = Int((lead * Self.rate + Double(dt) + Double(k) * T).rounded())
                var o = [C](repeating: C(), count: 4)
                guard at >= 0, at + len <= z.count else { ph += f * m.sym; return o }
                for t in 0..<4 {
                    let a = -2 * Double.pi * ((Double(t) - 1.5) * m.spacing + f) / Self.rate, d = C(re: Float(cos(a)), im: Float(sin(a)))
                    var r = C(re: 1, im: 0), s = C()
                    for i in 0..<len { s = s + z[at + i] * r; r = r * d }
                    // from one symbol to the next only the phase due to the offset and to the half tone step remains
                    let p = -2 * Double.pi * (ph + (Double(t) - 1.5) * Double(k)); o[t] = s * C(re: Float(cos(p)), im: Float(sin(p)))
                }
                ph += f * m.sym
                return o
            }
        }
        func score(_ s: [[C]]) -> Float {
            var a: Float = 0, b: Float = 1e-20
            for k in 0..<s.count { let v = SyncMode.wspr[k], y = s[k][v].mag2 + s[k][v + 2].mag2, n = s[k][1 - v].mag2 + s[k][3 - v].mag2; a += y - n; b += y + n }
            return a / b
        }
        var best: (Float, Int, Double, Double) = (-1, 0, 0, 0)
        func go(_ dts: [Int], _ dfs: [Double], _ drs: [Double]) {
            for r in drs { for d in dts { for f in dfs { let v = score(symbols(d, f, r)); if v > best.0 { best = (v, d, f, r) } } } }
        }
        go([-9, 0, 9], [-0.6, -0.3, 0, 0.3, 0.6], [0])
        guard best.0 > 0.10 else { return nil }
        go([best.1], [-0.3, 0, 0.3].map { best.2 + $0 }, [-3, -2, -1, 1, 2, 3])
        go([-5, 0, 5].map { best.1 + $0 }, [-0.15, 0, 0.15].map { best.2 + $0 }, [-0.5, 0, 0.5].map { best.3 + $0 })
        guard best.0 > 0.15 else { return nil }
        let s = symbols(best.1, best.2, best.3)
        for g in [1, 2, 3] {
            let soft = Self.soft(s, g)
            guard let d = Conv.decode(Self.order.map { soft[$0] }, bits: 50) else { continue }
            let code = Conv.encode(d.bits)
            var tone = [Int](repeating: 0, count: 162); for (i, p) in Self.order.enumerated() { tone[p] = SyncMode.wspr[p] + 2 * Int(code[i]) }
            var sg: Float = 0, no: Float = 1e-20
            for k in 0..<162 { sg += s[k][tone[k]].mag2; no += s[k][tone[k] ^ 2].mag2 }
            // share of the energy in the right tone of the two possible: by chance, with the best path, it stays low
            let share = sg / (sg + no)
            let right = (0..<162).map { s[$0][tone[$0]] }, c = Slow.coherence(right, 7) + Slow.coherence(right, 3) + d.fit
            // the sync measures the signal strength on its own: if the data look much clearer, it is a false alignment
            let force = max(0, 2 * share - 1) / max(1 - share, 1e-6), even = best.0 > 0.72 * force / (force + 4)
            let fs = 4 * best.0 / max(1 - best.0, 1e-6), low = share < 0.92 * (fs + 1) / (fs + 2)
            // with fading the phase does not hold: then an almost perfect code is needed, and no strong neighbour that could splatter this far
            guard even, !low, c > 1.87 || (d.fit > 0.86 && share > 0.80 && !crowded(z, best, T, len, 1.5 * sg)), let l = text(d.bits) else { continue }
            // WSPR stations sit between 1400 and 1600 Hz: elsewhere only a clear signal is believed
            let hz = w.f + 1.5 * m.spacing + best.2; guard (1380...1620).contains(hz) || c > 2 || d.fit > 0.92 else { continue }
            let snr = 10 * log10(max(Double(sg / no) - 1, 0.01)) - 10 * log10(2500 / m.spacing)
            defer { nextID += 1 }
            var r = Reading(id: nextID, mode: "WSPR", start: t0 + Double(best.1) / Self.rate, freq: w.f + 1.5 * m.spacing + best.2, snr: Int(snr.rounded()), text: l.text, from: l.call, to: nil, grid: l.grid)
            r.power = l.dbm; r.checked = c > 2 || d.fit > 0.92
            return r
        }
        return nil
    }
    /// True if there is a stronger station right next to it (±15 Hz).
    private func crowded(_ z: [C], _ b: (Float, Int, Double, Double), _ T: Double, _ len: Int, _ limit: Float) -> Bool {
        for q in stride(from: -10.0, through: 10, by: 1) where abs(q) > 2.4 {
            let a = -2 * Double.pi * (q * m.spacing + b.2) / Self.rate, d = C(re: Float(cos(a)), im: Float(sin(a))); var p: Float = 0
            for k in stride(from: 0, to: 162, by: 2) {
                let at = Int((2 * Self.rate + Double(b.1) + Double(k) * T).rounded()); guard at >= 0, at + len <= z.count else { continue }
                var r = C(re: 1, im: 0), s = C(); for i in 0..<len { s = s + z[at + i] * r; r = r * d }; p += 2 * s.mag2
            }
            if p > limit { return true }
        }
        return false
    }
    /// Soft bits, summing `g` symbols at a time in phase.
    private static func soft(_ s: [[C]], _ g: Int) -> [Float] {
        var o = [Float](repeating: 0, count: 162), k = 0
        while k < 162 {
            let n = min(g, 162 - k); var one = [Float](repeating: 0, count: n), nul = one
            for v in 0..<(1 << n) {
                var c = C(); for j in 0..<n { c = c + s[k + j][SyncMode.wspr[k + j] + 2 * (v >> j & 1)] }
                let a = c.mag; for j in 0..<n { if v >> j & 1 == 1 { one[j] = max(one[j], a) } else { nul[j] = max(nul[j], a) } }
            }
            for j in 0..<n { o[k + j] = one[j] - nul[j] }
            k += n
        }
        return o
    }

    // MARK: text

    private static let an = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ ")
    private func text(_ b: [UInt8]) -> (text: String, call: String?, grid: String?, dbm: Int)? {
        func v(_ a: Int, _ n: Int) -> Int { b[a..<a + n].reduce(0) { $0 << 1 | Int($1) } }
        var n = v(0, 28); let g = v(28, 15), p = v(43, 7) - 64
        var c = [Character](repeating: " ", count: 6)
        for i in [5, 4, 3] { c[i] = Self.an[n % 27 + 10]; n /= 27 }
        c[2] = Self.an[n % 10]; n /= 10; c[1] = Self.an[n % 36]; n /= 36
        guard n < 37 else { return nil }; c[0] = Self.an[n]
        if p < 0 {              // six-letter locator, callsign reduced to a code
            let q = String([c[5], c[0], c[1], c[2], c[3], c[4]]), dbm = -(p + 1), l = Array(q)
            guard Self.power(dbm), l[0] >= "A", l[0] <= "R", l[1] >= "A", l[1] <= "R", l[2].isNumber, l[3].isNumber, l[4] >= "A", l[4] <= "X", l[5] >= "A", l[5] <= "X" else { return nil }
            let who = heard[g]; return ("\(who.map { "<\($0)>" } ?? "<…>") \(q) \(dbm)", who, q, dbm)
        }
        var call = String(c).trimmingCharacters(in: .whitespaces)
        if call.hasPrefix("3D0") { call = "3DA0" + call.dropFirst(3) } else if call.first == "Q", call.dropFirst().first?.isLetter == true { call = "3X" + call.dropFirst() }
        guard call.count >= 3, !call.contains(" "), call.contains(where: \.isLetter) else { return nil }
        if [0, 3, 7].contains(p % 10) {
            guard p <= 60, g < 32400, SpokenCalls.valid(call) else { return nil }
            let lon = 179 - g / 180, lat = g % 180
            let q = String([Character(UnicodeScalar(UInt8(65 + lon / 10))), Character(UnicodeScalar(UInt8(65 + lat / 10)))]) + "\(lon % 10)\(lat % 10)"
            heard[Self.hash(call)] = call
            return ("\(call) \(q) \(p)", call, q, p)
        }
        // callsign with prefix or suffix
        let u = p % 10, add = u > 7 ? u - 7 : u > 3 ? u - 3 : u, dbm = p - add
        guard Self.power(dbm), SpokenCalls.valid(call) else { return nil }
        var x = g + 32768 * (add - 1); let full: String
        if x < 60000 {
            guard x < 50653 else { return nil }
            var pre: [Character] = []; for _ in 0..<3 { pre.insert(Self.an[x % 37], at: 0); x /= 37 }
            let s = String(pre).trimmingCharacters(in: .whitespaces); guard s.range(of: "^([A-Z]{1,2}[0-9]?|[0-9][A-Z][0-9]?|[A-Z][0-9][A-Z])$", options: .regularExpression) != nil else { return nil }
            full = s + "/" + call
        } else {
            x -= 60000
            guard x < 126 else { return nil }
            full = call + "/" + (x < 36 ? String(Self.an[x]) : "\((x - 26) / 10)\((x - 26) % 10)")
        }
        heard[Self.hash(full)] = full
        return ("\(full) \(dbm)", full, nil, dbm)
    }
    private static func power(_ d: Int) -> Bool { d >= 0 && d <= 60 && [0, 3, 7].contains(d % 10) }

    /// 15-bit code of the callsign: Bob Jenkins's public domain "lookup3" function.
    static func hash(_ s: String) -> Int {
        let k = Array(s.utf8); func rot(_ x: UInt32, _ n: UInt32) -> UInt32 { x << n | x >> (32 - n) }
        var a = 0xdeadbeef &+ UInt32(k.count) &+ 146, b = a, c = a, i = 0
        func w(_ o: Int) -> UInt32 { (0..<4).reduce(0) { $0 | (o + $1 < k.count ? UInt32(k[o + $1]) << UInt32(8 * $1) : 0) } }
        while k.count - i > 12 {
            a = a &+ w(i); b = b &+ w(i + 4); c = c &+ w(i + 8); i += 12
            a = a &- c; a ^= rot(c, 4); c = c &+ b; b = b &- a; b ^= rot(a, 6); a = a &+ c; c = c &- b; c ^= rot(b, 8); b = b &+ a
            a = a &- c; a ^= rot(c, 16); c = c &+ b; b = b &- a; b ^= rot(a, 19); a = a &+ c; c = c &- b; c ^= rot(b, 4); b = b &+ a
        }
        a = a &+ w(i); b = b &+ w(i + 4); c = c &+ w(i + 8)
        c ^= b; c = c &- rot(b, 14); a ^= c; a = a &- rot(c, 11); b ^= a; b = b &- rot(a, 25); c ^= b; c = c &- rot(b, 16)
        a ^= c; a = a &- rot(c, 4); b ^= a; b = b &- rot(a, 14); c ^= b; c = c &- rot(b, 24)
        return Int(c & 32767)
    }

    // MARK: writing, for the test signals
    static func encode(_ call: String, _ grid: String, _ dbm: Int) -> [Int] {
        var c = Array(call); if !c[2].isNumber { c.insert(" ", at: 0) }; while c.count < 6 { c.append(" ") }
        let x = c.map { an.firstIndex(of: $0)! }, g = Array(grid).map { Int($0.asciiValue!) }
        let n = ((((x[0] * 36 + x[1]) * 10 + x[2]) * 27 + x[3] - 10) * 27 + x[4] - 10) * 27 + x[5] - 10
        let q = (179 - 10 * (g[0] - 65) - (g[2] - 48)) * 180 + 10 * (g[1] - 65) + g[3] - 48
        func bits(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> (n - 1 - $0) & 1) } }
        let code = Conv.encode(bits(n, 28) + bits(q, 15) + bits(dbm + 64, 7))
        var t = SyncMode.wspr; for (i, p) in order.enumerated() { t[p] += 2 * Int(code[i]) }
        return t
    }
}

/// Recognises a WSPR message while it is still arriving, from any stretch of its sync rhythm: the whole one lasts 110 s and is too long to wait for.
/// It gives only the name; the text comes from `WsprDecoder` at the end.
final class WsprEarly {
    private static let div = 4, run = 72, from = 1390.0, to = 1610.0          // 72 symbols are 49 s; WSPR stations sit here
    static let least: Float = 0.80
    private let m = SyncMode.all.first { $0.name == "WSPR" }!, spec: Spec, len: Int, step: Double, cols: Int
    private var pending: [Float] = [], base = 0, next = 0
    private var zero: [[Float]] = [], one: [[Float]] = []                      // share of the energy in the tones of a sync 0 and of a sync 1
    init() { len = Int((m.sym * FS).rounded()); step = m.sym * FS / Double(Self.div); spec = Spec.fitting(len, pad: 4); cols = Int((Self.to - Self.from) / (m.spacing / 2)) }

    /// Centres of the stations heard now.
    func push(_ x: [Float]) -> [(f: Double, score: Float)] {
        pending += x
        var best: [Int: Float] = [:]
        while true {
            let at = Int(Double(next) * step) - base
            guard at + len <= pending.count else { break }
            let p = pending.withUnsafeBufferPointer { spec.power($0.baseAddress! + at, len) }
            let r = (0..<cols + 6).map { p[min(p.count - 1, Int(((Self.from + Double($0) * m.spacing / 2) / spec.hz).rounded()))] }
            var a = [Float](repeating: 0, count: cols), b = a
            for c in 0..<cols { let u = r[c] + r[c + 4], v = r[c + 2] + r[c + 6], t = max(u + v, 1e-20); a[c] = u / t; b[c] = v / t }
            zero.append(a); one.append(b); next += 1
            let need = (Self.run - 1) * Self.div + 1
            guard zero.count >= need else { continue }
            if zero.count > need { zero.removeFirst(); one.removeFirst() }
            for o in 0...(m.nsym - Self.run) {
                var s = [Float](repeating: 0, count: cols)
                for k in 0..<Self.run { vDSP_vadd(s, 1, SyncMode.wspr[o + k] == 1 ? one[k * Self.div] : zero[k * Self.div], 1, &s, 1, vDSP_Length(cols)) }
                for c in 0..<cols where s[c] > Self.least * Float(Self.run) { best[c] = max(best[c] ?? 0, s[c] / Float(Self.run)) }
                if Tune.on { top = max(top, s.max()! / Float(Self.run)) }
            }
        }
        let drop = min(pending.count, Int(Double(next) * step) - base); if drop > 0 { pending.removeFirst(drop); base += drop }
        if Tune.on { Tune.note(String(format: "wspr early %.0f s %.3f", Double(base) / FS, top)); top = 0 }
        var out: [(f: Double, score: Float)] = []
        for (c, v) in best.sorted(by: { ($0.value, $1.key) > ($1.value, $0.key) }) {
            let f = Self.from + (Double(c) / 2 + 1.5) * m.spacing
            if !out.contains(where: { abs($0.f - f) < 8 }) { out.append((f, v)) }
        }
        return out
    }
    private var top: Float = 0
}

/// Internal measurements printed by the bench with --measures.
enum Tune {
    nonisolated(unsafe) static var on = false
    static func note(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }
}
