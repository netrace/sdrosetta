import Foundation
import Accelerate

/// Codice di Q65: 13 simboli di contenuto (78 bit) e 2 di CRC, più 50 di controllo in catena, tutti in GF(64). I due del CRC non si trasmettono.
/// Ogni controllo lega tre simboli: p[j] = p[j-1] + w[j]·x[i[j]]. La tabella è quella del protocollo, pubblicata con WSJT-X.
enum Q65Code {
    static let from = [13, 1, 3, 4, 8, 12, 9, 14, 10, 5, 0, 7, 1, 11, 8, 9, 12, 6, 3, 10, 7, 5, 2, 13, 12, 4, 8, 0, 1, 11, 2, 9, 14, 5, 6, 13, 7, 12, 11, 2, 9, 0, 10, 4, 7, 14, 8, 11, 3, 6]
    static let weight = [1, 20, 1, 1, 10, 44, 1, 14, 31, 33, 56, 1, 21, 36, 33, 16, 8, 53, 34, 1, 53, 1, 60, 48, 1, 55, 42, 57, 1, 1, 1, 33, 1, 32, 1, 49, 22, 37, 49, 61, 48, 1, 56, 54, 34, 15, 1, 20, 35, 52]
    static let sync = [1, 9, 12, 13, 15, 22, 23, 26, 27, 33, 35, 38, 46, 50, 55, 60, 62, 66, 69, 74, 76, 85].map { $0 - 1 }
    static let data = (0..<85).filter { !sync.contains($0) }
    /// w·s per ogni controllo e simbolo.
    private static let times: [[Int]] = weight.map { w in (0..<64).map { s in
        var a = w, b = s, r = 0; while b > 0 { if b & 1 == 1 { r ^= a }; a <<= 1; if a > 63 { a ^= 0x43 }; b >>= 1 }; return r
    } }
    /// CRC di 12 bit: i sei bit di ogni simbolo entrano dal più basso.
    static func crc(_ x: ArraySlice<Int>) -> [Int] {
        var r = 0
        for v in Array(x) + [0, 0] { for b in 0..<6 { r = r << 1 | (v >> b & 1); if r >> 12 == 1 { r ^= 0x180F } } }
        return [6, 0].map { s in (0..<6).reduce(0) { $0 | (r >> (s + 5 - $1) & 1) << $1 } }
    }
    /// 63 simboli trasmessi dai 13 di contenuto.
    static func encode(_ m: [Int]) -> [Int] {
        let x = m + crc(m[...]); var p = 0
        return m + (0..<50).map { j in p ^= times[j][x[from[j]]]; return p }
    }
    static func tones(_ c: [Int]) -> [Int] { var t = [Int](repeating: 0, count: 85); for (i, k) in data.enumerated() { t[k] = c[i] + 1 }; return t }
    static func symbols(_ b: [UInt8]) -> [Int] { (0..<13).map { i in (b + [0])[6 * i..<6 * i + 6].reduce(0) { $0 << 1 | Int($1) } } }

    /// Trasformata di Walsh-Hadamard: la somma in GF(64) è un «o esclusivo» e lì diventa un prodotto.
    @inline(__always) private static func walsh(_ v: UnsafeMutablePointer<Float>) {
        var h = 1
        while h < 64 { var i = 0; while i < 64 { for j in i..<i + h { let a = v[j], b = v[j + h]; v[j] = a + b; v[j + h] = a - b }; i += 2 * h }; h *= 2 }
    }
    @inline(__always) private static func norm(_ v: UnsafeMutablePointer<Float>) {
        var s: Float = 0; for i in 0..<64 { s += v[i] }; let k = 1 / max(s, 1e-30); for i in 0..<64 { v[i] = max(v[i] * k, 1e-9) }
    }
    /// `p`: 63 × 64 probabilità di ogni simbolo. Restituisce i 63 simboli se tutti i controlli e il CRC tornano.
    static func decode(_ p: [Float], rounds: Int = 60) -> [Int]? {
        // variabili: 0-14 contenuto e CRC, 15-64 controlli
        var prior = [Float](repeating: 1 / 64, count: 65 * 64)
        for i in 0..<13 * 64 { prior[i] = p[i] }; for i in 0..<50 * 64 { prior[15 * 64 + i] = p[13 * 64 + i] }
        // archi: per il controllo j la variabile x, p[j], p[j-1] (assente al primo)
        let ends = (0..<50).flatMap { j in [from[j], 15 + j, j > 0 ? 14 + j : -1] }
        var on = [[Int]](repeating: [], count: 65); for (e, v) in ends.enumerated() where v >= 0 { on[v].append(e) }
        var up = [Float](repeating: 1 / 64, count: 150 * 64), dn = up, hard = [Int](repeating: 0, count: 65)       // up: dal controllo alla variabile
        let still: [Float] = [1] + [Float](repeating: 0, count: 63)
        return up.withUnsafeMutableBufferPointer { up in dn.withUnsafeMutableBufferPointer { dn in prior.withUnsafeBufferPointer { prior in
            let up = up.baseAddress!, dn = dn.baseAddress!, tmp = UnsafeMutablePointer<Float>.allocate(capacity: 64); defer { tmp.deallocate() }
            for _ in 0..<rounds {
                for v in 0..<65 {
                    let q = prior.baseAddress! + 64 * v
                    for e in on[v] {
                        let o = dn + 64 * e; o.update(from: q, count: 64)
                        for g in on[v] where g != e { let u = up + 64 * g; for i in 0..<64 { o[i] *= u[i] }; norm(o) }
                    }
                    tmp.update(from: dn + 64 * on[v][0], count: 64); let u = up + 64 * on[v][0]; var best: Float = -1
                    for i in 0..<64 { let t = tmp[i] * u[i]; if t > best { best = t; hard[v] = i } }
                }
                if (0..<50).allSatisfy({ hard[15 + $0] ^ ($0 > 0 ? hard[14 + $0] : 0) ^ times[$0][hard[from[$0]]] == 0 }) {
                    guard hard[0..<13].contains(where: { $0 != 0 }), hard[12] & 1 == 0, crc(hard[0..<13]) == Array(hard[13..<15]) else { return nil }
                    return Array(hard[0..<13] + hard[15...])
                }
                for j in 0..<50 {
                    let a = dn + 192 * j, b = a + 64, c = b + 64, w = times[j]
                    for s in 0..<64 { tmp[w[s]] = a[s] }; a.update(from: tmp, count: 64)
                    if j == 0 { still.withUnsafeBufferPointer { c.update(from: $0.baseAddress!, count: 64) } }
                    walsh(a); walsh(b); walsh(c)
                    let x = up + 192 * j, y = x + 64, z = y + 64
                    for i in 0..<64 { tmp[i] = b[i] * c[i]; y[i] = a[i] * c[i]; z[i] = a[i] * b[i] }
                    walsh(tmp); walsh(y); walsh(z)
                    for s in 0..<64 { x[s] = tmp[w[s]] }
                    norm(x); norm(y); norm(z)
                }
            }
            return nil
        } } }
    }
}

/// Q65 da 15 a 120 secondi, larghezze da A a E: 85 simboli, 22 sul tono più basso a posti noti, 63 su 64 toni.
final class Q65Decoder {
    struct Turn { let secs: Int, sym: Double }
    static let turns = [Turn(secs: 15, sym: 1200), Turn(secs: 30, sym: 2400), Turn(secs: 60, sym: 4800), Turn(secs: 120, sym: 16000 / 1.5)]
    static func width(_ mode: String, _ detail: String) -> Double? {
        guard let t = turns.first(where: { mode == "Q65-\($0.secs)" }) else { return nil }
        return 65 * FS / t.sym * Double(1 << max(0, min(4, Int(detail.last?.asciiValue ?? 65) - 65)))
    }

    private let turn: Turn, space: Double, text = FtText(), spec: Spec, cols: Int, keep: Int
    private static let div = 2, span = 84 * div + 1, side = 16
    private var acc: [Float], row = 0, buf: [Float] = [], base = 0, seen: [(f: Double, at: Double)] = [], told: [(String, Double)] = [], nextID: Int
    init(_ t: Turn) {
        turn = t; space = FS / t.sym; spec = Spec.fitting(Int(t.sym), pad: 2); cols = Int(2900 / (space / 2)); keep = Int(87 * t.sym + 3 * FS)
        buf.reserveCapacity(keep + 40000); acc = [Float](repeating: 0, count: Self.span * cols); nextID = 9_000_001 + 100_000 * (Self.turns.firstIndex { $0.secs == t.secs } ?? 0)
    }

    func push(_ x: [Float]) -> [Reading] {
        buf += x
        if buf.count > keep { base += buf.count - keep; buf.removeFirst(buf.count - keep) }
        var rms: Float = 0, out: [Reading] = [], tries = 0; vDSP_rmsqv(x, 1, &rms, vDSP_Length(x.count))
        let places = search(); guard rms > 1e-6 else { return [] }
        for p in places {
            if seen.contains(where: { abs($0.f - p.f) < 4 * space && abs($0.at - p.at) < 6 * turn.sym }) { continue }
            tries += 1; if tries > 6 { break }
            guard let r = attempt(p.at, p.f, p.score) else { continue }
            seen.append((p.f, p.at))
            if !told.contains(where: { $0.0 == r.text && abs($0.1 - r.start) < 0.5 * Double(turn.secs) }) { told.append((r.text, r.start)); out.append(r) }
        }
        let now = Double(base + buf.count); seen.removeAll { now - $0.at > 200 * FS }; told.removeAll { now / FS - $0.1 > 300 }
        return out
    }

    /// Posti dove una riga si accende solo nei 22 istanti del sincronismo.
    private func search() -> [(at: Double, f: Double, score: Float)] {
        var out: [(at: Double, f: Double, score: Float)] = []; let len = Int(turn.sym), n = vDSP_Length(cols), side = Self.side, full = cols + 2 * side, half = space / 2
        let idx = (0..<full).map { max(0, Int(((200 + Double($0 - side) * half) / spec.hz).rounded())) }, isSync = Set(Q65Code.sync)
        while true {
            let at = Int(Double(row) * turn.sym / Double(Self.div)) - base
            guard at + len <= buf.count else { break }
            guard at >= 0 else { row += 1; continue }
            // ogni riga in rapporto a ciò che le sta attorno, senza che uno scoppio possa contare troppo
            let p = buf.withUnsafeBufferPointer { spec.power($0.baseAddress! + at, len) }, v = idx.map { p[$0] }
            var m = [Float](repeating: 0, count: cols), q = m, top: Float = 6, zero: Float = 0, tiny: Float = 1e-20
            vDSP_vswsum(v, 1, &m, 1, n, vDSP_Length(2 * side + 1)); vDSP_vsadd(m, 1, &tiny, &m, 1, n)
            v.withUnsafeBufferPointer { vDSP_vdiv(m, 1, $0.baseAddress! + side, 1, &q, 1, n) }
            var k = Float(2 * side + 1) / 22; vDSP_vsmul(q, 1, &k, &q, 1, n); top /= 22; vDSP_vclip(q, 1, &zero, &top, &q, 1, n)
            var minus: Float = -22 / 63; let first = row - Self.span + 1
            acc.withUnsafeMutableBufferPointer { a in
                for k in 0..<85 { let s = row - k * Self.div; if s < 0 { break }; let o = a.baseAddress! + (s % Self.span) * cols; if isSync.contains(k) { vDSP_vadd(o, 1, q, 1, o, 1, n) } else { vDSP_vsma(q, 1, &minus, o, 1, o, 1, n) } }
                guard first >= 0 else { return }
                let o = a.baseAddress! + (first % Self.span) * cols
                for c in 0..<cols where o[c] > 1.1 { out.append((Double(first) * turn.sym / Double(Self.div), 200 + Double(c) * half, o[c])) }
                vDSP_vclr(o, 1, n)
            }
            row += 1
        }
        var best: [(at: Double, f: Double, score: Float)] = []
        for p in out.sorted(by: { $0.score > $1.score }) where !best.contains(where: { abs($0.f - p.f) < 1.2 * space && abs($0.at - p.at) < 0.8 * turn.sym }) { best.append(p); if best.count >= 20 { break } }
        return best
    }

    private func attempt(_ at: Double, _ f0: Double, _ grid: Float) -> Reading? {
        let sym = turn.sym, step = Int(sym / 32), rate = FS / Double(step), T = sym / Double(step), len = Int(T), w = 3 * step
        let a = Int(at - sym) - base, n = Int(87 * sym) + step
        var x = [Float](repeating: 0, count: n)
        for i in max(0, -a)..<max(max(0, -a), min(n, buf.count - a)) { x[i] = buf[a + i] }
        // finestra centrata: il campione j della banda base sta a j·step + w/2
        let z = baseband(x, f0, hann(w).map { $0 * 2 / Float(w) }, step: step), off = Double(w / 2) / Double(step)
        func energy(_ k: Int, _ d: Int, _ df: Double, _ dr: Double) -> Float {
            let i = Int((T * Double(k + 1) - off).rounded()) + d; guard i >= 0, i + len <= z.count else { return 0 }
            let q = -2 * Double.pi * (df + dr * (Double(k) / 84 - 0.5)) / rate, s = C(re: Float(cos(q)), im: Float(sin(q))); var r = C(re: 1, im: 0), c = C()
            for j in i..<i + len { c = c + z[j] * r; r = r * s }; return c.mag2
        }
        var best: (e: Float, d: Int, f: Double, r: Double) = (-1, 0, 0, 0)
        func go(_ ds: [Int], _ fs: [Double], _ rs: [Double]) { for r in rs { for d in ds { for f in fs { let e = Q65Code.sync.reduce(Float(0)) { $0 + energy($1, d, f, r) }; if e > best.e { best = (e, d, f, r) } } } } }
        go([-9, -6, -3, 0, 3, 6, 9], [-0.4, -0.2, 0, 0.2, 0.4].map { $0 * space }, [0])
        go([-1, 0, 1].map { best.d + $0 }, [-0.1, 0, 0.1].map { best.f + $0 * space }, [-0.6, -0.3, 0, 0.3, 0.6].map { $0 * space })
        // quando passano i dati il tono più basso tace: lì si misura il rumore
        let rest = Q65Code.data.map { energy($0, best.d, best.f, best.r) }, noise = max(rest.reduce(0, +) / 63, 1e-20), force = best.e / 22 / noise - 1
        if Tune.on { Tune.note(String(format: "prova Q65-%d %.1f Hz griglia %.2f forza %.2f", turn.secs, f0 + best.f, grid, force)) }
        guard force > 1.2 else { return nil }
        let start = sym + Double(best.d * step), marks = Q65Code.sync.map { energy($0, best.d, best.f, best.r) }
        guard marks.filter({ $0 > 1.2 * noise }).count >= 12 else { return nil }
        for sub in 0..<5 {
            guard f0 + 65 * space * Double(1 << sub) < 3600, let e = spectra(x, start, f0 + best.f, best.r, 1 << sub) else { break }
            // rumore di fondo dai toni vuoti, che sono quasi tutti
            let sorted = e.sorted(), n0 = sorted[sorted.count / 2] / 0.693; guard n0 > 0 else { continue }
            for es in [min(12, max(2, force)), 3] {
                // probabilità di ogni tono: segnale stabile di forza nota (Bessel) nel rumore
                var p = [Float](repeating: 0, count: 63 * 64)
                for i in 0..<63 {
                    var l = [Float](repeating: 0, count: 64), top: Float = -1e9
                    for t in 0..<64 { let u = 2 * (es * min(e[64 * i + t] / n0, 60)).squareRoot(), b = u < 3 ? log(1 + u * u / 4 + u * u * u * u / 64 + pow(u, 6) / 2304 + pow(u, 8) / 147456) : u - 0.5 * log(6.2832 * u) + 0.125 / u; l[t] = b; top = max(top, b) }
                    var s: Float = 0; for t in 0..<64 { l[t] = max(exp(l[t] - top), 1e-9); s += l[t] }
                    for t in 0..<64 { p[64 * i + t] = l[t] / s }
                }
                guard let c = Q65Code.decode(p) else { continue }
                var sg: Float = 0, all: Float = 0; for i in 0..<63 { sg += e[64 * i + c[i]]; for t in 0..<64 { all += e[64 * i + t] } }
                let level = sg / 63 / max((all - sg) / (63 * 63), 1e-20) - 1, bits = c[0..<13].flatMap { v in (0..<6).map { UInt8(v >> (5 - $0) & 1) } }, l = text.read(Array(bits[0..<77]), sure: true)
                if Tune.on { Tune.note(String(format: "Q65-%d%@ forza %.2f dati %.2f %@", turn.secs, String(UnicodeScalar(UInt8(65 + sub))), force, level, l?.text ?? "?")) }
                // i dati e il sincronismo devono avere la stessa forza
                guard let l, level > 0.8, level > 0.35 * force, level < 2.8 * force + 1 else { continue }
                defer { nextID += 1 }
                var r = Reading(id: nextID, mode: "Q65-\(turn.secs)", start: (at + Double(best.d * step)) / FS, freq: f0 + best.f, snr: Int((10 * log10(Double(level) * space / 2500)).rounded()), text: l.text, from: l.from, to: l.to, grid: l.grid)
                r.detail = "Q65-\(turn.secs)" + String(UnicodeScalar(UInt8(65 + sub))); return r
            }
        }
        return nil
    }

    /// Energia dei 64 toni di ognuno dei 63 simboli di dati, con passo `m` volte la velocità.
    private func spectra(_ x: [Float], _ start: Double, _ f: Double, _ drift: Double, _ m: Int) -> [Float]? {
        // i toni sono multipli esatti di m·passo: basta un periodo, sommando gli altri sopra; poi si dirada quel che si può
        let sym = turn.sym, period = Int(sym) / m, g = max(1, (1...max(1, period / 400)).last { period % $0 == 0 } ?? 1), N = period / g
        var re = [Float](repeating: 0, count: 63 * N), im = re
        for (i, k) in Q65Code.data.enumerated() {
            let a = Int((start + Double(k) * sym).rounded()); guard a >= 0, a + m * period <= x.count else { return nil }
            let w = -2 * Double.pi * (f + drift * (Double(k) / 84 - 0.5)) / FS, dc = cos(w), ds = sin(w); var c = 1.0, s = 0.0
            for j in 0..<m * period { let o = i * N + (j % period) / g, v = x[a + j]; re[o] += v * Float(c); im[o] += v * Float(s); let t = c * dc - s * ds; s = c * ds + s * dc; c = t }
        }
        var cr = [Float](repeating: 0, count: N * 64), ci = cr
        for j in 0..<N { for t in 0..<64 { let q = -2 * Double.pi * Double((t + 1) * j % N) / Double(N); cr[64 * j + t] = Float(cos(q)); ci[64 * j + t] = Float(sin(q)) } }
        var or = [Float](repeating: 0, count: 63 * 64), oi = or, t1 = or
        func mul(_ a: [Float], _ b: [Float], _ o: inout [Float]) { vDSP_mmul(a, 1, b, 1, &o, 1, 63, 64, vDSP_Length(N)) }
        mul(re, cr, &or); mul(im, ci, &t1); vDSP_vsub(t1, 1, or, 1, &or, 1, vDSP_Length(63 * 64))
        mul(re, ci, &oi); mul(im, cr, &t1); vDSP_vadd(t1, 1, oi, 1, &oi, 1, vDSP_Length(63 * 64))
        return (0..<63 * 64).map { or[$0] * or[$0] + oi[$0] * oi[$0] }
    }
}
