import Foundation
import Accelerate
import CWCore

/// Signals that carry no text but have a name: radar, AM radio, encrypted synchronous teleprinters.
enum Odd {
    /// Over-the-horizon radar: the same pulse repeated unchanged. The waveform returns identical after each period, over a wide band.
    static func radar(_ x: [Float], _ psd: Psd) -> [Hit] {
        // in complex baseband: the phase may turn between pulses, the modulus of the similarity does not
        var w = hann(6); var g = 1 / w.reduce(0, +); vDSP_vsmul(w, 1, &g, &w, 1, 6)
        let y = baseband(Array(x.suffix(Int(6 * FS))), 1800, w, step: 2), n = 6000, rate = FS / 2; guard y.count > 3 * n else { return [] }
        // the band must be full: a few steady tones are periodic too
        let bands = stride(from: 400.0, to: 3000, by: 100).map { psd.avg($0, $0 + 100) }.sorted(by: >)
        guard bands.prefix(4).reduce(0, +) < 0.45 * bands.reduce(0, +) else { return [] }
        func corr(_ lag: Int) -> Float {
            var t: Float = 0
            for k in 0..<2 {
                var z = C(), a: Float = 0, b: Float = 0
                for i in k * n..<(k + 1) * n { z = z + y[i] * y[i + lag].conj; a += y[i].mag2; b += y[i + lag].mag2 }
                t += z.mag / max((a * b).squareRoot(), 1e-20) / 2
            }
            return t
        }
        for pps in [50.0, 40, 25, 33.33, 20, 16.67, 12.5, 10] {
            let L = Int((rate / pps).rounded()), a = corr(L); guard a > 0.45, corr(2 * L) > 0.4 else { continue }
            // a buzz is periodic at fractions of the period as well
            guard [L / 2, L / 3, L * 2 / 3, L / 5, L * 3 / 7].map(corr).max()! < 0.6 * a else { continue }
            let e = stride(from: 150.0, to: 3350, by: 50).map { ($0, psd.avg($0, $0 + 50)) }, lim = 0.03 * e.map(\.1).max()!, on = e.filter { $0.1 > lim }.map(\.0)
            var h = Hit(mode: "Radar", lo: on.first ?? 300, hi: (on.last ?? 3250) + 50, certainty: .probable, score: Double(a), detail: "\(pps == pps.rounded() ? String(Int(pps)) : String(format: "%.1f", pps)) impulsi al secondo")
            h.snr = psd.snr(h.lo, h.hi); return h.hi - h.lo > 1200 ? [h] : []
        }
        return []
    }

    /// DMR heard in FM: two slots of 30 ms, frames of 60 ms. Checked on 430.350 MHz against OpenWebRX's own DMR decoder.
    static func dmr(_ h: Hit) -> Hit? {
        guard h.detail.hasPrefix("16.7 ") else { return nil }
        var d = h; d.mode = "DMR"; d.detail = "voce digitale o dati, trame di 60 ms: si riconosce soltanto"; return d
    }

    /// Noise from an unstable oscillator (a switching power supply, a solar inverter): one bell whose sides fall off slowly,
    /// at 2, 3 and 4 half-widths still 1/5, 1/10 and 1/17 of the top. Whatever carries data has steep sides. Gives the centre and the half-width.
    static func wandering(_ psd: Psd, _ lo: Double, _ hi: Double) -> (Double, Double)? {
        guard lo > 200, hi < 3300, let k = (psd.bin(lo)...psd.bin(hi)).max(by: { psd.avg(Double($0) * psd.hz - 24, Double($0) * psd.hz + 24) < psd.avg(Double($1) * psd.hz - 24, Double($1) * psd.hz + 24) }) else { return nil }
        // centre: the middle of the points at half height
        let noise = stride(from: 300.0, to: 3200, by: 50).filter { psd.passes($0) && psd.passes($0 + 50) }.map { psd.avg($0, $0 + 50) }.min() ?? 0
        let rough = Double(k) * psd.hz, top = psd.avg(rough - 24, rough + 24) - noise; guard top > 12 * noise else { return nil }
        func half(_ side: Double) -> Double? { stride(from: 8.0, to: 200, by: psd.hz).first { let f = rough + side * $0; return psd.avg(f - 10, f + 10) - noise < top / 2 } }
        guard let a = half(-1), let b = half(1) else { return nil }
        let c = rough + (b - a) / 2, g = (a + b) / 2, peak = psd.avg(c - g / 3, c + g / 3) - noise
        guard g > 14, g < 110, c - 4.5 * g > 150, c + 4.5 * g < 3350 else { return nil }
        for (n, low, high) in [(2.0, 0.12, 0.30), (3, 0.06, 0.17), (4, 0.035, 0.11)] {
            let l = (psd.avg(c - (n + 0.25) * g, c - (n - 0.25) * g) - noise) / peak, r = (psd.avg(c + (n - 0.25) * g, c + (n + 0.25) * g) - noise) / peak
            guard l > low * 0.7, r > low * 0.7, l < high * 1.3, r < high * 1.3, (l + r) / 2 > low, (l + r) / 2 < high else { return nil }
        }
        return (c, g)
    }

    /// AM station heard in SSB: a steady carrier with mirrored sidebands.
    static func broadcast(_ x: [Float], _ psd: Psd) -> [Hit] {
        let a = psd.bin(500), z = psd.bin(3000); guard z < psd.p.count, let k = (a..<z).max(by: { psd.p[$0] < psd.p[$1] }) else { return [] }
        let f = Double(k) * psd.hz, width = min(900, f - 200, 3300 - f); guard width > 300 else { return [] }
        guard Double(psd.p[k]) > 200 * psd.avg(f - 300, f - 60), Double(psd.p[k]) > 200 * psd.avg(f + 60, f + 300) else { return [] }
        let L = Int(FS / width), w = hann(2 * L), g = w.reduce(0, +), b = baseband(x, f, w.map { $0 / g }, step: 4), m = 400     // 2000 samples/s
        guard b.count > 5 * m else { return [] }
        // the carrier, averaged over 0.2 s, is the phase reference: in AM all the rest is in line with it
        var c = [C](repeating: C(), count: b.count + 1); for i in b.indices { c[i + 1] = c[i] + b[i] }
        var re: Float = 0, im: Float = 0, dc: Float = 0, lev: [Float] = [], fast: Float = 0
        for i in stride(from: m / 2, to: b.count - m / 2, by: 1) {
            let s = c[i + m / 2] + C(re: -c[i - m / 2].re, im: -c[i - m / 2].im), u = s.unit, v = b[i] * u.conj, r = s.mag / Float(m)
            // how much of the modulation is faster than 25 Hz: sound, not keying
            let q = c[i + 20] + C(re: -c[i - 20].re, im: -c[i - 20].im), slow = (q * u.conj).re / 40; fast += (v.re - slow) * (v.re - slow)
            re += (v.re - r) * (v.re - r); im += v.im * v.im; dc += r * r; if i % 20 == 0 { lev.append((c[i + 20] + C(re: -c[i - 20].re, im: -c[i - 20].im)).mag) }
        }
        // a carrier that switches off is telegraphy
        guard re > 1.4 * im, re > 0.01 * dc, re < 0.6 * dc, lev.pct(0.05) > 0.3 * lev.median, fast > 0.5 * re else { return [] }
        // voice and music occupy many frequencies; a tone or a fixed cadence few
        let side = (psd.bin(f + 80)..<psd.bin(f + width)).map { psd.p[$0] + psd.p[2 * k - $0] }.sorted(by: >)
        guard side.prefix(side.count / 25).reduce(0, +) < 0.85 * side.reduce(0, +) else { return [] }
        // the two sidebands say the same thing: where one is strong so is the other. In noise there is no link
        let pair = (psd.bin(f + 80)..<psd.bin(f + width)).map { (log(psd.p[$0] + 1e-20), log(psd.p[2 * k - $0] + 1e-20)) }, ma = pair.map(\.0).mean, mb = pair.map(\.1).mean
        let ab = pair.map { ($0.0 - ma) * ($0.1 - mb) }.mean, aa = pair.map { ($0.0 - ma) * ($0.0 - ma) }.mean, bb = pair.map { ($0.1 - mb) * ($0.1 - mb) }.mean, twin = ab / max(1e-9, (aa * bb).squareRoot())
        guard twin > 0.5 else { return [] }      // a real station 0.96; a narrow signal in noise 0.15 at most
        var h = Hit(mode: "Radio AM", lo: max(150, f - 1500), hi: min(3350, f + 1500), certainty: .probable, score: min(1, Double(re / im) / 10), detail: "portante a \(Int(f)) Hz con bande speculari: si ascolta in AM")
        h.snr = psd.snr(f - 40, f + 40); return [h]
    }

    /// Synchronous FSK without characters: only the rhythm of the tone changes is measured.
    static func sync(_ x: [Float], _ f: Double, _ shift: Double, _ psd: Psd) -> Hit? {
        let (d, dt) = Fsk.disc(x, f, shift, 200, os: 10)
        var t: [Double] = []; for i in 1..<max(1, d.count) where (d[i] > 0) != (d[i - 1] > 0) { t.append((Double(i) + Double(d[i - 1] / (d[i - 1] - d[i])) - 1) * dt) }
        guard t.count > 120, d.map({ abs($0) }).mean > 0.6 else { return nil }
        func rhythm(_ b: Double) -> Double { var s = (0.0, 0.0); for v in t { s.0 += cos(2 * .pi * v * b); s.1 += sin(2 * .pi * v * b) }; return (s.0 * s.0 + s.1 * s.1).squareRoot() / Double(t.count) }
        let r = [50.0, 75, 100, 150].map { ($0, rhythm($0)) }.max { $0.1 < $1.1 }!
        guard r.1 > 0.5, Double(t.count) > 0.25 * r.0 * Double(d.count) * dt else { return nil }
        var h = Hit(mode: "FSK \(Int(r.0))", lo: f - shift / 2 - r.0 / 2, hi: f + shift / 2 + r.0 / 2, certainty: .probable, score: r.1, detail: "scarto \(Int(shift)) Hz, sincrona, probabilmente cifrata")
        h.snr = psd.snr(h.lo, h.hi); return h
    }

    /// Single-letter beacons: the same letter, slow, at perfectly equal intervals. The untouched audio is examined, because the carrier filter removes them.
    static func beacons(_ x: [Float], _ psd: Psd) -> [Hit] {
        var out: [Hit] = [], used: [Double] = []
        for k in (psd.bin(250)..<psd.bin(3200)).filter({ psd.p[$0] > 50 * psd.floor[$0] && psd.p[$0] >= psd.p[$0 - 1] && psd.p[$0] >= psd.p[$0 + 1] }).sorted(by: { psd.p[$0] > psd.p[$1] }).prefix(12) {
            let f = Double(k) * psd.hz; if used.count >= 4 || used.contains(where: { abs($0 - f) < 60 }) { continue }
            used.append(f)
            let w = hann(400), g = w.reduce(0, +), e = baseband(x, f, w.map { $0 / g }, step: 80).map { $0.mag }        // 100 values/s
            let hi = e.pct(0.9), lo = e.pct(0.1); guard e.count > 500, hi > 5 * lo else { continue }
            var runs: [(on: Bool, n: Int)] = []
            for v in e { let on = v > 0.4 * hi; if let l = runs.last, l.on == on { runs[runs.count - 1].n += 1 } else { runs.append((on, 1)) } }
            guard !runs.contains(where: { $0.n < 3 }) || runs.filter({ $0.n < 3 }).count * 10 < runs.count else { continue }
            let marks = runs.filter { $0.on && $0.n > 2 }.map { Float($0.n) }.sorted(); guard marks.count >= 6, marks[marks.count - 2] > 2 * marks[1] else { continue }
            let mid = (marks[1] + marks[marks.count - 2]) / 2, dit = marks.filter { $0 < mid }.median; guard dit > 5, dit < 45 else { continue }
            // whole letters: the first and the last may be cut
            var letters: [(code: String, at: Int)] = [], code = "", at = 0, t = 0
            for r in runs {
                if r.on { if r.n > 2 { if code.isEmpty { at = t }; code += Float(r.n) > mid ? "-" : "." } }
                else if Float(r.n) > 2 * dit { if !code.isEmpty { letters.append((code, at)) }; code = "" }
                t += r.n
            }
            letters = Array(letters.dropFirst()); guard letters.count >= 3, let c = letters.first?.code, letters.allSatisfy({ $0.code == c }), c.contains("."), c.contains("-") else { continue }
            let gaps = zip(letters, letters.dropFirst()).map { Double($1.at - $0.at) }, m = gaps.reduce(0, +) / Double(gaps.count)
            guard gaps.allSatisfy({ abs($0 - m) < 0.06 * m }), let l = CWCore.Morse.table.first(where: { $0.1 == c })?.0 else { continue }
            var h = Hit(mode: "Radiofaro", lo: f - 40, hi: f + 40, certainty: .verified, score: 1, detail: "lettera \(l) ripetuta ogni \(String(format: "%.1f", m / 100)) s"); h.snr = psd.snr(f - 40, f + 40); out.append(h)
        }
        return out
    }
}
