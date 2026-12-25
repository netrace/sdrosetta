import Foundation
@testable import ModeCore

/// Segnali di prova e lettori per Selcall HF e radiofari IBP.
func callSample(_ mode: String, _ f: Double, _ r: inout RNG) -> (x: [Float], text: String, f: Double)? {
    switch mode {
    case "Selcall HF":
        let six = r.i(2) == 0
        func addr(_ r: inout RNG) -> [Int] { (0..<(six ? 3 : 2)).map { _ in 1 + r.i(99) } }
        var m = [[120, 123, 126][r.i(3)]] + addr(&r) + [100] + addr(&r), end = 117
        switch r.i(6) {
        case 0: m[0] = 125
        case 1: m += [125, 125]
        case 2: let g = [3, 20, 57, 14, 11, 54, 80, 37]; m += [121, 2] + g + [g.reduce(2, ^)]
        case 3: m += [116] + "CIAO DA MILANO TUTTO BENE       ".utf8.map { Int($0) }
        case 4: end = 119
        default: break
        }
        let lower = r.i(4) == 0           // ascoltato in LSB i due toni si scambiano
        return (bitsFsk(SelcallHf.encode(m, end: end).map { $0 != lower }, 100, f, 170), SelcallHf.parse(m, end: end)!.text, f)
    case "IBP":
        // un giro parziale: sette turni di fila, si pretende di leggere il quarto
        let s = r.i(18), x = ibp(from: s, turns: 7, f, silent: [])
        return (x, IbpReader.stations[(s + 3) % 18].call, f)
    default: return nil
    }
}
func callReader(_ mode: String) -> (([Float]) -> [Reading])? {
    var t = 0.0
    switch mode {
    case "Selcall HF": let d = SelcallHf(); return { t += Double($0.count) / fs; return d.push($0, now: t) }
    case "IBP": let d = IbpReader(); return { t += Double($0.count) / fs; return d.push($0, now: t) }
    default: return nil
    }
}
/// Catena IBP; `silent`: turni in cui la stazione tace.
func ibp(from s: Int, turns: Int, _ f: Double, silent: Set<Int>) -> [Float] {
    var x = [Float](repeating: 0, count: Int(Double(turns) * 10 * fs))
    for k in 0..<turns where !silent.contains(k) {
        for e in IbpReader.timeline(IbpReader.stations[(s + k) % 18].call) {
            let a = Int((Double(k) * 10 + e.from) * fs), b = Int((Double(k) * 10 + e.to) * fs)
            for i in a..<b { x[i] = Float(e.amp * min(1, Double(min(i - a, b - i)) / 40) * sin(2 * .pi * f / fs * Double(i))) }
        }
    }
    return x
}
/// `--chiamate`: l'esempio pubblicato, il rumore, i segnali parenti e il tempo di calcolo.
func callBench() {
    // scheda UN: 000000 chiamato da 123456, 32°05,714 S 115°48,037 E, controllo 107
    let g = [126, 0, 0, 0, 100, 12, 34, 56, 121, 2, 3, 20, 57, 14, 11, 54, 80, 36, 107]
    print("esempio UN:", SelcallHf.parse(g, end: 117)?.text ?? "NO")
    let l = NSLock(), n = Int(opt("--prove") ?? "8")!
    var out: [String] = [], cpu = [0.0, 0.0], sec = 0.0
    let kinds = ["rumore", "DSC", "NAVTEX", "RTTY", "CW", "portanti"]
    DispatchQueue.concurrentPerform(iterations: kinds.count * n) { i in
        var r = RNG(s: UInt64(i * 104729 + 7)); let k = kinds[i / n], f = 500 + 2000 * r.u()
        var x = [Float](repeating: 0, count: Int(200 * fs))
        func put(_ y: [Float], _ at: Double) { let a = Int(at * fs); for j in y.indices where a + j < x.count { x[a + j] += y[j] } }
        switch k {
        case "DSC": for q in 0..<18 { put(sample("DSC", &r)!.x, Double(q) * 11) }
        case "NAVTEX": put(navtex(f, 190, &r), 1)
        case "RTTY": put(rtty(f, 50, 170, 190, inv: false, &r), 1)
        case "CW":
            // nominativi dei radiofari dentro un collegamento qualsiasi, alla stessa velocità
            var at = 1.0; while at < 190 { let c = ["CQ", "DE", "OH2B", "K", "TEST", "4X6TU", "599", "5Z4B"][r.i(8)], key = IbpReader.keying(c)
                for (j, v) in key.enumerated() where v { put((0..<Int(0.054 * fs)).map { Float(sin(2 * .pi * f / fs * (Double($0) + (at + Double(j) * 0.054) * fs))) }, at + Double(j) * 0.054) }; at += Double(key.count + 7) * 0.054 }
        case "portanti": put((0..<Int(190 * fs)).map { Float(sin(2 * .pi * f / fs * Double($0)) + (($0 / 6400) % 2 == 0 ? 1 : 0) * sin(2 * .pi * (f + 170) / fs * Double($0))) }, 1)
        default: break
        }
        x = channel(x, pre: 0, total: 200, Chan(snr: k == "rumore" ? 0 : [20.0, 6, 0, -6][i % 4], fade: false, filter: nil), &r)
        for (j, m) in ["Selcall HF", "IBP"].enumerated() {
            let p = callReader(m)!, t = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); var got: [Reading] = []
            for a in stride(from: 0, to: x.count, by: 20000) { got += p(Array(x[a..<min(x.count, a + 20000)])) }
            let d = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t) / 1e9
            l.lock(); cpu[j] += d; if j == 0 { sec += 200 }; for q in got { out.append("FALSO su \(k): " + line(q)) }; l.unlock()
        }
    }
    out.forEach { print($0) }
    print(String(format: "falsi %d in %.1f ore; calcolo: Selcall %.2f%%, IBP %.2f%% di un core", out.count, sec / 3600, cpu[0] / sec * 100, cpu[1] / sec * 100))
}
