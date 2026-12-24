import Foundation
import Accelerate

/// Ricampionatore a frequenza arbitraria → 8 kHz (sinc finestrato polifase).
public final class Resampler {
    public static let outRate = 8000.0
    private let ratio: Double, taps: Int, phases = 64
    private var table: [Float] = []
    private var buf: [Float], pos: Double
    public init(inRate: Double) {
        ratio = inRate / Self.outRate
        let scale = max(1, ratio)
        let half = Int((14 * scale).rounded(.up))
        taps = 2 * half
        let fc = 3500 / inRate
        for p in 0...phases {
            let frac = Double(p) / Double(phases)
            var row = (0..<taps).map { k -> Double in
                let x = Double(k - half + 1) - frac
                let w = abs(x) >= Double(half) ? 0 : 0.5 + 0.5 * cos(.pi * x / Double(half))
                return (x == 0 ? 2 * fc : sin(2 * .pi * fc * x) / (.pi * x)) * w
            }
            let g = row.reduce(0, +); row = row.map { $0 / g }
            table += row.map { Float($0) }
        }
        buf = [Float](repeating: 0, count: taps); pos = Double(half)
    }
    public func process(_ x: UnsafeBufferPointer<Float>, _ emit: (Float) -> Void) {
        buf.append(contentsOf: x)
        let half = taps / 2
        buf.withUnsafeBufferPointer { b in table.withUnsafeBufferPointer { tb in
            while Int(pos) + half < b.count {
                let i = Int(pos), p = Int(((pos - Double(i)) * Double(phases)).rounded())
                var r: Float = 0
                vDSP_dotpr(b.baseAddress! + i - half + 1, 1, tb.baseAddress! + p * taps, 1, &r, vDSP_Length(taps))
                emit(r); pos += ratio
            }
        } }
        let drop = Int(pos) - half
        if drop > 0 { buf.removeFirst(min(drop, buf.count)); pos -= Double(drop) }
    }
}

/// Noise blanker: attenua gli impulsi brevi (< ~10 ms) che spiccano sia rispetto a prima sia a dopo.
/// L'attacco di un tono non viene toccato perché i blocchi successivi restano forti.
final class Blanker {
    static let block = 32
    private var blocks: [[Float]] = [], rms: [Float] = []
    var enabled = true
    private(set) var hits = 0
    func push(_ b: [Float]) -> [Float]? {
        var r: Float = 0
        vDSP_rmsqv(b, 1, &r, vDSP_Length(b.count))
        blocks.append(b); rms.append(r)
        guard blocks.count == 11 else { return nil }
        defer { blocks.removeFirst(); rms.removeFirst() }
        var out = blocks[5]
        let before = rms[0..<4].sorted()[2], after = rms[7..<11].sorted()[2]
        let ref = max(before, after, 1e-7)
        if enabled, rms[5] > 2.0 * ref {
            var g = ref / rms[5]
            // clip sul picco oltre alla scala: gli impulsi sono concentrati in pochi campioni
            var lim = 1.8 * ref, neg = -1.8 * ref
            vDSP_vsmul(out, 1, &g, &out, 1, vDSP_Length(out.count))
            vDSP_vclip(out, 1, &neg, &lim, &out, 1, vDSP_Length(out.count))
            hits += 1
        }
        return out
    }
}

/// Cerca nel passabanda il segnale che "somiglia a CW": energia stretta sopra il rumore locale
/// e intermittente. Le portanti fisse (eterodine AM) vengono scartate perché non fluttuano.
final class ToneFinder {
    static let nfft = 2048, win = 512, hop = 256
    static let hz = 8000.0 / Double(nfft)
    static let loHz = 200.0, hiHz = 1500.0
    let lo = Int(ToneFinder.loHz / ToneFinder.hz), hi = Int(ToneFinder.hiHz / ToneFinder.hz)
    private let maxFrames = 190 // ~6 s
    private let setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
    private var window = [Float](repeating: 0, count: ToneFinder.win)
    private(set) var lastFrame: [Float] = []
    /// Rumore locale per bin (media lunga) e maschera delle frequenze che la radio lascia passare.
    private(set) var floor: [Double] = []
    private(set) var inBand: [Bool] = []
    private var lastSpatial = 0.0, wideBand = false
    private var raws: [[Float]] = [], avg: [Double] = [], nAvg = 0
    struct Peak { var hz: Double; var z: Double; var ratio: Double; var strength: Double }

    init() {
        vDSP_hann_window(&window, vDSP_Length(Self.win), Int32(vDSP_HANN_DENORM))
    }
    deinit { vDSP_destroy_fftsetup(setup) }

    func push(_ x: ArraySlice<Float>) {
        var re = [Float](repeating: 0, count: Self.nfft), im = re
        let xs = Array(x)
        vDSP_vmul(xs, 1, window, 1, &re, 1, vDSP_Length(Self.win))
        var p = [Float](repeating: 0, count: Self.nfft)
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in
            var sc = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!)
            vDSP_fft_zip(setup, &sc, 1, 11, FFTDirection(FFT_FORWARD))
            vDSP_zvmags(&sc, 1, &p, 1, vDSP_Length(Self.nfft))
        } }
        let f = Array(p[lo...hi])
        lastFrame = f
        // silenzio digitale (audio in pausa, cavo muto): non deve abbassare la stima del rumore
        var e: Float = 0
        vDSP_sve(f, 1, &e, vDSP_Length(f.count))
        if e < 1e-9 || Double(e) < 1e-3 * avg.reduce(0, +) { return }
        updateBand(f)
    }

    private func updateBand(_ f: [Float]) {
        if avg.isEmpty { avg = f.map(Double.init); inBand = f.map { _ in true } }
        nAvg += 1
        let a = max(0.008, 1 / Double(nAvg))
        for k in f.indices { avg[k] += a * (Double(f[k]) - avg[k]) }
        raws.append(f); if raws.count > maxFrames { raws.removeFirst() }
        guard nAvg % 8 == 0 || floor.isEmpty else { return }
        // Due stime del rumore:
        // - nel tempo: percentile basso di ogni bin = istanti a tasto alzato (vale anche se il CW riempie il filtro)
        // - in frequenza: mediana a ±75 Hz, più precisa quando la banda è larga
        var tm = [Double](repeating: 0, count: avg.count), col = [Float](repeating: 0, count: raws.count)
        for k in tm.indices {
            for j in raws.indices { col[j] = raws[j][k] }
            vDSP_vsort(&col, vDSP_Length(col.count), 1)
            tm[k] = Double(col[col.count / 4]) / 0.288
        }
        let h = Int(75 / Self.hz)
        var fl = tm
        for k in tm.indices {
            let t = tm[max(0, k - 4)...min(tm.count - 1, k + 4)], tv = t.reduce(0, +) / Double(t.count)
            var sv = tv
            if !wideBand { /* filtro stretto: vale solo la stima nel tempo */ }
            else if k % 4 == 0 {
                // ai bordi del filtro conta il lato che passa, non quello muto
                let l = avg[max(0, k - h)...k].sorted(), u = avg[k...min(avg.count - 1, k + h)].sorted()
                sv = max(l[l.count / 2], u[u.count / 2])
            } else { sv = lastSpatial }
            lastSpatial = sv
            fl[k] = max(min(tv, max(sv, 0.4 * tv)), 1e-14)
        }
        floor = fl
        // in banda = entro 18 dB dal rumore del passabanda; il riferimento non dipende da un singolo segnale forte
        let top = fl.sorted()[Int(Double(fl.count) * 0.92)]
        inBand = fl.map { $0 > top / 63 }
        wideBand = Double(inBand.filter { $0 }.count) * Self.hz >= 400
    }
    /// Rumore locale a una frequenza, nil se la radio la filtra via.
    func noise(at hz: Double) -> Double? {
        let k = Int((hz / Self.hz).rounded()) - lo
        guard floor.indices.contains(k), inBand[k] else { return nil }
        return floor[k]
    }
    /// Rumore sotto il tono: dai due vicini se la banda è piatta, perché il bin del tono è gonfiato dal segnale.
    func noiseUnder(_ hz: Double) -> Double? {
        guard let c = noise(at: hz) else { return nil }
        // filtro stretto, a campana: i vicini sono sul fianco. La stima nel tempo eccede di ~1,5 dB col CW presente
        if !wideBand { return c / Tune.nb }
        guard let a = noise(at: hz - 85), let b = noise(at: hz + 85), min(a, b) > c / 6, max(a, b) < 4 * min(a, b) else { return c }
        return min(c, (a * b).squareRoot())
    }
    /// Livello di rumore del passabanda (dB), per disegnare la cascata.
    var bandFloorDB: Float {
        let v = floor.indices.filter { inBand[$0] }.map { floor[$0] }.sorted()
        return v.isEmpty ? -100 : Float(10 * log10(v[v.count / 2]))
    }

    /// Picchi candidati ordinati per intensità. Tutta la storia viene normalizzata con la stima di
    /// rumore più recente, così gli errori dei primi istanti non lasciano traccia.
    func peaks() -> [Peak] {
        let count = raws.count, n = Double(count)
        guard count >= 44, floor.count == raws[0].count else { return [] }
        let K = floor.count, band = floor.indices.filter { inBand[$0] }
        // con un filtro stretto il CW riempie la banda: la mediana del quadro sarebbe il segnale stesso
        let wide = wideBand
        let inv = floor.indices.map { inBand[$0] ? Float(1 / floor[$0]) : 0 }
        let probe = stride(from: 0, to: band.count, by: 3).map { band[$0] }
        var sum = [Float](repeating: 0, count: K), sum2 = sum, strength = sum
        var v = sum, ref = [Float](repeating: 0, count: probe.count)
        for f in raws {
            var g: Float = 1
            if wide {   // quadro per quadro: scariche e AGC si cancellano
                for (i, k) in probe.enumerated() { ref[i] = f[k] * inv[k] }
                vDSP_vsort(&ref, vDSP_Length(ref.count), 1)
                g = 1 / max(ref[ref.count / 2], 1e-6)
            }
            vDSP_vmul(f, 1, inv, 1, &v, 1, vDSP_Length(K))
            for k in 0..<K {
                let x = v[k] * g
                strength[k] += x
                // compressione monotona: un quadro enorme non domina la media
                let y = x < 30 ? x : 30 * (1 + log(x / 30))
                sum[k] += y; sum2[k] += y * y
            }
        }
        let mean = sum.map { max(Double($0) / n, 1e-9) }
        let med = band.map { mean[$0] }.sorted()
        let norm = wide ? max(1, med[med.count / 2]) : 1
        let ratio = mean.map { $0 / norm }
        var out: [Peak] = []
        for k in 3..<(mean.count - 3) where inBand[k] && ratio[k] > 1.6 {
            if (k - 3...k + 3).contains(where: { ratio[$0] > ratio[k] }) { continue }
            // sul fianco ripido del filtro gli impulsi "suonano" come una nota: non è un segnale
            if wide, floor[k] < max(floor[max(0, k - 15)], floor[min(K - 1, k + 15)]) / 8 { continue }
            let cv2 = max(0, Double(sum2[k]) / n / (mean[k] * mean[k]) - 1)
            if cv2 < 0.3 { continue }
            let z = (ratio[k] - 1) * (n * 0.6).squareRoot()
            let a = log(ratio[k - 1]), b = log(ratio[k]), c = log(ratio[k + 1])
            let den = a - 2 * b + c
            let off = den < -1e-9 ? 0.5 * (a - c) / den : 0
            out.append(Peak(hz: (Double(lo + k) + off) * Self.hz, z: z, ratio: ratio[k], strength: Double(strength[k])))
        }
        return out.sorted { $0.strength > $1.strength }
    }
    func reset() { raws = []; avg = []; floor = []; inBand = []; nAvg = 0 }
}

/// log I0(x), approssimazione di Abramowitz-Stegun.
@inline(__always) func logI0(_ x: Double) -> Double {
    if x < 3.75 {
        let t = x / 3.75, y = t * t
        return log(1 + y * (3.5156229 + y * (3.0899424 + y * (1.2067492 + y * (0.2659732 + y * (0.0360768 + y * 0.0045813))))))
    }
    let y = 3.75 / x
    return x - 0.5 * log(x) + log(0.39894228 + y * (0.01328592 + y * (0.00225319 + y * (-0.00157565 + y * (0.00916281 + y * (-0.02057706 + y * (0.02635537 + y * (-0.01647633 + y * 0.00392377))))))))
}
