import Foundation
import Accelerate

/// Reads FT8, FT4 and JS8 messages from an audio stream, with no need for the clock: it searches for synchronisation at every instant.
/// What has been read is subtracted from the audio, so the weaker stations underneath come out too.
final class FtDecoder {
    let ft4: Bool, js: Bool, name: String
    private let sym: Int, nsym: Int, space: Double, tones: Int, sync: [(Int, Int)], text: FtText?, code: Ldpc
    private let dec: Int, spp: Int, win: [Float], spec: Spec, div = 4
    private var buf: [Float] = [], base = 0, seen: [(String, Double)] = []
    private var dur: Int { sym * nsym }
    private let span = Int(5 * FS)          // each instant is searched twice: the second time with more audio around it

    init(_ name: String, text: FtText? = nil) {
        let m = SyncMode.all.first { $0.name == name }!
        self.name = name; self.text = text; ft4 = name == "FT4"; js = name.hasPrefix("JS8")
        sym = Int((m.sym * FS).rounded()); nsym = m.nsym; tones = m.tones; space = FS / Double(sym)
        sync = m.sync.map { ($0.0, $0.1[0]) }; code = js ? Js8Code.ldpc : FtCode.ldpc
        spp = sym == 400 ? 25 : 32; dec = sym / spp; var w = hann(3 * dec); var g = 1 / w.reduce(0, +); vDSP_vsmul(w, 1, &g, &w, 1, vDSP_Length(w.count)); win = w
        spec = Spec.fitting(sym, pad: 2)
    }

    func push(_ x: [Float]) -> [FtMessage] {
        run(x).compactMap { $0.1 }.sorted { $0.freq < $1.freq }
    }
    /// JS8 frames: 72 bits of content and 3 of signalling.
    func frames(_ x: [Float]) -> [Js8Frame] { run(x).compactMap { $0.0 }.sorted { $0.start < $1.start } }

    private func run(_ x: [Float]) -> [(Js8Frame?, FtMessage?)] {
        buf += x
        let keep = dur + span + Int(0.5 * FS)
        if buf.count > keep { base += buf.count - keep; buf.removeFirst(buf.count - keep) }
        guard buf.count >= dur - sym else { return [] }
        var rms: Float = 0; vDSP_rmsqv(buf, 1, &rms, vDSP_Length(buf.count)); guard rms > 1e-6 else { return [] }
        var out: [(Js8Frame?, FtMessage?)] = []
        for _ in 0..<3 {
            let got = pass()
            out += got.0; if got.1 == 0 { break }
        }
        let now = Double(base + buf.count) / FS
        seen.removeAll { now - $0.1 > 60 }
        return out
    }

    private func pass() -> ([(Js8Frame?, FtMessage?)], Int) {
        var out: [(Js8Frame?, FtMessage?)] = [], n = 0
        for (s, f) in candidates() {
            guard let d = attempt(s, f) else { continue }
            n += 1; subtract(d.tones, d.start, d.freq)
            let t = Double(base + d.start) / FS
            if js {
                let b = Array(d.bits[87..<162]), key = b.map(String.init).joined()
                if seen.contains(where: { $0.0 == key && abs($0.1 - t) < Double(sym) / FS * 20 }) { continue }
                seen.append((key, t))
                out.append((Js8Frame(mode: name, start: t, freq: d.freq, snr: d.snr, bits: b, sure: d.errors < 30 && d.sync >= 12), nil))
                continue
            }
            let b = ft4 ? (0..<77).map { d.bits[$0] ^ FtCode.mask4[$0] } : Array(d.bits[0..<77])
            guard let l = text?.read(b, sure: d.errors < 30 && d.sync >= sync.count / 2) else { continue }
            if seen.contains(where: { $0.0 == l.text && abs($0.1 - t) < 3 }) { continue }
            seen.append((l.text, t))
            out.append((nil, FtMessage(mode: name, start: t, freq: d.freq, snr: d.snr, text: l.text, from: l.from, to: l.to, grid: l.grid)))
        }
        return (out, n)
    }

    /// Places where synchronisation emerges at least a little.
    private func candidates() -> [(Int, Double)] {
        let step = sym / div, lo = 200.0, cols = Int((3200 - lo) / (space / 2)), full = cols + 2 * tones
        let rows = (buf.count - sym) / step + 1, need = (sync.last!.0) * div
        guard rows > need else { return [] }
        let idx = (0..<full).map { Int(((lo + Double($0) * space / 2) / spec.hz).rounded()) }
        var q = [[Float]](), inv = q
        let used = Set(sync.map(\.0))
        let last = rows - 1 - need
        var wanted = [Bool](repeating: false, count: rows); for r in 0...last { for k in used { wanted[r + k * div] = true } }
        buf.withUnsafeBufferPointer { b in
            for r in 0..<rows {
                guard wanted[r] else { q.append([]); inv.append([]); continue }
                let p = spec.power(b.baseAddress! + r * step, sym), v = idx.map { $0 < p.count ? p[$0] : 0 }
                var s = [Float](repeating: 1e-20, count: cols)
                v.withUnsafeBufferPointer { v in for t in 0..<tones { vDSP_vadd(s, 1, v.baseAddress! + 2 * t, 1, &s, 1, vDSP_Length(cols)) } }
                vDSP_svdiv([1], s, 1, &s, 1, vDSP_Length(cols))
                q.append(v); inv.append(s)
            }
        }
        var c: [(Float, Int, Int)] = []
        let need0: Float = ft4 ? 0.42 : 0.24
        for r in 0...last {
            var a = [Float](repeating: 0, count: cols)
            for (k, t) in sync { q[r + k * div].withUnsafeBufferPointer { vDSP_vma($0.baseAddress! + 2 * t, 1, inv[r + k * div], 1, a, 1, &a, 1, vDSP_Length(cols)) } }
            for i in 0..<cols where a[i] > need0 * Float(sync.count) { c.append((a[i], r, i)) }
        }
        var out: [(Int, Int)] = []
        for x in c.sorted(by: { $0.0 > $1.0 }) where !out.contains(where: { abs($0.0 - x.1) <= 3 && abs($0.1 - x.2) <= 1 }) { out.append((x.1, x.2)); if out.count >= 120 { break } }
        return out.map { ($0.0 * step, lo + Double($0.1) * space / 2) }
    }

    private struct Read { var bits: [UInt8], tones: [Int], start: Int, freq: Double, snr: Int, errors: Int, sync: Int }

    private func attempt(_ s0: Int, _ f0: Double) -> Read? {
        // in baseband at 32 samples per symbol, with tone 0 at -tones/2 steps
        let lead = 2 * sym, a = s0 - lead, n = dur + 4 * sym + win.count, off = Double(tones / 2) * space
        var x = [Float](repeating: 0, count: n)
        for i in max(0, -a)..<min(n, buf.count - a) { x[i] = buf[a + i] }
        let z = baseband(x, f0 + off, win, step: dec), origin = (lead - win.count / 2) / dec        // sample where symbol 0 starts
        // references for each tone, with a common frequency correction
        func refs(_ df: Double) -> [[C]] { (0..<tones).map { t in (0..<spp).map { i in let p = -2 * Double.pi * (Double(t - tones / 2) + df / space) * Double(i) / Double(spp); return C(re: Float(cos(p)), im: Float(sin(p))) } } }
        func dot(_ at: Int, _ r: [C]) -> C { var re: Float = 0, im: Float = 0; guard at >= 0, at + spp <= z.count else { return C() }; for i in 0..<spp { let v = z[at + i], w = r[i]; re += v.re * w.re - v.im * w.im; im += v.re * w.im + v.im * w.re }; return C(re: re, im: im) }
        func power(_ d: Int, _ r: [[C]]) -> Float { sync.reduce(Float(0)) { $0 + dot(origin + d + $1.0 * spp, r[$1.1]).mag2 } }
        var dt = 0, df = 0.0
        let r0 = refs(0); dt = (-5...5).max { power($0, r0) < power($1, r0) }!
        var best: Float = 0
        for k in -5...5 { let v = Double(k) * space / 12, p = power(dt, refs(v)); if p > best { best = p; df = v } }
        let r = refs(df); dt = (dt - 2...dt + 2).max { power($0, r) < power($1, r) }!
        // complex symbols; the frequency correction also applies from one symbol to the next
        var cs = [[C]](repeating: [], count: nsym)
        for k in 0..<nsym { let p = -2 * Double.pi * df / space * Double(k), w = C(re: Float(cos(p)), im: Float(sin(p))); cs[k] = r.map { dot(origin + dt + k * spp, $0) * w } }
        var hits = 0
        for (k, t) in sync where cs[k].indices.max(by: { cs[k][$0].mag2 < cs[k][$1].mag2 }) == t { hits += 1 }
        guard hits >= (ft4 || js ? 8 : 7) else { return nil }
        for m in metrics(cs) {
            guard let b = code.decode(m) else { continue }
            let tn = js ? Js8.tones(b, name) : FtCode.tones(b, ft4: ft4); var sg: Float = 0, no: Float = 1e-20
            for k in 0..<nsym { sg += cs[k][tn[k]].mag2; no += cs[k][(tn[k] + tones / 2) % tones].mag2 }
            let snr = 10 * log10(max(Double(sg / no) - 1, 0.001)) - 10 * log10(2500 / space)
            var e = 0; for i in 0..<174 where (m[i] > 0) != (b[i] == 1) { e += 1 }
            return Read(bits: b, tones: tn, start: s0 + dt * dec, freq: f0 + df, snr: max(js ? -30 : -24, Int(snr.rounded())), errors: e, sync: hits)
        }
        return nil
    }

    /// Likelihoods of the 174 bits, summing 1, 2 or more symbols in phase; last the one normalised symbol by symbol.
    private func metrics(_ cs: [[C]]) -> [[Float]] {
        let per = ft4 ? 2 : 3, gray = js ? Array(0..<8) : ft4 ? FtCode.gray4 : FtCode.gray8
        let blocks = ft4 ? [5, 38, 71] : [7, 43]
        var out: [[Float]] = []
        for (g, own) in [(1, false), (2, false), (ft4 ? 4 : 3, false), (1, true)] {
            var l = [Float](); l.reserveCapacity(174)
            for b in blocks {
                var k = 0
                while k < 29 {
                    let n = min(g, 29 - k), nb = n * per, all = 1 << nb
                    var one = [Float](repeating: 0, count: nb), nul = one, sum = [C()]
                    for j in 0..<n { let c = cs[b + k + j]; sum = sum.flatMap { s in gray.map { s + c[$0] } } }
                    var tot: Float = 0
                    for v in 0..<all { let m = sum[v].mag; tot += m; for i in 0..<nb { if v >> (nb - 1 - i) & 1 == 1 { if m > one[i] { one[i] = m } } else if m > nul[i] { nul[i] = m } } }
                    for i in 0..<nb { l.append((one[i] - nul[i]) / (own ? max(tot, 1e-20) : 1)) }
                    k += n
                }
            }
            let v = l.reduce(Float(0)) { $0 + $1 * $1 } / 174, s = 2.83 / max(v.squareRoot(), 1e-20)
            out.append(l.map { $0 * s })
        }
        return out
    }

    /// GFSK waveform of the message.
    static func wave(_ tn: [Int], sym: Int, f: Double, space: Double, bt: Double) -> (cos: [Float], sin: [Float]) {
        let c = Double.pi * (2 / log(2.0)).squareRoot() * bt
        let pulse = (0..<3 * sym).map { i -> Double in let t = (Double(i) + 0.5) / Double(sym) - 1.5; return 0.5 * (erf(c * (t + 0.5)) - erf(c * (t - 0.5))) }
        var fr = [Double](repeating: 0, count: (tn.count + 2) * sym)
        for (k, t) in ([tn[0]] + tn + [tn.last!]).enumerated() { for i in 0..<3 * sym { let j = (k - 1) * sym + i; if j >= 0, j < fr.count { fr[j] += Double(t) * pulse[i] } } }
        var ph = 0.0, a = [Float](), b = a; a.reserveCapacity(tn.count * sym); b.reserveCapacity(tn.count * sym)
        for i in 0..<tn.count * sym { a.append(Float(cos(ph))); b.append(Float(sin(ph))); ph += 2 * .pi * (f + fr[i + sym] * space) / FS; if ph > 6.283185307 { ph -= 2 * .pi } }
        return (a, b)
    }
    private func subtract(_ tn: [Int], _ start: Int, _ f: Double) {
        let w = Self.wave(tn, sym: sym, f: f, space: space, bt: ft4 ? 1 : js ? 6 : 2), n = w.cos.count, hop = 160, half = 8
        // slow amplitude and phase, estimated over a third of a second
        var p = [C](repeating: C(), count: n / hop + 1)
        for i in max(0, -start)..<min(n, buf.count - start) { let v = buf[start + i]; p[i / hop].re += v * w.cos[i]; p[i / hop].im -= v * w.sin[i] }
        let amp = p.indices.map { k -> C in
            var s = C(), g: Float = 0
            for j in max(0, k - half)...min(p.count - 1, k + half) { let h = Float(1 + cos(Double.pi * Double(j - k) / Double(half + 1))); s.re += h * p[j].re; s.im += h * p[j].im; g += h * Float(hop) }
            return C(re: 2 * s.re / g, im: 2 * s.im / g)
        }
        for i in max(0, -start)..<min(n, buf.count - start) {
            let u = (Float(i) + 0.5) / Float(hop) - 0.5, k = max(0, min(amp.count - 2, Int(u))), q = u - Float(k), a = amp[k], b = amp[k + 1]
            buf[start + i] -= (a.re + (b.re - a.re) * q) * w.cos[i] - (a.im + (b.im - a.im) * q) * w.sin[i]
        }
    }
}
