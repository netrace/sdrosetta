import Foundation
@testable import ModeCore

/// `--areas --alone [--edge] [--part K/N] [--only MODE] [--db 25,15,8] [--seeds N] [--base N] [-v]`: every mode that the bench can generate for an audio receiver, one at a time and with nothing else on the air, steady and fading.
/// An area without a name while the signal has one is an edge, or a piece, of that signal: a fault. Exit code 1 if they are more than 1.5% of the looks, or more than a third of those of one mode.
/// Counted apart are four time stations that really send other tones far from the one that names them (`apart`).
private let apart = ["CHU", "WWV", "RBU", "BPC"]
func aloneBench(_ table: [Case]) {      // `--edge`: the radio's filter ends just beyond the signal, on one side (see `hem`)
    let edge = args.contains("--edge"), only = opt("--only"), dbs = (opt("--db") ?? "25,15,8").split(separator: ",").compactMap { Double($0) }, n = opt("--seeds").flatMap(Int.init) ?? 1, base = opt("--base").flatMap(Int.init) ?? 0, talk = args.contains("-v")
    var all = table + otherCases(); if let o = only { all = all.filter { $0.name.contains(o) } }
    if let p = opt("--part")?.split(separator: "/").compactMap({ Int($0) }), p.count == 2, p[1] > 0 { all = all.enumerated().filter { $0.offset % p[1] == p[0] - 1 }.map(\.element) }
    guard !all.isEmpty else { print("no such mode"); exit(2) }
    let l = NSLock(), per = dbs.count * 2 * n; var by = [Alone](repeating: Alone(), count: all.count), said: [String] = []
    DispatchQueue.concurrentPerform(iterations: all.count * per) { i in
        let c = all[i / per], k = i % per, db = dbs[k / (2 * n)], fade = k / n % 2 == 1; var r = RNG(s: hash(c.name) &+ UInt64(k * 1000 + 17 * base))
        let low = c.len < 0, y = c.make(&r), x = channel(y, pre: 0.3 + 2 * r.u(), total: abs(c.len) + 2.5, Chan(snr: db, fade: fade, filter: low ? nil : edge ? hem(y, upper: (k + k / (2 * n)) % 2 == 1) : (300, 2700)), &r), g = alone(x)
        l.lock(); by[i / per].join(g); if g.bad > 0 { said.append("  \(c.name), \(Int(db)) dB\(fade ? ", fading" : ""): \(g.bad) of \(g.named) looks; \(g.said.prefix(talk ? 50 : 2).joined(separator: "; "))") }; l.unlock()
    }
    said.sorted().forEach { print($0) }; var t = Alone(), tones = Alone(); for i in all.indices { if apart.contains(all[i].name) { tones.join(by[i]) } else { t.join(by[i]) } }
    if talk { for i in all.indices { print("\(all[i].name): \(by[i].bad) of \(by[i].named) looks with a name") } }
    let mute = all.indices.filter { by[$0].named == 0 }.map { all[$0].name }; if !mute.isEmpty { print("never named, so not tried: \(mute.joined(separator: ", "))") }
    let heavy = all.indices.filter { !apart.contains(all[$0].name) && by[$0].bad * 3 > by[$0].named }.map { all[$0].name }
    print("alone: \(all.count) modes, \(all.count * per) scenes, \(t.named) looks with a name: \(t.bad) with an unknown area beside it" + (heavy.isEmpty ? "" : ", too often in \(heavy.joined(separator: ", "))") + "; stations with more tones: \(tones.bad) of \(tones.named)")
    if Double(t.bad) > 0.015 * Double(t.named) || !heavy.isEmpty { exit(1) }
}
/// `--edge`: a filter 2400 Hz wide whose lower or upper edge is 20 Hz beyond the signal (where it is 20 dB below its strongest part), so that the filter hides what lies beyond it, as when a signal is tuned near the edge of the radio's passband.
private func hem(_ y: [Float], upper: Bool) -> (Double, Double) {
    let p = Psd(y, Spec(Psd.n)), k0 = p.bin(150), k1 = p.bin(3400), s = (k0..<k1).map { (p.p[$0 - 1] + p.p[$0] + p.p[$0 + 1]) / 3 }, top = s.max() ?? 0
    guard top > 0, let a = s.firstIndex(where: { $0 > top / 100 }), let b = s.lastIndex(where: { $0 > top / 100 }) else { return (300, 2700) }
    let lo = Double(k0 + a) * p.hz, hi = Double(k0 + b) * p.hz
    return upper ? (hi + 20 - 2400, hi + 20) : (lo - 20, lo - 20 + 2400)
}
private struct Alone { var looks = 0, named = 0, bad = 0, said: [String] = []; mutating func join(_ g: Alone) { looks += g.looks; named += g.named; bad += g.bad } }
private func alone(_ x: [Float]) -> Alone {
    let d = ModeDetector(sampleRate: fs); var g = Alone(), told = Set<Int>()
    for i in stride(from: 0, to: x.count, by: 400) {
        d.process(Array(x[i..<min(x.count, i + 400)])); guard d.time >= Double(g.looks + 1) * 2.5 else { continue }
        g.looks += 1; let on = d.signals.filter { ModeDetector.isActive($0, at: d.time) }, names = on.filter { $0.hit.certainty > .described }, vague = on.filter { $0.hit.certainty == .described && !["Portante fissa", "Voce"].contains($0.hit.mode) }
        guard let s = names.first else { continue }; g.named += 1; if vague.isEmpty { continue }; g.bad += 1
        for u in vague where told.insert(u.id).inserted { g.said.append(String(format: "%.0f s %.0f-%.0f beside %@ %.0f-%.0f", d.time, u.hit.lo, u.hit.hi, s.hit.mode, s.hit.lo, s.hit.hi)) }
    }
    return g
}
/// The modes that are not in the general table. A negative length: below 500 kHz and time signals, heard without the radio's filter.
private func otherCases() -> [Case] {
    var o: [Case] = []; func add(_ n: String, _ len: Double, _ f: @escaping (inout RNG) -> [Float]) { o.append(Case(name: n, want: [], len: len) { r in Array(f(&r).prefix(Int(abs(len) * fs))) }) }
    for w in Mt63.widths { for s in ["S", "L"] { add("MT63-\(w)\(s)", 30) { r in multi("MT63-\(w)\(s)", 1500, 29, &r).x } } }
    for m in PskR.plans.map(\.0) + Throb.plans.map(\.name) { add(m, 30) { r in multi(m, 800 + 1000 * r.u(), 29, &r).x } }
    for m in ["4", "5", "8", "11", "16", "22"].map({ "THOR " + $0 }) { add(m, 30) { r in ChatTx.wave(m, ChatTx.make(m, String(quotes.prefix(200))), center: 800 + 1200 * r.u()) } }
    for m in ["FST4-15", "FST4-30", "FST4-60", "JT4A", "JT4G", "Q65-15A", "Q65-15C", "Q65-30A", "Q65-60A", "Q65-60D"] { add(m, m.hasSuffix("15") || m.contains("-15") ? 28 : m.contains("30") ? 42 : 62) { r in Wsjt.sample(m, &r)!.x } }
    for m in ["JS8 lento"] { add(m + ", read", 40) { r in sample(m, &r)?.x ?? [] } }
    add("Selcall HF", 20) { r in let f = 600 + 1800 * r.u(), x = callSample("Selcall HF", f, &r)!.x; return x + [Float](repeating: 0, count: 8000) + x }
    add("IBP", 60) { r in callSample("IBP", 600 + 1800 * r.u(), &r)!.x }
    for s in TimeStation.all.map(\.name) { add(s, -60) { r in s == "WWV" ? wwvWave(10_000_000 + r.i(20_000_000), seconds: 60, skip: r.i(60), 0) : timeCode(s, 10_000_000 + r.i(20_000_000), dst: false, seconds: 60, skip: r.i(60), 500 + 2000 * r.u(), &r) } }
    for m in ["EFR", "RTTY85", "NDB", "MSK 100", "MSK 200", "DGPS"] { add(m, -40) { r in lfSignal(m, 700 + 1600 * r.u(), &r).x } }
    for (i, p) in Mil110.plans.enumerated() where p.size > 0 { add("MIL-188-110A \(p.rate) \(i)", 25) { r in milWave(asyncBits(String(String(repeating: modemText, count: 40).prefix(p.rate * 20 / 10)), start: true), p, fc: 1800) } }
    for (b, h, f) in [(100, true, false), (200, true, false), (100, false, false), (200, false, false), (100, true, true)] { add("PACTOR-1 \(b)\(h ? " Huffman" : "")\(f ? " FEC" : "")", 30) { r in pactorWave(String(repeating: "THE QUICK BROWN FOX jumps over the lazy dog 1234567890 ", count: 6), to: "DL1ABC", baud: b, huff: h, fec: f, fc: 700 + 1600 * r.u()) } }
    for v in [false, true] { add("SITOR-A\(v ? " inverted" : "")", 30) { r in sitorWave(String(repeating: "THE QUICK BROWN FOX ", count: 8), call: "QXYZ", inv: v, fc: 700 + 1600 * r.u()) } }
    for k in 0..<Pactor3Reader.sets.count { add("PACTOR-3 level \(k)", 28) { _ in GenPactor3.make(modemText, level: k, long: k % 2 == 1, packets: k % 2 == 1 ? 7 : 20).x } }
    for (f, m) in onlyNamed { add(f + ", shape", 20) { r in m(1650 + 60 * (r.u() - 0.5), &r) } }
    return o
}
