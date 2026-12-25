import Foundation
import Accelerate

/// MT63 (SP9VRC): 64 portanti DBPSK, ogni lettera è una sequenza di Walsh di 64 bit sparsa nel tempo su 32 o 64 simboli.
/// Le portanti dispari cambiano fase mezzo simbolo dopo le pari: è l'impronta che lo distingue da tutto il resto.
enum Mt63 {
    static let widths = [500, 1000, 2000]
    /// Durata di simbolo e lunghezza dell'impulso (campioni a 8 kHz), passo fra le portanti (Hz).
    static func plan(_ w: Int) -> (T: Int, N: Int, df: Double) { (800_000 / w, 2_048_000 / w, Double(w) / 64) }
    /// Forma dell'impulso, come somma di coseni: simboli e portanti vicini non si disturbano.
    static func shape(_ n: Int) -> [Float] {
        let c = [0.24878, 0.41643, 0.2108, 0.04597, 0.03448, 0.04368, 0.01095, -0.00458, -0.00512, -0.00109]
        return (0..<n).map { i in let p = 2 * Double.pi * (Double(i) - Double(n) / 2) / Double(n); return Float(c.indices.reduce(0.0) { $0 + c[$1] * cos(Double($1) * p) }) }
    }
    /// Di quanti simboli viaggia in ritardo ogni bit della lettera.
    static let delays: [Int: [Int]] = [32: delay(32) { 4 + $0 % 4 }, 64: delay(64) { ($0 + 1) % 64 }]
    private static func delay(_ L: Int, _ step: (Int) -> Int) -> [Int] {
        var p = 0; return (0..<64).map { i in defer { p = (p + step(i)) % L }; return (L - p) % L }
    }
    /// Lettera più vicina a 64 valori morbidi (`d` > 0: nessun salto di fase) e quanto spicca: 64 perfetta, circa 6 sul rumore.
    static func letter(_ d: [Float]) -> (code: Int, fit: Float) {
        var w = d, e: Float = 1e-20; for v in d { e += v * v }
        var h = 1
        while h < 64 { for a in stride(from: 0, to: 64, by: 2 * h) { for i in a..<a + h { let x = w[i], y = w[i + h]; w[i] = x + y; w[i + h] = x - y } }; h *= 2 }
        var k = 0; for i in 1..<64 where abs(w[i]) > abs(w[k]) { k = i }
        let neg = (w[k] > 0) == (k.nonzeroBitCount & 1 == 0)
        return (neg ? k + 64 : k, w[k] * w[k] / e)
    }

    struct Found { var width: Int, f0: Double, at: Int, q: Float }      // f0: prima portante; at: inizio di un simbolo delle portanti pari
    /// Cerca per una larghezza: coerenza delle fasi raddoppiate su 64 portanti, meno quella che si ha scambiando pari e dispari.
    static func search(_ x: [Float], _ w: Int, near: Double? = nil) -> Found? {
        let (T, N, df) = plan(w), n = 2 * N, step = T / 8, hz = FS / Double(n), K = (x.count - N) / step - 8
        guard K > 8 * 12 else { return nil }
        let win = shape(N), fft = CFft(n), top = min(n / 2, Int(3500 / hz)), low = Int(200 / hz)
        // passo doppio della FFT: mezza riga di precisione; le portanti distano 8 righe
        var hist = [[C]](), sum = [[C]](repeating: [C](repeating: C(), count: top), count: 8), num = [Int](repeating: 0, count: 8)
        let turn = (0..<top).map { b -> C in let a = -4 * Double.pi * Double(b * T % n) / Double(n); return C(re: Float(cos(a)), im: Float(sin(a))) }
        x.withUnsafeBufferPointer { b in
            for t in 0..<K + 8 {
                let z = fft.run(b.baseAddress! + t * step, N, win)
                if t >= 8 {
                    let o = hist[t % 8]
                    sum[t % 8].withUnsafeMutableBufferPointer { s in for k in low..<top { let u = z[k] * o[k].conj, v = (u * u); let m = v.mag; if m > 1e-30 { s[k].re += v.re / m; s[k].im += v.im / m } } }
                    num[t % 8] += 1; hist[t % 8] = z
                } else { hist.append(z) }
            }
        }
        for t in 0..<8 { for k in low..<top { let v = sum[t][k] * turn[k]; let c = 1 / Float(max(1, num[t])); sum[t][k] = C(re: v.re * c, im: v.im * c) } }
        var best: (Float, Int, Int, C) = (0, 0, 0, C())
        let from = near.map { max(low, Int(($0 - 3 * df) / hz)) } ?? low, to = near.map { min(top - 505, Int(($0 + 3 * df) / hz)) } ?? top - 505
        guard from <= to else { return nil }
        for b in from...to {
            var ev = [C](repeating: C(), count: 8), od = ev
            for t in 0..<8 { sum[t].withUnsafeBufferPointer { s in var v = C(), w = C(); for i in 0..<32 { v = v + s[b + 16 * i]; w = w + s[b + 8 + 16 * i] }; ev[t] = v; od[t] = w } }
            for t in 0..<8 {
                let s = ev[t] + od[(t + 4) & 7], q = (s.mag - (ev[(t + 4) & 7] + od[t]).mag) / 64
                if q > best.0 { best = (q, t, b, s) }
            }
        }
        guard best.0 > 4.6 / Float(64 * num.min()!).squareRoot() else { return nil }
        // la coerenza deve venire da tutta la banda, non da un angolo
        var part = 0
        for q in 0..<4 {
            var a = C(), c = C()
            for i in 16 * q..<16 * q + 16 { let k = best.2 + 8 * i, t = best.1 + 4 * (i & 1); a = a + sum[t & 7][k]; c = c + sum[(t + 4) & 7][k] }
            if (a.mag - c.mag) / 16 > 0.35 * best.0 { part += 1 }
        }
        guard part >= 3 else { return nil }
        let off = Double(atan2(best.3.im, best.3.re)) / (4 * Double.pi * Double(T) / FS)
        // ultimo simbolo intero del tratto
        let last = (K + 7 - best.1) / 8 * 8 + best.1
        return Found(width: w, f0: Double(best.2) * hz + off, at: last * step, q: best.0)
    }
    /// L'MT63 trasmette senza pause. Un treno di impulsi al passo dei simboli ha le fasi in ordine, ma la potenza sta in pochi istanti:
    /// secondo per secondo, quanta ne tiene il quinto più forte dei tratti di 10 ms (circa un terzo per l'MT63, tutta per gli impulsi).
    static func steady(_ x: [Float]) -> Bool {
        let e = stride(from: 0, to: x.count - 80, by: 80).map { i -> Float in var s: Float = 0; for v in x[i..<i + 80] { s += v * v }; return s }
        let share = stride(from: 0, to: e.count - 99, by: 100).map { i -> Float in let v = e[i..<i + 100].sorted(by: >), all = v.reduce(0, +); return all > 0 ? v.prefix(20).reduce(0, +) / all : 0 }
        return share.isEmpty || share.sorted()[share.count / 2] < 0.6
    }
    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        var best: Found?
        for w in widths { if let f = search(x, w), f.q > (best?.q ?? 0) { best = f } }
        guard let f = best else { return [] }
        let df = plan(f.width).df
        var h = Hit(mode: "MT63-\(f.width)", lo: f.f0 - df / 2, hi: f.f0 + 63.5 * df, certainty: .probable, score: 1.2 + Double(f.q), detail: "64 portanti in fase")
        // le portanti sono tutte ugualmente forti: se la potenza sta in un quarto della banda è altro (un PSK veloce, per esempio)
        let W = h.hi - h.lo, part = (0...6).map { k in psd.avg(h.lo + Double(k) * W / 8, h.lo + Double(k + 2) * W / 8) }
        guard part.max()! < 3.4 * psd.avg(h.lo, h.hi) else { return [] }
        guard steady(x) else { return [] }
        h.snr = psd.snr(h.lo, h.hi)
        return [h]
    }
}

/// FFT di un tratto reale con finestra e zeri in coda, che conserva la fase.
final class CFft {
    let n: Int; private let lg: vDSP_Length, setup: FFTSetup
    private var buf: [Float], re: [Float], im: [Float]
    init(_ n: Int) { self.n = n; lg = vDSP_Length(n.trailingZeroBitCount); setup = vDSP_create_fftsetup(lg, FFTRadix(kFFTRadix2))!; buf = [Float](repeating: 0, count: n); re = [Float](repeating: 0, count: n / 2); im = re }
    deinit { vDSP_destroy_fftsetup(setup) }
    func run(_ x: UnsafePointer<Float>, _ len: Int, _ win: [Float]) -> [C] {
        vDSP_vmul(x, 1, win, 1, &buf, 1, vDSP_Length(len))
        var out = [C](repeating: C(), count: n / 2)
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in
            var s = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!)
            buf.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, vDSP_Length(n / 2)) }
            vDSP_fft_zrip(setup, &s, 1, lg, FFTDirection(FFT_FORWARD)); m[0] = 0
            for k in 0..<n / 2 { out[k] = C(re: r[k], im: m[k]) }
        } }
        return out
    }
}

final class Mt63Reader: LiveText {
    private(set) var mode: String, over = false
    var band: (Double, Double) { let f = f0 + Double(off) * df; return (f - df / 2, f + 63.5 * df) }
    private static let M = 8                        // portanti in più per lato: la prima non si sa con certezza
    private let id: Int, T: Int, N: Int, df: Double, width: Int
    private var f0: Double, turn = 0.0, wave: [(c: [Float], s: [Float])] = []
    private var buf: [Float], base: Int, at = 0, first = 0
    private var rows: [[Float]] = [], gone = 0, weak = 0, check = 0, trimmed = false
    private var L = 32, off = 0
    private static let look = 4
    private var near: [(code: Int, fit: Float)] = [], text = "", high = false, lead = -1, fits: Float = 0, count = 0

    init?(_ hit: Hit, id: Int, audio: [Float], now: Int) {
        guard let w = Mt63.widths.first(where: { hit.mode.hasPrefix("MT63-\($0)") }) else { return nil }
        self.id = id; width = w; (T, N, df) = Mt63.plan(w); mode = "MT63-\(w)"; buf = audio; base = now - audio.count
        let tail = min(audio.count, 80_000)
        guard let f = Mt63.search(Array(audio.suffix(tail)), w, near: hit.lo + df / 2) else { return nil }
        f0 = f.f0; tune()
        // all'indietro finché le fasi tengono, correggendo l'orologio
        let lock = now - tail + f.at - 8 * T
        var p = lock, back: [[[Float]]] = [], miss = 0
        at = lock
        while p - 9 * T >= base, Double(miss) * 8 * Double(T) < 4 * FS {
            p -= 8 * T; let b = best(p)
            if b.q > 0.12 { p = b.at; turn = b.turn; miss = 0 } else { miss += 1 }
            back.append(b.rows)
        }
        rows = back.reversed().flatMap { $0 }; first = p
        turn = 0; advance()
        guard lockOn() else { return nil }
        mode = "MT63-\(w)" + (L == 64 ? "L" : "S")
    }
    private func tune() {
        let win = Mt63.shape(N)
        wave = (-Self.M..<64 + Self.M).map { j in
            let w = 2 * Double.pi * (f0 + Double(j) * df) / FS
            return ((0..<N).map { win[$0] * Float(cos(w * Double($0))) }, (0..<N).map { -win[$0] * Float(sin(w * Double($0))) })
        }
    }
    /// Otto simboli da `p` (inizio di quello prima del primo): differenze di fase e quanto sono coerenti.
    private func block(_ p: Int) -> (rows: [[Float]], q: Float, turn: Double) {
        let n = wave.count; var prev = [C](repeating: C(), count: n), u = [[C]](), s = C()
        var spin = [C](); for j in 0..<n { let a = -2 * Double.pi * (((f0 + Double(j - Self.M) * df) * Double(T) / FS).truncatingRemainder(dividingBy: 1)) - turn; spin.append(C(re: Float(cos(a)), im: Float(sin(a)))) }
        buf.withUnsafeBufferPointer { b in
            for k in 0...8 {
                var r = [C](repeating: C(), count: n)
                for j in 0..<n {
                    let i = p + k * T + ((j - Self.M) & 1 == 1 ? T / 2 : 0) - base; var z = C()
                    if i >= 0, i + N <= b.count { vDSP_dotpr(b.baseAddress! + i, 1, wave[j].c, 1, &z.re, vDSP_Length(N)); vDSP_dotpr(b.baseAddress! + i, 1, wave[j].s, 1, &z.im, vDSP_Length(N)) }
                    if k > 0 { let v = z * prev[j].conj * spin[j]; r[j] = v; if j >= Self.M, j < 64 + Self.M { let q = v * v; s = s + q.unit } }
                    prev[j] = z
                }
                if k > 0 { u.append(r) }
            }
        }
        // peso con la radice dell'ampiezza: le portanti affievolite contano meno
        let out = u.map { r in r.map { $0.re / max($0.mag, 1e-30).squareRoot() } }
        return (out, s.mag / 512, Double(atan2(s.im, s.re)) / 2)
    }
    private func best(_ p: Int) -> (rows: [[Float]], q: Float, at: Int, turn: Double) {
        var o = block(p), a = p; let mid = o.q
        for e in [-T / 32, T / 32] { let v = block(p + e); if v.q > o.q, v.q > mid + 0.01 { o = v; a = p + e } }
        return (o.rows, o.q, a, turn + 0.3 * o.turn)
    }
    private func advance() {
        while at + 9 * T + T / 2 + N + T / 32 < base + buf.count {
            let b = best(at); rows += b.rows
            if b.q > 0.12 { at = b.at; turn = b.turn; weak = 0 } else { weak += 1 }
            at += 8 * T
            // lo scarto di frequenza si riporta nelle portanti di prova quando pesa
            let hz = turn / (2 * Double.pi) * FS / Double(T)
            if abs(hz) > df / 40 { f0 += hz; turn = 0; tune() }
        }
        let k = at - 2 * T - base; if k > 80_000 { buf.removeFirst(k); base += k }
    }
    private func read(_ n: Int, _ L: Int, _ s: Int) -> (code: Int, fit: Float) {
        let dl = Mt63.delays[L]!; var v = [Float](repeating: 0, count: 64)
        for i in 0..<64 { v[i] = rows[n + dl[i] + (s & 1 == 1 && i & 1 == 1 ? 1 : 0)][Self.M + s + i] }
        return Mt63.letter(v)
    }
    /// Intercalatore e prima portante: vince la lettura le cui lettere spiccano di più.
    private func lockOn() -> Bool {
        var top: (Float, Int, Int) = (0, 0, 0), next: Float = 0
        for l in [32, 64] {
            let ready = rows.count - l; guard ready >= 16 else { continue }
            for s in -Self.M...Self.M {
                // un segnale a riposo torna con ogni intercalatore: servono lettere vere
                let c = (max(0, ready - 60)..<ready).map { read($0, l, s) }, real = c.filter { $0.code > 0 }
                guard real.count >= 8, Set(real.map(\.code)).count >= 4, real.map(\.fit).mean > 10.5 else { continue }
                let f = c.map(\.fit).mean
                if f > top.0 { next = top.0; top = (f, l, s) } else { next = max(next, f) }
            }
        }
        // spostandosi di quattro portanti il codice torna quasi uguale: se non c'è distacco si aspetta
        guard top.0 > 1.04 * next else { return false }
        L = top.1; off = top.2
        return true
    }

    func push(_ x: [Float]) -> Reading? {
        buf += x; if !x.isEmpty { advance() }
        let had = text.count; over = Double(weak * 8 * T) > 8 * FS
        // la prima scelta si fa con poche lettere: si ricontrolla, e se era sbagliata si rilegge tutto da capo
        if weak == 0, !trimmed, rows.count > check {
            check = rows.count + (check < 300 ? 48 : 400); let old = (L, off)
            if lockOn(), old != (L, off) { mode = "MT63-\(width)" + (L == 64 ? "L" : "S"); text = ""; near = []; gone = 0; fits = 0; count = 0 }
        }
        while gone < rows.count - L {
            let c = read(gone, L, off); near.append((c.code, c.fit)); gone += 1
            if near.count > 2 * Self.look + 1 { near.removeFirst() }
            if near.count > Self.look { emit(near.count - 1 - Self.look) }
        }
        if over { for i in max(0, near.count - Self.look)..<near.count { emit(i) } }
        if gone > 4000 { let k = gone - 200; rows.removeFirst(k); gone -= k; trimmed = true }
        guard text.count != had || over, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let b = band
        var r = Reading(id: id, mode: mode, start: Double(first) / FS, freq: (b.0 + b.1) / 2, snr: nil, text: text, from: Streamed.sender(text), to: nil, grid: nil)
        r.checked = fits / Float(max(1, count)) > 16; r.done = over
        return r
    }
    /// Una lettera vale se spicca lei con le vicine: da sola potrebbe uscire dal rumore.
    private func emit(_ i: Int) {
        let around = near[max(0, i - Self.look)...min(near.count - 1, i + Self.look)].map(\.fit), c = near[i]
        guard around.count > Self.look, around.reduce(0, +) / Float(around.count) > 10.5 else { high = false; lead = -1; return }
        fits += c.fit; count += 1
        if c.fit < 10 { if !text.isEmpty { text += "·" }; high = false; lead = -1; return }
        // 127 annuncia una lettera oltre le 128: Latin-1, o UTF-8 in due pezzi
        if c.code == 127 { high = true; return }
        let k = c.code + (high ? 128 : 0); high = false
        if k == 0xC2 || k == 0xC3 { lead = k; return }
        if lead > 0, k >= 128, k < 192 { text += Streamed.clean((lead & 3) << 6 | k & 63) } else if k >= 10 { text += Streamed.clean(k) }
        lead = -1
    }
}
