import Foundation
@testable import ModeCore

/// Lettura del contenuto: `--contenuto FILE…` passa i file dal riconoscitore intero e stampa ciò che consegna;
/// `--sens MODO [--da -34 --a -24 --passo 2 --prove 20]` misura quanti messaggi sintetici si leggono a ogni SNR.
func readBench() {
    Tune.on = args.contains("--misure")
    if args.contains("--contenuto") {
        for p in args.dropFirst() where p.hasSuffix(".wav") {
            guard let (x, r) = load(p) else { continue }
            print("==", (p as NSString).lastPathComponent); contents(x, r)
        }
        exit(0)
    }
    if let m = opt("--sens") { sensitivity(m); exit(0) }
}
func line(_ r: Reading) -> String {
    String(format: "%7.1f s %@ %@ %4.0f Hz  ", r.start, r.mode, r.snr.map { String(format: "%+3d dB", $0) } ?? "  -   ", r.freq) + r.text.replacingOccurrences(of: "\n", with: "¶") + (r.power.map { "  [\($0) dBm]" } ?? "") + (r.detail.isEmpty ? "" : "  [\(r.detail)]") + (r.checked ? "" : " (incerto)") + (r.done ? "" : " …")
}
func contents(_ x: [Float], _ rate: Double) {
    let d = ModeDetector(sampleRate: rate)
    d.onRead = { print("#\($0.id)", line($0)) }
    let y = x + [Float](repeating: 0, count: Int(8 * rate))
    for i in stride(from: 0, to: y.count, by: 4000) { d.process(Array(y[i..<min(y.count, i + 4000)])) }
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
