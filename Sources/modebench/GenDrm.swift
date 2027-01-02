import Foundation
@testable import ModeCore

// MARK: DRM, as heard in USB with the dial near the centre of the channel
/// ETSI ES 201 980, OFDM parameters: useful part and guard interval (ms) of the robustness modes, carriers of the 10 kHz occupancy,
/// the three frequency pilots at 750, 2250 and 3000 Hz from the centre, with twice the power of a data cell.
/// Data cells are random 4-QAM; gain and time references, FAC and SDC are not made: only what naming needs.
let drmModes: [String: (tu: Double, tg: Double, k: ClosedRange<Int>)] = [
    "A": (24, 32 / 12.0, -114...114), "B": (256 / 12.0, 64 / 12.0, -103...103), "C": (176 / 12.0, 64 / 12.0, -69...69), "D": (112 / 12.0, 88 / 12.0, -44...44)]
/// `dc` is where the centre of the channel falls in the audio (0 with the dial on it); carriers below 30 Hz and above 3900 Hz are outside what the receiver gives.
/// `am`: received in AM, as the list of known frequencies tunes it: the envelope of the whole 10 kHz channel.
/// `lsb`: received in LSB, the spectrum mirrored: a carrier `f` above the centre falls at `dc - f` (dial above the channel: `dc` > 0).
func drmWave(_ mode: String, dc: Double, _ sec: Double, am: Bool = false, lsb: Bool = false, _ r: inout RNG) -> [Float] {
    let m = drmModes[mode]!, df = 1000 / m.tu, ts = (m.tu + m.tg) / 1000, n = Int(sec / ts), sb = lsb ? -1.0 : 1.0
    let pilots = [750.0, 2250, 3000]
    let ks = m.k.filter { k in k != 0 && !(mode == "A" && abs(k) == 1) && !pilots.contains { abs($0 - Double(k) * df) < 1 } && (am || dc + sb * Double(k) * df > 30 && dc + sb * Double(k) * df < 3900) }
    var x = [Float](repeating: 0, count: Int(sec * fs))
    let pp = pilots.map { _ in 2 * Double.pi * r.u() }, g = 0.2 / Double(ks.count + 6).squareRoot()
    for s in 0..<n {
        let ph = ks.map { _ in Double(r.i(4)) * .pi / 2 + .pi / 4 }, t0 = Double(s) * ts
        for i in Int((t0 * fs).rounded(.up))..<min(x.count, Int(((t0 + ts) * fs).rounded(.up))) {
            let t = Double(i) / fs - t0 - m.tg / 1000; var v = 0.0, w = 0.0
            for (j, k) in ks.enumerated() { let a = 2 * .pi * (dc + sb * Double(k) * df) * t + ph[j]; v += cos(a); if am { w += sin(a) } }
            // the pilots are continuous tones: their phase follows the whole transmission
            for (j, p) in pilots.enumerated() where am || (dc + sb * p < 3900 && dc + sb * p > 30) { let a = 2 * .pi * (dc + sb * p) * Double(i) / fs + pp[j]; v += 2.0.squareRoot() * cos(a); if am { w += 2.0.squareRoot() * sin(a) } }
            x[i] = Float((am ? (v * v + w * w).squareRoot() : v) * g)
        }
    }
    if am { let mean = x.reduce(0, +) / Float(max(1, x.count)); for i in x.indices { x[i] -= mean } }
    return x
}
func drmCases() -> [Case] {
    var o: [Case] = []
    for m in ["A", "B", "C", "D"] { o.append(Case(name: "DRM \(m)", want: ["DRM"], len: 20) { r in drmWave(m, dc: 60 * (r.u() - 0.5), 19, &r) }) }
    // dial 400 Hz above the centre: part of the lower half comes in, the 750 Hz pilot falls at 350
    o.append(Case(name: "DRM B fuori centro", want: ["DRM"], len: 20) { r in drmWave("B", dc: -400 + 40 * (r.u() - 0.5), 19, &r) })
    o.append(Case(name: "DRM B in AM", want: ["DRM"], len: 20) { r in drmWave("B", dc: 20 * (r.u() - 0.5), 19, am: true, &r) })
    // LSB with the dial 3.6 kHz above the centre: the upper half comes in mirrored, pilots at 2850, 1350 and 600 Hz
    o.append(Case(name: "DRM B in LSB", want: ["DRM"], len: 20) { r in drmWave("B", dc: 3600 + 40 * (r.u() - 0.5), 19, lsb: true, &r) })
    return o
}

/// `--drm [--db …] [--tries N]`: the naming alone on 10 s windows. For each robustness mode and strength: windows named DRM with the right mode,
/// with the wrong mode, with another name; then the other OFDM and multi-carrier modems of `--names`, which must never be called DRM.
/// Channels: flat noise, echo 1.5 ms, fading, and noise behind a 300-2700 Hz filter (a radio's SSB filter, the 3000 Hz pilot is lost).
/// Then the centre of the channel (`--centre-tries N`, default 2): every mode, channel and strength, in USB and in LSB with the dial above and below
/// the channel at many offsets. A centre is wrong if it is more than 5 Hz from the true one, and in LSB every centre is wrong (the pilots are mirrored).
/// Exit status 1 with a wrong centre or a false DRM.
func drmBench() {
    let n = opt("--tries").flatMap(Int.init) ?? 10, dbs = (opt("--db") ?? "6,3,0,-3,-6,-9").split(separator: ",").compactMap { Double($0) }
    let modes = ["A", "B", "C", "D"], chans = ["rumore ", "eco    ", "fading ", "filtro "]
    let l = NSLock(); var res: [String: [Int]] = [:]
    /// The hits, with the reference frequency found as `Detector` does, on the untouched audio.
    func window(_ s: [Float], _ db: Double, _ ch: Int, _ r: inout RNG) -> [Hit] {
        let y = ch == 1 ? s.indices.map { s[$0] + ($0 >= 12 ? 0.5 * s[$0 - 12] : 0) } : s
        let x = channel(y, pre: 0.5 + r.u(), total: Double(s.count) / fs + 8, Chan(snr: db, fade: ch == 2, filter: ch == 3 ? (300, 2700) : nil), &r)
        let w = Array(x[24000..<104000]), p = Psd(w, Spec(Psd.n)); return Nomi.find(w, p).map { var h = $0; if h.mode == "DRM" { h.reference = Nomi.reference(p) }; return h }
    }
    DispatchQueue.concurrentPerform(iterations: modes.count * chans.count * dbs.count * n) { q in
        let d = q / n % dbs.count, ch = q / n / dbs.count % chans.count, m = q / n / dbs.count / chans.count; var r = RNG(s: UInt64(q * 37 + 11))
        // a quarter of the signals 400 Hz off centre: the 750 Hz pilot falls at 350
        let dc = (q % 4 == 3 ? -400 : 0) + 60 * (r.u() - 0.5), h = window(drmWave(modes[m], dc: dc, 20, &r), dbs[d], ch, &r)
        let right = h.contains { $0.mode == "DRM" && $0.detail.contains("modo \(modes[m])") }, other = h.contains { $0.mode == "DRM" } && !right
        let refs = h.compactMap { $0.mode == "DRM" ? $0.reference : nil }, good = refs.contains { abs($0 - dc) < 5 }, bad = refs.contains { abs($0 - dc) >= 5 }
        l.lock(); res["\(m) \(ch) \(d)", default: [0, 0, 0, 0, 0]][0] += right ? 1 : 0; res["\(m) \(ch) \(d)"]![1] += other ? 1 : 0; res["\(m) \(ch) \(d)"]![2] += h.contains { $0.mode != "DRM" } ? 1 : 0
        res["\(m) \(ch) \(d)"]![3] += good ? 1 : 0; res["\(m) \(ch) \(d)"]![4] += bad ? 1 : 0; if bad { print("CENTRO SBAGLIATO DRM", modes[m], chans[ch], dbs[d], "dB: vero", Int(dc), "trovato", refs.map { Int($0) }) }; l.unlock()
    }
    print("finestre di 10 s chiamate DRM col modo giusto, su \(n) (modo sbagliato / altro nome) [centro del canale entro 5 Hz / centro sbagliato]")
    for m in modes.indices { for ch in chans.indices { print("DRM \(modes[m])", chans[ch], dbs.indices.map { let v = res["\(m) \(ch) \($0)"]!; return String(format: "%3.0f dB %2d (%d/%d) [%d/%d]", dbs[$0], v[0], v[1], v[2], v[3], v[4]) }.joined(separator: "  ")) } }
    var wrongCentres = res.values.map { $0[4] }.reduce(0, +); print("centri sbagliati: \(wrongCentres)")
    // the centre over every placement: (sideband, where the centre of the channel falls in the audio)
    let places: [(lsb: Bool, dc: Double)] = [-1500.0, -900, -400, -200, 0, 200, 350, 600, 1200, 2000].map { (false, $0) } + [-400.0, 0, 400, 1000, 2000, 2600, 3000, 3350, 3600, 4000, 4500].map { (true, $0) }
    let nc = opt("--centre-tries").flatMap(Int.init) ?? 2; var cres = [[Int]](repeating: [0, 0, 0, 0], count: places.count)
    DispatchQueue.concurrentPerform(iterations: places.count * modes.count * chans.count * dbs.count * nc) { q in
        let d = q / nc % dbs.count, ch = q / nc / dbs.count % chans.count, m = q / nc / dbs.count / chans.count % modes.count, pl = q / nc / dbs.count / chans.count / modes.count
        var r = RNG(s: UInt64(q * 43 + 7)); let dc = places[pl].dc + 60 * (r.u() - 0.5)
        let h = window(drmWave(modes[m], dc: dc, 20, lsb: places[pl].lsb, &r), dbs[d], ch, &r), refs = h.compactMap { $0.mode == "DRM" ? $0.reference : nil }
        let good = !places[pl].lsb && refs.contains { abs($0 - dc) < 5 }, bad = refs.contains { places[pl].lsb || abs($0 - dc) >= 5 }
        l.lock(); cres[pl][0] += 1; cres[pl][1] += h.contains { $0.mode == "DRM" } ? 1 : 0; cres[pl][2] += good ? 1 : 0; cres[pl][3] += bad ? 1 : 0
        if bad { print("CENTRO SBAGLIATO DRM", modes[m], places[pl].lsb ? "LSB" : "USB", chans[ch], dbs[d], "dB: vero", Int(dc), "trovato", refs.map { Int($0) }) }; l.unlock()
    }
    print("centro del canale: segnali, chiamati DRM, centro giusto, centro sbagliato (tutti i modi, canali e livelli)")
    for (i, p) in places.enumerated() { print(p.lsb ? "LSB" : "USB", String(format: "centro a %5.0f Hz: %4d %4d %4d %4d", p.dc, cres[i][0], cres[i][1], cres[i][2], cres[i][3])) }
    let wrongPlaced = cres.map { $0[3] }.reduce(0, +); wrongCentres += wrongPlaced
    print("centri sbagliati in USB e LSB: \(wrongPlaced) su \(cres.map { $0[0] }.reduce(0, +)) segnali; in tutto \(wrongCentres)")
    // the other modems, at every strength and on every channel: DRM must never come out
    var falsi = 0, prove = 0
    DispatchQueue.concurrentPerform(iterations: onlyNamed.count * chans.count * dbs.count * n) { q in
        let d = q / n % dbs.count, ch = q / n / dbs.count % chans.count, m = q / n / dbs.count / chans.count; var r = RNG(s: UInt64(q * 41 + 3))
        let h = window(onlyNamed[m].1(1650 + 60 * (r.u() - 0.5), &r), dbs[d], ch, &r)
        l.lock(); prove += 1; if h.contains(where: { $0.mode == "DRM" }) { falsi += 1; print("FALSO DRM su", onlyNamed[m].0, chans[ch], dbs[d], "dB") }; l.unlock()
    }
    print("altri modem (\(onlyNamed.map(\.0).joined(separator: ", "))): \(falsi) DRM falsi su \(prove) finestre")
    if wrongCentres > 0 || falsi > 0 { print("DRM: NON VA"); exit(1) }
}
