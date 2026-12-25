import Foundation

/// Minuti dal 1° gennaio 2000, nell'ora che la stazione trasmette.
struct Civil {
    var y: Int, mo: Int, d: Int, h: Int, mi: Int
    init(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) { self.y = y; self.mo = mo; self.d = d; self.h = h; self.mi = mi }
    init(_ t: Int) {
        let day = Int((Double(t) / 1440).rounded(.down)), r = t - day * 1440; h = r / 60; mi = r % 60
        let z = day + 730425, era = z / 146097, e = z % 146097, a = (e - e / 1460 + e / 36524 - e / 146096) / 365, q = e - (365 * a + a / 4 - a / 100), m = (5 * q + 2) / 153
        d = q - (153 * m + 2) / 5 + 1; mo = m < 10 ? m + 3 : m - 9; y = a + era * 400 + (mo <= 2 ? 1 : 0)
    }
    static func day(_ y: Int, _ mo: Int, _ d: Int) -> Int {
        let y = mo <= 2 ? y - 1 : y, era = y / 400, a = y % 400, q = (153 * (mo > 2 ? mo - 3 : mo + 9) + 2) / 5 + d - 1
        return era * 146097 + a * 365 + a / 4 - a / 100 + q - 730425
    }
    static func month(_ y: Int, _ m: Int) -> Int { [31, y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][m - 1] }
    var t: Int { Self.day(y, mo, d) * 1440 + h * 60 + mi }
    var days: Int { Self.day(y, mo, d) }
    var week: Int { (days + 5) % 7 + 1 }                    // lunedì 1 … domenica 7
    var ofYear: Int { days - Self.day(y, 1, 1) + 1 }
}

/// Un codice orario: che cosa può trasmettere in ogni secondo, dato il minuto.
struct TimeStation {
    enum Kind { case ampl, phase, tones }
    var name: String, kind: Kind
    var low: Float                                         // ampiezza che resta nei tratti abbassati
    var sym: [[Range<Int>]]                                // per simbolo, i tratti abbassati (centesimi di secondo)
    var summer = false, byDay = false, now = false                      // ha l'ora legale; la data è il giorno dell'anno; si nomina il minuto in corso
    var code: (_ t: Int, _ dst: Bool, _ strict: Bool) -> [UInt8]   // 60 maschere di simboli ammessi; 0 = qualsiasi cosa. `strict` falso: senza parità né dati ridondanti
    var zone: (Bool) -> String

    static func bcd(_ v: Int) -> Int { v / 100 << 8 | (v / 10 % 10) << 4 | v % 10 }
    private static func odd(_ v: Int) -> Int { v.nonzeroBitCount & 1 }

    /// DCF77 e TDF hanno la stessa data, dal secondo 17 in poi; si annuncia il minuto che viene.
    private static func central(_ t: Int, _ dst: Bool, _ strict: Bool, french: Bool) -> [UInt8] {
        let c = Civil(t + 1); var m = [UInt8](repeating: 3, count: 60)
        func put(_ at: Int, _ n: Int, _ v: Int) { for i in 0..<n { m[at + i] = v >> i & 1 == 1 ? 2 : 1 } }
        m[0] = 1; m[59] = 4; put(20, 1, 1); put(17, 2, dst ? 1 : 2)
        let mi = bcd(c.mi), h = bcd(c.h), d = bcd(c.d), mo = bcd(c.mo), y = bcd(c.y % 100), date = d | c.week << 6 | mo << 9 | y << 14
        put(21, 7, mi); put(29, 6, h); put(36, 6, d); put(45, 5, mo); put(50, 8, y)
        if strict { put(28, 1, odd(mi)); put(35, 1, odd(h)); put(42, 3, c.week); put(58, 1, odd(date)) }
        if french {
            put(7, 6, 0); put(19, 1, 0)
            if strict { put(3, 4, (mi.nonzeroBitCount + odd(mi) + h.nonzeroBitCount + odd(h) + date.nonzeroBitCount + odd(date)) / 2) }
        }
        return m
    }
    static let all: [TimeStation] = {
        let cet = { (s: Bool) in s ? "CEST" : "CET" }
        func msb(_ m: inout [UInt8], _ at: Int, _ n: Int, _ v: Int, _ one: UInt8 = 2, _ zero: UInt8 = 1) { for i in 0..<n { m[at + i] = v >> (n - 1 - i) & 1 == 1 ? one : zero } }
        return [
            TimeStation(name: "DCF77", kind: .ampl, low: 0.15, sym: [[0..<10], [0..<20], []], summer: true, code: { central($0, $1, $2, french: false) }, zone: cet),
            TimeStation(name: "TDF", kind: .phase, low: 1, sym: [[], [], []], summer: true, code: { central($0, $1, $2, french: true) }, zone: cet),
            // simboli: A + 2B, poi il segno del minuto
            TimeStation(name: "MSF", kind: .ampl, low: 0, sym: [[0..<10], [0..<20], [0..<10, 20..<30], [0..<30], [0..<50]], summer: true, code: { t, dst, strict in
                let c = Civil(t + 1); var m = [UInt8](repeating: 1, count: 60); m[0] = 16
                for i in 1...16 { m[i] = 5 }
                let y = bcd(c.y % 100), md = bcd(c.mo) << 6 | bcd(c.d), hm = bcd(c.h) << 7 | bcd(c.mi)
                msb(&m, 17, 8, y); msb(&m, 25, 11, md); msb(&m, 39, 13, hm)
                if strict { msb(&m, 36, 3, c.week % 7) } else { for i in 36...38 { m[i] = 3 } }
                m[53] = 10
                for (i, v) in [y, md, c.week % 7, hm].enumerated() { m[54 + i] = strict ? (odd(v) == 0 ? 8 : 2) : 10 }
                m[58] = dst ? 8 : 2; return m
            }, zone: { $0 ? "BST" : "GMT" }),
            TimeStation(name: "WWVB", kind: .ampl, low: 0.14, sym: [[0..<20], [0..<50], [0..<80]], byDay: true, now: true, code: { t, _, strict in
                let c = Civil(t); var m = [UInt8](repeating: 1, count: 60)
                msb(&m, 1, 8, (c.mi / 10) << 5 | c.mi % 10); msb(&m, 12, 7, (c.h / 10) << 5 | c.h % 10)
                let n = c.ofYear; msb(&m, 22, 12, (n / 100) << 10 | (n / 10 % 10) << 5 | n % 10)
                for i in [36, 37, 38, 40, 41, 42, 43, 56, 57, 58] { m[i] = 3 }
                msb(&m, 45, 9, (c.y / 10 % 10) << 5 | c.y % 10); m[55] = strict ? (Civil.month(c.y, 2) == 29 ? 2 : 1) : 3
                for i in [0, 9, 19, 29, 39, 49, 59] { m[i] = 4 }
                return m
            }, zone: { _ in "UTC" }),
            TimeStation(name: "JJY", kind: .ampl, low: 0.1, sym: [[80..<100], [50..<100], [20..<100]], byDay: true, now: true, code: { t, _, strict in
                let c = Civil(t); var m = [UInt8](repeating: 1, count: 60); let n = c.ofYear
                msb(&m, 1, 8, (c.mi / 10) << 5 | c.mi % 10); msb(&m, 12, 7, (c.h / 10) << 5 | c.h % 10)
                msb(&m, 22, 12, (n / 100) << 10 | (n / 10 % 10) << 5 | n % 10)
                m[36] = strict ? (odd(bcd(c.h)) == 1 ? 2 : 1) : 3; m[37] = strict ? (odd(bcd(c.mi)) == 1 ? 2 : 1) : 3; m[38] = 3; m[40] = 3
                msb(&m, 41, 8, bcd(c.y % 100))
                if strict { msb(&m, 50, 3, c.week % 7) } else { for i in 50...52 { m[i] = 3 } }
                m[53] = 3; m[54] = 3
                // ai minuti 15 e 45 al posto dell'anno c'è il nominativo in Morse, poi lo stato del servizio
                if c.mi % 30 == 15 { for i in 40...48 { m[i] = 0 }; for i in 50...55 { m[i] = 3 } }
                for i in [0, 9, 19, 29, 39, 49, 59] { m[i] = 4 }
                return m
            }, zone: { _ in "JST" }),
            // WWV e WWVH, onde corte: il codice è sulla nota a 100 Hz, non sulla portante. Bit dal meno pesante; al secondo 0 la nota manca
            // (Wikipedia, «WWV», tabella del codice; stessi posti nel decodificatore 36 di NTP)
            TimeStation(name: "WWV", kind: .ampl, low: 0.178, sym: [[0..<3, 20..<100], [0..<3, 50..<100], [0..<3, 80..<100]], byDay: true, now: true, code: { t, _, _ in
                let c = Civil(t), n = c.ofYear; var m = [UInt8](repeating: 1, count: 60)
                func lsb(_ at: Int, _ n: Int, _ v: Int) { for i in 0..<n { m[at + i] = v >> i & 1 == 1 ? 2 : 1 } }
                lsb(4, 4, c.y % 10); lsb(10, 4, c.mi % 10); lsb(15, 3, c.mi / 10); lsb(20, 4, c.h % 10); lsb(25, 2, c.h / 10)
                lsb(30, 4, n % 10); lsb(35, 4, n / 10 % 10); lsb(40, 2, n / 100); lsb(51, 4, c.y / 10 % 10)
                for i in [2, 3, 50, 55, 56, 57, 58] { m[i] = 3 }          // ora legale, secondo intercalare, DUT1
                for i in [9, 19, 29, 39, 49, 59] { m[i] = 4 }; m[0] = 0
                return m
            }, zone: { _ in "UTC" }),
            // tre volte al minuto; due bit al secondo
            TimeStation(name: "BPC", kind: .ampl, low: 0.32, sym: [[0..<10], [0..<20], [0..<30], [0..<40], []], now: true, code: { t, _, strict in
                let c = Civil(t); var m = [UInt8](repeating: 1, count: 60)
                for f in 0..<3 {
                    let w = c.week, h = c.h % 12, y = c.y % 100
                    var v = [4, f, 0, h >> 2, h & 3, c.mi >> 4, c.mi >> 2 & 3, c.mi & 3, w >> 2, w & 3, c.h / 12 * 2, c.d >> 4, c.d >> 2 & 3, c.d & 3, c.mo >> 2, c.mo & 3, y >> 4 & 3, y >> 2 & 3, y & 3, (y >> 6) << 1]
                    v[10] |= v[1...9].reduce(0) { $0 + $1.nonzeroBitCount } & 1; v[19] |= v[11...18].reduce(0) { $0 + $1.nonzeroBitCount } & 1
                    for i in 0..<20 { m[20 * f + i] = 1 << UInt8(v[i]) }
                    if !strict { m[20 * f + 8] = 3; m[20 * f + 9] = 15; m[20 * f + 10] = c.h >= 12 ? 12 : 3; m[20 * f + 19] = y >= 64 ? 12 : 3 }
                }
                return m
            }, zone: { _ in "CST (UTC+8)" }),
            // simboli: bit 1 + 2 · bit 2, più 4 nell'ultimo secondo del minuto
            TimeStation(name: "RBU", kind: .tones, low: 1, sym: [[], [], [], [], [], []], code: { t, _, strict in
                let c = Civil(t + 1); var a = [Int](repeating: 0, count: 60), b = a          // 2 = libero
                func put(_ v: inout [Int], _ at: Int, _ n: Int, _ x: Int) { for i in 0..<n { v[at + i] = x >> (n - 1 - i) & 1 } }
                a[0] = 1; b[0] = 1; for i in Array(3...7) + Array(11...15) { a[i] = 2 }; for i in 1...16 { b[i] = 2 }
                put(&a, 18, 6, 0b000011)                                      // tre ore avanti sull'UTC
                let y = bcd(c.y % 100), mo = bcd(c.mo), d = bcd(c.d), h = bcd(c.h), mi = bcd(c.mi), j = (51544 + c.days) % 10000, tjd = bcd(j / 100) << 8 | bcd(j % 100)
                put(&a, 25, 8, y); put(&a, 33, 5, mo); put(&a, 41, 6, d); put(&a, 47, 6, h); put(&a, 53, 7, mi)
                if strict {
                    put(&a, 38, 3, c.week); put(&b, 18, 16, tjd)
                    for (i, v) in [tjd >> 8, tjd & 255].enumerated() { b[49 + i] = odd(v) }
                    for (i, v) in [3, y, mo << 3 | c.week, d, h, mi].enumerated() { b[53 + i] = odd(v) }
                } else { for i in 38...40 { a[i] = 2 }; for i in Array(18...33) + [49, 50] + Array(53...58) { b[i] = 2 } }
                return (0..<60).map { i in var m: UInt8 = 0; for s in 0..<4 where (a[i] == 2 || a[i] == s & 1) && (b[i] == 2 || b[i] == s >> 1) { m |= 1 << UInt8(s) }; return i == 59 ? m << 4 : m }
            }, zone: { _ in "MSK (UTC+3)" })]
    }()
    /// WWV si cerca solo dove può stare la sua nota: altrove si confonderebbe con JJY, che ha impulsi quasi uguali.
    static let wwv = all.firstIndex { $0.name == "WWV" }!
    /// Ciò che non dipende dall'ora: serve a trovare l'inizio del minuto e a riconoscere la stazione.
    static let fixed: [[UInt8]] = all.map { s in
        var m = [UInt8](repeating: 0, count: 60), free = [Bool](repeating: false, count: 60)
        for k in 0..<700 { for (i, v) in s.code(9_000_000 + k * 7919 * 13, k & 1 == 1, true).enumerated() { m[i] |= v; if v == 0 { free[i] = true } } }
        for i in 0..<60 where free[i] { m[i] = 0 }
        return m
    }
}

/// Codici orari a portante: DCF77, MSF, TDF, WWVB, JJY, BPC, RBU.
/// La frequenza non si conosce: si prova ogni portante ferma e decide la struttura del codice.
/// Per ogni secondo si calcola quanto è verosimile ciascun simbolo; l'ora è quella che spiega meglio tutti i secondi in memoria.
final class TimeCodes {
    struct Found { var sure = true; var station: Int, f: Double, tick: Double, first: Int, fit: Double, ll: [[Float]] }   // `tick`: istante del secondo 0 di `ll`; `first`: posto nel minuto di quel secondo
    struct Told { var t: Int, dst: Bool, margin: Float, notes: [String], at: Double }
    static let hop = 80
    private var tried: [(f: Double, at: Double)] = [], locks: [(f: Double, station: Int, last: Double, told: Double)] = [], maybe: [Double] = [], count = 0, sidebands: [Double] = []

    /// `now`: istante in cui finisce `history`. Costa qualche centesimo di secondo solo se c'è una portante da provare.
    func push(_ psd: Psd, now: Double, history: (Double) -> [Float]) -> (hits: [Hit], reads: [Reading]) {
        guard now >= 24 else { return ([], []) }
        var hits: [Hit] = [], out: [Reading] = [], x: [Float] = []
        tried.removeAll { now - $0.at > (now < 90 ? 11 : 45) }; locks.removeAll { now - $0.last > 60 }
        var todo = locks.map(\.f), fresh = 0; let before = maybe
        todo += maybe.filter { m in !todo.contains { abs($0 - m) < 9 } }; maybe = []
        for k in (psd.bin(120)..<psd.bin(3500)).filter({ psd.p[$0] > 3.5 * psd.floor[$0] && psd.p[$0] >= psd.p[$0 - 1] && psd.p[$0] > psd.p[$0 + 1] }).sorted(by: { psd.p[$0] > psd.p[$1] }).prefix(24) where fresh < 2 {
            let f = Double(k) * psd.hz; if locks.contains(where: { abs($0.f - f) < 340 && TimeStation.all[$0.station].kind == .tones }) { continue }     // le note dell'RBU, ai lati della portante
            if todo.contains(where: { abs($0 - f) < 9 }) || tried.contains(where: { abs($0.f - f) < 5 }) { continue }
            // intorno non ci devono essere note più forti della portante
            guard Double(psd.p[k]) > 2 * max(psd.avg(f - 40, f - 12), psd.avg(f + 12, f + 40)) else { continue }
            todo.append(f); tried.append((f, now)); fresh += 1
        }
        // La nota di WWV: a 100 Hz se la radio è sulla portante, altrimenti ai due lati della portante, che è molto più forte
        func top(_ f: Double) -> Float { let i = psd.bin(f); return i < 1 || i + 1 >= psd.p.count ? 0 : max(psd.p[i - 1], psd.p[i], psd.p[i + 1]) }
        func alone(_ f: Double) -> Bool { Double(top(f)) > 4 * max(psd.avg(f - 45, f - 20), psd.avg(f + 20, f + 45)) }
        var notes: [(f: Double, carrier: Double)] = alone(100) ? [(100, 0)] : []
        if let k = (psd.bin(350)..<psd.bin(3000)).max(by: { psd.p[$0] < psd.p[$1] }) {
            let c = Double(k) * psd.hz, a = top(c - 100), b = top(c + 100)
            if psd.p[k] > 6 * max(a, b), max(a, b) < 5 * min(a, b), alone(c - 100), alone(c + 100) { notes.append((c + 100, c)) }
        }
        notes = notes.filter { n in !locks.contains { $0.station == TimeStation.wwv && abs($0.f - n.f) < 9 } && !tried.contains { abs($0.f - n.f) < 5 && $0.at < now } }
        sidebands = Array((sidebands + notes.map(\.f)).suffix(8))
        for n in notes { if !before.contains(where: { abs($0 - n.f) < 9 }) { todo.removeAll { abs($0 - n.f) < 9 }; todo.append(n.f) }; tried.append((n.f, now)) }
        func note(_ f: Double) -> Bool { f < 118 || notes.contains { $0.f == f } || sidebands.contains { abs($0 - f) < 9 } }
        // l'altro lato della stessa nota e la portante che la porta non sono un'altra stazione
        for n in locks.filter({ $0.station == TimeStation.wwv }).map(\.f) where n > 118 { todo.removeAll { f in !locks.contains { $0.f == f && $0.station != TimeStation.wwv } && (abs(f - n + 200) < 9 || abs(f - n + 100) < 9) } }
        // WWV per prima: dove c'è lei le sue note di 440, 500 e 600 Hz, che tacciono a tempo di secondo, passerebbero per un altro codice
        var here = false; todo = todo.filter(note) + todo.filter { !note($0) }
        for f0 in todo {
            if x.isEmpty { x = history(150) }
            let lock = locks.firstIndex { $0.f == f0 }
            if here, !note(f0) { continue }
            guard let r = Self.find(x, f0, psd, only: lock.map { locks[$0].station } ?? (note(f0) ? TimeStation.wwv : nil), again: before.contains(f0)) else { continue }
            // le note dell'RBU, a 100 e 312,5 Hz da una portante più forte, si accendono e si spengono a tempo di secondo
            func line(_ f: Double) -> Float { let i = psd.bin(f); return f < 150 || f > 3500 ? 0 : max(psd.p[i - 1], psd.p[i], psd.p[i + 1]) }
            let wwv = r.station == TimeStation.wwv; if wwv { here = true }
            if !wwv, TimeStation.all[r.station].kind == .ampl, [-312.5, -100, 100, 312.5].contains(where: { line(r.f + $0) > 2 * line(r.f) }) || Self.shifted(x, r.f, psd) { continue }
            let s = TimeStation.all[r.station], end = now - Double(x.count) / FS
            var h = Hit(mode: s.name, lo: r.f - 10, hi: r.f + 10, certainty: lock.map { locks[$0].told > 0 } == true ? .verified : .probable, score: 2, detail: "codice orario"); h.snr = psd.snr(r.f - 6, r.f + 6)      // certo quando se n'è letta l'ora
            guard h.snr > -27 else { continue }
            if wwv {      // si mostra dov'è la stazione: la portante, o i battiti se la portante è a zero
                let c = r.f < 118 ? 0 : r.f - 100, t = Self.ticks(x, r, c); h.mode = t > 1.4 ? "WWVH" : "WWV"
                if r.ll.count >= 30 { h.certainty = .verified }      // nessun altro mette questo codice su una nota a 100 Hz
                h.lo = c == 0 ? (t > 1.4 ? 1140 : 940) : c - 110; h.hi = h.lo + (c == 0 ? 120 : 220)
            }
            if !locks.contains(where: { abs($0.f - r.f) < 340 && TimeStation.all[$0.station].kind == .tones && $0.f != f0 }) { hits.append(h) }
            guard r.sure else { if lock == nil { maybe.append(r.f) }; continue }
            if let i = lock { locks[i].last = now; locks[i].f = r.f } else { locks.append((r.f, r.station, now, -1)) }
            let me = locks.firstIndex { $0.f == r.f }!
            // si legge quando un minuto si è appena chiuso
            let close = !r.sure ? nil : r.ll.indices.last { (r.first + $0) % 60 == 59 }
            guard let c = close, c >= 57 else { continue }
            let at = end + r.tick + Double(c + 1); guard at - locks[me].told > 30, let a = Self.time(r, upTo: c) else { continue }
            locks[me].told = at; count += 1
            let v = Civil(a.t)
            var g = Reading(id: 31_000_000 + count, mode: h.mode, start: at, freq: wwv ? h.center : r.f, snr: h.snr.isFinite ? Int(h.snr.rounded()) : nil, text: String(format: "%04d-%02d-%02d %02d:%02d ", v.y, v.mo, v.d, v.h, v.mi) + s.zone(a.dst), from: nil, to: nil, grid: nil)
            g.detail = a.notes.joined(separator: ", "); out.append(g)
        }
        return (hits, out)
    }

    /// Forza dei battiti a 1200 Hz (WWVH, Hawaii) rispetto a quelli a 1000 (WWV, Colorado).
    private static func ticks(_ x: [Float], _ r: Found, _ c: Double) -> Float {
        let L = 40, w = [Float](repeating: 1 / Float(L), count: L)
        let e = [1000.0, 1200].map { d -> Float in
            let f = c + d < 3500 ? c + d : c - d, b = baseband(x, f, w, step: 40).map(\.mag2); var v: [Float] = []
            for k in 0..<r.ll.count { let i = Int((r.tick + Double(k)) * 200); let q = (i - 2..<i + 4).filter { b.indices.contains($0) }.map { b[$0] }.max(); if let q { v.append(q) } }
            return v.isEmpty ? 0 : v.median
        }
        return e[1] / max(e[0], 1e-20)
    }

    // MARK: Verosimiglianze
    /// Una riga di `ll` per secondo: per ogni simbolo, quanti nat meglio della portante non modulata.
    static func find(_ x: [Float], _ f0: Double, _ psd: Psd, only: Int?, again: Bool = false) -> Found? {
        let w = hann(2 * hop), g = 1 / w.reduce(0, +)
        var b = baseband(x, f0, w.map { $0 * g }, step: hop); guard b.count > 2300 else { return nil }
        // scarto di frequenza: la fase su un quarto di secondo non risente della modulazione
        var f = f0
        for lag in [3, 25] {
            var z = C(); for i in 0..<b.count - lag { z = z + b[i + lag] * b[i].conj }
            let d = Double(atan2(z.im, z.re)) / Double(lag); f += d * 100 / (2 * .pi)
            for i in b.indices { let a = d * Double(i); b[i] = b[i] * C(re: Float(cos(a)), im: Float(-sin(a))) }
        }
        let all = TimeStation.all, q = all.indices.compactMap { (only == nil ? $0 != TimeStation.wwv : only == $0) ? align(b, x, f, $0, psd, again) : nil }
        // note e fase non si imitano per caso; i codici d'ampiezza invece si somigliano, e vince quello che spiega più energia
        for k in [TimeStation.Kind.tones, .phase] { if let r = q.first(where: { all[$0.found.station].kind == k }) { return r.good ? r.found : nil } }
        guard let r = q.max(by: { $0.energy < $1.energy }), r.good, let noise = q.map(\.noise).min(),
              !q.contains(where: { $0.found.station != r.found.station && $0.energy > r.energy - 7 * noise }) else { return nil }
        return r.found
    }
    /// Una delle due note di una telescrivente: quando questa tace, un'altra lì vicino suona. Nel testo ripetuto di DDH47 passava per JJY.
    private static func shifted(_ x: [Float], _ f: Double, _ psd: Psd) -> Bool {
        let w = hann(2 * hop), g = 1 / w.reduce(0, +), v = w.map { $0 * g }, y = Array(x.suffix(Int(20 * FS))), k = psd.bin(f)
        func env(_ f: Double) -> [Float] { let e = baseband(y, f, v, step: hop).map(\.mag), m = e.reduce(0, +) / Float(max(1, e.count)); return e.map { $0 - m } }
        var used: [Double] = [], a: [Float] = []
        for j in (psd.bin(max(150, f - 500))...psd.bin(min(3500, f + 500))).filter({ psd.p[$0] > 0.12 * psd.p[k] && psd.p[$0] > 5 * psd.floor[$0] }).sorted(by: { psd.p[$0] > psd.p[$1] }) where used.count < 4 {
            let q = Double(j) * psd.hz; if abs(q - f) < 45 || used.contains(where: { abs($0 - q) < 25 }) { continue }
            used.append(q); if a.isEmpty { a = env(f) }; let b = env(q)
            var ab: Float = 0, aa = ab, bb = ab; for i in 0..<min(a.count, b.count) { ab += a[i] * b[i]; aa += a[i] * a[i]; bb += b[i] * b[i] }
            if ab < -0.35 * (aa * bb).squareRoot() { return true }
        }
        return false
    }
    private static func align(_ b: [C], _ x: [Float], _ f: Double, _ si: Int, _ psd: Psd, _ again: Bool) -> (found: Found, energy: Float, noise: Float, good: Bool)? {
        let s = TimeStation.all[si], n = b.count
        var gain: (_ at: Int) -> [Float]                // energia spiegata da ogni simbolo in più della portante ferma
        var noise: Float = 1, width = 100
        let ns = s.sym.count
        switch s.kind {
        case .ampl:
            var re = [Double](repeating: 0, count: n + 1), im = re, pw = re
            for i in 0..<n { re[i + 1] = re[i] + Double(b[i].re); im[i + 1] = im[i] + Double(b[i].im); pw[i + 1] = pw[i] + Double(b[i].mag2) }
            let k = 1 - Double(s.low), len = s.sym.map { Double($0.reduce(0) { $0 + $1.count }) }, e = len.map { 100 - $0 * (1 - Double(s.low) * Double(s.low)) }
            gain = { p in
                let tr = re[p + 100] - re[p], ti = im[p + 100] - im[p], flat = (tr * tr + ti * ti) / 100
                var o = [Float](repeating: 0, count: ns + 1); o[ns] = Float(pw[p + 100] - pw[p] - flat)
                for j in 0..<ns { var a = tr, c = ti; for r in s.sym[j] { a -= k * (re[p + r.upperBound] - re[p + r.lowerBound]); c -= k * (im[p + r.upperBound] - im[p + r.lowerBound]) }; o[j] = Float((a * a + c * c) / e[j] - flat) }
                return o
            }
        case .phase:
            width = 30
            // un radiante su in 25 ms, giù in 50, a zero in 25; due volte per l'uno
            func ramp(_ ms: Double) -> Double { ms < 0 || ms > 100 ? 0 : ms < 25 ? ms / 25 : ms < 75 ? 2 - ms / 25 : ms / 25 - 4 }
            func shape(_ j: Int) -> [C] { (0..<30).map { i in
                var z = (0.0, 0.0); for q in -4...4 { let t = Double(i - 9) * 10 + Double(q) * 2, a = (j < 2 ? ramp(t) : 0) + (j == 1 ? ramp(t - 100) : 0), v = Double(5 - abs(q)); z.0 += v * cos(a); z.1 += v * sin(a) }
                return C(re: Float(z.0 / 25), im: Float(z.1 / 25))
            } }
            let t = (0..<3).map(shape), e = t.map { $0.reduce(0) { $0 + $1.mag2 } }
            gain = { p in
                let q = p - 9; guard q >= 0, q + 30 <= n else { return [0, 0, 0, 1] }
                var o = [Float](repeating: 0, count: 4), all: Float = 0; for i in 0..<30 { all += b[q + i].mag2 }
                for j in 0..<3 { var z = C(); for i in 0..<30 { z = z + b[q + i] * t[j][i].conj }; o[j] = z.mag2 / e[j] }
                let flat = o[2]; for j in 0..<3 { o[j] -= flat }; o[3] = all - flat; return o
            }
        case .tones:
            // le note a 100 e 312,5 Hz devono emergere ai due lati della portante
            guard f > 420, f < 3100, [100, 312.5].allSatisfy({ d in [f - d, f + d].allSatisfy { psd.avg($0 - 8, $0 + 8) > 2 * Double(psd.floor[psd.bin($0)]) } }) else { return nil }
            // un disturbo a pettine ha righe anche a 200 Hz, l'RBU quasi niente
            func side(_ d: Double) -> Double { [f - d, f + d].reduce(0) { $0 + max(0, psd.avg($1 - 8, $1 + 8) - Double(psd.floor[psd.bin($1)])) } }
            guard side(200) < 0.15 * side(100) else { return nil }
            let w = [Float](repeating: 1 / 640, count: 640), t = [-312.5, 312.5, -100, 100].map { baseband(x, f + $0, w, step: hop).map(\.mag2) }, m = t[0].count
            let one = (0..<m).map { t[0][$0] + t[1][$0] }, zero = (0..<m).map { t[2][$0] + t[3][$0] }
            // `b` ha una finestra di 160 campioni, queste di 640: il centro dello stesso indice cade 30 ms dopo
            gain = { p in
                func d(_ slot: Int) -> Float { let i = p + 1 + 10 * slot; return i < m ? one[i] - zero[i] : 0 }
                let base = d(9) - d(2) - d(3) - d(4) - d(5) - d(6), end = d(7) + d(8)
                var o = [Float](repeating: 0, count: 7); let tot = (0..<10).reduce(Float(0)) { let i = p + 1 + 10 * $1; return $0 + (i < m ? one[i] + zero[i] : 0) }
                for j in 0..<6 { o[j] = base + (j & 1 == 1 ? d(0) : -d(0)) + (j & 2 == 2 ? d(1) : -d(1)) + (j > 3 ? end : -end) }
                o[6] = tot; return o
            }
        }
        // inizio del secondo: quello che spiega di più negli ultimi 65 s
        let from = max(10, n - 6600), secs = (n - from - 110) / 100; guard secs >= 20 else { return nil }
        func total(_ p: Int) -> (Float, Float) { var a: Float = 0, r: Float = 0; for k in 0..<secs { let g = gain(from + p + 100 * k); let m = g[0..<ns].max()!; a += m; r += g[ns] - m }; return (a, r) }
        var top: (g: Float, r: Float, p: Int) = (-1, 1, 0)
        for p in stride(from: 0, to: 100, by: 2) { let t = total(p); if t.0 > top.g { top = (t.0, t.1, p) } }
        for p in [top.p - 1, top.p + 1] where p >= 0 && p < 100 { let t = total(p); if t.0 > top.g { top = (t.0, t.1, p) } }
        noise = max(top.r / Float(secs * width), 1e-20)
        // troppo poco guadagno: rumore, o una portante e basta
        let each = top.g / noise / Float(secs)
        guard each > (s.kind == .tones ? 12 : 2.5) else { return nil }
        if s.kind == .tones { noise = max(top.r, 0.02 * top.g) / Float(secs * 10) }
        var start = (from + top.p) % 100; if start < 10 { start += 100 }
        var ll: [[Float]] = []
        for a in stride(from: start, through: n - 101, by: 100) { ll.append(gain(a)[0..<ns].map { $0 / noise }) }
        // se nell'audio c'è stato un buco, prima il secondo cominciava altrove: si tiene solo il tratto che va d'accordo con la fine
        var cut = 0
        for a in stride(from: ll.count - 15, through: 0, by: -15) {
            let at = start + 100 * a, here = ll[a..<a + 15].reduce(Float(0)) { $0 + $1.max()! }; var other: Float = 0
            for q in stride(from: at - 50, to: at + 50, by: 4) where q >= 10 && q + 1600 < n { var t: Float = 0; for k in 0..<15 { t += gain(q + 100 * k)[0..<ns].max()! / noise }; other = max(other, t) }
            if other > 1.25 * here + 12 { cut = a + 15; break }
        }
        if cut > 0 { ll.removeFirst(min(cut, ll.count)) }
        guard ll.count >= 20 else { return nil }
        // posto nel minuto
        let fix = TimeStation.fixed[si]; var rank: [(Float, Int)] = []
        // un codice che ammette più simboli segue meglio anche il rumore: ogni libertà si paga
        let cost = (0...8).map { Float(log(Double(max(1, $0)))) }
        for m in 0..<60 { var t: Float = 0; for (i, l) in ll.enumerated() { let q = fix[(m + i) % 60]; t += pick(l, q) - cost[q == 0 ? ns : q.nonzeroBitCount] }; rank.append((t, m)) }
        rank.sort { $0.0 > $1.0 }
        let ideal = ll.reduce(Float(0)) { $0 + $1.max()! }, miss = ideal - ll.enumerated().reduce(Float(0)) { $0 + pick($1.element, fix[(rank[0].1 + $1.offset) % 60]) }
        // quasi ogni secondo deve stare in ciò che il codice permette
        var good = each > 3.5 && miss < 0.04 * ideal + 0.3 * Float(ll.count)
        let hard = ll.enumerated().filter { i, l in let q = fix[(rank[0].1 + i) % 60]; return q == 0 || q >> UInt8(l.indices.max { l[$0] < l[$1] }!) & 1 == 1 }.count
        if Double(hard) < 0.8 * Double(ll.count) { good = false }
        // ciò che il codice non spiega dev'essere il rumore che c'è attorno: in UVB-76, scambiato per WWVB, era tre volte tanto
        let loose = Double(hard) < (again ? 0.85 : 0.9) *      // il secondo riscontro sullo stesso posto può essere un po' peggiore
            Double(ll.count)
        if s.kind == .ampl, loose {
            let last = b.suffix(6000), power = last.reduce(Float(0)) { $0 + $1.mag2 } / Float(last.count), k = psd.bin(f)
            if top.r / Float(secs * 100) > (0.2 + 1.2 * psd.floor[k] / max(psd.p[k], 1e-20) * Float(50 / psd.hz)) * power { good = false }
        }
        // la portante deve calare davvero quanto prescrive il codice: l'RBU, che la modula appena, da debole passava per DCF77
        if s.kind == .ampl {
            var hi = 0.0, lo = 0.0
            for (k, l) in ll.enumerated() {
                let p = start + 100 * (cut + k), j = l.indices.max { l[$0] < l[$1] }!; guard p + 100 <= n else { break }
                var a = C(), c = C(), na = 0.0, nc = 0.0
                for i in 0..<100 { if s.sym[j].contains(where: { $0.contains(i) }) { c = c + b[p + i]; nc += 1 } else { a = a + b[p + i]; na += 1 } }
                guard nc > 0, na > 0, a.mag > 0 else { continue }
                hi += Double(a.mag) / na * nc; lo += Double((c * a.conj).re / a.mag)
            }
            if lo > (0.5 * Double(s.low) + 0.4) * hi { good = false }
        }
        // devono comparire simboli diversi: un impulso uguale ogni secondo non è un codice
        var seen = [Int](repeating: 0, count: ns); for l in ll { seen[l.indices.max { l[$0] < l[$1] }!] += 1 }
        if s.kind == .tones ? seen[1...].reduce(0, +) < max(4, ll.count / 8) : seen.filter({ $0 > ll.count / 12 }).count < 2 { good = false }
        let tick = (Double(start + 100 * cut) * Double(hop) + Double(hop)) / FS
        // se più posti nel minuto vanno ugualmente bene si sa la stazione ma non ancora l'ora
        let lead = rank[0].0 - rank[1].0
        // in mezzo minuto anche il Morse di un radiofaro può somigliare a un codice
        if ll.count < 45, loose { good = false }
        // la portante c'è per buona parte di ogni secondo; toni a caso danno solo impulsi, e la quota ferma è quasi nulla
        if s.kind == .ampl {
            let last = b.suffix(6000), power = max(1e-20, last.reduce(Float(0)) { $0 + $1.mag2 } / Float(last.count)), rest = top.r / Float(secs * 100) / power, mod = each * rest / 100
            if 1 - rest - mod < 0.6 * mod { good = false }
        }
        return (Found(sure: lead > 6, station: si, f: f, tick: tick, first: rank[0].1, fit: Double(miss / ideal), ll: ll), rank[0].0 * noise, noise, good)
    }
    /// Il migliore fra i simboli ammessi. Dove il codice non dice nulla non c'è né premio né castigo.
    @inline(__always) private static func pick(_ l: [Float], _ m: UInt8) -> Float {
        if m == 0 { return l.max()! }
        var v = -Float.infinity; for j in l.indices where m >> UInt8(j) & 1 == 1 && l[j] > v { v = l[j] }; return v
    }

    // MARK: Ora
    /// L'ora del minuto che comincia dopo il secondo `upTo`.
    static func time(_ r: Found, upTo c: Int) -> Told? {
        let s = TimeStation.all[r.station], ll = r.ll
        /// `t`: minuto a cui appartiene il secondo `c`
        func score(_ t: Int, _ dst: Bool, _ strict: Bool) -> Float {
            var sum: Float = 0, k = 0
            while true {
                let zero = c - 59 - 60 * k; if zero + 59 < 0 { break }
                let m = s.code(t - k, dst, strict); for i in max(0, -zero)..<60 { sum += pick(ll[zero + i], m[i]) }
                k += 1
            }
            // anche il minuto appena cominciato conta
            if c + 1 < ll.count { let m = s.code(t + 1, dst, strict); for i in c + 1..<min(ll.count, c + 61) { sum += pick(ll[i], m[i - c - 1]) } }
            return sum
        }
        var v = Civil(2026, 7, 15, 12, 30), dst = false
        typealias Move = (Int) -> Civil?
        func moves(_ v: Civil) -> [(Int, Move)] {
            var a: [(Int, Move)] = []
            // l'anno per primo: ai minuti 15 e 45 JJY non lo manda, e con un anno sbagliato quei minuti sembrerebbero i migliori
            a.append((100, { i in
                if s.byDay { let u = Civil((Civil.day(2000 + i, 1, 1) + v.ofYear - 1) * 1440 + v.h * 60 + v.mi); return u.y == 2000 + i ? u : nil }
                var u = v; u.y = 2000 + i; return u
            }))
            // ora e minuto insieme: al cambio d'ora, uno alla volta, ci si ferma su un minuto sbagliato
            a.append((1440, { var u = v; u.h = $0 / 60; u.mi = $0 % 60; return u }))
            if s.byDay { a.append((366, { let y = Civil.day(v.y, 1, 1) + $0, u = Civil(y * 1440 + v.h * 60 + v.mi); return u.y == v.y ? u : nil })) }
            else { a.append((31, { var u = v; u.d = $0 + 1; return u })); a.append((12, { var u = v; u.mo = $0 + 1; return u })) }
            return a
        }
        // la ricerca lavora sul minuto che il codice nomina: quello in corso o quello che viene
        let lead = s.now ? 0 : 1
        func value(_ u: Civil, _ d: Bool, _ strict: Bool) -> Float { score(u.t - lead, d, strict) }
        // giorni che non esistono (31 aprile) scivolano al mese dopo: per la ricerca sciolta si parte da un mese lungo
        var tops: [[Int]] = []
        for round in 0..<3 {
            tops = []
            for k in 0..<moves(v).count {
                let (n, f) = moves(v)[k]; var q: [(Float, Int)] = []
                for i in 0..<n { if let u = f(i) { q.append((value(u, dst, false), i)) } }
                q.sort { $0.0 > $1.0 }; v = f(q[0].1)!; tops.append(q.enumerated().filter { $0.offset < 3 || $0.offset < 30 && $0.element.0 > q[0].0 - 12 }.map { $0.element.1 })
            }
            if s.summer { dst = value(v, true, false) > value(v, false, false) }
            if round > 0, !s.byDay, v.d > Civil.month(v.y, v.mo) { v.d = 28 }
        }
        // con parità, giorno della settimana e somme: fra i candidati migliori deve vincerne uno solo
        var best: (Float, Int, Bool) = (-.infinity, 0, false), next = -Float.infinity
        func walk(_ v: Civil, _ k: Int) {
            if k == tops.count {
                if v.d > Civil.month(v.y, v.mo) { return }
                for d in s.summer ? [false, true] : [false] { let g = value(v, d, true); if g > best.0 { if v.t != best.1 || d != best.2 { next = best.0 }; best = (g, v.t, d) } else if v.t != best.1 || d != best.2 { next = max(next, g) } }
                return
            }
            let f = moves(v)[k].1; for i in tops[k] { if let u = f(i) { walk(u, k + 1) } }
        }
        walk(v, 0)
        let ideal = ll.reduce(Float(0)) { $0 + $1.max()! }, margin = best.0 - next
        // JJY non protegge la data con la parità
        guard margin > (s.name == "JJY" ? 15 : 12), ideal - best.0 < 0.02 * ideal + 0.15 * Float(ll.count) else { return nil }
        // avvisi: bit che non dipendono dall'ora
        let zero = c - 59
        func on(_ i: Int, _ yes: UInt8, _ no: UInt8) -> Bool { zero + i >= 0 && pick(ll[zero + i], yes) > pick(ll[zero + i], no) + 6 }
        var notes: [String] = []
        if s.summer { notes.append(best.2 ? "ora legale" : "ora solare") }
        switch s.name {
        case "DCF77": if on(15, 2, 1) { notes.append("anomalia al trasmettitore") }; if on(16, 2, 1) { notes.append("cambio d'ora alla fine dell'ora") }; if on(19, 2, 1) { notes.append("secondo intercalare alla fine dell'ora") }
        case "TDF": if on(13, 2, 1) { notes.append("domani festivo") }; if on(14, 2, 1) { notes.append("oggi festivo") }; if on(16, 2, 1) { notes.append("cambio d'ora alla fine dell'ora") }; if on(1, 2, 1) || on(2, 2, 1) { notes.append("secondo intercalare alla fine dell'ora") }
        case "MSF": if on(53, 8, 2) { notes.append("cambio d'ora entro un'ora") }
        case "WWVB":
            let a = on(57, 2, 1), b = on(58, 2, 1); notes.append(a && b ? "ora legale negli USA" : a ? "oggi negli USA comincia l'ora legale" : b ? "oggi negli USA finisce l'ora legale" : "ora solare negli USA")
            if on(56, 2, 1) { notes.append("secondo intercalare a fine mese") }
        case "WWV":
            let a = on(2, 2, 1), b = on(55, 2, 1); notes.append(a && b ? "ora legale negli USA" : b ? "oggi negli USA comincia l'ora legale" : a ? "oggi negli USA finisce l'ora legale" : "ora solare negli USA")
            if zero + 58 >= 0, zero + 50 >= 0 { let v = (0..<3).reduce(0) { $0 + (on(56 + $1, 2, 1) ? 1 << $1 : 0) }; notes.append("DUT1 " + (v == 0 ? "" : on(50, 2, 1) ? "+" : "-") + "0.\(v) s") }
            if on(3, 2, 1) { notes.append("secondo intercalare a fine mese") }
        case "JJY": if Civil(best.1).mi % 30 != 15, on(53, 2, 1) { notes.append("secondo intercalare a fine mese") }
        default: break
        }
        return Told(t: best.1 + 1 - lead, dst: best.2, margin: margin, notes: notes, at: 0)
    }
}


