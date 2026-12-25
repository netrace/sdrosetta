import Foundation
import Accelerate
import CWCore

/// Radiofari IBP/NCDXF: 18 stazioni a turno sulla stessa frequenza, dieci secondi ciascuna, sempre nello stesso ordine.
/// Ognuna manda il nominativo a 22 parole al minuto, poi quattro tratti a 100, 10, 1 e 0,1 W: dall'ultimo che si sente si capisce la propagazione.
/// Si riconosce dal ritmo, senza orologio: un nominativo netto, o due al posto giusto l'uno rispetto all'altro, danno il passo; poi si guarda ogni turno.
final class IbpReader {
    struct Station { let call: String, place: String }
    /// Nell'ordine di trasmissione (ncdxf.org/beacon).
    static let stations: [Station] = [("4U1UN", "Nazioni Unite, New York"), ("VE8AT", "Canada"), ("W6WX", "California"), ("KH6RS", "Hawaii"), ("ZL6B", "Nuova Zelanda"), ("VK6RBP", "Australia"), ("JA2IGY", "Giappone"), ("RR9O", "Siberia"), ("VR2B", "Hong Kong"),
        ("4S7B", "Sri Lanka"), ("ZS6DN", "Sudafrica"), ("5Z4B", "Kenya"), ("4X6TU", "Israele"), ("OH2B", "Finlandia"), ("CS3B", "Madera"), ("LU4AA", "Argentina"), ("OA4B", "Perù"), ("YV5B", "Venezuela")].map { Station(call: $0.0, place: $0.1) }
    static let bands = [14100.0, 18110, 21150, 24930, 28200], watts = ["100 W", "10 W", "1 W", "0,1 W"]
    // tempi misurati su OH2B, 4X6TU e 4S7B
    static let dit = 0.054, gap = 0.37, dash = 0.8, dashStep = 1.02, turn = 10.0

    /// Punti di tasto premuto o no, uno per unità Morse.
    static func keying(_ call: String) -> [Bool] {
        var o: [Bool] = []
        for (i, c) in call.enumerated() {
            if i > 0 { o += [false, false, false] }
            for (j, e) in (codes[c] ?? "").enumerated() { if j > 0 { o.append(false) }; o += [Bool](repeating: true, count: e == "-" ? 3 : 1) }
        }
        return o
    }
    private static let codes: [Character: String] = Dictionary(CWCore.Morse.table.map { ($0.0.first!, $0.1) }, uniquingKeysWith: { a, _ in a })

    private static let hop = 200, win = 400, lowBin = 13, bins = 200, rate = FS / 200        // 40 colonne al secondo, una riga ogni 15,6 Hz
    /// Nominativo e primo tratto, a media nulla e norma uno.
    private static let shapes: [(t: [Float], call: Double, low: Float)] = stations.map { s in
        let k = keying(s.call), long = Double(k.count) * dit, n = Int(((long + gap + dashStep) * rate).rounded(.up))
        var t = (0..<n).map { i -> Float in
            // la finestra di analisi arrotonda i bordi: se ne tiene conto con una media pesata
            var a = 0.0, w = 0.0
            for j in -8...8 {
                let u = Double(i) / rate + Double(j) * 0.003, g = 0.5 + 0.5 * cos(Double(j) / 9 * .pi)
                let on = u >= 0 && u < long ? k[min(k.count - 1, Int(u / dit))] : u >= long + gap && u < long + gap + dash
                a += on ? g : 0; w += g
            }
            return Float(a / w)
        }
        let m = t.mean; for i in t.indices { t[i] -= m }
        let e = t.reduce(0) { $0 + $1 * $1 }.squareRoot(); for i in t.indices { t[i] /= e }
        return (t, long, t.min()!)
    }
    private static let longest = shapes.map(\.t.count).max()!
    private struct Find { var q: Float, station: Int, at: Int, bin: Int, clear: Bool, judged = false }       // `at`: colonna assoluta
    private var spec = Spec(512), audio: [Float] = [], base = 0, mags: [Float] = [], first = 0, searched = 0, origin: Double?
    private var finds: [Find] = [], lock: (start: Double, bin: Int, last: Double)?, turnDone = Int.min, count = 0
    private let window = hann(400)
    /// Dove si sta ascoltando la catena, se è stata trovata.
    private(set) var heard = (at: -99.0, freq: 0.0)

    func push(_ x: [Float], now: Double) -> [Reading] {
        if origin == nil { origin = now - Double(x.count) / FS }
        audio += x
        let done = first + mags.count / Self.bins
        var c = done
        audio.withUnsafeBufferPointer { p in
            while c * Self.hop - base + Self.win <= p.count {
                mags.append(contentsOf: spec.power(p.baseAddress! + (c * Self.hop - base), Self.win, window: window)[Self.lowBin..<Self.lowBin + Self.bins].lazy.map { $0.squareRoot() }); c += 1
            }
        }
        search()
        let t = Double(c) / Self.rate                                  // secondi da `origin`, come tutti i tempi qui sotto
        finds.removeAll { t - Double($0.at) / Self.rate > 185 }
        if let l = lock, t - l.last > 400 { lock = nil }
        if lock == nil { settle(t) }
        var out: [Reading] = []
        if let l = lock {
            let early = Double(max(first, base / Self.hop)) / Self.rate
            var k = max(turnDone == .min ? Int.min : turnDone + 1, Int(((early - l.start) / Self.turn).rounded(.up)))
            while l.start + Double(k) * Self.turn + 9 < t { if let r = turn(k) { out.append(r) }; turnDone = k; k += 1 }
        }
        // mezzo ciclo basta a leggere anche ciò che è passato prima di capire il passo
        let keep = c - Int(100 * Self.rate)
        if keep - first > 400 { mags.removeFirst((keep - first) * Self.bins); first = keep; let a = keep * Self.hop - base; if a > 0 { audio.removeFirst(a); base += a } }
        return out
    }

    private func search() {
        let end = first + mags.count / Self.bins - Self.longest; guard end > searched else { return }
        let n = end - searched, len = n + Self.longest
        var e = [Float](repeating: 0, count: len), q = [Float](repeating: 0, count: n), top = [(q: Float, s: Int, second: Float)](repeating: (0, 0, 0), count: n)
        for b in 0..<Self.bins {
            for i in 0..<len { e[i] = mags[(searched - first + i) * Self.bins + b] }
            if !e.contains(where: { $0 > 0 }) { continue }
            var s1 = [Double](repeating: 0, count: len + 1), s2 = s1
            for i in 0..<len { s1[i + 1] = s1[i] + Double(e[i]); s2[i + 1] = s2[i] + Double(e[i] * e[i]) }
            for i in 0..<n { top[i] = (0, 0, 0) }
            for (k, s) in Self.shapes.enumerated() {
                let m = s.t.count; vDSP_conv(e, 1, s.t, 1, &q, 1, vDSP_Length(n), vDSP_Length(m))
                for i in 0..<n {
                    let a = s1[i + m] - s1[i], v = s2[i + m] - s2[i] - a * a / Double(m), r = q[i] / Float(max(v, 1e-30).squareRoot())
                    if r > top[i].q { top[i] = (r, k, top[i].q) } else if r > top[i].second { top[i].second = r }
                }
            }
            for i in 0..<n where top[i].q > 0.5 { offer(Find(q: top[i].q, station: top[i].s, at: searched + i, bin: b, clear: top[i].q > top[i].second + 0.1)) }
        }
        searched = end
    }
    /// Il primo tratto deve essere un tratto: un nominativo passato in un collegamento ha dopo di sé altre lettere.
    private func dashed(_ s: Int, _ at: Int, _ bin: Int) -> Bool {
        let k = Self.keying(Self.stations[s].call), long = Self.shapes[s].call
        func e(_ t: Double) -> Float { let i = (at - first + Int((t * Self.rate).rounded())) * Self.bins + bin; return i >= 0 && i < mags.count ? mags[i] : 0 }
        var on: Float = 0, off: Float = 0, a = 0, b = 0
        for (i, v) in k.enumerated() { let x = e((Double(i) + 0.5) * Self.dit); if v { on += x; a += 1 } else { off += x; b += 1 } }
        on /= Float(a); off /= Float(b)
        let dash = stride(from: 0.05, to: Self.dash - 0.03, by: 1 / Self.rate).map { e(long + Self.gap + $0) }, hole = stride(from: 0.08, to: Self.gap - 0.05, by: 1 / Self.rate).map { e(long + $0) }
        return on > off && dash.pct(0.2) > off + 0.25 * (on - off) && hole.mean < off + 0.6 * (on - off)
    }
    /// Quale dei 18 nominativi precede il tratto lungo. Tutti sulla stessa finestra, che finisce dove comincia il tratto, e con l'ampiezza
    /// tagliata: il guadagno automatico del ricevitore deforma il primo segno, e un nominativo più corto se ne avvantaggerebbe.
    private func identify(_ f: Find) -> (station: Int, q: Float, second: Float) {
        let w = Int(4.4 * Self.rate), end = f.at + Int(((Self.shapes[f.station].call + Self.gap) * Self.rate).rounded())
        var e = [Float](repeating: 0, count: w + 8)
        for i in e.indices { let k = end - w - 4 + i - first; if k >= 0, (k + 1) * Self.bins <= mags.count { e[i] = mags[k * Self.bins + f.bin] } }
        let top = e.pct(0.9) * 0.6; for i in e.indices { e[i] = min(e[i], top) }
        var best = (0, Float(-1), Float(-1))
        for (k, s) in Self.shapes.enumerated() {
            let n = Int((s.call * Self.rate).rounded()), lead = w - n - Int((Self.gap * Self.rate).rounded())
            var t = [Float](repeating: s.low, count: w); for i in 0..<min(n + 2, w - lead) where lead + i >= 0 { t[lead + i] = s.t[i] }
            let mt: Float = t.mean; var et: Float = 0, q: Float = -1; for x in t { let d: Float = x - mt; et += d * d }
            for j in 0...8 {
                var m: Float = 0, a: Float = 0, v: Float = 1e-20; for i in 0..<w { m += e[j + i] }; m /= Float(w)
                for i in 0..<w { let d: Float = e[j + i] - m; a += d * (t[i] - mt); v += d * d }
                let c: Float = a / (et * v).squareRoot(); q = max(q, c)
            }
            if q > best.1 { best = (k, q, best.1) } else if q > best.2 { best.2 = q }
        }
        return best
    }
    private func offer(_ f: Find) {
        let near = finds.indices.filter { abs(finds[$0].at - f.at) < 24 && abs(finds[$0].bin - f.bin) < 4 }
        if near.contains(where: { finds[$0].q >= f.q }) { return }
        for i in near.reversed() { finds.remove(at: i) }
        finds.append(f); if finds.count > 400 { finds.removeFirst(100) }
    }
    private func start(_ f: Find) -> Double { Double(f.at) / Self.rate - Double(f.station) * Self.turn }
    private func settle(_ t: Double) {
        for i in finds.indices where !finds[i].judged && Double(finds[i].at) / Self.rate + 9 < t {
            let f = finds[i], r = identify(f); finds[i].judged = true
            if Tune.on { Tune.note("ibp \(Self.stations[f.station].call) \(f.q) → \(Self.stations[r.station].call) \(r.q) \(r.second)") }
            finds[i].at += Int(((Self.shapes[f.station].call - Self.shapes[r.station].call) * Self.rate).rounded()); finds[i].station = r.station
            finds[i].clear = r.q > 0.7 && 1 - r.q < 0.6 * (1 - r.second)
        }
        for a in finds.reversed() {
            // si aspetta la fine del turno: i quattro tratti a potenza calante sono la firma
            guard a.judged else { continue }
            let mate = finds.contains { b in
                guard b.judged, b.station != a.station, abs(b.bin - a.bin) <= 1, max(a.q, b.q) > 0.6, dashed(b.station, b.at, b.bin) else { return false }
                let d = (start(b) - start(a)) / 180; return abs(d - d.rounded()) * 180 < 0.2
            }
            guard mate || a.q > 0.75 && a.clear else { continue }
            lock = (start(a), a.bin, Double(a.at) / Self.rate); turnDone = .min
            if let r = turn(a.station), r.checked { return }
            lock = nil; finds.removeAll { $0.at == a.at && $0.bin == a.bin }
        }
    }

    /// Il turno `k`, contato da quello della prima stazione.
    private func turn(_ k: Int) -> Reading? {
        guard let l = lock else { return nil }
        let s = ((k % 18) + 18) % 18, shape = Self.shapes[s], m = shape.t.count, t0 = l.start + Double(k) * Self.turn, c0 = Int((t0 * Self.rate).rounded())
        var best = (q: Float(0), at: 0, bin: 0)
        for b in max(0, l.bin - 1)...min(Self.bins - 1, l.bin + 1) { for c in c0 - 6...c0 + 6 where c >= first && c + m <= first + mags.count / Self.bins {
            var a = 0.0, v = 0.0, q = 0.0
            for i in 0..<m { let e = Double(mags[(c - first + i) * Self.bins + b]); a += e; v += e * e; q += e * Double(shape.t[i]) }
            let r = Float(q / max(v - a * a / Double(m), 1e-30).squareRoot()); if r > best.q { best = (r, c, b) }
        } }
        if best.q > 0.6 { let r = identify(Find(q: best.q, station: s, at: best.at, bin: best.bin, clear: false)); if r.station != s, 1 - r.q < 0.6 * (1 - r.second) { return nil } }
        guard best.q > 0.42, dashed(s, best.at, best.bin) else { return nil }
        let at = Double(best.at) / Self.rate, tone = (Double(best.bin + Self.lowBin)) * spec.hz
        if best.q > 0.5 { lock!.last = at; lock!.start += (at - t0) * 0.3 }
        // quattro tratti: riga dello spettro contro il rumore intorno, nello stesso momento
        var level = 0, snr: Int?, f = tone, range = 24.0, before = 0.0
        for j in 0..<4 {
            let a = Int((at + 0.02 + shape.call + Self.gap + Double(j) * Self.dashStep) * FS) - base, n = Int(Self.dash * FS)
            guard a >= 0, a + n <= audio.count, let (p, noise, g) = line(a, n, f, range) else { break }
            guard p > 8 * noise else { break }
            if Tune.on { Tune.note("ibp \(Self.stations[s].call) \(best.q) tratto \(j) \(p / noise)") }
            // i tratti calano di dieci volte: se il secondo è forte come il primo, o l'ultimo come metà, è un'altra cosa.
            // I passi intermedi non si giudicano: evanescenza e controllo automatico del guadagno li confondono
            if j == 0 { before = p / noise } else if before > 30, p / noise > before * (j == 3 ? 0.5 : 0.8) { return nil }
            level = j; f = g; range = 3
            if j == 0 { snr = Int((10 * log10((p / noise - 1) * 1.5 / Self.dash / 2500)).rounded()) }
        }
        let st = Self.stations[s]
        heard = (origin! + at, f)
        var r = Reading(id: 8_200_000 + count, mode: "IBP", start: origin! + at, freq: f, snr: snr, text: "\(st.call) \(st.place), " + (level == 0 ? "sentito a 100 W" : "sentito fino a \(Self.watts[level])"), from: st.call, to: nil, grid: nil)
        r.detail = "radiofaro IBP"; r.checked = best.q > 0.5; count += 1; return r
    }
    private let fine = Spec(16384), fineWindow = hann(Int(0.8 * FS))
    private func line(_ a: Int, _ n: Int, _ f: Double, _ range: Double) -> (Double, Double, Double)? {
        let p = audio.withUnsafeBufferPointer { fine.power($0.baseAddress! + a, n, window: fineWindow) }, hz = fine.hz
        let k0 = Int((f - range) / hz), k1 = Int((f + range) / hz); guard k0 > 250, k1 + 250 < p.count else { return nil }
        let k = (k0...k1).max { p[$0] < p[$1] }!
        let side = Array(p[(k - 200)...(k - 25)]) + Array(p[(k + 25)...(k + 200)])
        return (Double(p[k]), Double(side.median) / 0.693, Double(k) * hz)
    }

    // MARK: segnali di prova
    /// Tasto e potenza di un turno: istanti in secondi dall'inizio e ampiezza.
    static func timeline(_ call: String) -> [(from: Double, to: Double, amp: Double)] {
        var o: [(Double, Double, Double)] = []; let k = keying(call)
        for (i, v) in k.enumerated() where v { if let l = o.last, abs(l.1 - Double(i) * dit) < 1e-6 { o[o.count - 1].1 += dit } else { o.append((Double(i) * dit, Double(i + 1) * dit, 1)) } }
        for j in 0..<4 { let a = Double(k.count) * dit + gap + Double(j) * dashStep; o.append((a, a + dash, pow(10, -Double(j) / 2))) }
        return o.map { (from: $0.0, to: $0.1, amp: $0.2) }
    }
}
