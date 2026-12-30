import Foundation
import Vectors

/// Images of the Russian Meteor-M weather satellites (LRPT, 137.1 and 137.9 MHz): 72000 or 80000 symbols per second in four phases, about 120 kHz wide,
/// so it needs a stick and not an audio channel. Studied on meteor_decode by dbdexter-dev and on SatDump.
/// Chain: `LrptModem` (samples → soft bits), `LrptFrames` (soft bits → frames corrected by Reed-Solomon), `LrptPicture` (packets → strips of image).
public final class LrptReader {
    private let modem: LrptModem, frames = LrptFrames(), spread = LrptSpread(), picture = LrptPicture()
    private var seconds = 0.0, good = 0.0, mode = ""
    /// The image grown so far and the sentence that goes with it.
    public var onImage: ((RadioImage) -> Void)?; var onCall: ((DigitalCall) -> Void)?
    /// True while whole frames arrive.
    public private(set) var locked = false
    var count: Int { frames.count }; var shape: String { mode }
    public init(rate: Double) { modem = LrptModem(rate: rate) }
    /// Raw signal with the satellite's channel at its centre.
    public func push(_ i: [Float], _ q: [Float]) {
        seconds += Double(i.count) / modem.rate; let was = frames.count
        modem.push(i, q) { soft, fresh, kind in
            if fresh { frames.restart(); spread.restart() }
            mode = kind.offset ? "OQPSK \(Int(kind.baud / 1000))k" : "QPSK \(Int(kind.baud / 1000))k"; let bits = kind.baud > 76000 ? spread.push(soft) : soft
            frames.push(bits, pairs: !kind.offset && kind.baud < 76000) { picture.frame($0) }
        }
        if frames.count > was { good = seconds; locked = true } else if locked, seconds - good > 4 { locked = false }
        // a carrier that gives no frames is a false one, except while the 16 seconds of spreading fill up
        if modem.locked, seconds - max(good, modem.since) > (modem.kind.baud > 76000 ? 25 : 4) { modem.drop() }
        if picture.stale(seconds, every: 2, ended: seconds - good > 30) { tell() }
    }
    /// End of the listening: the last image, whole.
    public func finish() { if picture.close() { tell() } }
    private func tell() {
        for r in picture.images(start: seconds) { onImage?(r) }
        if let t = picture.words { onCall?(DigitalCall(mode: "LRPT", key: "lrpt\(picture.number)", text: t, detail: mode, done: picture.done)) }
    }
}

/// Finds the carrier, follows phase and rhythm, gives one soft bit per coordinate.
final class LrptModem {
    struct Kind: Equatable { var baud: Double, offset: Bool }       // offset: the second coordinate comes half a symbol later (M2-3, M2-4)
    let rate: Double; private(set) var kind = Kind(baud: 72000, offset: true), locked = false, since = 0.0
    private var re: [Float] = [], im: [Float] = [], time = 0.0
    private var at = 0.0, step = 0.0, phase = 0.0, turn = 0.0, level: Float = 0, odd = false, a = [(Float, Float)](repeating: (0, 0), count: 3), table: [Float] = [], span = 0
    private static let block = 65536, parts = 64
    private let fft = vDSP_create_fftsetup(16, FFTRadix(kFFTRadix2))!; deinit { vDSP_destroy_fftsetup(fft) }
    init(rate: Double) { self.rate = rate }
    func drop() { locked = false }
    func push(_ i: [Float], _ q: [Float], _ out: ([Float], Bool, Kind) -> Void) {
        re += i; im += q; time += Double(i.count) / rate; var fresh = false
        if !locked {
            while re.count >= Self.block, !locked { if acquire() { locked = true; since = time; fresh = true } else { let n = min(re.count, Self.block); re.removeFirst(n); im.removeFirst(n) } }
            if !locked { return }
        }
        let s = follow(); if !s.isEmpty || fresh { out(s, fresh, kind) }
    }
    /// Squared, a signal with the offset shows two lines one symbol rate either side of twice the carrier; without it the amplitude shows the symbol rate and the fourth power the carrier.
    private func acquire() -> Bool {
        let n = Self.block, r = Array(re[0..<n]), m = Array(im[0..<n]); var p = [Float](repeating: 0, count: n), q = p, w = p
        for k in 0..<n { p[k] = r[k] * r[k] - m[k] * m[k]; q[k] = 2 * r[k] * m[k]; w[k] = r[k] * r[k] + m[k] * m[k] }
        var mean: Float = 0; vDSP_meanv(w, 1, &mean, vDSP_Length(w.count)); guard mean > 0 else { return false }
        let bin = rate / Double(n); func b(_ f: Double) -> Int { ((Int((f / bin).rounded()) % n) + n) % n }
        var best: (q: Float, f: Double, k: Kind) = (0, 0, kind)
        func above(_ s: [Float], _ k: Int) -> Float {       // a line over what is around it
            var a: Float = 0; for d in 20..<84 { a += s[(k + d) % n] + s[(k - d + n) % n] }; return s[k] / max(1e-20, a / 128)
        }
        let two = power(p, q), amp = power(w.map { $0 - mean }, [Float](repeating: 0, count: n))
        for baud in [72000.0, 80000] {
            let v = (-2...2).map { above(amp, (b(baud) + $0 + n) % n) }.max()!
            if v > 20, v > best.q {
                for k in 0..<n { let u = p[k], v = q[k]; w[k] = (u * u - v * v) / (mean * mean); re4[k] = 2 * u * v / (mean * mean) }
                // the fourth power also has lines one symbol rate away: the strongest near zero is the carrier
                let four = power(w, re4); var top: (Float, Int) = (0, 0)
                for j in Int(-32000 / bin)...Int(32000 / bin) { let x = four[(j + n) % n]; if x > top.0 { top = (x, j) } }
                best = (v, Double(top.1) * bin / 4, Kind(baud: baud, offset: false))
            }
            let near = Int(36000 / bin); var top: (Float, Int) = (0, 0)       // twice the carrier's error
            for j in -near...near { let f = Double(j) * bin, v = min(two[b(f + baud)], two[b(f - baud)]); if v > top.0 { top = (v, j) } }
            let f = Double(top.1) * bin, u = min(above(two, b(f + baud)), above(two, b(f - baud)))
            if u > 12, u > best.q { best = (u, f / 2, Kind(baud: baud, offset: true)) }
        }
        guard best.q > 0 else { return false }
        kind = best.k; begin(best.f); return true
    }
    private var re4 = [Float](repeating: 0, count: LrptModem.block)
    private func power(_ a: [Float], _ b: [Float]) -> [Float] {
        var x = a, y = b, o = [Float](repeating: 0, count: a.count)
        x.withUnsafeMutableBufferPointer { p in y.withUnsafeMutableBufferPointer { q in
            var s = DSPSplitComplex(realp: p.baseAddress!, imagp: q.baseAddress!); vDSP_fft_zip(fft, &s, 1, 16, FFTDirection(FFT_FORWARD)); vDSP_zvmags(&s, 1, &o, 1, vDSP_Length(o.count))
        } }
        return o
    }
    private func begin(_ f: Double) {
        step = rate / kind.baud / 2; turn = f / rate; phase = 0; level = 0; odd = false; a = [(Float, Float)](repeating: (0, 0), count: 3)
        // the matched filter, root raised cosine 0.5, read between the samples
        let sps = rate / kind.baud, half = Int((4 * sps).rounded(.up)); span = 2 * half
        table = (0...Self.parts).flatMap { p in (0..<(2 * half)).map { k in Self.rrc((Double(k - half + 1) - Double(p) / Double(Self.parts)) / sps) / Float(sps) } }
        at = Double(half) + 1
    }
    static func rrc(_ t: Double, _ r: Double = 0.5) -> Float {
        if abs(t) < 1e-6 { return Float(1 - r + 4 * r / .pi) }
        if abs(abs(4 * r * t) - 1) < 1e-6 { return Float(r / 2.0.squareRoot() * ((1 + 2 / .pi) * sin(.pi / 4 / r) + (1 - 2 / .pi) * cos(.pi / 4 / r))) }
        return Float((sin(.pi * t * (1 - r)) + 4 * r * t * cos(.pi * t * (1 + r))) / (.pi * t * (1 - pow(4 * r * t, 2))))
    }
    private func follow() -> [Float] {
        let half = span / 2, sps = rate / kind.baud, ideal = sps / 2; var soft: [Float] = []; soft.reserveCapacity(Int(Double(re.count) / ideal) + 4)
        // narrow loops: the satellite moves slowly and the signal is weak
        let c1: Float = 0.012, c2: Float = 0.00004, t1: Float = 0.01, t2: Float = 0.00002
        re.withUnsafeBufferPointer { r in im.withUnsafeBufferPointer { m in table.withUnsafeBufferPointer { h in
            while Int(at) + half + 2 < r.count {
                let i = Int(at), f = Int((at - Double(i)) * Double(Self.parts)), w = h.baseAddress! + f * span, s = i - half + 1
                var x: Float = 0, y: Float = 0; vDSP_dotpr(r.baseAddress! + s, 1, w, 1, &x, vDSP_Length(span)); vDSP_dotpr(m.baseAddress! + s, 1, w, 1, &y, vDSP_Length(span))
                let p = (phase + turn * at) * 2 * .pi, c = Float(cos(p)), n = Float(sin(p)), u = x * c + y * n, v = y * c - x * n
                level += ((u * u + v * v) - level) * (level == 0 ? 1 : 0.001); let g = 1 / max(1e-12, level).squareRoot(), z = (u * g, v * g)
                a[0] = a[1]; a[1] = a[2]; a[2] = z; odd.toggle(); var e: Float = 0, k: Float = 0
                if kind.offset {
                    // first coordinate on even steps, second on odd ones: at its moment one is a bit, the other is changing
                    if odd { soft.append(z.0); e = z.0 > 0 ? z.1 : -z.1; k = (a[2].0 - a[0].0) * a[1].0 } else { soft.append(z.1); e = z.1 > 0 ? -z.0 : z.0; k = (a[2].1 - a[0].1) * a[1].1 }
                } else if odd {
                    soft.append(z.0); soft.append(z.1); e = (z.0 > 0 ? z.1 : -z.1) - (z.1 > 0 ? z.0 : -z.0); k = (a[2].0 - a[0].0) * a[1].0 + (a[2].1 - a[0].1) * a[1].1
                }
                if kind.offset || odd {
                    e = max(-1, min(1, e)); k = max(-1, min(1, k))
                    turn += Double(c2 * e) / ideal / 2 / .pi * (kind.offset ? 1 : 0.5); phase += Double(c1 * e) / 2 / .pi - Double(c2 * e) / ideal / 2 / .pi * (kind.offset ? 1 : 0.5) * at
                    step = max(ideal * 0.9995, min(ideal * 1.0005, step - Double(t2 * k) * ideal)); at -= Double(t1 * k) * ideal
                }
                at += step
            }
        } } }
        let gone = max(0, Int(at) - half - 8); if gone > 0 { re.removeFirst(gone); im.removeFirst(gone); at -= Double(gone); phase += turn * Double(gone); phase -= phase.rounded() }
        return soft
    }
}

/// The 80k mode spreads neighbouring bits over 16 seconds and marks every 72 with the byte 0x27.
final class LrptSpread {
    private static let stride = 36 * 2048
    private var raw: [Float] = [], bits: [Float] = [], ready = false, flip: Float = 1, base = 0
    func restart() { raw = []; bits = []; ready = false; base = 0 }
    /// Where the mark is, in 0..<80, and how the second coordinates are turned.
    private static let mark: [Float] = (0..<8).map { 0x27 >> (7 - $0) & 1 == 1 ? 1 : -1 }
    private func find(_ x: ArraySlice<Float>) -> (at: Int, flip: Float, q: Float) {
        let n = x.count / 80 - 1; var best = (0, Float(1), Float(0))
        for o in 0..<80 {
            // the sign of the whole does not matter, the relative one does
            var e: Float = 0, d: Float = 0
            for g in 0..<n { let p = x.startIndex + o + 80 * g; for k in Swift.stride(from: 0, to: 8, by: 2) { e += x[p + k] * Self.mark[k]; d += x[p + k + 1] * Self.mark[k + 1] } }
            let q = (abs(e) + abs(d)) / Float(8 * n); if q > best.2 { best = (o, (e < 0) == (d < 0) ? 1 : -1, q) }
        }
        return best
    }
    func push(_ s: [Float]) -> [Float] {
        raw += s; let chunk = 80 * 400
        while raw.count >= chunk + 160 {
            let m = find(raw[0..<(chunk + 80)]); if m.q < 0.35 { raw.removeFirst(chunk); if ready { bits += [Float](repeating: 0, count: chunk / 80 * 72) }; continue }
            if !ready { ready = true; flip = m.flip }
            // a shift of a few places is a slip of the rhythm: the groups stay whole
            var o = m.at; if o > 40, bits.count > 0 { o -= 80 }
            let same: Float = m.flip == flip ? 1 : -1; var take = max(0, o)
            if o < 0 { let lost = -o; bits += [Float](repeating: 0, count: 72); take = 80 - lost }
            for g in 0..<(chunk / 80 - 1) { let p = take + 80 * g + 8; for k in 0..<72 { bits.append(raw[p + k] * (k & 1 == 1 ? m.flip * same : 1)) } }
            raw.removeFirst(take + chunk - 80)
        }
        // bit m of the message travelled (m % 36) · 73728 places later
        let last = bits.count - 35 * Self.stride; guard last > 7200 else { return [] }
        let n = last / 72 * 72, out = bits.withUnsafeBufferPointer { b in (0..<n).map { b[$0 + $0 % 36 * Self.stride] } }
        bits.removeFirst(n); return out
    }
}

/// Frames of 1024 bytes: sync word, convolutional code, scrambling, four interleaved Reed-Solomon words.
final class LrptFrames {
    static let size = 16384
    private var s: [Float] = [], at: Int?, missed = 0, way = Way(), from = 0
    private(set) var count = 0
    private struct Way { var diff = false, swap = false, flip = false }
    func restart() { s = []; at = nil; missed = 0; from = 0 }
    static func code(_ bits: [UInt8]) -> [Float] {
        var r = 0; return bits.flatMap { b -> [Float] in r = (r << 1 | Int(b)) & 127; return [(r & 0x4F).nonzeroBitCount & 1 == 1 ? 1 : -1, (r & 0x6D).nonzeroBitCount & 1 == 1 ? 1 : -1] }
    }
    private static let marks: [(Way, [Float])] = {
        let w = Bits.of([0x1A, 0xCF, 0xFC, 0x1D]); var d = w, v: UInt8 = 0; for (k, b) in w.enumerated() { v ^= b; d[k] = v }
        return [(false, code(w)), (true, code(d))].flatMap { diff, c in [false, true].flatMap { swap in [false, true].map { flip in
            // the first bits depend on what came before
            (Way(diff: diff, swap: swap, flip: flip), (14..<64).map { k in let u = swap ? c[k ^ 1] : c[k]; return flip && k & 1 == 1 ? -u : u })
        } } }
    }()
    private static let noise: [UInt8] = { var s: UInt8 = 255; return (0..<255).map { _ in (0..<8).reduce(UInt8(0)) { v, _ in let n = (s >> 7 ^ s >> 5 ^ s >> 3 ^ s) & 1; defer { s = s >> 1 | n << 7 }; return v << 1 | s & 1 } } }()
    private func match(_ p: Int, _ m: [Float]) -> Float {
        var c: Float = 0, e: Float = 1e-9; for (k, v) in m.enumerated() { let x = s[p + 14 + k]; c += x * v; e += x * x }; return c / (e * Float(m.count)).squareRoot()
    }
    func push(_ x: [Float], pairs: Bool, _ out: ([UInt8]) -> Void) {
        s += x
        while s.count >= 2 * Self.size + 256 {
            if at == nil {
                var best: (Float, Int, Way) = (0, 0, way)
                for p in Swift.stride(from: 0, to: Self.size, by: pairs ? 2 : 1) { for m in Self.marks { let q = abs(match(p, m.1)); if q > best.0 { best = (q, p, m.0) } } }
                if best.0 < 0.62 { s.removeFirst(Self.size); continue }
                at = best.1; way = best.2; missed = 0
            }
            // the loop may have slipped by a few places
            var p = at!; let mine = Self.marks.filter { $0.0.diff == way.diff }
            if p < 6 { s.insert(contentsOf: [Float](repeating: 0, count: 6 - p), at: 0); p = 6 }
            var best: (Float, Int, Way) = (0, p, way)
            for d in [0, -1, 1, -2, 2, -3, 3, -4, 4] where !pairs || d & 1 == 0 { for m in mine { let q = abs(match(p + d, m.1)) - (d == 0 ? 0 : 0.1); if q > best.0 { best = (q, p + d, m.0) } } }
            if best.0 > 0.55 { p = best.1; way = best.2 }
            if let f = decode(p) { missed = 0; count += 1; out(f) } else { missed += 1 }
            let used = p + Self.size - 6; s.removeFirst(used); at = 6
            if missed > 5 { at = nil }
        }
    }
    private func decode(_ p: Int) -> [UInt8]? {
        let n = Self.size / 2 + 48; var x = [Float](repeating: 0, count: 2 * n)
        for k in 0..<n { var a = s[p + 2 * k], b = s[p + 2 * k + 1]; if way.flip { b = -b }; if way.swap { swap(&a, &b) }; x[2 * k] = a; x[2 * k + 1] = b }
        var b = Self.viterbi(x)
        if way.diff { for k in stride(from: b.count - 1, to: 0, by: -1) { b[k] ^= b[k - 1] } }
        var f = Bits.bytes(Array(b[32..<8192])); if !way.diff, b[8..<32].reduce(0, { $0 + Int($1) }) < 12 { f = f.map { ~$0 } }      // the last three bytes of the sync word hold 15 ones
        for k in f.indices { f[k] ^= Self.noise[k % 255] }
        for k in 0..<4 {
            var w = (0..<255).map { f[4 * $0 + k] }; guard ReedSolomon.ccsds.repair(&w, missing: 0) != nil else { return nil }
            for i in 0..<255 { f[4 * i + k] = w[i] }
        }
        return Array(f[0..<892])
    }
    /// Rate 1/2, 64 states, start unknown.
    static func viterbi(_ s: [Float]) -> [UInt8] {
        let n = s.count / 2; var cost = [Float](repeating: 0, count: 64), new = cost, back = [UInt64](repeating: 0, count: n)
        let sign: [(Float, Float)] = (0..<128).map { r in ((r & 0x4F).nonzeroBitCount & 1 == 1 ? 1 : -1, (r & 0x6D).nonzeroBitCount & 1 == 1 ? 1 : -1) }
        // both polynomials have the oldest and the newest bit: the branches of a pair differ only in sign
        let sa = (0..<32).map { sign[2 * $0].0 }, sb = (0..<32).map { sign[2 * $0].1 }
        s.withUnsafeBufferPointer { x in sa.withUnsafeBufferPointer { sa in sb.withUnsafeBufferPointer { sb in
            for i in 0..<n {
                let u = x[2 * i], v = x[2 * i + 1]; var d: UInt64 = 0
                cost.withUnsafeBufferPointer { c in new.withUnsafeMutableBufferPointer { w in
                    for j in 0..<32 {
                        let m = u * sa[j] + v * sb[j], a = c[j], b = c[j + 32], p = a + m, q = b - m, r = a - m, t = b + m
                        if q > p { w[2 * j] = q; d |= 1 << UInt64(2 * j) } else { w[2 * j] = p }
                        if t > r { w[2 * j + 1] = t; d |= 1 << UInt64(2 * j + 1) } else { w[2 * j + 1] = r }
                    }
                } }
                back[i] = d; swap(&cost, &new)
                if i & 1023 == 1023 { let m = cost.max()!; for k in 0..<64 { cost[k] -= m } }
            }
        } } }
        var t = cost.indices.max { cost[$0] < cost[$1] }!, out = [UInt8](repeating: 0, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) { out[i] = UInt8(t & 1); t = t >> 1 | Int(back[i] >> UInt64(t) & 1) << 5 }
        return out
    }
}

/// Packets of the camera: strips of 14 squares, 14 strips per line of squares, one packet type per channel (64–69) and 70 for the state of the instrument.
final class LrptPicture {
    static let width = 1568
    private var part: [UInt8] = [], next: Int?, rows: [Int: [Int: [UInt8]]] = [:]        // channel → line of squares → grey levels
    private var times: [(ms: Int, row: Int)] = [], first = 0, changed = false, sent = 0.0, begun = 0.0, who: [Int: Int] = [:]
    private(set) var number = 0, done = false
    func frame(_ f: [UInt8]) {
        let n = Int(f[2]) << 16 | Int(f[3]) << 8 | Int(f[4]), p = Int(f[8] & 7) << 8 | Int(f[9]); guard f[1] & 63 == 5 || f[1] & 63 == 63, f[1] & 63 != 63 else { return }
        if let e = next, e == n, !part.isEmpty { part += f[10...] } else { part = []; if p < 882 { part = Array(f[(10 + p)...]) } }
        next = (n + 1) & 0xFFFFFF
        while part.count >= 6 {
            let size = (Int(part[4]) << 8 | Int(part[5])) + 7; guard part.count >= size else { break }
            packet(Array(part[0..<size])); part.removeFirst(size)
        }
    }
    private func packet(_ p: [UInt8]) {
        let id = Int(p[0] & 7) << 8 | Int(p[1]); guard p.count > 27 else { return }
        if id == 70 { who[Int(p[26] >> 4), default: 0] += 1; return }
        guard (64...69).contains(id), p[15] == 0, p[16] == 0, p[17] == 0xFF, p[18] == 0xF0, p[14] <= 182, p[14] % 14 == 0 else { return }
        let ms = (Int(p[8]) << 24 | Int(p[9]) << 16 | Int(p[10]) << 8 | Int(p[11])) ; guard ms < 86_400_000 else { return }
        // the strips of a line all carry the time of the line, whatever the channel
        var row = 0
        if let t = times.last(where: { $0.ms == ms }) { row = t.row } else {
            if let t = times.last { var d = ms - t.ms; if d < -43_200_000 { d += 86_400_000 }
                if abs(d) > 1_200_000 { done = true; clear() } else { row = t.row + Int((Double(d) / Self.period).rounded()) } }
            if times.isEmpty { begin() }; times.append((ms, row)); if times.count > 40 { times.removeFirst(10) }
        }
        var line = rows[id]?[row] ?? [UInt8](repeating: 0, count: Self.width * 8)
        guard Jpeg.strip(p, from: 20, quality: Int(p[19]), into: &line, x: Int(p[14]) * 8) else { return }
        rows[id, default: [:]][row] = line; changed = true
    }
    /// Milliseconds between two lines of squares.
    static let period = 1232.0
    private static var passes = 0      // across readers: a new one must not overwrite the pictures already shown
    private func begin() { Self.passes += 1; number = Self.passes; done = false; who = [:]; clock = nil }
    private func clear() { rows = [:]; times = []; first = 0 }
    private var clock: Int?
    func stale(_ now: Double, every: Double, ended: Bool) -> Bool {
        if ended, !rows.isEmpty { done = true; sent = now; return true }
        guard changed, now - sent > every else { return false }; sent = now; changed = false; return true
    }
    func close() -> Bool { guard !rows.isEmpty else { return false }; done = true; return true }
    var words: String? {
        guard !rows.isEmpty else { return nil }
        let sat = who.max { $0.value < $1.value }.map { [0: "Meteor-M N2", 1: "Meteor-M N2-1", 2: "Meteor-M N2-2", 3: "Meteor-M N2-3", 4: "Meteor-M N2-4"][$0.key] ?? "Meteor-M" } ?? "Meteor-M"
        let all = rows.values.flatMap(\.keys), n = (all.max()! - all.min()! + 1) * 8
        return "\(sat) · canali " + rows.keys.sorted().map { "\($0 - 63)" }.joined(separator: " ") + " · \(n) righe"
    }
    /// Colour composition of the channels received, and the infrared alone if there is one.
    func images(start: Double) -> [RadioImage] {
        let ids = rows.keys.filter { rows[$0]!.count > 1 || done }.sorted(); guard !ids.isEmpty else { return [] }
        if begun == 0 || number != shown { begun = start; shown = number }
        let all = rows.values.flatMap(\.keys), lo = all.min()!, hi = all.max()!, n = hi - lo + 1, w = Self.width; var out: [RadioImage] = []
        func plane(_ id: Int, turned: Bool = false) -> [UInt8] {
            var p = [UInt8](repeating: 0, count: w * 8 * n); for (r, l) in rows[id]! { p.replaceSubrange(((r - lo) * w * 8)..<((r - lo + 1) * w * 8), with: turned ? l.map { $0 == 0 ? 0 : 255 - $0 } : l) }; return p
        }
        let seen = ids.filter { $0 <= 66 }, heat = ids.filter { $0 > 66 }
        // the colour one goes last: the page shows the last that arrived
        for (k, id) in heat.enumerated() { out.append(RadioImage(id: 4_000_001 + number * 10 + k, mode: "LRPT", start: begun, width: w, height: n * 8, rows: n * 8, color: false, pixels: plane(id, turned: true), done: done)) }
        // vegetation comes out green and snow light blue with 3-2-1, sea blue and clouds white with 2-2-1
        let mix = seen.count == 3 ? [66, 65, 64] : seen.count == 2 ? [seen[1], seen[1], seen[0]] : seen
        if mix.count == 3 {
            let a = plane(mix[0]), b = plane(mix[1]), c = plane(mix[2]); var p = [UInt8](repeating: 0, count: a.count * 3); for k in a.indices where a[k] > 0 && b[k] > 0 && c[k] > 0 { p[3 * k] = a[k]; p[3 * k + 1] = b[k]; p[3 * k + 2] = c[k] }
            out.append(RadioImage(id: 4_000_000 + number * 10, mode: "LRPT", start: begun, width: w, height: n * 8, rows: n * 8, color: true, pixels: p, done: done))
        } else if let o = mix.first { out.append(RadioImage(id: 4_000_000 + number * 10, mode: "LRPT", start: begun, width: w, height: n * 8, rows: n * 8, color: false, pixels: plane(o), done: done)) }
        if done { clear() }
        return out
    }
    private var shown = 0
}

/// The compression of the strips: baseline JPEG with the standard tables, without markers.
enum Jpeg {
    static let zigzag = [0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63]
    private static let quant = [16, 11, 10, 16, 24, 40, 51, 61, 12, 12, 14, 19, 26, 58, 60, 55, 14, 13, 16, 24, 40, 57, 69, 56, 14, 17, 22, 29, 51, 87, 80, 62, 18, 22, 37, 56, 68, 109, 103, 77, 24, 35, 55, 64, 81, 104, 113, 92, 49, 64, 78, 87, 103, 121, 120, 101, 72, 92, 95, 98, 112, 100, 103, 99]
    static func table(_ q: Int) -> [Float] { let r = q < 50 ? 5000 / Float(max(1, q)) : 200 - 2 * Float(q); return quant.map { max(1, (Float($0) * r / 100 + 0.5).rounded(.down)) } }
    /// Lengths and values: code → (value, length), the canonical way.
    static let dcCount = [0, 1, 5, 1, 1, 1, 1, 1, 1], dcValue = Array(0..<12)
    static let acCount = [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 125]
    static let acValue: [Int] = [1, 2, 3, 0, 4, 17, 5, 18, 33, 49, 65, 6, 19, 81, 97, 7, 34, 113, 20, 50, 129, 145, 161, 8, 35, 66, 177, 193, 21, 82, 209, 240, 36, 51, 98, 114, 130, 9, 10, 22, 23, 24, 25, 26, 37, 38, 39, 40, 41, 42, 52, 53, 54, 55, 56, 57, 58, 67, 68, 69, 70, 71, 72, 73, 74, 83, 84, 85, 86, 87, 88, 89, 90, 99, 100, 101, 102, 103, 104, 105, 106, 115, 116, 117, 118, 119, 120, 121, 122, 131, 132, 133, 134, 135, 136, 137, 138, 146, 147, 148, 149, 150, 151, 152, 153, 154, 162, 163, 164, 165, 166, 167, 168, 169, 170, 178, 179, 180, 181, 182, 183, 184, 185, 186, 194, 195, 196, 197, 198, 199, 200, 201, 202, 210, 211, 212, 213, 214, 215, 216, 217, 218, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 241, 242, 243, 244, 245, 246, 247, 248, 249, 250]
    static func codes(_ count: [Int], _ value: [Int]) -> [(code: Int, bits: Int, value: Int)] {
        var c = 0, k = 0, out: [(Int, Int, Int)] = []; for (l, n) in count.enumerated() { for _ in 0..<n { out.append((c, l + 1, value[k])); c += 1; k += 1 }; c <<= 1 }; return out
    }
    private static func wide(_ t: [(code: Int, bits: Int, value: Int)]) -> [UInt16] {      // by the next 16 bits: length and value, 0 if there is no such code
        var w = [UInt16](repeating: 0, count: 65536); for e in t { let s = 16 - e.bits; for k in (e.code << s)..<((e.code + 1) << s) { w[k] = UInt16(e.bits << 8 | e.value) } }; return w
    }
    private static let dc = wide(codes(dcCount, dcValue)), ac = wide(codes(acCount, acValue))
    private static let wave: [Float] = (0..<64).map { let u = $0 / 8, x = $0 % 8; return (u == 0 ? Float(0.125).squareRoot() : 0.5) * cos(Float(2 * x + 1) * Float(u) * .pi / 16) }
    /// Fourteen squares into the line (0 stays for what was not received); false if the data do not hold together.
    static func strip(_ d: [UInt8], from: Int, quality: Int, into line: inout [UInt8], x: Int) -> Bool {
        let q = table(quality), end = d.count * 8; var p = from * 8, last = 0, grey = [UInt8](repeating: 0, count: 14 * 64)
        func peek(_ n: Int) -> Int { var v = 0; let b = p >> 3; for k in 0..<4 { v = v << 8 | (b + k < d.count ? Int(d[b + k]) : 0) }; return v >> (32 - (p & 7) - n) & ((1 << n) - 1) }
        func value(_ n: Int) -> Int { if n == 0 { return 0 }; let v = peek(n); p += n; return v >> (n - 1) == 1 ? v : v - (1 << n) + 1 }
        for s in 0..<14 {
            var c = [Float](repeating: 0, count: 64); let h = dc[peek(16)]; if h == 0 { return false }
            p += Int(h >> 8); last += value(Int(h & 255)); c[0] = Float(last) * q[0]; var k = 1
            while k < 64 {
                let h = ac[peek(16)]; if h == 0 { return false }; p += Int(h >> 8); let v = Int(h & 255); if v == 0 { break }
                k += v >> 4; if v & 15 > 0 { let a = value(v & 15); if k > 63 { return false }; let z = zigzag[k]; c[z] = Float(a) * q[z] }; k += 1
            }
            if p > end { return false }
            var t = [Float](repeating: 0, count: 64)
            for r in 0..<8 { for x in 0..<8 { var v: Float = 0; for u in 0..<8 { v += c[8 * r + u] * wave[8 * u + x] }; t[8 * r + x] = v } }
            for x in 0..<8 { for y in 0..<8 { var v: Float = 128; for u in 0..<8 { v += t[8 * u + x] * wave[8 * u + y] }; grey[64 * s + 8 * y + x] = UInt8(max(1, min(255, v.rounded()))) } }
        }
        for s in 0..<14 { for y in 0..<8 { for k in 0..<8 { line[y * LrptPicture.width + x + 8 * s + k] = grey[64 * s + 8 * y + k] } } }
        return true
    }
}
