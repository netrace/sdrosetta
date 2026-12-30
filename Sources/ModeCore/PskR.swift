import Foundation

/// Two-phase PSK with a rate-half K=7 code and the MFSK alphabet. Of the two bits of each pair the first travels `depth` pairs later.
/// PSK63F has no interleaver; single-carrier PSK63R is not in the reference: without certain proof it stays out.
enum PskR {
    struct Plan { var R: Double, depths: [Int] }
    static let plans: [(String, Plan)] = [("PSK63F", Plan(R: 62.5, depths: [0])), ("PSK125R", Plan(R: 125, depths: [40])), ("PSK250R", Plan(R: 250, depths: [80])), ("PSK500R", Plan(R: 500, depths: [160]))]
    static func plan(_ m: String) -> Plan? { plans.first { $0.0 == m }?.1 }
    static func name(_ R: Double, _ depth: Int) -> String { R < 100 ? "PSK63F" : "PSK\(Int(R))R" }

    /// How to put the bits back in order: which of the two comes first, interleaver.
    struct Order { var odd = 0, depth = 0, flip = false, fit: Float = 0 }
    static func pairs(_ s: [Float], _ odd: Int, _ depth: Int) -> [Float] {
        let n = (s.count - odd) / 2 - depth; guard n > 0 else { return [] }
        return (0..<n).flatMap { [s[2 * ($0 + depth) + odd], s[2 * $0 + 1 + odd]] }
    }
    static func order(_ s: [Float], _ p: Plan) -> Order? {
        var best: Order?
        for depth in p.depths {
            let c = (0...1).map { pairs(s, $0, depth) }; guard c[1].count > 240 else { continue }
            let v = c.map { Stanag.viterbi($0) }, odd = v[0].fit >= v[1].fit ? 0 : 1, bits = v[odd].bits
            // in the preamble both alignments match: wait for the text
            guard v[odd].fit > 0.9, v[odd].fit > v[1 - odd].fit + 0.03, v[odd].fit > (best?.fit ?? 0) else { continue }
            // the code also matches with inverted bits: the start of the call decides, or which of the two texts looks like a language
            let back = bits.map { 1 - $0 }, (a, sa) = worth(bits), (b, sb) = worth(back)
            guard max(a, b) > 0.3, sa != sb || abs(a - b) > 0.4 else { continue }
            best = Order(odd: odd, depth: depth, flip: sa != sb ? sb : b > a, fit: v[odd].fit)
        }
        return best
    }
    /// Taste of the letters (very low if there are not enough), and whether the bits contain the start of a call.
    private static func worth(_ bits: [UInt8]) -> (Double, Bool) {
        let k = opening(bits); var m = MfskText(); let t = m.push(k.map { Array(bits[$0...]) } ?? bits)
        return (t.good >= 12 && t.good > 6 * t.bad && Set(t.text).count >= 4 ? taste(t.text) : -9, k != nil)
    }
    /// End of the preamble: 1010… and a null character. Before that only the interleaver's run-in comes out.
    static func opening(_ b: [UInt8]) -> Int? {
        b.count < 21 ? nil : (0...b.count - 21).last { b[$0..<$0 + 21].elementsEqual(start) }.map { $0 + 11 }
    }
    private static let start: [UInt8] = Array("101010101011101011100".utf8).map { $0 - 48 }
    /// How much the text looks like a language (bits per letter). The code also matches with inverted bits: only the text tells.
    static func taste(_ t: String) -> Double {
        var s = 0.0, last: Character = " "
        for c in t { s += Throb.taste(c.isASCII ? Character(c.uppercased()) : "~", 45) - (last.isLowercase && c.isUppercase ? 2 : 0); last = c }
        return s / Double(max(1, t.count))
    }
    static func window(_ T: Int) -> [Float] { let w = hann(T), g = 1 / w.reduce(0, +); return w.map { $0 * g } }

    /// Symbol timing (start of the window), corrected frequency and phase differences in a stretch.
    struct Sense { var soft: [Float], f: Double, at: Int }
    static func sense(_ x: [Float], _ f0: Double, _ R: Double) -> Sense? {
        let T = Int(FS / R), step = T / 16, b = baseband(x, f0, window(T), step: step); guard b.count > 16 * 200 else { return nil }
        var e = [Float](repeating: 0, count: 16); let cap = 6 * b.map(\.mag2).median
        for i in b.indices { e[i & 15] += min(b[i].mag2, cap) }
        let ph = e.indices.max { e[$0] < e[$1] }!
        guard e.min()! < 0.93 * e[ph] else { return nil }
        let s = stride(from: ph, to: b.count, by: 16).map { b[$0] }; var u = [C](), m = C()
        for i in 1..<s.count { let v = s[i] * s[i - 1].conj; u.append(v); m = m + (v * v).unit }
        let q = m.mag / Float(u.count), th = atan2(m.im, m.re) / 2, r = C(re: cos(-th), im: sin(-th)); guard q > 0.2 else { return nil }
        let k = 1 / max(u.map(\.mag).mean, 1e-20)
        return Sense(soft: u.map { ($0 * r).re * k }, f: f0 + Double(th) / (2 * .pi) * R, at: ph * step)
    }
    /// The phase comparison also matches half a baud away, with inverted bits: start from where there is more energy.
    static func lock(_ x: [Float], _ f0: Double, _ p: Plan) -> (Sense, Order)? {
        guard let s = sense(x, f0, p.R) else { return nil }
        // to rule out a plain PSK the tail is enough
        guard p.depths.contains(where: { d in (0...1).contains { Stanag.viterbi(pairs(Array(s.soft.suffix(2 * (d + 250))), $0, d)).fit > 0.88 } }) else { return nil }
        let w = window(Int(FS / p.R))
        let near = (-2...2).map { k -> (Double, Float) in let f = s.f + Double(k) * p.R / 2; return (f, baseband(x, f, w, step: w.count / 2).map(\.mag2).mean) }
        let c = near.max { $0.1 < $1.1 }!.0
        guard var t = c == s.f ? s : sense(x, c, p.R), var o = order(t.soft, p) else { return nil }
        // inverted text: the true centre is half a baud to the side, on the stronger one
        if o.flip {
            let k = near.firstIndex { $0.0 == c }!, up = k < 4 ? near[k + 1].1 : 0, down = k > 0 ? near[k - 1].1 : 0
            // if the centre really stands out, it is the text that misleads: wait for the next window
            guard max(up, down) > 0.85 * near[k].1 else { return nil }
            guard let v = sense(x, t.f + (up > down ? 0.5 : -0.5) * p.R, p.R), let q = order(v.soft, p), !q.flip else { return nil }
            t = v; o = q
        }
        return (t, o)
    }
    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        var out: [Hit] = []
        for (_, p) in plans {
            let R = p.R; var c: [(Double, Double)] = []
            for f in stride(from: 250 + R / 2, to: 3300 - R / 2, by: max(psd.hz, R / 10)) {
                let a = psd.avg(f - R / 2, f + R / 2), r = a / max(psd.avg(f - 2 * R, f - 1.2 * R), psd.avg(f + 1.2 * R, f + 2 * R), 1e-20)
                if r > 1.5 { c.append((f, r)) }
            }
            var used: [Double] = []         // same signal read at two speeds: the code that matches better counts
            for (f0, _) in c.sorted(by: { $0.1 > $1.1 }) where used.count < 6 && !used.contains(where: { abs($0 - f0) < R * 0.6 }) {
                used.append(f0)
                guard let (s, o) = lock(x, f0, p) else { continue }
                var h = Hit(mode: name(R, o.depth), lo: s.f - R / 2, hi: s.f + R / 2, certainty: .verified, score: 1 + Double(o.fit), detail: "codice di correzione riscontrato")
                h.snr = psd.snr(s.f - R, s.f + R)
                if out.contains(where: { $0.overlaps(h) && $0.score >= h.score }) { continue }
                out.removeAll { $0.overlaps(h) }; out.append(h)
            }
        }
        return out
    }
}

final class PskRReader: LiveText {
    let mode: String; private(set) var over = false
    var band: (Double, Double) { (f - R / 2, f + R / 2) }
    private let id: Int, R: Double, T: Int, len: Int, win: [Float], order: PskR.Order
    private var f: Double, buf: [Float], base: Int, at: Int, first = 0
    private var soft: [Float] = [], beat = [Float](repeating: 0, count: 5), weak = 0
    private var conv = ConvStream(), letters = MfskText(), text = "", fits: Float = 0, count = 0

    init?(_ hit: Hit, id: Int, audio: [Float], now: Int) {
        guard let p = PskR.plan(hit.mode) else { return nil }
        let tail = min(audio.count, 80_000)
        guard let (s, o) = PskR.lock(Array(audio.suffix(tail)), hit.center, p) else { return nil }
        self.id = id; R = p.R; T = Int(FS / p.R); len = max(64, Int(p.R / 2)); win = PskR.window(T); order = o; mode = PskR.name(p.R, o.depth)
        f = s.f; buf = audio; base = now - audio.count
        let lock = now - tail + s.at; at = lock
        // backwards as long as the phases hold
        var q = lock, miss = 0, back: [[Float]] = []
        while q - (len + 1) * T - T >= base, Double(miss * len) / R < 4 {
            q -= len * T; let b = block(q)
            if b.q > 0.3 { q += b.shift; miss = 0 } else { miss += 1 }
            back.append(known(b))
        }
        beat = [Float](repeating: 0, count: 5); f = s.f
        // parity is counted from the point where it was found
        let old = back.reversed().flatMap { $0 }
        soft = old; first = q; advance()
        if (old.count + o.odd) % 2 == 1, !soft.isEmpty { soft.removeFirst() }
    }
    /// `len` phase differences from the symbol whose window starts at `p`; suggested shift.
    private func block(_ p: Int) -> (soft: [Float], q: Float, shift: Int) {
        let step = T / 16, i = p - 2 * step - base, n = (len + 1) * T + 6 * step
        guard i >= 0, i + n <= buf.count else { return ([Float](repeating: 0, count: len), 0, 0) }
        let b = baseband(Array(buf[i..<i + n]), f, win, step: step)
        for e in 0..<5 { var s: Float = 0; for k in 0...len where e + 16 * k < b.count { s += b[e + 16 * k].mag2 }; beat[e] = 0.7 * beat[e] + s }
        var u = [C](), m = C()
        for k in 1...len { let v = (2 + 16 * k < b.count ? b[2 + 16 * k] : C()) * b[2 + 16 * (k - 1)].conj; u.append(v); m = m + (v * v).unit }
        let q = m.mag / Float(len), th = q > 0.3 ? atan2(m.im, m.re) / 2 : 0, r = C(re: cos(-th), im: sin(-th)), g = 1 / max(u.map(\.mag).mean, 1e-20)
        if q > 0.3 { f += 0.3 * Double(th) / (2 * .pi) * R }
        let top = beat.indices.max { beat[$0] < beat[$1] }!
        var move = 0; if top != 2, beat[top] > 1.01 * beat[2] { move = top > 2 ? 1 : -1; beat = [Float](repeating: 0, count: 5) }
        return (u.map { ($0 * r).re * g }, q, move * step)
    }
    /// What a block tells: nothing on noise; almost nothing where noise alone gets now and then, so that `ConvStream` does not take it for a signal.
    private func known(_ b: (soft: [Float], q: Float, shift: Int)) -> [Float] { b.q > 0.3 ? b.soft : b.soft.map { b.q > 0.22 ? 0.04 * $0 : 0 } }
    private func advance() {
        while at + (len + 2) * T < base + buf.count {
            let b = block(at); soft += known(b)
            weak = b.q > 0.25 ? 0 : weak + 1; at += len * T + (b.q > 0.3 ? b.shift : 0)
        }
        let k = at - 2 * T - base; if k > 80_000 { buf.removeFirst(k); base += k }
    }
    func push(_ x: [Float]) -> Reading? {
        buf += x; if !x.isEmpty { advance() }
        let had = text.count; over = Double(weak * len) / R > 6
        // in short pieces: the noise before and after is discarded without touching the rest
        while true {
            let ready = soft.count / 2 - order.depth, least = fed ? 60 : 140, n = min(ready, least); guard n >= least || over && fed && n > 0 else { break }
            fed = true                    // ConvStream wants a first piece of at least 130 pairs
            let c = PskR.pairs(Array(soft[..<(2 * (n + order.depth))]), 0, order.depth); soft.removeFirst(2 * n)
            take(conv.push(c))
        }
        if over, fed { take(conv.push([], end: true)) }
        guard text.count != had || over || letters.closing.ended != ended, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        ended = letters.closing.ended
        var r = Reading(id: id, mode: mode, start: Double(first) / FS, freq: f, snr: nil, text: text, from: Streamed.sender(text, ended: ended), to: nil, grid: nil)
        r.checked = fits / Float(max(1, count)) > 0.93; r.done = over; r.ended = ended
        return r
    }
    private func take(_ v: (bits: [UInt8], fit: Float, blank: [Bool])) {
        guard !v.bits.isEmpty else { return }
        guard v.fit > 0.885 else { letters.reset(); if !text.isEmpty, !text.hasSuffix(" … ") { text += " … " }; return }
        let all = tail + v.bits, blank = shade + v.blank; tail = Array(all.suffix(20)); shade = Array(blank.suffix(20)); fits += v.fit; count += 1
        if text.count < 80, let k = PskR.opening(all) { letters.reset(); text = letters.push(Array(all[k...]), blank: Array(blank[k...])).text } else { text += letters.push(v.bits, blank: v.blank).text }
    }
    private var tail: [UInt8] = [], shade: [Bool] = [], fed = false, ended = false
}
