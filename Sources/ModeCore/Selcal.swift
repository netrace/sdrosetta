import Foundation

/// SELCAL aeronautico: due impulsi da 1 s (±0,25) con due toni ciascuno, separati da 0,2 s (±0,1).
/// Toni e regole dal manuale ASRI (registro ICAO), tabella 2-1: i 16 di SELCAL32 stanno a metà fra i classici.
final class SelcalDecoder {
    static let tones: [(name: Character, hz: Double)] = {
        let old = Array("ABCDEFGHJKLMPQRS"), new = Array("TUVWXYZ123456789")
        var t: [(name: Character, hz: Double)] = []
        for i in 0..<16 { let e: Double = 2.495 + 0.045 * Double(i); t.append((name: old[i], hz: pow(10, e))); t.append((name: new[i], hz: pow(10, e + 0.0225))) }
        return t
    }()
    private struct Look { var a: Double, b: Double, power: Float }      // i due toni di un tratto di 0,7 s
    private static let hop = 400, span = 5600
    private let spec = Spec(8192), win = hann(5600)
    private var buf: [Float] = [], base = 0, looks: [Look?] = [], first = 0, id = 21_000_000, origin: Double?, silent = -1

    func push(_ x: [Float], now: Double) -> [Reading] {
        if origin == nil { origin = now - Double(x.count) / FS }
        buf += x
        while (first + looks.count) * Self.hop + Self.span <= base + buf.count { looks.append(look((first + looks.count) * Self.hop - base)) }
        var out: [Reading] = []
        // il secondo impulso comincia da 0,85 a 1,55 s dopo il primo, ma il tratto più forte cade ovunque nell'impulso: le durate vere le misura `shape`
        for i in looks.indices where i + 72 < looks.count {
            let n = first + i; guard n > silent, let p = looks[i], best(i) else { continue }
            guard let j = (11...37).map({ i + $0 }).filter({ looks[$0] != nil && best($0) }).max(by: { looks[$0]!.power < looks[$1]!.power }), let q = looks[j] else { continue }
            guard let (code, off) = Self.match([p.a, p.b], [q.a, q.b]), shape(n, first + j, p, q) else { continue }
            silent = n + 40; id += 1
            let all = [p.a, p.b, q.a, q.b]
            var r = Reading(id: id, mode: "SELCAL", start: (origin ?? 0) + Double(n * Self.hop) / FS - 0.15, freq: all.reduce(0, +) / 4, snr: nil, text: code, from: nil, to: code, grid: nil)
            // con la radio fuori sintonia i toni nuovi e quelli classici si possono confondere
            r.checked = abs(off) < 4; if abs(off) >= 1.5 { r.detail = String(format: "toni spostati di %+.0f Hz", off) }
            out.append(r)
        }
        let drop = looks.count - 86
        if drop > 0 { looks.removeFirst(drop); first += drop; let k = (first - 20) * Self.hop - base; if k > 0 { buf.removeFirst(k); base += k } }
        return out
    }
    /// Il tratto più forte fra quelli vicini con gli stessi toni.
    private func best(_ i: Int) -> Bool {
        let p = looks[i]!
        for k in max(0, i - 8)...min(looks.count - 1, i + 8) { if k != i, let o = looks[k], abs(o.a - p.a) < 4, abs(o.b - p.b) < 4, o.power > p.power || o.power == p.power && k < i { return false } }
        return true
    }
    /// Due righe pure e di forza simile, e nient'altro.
    private func look(_ at: Int) -> Look? {
        guard at >= 0 else { return nil }
        let p = buf.withUnsafeBufferPointer { spec.power($0.baseAddress! + at, Self.span, window: win) }, h = spec.hz
        let lo = Int(290 / h), hi = Int(1600 / h), floor = Array(p[lo..<Int(2400 / h)]).median
        var pk: [(k: Int, v: Float)] = []
        for k in lo..<hi where p[k] > p[k - 1] && p[k] >= p[k + 1] && p[k] > 30 * floor { pk.append((k, p[k])) }
        pk.sort { $0.v > $1.v }
        guard pk.count >= 2 else { return nil }
        // attorno a ogni riga ci sono i lobi della finestra: non contano
        let x = pk[0]; guard let y = pk.first(where: { abs($0.k - x.k) > 5 }), y.v > x.v / 16 else { return nil }
        if let z = pk.first(where: { abs($0.k - x.k) > 5 && abs($0.k - y.k) > 5 }), z.v > y.v / 6 { return nil }
        var tot: Float = 0, two: Float = 0
        for k in Int(250 / h)..<Int(3000 / h) { tot += p[k] - 1.44 * floor; if abs(k - x.k) < 6 || abs(k - y.k) < 6 { two += p[k] } }
        guard two > 0.7 * tot else { return nil }
        func fine(_ k: Int) -> Double { let a = log(p[k - 1] + 1e-20), b = log(p[k]), c = log(p[k + 1] + 1e-20); return (Double(k) + Double(0.5 * (a - c) / min(a - 2 * b + c, -1e-6))) * h }
        let f = [fine(x.k), fine(y.k)].sorted()
        return Look(a: f[0], b: f[1], power: x.v + y.v)
    }
    /// I quattro toni nella tabella, ammettendo un piccolo errore di sintonia uguale per tutti.
    static func match(_ p: [Double], _ q: [Double]) -> (String, Double)? {
        var top: (cost: Double, code: String, off: Double)?
        let m = p + q
        for o in stride(from: -15.0, through: 15, by: 0.5) {
            var k: [Int] = [], bad = 0.0
            for f in m { let i = tones.indices.min { abs(tones[$0].hz - f + o) < abs(tones[$1].hz - f + o) }!; k.append(i); bad = max(bad, abs(tones[i].hz - f + o) - 0.0015 * f) }
            guard bad < 1.5, Set(k).count == 4 else { continue }
            let cost = max(0, bad) + abs(o) * 0.25
            if cost < top?.cost ?? 1e9 {
                func pair(_ a: Int, _ b: Int) -> String { [a, b].map { String(tones[$0].name) }.sorted { ($0 < "A" ? 1 : 0, $0) < ($1 < "A" ? 1 : 0, $1) }.joined() }
                top = (cost, pair(k[0], k[1]) + "-" + pair(k[2], k[3]), o)
            }
        }
        return top.map { ($0.code, $0.off) }
    }
    /// Durate e costanza: ogni tono sta acceso circa un secondo, fermo, e solo nel suo impulso.
    private func shape(_ n: Int, _ m: Int, _ p: Look, _ q: Look) -> Bool {
        let a = max(0, n * Self.hop - base - 7200), b = min(buf.count, m * Self.hop - base + Self.span + 7200)
        guard b - a > 16000 else { return false }
        let x = Array(buf[a..<b]), w = hann(800), s = 200                       // finestre di 0,1 s ogni 25 ms
        var len: [Double] = [], from: [Double] = [], to: [Double] = []
        for (f, at) in [(p.a, n), (p.b, n), (q.a, m), (q.b, m)] {
            let e = baseband(x, f, w, step: s).map { $0.mag }, c = (at * Self.hop - base - a) / s
            let mid = Array(e[max(0, c + 2)..<min(e.count, c + 22)]); guard mid.count > 15 else { return false }
            let v = mid.mean, sd = mid.map { ($0 - v) * ($0 - v) }.mean.squareRoot()
            guard sd < 0.35 * v else { return false }
            var i = c + 11, j = i; while i > 0, e[i - 1] > v / 2 { i -= 1 }; while j < e.count - 1, e[j + 1] > v / 2 { j += 1 }
            // si devono vedere l'inizio e la fine, e fuori dal suo impulso il tono deve mancare
            guard i > 0, j < e.count - 1 else { return false }
            let out = e.indices.filter { $0 < i - 6 || $0 > j + 6 }.map { e[$0] }; guard out.count > 20, out.pct(0.8) < 0.4 * v else { return false }
            len.append(Double((j - i + 1) * s) / FS); from.append(Double(i * s) / FS); to.append(Double(j * s) / FS)
        }
        let gap = min(from[2], from[3]) - max(to[0], to[1])
        return len.allSatisfy { $0 > 0.65 && $0 < 1.35 } && abs(from[0] - from[1]) < 0.12 && abs(from[2] - from[3]) < 0.12 && abs(to[0] - to[1]) < 0.12 && abs(to[2] - to[3]) < 0.12 && gap > 0.05 && gap < 0.4
    }
}
