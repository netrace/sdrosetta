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
/// WWV intera: battiti, nota di 500 o 600 Hz e codice a 100 Hz. Con `f` a zero la radio è sulla portante, altrimenti la portante sta a `f`.
func wwvWave(_ t: Int, seconds: Int, skip: Int, _ f: Double, hawaii: Bool = false) -> [Float] {
    let s = TimeStation.all[TimeStation.wwv]; var o = [Float](); o.reserveCapacity(seconds * 8000)
    for q in skip..<skip + seconds {
        let m = s.code(t + q / 60, false, true)[q % 60], j = m == 0 ? -1 : m == 3 ? 0 : Int(log2(Double(m))), hum = (t + q / 60) % 2 == 0 ? 500.0 : 600
        for i in 0..<8000 {
            let u = Double(q - skip) + Double(i) / 8000, ms = Double(i) / 8; var v = 0.0
            if ms < 5, q % 60 != 29, q % 60 != 59 { v = sin(2 * .pi * (hawaii ? 1200 : 1000) * ms / 1000) }
            if ms > 30, ms < 990, q % 60 < 45, q % 60 > 0 { v += 0.5 * sin(2 * .pi * hum * u) }
            if j >= 0, ms >= 30 { v += (ms < [200, 500, 800][j] ? 0.18 : 0.032) * sin(2 * .pi * 100 * u) }
            o.append(Float(f == 0 ? v : (1 + v) * sin(2 * .pi * f * u)))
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
    if let m = opt("--sens"), ["EFR", "RTTY85", "NDB", "MSK 100", "MSK 200", "DGPS"].contains(m) { lfSens(m); exit(0) }
}
func timeBench(_ names: [String]) {
    let dbs = opt("--da").flatMap(Int.init).map { Array(stride(from: $0, through: opt("--a").flatMap(Int.init) ?? $0 + 10, by: 2)) } ?? [-26, -24, -22, -20, -18, -16, -10, 10], n = opt("--prove").flatMap(Int.init) ?? 6
    for m in names {
        let l = NSLock(); var ok = [Int: Int](), name = ok, wrong = 0, cpu: UInt64 = 0
        DispatchQueue.concurrentPerform(iterations: dbs.count * n) { i in
            let db = dbs[i / n]; var r = RNG(s: UInt64(i * 7919 + 13)); let t = 10_000_000 + r.i(20_000_000), skip = r.i(60)
            let w = m == "WWV" ? wwvWave(t, seconds: 175, skip: skip, i % 2 == 0 ? 0 : 800 + 1200 * r.u(), hawaii: args.contains("--hawaii")) : timeCode(m, t, dst: r.i(2) == 1, seconds: 175, skip: skip, 500 + 2000 * r.u(), &r)
            let x = channel(w, pre: r.u(), total: 176, Chan(snr: Double(db), fade: false, filter: nil), &r)
            let c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), g = readTime(x), c1 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            l.lock(); cpu += c1 - c0
            let m = args.contains("--hawaii") ? "WWVH" : m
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
/// Gli altri segnali sotto i 500 kHz: audio e ciò che se ne deve leggere.
func lfSignal(_ m: String, _ f: Double, _ r: inout RNG) -> (x: [Float], want: [String]) {
    switch m {
    case "EFR":
        var q: [(Double, Double)] = [(f - 170, 1)], want: [String] = []
        for k in 0..<6 {
            var b: [UInt8] = [0x07, 0, 0, 0x10, 0x27, 30, 12, 0xB9, 12, 26]
            if k != 2 { b = [0x53, UInt8(1 + r.i(250)), 0x7A]; for _ in 0..<4 + r.i(10) { b.append(UInt8(r.i(256))) } }
            want.append(EfrDecoder.text(b).0); q += EfrDecoder.encode(b).map { ($0 ? f - 170 : f + 170, 0.005) } + [(f - 170, 1.5 + 2 * r.u())]
        }
        return (fsk(q), want)
    case "RTTY85": return (rtty(f, 50, 85, 45, inv: false, &r), [])
    case "NDB":
        let c = "ABDFGKLMNOPRSUWZ"; var name = ""; for _ in 0..<2 + r.i(2) { name.append(c.randomElement(using: &r)!) }
        var word: [Float] = []; for c in name { for e in morse[c]! { word += e == "." ? [1, 0] : [1, 1, 1, 0] }; word += [0, 0] }
        let dot = 0.12, gap = Int((3 + 4 * r.u()) / dot)
        var a: [Float] = []; while Double(a.count) * dot < 60 { a += word + [Float](repeating: 0, count: gap) }
        let t = r.i(2) == 0 ? 400.0 : 1020, e = keyed(a, dot, t, 0.01)
        return (e.enumerated().map { (1 + 0.8 * $1) * Float(sin(2 * .pi * f / fs * Double($0))) }, [name])
    default:                                    // MSK 100, MSK 200, DGPS
        let baud = m == "MSK 200" ? 200.0 : 100, want = 45
        var b: [Bool] = []
        if m == "DGPS" {
            var d: [Int] = [], z = r.i(5000)
            while d.count * 30 < Int(45 * baud) {
                let w = (0..<5).map { _ in r.i(1 << 24) }; d += [0x66 << 16 | 9 << 10 | want, z << 11 | (d.count / 7 & 7) << 8 | 5 << 3] + w; z += 1
            }
            b = Rtcm.encode(d)
        } else { b = (0..<Int(45 * baud)).map { _ in r.i(2) == 1 } }
        return (bitsFsk(b, baud, f, baud / 2), m == "DGPS" ? ["stazione 45, messaggi RTCM 9"] : [])
    }
}
/// Con l'intero riconoscitore, perché conta anche che cosa dicono gli altri. L'SNR dell'NDB è quello della portante e delle note insieme.
func lfSens(_ m: String) {
    let dbs = opt("--da").flatMap(Int.init).map { Array(stride(from: $0, through: opt("--a").flatMap(Int.init) ?? $0 + 10, by: 2)) } ?? [-14, -10, -6, -2, 2, 10], n = opt("--prove").flatMap(Int.init) ?? 4
    let l = NSLock(); var name = [Int: Int](), ok = name, all = name, other = [String: Int]()
    let mode = m == "RTTY85" ? "RTTY" : m
    DispatchQueue.concurrentPerform(iterations: dbs.count * n) { i in
        let db = dbs[i / n]; var r = RNG(s: UInt64(i * 6007 + 5)); let s = lfSignal(m, 700 + 1500 * r.u(), &r), T = Double(s.x.count) / fs + 3
        let x = channel(s.x, pre: 0.5 + r.u(), total: T, Chan(snr: Double(db), filter: nil), &r), d = ModeDetector(sampleRate: fs); var got: [Reading] = [], hits = Set<String>()
        d.onRead = { r in got.removeAll { $0.id == r.id }; got.append(r) }
        var at = 0; while at < x.count { let e = min(x.count, at + 4000); d.process(Array(x[at..<e])); at = e; for s in d.signals where s.hit.certainty > .described { hits.insert(s.hit.mode) } }
        l.lock(); defer { l.unlock() }
        if hits.contains(where: { $0.hasPrefix(mode) }) { name[db, default: 0] += 1 }
        for h in hits where !h.hasPrefix(mode) { other[h, default: 0] += 1 }
        for w in s.want { all[db, default: 0] += 1; if got.contains(where: { $0.text.hasPrefix(w) }) { ok[db, default: 0] += 1 } }
        for g in got where !s.want.isEmpty && !s.want.contains(where: { g.text.hasPrefix($0) }) { print("SBAGLIATO", line(g), "atteso", s.want, db, "dB") }
    }
    print(m, dbs.map { d in "\(d) dB: nome \((name[d] ?? 0) * 100 / n)%" + (all[d].map { " contenuto \((ok[d] ?? 0) * 100 / $0)%" } ?? "") }.joined(separator: "  "), "altri nomi", other)
}
