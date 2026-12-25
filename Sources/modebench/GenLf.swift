import Foundation
@testable import ModeCore

/// Segnali sotto i 500 kHz, per le prove.
func civil(_ t: Int) -> (Int, Int, Int, Int, Int) { let c = Civil(t); return (c.y, c.mo, c.d, c.h, c.mi) }
/// `minutes` minuti di codice orario che cominciano `skip` secondi dopo l'inizio del minuto `t`.
func timeCode(_ name: String, _ t: Int, dst: Bool, seconds: Int, skip: Int, _ f: Double, _ r: inout RNG) -> [Float] {
    let s = TimeStation.all.first { $0.name == name }!; var o = [Float](), ph = 0.0
    let n = Int(fs); o.reserveCapacity(seconds * n)
    for q in skip..<skip + seconds {
        let m = s.code(t + q / 60, dst, true)[q % 60], can = m == 0 ? [0, 1] : (0..<8).filter { m >> UInt8($0) & 1 == 1 }, j = can[r.i(can.count)]
        let data = (0..<8).map { _ in r.i(3) }
        for i in 0..<n {
            ph += 2 * .pi * f / fs; let ms = Double(i) * 1000 / fs; var a = 1.0, th = 0.0
            func ramp(_ ms: Double) -> Double { ms < 0 || ms > 100 ? 0 : ms < 25 ? ms / 25 : ms < 75 ? 2 - ms / 25 : ms / 25 - 4 }
            switch s.kind {
            case .ampl: if s.sym[j].contains(where: { $0.contains(Int(ms / 10)) }) { a = Double(s.low) }
            case .phase: th = j < 2 ? ramp(ms) : 0; if j == 1 { th += ramp(ms - 100) }; if j < 2, ms >= 200, ms < 900 { let k = Int(ms / 100); th = Double(data[k - 2] - 1) * ramp(ms - 100 * Double(k)) }
            case .tones:
                let k = Int(ms / 100), u = ms - 100 * Double(k), one = [j & 1 == 1, j & 2 == 2, false, false, false, false, false, j > 3, j > 3, true][k]
                if u >= 95 { a = 0 } else if u >= 10, u < 90 { th = 0.698 * sin(2 * .pi * (one ? 312.5 : 100) * (u - 10) / 1000) }
            }
            o.append(Float(a * sin(ph + th)))
        }
    }
    return o
}
/// Solo il lettore dei codici orari, come nel riconoscitore: ogni 2,5 s.
func readTime(_ x: [Float]) -> (hits: Set<String>, reads: [Reading]) {
    let d = TimeCodes(), spec = Spec(Psd.n); var h = Set<String>(), o: [Reading] = []
    for i in stride(from: 20000, through: x.count, by: 20000) {
        let q = d.push(Psd(Array(x[max(0, i - 80000)..<i]), spec), now: Double(i) / fs) { Array(x[max(0, i - Int($0 * fs))..<i]) }
        for a in q.hits { h.insert(a.mode) }; o += q.reads
    }
    return (h, o)
}
func lfBench() {
    // date: andata e ritorno
    for t in stride(from: 0, to: 52_000_000, by: 100_003) where Civil(t).t != t { print("DATA SBAGLIATA", t, civil(t)); break }
    precondition(Civil(2026, 12, 25, 8, 0).week == 5 && Civil(2000, 1, 1, 0, 0).t == 0 && Civil(2028, 12, 31, 0, 0).ofYear == 366)
    if let m = opt("--sens"), m == "ORARI" || TimeStation.all.contains(where: { $0.name == m }) { timeBench(m == "ORARI" ? TimeStation.all.map(\.name) : [m]); exit(0) }
}
func timeBench(_ names: [String]) {
    let dbs = opt("--da").flatMap(Int.init).map { Array(stride(from: $0, through: opt("--a").flatMap(Int.init) ?? $0 + 10, by: 2)) } ?? [-26, -24, -22, -20, -18, -16, -10, 10], n = opt("--prove").flatMap(Int.init) ?? 6
    for m in names {
        let l = NSLock(); var ok = [Int: Int](), name = ok, wrong = 0, cpu: UInt64 = 0
        DispatchQueue.concurrentPerform(iterations: dbs.count * n) { i in
            let db = dbs[i / n]; var r = RNG(s: UInt64(i * 7919 + 13)); let t = 10_000_000 + r.i(20_000_000), skip = r.i(60)
            let x = channel(timeCode(m, t, dst: r.i(2) == 1, seconds: 175, skip: skip, 500 + 2000 * r.u(), &r), pre: r.u(), total: 176, Chan(snr: Double(db), fade: false, filter: nil), &r)
            let c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), g = readTime(x), c1 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            l.lock(); cpu += c1 - c0
            if g.hits.contains(m) { name[db, default: 0] += 1 }
            var good = false
            for a in g.reads {
                // minuto atteso, dall'istante dichiarato
                let q = civil(t + Int((Double(skip) + a.start - 0.5) / 60 + 0.5)), e = String(format: "%04d-%02d-%02d %02d:%02d", q.0, q.1, q.2, q.3, q.4)
                if a.mode == m, a.text.hasPrefix(e) { good = true } else { wrong += 1; print("SBAGLIATO", line(a), "atteso", e, m, db, "dB") }
            }
            for h in g.hits where h != m { wrong += 1; print("NOME SBAGLIATO", h, "invece di", m, db, "dB") }
            if good { ok[db, default: 0] += 1 }; l.unlock()
        }
        print(m, dbs.map { "\($0) dB: \((ok[$0] ?? 0) * 100 / n)% (nome \((name[$0] ?? 0) * 100 / n)%)" }.joined(separator: "  "), "sbagliati \(wrong)", String(format: "%.0f ms di calcolo al minuto", Double(cpu) / 1e6 / Double(dbs.count * n) / 176 * 60))
    }
}
