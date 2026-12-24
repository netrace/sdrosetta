import Foundation
@testable import ModeCore

/// Lettura del contenuto: `--contenuto FILE… [--immagini CARTELLA]` passa i file dal riconoscitore intero e stampa ciò che consegna;
/// `--sens MODO [--da -34 --a -24 --passo 2 --prove 20]` misura quanti messaggi sintetici si leggono a ogni SNR.
func readBench() {
    Tune.on = args.contains("--misure")
    if args.contains("--contenuto") {
        for p in args.dropFirst() where p.hasSuffix(".wav") {
            guard let (x, r) = load(p) else { continue }
            print("==", (p as NSString).lastPathComponent); contents(x, r, (p as NSString).lastPathComponent)
        }
        exit(0)
    }
    if let m = opt("--sens"), m == "SSTV" { sstvBench(); exit(0) }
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
        print(String(format: "%7.1f s ", i.start), i.mode, "\(i.width)x\(i.height), righe \(i.rows), in \(steps[i.id]!) passi", i.done ? "finita" : "in corso", opt("--immagini") == nil ? "" : "→ " + n)
        if let dir = opt("--immagini") { try! save(i, dir + "/" + n) }
    }
}
/// PPM o PGM, solo le righe pronte.
func save(_ i: RadioImage, _ p: String) throws {
    try (Data("P\(i.color ? 6 : 5) \(i.width) \(i.rows) 255\n".utf8) + Data(i.pixels.prefix(i.width * i.rows * (i.color ? 3 : 1)))).write(to: URL(fileURLWithPath: p))
}

let callPool = ["IK4MRT", "G4XYZ", "DL1HBC", "W3LPL", "EA5KLM", "I1DON", "9A2AB", "K1ABC"], gridPool = ["JN54", "IO91", "JO31", "FM19", "IM98", "JN45"]
/// Un messaggio di prova: la forma d'onda e il testo che ci si aspetta.
func sample(_ mode: String, _ r: inout RNG) -> (x: [Float], text: String, f: Double)? {
    let f = 500 + 2000 * r.u()
    switch mode {
    case "WSPR":
        let c = callPool[r.i(8)], g = gridPool[r.i(6)], p = [0, 3, 7, 10, 23, 30, 37, 40][r.i(8)], m = SyncMode.all.first { $0.name == "WSPR" }!
        return (tones(WsprDecoder.encode(c, g, p), m.sym, m.spacing, f), "\(c) \(g) \(p)", f)
    case let m where m.hasPrefix("JS8"):
        let a = callPool[r.i(8)], b = ["IZ2XYZ", "OH8STN", "@ALLCALL"][r.i(3)], sym = SyncMode.all.first { $0.name == m }!.sym
        guard let b72 = Js8.encode(from: a, to: b, command: 18, text: "").first else { return nil }
        let one = Array(b72[0..<72]) + [0, 1, 1]
        return (FtDecoder.wave(Js8.tones(Js8Code.encode(one), m), sym: Int(sym * fs), f: f, space: 1 / sym, bt: 6).cos, "\(a): \(b) FB", f)
    case "DSC":
        func pairs(_ s: String) -> [Int] { let a = Array(s); return stride(from: 0, to: a.count, by: 2).map { Int(String(a[$0...$0 + 1]))! } }
        let a = ["247123450", "211334560", "636015870"][r.i(3)], b = ["002470001", "002241022"][r.i(2)]
        let m = r.i(3) == 0 ? [112] + pairs(a + "0") + [106] + pairs("0432500915") + [14, 25, 109, 127]
            : [120] + pairs(b + "0") + [108] + pairs(a + "0") + [109, 126, 2, 18, 20, 2, 18, 20, 117]
        return (bitsFsk(Dsc.encode(m), 100, f, 170), Dsc.parse(m)!.text, f)
    default: return nil
    }
}
/// Legge con il solo decodificatore del modo, a blocchi di 2,5 s come dal vivo.
func readOnly(_ mode: String, _ x: [Float]) -> [Reading] {
    let push: ([Float]) -> [Reading]
    switch mode {
    case "WSPR": let d = WsprDecoder(); push = { d.push($0).read }
    case let m where m.hasPrefix("JS8"): let d = FtDecoder(m), t = Js8(); push = { d.frames($0).compactMap { t.add($0) } }
    case "DSC":
        let d = ModeDetector(sampleRate: fs); var o: [Reading] = []; d.onRead = { o.append($0) }
        for i in stride(from: 0, to: x.count, by: 4000) { d.process(Array(x[i..<min(x.count, i + 4000)])) }
        return o
    default: return []
    }
    return stride(from: 0, to: x.count, by: 20000).flatMap { push(Array(x[$0..<min(x.count, $0 + 20000)])) }
}
func sensitivity(_ mode: String) {
    let range: [String: (Int, Int)] = ["WSPR": (-33, -25), "JS8 normale": (-26, -14), "JS8 veloce": (-24, -12), "JS8 turbo": (-20, -8), "JS8 lento": (-30, -18), "DSC": (-14, 0)]
    let a = opt("--da").flatMap(Int.init) ?? range[mode]?.0 ?? -24, b = opt("--a").flatMap(Int.init) ?? range[mode]?.1 ?? -10
    let step = opt("--passo").flatMap(Int.init) ?? 2, n = opt("--prove").flatMap(Int.init) ?? 20
    let fade = args.contains("--fading"), dbs = Array(stride(from: a, through: b, by: step)), l = NSLock(), t0 = Date()
    var ok = [Int: Int](), wrong = 0
    DispatchQueue.concurrentPerform(iterations: dbs.count * n) { i in
        let db = dbs[i / n]; var r = RNG(s: UInt64(i * 7919 + 13))
        guard let s = sample(mode, &r) else { return }
        let pre = 0.5 + 2 * r.u(), x = channel(s.x, pre: pre, total: Double(s.x.count) / fs + 7, Chan(snr: Double(db), fade: fade, filter: nil), &r)
        let got = readOnly(mode, x)
        l.lock(); defer { l.unlock() }
        if got.contains(where: { $0.text == s.text }) { ok[db, default: 0] += 1 }
        for g in got where g.text != s.text { wrong += 1; print("SBAGLIATO", line(g), "atteso", s.text, "a", Int(s.f), "dB", db, "dal", String(format: "%.1f", pre)) }
    }
    print(mode, dbs.map { "\($0) dB: \((ok[$0] ?? 0) * 100 / n)%" }.joined(separator: "  "), "sbagliati \(wrong)", String(format: "(%.0f s)", Date().timeIntervalSince(t0)))
}

/// Figura di prova a colori: sfumature, un cerchio, barre e righe oblique.
func testCard(_ w: Int, _ h: Int) -> [[Double]] {
    (0..<w * h).map { k in
        let x = Double(k % w) / Double(w), y = Double(k / w) / Double(h), d = hypot((x - 0.5) * 1.3, y - 0.5)
        if d < 0.25 { return [220, 60 + 300 * d, 40] }
        if y > 0.85 { return [x * 8, x * 4, x * 2].map { Int($0) % 2 == 0 ? 230.0 : 25 } }
        if abs((x + y).truncatingRemainder(dividingBy: 0.25) - 0.1) < 0.012 { return [10, 10, 10] }
        return [255 * x, 255 * y, 255 * (1 - x)]
    }
}
/// Trasmissione intera, con codice VIS facoltativo; `from` righe saltate in testa (immagine presa a metà).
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
/// Per ogni modo: righe consegnate su righe trasmesse, errore medio dei pixel (0…255) e secondi di calcolo; con VIS, senza, a metà immagine.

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
            // l'immagine presa a metà comincia dalla prima riga sentita
            let off = skip * m.perLine; var e = 1e9
            for o in (skip == 0 ? [0, 1, 2] : [0, 1, 2]) where g.width == m.width { var a = 0.0, n = 1.0; for y in stride(from: 0, to: min(g.rows, m.height - off - o), by: 3) { for i in stride(from: 0, to: m.width, by: 3) { for c in 0..<3 { a += abs(Double(g.pixels[(y * m.width + i) * 3 + c]) - card[(y + off + o) * m.width + i][c]); n += 1 } } }; e = min(e, a / n) }
            t += String(format: "%@%d/%d ±%.0f%@", g.mode == "SSTV " + m.name ? "" : g.mode + " ", g.rows, m.height - off, e, g.done ? "" : "…")
            if let dir = opt("--immagini") { try! save(g, dir + "/\(m.name)-\(k)-\(g.id).ppm") }
        }
        l.lock(); out[c] = t + String(format: " %.1fs", Double(cpu) / 1e9); l.unlock()
    }
    for (i, h) in ["VIS +20", "no VIS", "a metà", "+6 dB", "0 dB", "-4 dB"].enumerated() { print(i, h, terminator: "  ") }; print()
    for i in stride(from: 0, to: cases.count, by: 6) { print(cases[i].0.name.padding(toLength: 11, withPad: " ", startingAt: 0), out[i..<i + 6].joined(separator: " | ")) }
}
