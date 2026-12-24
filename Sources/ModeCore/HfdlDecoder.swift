import Foundation

/// Demodulatore HFDL (ARINC 635). Una trama è: tono, preambolo noto di 531 simboli, poi blocchi di 30 simboli
/// di dati e 15 noti. Ogni parte ha un CRC: ciò che esce è stato ricevuto così.
struct HfdlFrame { let start: Double, rate: Int, bytes: [UInt8] }       // secondi dall'inizio del tratto

enum HfdlDecoder {
    static let a: [Bool] = Array([0x5B, 0xBC, 0x74, 0x57, 0x03, 0xD9, 0x89, 0x39, 0xF2, 0x08, 0xD5, 0x36, 0x94, 0x2C, 0x32, 0xFE].flatMap { b in (0..<8).map { b >> (7 - $0) & 1 == 1 } }.prefix(127))
    static let m1: [Bool] = Array("0111011011110100010110010111110001000000110011011000111001110101110000100110000010101011010010010100111100100011010100001111111").map { $0 == "1" }
    static let shifts = [72, 82, 113, 123, 61, 103, 93, 9]
    static let t: [Float] = [1, 1, 1, -1, 1, 1, -1, -1, 1, -1, 1, -1, -1, -1, -1]
    /// Bit per simbolo, blocchi, ripetizione del codice, passo dell'intercalatore, velocità.
    static let kinds: [(bits: Int, blocks: Int, twice: Bool, step: Int, rate: Int)] = [
        (1, 72, true, 17, 300), (1, 72, false, 17, 600), (2, 72, false, 17, 1200), (3, 72, false, 17, 1800),
        (1, 168, true, 23, 300), (1, 168, false, 23, 600), (2, 168, false, 23, 1200), (3, 168, false, 23, 1800)]
    /// Inversioni di fase dei dati: registro a 15 bit che riparte ogni 120 simboli.
    static let flip: [Float] = { var v = 0x4d4b; return (0..<120).map { _ in let b = (v & 0x4001).nonzeroBitCount & 1; v = (v << 1 | b) & 0x7fff; return b == 1 ? -1 : 1 } }()

    /// Tutte le trame intere nel tratto `x` (8 kHz).
    static func decode(_ x: [Float]) -> [HfdlFrame] {
        // passa-basso a 1300 Hz, poi 3600 campioni/s: due per simbolo
        let L = 41; var w = (0..<L).map { i -> Float in let u = Double(i - L / 2), s = u == 0 ? 1 : sin(2 * .pi * 1300 / FS * u) / (2 * .pi * 1300 / FS * u); return Float(s * (0.54 + 0.46 * cos(2 * .pi * u / Double(L - 1)))) }
        let g = w.reduce(0, +); w = w.map { $0 / g }
        let b = baseband(x, 1440, w, step: 1), q = FS / 3600
        guard b.count > 20000 else { return [] }
        var r = (0..<Int(Double(b.count - 4) / q)).map { k -> C in
            let u = Double(k) * q + 1, i = Int(u), f = Float(u - Double(i))
            let c0 = -f * (f - 1) * (f - 2) / 6, c1 = (f + 1) * (f - 1) * (f - 2) / 2, c2 = -(f + 1) * f * (f - 2) / 2, c3 = (f + 1) * f * (f - 1) / 6
            return C(re: b[i - 1].re * c0 + b[i].re * c1 + b[i + 1].re * c2 + b[i + 2].re * c3, im: b[i - 1].im * c0 + b[i].im * c1 + b[i + 1].im * c2 + b[i + 2].im * c3)
        }
        // scariche brevi: si tagliano al livello del segnale
        let e = r.map { $0.mag }
        for i in stride(from: 0, to: r.count, by: 1800) { let q = i..<min(r.count, i + 1800), m = Array(e[q]).median * 2; for j in q where e[j] > m { r[j] = C(re: r[j].re * m / e[j], im: r[j].im * m / e[j]) } }
        var out: [HfdlFrame] = [], from = 0
        for s in sync(r) where s.at >= from {
            guard let (kind, bytes) = frame(r, s.at, s.hz) else { continue }
            let start = (Double(s.at) / 2 - 448) / 1800
            if ProcessInfo.processInfo.environment["DBG"] != nil { print(String(format: "HFDL trama %.2f s, %+.0f Hz, q %.2f, tipo %d", start, s.hz, s.q, kind), bytes.prefix(12).map { String(format: "%02x", $0) }.joined()) }
            if HfdlLog.valid(bytes) { out.append(HfdlFrame(start: start, rate: kinds[kind].rate, bytes: bytes)); from = s.at + 2 * (531 + kinds[kind].blocks * 45) - 200 }
        }
        return out
    }

    /// Cerca le due sequenze A del preambolo, con la radio fuori sintonia fino a 90 Hz.
    static func sync(_ r: [C]) -> [(at: Int, hz: Double, q: Double)] {
        let p = (a + a).map { $0 ? Float(-1) : 1 }, B = 30
        let hz = stride(from: -91.0, through: 91, by: 3.5).map { $0 }
        let rot = hz.map { f in (0..<B).map { j in C(re: Float(cos(-2 * .pi * f * Double(j * 8) / 1800)), im: Float(sin(-2 * .pi * f * Double(j * 8) / 1800))) } }
        guard r.count > 2 * (531 + 72 * 45) else { return [] }
        var pw: [Float] = [0]; for (i, v) in r.enumerated() { pw.append(pw[i] + v.mag2) }
        var hits: [(at: Int, hz: Double, q: Double)] = [], part = [C](repeating: C(), count: B)
        for k in 0..<r.count - 2 * (531 + 72 * 45) {
            let e = (pw[k + 480] - pw[k]) / 2; guard e > 0 else { continue }
            var rough: Float = 0
            for j in 0..<B { var s = C(); for i in 0..<8 { let v = r[k + 2 * (j * 8 + i)], c = p[j * 8 + i]; s.re += v.re * c; s.im += v.im * c }; part[j] = s; rough += s.mag2 }
            guard rough > 2 * e else { continue }      // rumore: circa 1; allineato: fino a 8
            var best: (Float, Int) = (0, 0)
            for (n, o) in rot.enumerated() { var s = C(); for j in 0..<B { s = s + part[j] * o[j] }; let m = s.mag2; if m > best.0 { best = (m, n) } }
            let v = Double(best.0 / (e * 240))
            if v > 0.12 { if let l = hits.last, k - l.at < 40 { if v > l.q { hits[hits.count - 1] = (k, hz[best.1], v) } } else { hits.append((k, hz[best.1], v)) } }
        }
        return hits
    }

    /// Equalizza e decodifica una trama che inizia (sequenza A) a `at` mezzi simboli.
    static func frame(_ r: [C], _ at: Int, _ hz: Double) -> (Int, [UInt8])? {
        func sym(_ n: Int) -> C { let a = -2 * Double.pi * hz * Double(n) / 1800, i = at + 2 * n; return i >= 0 && i < r.count ? r[i] * C(re: Float(cos(a)), im: Float(sin(a))) : C() }
        // tipo di trama: quale rotazione della sequenza M1
        var top: (Float, Int) = (0, 0)
        for (k, s) in shifts.enumerated() {
            var m: Float = 0
            for part in 0..<4 { var z = C(); for j in part * 31..<(part + 1) * 31 { let v = sym(254 + j); let c: Float = m1[(s + j) % 127] ? -1 : 1; z.re += v.re * c; z.im += v.im * c }; m += z.mag }
            if m > top.0 { top = (m, k) }
        }
        let kind = kinds[top.1], total = 531 + kind.blocks * 45
        guard at + 2 * total < r.count + 20 else { return nil }
        let shift = shifts[top.1]
        let known: [Float] = (a + a).map { $0 ? -1 : 1 } + (0..<142).map { m1[(shift + $0) % 127] ? -1 : 1 } + (0..<9).flatMap { _ in t }

        // equalizzatore a decisione retroazionata, aggiornato a ogni simbolo (RLS); segue eco e fading
        let F = 21, D = 3, N = F + D, lam: Float = 0.9985
        let base = r.map { $0.mag2 }[max(0, at)..<min(r.count, at + 1000)].reduce(0, +) / 1000, scale = 1 / max(base, 1e-20).squareRoot()
        let W = 2 * Double.pi * hz / 3600
        var h = [C](repeating: C(), count: N), P = [C](repeating: C(), count: N * N), past = [C](repeating: C(), count: D)
        for i in 0..<N { P[i * N + i].re = 10 }
        var u = h, k = h, data: [(C, Float)] = [], phase: Float = 0, dphase: Float = 0, noise: Float = 0.3
        let M = 1 << kind.bits
        var seed: UInt32 = 1
        func dither() -> Float { seed = seed &* 1664525 &+ 1013904223; return (Float(seed >> 8) / Float(1 << 24) - 0.5) * 0.4 }
        func step(_ n: Int, _ want: C?) {
            for i in 0..<F {
                let j = at + 2 * n + i - F / 2, ang = -W * Double(j - at) - Double(phase)
                u[i] = j >= 0 && j < r.count ? r[j] * C(re: Float(cos(ang)) * scale, im: Float(sin(ang)) * scale) : C()
                u[i] = u[i] + C(re: dither(), im: dither())     // un filo di rumore: dove la banda è vuota il calcolo diverge
            }
            for i in 0..<D { u[F + i] = past[i] }
            var z = C(); for i in 0..<N { z = z + h[i].conj * u[i] }
            let d: C
            if let want { d = want } else {
                let q = (atan2(z.im, z.re) / (2 * .pi) * Float(M)).rounded() / Float(M) * 2 * .pi
                d = C(re: cos(q), im: sin(q)); data.append((z, noise))
            }
            let e = C(re: d.re - z.re, im: d.im - z.im)
            noise = 0.97 * noise + 0.03 * min(2, e.mag2)
            // fase residua
            let pe = (z * d.conj); let err = atan2(pe.im, pe.re)
            if n > 60 { let g: Float = want == nil ? 0.5 : 1; dphase += 0.001 * err * g; phase += 0.03 * err * g + dphase }
            // guadagno RLS
            var den = lam
            for i in 0..<N { var s = C(); for j in 0..<N { s = s + P[i * N + j] * u[j] }; k[i] = s }
            for i in 0..<N { den += (u[i].conj * k[i]).re }
            let ke = e.conj, inv = 1 / den
            for i in 0..<N { h[i] = h[i] + C(re: k[i].re * inv, im: k[i].im * inv) * ke }
            let il = 1 / lam
// solo metà matrice, l'altra è speculare: senza questo gli arrotondamenti si accumulano e il calcolo esplode
            for i in 0..<N {
                let ki = C(re: k[i].re * inv, im: k[i].im * inv)
                for j in i..<N { let v = ki * k[j].conj, c = C(re: (P[i * N + j].re - v.re) * il, im: i == j ? 0 : (P[i * N + j].im - v.im) * il); P[i * N + j] = c; P[j * N + i] = c.conj }
            }
            past.insert(d, at: 0); past.removeLast()
        }
        for n in 0..<531 { step(n, C(re: known[n], im: 0)) }
        var n = 531
        for _ in 0..<kind.blocks {
            for _ in 0..<30 { step(n, nil); n += 1 }
            for j in 0..<15 { step(n, C(re: t[j], im: 0)); n += 1 }
        }
        if ProcessInfo.processInfo.environment["DBG"] != nil { print(String(format: "HFDL prova a %.2f s, tipo %d, errore finale %.2f", Double(at) / 3600, top.1, noise)) }

        // bit morbidi (positivo = 1), nell'intercalatore 40 × colonne
        let cols = kind.blocks * 30 * kind.bits / 40
        var tab = [Float](repeating: 0, count: 40 * cols), row = 0, col = 0
        for (i, v) in data.enumerated() {
            let f = flip[i % 120], z = C(re: v.0.re * f, im: v.0.im * f), s = 1 / max(v.1, 0.02)
            var one = [Float](repeating: .infinity, count: kind.bits), zero = one
            for m in 0..<M {
                let an = 2 * Float.pi * Float(m) / Float(M), dr = z.re - cos(an), di = z.im - sin(an), d = dr * dr + di * di, code = m ^ (m >> 1)
                for b in 0..<kind.bits { if code >> (kind.bits - 1 - b) & 1 == 1 { one[b] = min(one[b], d) } else { zero[b] = min(zero[b], d) } }
            }
            for b in 0..<kind.bits {
                tab[row * cols + col] = max(-20, min(20, (zero[b] - one[b]) * s))
                row += 1; if row == 40 { row = 0; col += 1 }
                col -= kind.step; if col < 0 { col += cols }
            }
        }
        row = 0; col = 0
        var soft = (0..<tab.count).map { _ -> Float in let v = tab[row * cols + col]; row = (row + 9) % 40; if row == 0 { col += 1 }; return v }
        if kind.twice { soft = stride(from: 0, to: soft.count, by: 2).map { soft[$0] + soft[$0 + 1] } }
        return (top.1, viterbi(soft))
    }

    /// Codice convoluzionale 1/2, lunghezza 7. I byte escono con il primo bit in basso.
    static func viterbi(_ s: [Float]) -> [UInt8] {
        let n = s.count / 2
        let out = (0..<128).map { r -> (Float, Float) in ((r & 0x6d).nonzeroBitCount & 1 == 1 ? 1 : -1, (r & 0x4f).nonzeroBitCount & 1 == 1 ? 1 : -1) }
        var m = [Float](repeating: -1e6, count: 64), from = [UInt8](repeating: 0, count: n * 64); m[0] = 0
        for i in 0..<n {
            var w = [Float](repeating: 0, count: 64)
            for st in 0..<64 {
                // arrivano in `st` gli stati st>>1 e st>>1 + 32
                let p0 = st >> 1, p1 = p0 + 32, r0 = p0 << 1 | st & 1, r1 = p1 << 1 | st & 1
                let a = m[p0] + out[r0].0 * s[2 * i] + out[r0].1 * s[2 * i + 1], b = m[p1] + out[r1].0 * s[2 * i] + out[r1].1 * s[2 * i + 1]
                if a >= b { w[st] = a; from[i * 64 + st] = 0 } else { w[st] = b; from[i * 64 + st] = 1 }
            }
            let t = w.max()!; m = w.map { $0 - t }
        }
        var st = m.indices.max { m[$0] < m[$1] }!, by = [UInt8](repeating: 0, count: n / 8)
        for i in stride(from: n - 1, through: 0, by: -1) { if st & 1 == 1, i / 8 < by.count { by[i / 8] |= 1 << (i % 8) }; st = st >> 1 + (from[i * 64 + st] == 1 ? 32 : 0) }
        return by
    }
}

