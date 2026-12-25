import Foundation

/// Trasmissioni militari famose tra chi ascolta le onde corte: non portano testo leggibile, ma hanno una forma inconfondibile.
enum Strani {
    /// UVB-76 («The Buzzer»): un ronzio di poco più di un secondo, fatto di righe ogni 107,6 Hz, che torna ogni tre secondi e mezzo.
    static func buzzer(_ x: [Float], _ psd: Psd) -> [Hit] {
        let step = 107.6, n = 9; var best = (score: 0.0, f: 0.0, db: [Double]())
        for f in stride(from: 150.0, to: 900, by: psd.hz) {
            let db = (0..<n).map { k -> Double in
                let c = f + Double(k) * step, l = (psd.bin(c - 3)...psd.bin(c + 3)).map { psd.p[$0] }.max()!
                return 10 * log10(Double(l) / max(1e-20, (psd.avg(c - 65, c - 30) + psd.avg(c + 30, c + 65)) / 2))
            }
            let s = db.map { min($0, 20) }.reduce(0, +) / Double(n); if s > best.score { best = (s, f, db) }
        }
        guard best.score > 7, best.db.filter({ $0 > 7 }).count >= 6 else { return [] }
        // il ritmo: si segue la somma delle righe più forti
        let w = hann(800), g = w.reduce(0, +), top = best.db.indices.sorted { best.db[$0] > best.db[$1] }.prefix(4); var e: [Float] = []
        for k in top { let m = baseband(x, best.f + Double(k) * step, w.map { $0 / g }, step: 400).map { $0.mag2 }; let t = m.pct(0.9); if e.isEmpty { e = m.map { $0 / t } } else { for i in e.indices where i < m.count { e[i] += m[i] / t } } }   // 20 valori/s
        let hi = e.pct(0.85), lo = e.pct(0.3); guard hi > 6 * lo else { return [] }
        var runs: [(on: Bool, n: Int, at: Int)] = []
        for (i, v) in e.enumerated() { let on = v > 0.25 * hi; if let l = runs.last, l.on == on || (l.n < 3 && runs.count > 1) { runs[runs.count - 1].n += 1 } else { runs.append((on, 1, i)) } }
        let marks = runs.filter { $0.on && $0.n > 8 }; guard marks.count >= 3 || (marks.count == 2 && e.count < 170) else { return [] }
        let gaps = zip(marks, marks.dropFirst()).map { Double($1.at - $0.at) / 20 }, dur = marks.dropFirst().dropLast().map { Double($0.n) / 20 }
        guard gaps.allSatisfy({ $0 > 2.9 && $0 < 4.1 }), dur.allSatisfy({ $0 > 0.8 && $0 < 1.8 }) else { return [] }
        var h = Hit(mode: "UVB-76", lo: max(150, best.f - 60), hi: min(3350, best.f + Double(n) * step), certainty: .verified, score: min(1, best.score / 15), detail: "The Buzzer: ronzio ogni \(String(format: "%.1f", gaps.reduce(0, +) / Double(gaps.count))) s, stazione militare russa")
        h.snr = psd.snr(h.lo, h.hi); return [h]
    }

    /// La «slot machine» della marina giapponese: otto portanti ogni 160,9 Hz. Elevando il segnale al quadrato restano righe allo stesso passo.
    static func slot(_ x: [Float], _ psd: Psd) -> [Hit] {
        let n = 16384, hz = FS / Double(n), d = 160.87, y = x.map { $0 * $0 }, w = hann(n), spec = Spec(n); guard x.count > 2 * n else { return [] }
        var p = [Float](repeating: 0, count: n / 2), best = (0.0, 0.0, 0)
        for i in stride(from: 0, through: y.count - n, by: n / 2) { let q = y.withUnsafeBufferPointer { spec.power($0.baseAddress! + i, n, window: w) }; for k in p.indices { p[k] += q[k] } }
        var cum = [0.0]; for v in p { cum.append(cum.last! + Double(v)) }
        func bin(_ f: Double) -> Int { Int((f / hz).rounded()) }
        func avg(_ a: Double, _ b: Double) -> Double { (cum[bin(b)] - cum[bin(a)]) / Double(bin(b) - bin(a)) }
        func db(_ c: Double) -> Double { 10 * log10(Double((bin(c) - 1...bin(c) + 1).map { p[$0] }.max()!) / max(1e-20, (avg(c - 45, c - 12) + avg(c + 12, c + 45)) / 2)) }
        for f in stride(from: 1100.0, to: 3300, by: hz) {
            let m = db(f); guard m > 5 else { continue }
            let s = [-2.0, -1, 1, 2].map { db(f + $0 * d) }, near = [-1.5, -0.5, 0.5, 1.5].map { db(f + $0 * d) }, n = s.filter { $0 > 3.5 }.count
            // le righe devono stare solo al passo giusto, non a metà strada
            if n == 4, near.max()! < s.min()! - 1, m + s.reduce(0, +) > best.0 { best = (m + s.reduce(0, +), f / 2, n) }
        }
        guard best.2 == 4, best.0 > 45 else { return [] }
        var h = Hit(mode: "Slot machine", lo: max(150, best.1 - 800), hi: min(3350, best.1 + 800), certainty: .probable, score: min(1, best.0 / 80), detail: "marina militare giapponese, cifrata")
        h.snr = psd.snr(h.lo, h.hi); return [h]
    }

    /// Una nota sola accesa e spenta a ritmo di telescrivente: è metà di una FSK, l'altra nota cade fuori dalla banda. In Morse gli impulsi da 2 unità non esistono.
    static func oneTone(_ x: [Float], _ psd: Psd) -> [Hit] {
        let peaks = (psd.bin(200)..<psd.bin(3250)).filter { psd.p[$0] > 100 * psd.floor[$0] && psd.p[$0] >= psd.p[$0 - 1] && psd.p[$0] > psd.p[$0 + 1] }.sorted { psd.p[$0] > psd.p[$1] }
        var used: [(f: Double, e: [Float])] = []
        for k in peaks where used.count < 6 && !used.contains(where: { abs($0.f - Double(k) * psd.hz) < 60 }) {
            let f = Double(k) * psd.hz, w = hann(96), g = w.reduce(0, +); used.append((f, baseband(x, f, w.map { $0 / g }, step: 16).map { $0.mag }))       // 500 valori/s
        }
        for (i, u) in used.prefix(3).enumerated() {
            let e = u.e, hi = e.pct(0.85), lo = e.pct(0.15); guard e.count > 3000, hi > 5 * lo else { continue }
            var at: [Double] = [], up: [Bool] = []
            for j in 1..<e.count where (e[j] > hi / 2) != (e[j - 1] > hi / 2) { at.append((Double(j - 1) + Double((hi / 2 - e[j - 1]) / (e[j] - e[j - 1]))) / 500); up.append(e[j] > hi / 2) }
            guard at.count > 80 else { continue }
            let marks = zip(zip(at, at.dropFirst()), up).filter { $0.1 }.map { $0.0.1 - $0.0.0 }
            for b in [45.45, 50.0, 75, 100] {
                var c = 0.0, s = 0.0; for v in at { c += cos(2 * .pi * v * b); s += sin(2 * .pi * v * b) }
                let r = (c * c + s * s).squareRoot() / Double(at.count), two = marks.filter { abs($0 * b - 2) < 0.35 }.count, one = marks.filter { abs($0 * b - 1) < 0.35 }.count
                guard r > 0.7, Double(at.count) > 0.2 * b * Double(e.count) / 500, one * 4 > marks.count, two * 6 > marks.count else { continue }
                // se l'altra nota c'è, si accende quando questa si spegne: allora ci pensa il riconoscitore della FSK
                let m = e.mean, pair = used.enumerated().contains { j, o in
                    guard j != i else { return false }; let q = o.e.mean; var ab: Float = 0, aa: Float = 0, bb: Float = 0
                    for t in 0..<min(e.count, o.e.count) { let p = e[t] - m, z = o.e[t] - q; ab += p * z; aa += p * p; bb += z * z }
                    return ab < -0.4 * (aa * bb).squareRoot()
                }
                if pair { return [] }
                var h = Hit(mode: "FSK a metà", lo: u.f - b, hi: u.f + b, certainty: .probable, score: r, detail: "\(Int(b)) baud, si sente un solo tono: sposta la sintonia di qualche centinaio di Hz"); h.snr = psd.snr(u.f - b, u.f + b); return [h]
            }
        }
        return []
    }
}
