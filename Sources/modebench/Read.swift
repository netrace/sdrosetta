import Foundation
@testable import ModeCore
import CWCore

/// Content reading: `--content FILE… [--images FOLDER] [--just MODE]` passes the files through the whole recogniser and prints what it delivers;
/// `--sens MODE [--low -34 --high -24 --step 2 --tries 20]` measures how many synthetic messages are read at each SNR.
func readBench() {
    Tune.on = args.contains("--measures"); if let w = opt("--weak").flatMap(Float.init) { Fst4Decoder.weak = w }
    forcedBench()                   // band and mode picked by hand, in GenForced.swift
    utilityBench()                  // Packet, SELCAL and time signals, in GenUtility.swift
    if args.contains("--content") {
        for p in args.dropFirst() where p.hasSuffix(".wav") {
            guard let (x, r) = load(p) else { continue }
            if let m = opt("--just") {          // a single decoder: seconds instead of minutes
                let q = Resampler(inRate: r); var y: [Float] = []; x.withUnsafeBufferPointer { q.process($0) { y.append($0) } }
                print("==", (p as NSString).lastPathComponent); for g in readOnly(m, y + [Float](repeating: 0, count: 56000)) { print("#\(g.id)", line(g)) }
                continue
            }
            print("==", (p as NSString).lastPathComponent); contents(x, r, (p as NSString).lastPathComponent)
        }
        exit(0)
    }
    freeDvBench()                   // digital voice, in GenFreeDv.swift
    lfBench()                       // below 500 kHz, in GenLf.swift
    modemBench()                    // MIL-110, 8-phase STANAG, PACTOR, SITOR-A: in GenModem.swift
    if let m = opt("--sens"), m == "SSTV" { sstvBench(); exit(0) }
    if args.contains("--calls") { callBench(); exit(0) }
    if args.contains("--codes") { codes(); exit(0) }
    if args.contains("--frequencies") { frequencies(); exit(0) }
    if args.contains("--navtex") { navtexBench(); exit(0) }
    if opt("--sens") == "MULTI" { if args.contains("--floor") { multiFloor() } else if let m = opt("--inside") { multiProbe(m, Double(opt("--low") ?? "0")!) } else { multiBench() }; exit(0) }
    if opt("--sens") == "CHAT" || args.contains("--tones") { chatBench(); exit(0) }
    if opt("--sens") == "OLIVIA" { oliviaBench(); exit(0) }
    if opt("--sens") == "METEOFAX" { faxBench(); exit(0) }
    if let m = opt("--sens") { sensitivity(m); exit(0) }
}
func line(_ r: Reading) -> String {
    String(format: "%7.1f s %@ %@ %4.0f Hz  ", r.start, r.mode, r.snr.map { String(format: "%+3d dB", $0) } ?? "  -   ", r.freq) + r.text.replacingOccurrences(of: "\n", with: "¶") + (r.power.map { "  [\($0) dBm]" } ?? "") + (r.detail.isEmpty ? "" : "  [\(r.detail)]") + (r.checked ? "" : " (incerto)") + (r.done ? "" : " …")
}
func contents(_ x: [Float], _ rate: Double, _ name: String) {
    let d = ModeDetector(sampleRate: rate)
    d.onRead = { print("#\($0.id)", line($0)) }
    var last: [Int: RadioImage] = [:], steps: [Int: Int] = [:]
    d.onImage = { last[$0.id] = $0; steps[$0.id, default: 0] += 1 }
    let y = x + [Float](repeating: 0, count: Int(8 * rate))
    for i in stride(from: 0, to: y.count, by: 4000) { d.process(Array(y[i..<min(y.count, i + 4000)])) }
    for i in last.values.sorted(by: { $0.id < $1.id }) {
        let n = (name as NSString).deletingPathExtension + "-\(i.id)." + (i.color ? "ppm" : "pgm")
        print(String(format: "%7.1f s ", i.start), i.mode, "\(i.width)x\(i.height), righe \(i.rows), in \(steps[i.id]!) passi", i.done ? "finita" : "in corso", opt("--images") == nil ? "" : "→ " + n)
        if let dir = opt("--images") { try! save(i, dir + "/" + n) }
    }
}
/// PPM or PGM, only the finished rows.
func save(_ i: RadioImage, _ p: String) throws {
    try (Data("P\(i.color ? 6 : 5) \(i.width) \(i.rows) 255\n".utf8) + Data(i.pixels.prefix(i.width * i.rows * (i.color ? 3 : 1)))).write(to: URL(fileURLWithPath: p))
}

let callPool = ["IK4MRT", "G4XYZ", "DL1HBC", "W3LPL", "EA5KLM", "I1DON", "9A2AB", "K1ABC"], gridPool = ["JN54", "IO91", "JO31", "FM19", "IM98", "JN45"]
/// A test message: the waveform and the expected text.
func sample(_ mode: String, _ r: inout RNG) -> (x: [Float], text: String, f: Double)? {
    let f = 500 + 2000 * r.u()
    switch mode {
    case "WSPR":
        let c = callPool[r.i(8)], g = gridPool[r.i(6)], p = [0, 3, 7, 10, 23, 30, 37, 40][r.i(8)], m = SyncMode.all.first { $0.name == "WSPR" }!
        return (tones(WsprDecoder.encode(c, g, p), m.sym, m.spacing, f), "\(c) \(g) \(p)", f)
    case "JT65", "JT9":
        let a = callPool[r.i(8)], b = callPool[r.i(8)], t = ["CQ \(a) \(gridPool[r.i(6)])", "\(b) \(a) -\(10 + r.i(20))", "\(b) \(a) R-\(10 + r.i(20))", "\(b) \(a) 73"][r.i(4)], m = SyncMode.all.first { $0.name == mode }!
        return (tones(mode == "JT9" ? JtDecoder.tones9(JtText.pack(t)) : JtDecoder.tones65(JtText.pack(t)), m.sym, m.spacing, f), t, f)
    case let m where m.hasPrefix("JS8"):
        let a = callPool[r.i(8)], b = ["IZ2XYZ", "OH8STN", "@ALLCALL"][r.i(3)], sym = SyncMode.all.first { $0.name == m }!.sym
        guard let b72 = Js8.encode(from: a, to: b, command: 18, text: "").first else { return nil }
        let one = Array(b72[0..<72]) + [0, 1, 1]
        return (FtDecoder.wave(Js8.tones(Js8Code.encode(one), m), sym: Int(sym * fs), f: f, space: 1 / sym, bt: 6).cos, "\(a): \(b) FB", f)
    case "ALE 2G":
        let a = ["ABC", "IK4MRT", "HQ1", "RAV3N"][r.i(4)], b = ["XYZ", "BASE22", "K1ABC", "NZ"][r.i(4)]
        func addr(_ k: Int, _ s: String) -> [(Int, String)] { let c = Array(s + "@@").prefix((s.count + 2) / 3 * 3); return stride(from: 0, to: c.count, by: 3).map { ($0 == 0 ? k : ($0 / 3) % 2 == 1 ? 0 : 7, String(c[$0..<$0 + 3])) } }
        let kind = r.i(3), w = kind == 0 ? (0..<4).flatMap { _ in addr(5, a) } : addr(2, b) + addr(2, b) + (kind == 1 ? [] : [(6, "CIA"), (0, "O A"), (7, " TE")]) + addr(5, a)
        let t = kind == 0 ? "SOUNDING \(a)" : "TO \(b) DE \(a)" + (kind == 1 ? "" : " · AMD: CIAO A TE")
        return (tones(AleBench.make(w), 1 / 125.0, 250, 750 + Double(r.i(60)) - 30), t, 1625)
    case "DSC":
        func pairs(_ s: String) -> [Int] { let a = Array(s); return stride(from: 0, to: a.count, by: 2).map { Int(String(a[$0...$0 + 1]))! } }
        let a = ["247123450", "211334560", "636015870"][r.i(3)], b = ["002470001", "002241022"][r.i(2)]
        let m = r.i(3) == 0 ? [112] + pairs(a + "0") + [106] + pairs("0432500915") + [14, 25, 109, 127]
            : [120] + pairs(b + "0") + [108] + pairs(a + "0") + [109, 126, 2, 18, 20, 2, 18, 20, 117]
        return (bitsFsk(Dsc.encode(m), 100, f, 170), Dsc.parse(m)!.text, f)
    default: return Wsjt.sample(mode, &r) ?? utilitySample(mode, f, &r) ?? callSample(mode, f, &r)
    }
}
/// Reads with the mode's decoder alone, in 2.5 s blocks as when live.
func readOnly(_ mode: String, _ x: [Float]) -> [Reading] {
    let push: ([Float]) -> [Reading]
    switch mode {
    case "TIME": return readTime(x).reads
    case "EFR":
        let d = EfrDecoder(), spec = Spec(Psd.n)
        return stride(from: 20000, through: x.count, by: 20000).flatMap { i -> [Reading] in let y = Array(x[max(0, i - 80000)..<i]); return d.push(y, Psd(y, spec), now: Double(i) / fs).reads }
    case "JT65", "JT9": let d = JtDecoder(mode); push = { d.push($0).read }
    case "WSPR": let d = WsprDecoder(); push = { d.push($0).read }
    case let m where m.hasPrefix("JS8"): let d = FtDecoder(m), t = Js8(); push = { d.frames($0).compactMap { t.add($0) } }
    case "DSC":
        let d = ModeDetector(sampleRate: fs); var o: [Reading] = []; d.onRead = { o.append($0) }
        for i in stride(from: 0, to: x.count, by: 4000) { d.process(Array(x[i..<min(x.count, i + 4000)])) }
        return o
    case "ALE 2G": let d = AleDecoder(); var t = 0.0; push = { t += Double($0.count) / fs; return d.push($0, now: t).filter { $0.done } }
    default: guard let p = Wsjt.reader(mode) ?? utilityPush(mode) ?? callReader(mode) else { return [] }; push = p
    }
    return stride(from: 0, to: x.count, by: 20000).flatMap { push(Array(x[$0..<min(x.count, $0 + 20000)])) }
}
func sensitivity(_ mode: String) {
    let range: [String: (Int, Int)] = ["WSPR": (-33, -25), "JT65": (-30, -18), "JT9": (-30, -18), "JS8 normale": (-26, -14), "JS8 veloce": (-24, -12), "JS8 turbo": (-20, -8), "JS8 lento": (-30, -18), "DSC": (-14, 0), "ALE 2G": (-8, 6), "Packet 300": (-6, 8), "Packet 1200": (0, 14), "SELCAL": (-14, 4), "CHU": (-8, 6), "Selcall HF": (-14, 0), "IBP": (-22, -8)].merging(Wsjt.ranges) { a, _ in a }
    let a = opt("--low").flatMap(Int.init) ?? range[mode]?.0 ?? -24, b = opt("--high").flatMap(Int.init) ?? range[mode]?.1 ?? -10
    let step = opt("--step").flatMap(Int.init) ?? 2, n = opt("--tries").flatMap(Int.init) ?? 20
    let fade = args.contains("--fading"), dbs = Array(stride(from: a, through: b, by: step)), l = NSLock(), t0 = Date()
    var ok = [Int: Int](), wrong = 0
    DispatchQueue.concurrentPerform(iterations: dbs.count * n) { i in
        let db = dbs[i / n]; var r = RNG(s: UInt64(i * 7919 + 13))
        guard let s = sample(mode, &r) else { return }
        let pre = 0.5 + 2 * r.u(), x = channel(s.x, pre: pre, total: Double(s.x.count) / fs + 7, Chan(snr: Double(db), fade: fade, filter: nil), &r)
        let got = readOnly(mode, x)
        l.lock(); defer { l.unlock() }
        if !got.contains(where: { $0.text == s.text }), args.contains("--missed") { print("PERSO", s.text, "a", Int(s.f), "dB", db, "seme", i * 7919 + 13) }
        if got.contains(where: { $0.text == s.text || $0.mode == "IBP" && $0.from == s.text }) { ok[db, default: 0] += 1 }
        for g in got where g.text != s.text && g.mode != "IBP" { wrong += 1; print("SBAGLIATO", line(g), "atteso", s.text, "a", Int(s.f), "dB", db, "dal", String(format: "%.1f", pre)) }
    }
    print(mode, dbs.map { "\($0) dB: \((ok[$0] ?? 0) * 100 / n)%" }.joined(separator: "  "), "sbagliati \(wrong)", String(format: "(%.0f s)", Date().timeIntervalSince(t0)))
}

/// Colour test picture: gradients, a circle, bars and slanted lines.
func testCard(_ w: Int, _ h: Int) -> [[Double]] {
    (0..<w * h).map { k in
        let x = Double(k % w) / Double(w), y = Double(k / w) / Double(h), d = hypot((x - 0.5) * 1.3, y - 0.5)
        if d < 0.25 { return [220, 60 + 300 * d, 40] }
        if y > 0.85 { return [x * 8, x * 4, x * 2].map { Int($0) % 2 == 0 ? 230.0 : 25 } }
        if abs((x + y).truncatingRemainder(dividingBy: 0.25) - 0.1) < 0.012 { return [10, 10, 10] }
        return [255 * x, 255 * y, 255 * (1 - x)]
    }
}
/// Whole transmission, with optional VIS code; `from` rows skipped at the top (image caught midway).
func sstvWave(_ m: SstvDecoder.Mode, _ img: [[Double]], vis: Bool, skip: Int = 0) -> [Float] {
    var q: [(Double, Double)] = []; let w = m.width
    if vis {
        let v = Picture.vis.first { $0.value == m.name }!.key
        q += [(1900, 0.3), (1200, 0.01), (1900, 0.3), (1200, 0.03)]
        for j in 0..<7 { q.append((v >> j & 1 == 1 ? 1100 : 1300, 0.03)) }
        q.append((v.nonzeroBitCount & 1 == 1 ? 1100 : 1300, 0.03)); q.append((1200, 0.03))
    }
    func f(_ v: Double) -> Double { 1500 + min(255, max(0, v)) * 800 / 255 }
    func tone(_ hz: Double, _ ms: Double) { q.append((hz, ms / 1000)) }
    func scan(_ n: Int, _ ms: Double, _ v: (Int) -> Double) { for i in 0..<n { tone(f(v(i)), ms / Double(n)) } }
    func px(_ r: Int, _ i: Int) -> [Double] { img[min(m.height - 1, r) * w + i] }
    func Y(_ p: [Double]) -> Double { 0.299 * p[0] + 0.587 * p[1] + 0.114 * p[2] }
    func RY(_ p: [Double]) -> Double { 128 + 0.713 * (p[0] - Y(p)) }
    func BY(_ p: [Double]) -> Double { 128 + 0.564 * (p[2] - Y(p)) }
    if case .gbr(true) = m.kind, skip == 0 { tone(1200, 9) }
    for r in stride(from: skip * m.perLine, to: m.height, by: m.perLine) {
        switch m.kind {
        case .gbr(false): tone(1200, 4.862); tone(1500, 0.572); for c in [1, 2, 0] { scan(w, m.scan) { px(r, $0)[c] }; tone(1500, 0.572) }
        case .gbr(true): tone(1500, 1.5); scan(w, m.scan) { px(r, $0)[1] }; tone(1500, 1.5); scan(w, m.scan) { px(r, $0)[2] }; tone(1200, 9); tone(1500, 1.5); scan(w, m.scan) { px(r, $0)[0] }
        case .robot36: tone(1200, 9); tone(1500, 3); scan(w, 88) { Y(px(r, $0)) }; tone(r % 2 == 0 ? 1500 : 2300, 4.5); tone(1900, 1.5); scan(160, 44) { let p = px(r, 2 * $0); return r % 2 == 0 ? RY(p) : BY(p) }
        case .robot72: tone(1200, 9); tone(1500, 3); scan(w, 138) { Y(px(r, $0)) }; tone(1500, 4.5); tone(1900, 1.5); scan(160, 69) { RY(px(r, 2 * $0)) }; tone(2300, 4.5); tone(1500, 1.5); scan(160, 69) { BY(px(r, 2 * $0)) }
        case .pd: tone(1200, 20); tone(1500, 2.08); scan(w, m.scan) { Y(px(r, $0)) }; scan(w, m.scan) { RY(px(r, $0)) }; scan(w, m.scan) { BY(px(r, $0)) }; scan(w, m.scan) { Y(px(r + 1, $0)) }
        }
    }
    return fsk(q)
}
/// For each mode: rows delivered over rows transmitted, average pixel error (0…255) and seconds of computation; with VIS, without, midway through the image.

func sstvBench() {
    let dbs = [20, 6, 0, -4], cases = SstvDecoder.modes.filter { opt("--only") == nil || $0.name == opt("--only") }.flatMap { m in (0..<6).map { (m, $0) } }
    var out = [String](repeating: "", count: cases.count); let l = NSLock()
    DispatchQueue.concurrentPerform(iterations: cases.count) { c in
        let (m, k) = cases[c], vis = k != 1, skip = k == 2 ? m.height / m.perLine / 3 : 0, card = testCard(m.width, m.height), d = SstvDecoder(), psdSpec = Spec(Psd.n)
        var r = RNG(s: UInt64(c + 5)), got: [Int: RadioImage] = [:], cpu: UInt64 = 0
        let s = sstvWave(m, card, vis: vis && skip == 0, skip: skip), db = k < 3 ? dbs[0] : dbs[k - 2]
        var x = channel(s, pre: 3, total: Double(s.count) / fs + 12, Chan(snr: Double(db), fade: false, filter: nil), &r)
        x += [Float](repeating: 0, count: 20000 - x.count % 20000)
        for i in stride(from: 20000, through: x.count, by: 20000) {
            let ten = Array(x[max(0, i - 80000)..<i]), h = Picture.vis(Array(ten.suffix(40000))).map { ($0.0, max(0, i - 40000) + $0.1) }
            let p = i < 48000 ? nil : Picture.find(ten, Psd(ten, psdSpec)).first { $0.mode.hasPrefix("SSTV") }.map { String($0.mode.dropFirst(5)) }
            let t = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for g in d.push(Array(x[(i - 20000)..<i]), now: i, history: { Array(x[max(0, i - 1_200_000)..<i]) }, period: p, header: h) { got[g.id] = g }
            cpu += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t
        }
        var t = got.isEmpty ? "niente" : ""
        for g in got.values.sorted(by: { $0.id < $1.id }) {
            // the image caught midway starts from the first row heard
            let off = skip * m.perLine; var e = 1e9
            for o in (skip == 0 ? [0, 1, 2] : [0, 1, 2]) where g.width == m.width { var a = 0.0, n = 1.0; for y in stride(from: 0, to: min(g.rows, m.height - off - o), by: 3) { for i in stride(from: 0, to: m.width, by: 3) { for c in 0..<3 { a += abs(Double(g.pixels[(y * m.width + i) * 3 + c]) - card[(y + off + o) * m.width + i][c]); n += 1 } } }; e = min(e, a / n) }
            t += String(format: "%@%d/%d ±%.0f%@", g.mode == "SSTV " + m.name ? "" : g.mode + " ", g.rows, m.height - off, e, g.done ? "" : "…")
            if let dir = opt("--images") { try! save(g, dir + "/\(m.name)-\(k)-\(g.id).ppm") }
        }
        l.lock(); out[c] = t + String(format: " %.1fs", Double(cpu) / 1e9); l.unlock()
    }
    for (i, h) in ["VIS +20", "no VIS", "a metà", "+6 dB", "0 dB", "-4 dB"].enumerated() { print(i, h, terminator: "  ") }; print()
    for i in stride(from: 0, to: cases.count, by: 6) { print(cases[i].0.name.padding(toLength: 11, withPad: " ", startingAt: 0), out[i..<i + 6].joined(separator: " | ")) }
}

/// Test chart: frame, isobars and letters; true = black.
func chart(_ w: Int, _ h: Int) -> [[Bool]] {
    var a = [[Bool]](repeating: [Bool](repeating: false, count: w), count: h); let word = Array("GENOA LOW 995")
    for y in 0..<h { for x in 0..<w {
        let u = Double(x) / Double(w), v = Double(y) / 200, d = hypot((u - 0.45) * 3, v - 0.6) + 0.1 * sin(6 * u + 3 * v)
        a[y][x] = abs(u - 0.06) < 0.0015 || abs(u - 0.94) < 0.0015 || (u > 0.06 && u < 0.94 && abs(remainder(d, 0.16)) < 0.008)
    } }
    for top in stride(from: 12, to: h - 30, by: 90) { for (i, c) in word.enumerated() { for (q, b) in (font5[c] ?? []).enumerated() { for r in 0..<7 where b >> r & 1 == 1 {
        for y in 0..<3 { for x in 0..<5 { a[top + r * 3 + y][w / 10 + (i * 6 + q) * 5 + x] = true } } } } } }
    return a
}
/// Rows received, error of the line start and of the slant, wrong points.
func faxBench() {
    struct K { var lpm = 120, ppm = 0.0, head = true, db = 20, end = true }
    let cases = [K(), K(ppm: 90), K(ppm: -150), K(head: false), K(ppm: 60, head: false), K(lpm: 60), K(lpm: 90), K(lpm: 240), K(ppm: 40, db: 6), K(ppm: 40, db: 3), K(ppm: 40, db: 0), K(ppm: 40, db: -2), K(ppm: 40, db: -3), K(ppm: 40, db: -5), K(head: false, db: 0), K(ppm: 40, db: 6, end: false), K(ppm: 40, db: 0, end: false)]
    var out = [String](repeating: "", count: cases.count); let l = NSLock(), W = 1809, H = 200
    DispatchQueue.concurrentPerform(iterations: cases.count) { c in
        let k = cases[c]; if let o = opt("--db"), Int(o) != k.db { return }
        let art = chart(W, H), line = 60 / Double(k.lpm) * (1 + k.ppm * 1e-6), d = FaxDecoder(), psdSpec = Spec(Psd.n)
        var r = RNG(s: UInt64(c + 5)), q: [(Double, Double)] = [], cpu: UInt64 = 0, last: RadioImage?, many = Set<Int>()
        if k.head {              // as on the real Northwood chart, the phasing pulse ends where the line begins
            for _ in 0..<1500 { q += [(1500, 1 / 600.0), (2300, 1 / 600.0)] }
            for _ in 0..<Int(20 / line) { q += [(1500, 0.95 * line), (2300, 0.05 * line)] }
        }
        for y in 0..<H { for x in 0..<W { q.append((art[y][x] ? 1500 : 2300, line / Double(W))) } }
        if k.end { for _ in 0..<2250 { q += [(1500, 1 / 900.0), (2300, 1 / 900.0)] } }
        let s = fsk(q); var x = channel(s, pre: 2, total: Double(s.count) / fs + 50, Chan(snr: Double(k.db), fade: false, filter: nil), &r)
        x += [Float](repeating: 0, count: 20000 - x.count % 20000)
        for i in stride(from: 20000, through: x.count, by: 20000) {
            let ten = Array(x[max(0, i - 80000)..<i]), p0 = i < 48000 ? nil : Picture.find(ten, Psd(ten, psdSpec)).first { $0.mode == "Meteofax" }.flatMap { Int($0.detail.prefix { $0.isNumber }) }; var p = p0
            if args.contains("--force-lpm"), p == nil, i == 240_000 { p = k.lpm }
            let t = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for g in d.push(Array(x[(i - 20000)..<i]), now: i, history: { Array(x[max(0, i - 1_200_000)..<i]) }, lpm: p) { last = g; many.insert(g.id) }
            cpu += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t
        }
        var t = "\(k.lpm) righe/min, orologio \(Int(k.ppm)) ppm, \(k.head ? "con" : "senza") fase\(k.end ? "" : " né arresto"), \(k.db) dB: "
        if let g = last {
            // the shift that matches best is searched
            var best = (1.0, 0, 0)
            func miss(_ dy: Int, _ dx: Int, _ st: Int) -> Double { var bad = 0, n = 0; for y in stride(from: 0, to: H, by: 5) where y + dy >= 0 && y + dy < g.rows { for x in stride(from: 0, to: W, by: st) { n += 1; if (g.pixels[(y + dy) * W + (x + dx + W) % W] < 128) != art[y][x] { bad += 1 } } }; return n < 5000 ? 1 : Double(bad) / Double(n) }
            for dy in max(-20, g.rows - H - 30)...max(20, g.rows - H + 5) { for dx in stride(from: k.head ? -40 : -900, to: k.head ? 41 : 900, by: 4) { let m = miss(dy, dx, 7); if m < best.0 { best = (m, dy, dx) } } }
            for dx in best.2 - 4...best.2 + 4 { let m = miss(best.1, dx, 1); if m <= best.0 { best = (m, best.1, dx) } }
            t += "righe \(g.rows) (carta \(H)), spostata di \(best.2) colonne, " + String(format: "punti sbagliati %.1f%%, ", best.0 * 100) + d.note + (g.done ? "" : " …") + (many.count > 1 ? " IMMAGINI \(many.count)" : "") + String(format: " (%.1f s di calcolo)", Double(cpu) / 1e9)
            if let dir = opt("--images") { try! save(g, dir + "/fax-\(c).pgm") }
        } else { t += "niente" }
        l.lock(); out[c] = t; l.unlock()
    }
    out.filter { !$0.isEmpty }.forEach { print($0) }
}

/// Codes compared with the examples published in the `jt65code` and `jt9code` manuals (message G0XYZ K1ABC FN42).
func codes() {
    let b = JtText.pack("G0XYZ K1ABC FN42"), nine = "0073032540177780488221011354568706018337811245815200860585105877204666760188572515040".map { Int(String($0))! }
    let data = [56,40,8,40,51,47,50,34,44,53,22,53,28,31,13,60,46,2,14,58,43,41,58,35,8,35,3,24,1,21,41,43,0,25,54,9,41,54,7,25,21,9,62,59,7,43,31,21,57,13,59,41,17,49,19,54,21,39,33,42,18,2,60]
    print("pacchetto", (0..<12).map { i in b[6 * i..<6 * i + 6].reduce(0) { $0 << 1 | Int($1) } } == [61, 36, 45, 30, 3, 55, 3, 2, 14, 5, 33, 40])
    print("JT9", JtDecoder.tones9(b) == nine); print("JT65", JtDecoder.tones65(b).filter { $0 > 0 }.map { $0 - 2 } == data)
    Wsjt.check(); print("testo", JtText.parse(b)?.text ?? "-")
    var r = RNG(s: 3), ok = 0; let c = Rs63.encode((0..<12).map { _ in r.i(64) })
    for k in 0..<200 { let lost = k % 52, bad = (51 - lost) / 2, p = Array(0..<63).shuffled(using: &r); var x = c; for i in p.prefix(lost + bad) { x[i] = (x[i] + 1 + r.i(62)) % 64 }; if Rs63.decode(x, erased: Array(p.prefix(lost))) == c { ok += 1 } }
    print("Reed-Solomon", ok, "su 200")
}

/// Olivia and Contestia: share of the transmitted text (40 s) that comes back, in order; noise alone must give nothing.
func oliviaBench() {
    let kinds: [(Int, Double, Bool, [Int])] = [(8, 250, false, [-8, -11, -13, -15]), (32, 1000, false, [-6, -10, -12, -14]), (16, 500, false, [-6, -10, -12, -14]), (4, 250, true, [-2, -6, -8, -10]), (8, 500, true, [-2, -6, -8, -10])]
    var out = [String](repeating: "", count: kinds.count * 5); let l = NSLock()
    DispatchQueue.concurrentPerform(iterations: out.count) { i in
        let (n, bw, c, dbs) = kinds[i / 5], db = i % 5 == 4 ? -60 : dbs[i % 5]; var r = RNG(s: UInt64(i + 9))
        let x = channel(olivia(1500, n, bw, 40, contestia: c, &r), pre: 3, total: 62, Chan(snr: Double(db), fade: false, filter: nil), &r), d = ModeDetector(sampleRate: fs); var got: [Int: Reading] = [:]
        d.onRead = { got[$0.id] = $0 }
        for k in stride(from: 0, to: x.count, by: 4000) { d.process(Array(x[k..<min(x.count, k + 4000)])) }
        let q = Array(String(repeating: c ? quotes.uppercased() : quotes, count: 3)), t = Array(got.values.sorted { $0.id < $1.id }.map(\.text).joined())
        // how many characters are in pieces of at least 6 identical to the original
        var ok = 0, k = 0; let whole = String(q)
        while k < t.count { var n = 0; while k + n < t.count, whole.contains(String(t[k...k + n])) { n += 1 }; if n >= 6 { ok += n }; k += max(1, n) }
        l.lock(); out[i] = "\(db) dB: \(ok)/\(t.count)" + (i % 5 == 0 ? " «\(String(t.prefix(50)))»" : ""); l.unlock()
    }
    for (i, k) in kinds.enumerated() { print("\(k.2 ? "Contestia" : "Olivia") \(k.0)/\(Int(k.1))", out[i * 5..<i * 5 + 5].joined(separator: "  ")) }
}
