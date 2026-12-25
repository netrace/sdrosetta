import Accelerate
import Foundation

/// Meteofax: 1500 Hz nero, 2300 Hz bianco, IOC 576. L'immagine cresce finché dura la trasmissione.
/// Inizio di riga dagli impulsi di fase, se sentiti; altrimenti dal margine più largo. La pendenza dovuta agli orologi si misura e si toglie.
final class FaxDecoder {
    static let width = 1809
    private struct Job { var img: RadioImage, lpm: Int, line: Double, from: Int, skew = 0.0, phase = 0.0, phased = false, measured = 0, told = 0, weak = 0 }
    private var fm: FmTrack?, job: Job?, nextID = 100_001, ended = 0
    private var gray: [UInt8] = [], sharp: [UInt8] = [], good: [Float] = [], hiss: [Float] = [], g0 = 0        // un valore per campione da g0; bontà e ruvidezza ogni 1000 campioni
    private var qs: Float = 0, es: Float = 0, e1: Float = 0, e2: Float = 0, rough: Float = 1, level: Float = 0, half = 2
    private var tail: Int { g0 + gray.count }
    private(set) var note = ""
    var busy: Bool { job != nil }

    func push(_ new: [Float], now: Int, history: () -> [Float], lpm: Int?) -> [RadioImage] {
        if job == nil {
            guard let lpm else { return [] }
            let x = history(), at = max(now - x.count, ended); guard now - at > 24000, ended == 0 || now - ended >= 80_000 else { return [] }      // la finestra del riconoscitore dura 10 s: prima contiene ancora la carta finita
            fm = FmTrack(Array(x.suffix(now - at)), from: at, center: Self.center); gray = []; sharp = []; good = []; hiss = []; qs = 0; es = 0; e1 = 0; e2 = 0; rough = 1; level = 0; g0 = fm!.z0 + 8; demod()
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
        // resta solo il soffio da 30 secondi: la trasmissione è finita anche se il tono di arresto non si è sentito
        if stop == nil, hiss.count > 240, hiss.suffix(240).sorted()[120] > Self.noise {
            var k = hiss.count; while k > 16, hiss[(k - 16)..<k].reduce(0, +) / 16 > Self.noise { k -= 1 }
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
        if let s = stop { ended = s + 8000; job = nil; fm = nil; gray = []; sharp = []; good = []; hiss = [] } else { job = j }
        return out
    }

    /// A metà fra nero e bianco: così il soffio non tira i grigi da una parte sola.
    static let center = 1900.0
    /// Somiglianza del soffio, dopo il filtro, fra un campione e il seguente.
    private static let near: Float = { let w = hann(14); var a: Float = 0, b: Float = 0; for i in w.indices { b += w[i] * w[i]; if i > 0 { a += w[i] * w[i - 1] } }; return a / b }()
    static let fair: Float = 0.8, noise: Float = 1.85
    /// Audio → grigi, bontà e ruvidezza del segnale. La nota del fax ha ampiezza costante: la potenza al quadrato, divisa per il quadrato
    /// della media, vale 1 se è pulita e 2 sul solo soffio. Più è ruvida, più istanti si mediano: le linee si allargano un po' ma si vedono.
    private func demod() {
        guard let fm, fm.end - g0 > 1020 else { return }
        let R = 6, a = tail - fm.z0, b = fm.z.count - R; guard a > R, b > a else { return }
        let from = a - R, n = b + R - from
        var re = [Float](repeating: 0, count: n + 1), im = re, e = re
        for k in 0..<n { let i = from + k, u = fm.z[i] * fm.z[i - 1].conj, w = fm.z[i].mag2; re[k + 1] = u.re; im[k + 1] = u.im; e[k + 1] = w }
        var g = [UInt8](repeating: 0, count: b - a), s = g
        var pull: Float = 0          // ciò che il soffio aggiunge a ogni passo, sempre verso il centro: si toglie
        for k in g.indices {
            if (tail + k - g0) % 1000 == 0 || k == 0 { half = rough < 1.42 ? 2 : rough < 1.55 ? 4 : 6; pull = half == 2 ? 0 : level * (1 - max(0, 2 - rough).squareRoot()) * Self.near }      // le riflessioni increspano anche un segnale forte: lì correggere schiarirebbe le linee sottili
            let c = k + R; var x: Float = 0, y: Float = 0; for q in (c - half + 1)...(c + half) { x += re[q] - pull; y += im[q] }
            var qx: Float = 0, qy: Float = 0, qe: Float = 0; for q in (c - 1)...(c + 2) { qx += re[q]; qy += im[q]; qe += e[q] }
            let f = Float(Self.center) + atan2f(y, x) * Float(FS / (2 * .pi))
            g[k] = UInt8(min(255, max(0, (f - 1500) * 255 / 800)))
            // senza media lunga: qui si cercano i toni di partenza e di arresto
            let h = Float(Self.center) + atan2f(qy, qx) * Float(FS / (2 * .pi)); s[k] = UInt8(min(255, max(0, (h - 1500) * 255 / 800)))
            if h > 1420, h < 2380 { qs += (qx * qx + qy * qy).squareRoot() }; es += qe; let w = e[c + 1]; e1 += w; e2 += w * w
            if (gray.count + k + 1) % 1000 == 0 {
                let r = 1000 * e2 / max(e1 * e1, 1e-30); rough += (min(r, 2) - rough) * 0.02;       // in media su sei secondi: una breve evanescenza non deve sbiadire il disegno
                level += (e1 / 1000 - level) * (level == 0 ? 1 : 0.1)
                good.append(qs / max(es, 1e-20)); hiss.append(r); qs = 0; es = 0; e1 = 0; e2 = 0
            }
        }
        gray += g; sharp += s; fm.drop(before: tail - 100)
    }
    /// Quanta parte del grigio, da `a` per `n` campioni, è un'alternanza a `f`.
    private func tone(_ a: Int, _ n: Int, _ f: Double) -> Double {
        let i = a - g0; guard i >= 0, i + n <= gray.count else { return 0 }
        // un'onda quadra sentita male perde ampiezza ma resta periodica: la si confronta con tutta la variazione
        var m = 0.0; for k in i..<i + n { m += Double(sharp[k]) }; m /= Double(n)
        let w = 2 * Double.pi * f / FS; var re = 0.0, im = 0.0, e = 1e-9, s = 0.0, c = 1.0; let ds = sin(w), dc = cos(w)
        for k in i..<i + n { let v = Double(sharp[k]) - m; re += v * c; im += v * s; e += v * v; (c, s) = (c * dc - s * ds, s * dc + c * ds) }
        return e / Double(n) < 400 ? 0 : 2 * (re * re + im * im) / (Double(n) * e)
    }
    /// Da dove comincia: dopo il tono di partenza, o dove il segnale diventa buono.
    private func begin(_ line: Double) -> Int {
        var at = g0
        for b in stride(from: g0, to: tail - 8000, by: 4000) where tone(b, 8000, 300) > 0.3 || tone(b, 8000, 450) > 0.3 { at = b + 8000 }
        var k = good.count, bad = 0, first = k
        while k > (at - g0) / 1000 { k -= 1; if good[k] > Self.fair, hiss[max(0, k - 4)..<min(hiss.count, k + 4)].reduce(0, +) < Self.noise * Float(min(hiss.count, k + 4) - max(0, k - 4)) { bad = 0; first = k } else { bad += 1; if bad > 48 { break } } }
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
        guard last.count >= 8 else { return faintPhasing(j) }
        let ref = last[last.count / 2], m = last.reduce(0) { $0 + remainder($1 - ref, 1) } / Double(last.count)
        return ((ref + m + 1).truncatingRemainder(dividingBy: 1) * j.line, last.count)
    }
    /// Lo stesso nel rumore: si sommano sei righe per volta, e il confine fra nero e bianco sta a metà fra i due livelli rimasti.
    private func faintPhasing(_ j: Job) -> (at: Double, n: Int)? {
        let N = 100, six = 6; var run: [Double] = []
        for b in 0..<Int(min(100, Double(tail - j.from) / j.line - 1)) / six {
            var s = [Float](repeating: 0, count: N)
            for r in 0..<six { guard let v = row(Double(j.from) + Double(b * six + r) * j.line, j.line, N) else { return nil }; for i in 0..<N { s[i] += v[i] / Float(six) } }
            let o = s.sorted(), low = (o[0] + o[1] + o[2]) / 3, high = (o[N - 1] + o[N - 2] + o[N - 3]) / 3, mid = (low + high) / 2, dark = s.filter { $0 < mid }.count, inv = dark < N / 2, few = inv ? dark : N - dark
            var ok: Double?
            if high - low > 50, few > 2, few < N / 7 {
                var x = 0.0, y = 0.0; for i in 0..<N where (s[i] < mid) == inv { let a = 2 * Double.pi * (Double(i) + 0.5) / Double(N), w = Double(abs(s[i] - mid)); x += w * cos(a); y += w * sin(a) }
                ok = (atan2(y, x) / (2 * .pi) + Double(few) / Double(2 * N) + 1).truncatingRemainder(dividingBy: 1)
            }
            if let o = ok, run.last.map({ abs(remainder(o - $0, 1)) < 0.02 }) ?? true { run.append(o) } else if run.count >= 3 { break } else { run = ok.map { [$0] } ?? [] }
        }
        guard run.count >= 3 else { return nil }
        let ref = run[run.count / 2], m = run.reduce(0) { $0 + remainder($1 - ref, 1) } / Double(run.count)
        return ((ref + m + 1).truncatingRemainder(dividingBy: 1) * j.line, run.count * six)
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
        // nel rumore qualche bordo finto c'è dappertutto: vuote sono le colonne che ne hanno quanto le più vuote
        let lim = max(Float(m) * 0.03, 1.5 * c.sorted()[N / 20]); var best = (0, 0), run = 0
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
