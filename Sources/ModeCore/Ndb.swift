import Foundation
import CWCore

/// Radiofari di navigazione (255-526 kHz): portante ferma, con una nota a 400 o 1020 Hz che ripete in Morse un identificativo di 1-3 lettere.
/// Fra un identificativo e l'altro passano anche dieci secondi: servono 45 s di memoria.
final class NdbDecoder {
    private var known: [(f: Double, name: String, id: Int, last: Double)] = [], tried: [(f: Double, at: Double)] = [], count = 0

    func push(_ psd: Psd, now: Double, history: (Double) -> [Float]) -> (hits: [Hit], reads: [Reading]) {
        guard now >= 14 else { return ([], []) }
        var hits: [Hit] = [], out: [Reading] = [], x: [Float] = [], n = 0
        tried.removeAll { now - $0.at > 7 }; known.removeAll { now - $0.last > 300 }
        for k in (psd.bin(150)..<psd.bin(3400)).filter({ psd.p[$0] > 60 * psd.floor[$0] && psd.p[$0] >= psd.p[$0 - 1] && psd.p[$0] > psd.p[$0 + 1] }).sorted(by: { psd.p[$0] > psd.p[$1] }).prefix(5) where n < 2 {
            let f = Double(k) * psd.hz; if tried.contains(where: { abs($0.f - f) < 8 }) { continue }
            for tone in [1020.0, 400] {
                // la nota sta ai due lati della portante, uguale, e la portante è più forte
                let side = [-tone, tone].map { t -> (f: Double, r: Double) in
                    guard f + t > 150, f + t < 3400 else { return (0, 0) }
                    let i = (psd.bin(f + t - 28)...psd.bin(f + t + 28)).max { psd.p[$0] < psd.p[$1] }!; return (Double(i) * psd.hz, Double(psd.p[i] / psd.floor[i]))
                }
                guard side.contains(where: { $0.r > 8 }), side.allSatisfy({ $0.f == 0 || $0.r > 3 && psd.p[psd.bin($0.f)] < psd.p[k] }) else { continue }
                if side[0].f > 0, side[1].f > 0, abs(side[1].f - f - (f - side[0].f)) > 10 { continue }
                tried.append((f, now)); n += 1
                if x.isEmpty { x = history(45) }
                guard let r = Self.ident(x, side.filter { $0.f > 0 }.map(\.f)) else { continue }
                let t = side.filter { $0.f > 0 }.map { abs($0.f - f) }, hz = t.reduce(0, +) / Double(t.count)
                let i: Int
                if let j = known.firstIndex(where: { abs($0.f - f) < 8 }) { i = j; known[j].last = now } else { count += 1; known.append((f, "", 33_000_000 + count, now)); i = known.count - 1 }
                if known[i].name != r.name {
                    known[i].name = r.name
                    var g = Reading(id: known[i].id, mode: "NDB", start: now - r.ago, freq: f, snr: Int(psd.snr(f - 6, f + 6).rounded()), text: r.name, from: nil, to: nil, grid: nil)
                    g.detail = "radiofaro di navigazione, nota a \(Int(hz.rounded())) Hz, ogni \(String(format: "%.1f", r.every)) s"; out.append(g)
                }
                break
            }
        }
        for b in known where now - b.last < 12 {
            var h = Hit(mode: "NDB", lo: b.f - 60, hi: b.f + 60, certainty: .verified, score: 3, detail: "radiofaro \(b.name)"); h.snr = psd.snr(b.f - 6, b.f + 6)
            // le note manipolate ai lati fanno parte del radiofaro: non sono CW
            h.lo = max(150, b.f - 1040); h.hi = min(3400, b.f + 1040); hits.append(h)
        }
        return (hits, out)
    }

    /// L'identificativo, se torna almeno due volte uguale.
    static func ident(_ x: [Float], _ tones: [Double]) -> (name: String, every: Double, ago: Double)? {
        let w = hann(480), g = w.reduce(0, +), v = w.map { $0 / g }
        let e = tones.map { baseband(x, $0, v, step: 80).map(\.mag) }; guard let n = e.map(\.count).min(), n > 1000 else { return nil }
        let s = (0..<n).map { i in e.reduce(Float(0)) { $0 + $1[i] } }
        let hi = s.pct(0.93), lo = s.pct(0.25); guard hi > 2.2 * lo else { return nil }
        // due soglie, o il fruscio spezza i segni
        let up = lo + 0.55 * (hi - lo), down = lo + 0.4 * (hi - lo); var on = false, runs: [(on: Bool, n: Int)] = []
        for a in s { on = on ? a > down : a > up; if let l = runs.last, l.on == on { runs[runs.count - 1].n += 1 } else { runs.append((on, 1)) } }
        // i buchi e gli scatti più corti di 30 ms non sono Morse
        var q: [(on: Bool, n: Int)] = []; for r in runs { if r.n < 3, !q.isEmpty { q[q.count - 1].n += r.n } else if let l = q.last, l.on == r.on { q[q.count - 1].n += r.n } else { q.append(r) } }
        let marks = q.filter(\.on).map { Double($0.n) }.sorted(); guard marks.count >= 4, marks.last! < 120 else { return nil }
        // punto e linea stanno uno a tre: si cerca la coppia che spiega meglio le durate
        var best = (1e9, 0.0); for d in stride(from: 5.0, to: 32, by: 0.5) { let c = marks.reduce(0) { $0 + min(abs($1 - d), abs($1 - 3 * d)) / d } / Double(marks.count); if c < best.0 { best = (c, d) } }
        guard best.0 < 0.22 else { return nil }
        let dit = best.1; var words: [(name: String, at: Int)] = [], code = "", word = "", at = 0, t = 0
        func letter() { if !code.isEmpty { word += CWCore.Morse.table.first { $0.1 == code }.map { String($0.0) } ?? "?"; code = "" } }
        for r in q {
            if r.on { if code.isEmpty, word.isEmpty { at = t }; code += Double(r.n) > 2 * dit ? "-" : "." }
            else { if Double(r.n) > 2 * dit { letter() }; if Double(r.n) > 5.5 * dit { if !word.isEmpty { words.append((word, at)) }; word = "" } }
            t += r.n
        }
        // la prima parola può essere tagliata dall'inizio della memoria
        if let f = words.first, f.at < 30 { words.removeFirst() }
        let c = Dictionary(grouping: words, by: \.name).max { $0.value.count < $1.value.count }
        guard let (name, hits) = c, hits.count >= 2, hits.count * 3 >= words.count * 2, (1...4).contains(name.count), name.allSatisfy({ $0.isLetter || $0.isNumber }), name.contains(where: \.isLetter) else { return nil }
        // una lettera sola di un solo segno (E, T) può essere un disturbo
        if name == "E" || name == "T" { return nil }
        let p = hits.map(\.at).sorted(), gaps = zip(p, p.dropFirst()).map { Double($1 - $0) }.sorted(), step = gaps[0]
        // torna a tempo: ogni intervallo è multiplo del più corto
        guard gaps.allSatisfy({ abs($0 / step - ($0 / step).rounded()) < 0.08 }), step > 100 else { return nil }
        return (name, step / 100, Double(n - p[0]) / 100)
    }
}
