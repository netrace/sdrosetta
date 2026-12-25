import Foundation
import Accelerate
import CWCore

/// Correlazione normalizzata di una serie (a media nulla) con sé stessa a ritardo `lag`, anche frazionario.
func autocorr(_ v: [Float], _ lag: Double) -> Double {
    let i = Int(lag), f = Float(lag - Double(i)), n = v.count - i - 1
    guard n > 10 else { return 0 }
    var s: Float = 0, e0: Float = 0, e1: Float = 0
    for k in 0..<n { let b = v[k + i] * (1 - f) + v[k + i + 1] * f; s += v[k] * b; e0 += v[k] * v[k]; e1 += b * b }
    return Double(s / max((e0 * e1).squareRoot(), 1e-20))
}

enum Picture {
    static let sstv: [(String, Double)] = [("Robot 36", 150), ("Martin M2", 226.7986), ("Scottie S2", 277.692), ("Robot 72", 300), ("PD50", 388.16), ("Scottie S1", 428.22), ("Martin M1", 446.446), ("PD120", 508.48), ("PD90", 703.04), ("PD180", 754.24), ("PD160", 804.416), ("PD290", 937.28), ("PD240", 1000), ("Scottie DX", 1050.3)]
    static let vis: [Int: String] = [8: "Robot 36", 12: "Robot 72", 40: "Martin M2", 44: "Martin M1", 56: "Scottie S2", 60: "Scottie S1", 76: "Scottie DX", 93: "PD50", 94: "PD290", 95: "PD120", 96: "PD180", 97: "PD240", 98: "PD160", 99: "PD90"]

    static func energies(_ x: [Float], _ f: Double, _ ms: Double, step: Int) -> [Float] {
        let L = Int(ms * 8); return baseband(x, f, [Float](repeating: 1 / Float(L), count: L), step: step).map { $0.mag2 }
    }

    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        var out: [Hit] = []
        // frequenza istantanea su 1900 ± 600 Hz, un valore ogni 2 ms
        var w = hann(12); var g = 1 / w.reduce(0, +); vDSP_vsmul(w, 1, &g, &w, 1, 12)
        let b = baseband(x, 1800, w, step: 4)
        guard b.count > 4000 else { return [] }
        var fm: [Float] = []
        for i in stride(from: 4, to: b.count, by: 4) {
            var a = C(); for k in 0..<4 { a = a + b[i - k] * b[i - k - 1].conj }
            fm.append(1800 + atan2(a.im, a.re) / (2 * .pi) * 2000)
        }
        // SSTV: impulsi di sincronismo a 1200 Hz con periodo di riga noto
        let sync = fm.map { abs($0 - 1200) < 90 ? Float(1) : 0 }
        let duty = sync.mean
        let inPic = fm.map { $0 > 1420 && $0 < 2380 ? Float(1) : 0 }.mean
        // un'immagine passa per tutti i grigi; una telescrivente salta fra due soli toni
        var hist = [Float](repeating: 0, count: 30); for v in fm where v >= 1000 && v < 2500 { hist[Int((v - 1000) / 50)] += 1 / Float(fm.count) }
        let two = hist.indices.map { i in hist[i] + (i + 1 < 30 ? hist[i + 1] : 0) }
        let p1 = two.indices.max { two[$0] < two[$1] }!, p2 = two.indices.filter { abs($0 - p1) > 2 }.map { two[$0] }.max()!
        let fsk = two[p1] + p2
        let mag = b.map { $0.mag }       // un'immagine non tace mai: una spazzata al secondo ha il passo del PD240, ma fra l'una e l'altra c'è silenzio
        if duty > 0.005, duty < 0.14, inPic > 0.5, fsk < (duty > 0.09 ? 0.45 : 0.75), mag.median > 0.3 * mag.pct(0.95) {
            // presenza del tono a 1200 Hz in finestre di 5 ms: più robusta della frequenza istantanea nel rumore
            let one = Picture.energies(x, 1200, 5, step: 16), wide = baseband(x, 1800, hann(12), step: 16).map { $0.mag2 / 36 }
            let sync = (0..<min(one.count, wide.count - 3)).map { i -> Float in min(1, one[i] / max((wide[i] + wide[i + 1] + wide[i + 2] + wide[i + 3]) / 4, 1e-20)) }
            var sm = sync; for i in 1..<sync.count - 1 { sm[i] = (sync[i - 1] + 2 * sync[i] + sync[i + 1]) / 4 }
            let m = sm.mean, z = sm.map { $0 - m }
            var all: [(String, Double, Double)] = []
            for (n, p) in sstv {
                let L = p / 2
                var r = [autocorr(z, L)]
                if L * 2 < Double(z.count) * 0.6 { r.append(autocorr(z, 2 * L)) }
                if L * 3 < Double(z.count) * 0.6 { r.append(autocorr(z, 3 * L)) }
                // fuori periodo la correlazione deve sparire: un tono qualsiasi vicino a 1200 Hz non basta
                let off = [0.83, 0.91, 1.09, 1.17].map { autocorr(z, L * $0) }.reduce(0, +) / 4
                all.append((n, p, r.reduce(0, +) / Double(r.count) - max(0, off)))
            }
            var best = all.max { $0.2 < $1.2 }!
            // i multipli del periodo vero correlano altrettanto: vince il divisore più corto
            for a in all where a.1 < best.1 { let k = best.1 / a.1; if abs(k - k.rounded()) < 0.012, a.2 > 0.7 * best.2 { best = a; break } }
            // il sincronismo arriva una volta per riga: ciò che torna ogni pochi centesimi è un radar o una telescrivente
            let fast = (12...70).map { autocorr(z, Double($0)) }.max()!
            // larghezza dell'impulso, ripiegando le righe una sull'altra
            let L = best.1 / 2, per = Int(L); var fold = [Float](repeating: 0, count: per); let turns = Int(Double(z.count - 1) / L)
            for t in 0..<turns { for i in 0..<per { let j = Int(Double(t) * L) + i; if j < sm.count { fold[i] += sm[j] / Float(turns) } } }
            let low = fold.median, top = fold.max() ?? 0, thick = Double(fold.filter { $0 > (low + top) / 2 }.count) * 2
            // il più lungo dura 20 ms; un segnale orario a 1200 Hz ne dura 100 e ha il passo del PD240
            if best.2 > 0.27, fast < 0.8 * best.2, thick < 40 {
                var h = Hit(mode: "SSTV " + best.0, lo: 1200, hi: 2300, certainty: best.2 > 0.36 ? .verified : .probable, score: min(1, best.2 * 1.5), detail: "periodo di riga riscontrato")
                h.snr = psd.snr(1100, 2350); out.append(h)
            }
        }
        // Meteofax: righe consecutive simili, 1500 = nero, 2300 = bianco
        if out.isEmpty {
            let ext = fm.map { abs($0 - 1500) < 90 || abs($0 - 2300) < 90 ? Float(1) : 0 }.mean
            let white = fm.map { abs($0 - 2300) < 90 ? Float(1) : 0 }.mean
            if ext > 0.45, white > 0.04, duty < 0.05 {
                // si confrontano i grigi, non solo bianco e nero: le carte meteo sono quasi tutte bianche
                let v = fm.map { min(2300, max(1500, $0)) }, m = v.mean, z = v.map { $0 - m }
                for (lpm, p) in [(240, 250.0), (120, 500), (90, 666.667), (60, 1000)] {
                    let r1 = autocorr(z, p / 2), r2 = autocorr(z, p), r = (r1 + r2) / 2, o = (autocorr(z, p * 0.37) + autocorr(z, p * 0.61)) / 2
                    if r > 0.42, r1 > 0.40, r2 > 0.25, r - o > 0.25 {
                        var h = Hit(mode: "Meteofax", lo: 1500, hi: 2300, certainty: .verified, score: r, detail: "\(lpm) righe al minuto")
                        h.snr = psd.snr(1450, 2350); out.append(h); break
                    }
                }
            }
            if out.isEmpty, ext > 0.24, white > 0.04, duty < 0.05, let h = faint(fm, psd) { out.append(h) }
        }
        return out
    }

    /// Meteofax nel rumore: i singoli istanti non stanno più sul nero o sul bianco, ma le righe si ripetono e nient'altro lo fa.
    /// La somiglianza deve tornare a ogni riga e, dentro la riga, restare sempre più bassa: radar e telescriventi tornano molto prima.
    static func faint(_ fm: [Float], _ psd: Psd) -> Hit? {
        let v = fm.map { min(2300, max(1500, $0)) }, m = v.mean
        // media su 10 ms: il soffio cala e i disegni larghi restano, ma risalta anche ciò che si ripete dentro la riga. Si prova nei due modi
        let soft = (2..<v.count - 2).map { i -> Float in (v[i - 2] + v[i - 1] + v[i] + v[i + 1] + v[i + 2]) / 5 - m }
        for z in [soft, v.map { $0 - m }] { for (lpm, L) in [(240, 125.0), (120, 250), (90, 333.333)] {      // non a 60: ogni secondo batte anche un segnale orario
            let r = (1...4).map { autocorr(z, L * Double($0)) }
            guard r[0] > 0.24, r[1] > 0.18 else { continue }
            let inside = stride(from: 0.2, through: 0.8, by: 0.02).map { autocorr(z, L * $0) }.max()!
            if Tune.on { Tune.note(String(format: "FAX debole %d: %.2f %.2f %.2f %.2f dentro %.2f", lpm, r[0], r[1], r[2], r[3], inside)) }
            // o la somiglianza dura quattro righe, o fra due righe è molto netta
            guard r[0] > 0.9 * r[1], (r[2] > 0.12 && r[3] > 0.10 && r[0] - inside > 0.08 && r[1] > inside) || (r[0] > 0.3 && r[1] > 0.2 && r[0] - inside > 0.15 && r[1] - inside > 0.05) else { continue }
            var h = Hit(mode: "Meteofax", lo: 1500, hi: 2300, certainty: .probable, score: r[0], detail: "\(lpm) righe al minuto"); h.snr = psd.snr(1450, 2350); return h
        } }
        return nil
    }

    /// Intestazione SSTV: 1900 Hz per 300 ms, poi codice VIS da 30 ms a bit.
    static func header(_ x: [Float]) -> String? { vis(x)?.0 }
    /// Modo e campione in cui il codice finisce, cioè dove comincia l'immagine.
    static func vis(_ x: [Float]) -> (String, Int)? {
        let step = 40   // 5 ms
        let e = [1100.0, 1200, 1300, 1900].map { energies(x, $0, 20, step: step) }
        let n = e[0].count
        guard n > 200 else { return nil }
        let sym = (0..<n).map { i -> Int in
            let v = e.map { $0[i] }, m = v.indices.max { v[$0] < v[$1] }!
            return v[m] > 0.6 * v.reduce(0, +) ? m : -1
        }
        for i in 50..<max(50, n - 64) where sym[i] == 1 && sym[i - 2] != 1 {
            guard sym[(i - 50)..<(i - 2)].filter({ $0 == 3 }).count > 40 else { continue }
            var code = 0, par = 0, ok = true
            for b in 0..<8 {
                let s = sym[i + 1 + 6 * (b + 1)]
                if s != 0 && s != 2 { ok = false; break }
                let one = s == 0; if one { par ^= 1 }
                if b < 7, one { code |= 1 << b }
            }
            if ok, par == 0, let m = vis[code] { return (m, (i + 2) * step + 2400) }
        }
        return nil
    }
}

/// Voce: l'inviluppo pulsa al ritmo delle corde vocali, e l'intonazione scivola di continuo.
/// Si guarda l'inviluppo, non le armoniche: così vale anche se la sintonia SSB è spostata.
enum Voice {
    static func present(_ x: [Float]) -> Bool {
        let m = measure(x); return m.share > 0.08 && m.runs >= 4 && m.glide > max(0.05, 0.4 * m.spread) && m.glide < 0.5 && m.spread > 0.045      // molti toni fissi insieme (FT8) saltano fra altezze diverse, ma ognuna sta ferma
    }
    /// L'energia della voce sta dove capita (filtro, sintonia, timbro): vale la zona in cui l'intonazione si segue meglio.
    static func measure(_ x: [Float]) -> (share: Double, runs: Int, glide: Double, spread: Double) {
        [450.0, 1000, 1800].map { measure(x, $0) }.max { $0.share < $1.share }!
    }
    static func measure(_ x: [Float], _ f: Double) -> (share: Double, runs: Int, glide: Double, spread: Double) {
        var w = hann(20); var g = 1 / w.reduce(0, +); vDSP_vsmul(w, 1, &g, &w, 1, 20)
        let e = baseband(x, f, w, step: 2).map { $0.mag }                  // 4000/s
        let N = 240, hop = 80, lo = 11, hi = 50                               // 60 ms; tono fra 80 e 360 Hz
        var pitch: [Double] = []
        for k in stride(from: 0, to: e.count - N - hi, by: hop) {
            let a = e[k..<k + N + hi], m = a.reduce(0, +) / Float(a.count), z = a.map { $0 - m }
            var e0: Float = 1e-20; for i in 0..<N { e0 += z[i] * z[i] }
            var best: (Float, Int) = (0, 0), r = [Float](repeating: 0, count: hi + 1)
            for l in lo...hi { var s: Float = 0, q: Float = 1e-20; for i in 0..<N { s += z[i] * z[i + l]; q += z[i + l] * z[i + l] }; r[l] = s / (e0 * q).squareRoot(); if r[l] > best.0 { best = (r[l], l) } }
            // fra i multipli del periodo vero vince il più corto
            for d in [4, 3, 2] { let l = Int((Double(best.1) / Double(d)).rounded()); if l > lo, r[l] > 0.85 * best.0 { best = (r[l], l); break } }
            guard best.0 > 0.4, best.1 > lo, best.1 < hi else { pitch.append(0); continue }
            let l = best.1, d = r[l - 1] - 2 * r[l] + r[l + 1]
            pitch.append(4000 / (Double(l) + (d < 0 ? Double(0.5 * (r[l - 1] - r[l + 1]) / d) : 0)))
        }
        // tratti sonori: almeno 6 passi (0,12 s) in cui il tono cambia poco alla volta
        var runs: [[Double]] = [], cur: [Double] = []
        for p in pitch + [0] { if p > 0, cur.isEmpty || abs(p / cur.last! - 1) < 0.10 { cur.append(p) } else { if cur.count >= 6 { runs.append(cur) }; cur = p > 0 ? [p] : [] } }
        guard !runs.isEmpty else { return (0, 0, 0, 0) }
        let glide = runs.map { log($0.max()! / $0.min()!) }.sorted()[runs.count / 2]
        let mid = runs.map { log($0.reduce(0, +) / Double($0.count)) }, m = mid.reduce(0, +) / Double(mid.count)
        return (Double(runs.reduce(0) { $0 + $1.count }) / Double(max(1, pitch.count)), runs.count, glide, (mid.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(mid.count)).squareRoot())
    }
}

enum Hell {
    /// media mobile su ±h campioni
    static func smooth(_ v: [Float], _ h: Int) -> [Float] {
        var c = [Double](repeating: 0, count: v.count + 1); for i in v.indices { c[i + 1] = c[i] + Double(v[i]) }
        return v.indices.map { let a = max(0, $0 - h), b = min(v.count, $0 + h + 1); return Float((c[b] - c[a]) / Double(b - a)) }
    }
    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        var out: [Hit] = []
        var c: [(Double, Double)] = []
        for f in stride(from: 300.0, to: 3100, by: 15) {
            let r = psd.avg(f - 60, f + 60) / max(psd.avg(f - 420, f - 300), psd.avg(f + 300, f + 420), 1e-20)
            if r > 1.6 { c.append((f, r)) }
        }
        var used: [Double] = []
        for (f, _) in c.sorted(by: { $0.1 > $1.1 }) where used.count < 5 && !used.contains(where: { abs($0 - f) < 70 }) {
            used.append(f)
            let L = 32, e = baseband(x, f, [Float](repeating: 1 / Float(L), count: L), step: 16).map { $0.mag }   // 500 val/s
let lim = 4 * e.mean, cl = e.map { min($0, lim) }, m = cl.mean, z = cl.map { $0 - m }
            // colonne ogni 57,14 ms, caratteri ogni 400 ms
            let col = 500 / 17.5, ch = 200.0
            let a = autocorr(z, col), off = (autocorr(z, col * 0.79) + autocorr(z, col * 1.21)) / 2
            let p = autocorr(z, ch), poff = (autocorr(z, ch - col / 2) + autocorr(z, ch + col / 2)) / 2
            let q = a - off, p2 = autocorr(z, 2 * ch) - (autocorr(z, 2 * ch - col / 2) + autocorr(z, 2 * ch + col / 2)) / 2
            // i pixel da 4-8 ms allargano lo spettro molto più dei punti di un CW
            let side = max(psd.avg(f - 110, f - 40), psd.avg(f + 40, f + 110)) / max(psd.avg(f - 30, f + 30), 1e-20)
            if side > 0.03, q > 0.04, p - poff > 0.09, p - autocorr(z, ch + 8) > 0.07, p2 > 0.07, q + p - poff + p2 > 0.27 {
                var h = Hit(mode: "Feld Hell", lo: f - 122, hi: f + 122, certainty: .probable, score: min(1, 0.3 + q + p - poff + p2), detail: "17,5 colonne al secondo")
                h.snr = psd.snr(f - 150, f + 150)
                // nel fruscio la periodicità esce ogni tanto per caso: sotto -8 dB non sarebbe comunque leggibile
                let full = Double(e.mean * e.mean / e.map { $0 * $0 }.mean)     // fra un punto e l'altro il trasmettitore tace: ~0,4; il fruscio sta a ~0,78
                if h.snr > -8, full < 0.64 { out.append(h) }
            }
        }
        return out.max { $0.score < $1.score }.map { [$0] } ?? []
    }
}

enum Serial {
    /// Modem PSK a 2400 baud: il preambolo noto si ripete a intervalli fissi.
    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        guard psd.avg(700, 2900) > 0 else { return [] }
        // un modem riempie la banda; poche portanti che battono fra loro sono periodiche ma occupano pochissimo
        let bands = stride(from: 700.0, to: 2900, by: 50).map { psd.avg($0, $0 + 50) }.sorted(by: >)
        guard bands.prefix(6).reduce(0, +) < 0.7 * bands.reduce(0, +) else { return [] }
        var w = hann(6); var g = 1 / w.reduce(0, +); vDSP_vsmul(w, 1, &g, &w, 1, 6)
        let b = baseband(x, 1800, w, step: 2)       // 4000 campioni/s
        let u = b.map { $0.unit }
        func corr(_ ms: Double) -> Double {
            let l = ms * 4, i = Int(l), f = Float(l - Double(i)), n = u.count - i - 1
            guard n > 4000 else { return 0 }
            // a blocchi di 0,5 s: tollera derive e fading
            var tot = 0.0, k = 0, c = 0
            while k + 2000 <= n {
                var s = C()
                for j in k..<k + 2000 { let q = C(re: u[j + i].re * (1 - f) + u[j + i + 1].re * f, im: u[j + i].im * (1 - f) + u[j + i + 1].im * f); s = s + u[j] * q.conj }
                tot += Double(s.mag) / 2000; c += 1; k += 2000
            }
            return tot / Double(c)
        }
        for (n, p) in [("STANAG 4285", 256 / 2.4), ("MIL-188-110A", 160 / 2.4)] {
            let r = corr(p), o = [-7.3, -3.1, 2.7, 6.1].map { corr(p + $0) }.max()!
            if r > 0.17, r - o > 0.10 {
                var h = Hit(mode: n, lo: 600, hi: 3000, certainty: .verified, score: min(1, r * 2.5), detail: "modem PSK 2400 baud, trama riscontrata")
                // dove sta davvero: la radio può essere sintonizzata di lato e tagliarne un pezzo
                let e = stride(from: 250.0, to: 3300, by: 50).map { ($0, psd.avg($0, $0 + 50)) }, lim = 0.12 * e.map(\.1).sorted(by: >).prefix(12).reduce(0, +) / 12
                let on = e.filter { $0.1 > lim }.map(\.0)
                if let a = on.first, let z = on.last, z - a > 500 { h.lo = a; h.hi = z + 50 }
                h.snr = psd.snr(h.lo, h.hi); return [h]
            }
        }
        return []
    }
}

/// HFDL: dati degli aerei di linea in onde corte. Raffiche di 2-4 s, PSK a 1800 simboli/s su 1440 Hz;
/// ogni 30 simboli di dati ce ne sono 15 noti, sempre uguali: la trama si ripete ogni 25 ms.
enum Hfdl {
    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        var w = hann(6); var g = 1 / w.reduce(0, +); vDSP_vsmul(w, 1, &g, &w, 1, 6)
        let b = baseband(x, 1440, w, step: 2), u = b.map { $0.unit }           // 4000 campioni/s: 25 ms = 100
        let n = 4000
        guard u.count > n + 300 else { return [] }
        func corr(_ k: Int, _ l: Int) -> Double { var s = C(); for j in k..<k + n { s = s + u[j] * u[j + l].conj }; return Double(s.mag) / Double(n) }
        for k in stride(from: 0, to: u.count - n - 200, by: 1000) {
            let a = corr(k, 100); guard a > 0.17 else { continue }
            guard corr(k, 200) > 0.13 else { continue }
            // ronzii, portanti e telescriventi si ripetono anche ad altri intervalli
            guard a > 1.8 * [20, 33, 40, 50, 67, 75, 80, 88, 112, 120, 125, 133, 150].map({ corr(k, $0) }).max()! else { continue }
            // si ripete solo un terzo della trama, il resto sono dati; in un radar o in un ronzio a 40 Hz si ripete tutta
            var f = [C](repeating: C(), count: 10); for j in 0..<n { let q = (j % 100) / 10; f[q] = f[q] + u[k + j] * u[k + j + 100].conj }
            let fold = f.map { Double($0.mag) / Double(n / 10) }.sorted()
            // e la potenza è costante lungo la trama; un radar trasmette solo durante l'impulso
            var pw = [Float](repeating: 0, count: 10); for j in 0..<n { pw[(j % 100) / 10] += b[k + j].mag2 }
            let sp = pw.sorted(), flat = (sp[0] + sp[1] + sp[2]) / max(sp[7] + sp[8] + sp[9], 1e-20)
            guard flat > 0.5 else { continue }
            guard fold[0..<5].reduce(0, +) / 5 < 0.4 * fold[7...].reduce(0, +) / 3 else { continue }
            var h = Hit(mode: "HFDL", lo: 300, hi: 2600, certainty: .verified, score: min(1, a * 3), detail: "dati degli aerei di linea, trama di 25 ms riscontrata")
            // forza della raffica rispetto ai momenti vuoti, riportata a 2500 Hz
            let e = stride(from: 0, to: b.count - 500, by: 500).map { i in b[i..<i + 500].reduce(Float(0)) { $0 + $1.mag2 } }
            h.snr = 10 * log10(max(0.05, Double(e.pct(0.95) / max(e.pct(0.2), 1e-20)) - 1)); return [h]
        }
        return []
    }
}

enum Morse {
    /// Vero se il tono va e viene, resta fermo in frequenza e, quando manca, l'energia non ricompare accanto.
    static func keyedAlone(_ x: [Float], _ f: Double, _ psd: Psd) -> Bool {
        let L = 240, b = baseband(x, f, [Float](repeating: 1 / Float(L), count: L), step: 80), e = b.map { $0.mag }, m = e.mean
        guard e.count > 100, m > 0 else { return false }
        guard (e.map { ($0 - m) * ($0 - m) }.mean).squareRoot() / m > 0.4 else { return false }
        // la voce scivola in frequenza: la fase su 30 ms non resta coerente
        let hi = e.pct(0.6); var z = C(), n: Float = 0
        for i in 3..<b.count where e[i] > hi && e[i - 3] > hi { z = z + (b[i] * b[i - 3].conj).unit; n += 1 }
        let snr = psd.snr(f - 40, f + 40)
        if n > 10, z.mag / n < (snr > -5 ? 0.85 : snr > -11 ? 0.7 : 0.45) { return false }
        return !alternates(x, f, psd, from: 50)
    }
    /// In un FSK, quando questo tono si spegne se ne accende un altro lì accanto.
    static func alternates(_ x: [Float], _ f: Double, _ psd: Psd, from: Double) -> Bool {
        let L = 240, w = [Float](repeating: 1 / Float(L), count: L), e = baseband(x, f, w, step: 80).map { $0.mag }
        guard e.count > 100 else { return false }
        // si confrontano gli scatti in 30 ms: il fading lento, comune a tutti, non conta
        let de = (0..<e.count - 3).map { e[$0 + 3] - e[$0] }
        func corr(_ v: [Float]) -> Float {
            var s: Float = 0, a: Float = 1e-20, b: Float = 1e-20
            for i in 0..<min(v.count - 3, de.count) { let p = de[i], q = v[i + 3] - v[i]; s += p * q; a += p * p; b += q * q }
            return s / (a * b).squareRoot()
        }
        var sum = [Float](repeating: 0, count: e.count), used = 0
        for d in stride(from: from, through: 900, by: 25) { for g in [f - d, f + d] where g > 220 && g < 3280 && psd.avg(g - 12, g + 12) > 2.5 * Double(psd.floor[psd.bin(g)]) {
            let v = baseband(x, g, w, step: 80).map { $0.mag }
            if corr(v) < -0.3 { return true }
            for i in sum.indices { sum[i] += v[i] * v[i] }; used += 1
        } }
        return used > 1 && corr(sum.map { $0.squareRoot() }) < -0.22
    }
    /// Porta il candidato a 700 Hz e lo dà al decodificatore CW.
    static func test(_ x: [Float], _ f: Double, _ psd: Psd) -> Hit? {
        guard keyedAlone(x, f, psd) else { return nil }
        var w = hann(48); var g = 2 / w.reduce(0, +); vDSP_vsmul(w, 1, &g, &w, 1, 48)
        let b = baseband(x, f, w, step: 1)
        var y = [Float](repeating: 0, count: b.count)
        for i in b.indices { let a = 2 * Double.pi * 700 / FS * Double(i % 80); y[i] = b[i].re * Float(cos(a)) - b[i].im * Float(sin(a)) }
        let d = CWDecoder(sampleRate: FS); d.lockedTone = 700
        var t = ""; d.onText = { t += $0 }
        for i in stride(from: 0, to: y.count, by: 800) { d.process(Array(y[i..<min(y.count, i + 800)])) }
        d.finish(sampleRate: FS)
        // i segnali di servizio (<ERR>, <SK>…) non sono lettere: contarne i caratteri fa sembrare testo un disturbo
        let s = t.replacingOccurrences(of: "<[A-Z]+>", with: "", options: .regularExpression).filter { !$0.isWhitespace && $0 != "\n" }
        // solo E, T, I… sono tipiche dei disturbi
        let rich = Set(s.filter { !"ETIANM".contains($0) }).count
        let dense = s.filter { "ETI".contains($0) }.count
        guard s.count >= 6, rich >= 3, Double(dense) < 0.6 * Double(s.count) else { return nil }
        // due portanti vicine battono a ritmo fisso: escono solo file di punti
        guard Double(s.filter { "EISH5".contains($0) }.count) < 0.85 * Double(s.count) else { return nil }
        var h = Hit(mode: "CW", lo: f - 40, hi: f + 40, certainty: .verified, score: min(1, Double(s.count) / 15), detail: d.status.wpm > 0 ? "\(Int(d.status.wpm)) WPM" : "", text: t)
        h.snr = psd.snr(f - 40, f + 40)
        return h
    }
}
