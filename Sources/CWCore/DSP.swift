import Foundation
import Accelerate

/// Resampler from any rate → 8 kHz (polyphase windowed sinc).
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

/// Noise blanker: attenuates short pulses (< ~10 ms) that stand out from both what comes before and what comes after.
/// The onset of a tone is left alone because the following blocks stay strong.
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
            // clip on the peak as well as scaling: pulses are concentrated in a few samples
            var lim = 1.8 * ref, neg = -1.8 * ref
            vDSP_vsmul(out, 1, &g, &out, 1, vDSP_Length(out.count))
            vDSP_vclip(out, 1, &neg, &lim, &out, 1, vDSP_Length(out.count))
            hits += 1
        }
        return out
    }
}

/// Searches the passband for the signal that "looks like CW": narrow energy above the local noise,
/// and intermittent. Steady carriers (AM heterodynes) are discarded because they do not fluctuate.
final class ToneFinder {
    static let nfft = 2048, win = 512, hop = 256
    static let hz = 8000.0 / Double(nfft)
    static let loHz = 200.0, hiHz = 1500.0
    let lo = Int(ToneFinder.loHz / ToneFinder.hz), hi = Int(ToneFinder.hiHz / ToneFinder.hz)
    private let maxFrames = 190 // ~6 s
    private let setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
    private var window = [Float](repeating: 0, count: ToneFinder.win)
    private(set) var lastFrame: [Float] = []
    /// Local noise per bin (long average) and mask of the frequencies the radio lets through.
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
        // digital silence (audio paused, muted cable): it must not lower the noise estimate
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
        // Two noise estimates:
        // - in time: low percentile of each bin = key-up moments (valid even if the CW fills the filter)
        // - in frequency: median over ±75 Hz, more accurate when the band is wide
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
            if !wideBand { /* narrow filter: only the estimate in time is valid */ }
            else if k % 4 == 0 {
                // at the filter edges the side that passes counts, not the silent one
                let l = avg[max(0, k - h)...k].sorted(), u = avg[k...min(avg.count - 1, k + h)].sorted()
                sv = max(l[l.count / 2], u[u.count / 2])
            } else { sv = lastSpatial }
            lastSpatial = sv
            fl[k] = max(min(tv, max(sv, 0.4 * tv)), 1e-14)
        }
        floor = fl
        // in band = within 18 dB of the passband noise; the reference does not depend on a single strong signal
        let top = fl.sorted()[Int(Double(fl.count) * 0.92)]
        inBand = fl.map { $0 > top / 63 }
        wideBand = Double(inBand.filter { $0 }.count) * Self.hz >= 400
    }
    /// Local noise at a frequency, nil if the radio filters it out.
    func noise(at hz: Double) -> Double? {
        let k = Int((hz / Self.hz).rounded()) - lo
        guard floor.indices.contains(k), inBand[k] else { return nil }
        return floor[k]
    }
    /// Noise under the tone: from the two neighbours if the band is flat, because the tone's bin is inflated by the signal.
    func noiseUnder(_ hz: Double) -> Double? {
        guard let c = noise(at: hz) else { return nil }
        // narrow, bell-shaped filter: the neighbours are on the slope. The estimate in time is ~1.5 dB too high with CW present
        if !wideBand { return c / Tune.nb }
        guard let a = noise(at: hz - 85), let b = noise(at: hz + 85), min(a, b) > c / 6, max(a, b) < 4 * min(a, b) else { return c }
        return min(c, (a * b).squareRoot())
    }
    /// Passband noise level (dB), used to draw the waterfall.
    var bandFloorDB: Float {
        let v = floor.indices.filter { inBand[$0] }.map { floor[$0] }.sorted()
        return v.isEmpty ? -100 : Float(10 * log10(v[v.count / 2]))
    }

    /// Candidate peaks sorted by strength. The whole history is normalised with the latest
    /// noise estimate, so errors in the first moments leave no trace.
    func peaks() -> [Peak] {
        let count = raws.count, n = Double(count)
        guard count >= 44, floor.count == raws[0].count else { return [] }
        let K = floor.count, band = floor.indices.filter { inBand[$0] }
        // with a narrow filter the CW fills the band: the frame median would be the signal itself
        let wide = wideBand
        let inv = floor.indices.map { inBand[$0] ? Float(1 / floor[$0]) : 0 }
        let probe = stride(from: 0, to: band.count, by: 3).map { band[$0] }
        var sum = [Float](repeating: 0, count: K), sum2 = sum, strength = sum
        var v = sum, ref = [Float](repeating: 0, count: probe.count)
        for f in raws {
            var g: Float = 1
            if wide {   // frame by frame: static crashes and AGC cancel out
                for (i, k) in probe.enumerated() { ref[i] = f[k] * inv[k] }
                vDSP_vsort(&ref, vDSP_Length(ref.count), 1)
                g = 1 / max(ref[ref.count / 2], 1e-6)
            }
            vDSP_vmul(f, 1, inv, 1, &v, 1, vDSP_Length(K))
            for k in 0..<K {
                let x = v[k] * g
                strength[k] += x
                // monotonic compression: one huge frame does not dominate the average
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
            // on the filter's steep slope pulses "ring" like a tone: it is not a signal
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

/// log I0(x), Abramowitz-Stegun approximation.
@inline(__always) func logI0(_ x: Double) -> Double {
    if x < 3.75 {
        let t = x / 3.75, y = t * t
        return log(1 + y * (3.5156229 + y * (3.0899424 + y * (1.2067492 + y * (0.2659732 + y * (0.0360768 + y * 0.0045813))))))
    }
    let y = 3.75 / x
    return x - 0.5 * log(x) + log(0.39894228 + y * (0.01328592 + y * (0.00225319 + y * (-0.00157565 + y * (0.00916281 + y * (-0.02057706 + y * (0.02635537 + y * (-0.01647633 + y * 0.00392377))))))))
}
