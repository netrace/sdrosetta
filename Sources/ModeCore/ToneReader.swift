import Foundation

/// Text of MFSK, DominoEX and THOR. Follows the timing and frequency of the signal, weighs its tones and keeps only what looks like text.
final class ToneReader: LiveText {
    struct Plan { var name: String, baud: Double, spacing: Double, tones: Int, ifk = false, depth = 10 }
    private static let mfsk = [Plan(name: "MFSK8", baud: 7.8125, spacing: 7.8125, tones: 32, depth: 5), Plan(name: "MFSK16", baud: 15.625, spacing: 15.625, tones: 16),
        Plan(name: "MFSK31", baud: 31.25, spacing: 31.25, tones: 8), Plan(name: "MFSK32", baud: 31.25, spacing: 31.25, tones: 16),
        Plan(name: "MFSK64", baud: 62.5, spacing: 62.5, tones: 16), Plan(name: "MFSK128", baud: 125, spacing: 125, tones: 16, depth: 20)]
    static func plan(_ m: String) -> Plan? {
        if let p = mfsk.first(where: { $0.name == m }) { return p }
        guard m.hasPrefix("DominoEX / THOR "), let s = Mfsk.speeds.first(where: { $0.2 == m.dropFirst(16) }) else { return nil }
        return Plan(name: s.2, baud: s.0, spacing: s.1, tones: 18, ifk: true)
    }
    /// A reader for the recognised signal. Modes of equal width are easily confused: if the first gives no text the others are tried.
    static func open(_ h: Hit, id: Int, audio: [Float], now: Int) -> ToneReader? {
        guard let p = plan(h.mode) else { return nil }
        let w = Double(p.tones) * p.spacing, all = p.ifk ? Mfsk.speeds.compactMap { plan("DominoEX / THOR " + $0.2) } : mfsk
        for q in [p] + all.filter({ $0.name != p.name && abs(Double($0.tones) * $0.spacing / w - 1) < 0.1 }) { if let r = ToneReader(q, lo: h.center - Double(q.tones) * q.spacing / 2, id: id, audio: audio, now: now) { return r } }
        return nil
    }

    private(set) var mode: String, over = false
    var band: (Double, Double) { (f0 - spacing / 2, f0 + (Double(n) - 0.5) * spacing) }
    /// How far it has read: a new reader in the same place starts from here.
    var end: Int { Int(locked ? at : lost) }
    private let id: Int, stem: String, n: Int, m: Int, T: Double, spacing: Double, ifk: Bool, bps: Int, depth: Int
    private static let g = 2                                    // guard tones on each side
    private let thr: Float                                      // minimum energy concentration: below it is noise
    private var f0: Double, buf: [Float], base: Int
    // current stretch: a transmission without pauses
    private var locked = false, at = 0.0, lost = 0.0, floorAt = 0.0, rows: [[Float]] = [], times: [Double] = [], solid = 0, past: [Float] = [], noise: Float = 0, chosen = false
    private var shift = 0, rev = false, fec = true, gone = 0, conv = ConvStream(), reg = 1, made = 0, path: DominoPath?
    // result
    private var words: Wording, first: Double?, fits: Float = 0, count = 0, power: Float = 0, sent = "", heard = 0.0, recent: [Int] = []

    private init?(_ p: Plan, lo: Double, id: Int, audio: [Float], now: Int) {
        mode = p.name; stem = p.name; self.id = id; n = p.tones; m = n + 2 * Self.g; T = FS / p.baud; spacing = p.spacing; ifk = p.ifk; depth = p.depth; bps = ifk ? 4 : n.trailingZeroBitCount
        f0 = lo + spacing / 2; buf = audio; base = now - audio.count; thr = 1.3 * Mfsk.expected(n + 2 * Self.g); words = Wording(.mfsk); fresh = words
        floorAt = Double(base); heard = Double(now)
        guard lock() else { return nil }
        advance(); guard locked, choose() else { return nil }
    }

    // MARK: tone energy
    private static func peak(_ e: [Float]) -> Float { e.max()! / max(e.reduce(0, +), 1e-20) }
    private func strength(_ p: Double, _ f: Double, _ k: Int = 8) -> Float { (0..<k).reduce(Float(0)) { $0 + Self.peak(energy(p + Double($1) * T, f)) } / Float(k) }
    private func energy(_ p: Double, _ f: Double) -> [Float] {
        let i = Int(p.rounded()) - base, len = Int(T.rounded()); var e = [Float](repeating: 0, count: m)
        guard i >= 0, i + len <= buf.count else { return e }
        buf.withUnsafeBufferPointer { b in
            for t in 0..<m {
                let w = 2 * Double.pi * (f + Double(t - Self.g) * spacing) / FS, d = C(re: Float(cos(w)), im: Float(sin(w))); var r = C(re: 1, im: 0), x: Float = 0, y: Float = 0
                for k in i..<i + len { x += b[k] * r.re; y += b[k] * r.im; r = r * d }
                e[t] = x * x + y * y
            }
        }
        return e
    }
    /// Finds the frequency and timing where the energy of each symbol sits in a single tone, then goes back as long as the signal is there.
    private func lock() -> Bool {
        let top = Double(base + buf.count), look = min(48, Int((top - max(floorAt, Double(base))) / T) - 3); guard look >= 24 else { return false }
        let from = top - Double(look + 2) * T; var best: (Float, Double, Double) = (0, 0, 0)
        for d in -4...4 { for q in 0..<8 { let f = f0 + Double(d) * spacing / 8, s0 = from + Double(q) * T / 8, s = strength(s0, f, look); if s > best.0 { best = (s, f, s0) } } }
        guard best.0 > thr else { return false }
        f0 = best.1; at = best.2
        var back = at, old: Float = best.0, miss = 0.0
        while back - 8 * T > max(Double(base), floorAt), miss * T < hold {
            back -= 8 * T; let (s, p) = settle(back); if (s + old) / 2 > thr { back = p; at = p; miss = 0 } else { miss += 8 }; old = s
        }
        locked = true; rows = []; times = []; past = []; solid = 0; gone = 0; chosen = false; conv = ConvStream(); reg = 1; made = 0; path = nil; recent = []; closed = []; heardRow = 0
        return true
    }
    private var hold: Double { max(24 * T, 1.5 * FS) }           // a longer fade counts as a pause
    /// Eight symbols: concentration and instant corrected by an eighth of a symbol if needed.
    private func settle(_ p: Double) -> (Float, Double) {
        var top: (Float, Double) = (0, p); for e in [0, -0.125, 0.125] { let q = strength(p + e * T, f0); if q > top.0 + (e == 0 ? 0 : 0.012) { top = (q, p + e * T) } }
        return top
    }
    /// New symbols, eight at a time, correcting timing and frequency.
    private func advance() {
        while locked, at + 9.2 * T < Double(base + buf.count) {
            let (s, p) = settle(at), d = spacing / 16; at = p
            if s > 1.3 * thr { let u = strength(at, f0 + d), l = strength(at, f0 - d); f0 += max(-0.3, min(0.3, Double((u - l) / s))) * d }
            let e = (0..<8).map { energy(at + Double($0) * T, f0) }
            let rest = e.map { x in max(1e-20, (x.reduce(0, +) - x.max()!) / Float(m - 1)) }, mean = rest.reduce(0, +) / 8
            noise = rows.isEmpty ? mean : 0.8 * noise + 0.2 * mean
            // strength of the signal relative to the noise, symbol by symbol: a static crash must not weigh more than the others
            let pk = max(1, e.indices.reduce(Float(0)) { $0 + e[$1].max()! / max(noise, rest[$1]) } / 8 - 1)
            let full = Self.bessel(2 * pk), scale = min(1, 25 / full)
            for k in 0..<8 { let q = max(noise, rest[k]); rows.append(e[k].map { scale * min(1.3 * full, Self.bessel(2 * (pk * $0 / q).squareRoot())) }); times.append(at + Double(k) * T) }
            at += 8 * T; past.append(s); if past.count > 2 { past.removeFirst() }
            if past.reduce(0, +) / Float(past.count) > thr { solid = rows.count; power += (e.reduce(Float(0)) { $0 + $1.max()! } / 8 / noise - 1 - power) / Float(min(30, rows.count / 8)) }
            else if Double(rows.count - solid) * T > hold { lost = times[max(0, solid - 1)] + T; floorAt = lost; locked = false }
        }
        let k = Int(min(at, Double(base + buf.count)) - T) - base; if k > 80_000 { buf.removeFirst(k); base += k }
    }
    /// Logarithm of the Bessel function I0: how much an amplitude weighs when the phase is not known.
    private static func bessel(_ x: Float) -> Float { let y = x * x / 4; return x > 4 ? x - 0.5 * log(2 * .pi * x) + 1 / (8 * x) : log(1 + y + y * y / 4 + y * y * y / 36 + y * y * y * y / 576) }

    // MARK: symbols → bits
    private func bits(_ t: Int, _ shift: Int, _ rev: Bool) -> [Float] {
        var one = [Float](repeating: 0, count: bps), zero = one
        guard t < solid, t > 0 || !ifk else { return one }                     // after the end nothing is known
        func put(_ v: Int, _ p: Float) { for b in 0..<bps { if v >> (bps - 1 - b) & 1 == 1 { one[b] = max(one[b], p) } else { zero[b] = max(zero[b], p) } } }
        if ifk { let v = steps(t, rev); for i in 0..<16 { put(i, v[i]) } } else { for k in 0..<n { put(k ^ (k >> 1), rows[t][Self.g + shift + (rev ? n - 1 - k : k)]) } }
        return (0..<bps).map { one[$0] - zero[$0] }
    }
    /// DominoEX/THOR: the value is the jump from the previous tone, minus two, modulo 18. How much each of the sixteen weighs.
    private func steps(_ t: Int, _ rev: Bool) -> [Float] {
        let a = rows[t - 1], b = rows[t]
        return (0..<16).map { v in
            var s: Float = 0
            for d in [v + 2, v - 16] { let e = rev ? -d : d; for k in max(0, -e)..<min(m, m - e) { s = max(s, a[k] + b[k + e]) } }
            return s
        }
    }
    /// Undoes the interleaver: bit i of group u travels i·depth symbols later.
    private func coded(_ r: Range<Int>, _ shift: Int, _ rev: Bool) -> [Float] {
        let soft = (r.lowerBound..<r.upperBound + (bps - 1) * depth).map { bits($0, shift, rev) }
        return (0..<r.count).flatMap { u in (0..<bps).map { soft[u + $0 * depth][$0] } }
    }
    /// Bits → codes of the MFSK alphabet. A code ends when a one arrives after two zeros; -1 if it does not exist.
    private static func letters(_ b: [UInt8], _ reg: inout Int, _ out: (Int, Int) -> Void) {
        for (i, x) in b.enumerated() {
            reg = min(1 << 40, reg << 1) | Int(x)
            guard reg & 7 == 1 else { continue }
            let v = reg >> 1; reg = 1
            if v > 0, v.trailingZeroBitCount < 12 { out(Varicode.fromMfsk[v] ?? -1, i) }       // a row of zeros is idle
        }
    }
    /// The same, knowing which bits are not sure (`hole`: some already before these): -1 for a letter with one of them, with `many` if they are more than a code can hold, so more than one letter; a row of zeros that is not sure is no idle.
    static func letters(_ b: [UInt8], _ blank: [Bool], _ reg: inout Int, _ hole: inout Bool, _ out: (_ code: Int, _ at: Int, _ many: Bool) -> Void) {
        for (i, x) in b.enumerated() {
            reg = min(1 << 40, reg << 1) | Int(x); hole = hole || blank[i]
            guard reg & 7 == 1 else { continue }
            let v = reg >> 1, size = Int.bitWidth - v.leadingZeroBitCount, sure = !hole; reg = 1; hole = false
            if !sure { out(-1, i, size > Varicode.longest) } else if v > 0, v.trailingZeroBitCount < 12 { out(Varicode.fromMfsk[v] ?? -1, i, false) }
        }
    }

    /// Which reading gives a text: shifted tones, inverted band, staggered bit pairs, with or without correction.
    private func choose() -> Bool {
        let lo = ifk ? 1 : 0, span = (bps - 1) * depth, last = solid - span; var best: (Float, Int, Bool, Int, DominoPath?) = (12, 0, false, 0, nil)
        if last - lo > 24 {
            let r = lo + max(0, last - lo - 200) / 2 * 2..<last
            for rv in [false, true] { for sh in ifk ? [0] : [0, -1, 1, -2, 2] {
                let c = coded(r, sh, rv)
                for o in 0...(bps % 2) {
                    let v = Stanag.viterbi(o == 1 ? Array(c.dropFirst()) : c); guard v.fit > 0.84 else { continue }
                    var g = 1, t: [(Int, Float)] = []; Self.letters(v.bits, &g) { c, _ in t.append((c, 0)) }
                    let q = Wording.weigh(t, .mfsk); if q > best.0 { best = (q, sh, rv, o, nil) }
                }
            } }
        }
        if ifk, solid > 24, best.0 < 40 {
            let sh = edge()
            for rv in [false, true] {
                var p = DominoPath(shift: sh, rev: rv); let q = Wording.weigh(p.push(rows[max(0, solid - 200)..<solid], end: true).map { ($0.c, $0.fit) }, .domino)
                if q > max(18, best.0) { best = (q, sh, rv, 0, DominoPath(shift: sh, rev: rv)) }
            }
        }
        guard best.0 > 12 else { return false }
        if chosen { guard best.4 == nil else { return false }; chosen = false; first = nil; conv = ConvStream(); reg = 1; made = 0; words = Wording(.mfsk); fresh = words }
        shift = best.1; rev = best.2; path = best.4; gone = path == nil ? lo : 0; chosen = true; let was = fec; fec = path == nil
        if first == nil { if ifk { mode = (fec ? "THOR " : "DominoEX ") + stem }; if !fec { words = Wording(.domino); fresh = words } } else if was != fec { fec = was; chosen = false; return false }
        if best.3 == 1 { skip = 1 }
        return true
    }
    private var ended = false, hole = false, skip = 0, fresh: Wording, early = true, closed: [Int] = [], heardRow = 0
    /// DominoEX: from which tone the band begins. Until the outermost tones have been heard it can change.
    private func edge() -> Int {
        let miss = (0...2 * Self.g).map { s in rows[0..<solid].reduce(Float(0)) { $0 + $1.max()! - $1[s..<s + 18].max()! } }, now = path?.shift ?? Self.g, b = miss.indices.min { miss[$0] < miss[$1] }!
        return miss[now] - miss[b] > 20 ? b : now
    }

    // MARK: reading
    func push(_ x: [Float]) -> Reading? {
        buf += x; let now = Double(base + buf.count)
        if locked { advance() } else if now > floorAt, !over, lock() { advance() }
        let before = sent
        // THOR begins with a row of equal steps, which DominoEX reads as spaces: for a while one can change one's mind
        if solid > 0, !chosen || !fec && early && solid < 300 { _ = choose() }
        if chosen { read(end: !locked) }
        if !locked, chosen { chosen = false; early = false; words.pause(); fresh = words }
        if !locked { rows = []; times = []; solid = 0; gone = 0 }
        if words.good { heard = max(heard, now) }
        if locked ? now - heard > 40 * FS : now - max(lost, floorAt) > 6 * FS { over = true }
        if over { words.pause() }
        sent = words.text
        let shut = words.ended
        guard sent != before || over || shut != ended, !sent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let fit = fits / Float(max(1, count)); ended = shut
        var r = Reading(id: id, mode: mode, start: (first ?? at) / FS, freq: f0 + Double(n - 1) * spacing / 2, snr: Int((10 * log10(max(0.01, power) / Float(T / FS) / 2500)).rounded()), text: sent, from: Streamed.sender(sent, ended: ended, twice: !fec || fit < 0.93), to: nil, grid: nil)
        r.checked = fec && fit > 0.9; r.done = over; r.ended = ended; r.twice = !fec || fit < 0.93
        return r
    }
    private func read(end: Bool) {
        if first == nil { first = times[0] }
        if fec {
            // at the end the last groups have lost too many bits: they are left out
            let to = solid - (bps - 1) * depth + (end ? depth : 0); var picture: Double?
            if to > gone || end {
                var c = to > gone ? coded(gone..<to, shift, rev) : []; gone = max(gone, to); if skip > 0, !c.isEmpty { c.removeFirst(); skip = 0 }
                let span = (bps - 1) * depth, v = conv.push(c, end: end); guard !v.bits.isEmpty else { return }
                fits += v.fit; count += 1
                let sure: Float = v.fit > 0.97 ? 1.5 : v.fit < 0.86 ? -1 : 0
                Self.letters(v.bits, v.blank, &reg, &hole) { c, i, many in if picture == nil { if many { self.words.add(-1) }; self.words.add(c, bonus: c < 0 ? 0 : sure); let u = (self.made + i) * 2 / self.bps; picture = self.closing(c, u + span + 10) ?? self.image(c, u) } }
                made += v.bits.count
            }
            if let p = picture { floorAt = p; lost = p; locked = false }
        } else if solid > gone || end, path != nil {
            if solid < 600, gone > 0 { let e = edge(); if e != path!.shift { path = DominoPath(shift: e, rev: rev); words = fresh; gone = 0; heardRow = 0 } }
            for g in path!.push(rows[gone..<max(gone, solid)], end: end) where !over { words.add(g.c, bonus: g.fit); if let p = closing(g.c, heardRow + g.at) { floorAt = p; lost = p; locked = false } }
            gone = max(gone, solid); count += 1
        }
        if gone > 4000 { let k = (gone - 400) / 2 * 2; rows.removeFirst(k); times.removeFirst(k); heardRow -= k; gone -= k; solid -= k; made -= k * bps / 2 }
    }
    /// The end mark between two new lines: another station's reply will be a text of its own.
    private func closing(_ c: Int, _ row: Int) -> Double? {
        closed.append(c); if closed.count > 3 { closed.removeFirst() }
        guard closed == [13, 4, 13], words.good else { return nil }
        over = true; return times[max(0, min(times.count - 1, row))]
    }
    /// "Pic:320x240C;" or "pic%T": from there an image goes by, which as text would give garbage. Returns when it ends.
    private func image(_ c: Int, _ group: Int) -> Double? {
        recent.append(c); if recent.count > 20 { recent.removeFirst() }
        let t = String(recent.compactMap { $0 > 31 && $0 < 127 ? Character(UnicodeScalar(UInt8($0))) : nil }), lo = ifk ? 1 : 0; var secs = 0.0, flush = 0
        if !ifk, c == 59, let k = t.range(of: "Pic:", options: .backwards) {
            let p = t[k.upperBound...].dropLast().split(separator: "x"); guard p.count == 2, let w = Int(p[0]), let h = Int(p[1].prefix { $0.isNumber }), w > 0, h > 0, w < 4096, h < 4096 else { return nil }
            let o = p[1].drop { $0.isNumber }; secs = Double(w * h * (o.contains("C") ? 3 : 1) * (o.hasSuffix("p4") ? 4 : o.hasSuffix("p2") ? 2 : 8)) / FS
            flush = (1 + (mode == "MFSK64" ? 180 : mode == "MFSK128" ? 214 : 107)) * 2 / bps
        } else if ifk, t.dropLast().hasSuffix("pic%"), let s = ["a": (59, 74), "t": (59, 74), "s": (160, 120), "l": (320, 240), "v": (640, 480), "f": (640, 480), "p": (240, 300), "m": (120, 150)][t.suffix(1).lowercased()] {
            let last = t.suffix(1), gray = last != "A" && (last == "F" || last == last.lowercased()), sr = mode.hasSuffix(" 11") || mode.hasSuffix(" 22") ? 11025.0 : 8000
            secs = Double(s.0 * s.1 * (gray ? 1 : 3) * 10) / sr; flush = 22 + 40
        } else { return nil }
        let i = min(times.count - 1, max(0, lo + group)); return times[i] + (Double(lo + group - i + flush) * T) + secs * FS
    }
}

/// DominoEX without correction: searches for the sequence of tones that, all together, best explains the tones heard and forms plausible letters.
struct DominoPath {
    let shift: Int, rev: Bool
    private static let lag = 16
    // nodes: 0..<8 first group; 8..<72 first and second; 72 three-group letter finished
    private static let nodes = 73
    private static let code: [Int] = (0..<72).map { k in Varicode.fromDomino[k < 8 ? k << 8 : ((k - 8) / 8) << 8 | (8 + k % 8) << 4] ?? -1 }
    private static let code3: [Int] = (0..<512).map { k in Varicode.fromDomino[(k >> 6) << 8 | (8 + (k >> 3 & 7)) << 4 | (8 + (k & 7))] ?? -1 }
    private static func prior(_ c: Int) -> Float { c < 0 ? -12 : max(-10, Wording.prior[c]) }
    private static let p1 = code.map(prior), p3 = code3.map(prior)
    private var score = [Float](repeating: 0, count: 18 * nodes), backs: [[Int16]] = [], free: [[Float]] = [], seen = 0

    init(shift: Int, rev: Bool) { self.shift = shift; self.rev = rev }
    /// Certain letters: those at least `lag` symbols old; with `end` all of them.
    mutating func push(_ rows: ArraySlice<[Float]>, end: Bool = false) -> [(c: Int, fit: Float, at: Int)] {
        let N = Self.nodes
        for row in rows {
            var next = [Float](repeating: -1e9, count: 18 * N), from = [Int16](repeating: 0, count: 18 * N)
            var ends = [(Float, Int)](repeating: (-1e9, 0), count: 18)
            for a in 0..<18 { for k in 0..<N { let s = score[a * N + k] + (k < 72 ? Self.p1[k] : 0); if s > ends[a].0 { ends[a] = (s, a * N + k) } } }
            for t in 0..<18 {
                let e = row[shift + (rev ? 17 - t : t)], q = t * N
                for v in 0..<16 {
                    let a = (t + 34 - v) % 18
                    if v < 8 { next[q + v] = ends[a].0 + e; from[q + v] = Int16(ends[a].1) }
                    else {
                        for u in 0..<8 { next[q + 8 + u * 8 + v - 8] = score[a * N + u] + e; from[q + 8 + u * 8 + v - 8] = Int16(a * N + u) }
                        for u in 0..<64 { let s = score[a * N + 8 + u] + Self.p3[u * 8 + v - 8] + e; if s > next[q + 72] { next[q + 72] = s; from[q + 72] = Int16(a * N + 8 + u) } }
                    }
                }
            }
            let top = next.max()!; score = next.map { $0 - top }; backs.append(from); let peak = row.max()!; free.append((0..<18).map { row[shift + (rev ? 17 - $0 : $0)] - peak })
        }
        let keep = end ? 0 : Self.lag; guard backs.count > keep + 4 else { return [] }
        var s = score.indices.max { score[$0] < score[$1] }!, way = [Int](repeating: 0, count: backs.count)
        for i in backs.indices.reversed() { way[i] = s; s = Int(backs[i][s]) }
        // A letter comes out when the next one begins: the cut is made there. Next to the letter, how much it cost to prefer it to the strongest tones.
        var out: [(Int, Float, Int)] = [], cut = 0
        for i in 1..<way.count where way[i] % N < 8 {
            if i >= way.count - keep { break }
            let k = way[i - 1] % N, cost = (cut..<i).reduce(Float(0)) { $0 + free[$1][way[$1] / N] }; cut = i
            if k < 72 { out.append((Self.code[k], cost, seen + i)) } else if i > 1 { let v = (way[i - 1] / N - way[i - 2] / N + 34) % 18; out.append((Self.code3[((way[i - 2] % N) - 8) * 8 + max(0, min(7, v - 8))], cost, seen + i)) }
        }
        seen += cut; backs.removeFirst(cut); free.removeFirst(cut)
        return out
    }
}
