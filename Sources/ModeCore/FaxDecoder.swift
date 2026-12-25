import Accelerate
import Foundation

/// Meteofax: 1500 Hz nero, 2300 Hz bianco, IOC 576. L'immagine cresce finché dura la trasmissione.
/// Inizio di riga dagli impulsi di fase, se sentiti; altrimenti dal margine più largo. La pendenza dovuta agli orologi si misura e si toglie.
final class FaxDecoder {
    static let width = 1809
    private struct Job { var img: RadioImage, lpm: Int, line: Double, from: Int, skew = 0.0, phase = 0.0, phased = false, measured = 0, told = 0, weak = 0 }
    private var fm: FmTrack?, job: Job?, nextID = 100_001, ended = 0
    private var gray: [UInt8] = [], good: [Float] = [], g0 = 0        // un valore per campione da g0; bontà ogni 1000 campioni
    private var tail: Int { g0 + gray.count }
    private(set) var note = ""
    var busy: Bool { job != nil }

    func push(_ new: [Float], now: Int, history: () -> [Float], lpm: Int?) -> [RadioImage] {
        if job == nil {
            guard let lpm else { return [] }
            let x = history(), at = max(now - x.count, ended); guard now - at > 24000 else { return [] }
            fm = FmTrack(Array(x.suffix(now - at)), from: at); gray = []; good = []; g0 = fm!.z0 + 4; demod()
            let line = 60 * FS / Double(lpm), start = begin(line)
            job = Job(img: RadioImage(id: nextID, mode: "Meteofax", start: Double(start) / FS, width: Self.width, height: 0, rows: 0, color: false, pixels: [], done: false), lpm: lpm, line: line, from: start); nextID += 1
        } else { fm!.add(new); demod() }
        guard var j = job else { return [] }
        // fine: tono di arresto (450 Hz), di partenza di un'altra carta (300 Hz) o segnale sparito
        var stop: Int?
        for b in stride(from: max(j.from + 8000, tail - 24000), through: tail - 8000, by: 4000) where tone(b, 8000, 450) > 0.3 || tone(b, 8000, 300) > 0.3 { stop = b; break }
        if stop == nil, good.count > 120, good.suffix(120).filter({ $0 > Self.fair }).count < 30 {
            var k = good.count; while k > 8, good[(k - 8)..<k].filter({ $0 > Self.fair }).count < 6 { k -= 1 }
            stop = g0 + k * 1000
        }
        let end = stop ?? tail, n = Int((Double(end - j.from) - j.phase) / j.line) - 1
        var out: [RadioImage] = []
        if n >= 16 {
            if !j.phased, let p = phasing(j) { j.phase = p.at; j.phased = true; j.measured = 0; j.img.pixels = []; j.img.rows = 0 }
            if n >= 2 * j.measured || (stop != nil && n > j.measured + 40) {
                j.measured = n
                let s = skew(j, n), p = j.phased ? j.phase : margin(j, n, s)
                if s != j.skew || p != j.phase { j.skew = s; j.phase = p; j.img.pixels = []; j.img.rows = 0 }
            }
            draw(&j, end)
            if stop != nil { j.img.done = true }
            if j.img.rows > j.told || j.img.done { j.told = j.img.rows; out.append(j.img) }
        }
        if let s = stop { ended = s + 8000; job = nil; fm = nil; gray = []; good = [] } else { job = j }
        return out
    }

    static let fair: Float = 0.8
    /// Audio → grigi e bontà del segnale.
    private func demod() {
        guard let fm, fm.end - g0 > 1010 else { return }
        let a = tail - fm.z0, b = fm.z.count - 3; guard a >= 3, b > a else { return }
        var p = [C](repeating: C(), count: b + 3 - (a - 2)), e = [Float](repeating: 0, count: p.count)
        for k in p.indices { let i = a - 2 + k; p[k] = fm.z[i] * fm.z[i - 1].conj; e[k] = fm.z[i].mag2 }
        var g = [UInt8](repeating: 0, count: b - a), qs: Float = 0, es: Float = 1e-20
        for k in g.indices {
            let s = p[k] + p[k + 1] + p[k + 2] + p[k + 3]
            let f = Float(FmTrack.center) + atan2f(s.im, s.re) * Float(FS / (2 * .pi))
            g[k] = UInt8(min(255, max(0, (f - 1500) * 255 / 800)))
            if f > 1420, f < 2380 { qs += s.mag }; es += e[k] + e[k + 1] + e[k + 2] + e[k + 3]
            if (gray.count + k + 1) % 1000 == 0 { good.append(qs / es); qs = 0; es = 1e-20 }
        }
        gray += g; fm.drop(before: tail - 100)
    }
    /// Quanta parte del grigio, da `a` per `n` campioni, è un'alternanza a `f`.
    private func tone(_ a: Int, _ n: Int, _ f: Double) -> Double {
        let i = a - g0; guard i >= 0, i + n <= gray.count else { return 0 }
        // un'onda quadra sentita male perde ampiezza ma resta periodica: la si confronta con tutta la variazione
        var m = 0.0; for k in i..<i + n { m += Double(gray[k]) }; m /= Double(n)
        let w = 2 * Double.pi * f / FS; var re = 0.0, im = 0.0, e = 1e-9, s = 0.0, c = 1.0; let ds = sin(w), dc = cos(w)
        for k in i..<i + n { let v = Double(gray[k]) - m; re += v * c; im += v * s; e += v * v; (c, s) = (c * dc - s * ds, s * dc + c * ds) }
        return e / Double(n) < 400 ? 0 : 2 * (re * re + im * im) / (Double(n) * e)
    }
    /// Da dove comincia: dopo il tono di partenza, o dove il segnale diventa buono.
    private func begin(_ line: Double) -> Int {
        var at = g0
        for b in stride(from: g0, to: tail - 8000, by: 4000) where tone(b, 8000, 300) > 0.3 || tone(b, 8000, 450) > 0.3 { at = b + 8000 }
        var k = good.count, bad = 0, first = k
        while k > (at - g0) / 1000 { k -= 1; if good[k] > Self.fair { bad = 0; first = k } else { bad += 1; if bad > 48 { break } } }
        return max(at, g0 + 2, g0 + first * 1000)
    }
    /// Una riga ridotta a `n` colonne.
    private func row(_ at: Double, _ line: Double, _ n: Int) -> [Float]? {
        let i = at - Double(g0), p = line / Double(n); guard i >= 1, i + line + 2 < Double(gray.count) else { return nil }
        return (0..<n).map { k in
            let a = i + Double(k) * p, b = a + p, u = Int(a), v = min(Int(b), gray.count - 1)
            if u == v { return Float(gray[u]) }
            var s = Float(gray[u]) * Float(1 - (a - Double(u))), w = Float(1 - (a - Double(u)))
            for q in (u + 1)..<max(u + 1, v) { s += Float(gray[q]); w += 1 }
            let l = Float(b - Double(v)); s += Float(gray[v]) * l; w += l
            return s / w
        }
    }
    /// Righe di fase: un colore solo, tranne un impulso di circa un ventesimo di riga che finisce dove comincia la carta (misurato su una carta vera di Northwood).
    private func phasing(_ j: Job) -> (at: Double, n: Int)? {
        let N = 200; var last: [Double] = []
        for r in 0..<Int(min(100, Double(tail - j.from) / j.line - 1)) {
            guard let v = row(Double(j.from) + Double(r) * j.line, j.line, N) else { break }
            let dark = v.filter { $0 < 128 }.count, inv = dark < N / 2, few = inv ? dark : N - dark
            var ok: Double?
            if few > N / 50, few < N / 7 {
                var x = 0.0, y = 0.0; for (i, q) in v.enumerated() where (q < 128) == inv { let a = 2 * Double.pi * Double(i) / Double(N); x += cos(a); y += sin(a) }
                if hypot(x, y) > 0.9 * Double(few) { ok = (atan2(y, x) / (2 * .pi) + Double(few) / Double(2 * N) + 1).truncatingRemainder(dividingBy: 1) }
            }
            if let o = ok, last.last.map({ abs(remainder(o - $0, 1)) < 0.012 }) ?? true { last.append(o) }
            else if last.count >= 8 { break } else { last = ok.map { [$0] } ?? [] }
        }
        guard last.count >= 8 else { return nil }
        let ref = last[last.count / 2], m = last.reduce(0) { $0 + remainder($1 - ref, 1) } / Double(last.count)
        return ((ref + m + 1).truncatingRemainder(dividingBy: 1) * j.line, last.count)
    }
    /// Scarto per riga (campioni) che rende più nitide le linee verticali.
    private func skew(_ j: Job, _ n: Int) -> Double {
        let N = 900, step = max(1, n / 400), px = j.line / Double(N)
        var rows: [(Int, [Float])] = []
        for r in stride(from: 0, to: n, by: step) { if let v = row(Double(j.from) + Double(r) * j.line, j.line, N) {
            // contano i bordi, non i fondi; col segno, così il rumore si annulla sommando
            rows.append((r, (0..<N).map { (v[($0 + 1) % N] - v[$0]) / 255 })) } }
        guard n >= 100 else { return 0 }          // su poche righe una costa obliqua sembra un orologio sbagliato
        func score(_ s: Double) -> Float {
            var c = [Float](repeating: 0, count: 2 * N)
            for (r, v) in rows { let k = ((Int((-s * Double(r) / px).rounded()) % N) + N) % N; vDSP_vadd(Array(c[k..<k + N]), 1, v, 1, &c[k], 1, vDSP_Length(N)) }
            var e: Float = 0; for i in 0..<N { let q = c[i] + c[i + N]; e += q * q }; return e
        }
        // al massimo 250 parti per milione, a passi di mezza colonna sull'intera altezza
        let top = 250e-6 * j.line, d = 0.5 * px / Double(n), k = Int(top / d), base = score(0)
        var best = (base * 1.03, 0.0)
        for i in -k...max(k, 0) where i != 0 { let q = score(Double(i) * d); if q > best.0 { best = (q, Double(i) * d) } }
        return best.1
    }
    /// Senza impulsi di fase: l'inizio va in mezzo alla fascia di colonne vuota più larga.
    private func margin(_ j: Job, _ n: Int, _ s: Double) -> Double {
        let N = 450; var c = [Float](repeating: 0, count: N), m = 0
        for r in stride(from: 0, to: n, by: max(1, n / 300)) { if let v = row(Double(j.from) + Double(r) * (j.line + s), j.line, N) { for i in 0..<N where abs(v[(i + 1) % N] - v[i]) > 60 { c[i] += 1 }; m += 1 } }
        let lim = Float(m) * 0.03; var best = (0, 0), run = 0
        for i in 0..<2 * N { if c[i % N] <= lim { run += 1; if run > best.0, run <= N { best = (run, i) } } else { run = 0 } }
        guard best.0 >= N / 60, best.0 < N else { return j.phase }
        return Double(((best.1 - best.0 / 2) % N + N) % N) / Double(N) * j.line
    }
    private func draw(_ j: inout Job, _ end: Int) {
        while true {
            let at = Double(j.from) + j.phase + Double(j.img.rows) * (j.line + j.skew)
            guard at + j.line <= Double(end), let v = row(at, j.line, Self.width) else { break }
            j.img.pixels += v.map { UInt8(min(255, max(0, $0))) }; j.img.rows += 1
        }
        j.img.height = j.img.rows
        note = String(format: "%d righe al minuto, pendenza %.0f ppm, %@", j.lpm, j.skew / j.line * 1e6, j.phased ? "fase ricevuta" : "fase dal margine")
    }
}
