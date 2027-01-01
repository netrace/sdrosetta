import Foundation
@testable import ModeCore

/// Signals in quantity for the trial of a neural network (#32), one from each seed, and what today's recogniser says of them:
/// `--export FOLDER --start SEED --count N --talkers FOLDER [--seconds 15] [--minutes M] [--judge] [--hard]`.
/// Writes `START.ulaw`, all the signals one after the other at 8 kHz, 8 bits (sign and logarithm, µ = 255), and `START.csv`, one line each.
/// `--hard` is for the exam: down to -18 dB, and one in three with a fading faster (3 Hz) and longer (5 ms) than any that is learnt.
/// The voices are wav files made beforehand by a speech program: the bench has no voice of its own.
/// One signal at a time, because the generators share the text `quotes`: to use more processors, start more programs with other seeds.
enum Research {
    /// What the network has to name; then come twice "other" (modes that the app knows and the network must leave alone), once "nothing" and once "voice".
    static let modes = ["CW", "PSK31", "RTTY", "SITOR-B", "FT8", "FT4", "Olivia", "MFSK16", "Meteofax", "STANAG 4285", "HFDL"], kinds = modes.count + 4
    nonisolated(unsafe) static var voices: [[Float]] = []
    static let others = ["DSC", "Packet 300", "PSK63", "QPSK31", "JS8 normale", "JT65", "Contestia 8/250", "Contestia 16/500", "MFSK32", "DominoEX 11", "SSTV Martin M1", "SSTV Scottie S1", "Feld Hell", "ALE 2G", "MIL-188-110A"]
    static let words = "THE AND FOR YOU HERE WITH NAME RIG ANT WX TEMP RAIN SUN WIND SEA GALE WARNING NORTH SOUTH EAST WEST REPORT SIGNAL GOOD THANKS FINE COPY TODAY NIGHT TOWER VERTICAL DIPOLE LOOP WATTS POWER METER RADIO STATION SHIP PORT LIGHT BUOY FROM UNTIL HPA ROUGH MODERATE FORECAST AREA".split(separator: " ").map(String.init)

    static func text(_ r: inout RNG, _ n: Int) -> String {
        var t = ""
        while t.count < n {
            if r.i(4) > 0 { t += words[r.i(words.count)] + " "; continue }
            for _ in 0..<2 + r.i(4) { t.append(Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")[r.i(36)]) }; t += " "
        }
        return t
    }
    /// Centre of a signal `bw` wide that stays whole in the filter.
    static func place(_ r: inout RNG, _ bw: Double) -> Double { 420 + bw / 2 + (1960 - bw) * r.u() }
    static func long(_ sec: Double, _ make: () -> [Float]) -> [Float] { var x: [Float] = []; while Double(x.count) < sec * fs { let y = make(); if y.isEmpty { break }; x += y }; return x }

    static func signal(_ k: Int, _ sec: Double, _ cases: [Case], _ r: inout RNG) -> (x: [Float], label: String, detail: String, fixed: Double) {
        quotes = text(&r, 500)
        func known(_ n: String, _ r: inout RNG) -> [Float] { let c = cases.first { $0.name == n }!; var q = r; let x = long(sec) { c.make(&q) }; r = q; return x }
        guard k < modes.count else {
            if k < modes.count + 2 { let n = others[r.i(others.count)]; return (known(n, &r), "other", n, 0) }
            if k == modes.count + 2 { return junk(sec, &r) }
            return (talk(sec, &r), "voice", "", 200)      // out of tune by up to 200 Hz, as single sideband often is
        }
        let m = modes[k]
        switch m {
        case "CW": let w = 10 + 25 * r.u(); return (cw(place(&r, 120), w, sec, &r), m, "\(Int(w)) WPM", 0)
        case "PSK31": return (psk(place(&r, 62), 31.25, sec, mode: 0, &r), m, "", 0)
        case "RTTY": let (b, s) = [(45.45, 170.0), (45.45, 170), (50, 450), (75, 170)][r.i(4)]; return (rtty(place(&r, s + 80), b, s, sec, inv: r.i(2) == 1, &r), m, "\(Int(b))/\(Int(s))", 0)
        case "SITOR-B":      // as `navtex`, with a text that changes
            let inv = Dictionary(uniqueKeysWithValues: Fsk.ccir.map { ($0.value, $0.key) }), t = Array(quotes.filter { $0 == " " || $0.isLetter }).map { inv[$0] ?? 0x5C }
            var c: [Int] = [], i = 0; while Double(c.count) * 0.07 < sec { c.append(t[i % t.count]); c.append(i >= 2 ? t[(i - 2) % t.count] : 0x0F); i += 1 }
            return (bitsFsk(c.flatMap { v in (0..<7).map { v >> $0 & 1 == 1 } }, 100, place(&r, 280), 170), m, "", 0)
        case "FT8", "FT4": let n = r.i(2) == 0 ? 1 : 2 + r.i(14); return (ft(m == "FT4", n, sec, &r), m, "\(n) stations", 0)
        case "Olivia": let (n, bw) = [(8, 250.0), (16, 500), (32, 1000), (8, 500)][r.i(4)]; return (olivia(place(&r, bw), n, bw, sec, contestia: false, &r), m, "\(n)/\(Int(bw))", 0)
        case "MFSK16": let f = place(&r, 316), t = String(quotes.prefix(200)); return (long(sec) { ChatTx.wave("MFSK16", ChatTx.make("MFSK16", t), center: f) }, m, "", 0)
        case "Meteofax": return (fax(sec, &r), m, "", 150)
        case "STANAG 4285": let p = r.i(10), rate = Double(StanagReader.plans[p].rate), f = 1500 + 600 * r.u()      // the first 11 s fill the interleaver
            return (Array(StanagProbe.make((0..<Int((sec + 13) * rate)).map { _ in UInt8(r.i(2)) }, plan: p, fc: f).dropFirst(88000)), m, "plan \(p)", 0)
        default: return (known("HFDL", &r), m, "", 200)
        }
    }
    /// Real codewords, so that today's recogniser can check them; one station in every slot, or many that take turns.
    static func ft(_ four: Bool, _ n: Int, _ sec: Double, _ r: inout RNG) -> [Float] {
        let sym = four ? 384 : 1280, slot = four ? 7.5 : 15.0, phase = slot * r.u(); var x = [Float](repeating: 0, count: Int(sec * fs))
        for _ in 0..<n {
            let f = 420 + 1850 * r.u(), turn = r.i(2), a = n == 1 ? Float(1) : Float(pow(10, -1.2 * r.u())), late = 0.5 * r.u()
            for s in 0..<Int(sec / slot) + 2 where n == 1 || s % 2 == turn {
                let t = "\(s % 2 == 0 ? "CQ" : callPool[r.i(8)]) \(callPool[r.i(8)]) \(gridPool[r.i(6)])", b = FtText.pack(t)!
                let c = FtCode.encode(four ? (0..<77).map { b[$0] ^ FtCode.mask4[$0] } : b), w = FtDecoder.wave(FtCode.tones(c, ft4: four), sym: sym, f: f, space: fs / Double(sym), bt: four ? 1 : 2).cos
                let at = Int((Double(s) * slot - phase + late) * fs); for i in w.indices where at + i >= 0 && at + i < x.count { x[at + i] += a * w[i] }
            }
        }
        return x
    }
    static func talk(_ sec: Double, _ r: inout RNG) -> [Float] {
        var x: [Float] = []; let v = level(voices[r.i(voices.count)]); var at = r.i(v.count)
        while Double(x.count) < sec * fs {
            let n = Int((1.5 + 5 * r.u()) * fs); x += (0..<n).map { v[(at + $0) % v.count] }; at += n
            x += [Float](repeating: 0, count: Int((0.1 + 1.2 * r.u()) * fs))
        }
        return x
    }
    static func junk(_ sec: Double, _ r: inout RNG) -> (x: [Float], label: String, detail: String, fixed: Double) {
        let n = Int(sec * fs), what = ["noise", "noise", "carriers", "bursts", "random tones", "random FSK", "pulses"][r.i(7)]; var x: [Float] = []
        switch what {
        case "carriers": let w = (0..<1 + r.i(3)).map { _ in 2 * Double.pi * place(&r, 10) / fs }; x = (0..<n).map { k in Float(w.reduce(0.0) { $0 + sin($1 * Double(k)) }) }
        case "bursts":
            x = [Float](repeating: 0, count: n); let f = 2 * Double.pi * place(&r, 400) / fs, k0 = 0.02 + 0.1 * r.u(); var k = 0
            while k < n { let on = Int(1600 + 8000 * r.u()); var a = 0.0, b = 0.0
                for i in k..<min(n, k + on) { a += (r.g() - a) * k0; b += (r.g() - b) * k0; x[i] = Float(a * cos(f * Double(i)) - b * sin(f * Double(i))) }
                k += on + Int(2400 + 16000 * r.u()) }
        case "random tones": x = fsk((0..<Int(sec * 12)).map { _ -> (Double, Double) in (420 + 1900 * r.u(), 0.03 + 0.2 * r.u()) })
        case "random FSK": let b = [110.0, 134.5, 150, 200][r.i(4)], s = 200 + 500 * r.u(); x = bitsFsk((0..<Int(sec * b)).map { _ in r.i(2) == 1 }, b, place(&r, s + 200), s)
        case "pulses": let p = 160 + r.i(640), d = 16 + r.i(60), f = place(&r, 800), sw = 800 * r.u(); x = (0..<n).map { k in let j = k % p; guard j < d else { return 0 }; let t = Double(j) / fs; return Float(sin(2 * Double.pi * (f * t + sw * t * t * 50))) }
        default: x = [Float](repeating: 0, count: n)
        }
        return (x, "nothing", what, 0)
    }
    /// Two paths that fade each on its own, a shift and a slow drift of the tuning. `spread` 0: one path, no fading.
    static func sky(_ s: [Float], spread: Double, delay: Int, shift: Double, drift: Double, _ r: inout RNG) -> [Float] {
        if spread == 0 && shift == 0 && drift == 0 { return s }
        let n = s.count, h = (0..<32).map { k -> Float in let j = Double(2 * k + 1); return Float(2 / (.pi * j) * (0.54 + 0.46 * cos(.pi * j / 64))) }
        var q = [Float](repeating: 0, count: n)
        for i in 0..<n { var v: Float = 0; for k in 0..<32 { let j = 2 * k + 1; if i >= j { v += h[k] * s[i - j] }; if i + j < n { v -= h[k] * s[i + j] } }; q[i] = v }
        func path(_ r: inout RNG) -> [(Double, Double)] {
            let w = (0..<8).map { _ in (2 * Double.pi * spread / 2 * r.g(), 2 * Double.pi * r.u()) }
            return (0..<n / 80 + 2).map { i in let t = Double(i) / 100; return w.reduce((0.0, 0.0)) { ($0.0 + cos($1.0 * t + $1.1) / 4, $0.1 + sin($1.0 * t + $1.1) / 4) } }
        }
        let a = spread > 0 ? path(&r) : [], b = spread > 0 ? path(&r) : []
        return (0..<n).map { i in
            var re = Double(s[i]), im = Double(q[i])
            if spread > 0 {
                let j = i / 80, u = Double(i % 80) / 80, o = max(0, i - delay), x = re, y = im, x2 = Double(s[o]), y2 = Double(q[o])
                let gr = a[j].0 * (1 - u) + a[j + 1].0 * u, gi = a[j].1 * (1 - u) + a[j + 1].1 * u, kr = b[j].0 * (1 - u) + b[j + 1].0 * u, ki = b[j].1 * (1 - u) + b[j + 1].1 * u
                re = x * gr - y * gi + x2 * kr - y2 * ki; im = x * gi + y * gr + x2 * ki + y2 * kr
            }
            let t = Double(i) / fs, p = 2 * Double.pi * (shift * t + drift * t * t / 2); return Float(re * cos(p) - im * sin(p))
        }
    }
    static func level(_ x: [Float]) -> [Float] { let e = (x.reduce(0.0) { $0 + Double($1 * $1) } / Double(max(1, x.count))).squareRoot(); return e > 0 ? x.map { Float(Double($0) / e) } : x }
    static func pack(_ x: Float) -> UInt8 { let a = min(1, abs(Double(x)) * 2), y = Int((127 * log(1 + 255 * a) / log(256.0)).rounded()); return UInt8(bitPattern: Int8(x < 0 ? -y : y)) }
    static func unpack(_ b: UInt8) -> Float { let v = Double(Int8(bitPattern: b)) / 127; return Float((pow(256, abs(v)) - 1) / 255 / 2 * (v < 0 ? -1 : 1)) }
    static func names(_ x: [Float]) -> String { Set(run(x, fs).filter { $0.hit.certainty > .described }.map { $0.hit.mode }).sorted().joined(separator: ";") }

    static func export(_ dir: String, _ cases: [Case]) {
        let start = Int(opt("--start") ?? "0")!, count = Int(opt("--count") ?? "28")!, sec = Double(opt("--seconds") ?? "15")!, end = opt("--minutes").flatMap(Double.init).map { Date().addingTimeInterval($0 * 60) }
        let judge = args.contains("--judge"), n = Int(sec * fs), t0 = Date()
        let hard = args.contains("--hard")
        let folder = opt("--talkers") ?? "", files = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".wav") }.sorted()
        voices = files.compactMap { load(folder + "/" + $0) }.map { to8k($0.0, $0.1) }.filter { $0.count > Int(5 * fs) }
        if voices.isEmpty { print("no voices: --talkers FOLDER"); exit(1) }
        try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let u = URL(fileURLWithPath: dir); var sound = Data(), table = "seed,label,detail,db,spread,delay_ms,shift,drift,low,high,impulses,carrier,neighbour,neighbour_db,app_15s,app_all\n", made = 0
        for seed in start..<start + count {
            if let e = end, Date() > e { break }
            var r = RNG(s: hash("research") &+ UInt64(seed)); for _ in 0..<4 { _ = r.next() }      // seeds in a row start far apart
            let s = signal(seed % kinds, sec + 4, cases, &r), db = hard ? (-180 + Double(r.i(331))) / 10 : (-150 + Double(r.i(301))) / 10
            var spread = r.i(2) == 0 ? 0 : 0.1 * pow(20, r.u()), delay = r.i(33); if hard, r.i(3) == 0 { spread = 3; delay = 40 }
            let shift = s.fixed * (2 * r.u() - 1), drift = r.i(3) == 0 ? 0.6 * r.u() - 0.3 : 0
            let low = 100 + 250 * r.u(), high = 2450 + 700 * r.u(), impulses = r.i(5) == 0 ? 3.0 : 0, carrier = r.i(8) == 0
            var x = sky(s.x, spread: spread, delay: delay, shift: shift, drift: drift, &r); let at = r.i(Int(3.5 * fs))
            x = level(Array((x + [Float](repeating: 0, count: max(0, at + n - x.count)))[at..<at + n]))
            var near = "", nearDb = 0.0
            if r.i(5) == 0, s.label != "nothing" { let o = signal(modes.count, sec, cases, &r); near = o.detail; nearDb = 6 + 14 * r.u(); let g = Float(pow(10, -nearDb / 20)), y = level(Array(o.x.prefix(n))); for i in y.indices { x[i] += g * y[i] } }
            let b = channel(x, pre: 0, total: sec, Chan(snr: db, fade: false, impulses: impulses, filter: (low, high), carrier: carrier), &r).map(pack)
            sound.append(contentsOf: b)
            var app = ["", ""]; if judge { let y = b.map(unpack); app = [names(Array(y.prefix(Int(15 * fs)))), sec > 15 ? names(y) : ""] }      // exactly what the network will see
            func f(_ v: Double) -> String { String(format: "%.3f", v) }
            table += ([String(seed), s.label, s.detail, f(db), f(spread), f(Double(delay) / 8), f(shift), f(drift), f(low), f(high), f(impulses), carrier ? "1" : "0", near, f(nearDb)] + app).joined(separator: ",") + "\n"; made += 1
        }
        try! sound.write(to: u.appendingPathComponent("\(start).ulaw")); try! Data(table.utf8).write(to: u.appendingPathComponent("\(start).csv"))
        let t = Date().timeIntervalSince(t0); print(String(format: "%d signals of %.0f s in %.1f s: %.1f a minute, %d bytes each", made, sec, t, Double(made) * 60 / t, n))
    }
}
