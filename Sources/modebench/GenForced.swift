import Foundation
@testable import ModeCore

/// Forced decoding: `--force MODE|? --band 1200,1500 FILE` reads a recording; `--forced` tests it on generated signals,
/// with a badly drawn band (±25 Hz) and, next to it, a tone ten times stronger.
func forcedRead(_ x: [Float], _ mode: String?, _ lo: Double, _ hi: Double, late: Double) -> (text: String, mode: String, images: Int, state: ForcedReader.State?) {
    // the user picks the band after `late` seconds: the past is recovered from memory
    var t = "", m = "", im = Set<Int>(), st: ForcedReader.State?, buf: [Float] = [], n = Int(late * fs)
    buf = Array(x[..<min(x.count, n)]); n = buf.count
    let f = ForcedReader(id: 5_000_001, mode: mode, lo: lo, hi: hi, audio: buf, now: n)
    func eat(_ y: [Float]) { let (r, g) = f.push(y); if let r { t = r.text; m = r.mode }; for i in g { im.insert(i.id) }; st = f.state }
    eat([]); while n < x.count { eat(Array(x[n..<min(x.count, n + 20000)])); n += 20000 }
    return (t, m, im.count, st)
}
func forcedBench() {
    if let m = opt("--force"), let p = args.dropFirst().first(where: { $0.hasSuffix(".wav") }), let (x, r) = load(p) {
        let b = (opt("--band") ?? "300,3000").split(separator: ",").compactMap { Double($0) }, y = to8k(x, r)
        let o = forcedRead(y, m == "?" ? nil : m, b[0], b[1], late: min(30, Double(y.count) / fs)); print(o.mode, o.state.map { "\($0)" } ?? "-", "immagini", o.images); print(o.text); exit(0)
    }
    guard args.contains("--forced") else { return }
    if args.contains("--forced-images") {
        // an SSTV without a VIS code, tuned 250 Hz to one side, picked by hand
        for n in ["Martin M1", "Scottie S1", "Robot 36"] {
            let m = SstvDecoder.modes.first { $0.name == n }!; var r = RNG(s: 9); let w = sstvWave(m, testCard(m.width, m.height), vis: false, skip: 0)
            for d in [0.0, -250] { let y = d == 0 ? w : Shifter(1100, 2400, d).push(w), x = channel(y, pre: 3, total: Double(y.count) / fs + 8, Chan(snr: 15, fade: false, filter: nil), &r); let o = forcedRead(x, "SSTV " + n, 1150 + d, 2350 + d, late: 25); print(n, d, o.images, o.state.map { "\($0)" } ?? "") }
        }
        exit(0)
    }
    if args.contains("--lens") { lensBench(); exit(0) }
    if args.contains("--own") { ownBench(); exit(0) }
    let text = "CQ CQ DE IK2ABC IK2ABC PSE K TNX FER CALL NAME MARIO QTH MILANO WX SUNNY 73 "
    let every: [(String, (Double, inout RNG) -> [Float])] = [
        ("CW", { f, r in cw(f, 22, 50, &r) }), ("RTTY 45", { f, r in rtty(f, 45.45, 170, 50, inv: false, &r) }), ("RTTY 50", { f, r in rtty(f, 50, 450, 50, inv: true, &r) }),
        ("SITOR-B / NAVTEX", { f, r in navtex(f, 50, &r) }), ("PSK31", { f, r in psk(f, 31.25, 50, mode: 0, &r) }), ("PSK63", { f, r in psk(f, 62.5, 50, mode: 0, &r) }), ("PSK125", { f, r in psk(f, 125, 50, mode: 0, &r) }), ("QPSK31", { f, r in qpsk(f, 31.25, 50, &r) }), ("QPSK63", { f, r in qpsk(f, 62.5, 50, &r) }), ("QPSK125", { f, r in qpsk(f, 125, 50, &r) }),
        ("Olivia 8/250", { f, r in olivia(f, 8, 250, 60, contestia: false, &r) }), ("Olivia 16/500", { f, r in olivia(f, 16, 500, 60, contestia: false, &r) }), ("Contestia 8/250", { f, r in olivia(f, 8, 250, 60, contestia: true, &r) }),
        ("MFSK16", { f, r in ChatTx.wave("MFSK16", ChatTx.make("MFSK16", text + text + text + text), center: f) }), ("DominoEX / THOR 11", { f, r in ChatTx.wave("DominoEX 11", ChatTx.make("DominoEX 11", text + text + text), center: f) }),
        ("MT63-1000", { f, r in multi("MT63-1000L", f, 50, &r).x }), ("PSK125R", { f, r in multi("PSK125R", f, 50, &r).x }), ("Throb 2", { f, r in multi("Throb 2", f, 60, &r).x })]
    let all = every.filter { c in opt("--just").map { c.0.hasPrefix($0) } ?? true }
    let dbs = [15.0, 3, -4], n = 4; var got = [[Double]](repeating: [Double](repeating: 0, count: dbs.count * 2), count: all.count), wrong = [Set<String>](repeating: [], count: all.count); let l = NSLock()
    DispatchQueue.concurrentPerform(iterations: all.count * dbs.count * n * 2) { i in
        let c = i % all.count, d = i / all.count % dbs.count, auto = i / all.count / dbs.count % 2, k = i / all.count / dbs.count / 2; var r = RNG(s: UInt64(k * 977 + c * 31 + d))
        let f = 900 + 1200 * r.u(), s = all[c].1(f, &r); var x = channel(s, pre: 1, total: Double(s.count) / fs + 4, Chan(snr: dbs[d], fade: false, filter: nil), &r)
        let w = max(ForcedReader.width(all[c].0), all[c].0 == "RTTY 50" ? 520 : 0), e1 = 50 * r.u() - 25, e2 = 50 * r.u() - 25
        // the neighbour: a strong tone just outside
        let g = f + w / 2 + 150; for j in x.indices { x[j] += Float(4 * sin(2 * .pi * g / fs * Double(j))) }
        let o = forcedRead(x, auto == 1 ? nil : all[c].0, f - w / 2 + min(e1, 5), f + w / 2 + max(e2, -5), late: 25), want = all[c].0 == "MFSK16" || all[c].0.hasPrefix("Domino") ? text + text + text + text : String(repeating: all[c].0.hasPrefix("SITOR") ? "ZCZC NA42 ROMA RADIO NAVIGATIONAL WARNING VESSELS ARE REQUESTED TO KEEP CLEAR GALE WARNING LIGURIAN SEA NNNN " : quotes, count: 12)
        // share of the written letters that are really in the transmitted text
        let a = o.text.uppercased().replacingOccurrences(of: "\n", with: " "), good = Double(a.count) * 0 + share(a, want.uppercased()) * Double(want.count)
        l.lock(); got[c][d * 2 + auto] += min(good / Double(max(1, a.count)), a.count > 25 ? 1 : 0.3) / Double(n); if auto == 1, !o.mode.isEmpty, o.mode != all[c].0 { wrong[c].insert(o.mode) }
        if args.contains("-v") { print(Int(f), Int(e1), Int(e2), all[c].0, dbs[d], auto == 1 ? "auto" : "scelto", o.mode, o.state.map { "\($0)" } ?? "", a.suffix(110)) }; l.unlock()
    }
    print("quota di testo giusto (scelto / trova tu) a", dbs.map { "\(Int($0)) dB" }.joined(separator: ", "))
    for c in all.indices { print(all[c].0.padding(toLength: 20, withPad: " ", startingAt: 0), got[c].map { String(format: "%3.0f%%", $0 * 100) }.joined(separator: " "), wrong[c].isEmpty ? "" : "altri nomi: \(wrong[c].sorted())") }
    exit(0)
}

/// QPSK as in PSK31's specification: K=5 code, two bits per phase step. Half the time heard on the other sideband.
func qpsk(_ f: Double, _ R: Double, _ dur: Double, _ r: inout RNG) -> [Float] {
    let inv = Dictionary(uniqueKeysWithValues: Psk.vari.map { ($0.value, $0.key) }), s = Array(quotes.lowercased().capitalized), n = Int(dur * R), flip = r.i(2) == 1
    var bits: [Int] = [Int](repeating: 0, count: 32), i = 0; while bits.count < n { bits += (inv[s[i % s.count]]! + "00").map { $0 == "1" ? 1 : 0 }; i += 1 }
    var reg = 0, ph = [0.0]
    for b in bits { reg = (reg << 1 | b) & 31; let k = (reg & 0x17).nonzeroBitCount & 1 | ((reg & 0x19).nonzeroBitCount & 1) << 1; ph.append(ph.last! + (flip ? -1 : 1) * [Double.pi, 1.5 * .pi, 0, 0.5 * .pi][k]) }
    let T = fs / R
    return (0..<Int(Double(n) * T)).map { k in
        let x = Double(k) / T, a = Int(x), w = 0.5 - 0.5 * cos(.pi * (x - Double(a))), p = 2 * .pi * f / fs * Double(k)
        let re = cos(ph[a]) * (1 - w) + cos(ph[a + 1]) * w, im = sin(ph[a]) * (1 - w) + sin(ph[a + 1]) * w
        return Float(re * cos(p) - im * sin(p))
    }
}
/// `--forced --own [--just MODE]`: the modes with their own search, one message each, band drawn by hand and a strong tone outside it.
func ownBench() {
    let lf = ["EFR", "NDB", "DGPS"], times = ["DCF77", "MSF", "WWVB", "JJY"]
    let names = ForcedReader.modes.flatMap(\.names).filter { SelfReader.handles($0) }.filter { m in opt("--just").map { m.hasPrefix($0) } ?? !["-300", "-120"].contains { m.hasSuffix($0) } }
    let l = NSLock(); var rows = [String](repeating: "", count: names.count)
    DispatchQueue.concurrentPerform(iterations: names.count) { i in
        let m = names[i]; var r = RNG(s: UInt64(i * 131 + 7)), x: [Float], want: [String], f = 1500.0
        if lf.contains(m) { let s = lfSignal(m, f, &r); x = s.x; want = s.want }
        else if times.contains(m) { x = timeCode(m, 14_000_000, dst: false, seconds: 130, skip: 20, f, &r); want = ["20"] }
        else if m == MilReader.mode { let t = "PROVA DI TRASMISSIONE SERIALE A 600 BIT"; x = milWave(asyncBits(t + t + t, start: true), Mil110.plans.first { $0.rate == 600 && !$0.voice }!, fc: 1800); want = [t]; f = 1800 }
        else if m == Mil110C.mode { let t = "PROVA DI TRASMISSIONE A 3200 BIT "; x = Gen110C.make(String(repeating: t, count: 30), rate: 1, length: 3, fc: 1800); want = [t]; f = 1800 }
        else if m == Pactor3Reader.mode { x = GenPactor3.make("CIAO DA MILANO QUI IK4MRT PROVA PACTOR ", level: 2, long: false).x; want = ["CIAO DA MILANO QUI IK4MRT"] }
        else if m == PactorReader.mode { x = pactorWave("CIAO DA MILANO QUI IK4MRT TUTTO BENE PROVA PACTOR ", to: "IZ2XYZ", baud: 100, huff: false, fec: false, fc: f); want = ["MILANO"] }
        else if m == SitorAReader.mode { x = sitorWave("CIAO DA MILANO TUTTO BENE PROVA SITOR ", call: "KCPQ", inv: false, fc: f); want = ["MILANO"] }
        else if let s = sample(m.hasPrefix("Q65") ? m + "A" : m, &r) { x = s.x; want = [s.text]; f = s.f }
        else { l.lock(); rows[i] = m + ": nessun segnale di prova"; l.unlock(); return }
        let w = SelfReader.width(m) ?? 100; x = channel(x, pre: 1, total: Double(x.count) / fs + 17, Chan(snr: lf.contains(m) || times.contains(m) ? 10 : m == "Packet 1200" ? 12 : 5, fade: false, filter: nil), &r)
        let wide = w > 1000, lo = wide ? 300 : f - w / 2 - 20, hi = wide ? 3000 : f + w * (m.hasPrefix("JT") || m.hasPrefix("F") || m.hasPrefix("Q") || m.hasPrefix("W") || m.hasPrefix("JS") ? 1.1 : 0.6) + 20
        if !wide, !args.contains("--alone") { let g = min(3300, hi + 180); for j in x.indices { x[j] += Float(3 * sin(2 * .pi * g / fs * Double(j))) } }
        if args.contains("-v"), let d = callReader(m) { print(m, Int(f), Int(lo), Int(hi), "tutta la banda:", stride(from: 0, to: x.count, by: 20000).flatMap { d(Array(x[$0..<min(x.count, $0 + 20000)])) }.map { "\(Int($0.freq)) \($0.text)" }) }
        let t0 = Date(), o = forcedRead(x, m, lo, hi, late: 20), ok = want.contains { o.text.contains($0) }
        l.lock(); rows[i] = "\(ok ? "ok " : "NO ") \(m)  [\(String(format: "%.1f", Date().timeIntervalSince(t0))) s]  \(o.text.replacingOccurrences(of: "\n", with: "¶").prefix(130))" + (ok ? "" : "  ATTESO \(want.first ?? "")"); l.unlock()
    }
    rows.forEach { print($0) }
}
/// `--forced --lens`: what the listening filter lets through, how loud, and voice turned the right way up.
func lensBench() {
    func tone(_ f: Double, _ r: Double, _ a: Float = 0.2) -> [Float] { (0..<Int(4 * r)).map { a * Float(sin(2 * .pi * f / r * Double($0))) } }
    func level(_ x: [Float], _ f: Double, _ r: Double) -> Double { let t = x.suffix(Int(2 * r)); var a = 0.0, b = 0.0; for (i, v) in t.enumerated() { a += Double(v) * cos(2 * .pi * f / r * Double(i)); b += Double(v) * sin(2 * .pi * f / r * Double(i)) }; return 20 * log10(max(1e-9, 2 * (a * a + b * b).squareRoot() / Double(t.count))) }
    func run(_ l: BandLens, _ x: [Float], _ n: Int) -> [Float] { stride(from: 0, to: x.count, by: n).flatMap { l.push(Array(x[$0..<min(x.count, $0 + n)])) } }
    for r in [8000.0, 12000, 48000] {
        let y = run(BandLens(lo: 1000, hi: 1500, rate: r), zip(tone(1200, r), tone(1800, r)).map { $0 + $1 }, 512)
        print("\(Int(r)) Hz: dentro \(Int(level(y, 1200, r).rounded())) dB (attesi -14), fuori \(Int(level(y, 1800, r).rounded())) dB")
        let one = run(BandLens(lo: 1000, hi: 1500, rate: r), tone(1200, r), 512), two = run(BandLens(lo: 1000, hi: 1500, rate: r), tone(1200, r), 777)
        print("   pezzi di misura diversa: scarto \(zip(one, two).map { abs($0 - $1) }.max()!)")
        let low = run(BandLens(lo: 300, hi: 3000, rate: r, kind: .lower), tone(2000, r), 512); print("   LSB: 2000 Hz diventa 1000 (\(Int(level(low, 1000, r).rounded())) dB), resta a 2000 \(Int(level(low, 2000, r).rounded())) dB")
        let am = tone(1500, r).enumerated().map { $1 * Float(1 + 0.5 * sin(2 * .pi * 400 / r * Double($0))) }, a = run(BandLens(lo: 500, hi: 2500, rate: r, kind: .am), am, 512); print("   AM: nota a 400 Hz \(Int(level(a, 400, r).rounded())) dB (attesi -20), portante \(Int(level(a, 1500, r).rounded())) dB")
        let t0 = Date(); _ = run(BandLens(lo: 300, hi: 3000, rate: r, level: true), tone(1000, r), 512); print("   4 s di audio in \(Int(1000 * Date().timeIntervalSince(t0))) ms")
    }
}

/// NAVTEX: letters read right, wrong and left in doubt at each strength, and false text from noise alone. `--navtex`
func navtexBench() {
    let inv = Dictionary(uniqueKeysWithValues: Fsk.ccir.map { ($0.value, $0.key) }), words = "ZCZC NA42 ROMA RADIO NAVIGATIONAL WARNING VESSELS ARE REQUESTED TO KEEP CLEAR GALE WARNING LIGURIAN SEA NNNN ".map { inv[$0] == nil ? " " : String($0) }.joined()
    let jobs: [(Double, Int)] = [20.0, 0, -4, -6, -8, -10, -12, -99].flatMap { d in (0..<3).map { (d, $0) } }
    let lock = NSLock(); var out = [Double: (Int, Int, Int, Int)](), show = [Double: String]()
    DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
        let (db, k) = jobs[i]; var r = RNG(s: UInt64(1000 + 31 * i)); let f = 900 + 137 * Double(k)
        let s = navtex(f, 60, &r), p = s.reduce(Float(0)) { $0 + $1 * $1 } / Float(s.count), sd = db < -50 ? 1 : (Double(p) / pow(10, db / 10) * (FS / 2) / 2500).squareRoot()
        let x = s.map { (db < -50 ? 0 : $0) + Float(sd * r.g()) }
        let h = Hit(mode: SitorBReader.name, lo: f - 135, hi: f + 135, certainty: .probable, score: 1), o = SitorBReader(h, id: 1, audio: [], now: 0)
        var t = ""; for j in stride(from: 0, to: x.count, by: 20000) { if let g = o.push(Array(x[j..<min(x.count, j + 20000)])) { t = g.text } }
        // the invented message repeats: each stretch between doubts is compared with it
        let c = Array(t.replacingOccurrences(of: " … ", with: "")), w = Array(words); var best = (0, 0, 0)
        for a in w.indices { var ok = 0, bad = 0, q = 0; for (n, ch) in c.enumerated() { if ch == "*" { q += 1 } else if ch == w[(a + n) % w.count] { ok += 1 } else { bad += 1 } }; if ok > best.0 || ok == 0 && bad > best.1 { best = (ok, bad, q) } }
        lock.lock(); let v = out[db] ?? (0, 0, 0, 0); out[db] = (v.0 + best.0, v.1 + best.1, v.2 + best.2, v.3 + 1); if k == 0 { show[db] = t }; lock.unlock()
    }
    for d in out.keys.sorted(by: >) { let v = out[d]!; print(d < -50 ? "noise alone" : "\(Int(d)) dB", "right \(v.0) wrong \(v.1) doubt \(v.2) of about \(v.3 * 427)", "«\(show[d]!.suffix(90))»") }
}
