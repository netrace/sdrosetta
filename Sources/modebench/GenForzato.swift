import Foundation
@testable import ModeCore

/// Decodifica forzata: `--forza MODO|? --banda 1200,1500 FILE` legge una registrazione; `--forzati` la prova su segnali generati,
/// con la banda disegnata male (±25 Hz) e, accanto, un tono dieci volte più forte.
func forcedRead(_ x: [Float], _ mode: String?, _ lo: Double, _ hi: Double, late: Double) -> (text: String, mode: String, images: Int, state: ForcedReader.State?) {
    // l'utente sceglie la banda dopo `late` secondi: il passato si recupera dalla memoria
    var t = "", m = "", im = Set<Int>(), st: ForcedReader.State?, buf: [Float] = [], n = Int(late * fs)
    buf = Array(x[..<min(x.count, n)]); n = buf.count
    let f = ForcedReader(id: 5_000_001, mode: mode, lo: lo, hi: hi, audio: buf, now: n)
    func eat(_ y: [Float]) { let (r, g) = f.push(y); if let r { t = r.text; m = r.mode }; for i in g { im.insert(i.id) }; st = f.state }
    eat([]); while n < x.count { eat(Array(x[n..<min(x.count, n + 20000)])); n += 20000 }
    return (t, m, im.count, st)
}
func forcedBench() {
    if let m = opt("--forza"), let p = args.dropFirst().first(where: { $0.hasSuffix(".wav") }), let (x, r) = load(p) {
        let b = (opt("--banda") ?? "300,3000").split(separator: ",").compactMap { Double($0) }, y = to8k(x, r)
        let o = forcedRead(y, m == "?" ? nil : m, b[0], b[1], late: min(30, Double(y.count) / fs)); print(o.mode, o.state.map { "\($0)" } ?? "-", "immagini", o.images); print(o.text); exit(0)
    }
    guard args.contains("--forzati") else { return }
    if args.contains("--immagini-forzate") {
        // una SSTV senza codice VIS, sintonizzata 250 Hz di lato, scelta a mano
        for n in ["Martin M1", "Scottie S1", "Robot 36"] {
            let m = SstvDecoder.modes.first { $0.name == n }!; var r = RNG(s: 9); let w = sstvWave(m, testCard(m.width, m.height), vis: false, skip: 0)
            for d in [0.0, -250] { let y = d == 0 ? w : Shifter(1100, 2400, d).push(w), x = channel(y, pre: 3, total: Double(y.count) / fs + 8, Chan(snr: 15, fade: false, filter: nil), &r); let o = forcedRead(x, "SSTV " + n, 1150 + d, 2350 + d, late: 25); print(n, d, o.images, o.state.map { "\($0)" } ?? "") }
        }
        exit(0)
    }
    let text = "CQ CQ DE IK2ABC IK2ABC PSE K TNX FER CALL NAME MARIO QTH MILANO WX SUNNY 73 "
    let every: [(String, (Double, inout RNG) -> [Float])] = [
        ("CW", { f, r in cw(f, 22, 50, &r) }), ("RTTY 45", { f, r in rtty(f, 45.45, 170, 50, inv: false, &r) }), ("RTTY 50", { f, r in rtty(f, 50, 450, 50, inv: true, &r) }),
        ("SITOR-B / NAVTEX", { f, r in navtex(f, 50, &r) }), ("PSK31", { f, r in psk(f, 31.25, 50, mode: 0, &r) }), ("PSK63", { f, r in psk(f, 62.5, 50, mode: 0, &r) }), ("PSK125", { f, r in psk(f, 125, 50, mode: 0, &r) }),
        ("Olivia 8/250", { f, r in olivia(f, 8, 250, 60, contestia: false, &r) }), ("Olivia 16/500", { f, r in olivia(f, 16, 500, 60, contestia: false, &r) }), ("Contestia 8/250", { f, r in olivia(f, 8, 250, 60, contestia: true, &r) }),
        ("MFSK16", { f, r in ChatTx.wave("MFSK16", ChatTx.make("MFSK16", text + text + text + text), center: f) }), ("DominoEX / THOR 11", { f, r in ChatTx.wave("DominoEX 11", ChatTx.make("DominoEX 11", text + text + text), center: f) }),
        ("MT63-1000", { f, r in multi("MT63-1000L", f, 50, &r).x }), ("PSK125R", { f, r in multi("PSK125R", f, 50, &r).x }), ("Throb 2", { f, r in multi("Throb 2", f, 60, &r).x })]
    let all = every.filter { c in opt("--solo").map { c.0.hasPrefix($0) } ?? true }
    let dbs = [15.0, 3, -4], n = 4; var got = [[Double]](repeating: [Double](repeating: 0, count: dbs.count * 2), count: all.count), wrong = [Set<String>](repeating: [], count: all.count); let l = NSLock()
    DispatchQueue.concurrentPerform(iterations: all.count * dbs.count * n * 2) { i in
        let c = i % all.count, d = i / all.count % dbs.count, auto = i / all.count / dbs.count % 2, k = i / all.count / dbs.count / 2; var r = RNG(s: UInt64(k * 977 + c * 31 + d))
        let f = 900 + 1200 * r.u(), s = all[c].1(f, &r); var x = channel(s, pre: 1, total: Double(s.count) / fs + 4, Chan(snr: dbs[d], fade: false, filter: nil), &r)
        let w = max(ForcedReader.width(all[c].0), all[c].0 == "RTTY 50" ? 520 : 0), e1 = 50 * r.u() - 25, e2 = 50 * r.u() - 25
        // il vicino: un tono forte appena fuori
        let g = f + w / 2 + 150; for j in x.indices { x[j] += Float(4 * sin(2 * .pi * g / fs * Double(j))) }
        let o = forcedRead(x, auto == 1 ? nil : all[c].0, f - w / 2 + min(e1, 5), f + w / 2 + max(e2, -5), late: 25), want = all[c].0 == "MFSK16" || all[c].0.hasPrefix("Domino") ? text + text + text + text : String(repeating: all[c].0.hasPrefix("SITOR") ? "ZCZC NA42 ROMA RADIO NAVIGATIONAL WARNING VESSELS ARE REQUESTED TO KEEP CLEAR GALE WARNING LIGURIAN SEA NNNN " : quotes, count: 12)
        // quota delle lettere scritte che stanno davvero nel testo trasmesso
        let a = o.text.uppercased().replacingOccurrences(of: "\n", with: " "), good = Double(a.count) * 0 + share(a, want.uppercased()) * Double(want.count)
        l.lock(); got[c][d * 2 + auto] += min(good / Double(max(1, a.count)), a.count > 25 ? 1 : 0.3) / Double(n); if auto == 1, !o.mode.isEmpty, o.mode != all[c].0 { wrong[c].insert(o.mode) }
        if args.contains("-v") { print(Int(f), Int(e1), Int(e2), all[c].0, dbs[d], auto == 1 ? "auto" : "scelto", o.mode, o.state.map { "\($0)" } ?? "", a.suffix(110)) }; l.unlock()
    }
    print("quota di testo giusto (scelto / trova tu) a", dbs.map { "\(Int($0)) dB" }.joined(separator: ", "))
    for c in all.indices { print(all[c].0.padding(toLength: 20, withPad: " ", startingAt: 0), got[c].map { String(format: "%3.0f%%", $0 * 100) }.joined(separator: " "), wrong[c].isEmpty ? "" : "altri nomi: \(wrong[c].sorted())") }
    exit(0)
}
