import Foundation
@testable import ModeCore

// Test signals for Packet, SELCAL and time signals.

/// Complete AX.25 frame: addresses with SSID (`*` = already repeated), UI, CRC, stuffing, NRZI.
func ax25(_ from: String, _ to: String, _ via: [String], _ info: [UInt8], flags: Int = 40) -> [Bool] {
    var by: [UInt8] = []; let all = [to, from] + via
    for (i, a) in all.enumerated() {
        let p = a.replacingOccurrences(of: "*", with: "").split(separator: "-")
        by += (p[0] + "      ").prefix(6).utf8.map { $0 << 1 }
        var s: UInt8 = 0x60; if a.hasSuffix("*") { s |= 0x80 }; if p.count > 1 { s |= UInt8(p[1])! << 1 }; if i == all.count - 1 { s |= 1 }
        by.append(s)
    }
    by += [0x03, 0xF0] + info; let c = Fsk.crc(by[...]); by += [UInt8(c & 255), UInt8(c >> 8)]
    let flag = [false, true, true, true, true, true, true, false]; var bits: [Bool] = [], ones = 0
    for _ in 0..<flags { bits += flag }
    for v in by { for j in 0..<8 { let b = v >> j & 1 == 1; bits.append(b); if b { ones += 1; if ones == 5 { bits.append(false); ones = 0 } } else { ones = 0 } } }
    for _ in 0..<3 { bits += flag }
    var l = true; return bits.map { if !$0 { l.toggle() }; return l }
}
func afsk1200(_ b: [Bool]) -> [Float] { fsk(b.map { ($0 ? 1200 : 2200, 1 / 1200.0) }) }

func selcalWave(_ code: String) -> [Float] {
    let p = code.split(separator: "-").map { $0.map { c in SelcalDecoder.tones.first { $0.name == c }!.hz } }
    func pulse(_ f: [Double]) -> [Float] { (0..<8000).map { k -> Float in var v = 0.0; for h in f { v += sin(2 * Double.pi * h * Double(k) / fs) }; return Float(v) } }
    return pulse(p[0]) + [Float](repeating: 0, count: 1600) + pulse(p[1])
}
/// One minute of CHU from second 25 to 43: 0.3 s tone at 1000 Hz and code in seconds 31-39.
func chuWave(day: Int, h: Int, m: Int, year: Int) -> [Float] {
    func burst(_ d: [Int], _ inv: Bool) -> [(Double, Double)] {
        var by = stride(from: 0, to: 10, by: 2).map { d[$0] | d[$0 + 1] << 4 }; by += by.map { inv ? $0 ^ 255 : $0 }
        var o: [(Double, Double)] = []
        for v in by { o.append((2025, 1 / 300.0)); for k in 0..<8 { o.append((v >> k & 1 == 1 ? 2225 : 2025, 1 / 300.0)) }; o.append((2225, 2 / 300.0)) }
        return o
    }
    func dig(_ n: Int, _ k: Int) -> [Int] { var a: [Int] = [], v = n; for _ in 0..<k { a.insert(v % 10, at: 0); v /= 10 }; return a }
    var o: [Float] = []
    for s in 25...43 {
        var x: [Float]
        if (31...39).contains(s) {
            x = fsk([(1000, 0.01), (2225, 0.1233)] + (s == 31 ? burst([0, 1] + dig(year, 4) + [3, 7, 0, 0], true) : burst([6] + dig(day, 3) + dig(h, 2) + dig(m, 2) + dig(s, 2), false)) + [(2225, 0.01)])
        } else { x = fsk([(1000, s == 29 ? 0.001 : 0.3)]) }
        o += x + [Float](repeating: 0, count: 8000 - x.count)
    }
    return o
}
/// Ticks: `ms` of tone at `f` every second, on top of an optional steady tone.
func ticksWave(_ f: Double, _ ms: Double, _ dur: Double, hum: Double) -> [Float] {
    (0..<Int(dur * fs)).map { k -> Float in
        let t = Double(k % 8000); var v = 0.0
        if t < ms * 8 { v = sin(2 * Double.pi * f * t / fs) }
        if hum > 0, t < 7920, t > 280 { v += 0.5 * sin(2 * Double.pi * hum * Double(k) / fs) }
        return Float(v)
    }
}

let aprsExamples: [(String, String)] = [("CQ CQ DE IK4MRT BBS BOLOGNA", "APRS"), ("!4531.20N/00911.40E-Milano 73", "APRS"), ("=/5L!!<*e7>7P[ test", "APRS"), (">Net Control Center", "APRS"), (":IZ2XYZ   :ciao come va{12", "APRS"), ("@092345z4903.50N/07201.75W_220/004g005t077r000p000P000h50b09900wRSW", "APRS")]
func utilitySample(_ mode: String, _ f: Double, _ r: inout RNG) -> (x: [Float], text: String, f: Double)? {
    switch mode {
    case "Packet 300", "Packet 1200":
        let (t, d) = aprsExamples[r.i(aprsExamples.count)], a = callPool[r.i(8)] + (r.i(2) == 0 ? "" : "-\(1 + r.i(15))"), via = [[], ["WIDE1-1"], ["IR2UFV-10*", "WIDE2-1"]][r.i(3)], info = Array(t.utf8)
        let b = ax25(a, d, via, info), c = 500 + 2200 * r.u()
        return (mode == "Packet 300" ? bitsFsk(b, 300, c, 200) : afsk1200(b), a + ">" + ([d] + via).joined(separator: ",") + ": " + Aprs.read(info, dest: d).text, mode == "Packet 300" ? c : 1700)
    case "SELCAL":
        var p = Array(0..<32); if r.i(2) == 0 { p = p.filter { $0 & 1 == 0 } }; p.shuffle(using: &r)
        let n = { (a: Int, b: Int) in [a, b].map { SelcalDecoder.tones[$0].name }.sorted { ($0.isNumber ? 1 : 0, $0) < ($1.isNumber ? 1 : 0, $1) }.map(String.init).joined() }, code = n(p[0], p[1]) + "-" + n(p[2], p[3])
        return (selcalWave(code), code, 1000)
    case "CHU":
        let g = 1 + r.i(365), h = r.i(24), m = r.i(60); var d = g, k = 0; let l = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]; while d > l[k] { d -= l[k]; k += 1 }
        return (chuWave(day: g, h: h, m: m, year: 2027), String(format: "CHU · 2027-%02d-%02d %02d:%02d:39 UTC · DUT1 +0.1 s · TAI-UTC 37 s", k + 1, d, h, m), 2125)
    default: return nil
    }
}
func utilityPush(_ mode: String) -> (([Float]) -> [Reading])? {
    var t = 0.0
    switch mode {
    case "Packet 300", "Packet 1200": let d = PacketDecoder(); return { t += Double($0.count) / fs; return d.push($0, now: t) }
    case "SELCAL": let d = SelcalDecoder(); return { t += Double($0.count) / fs; return d.push($0, now: t) }
    case "CHU": let d = ChuDecoder(); return { t += Double($0.count) / fs; return d.push($0, now: t).filter { $0.text.contains(":39 UTC") } }
    default: return nil
    }
}

/// `--utility`: examples from the specifications and sensitivity to ticks; `--rumore SECONDS`: false alarms of the new readers alone.
func utilityBench() {
    if args.contains("--utility") {
        func ok(_ n: String, _ v: Bool, _ s: Any = "") { print(v ? "ok " : "NO ", n, s) }
        // table 2-1 of the ASRI manual
        let hz = [312.6, 329.2, 346.7, 365.2, 384.6, 405.0, 426.6, 449.3, 473.2, 498.3, 524.8, 552.7, 582.1, 613.1, 645.7, 680.0, 716.1, 754.2, 794.3, 836.6, 881.0, 927.9, 977.2, 1029.2, 1083.9, 1141.6, 1202.3, 1266.2, 1333.5, 1404.4, 1479.1, 1557.8]
        ok("toni SELCAL", zip(hz, SelcalDecoder.tones).allSatisfy { abs($0 - $1.hz) < 0.1 } && String(SelcalDecoder.tones.map(\.name)) == "ATBUCVDWEXFYGZH1J2K3L4M5P6Q7R8S9")
        // examples from the APRS 1.0.1 specification
        func a(_ s: String, _ d: String = "APRS") -> String { let r = Aprs.read(Array(s.utf8), dest: d); return r.text + " | " + (r.grid ?? "-") + " | " + (r.to ?? "-") }
        func eq(_ s: String, _ w: String, _ d: String = "APRS") { let g = a(s, d); ok(s, g == w, g == w ? g : "\(g)  ATTESO  \(w)") }
        eq("!4903.50N/07201.75W-Test /A=001234", "49.0583°N 72.0292°W · 376 m · Test | FN39xb | -")
        eq("=/5L!!<*e7>7P[", "49.5000°N 72.7500°W · 67 km/h 88° | FN39om | -")
        eq("=/5L!!<*e7OS]S", "49.5000°N 72.7500°W · 3049 m | FN39om | -")
        eq("=/5L!!<*e7>{?!", "49.5000°N 72.7500°W · raggio 32 km | FN39om | -")
        eq("`(_fn\"Oj/", "33.4273°N 112.1290°W · 37 km/h 251° · Returning | DM33wk | -", "S32U6T".replacingOccurrences(of: "6", with: "V"))
        eq("`(_fn\"Oj/>\"4T}", "33.4273°N 112.1290°W · 37 km/h 251° · 61 m · Returning | DM33wk | -", "S32UVT")
        eq(">IO91SX/- My house", "My house | IO91sx | -"); eq(">092345zNet Control Center", "Net Control Center | - | -")
        eq(":WU2Z     :Testing{003", "→ WU2Z: Testing [003] | - | WU2Z"); eq(":KB2ICI-14:ack003", "→ KB2ICI-14: ack003 | - | KB2ICI-14")
        eq("_10090556c220s004g005t077r000p000P000h50b09900wRSW", "vento 220° 6 km/h, raffiche 8 · 25 °C · umidità 50% · 990.0 hPa · wRSW | - | -")
        eq("!4903.50N/07201.75W_220/004g005t077r000p000P000h50b.....wRSW", "49.0583°N 72.0292°W · vento 220° 6 km/h, raffiche 8 · 25 °C · umidità 50% · wRSW | FN39xb | -")
        eq("=/5L!!<*e7_7P[g005t077r000p000P000h50b09900wRSW", "49.5000°N 72.7500°W · vento 88° 67 km/h, raffiche 8 · 25 °C · umidità 50% · 990.0 hPa · wRSW | FN39om | -")
        eq(";LEADER   *092345z4903.50N/07201.75W>088/036", "[LEADER] 49.0583°N 72.0292°W · 67 km/h 88° | - | -")
        // real bursts published in the guide to NTP's CHU receiver (driver 7), bytes as they arrive from the line
        for (raw, b, w) in [("06851292930685129293", false, [6, 0, 5, 8, 2, 1, 2, 9, 3, 9]), ("1091891300ef6e76ecff", true, [0, 1, 1, 9, 9, 8, 3, 1, 0, 0])] {
            let h = Array(raw), by = stride(from: 0, to: 20, by: 2).map { Int(String(h[$0...$0 + 1]), radix: 16)! }
            let v: [Float] = by.flatMap { x -> [Float] in [-1] + (0..<8).map { x >> $0 & 1 == 1 ? 1 : -1 } + [1, 1] }
            let g = v.withUnsafeBufferPointer { ChuDecoder.frame($0, 0) }
            ok("CHU " + raw, g?.digits == w && g?.b == b && g?.errors == 0, g?.digits ?? [])
        }
        for (f, ms, h) in [(1000.0, 5.0, 600.0), (1200, 5, 0), (1000, 10, 0), (800, 100, 0), (1000, 300, 0)] {
            var t = "battiti \(Int(f)) Hz \(Int(ms)) ms:"
            for db in [0, -5, -10, -15, -20] {
                var good = 0
                for k in 0..<5 {
                    var r = RNG(s: UInt64(k * 31 + 7)); let clean = ticksWave(f, ms, 30, hum: h)
                    // SNR of the tone while it is on, in 2.5 kHz
                    let sg = (0.5 / pow(10, Double(db) / 10) * 4000 / 2500).squareRoot()
                    let x = clean.map { $0 + Float(sg * r.g()) }, d = TickFinder(); var hit = false
                    for i in stride(from: 0, to: x.count, by: 20000) { if d.push(Array(x[i..<min(x.count, i + 20000)])).contains(where: { abs($0.center - f) <= 100 }) { hit = true } }
                    if hit { good += 1 }
                }
                t += "  \(db) dB \(good)/5"
            }
            print(t)
        }
        // PD240 has one line per second, with a 20 ms sync
        var bad = 0
        for k in 0..<20 {
            var r = RNG(s: UInt64(k + 3)); let sg = [0.03, 0.2, 0.6][k % 3], x = sstv(1000, 20, 30, vis: nil, &r).map { $0 + Float(sg * r.g()) }, d = TickFinder()
            for i in stride(from: 0, to: x.count, by: 20000) { if !d.push(Array(x[i..<min(x.count, i + 20000)])).isEmpty { bad += 1 } }
        }
        ok("il PD240 non è un segnale orario", bad == 0, bad)
        exit(0)
    }
    if let s = opt("--rumore").flatMap(Double.init) {
        let l = NSLock(), n = 10; var t: [Double] = [0, 0, 0, 0]
        DispatchQueue.concurrentPerform(iterations: n) { i in
            var r = RNG(s: UInt64(i + 77)); let p = PacketDecoder(), c = SelcalDecoder(), u = ChuDecoder(), k = TickFinder()
            for j in 1...Int(s / 2.5) {
                let x = (0..<20000).map { _ in Float(0.1 * r.g()) }, now = Double(j) * 2.5; var a = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), e = [0.0, 0, 0, 0]
                func lap(_ q: Int) { let b = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); e[q] = Double(b - a) / 1e9; a = b }
                let f = p.push(x, now: now); lap(0); let g = c.push(x, now: now); lap(1); let h = u.push(x, now: now); lap(2); let o = k.push(x); lap(3)
                l.lock(); for q in 0..<4 { t[q] += e[q] }; for v in f + g + h { print("FALSO", line(v)) }; for v in o { print("FALSO", v.mode, v.center, v.score) }; l.unlock()
            }
        }
        print("rumore \(Int(s) * n) s; calcolo per secondo di audio:", zip(["Packet", "SELCAL", "CHU", "battiti"], t).map { String(format: "%@ %.1f ms", $0, $1 / s / Double(n) * 1000) }.joined(separator: ", ")); exit(0)
    }
}

/// Cases and traps for the general table.
func utilityCases() -> [Case] {
    var o: [Case] = []
    o.append(Case(name: "Packet 1200", want: ["Packet 1200"], len: 8) { r in utilitySample("Packet 1200", 0, &r)!.x })
    o.append(Case(name: "SELCAL", want: ["SELCAL"], len: 9) { r in utilitySample("SELCAL", 0, &r)!.x })
    o.append(Case(name: "CHU", want: ["Segnale orario"], len: 20) { r in utilitySample("CHU", 0, &r)!.x })
    o.append(Case(name: "WWV", want: ["Segnale orario"], len: 40) { r in ticksWave(1000, 5, 40, hum: 600) })
    o.append(Case(name: "RWM", want: ["Segnale orario"], len: 40) { r in ticksWave(600 + 100 * Double(r.i(12)), 100, 40, hum: 0) })
    return o
}
func utilityTraps() -> [Case] {
    var o: [Case] = []
    func add(_ n: String, _ f: @escaping (inout RNG) -> [Float]) { o.append(Case(name: n, want: [], len: 60, make: f)) }
    func two(_ a: Double, _ b: Double, _ n: Int) -> [Float] { (0..<n).map { k -> Float in let t = 2 * Double.pi * Double(k) / fs; return Float(sin(a * t) + sin(b * t)) } }
    // pairs of tones of the right duration but outside the table or out of time
    add("coppie fuori tempo") { r in var x: [Float] = []; while x.count < 440000 { let t = (0..<2).map { _ in SelcalDecoder.tones[r.i(32)].hz }; x += two(t[0], t[1] + 0.1, [2400, 4000, 14000, 20000][r.i(4)]) + [Float](repeating: 0, count: [400, 1600, 6000][r.i(3)]) }; return x }
    add("toni DTMF") { r in let a = [697.0, 770, 852, 941], b = [1209.0, 1336, 1477]; var x: [Float] = []; while x.count < 440000 { x += two(a[r.i(4)], b[r.i(3)], 8000) + [Float](repeating: 0, count: 1600) }; return x }
    add("fischio") { r in var p = 0.0, f = 900.0; return (0..<480000).map { k -> Float in if k % 80 == 0 { f = min(1500, max(400, f + 4 * r.g())) }; p += 2 * Double.pi * f / fs; return Float(sin(p)) } }
    add("spazzata 1/s") { r in let f0 = 300 + 200 * r.u(); return (0..<480000).map { k -> Float in let t = Double(k % 8000) / fs; return t < 0.1 ? Float(sin(2 * Double.pi * (f0 * t + 12000 * t * t))) : 0 } }
    add("scariche 1/s") { r in (0..<480000).map { $0 % 8000 < 40 ? Float(4 * r.g()) : 0 } }
    add("impulsi ogni 1,01 s") { r in (0..<480000).map { k -> Float in k % 8080 < 40 ? Float(sin(2 * Double.pi * 1000 * Double(k) / fs)) : 0 } }
    add("impulsi 2/s") { r in (0..<480000).map { k -> Float in k % 4000 < 40 ? Float(sin(2 * Double.pi * 1000 * Double(k) / fs)) : 0 } }
    return o
}
