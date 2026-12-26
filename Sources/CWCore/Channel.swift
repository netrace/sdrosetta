import Foundation
import Accelerate

/// Tuning parameters (the test bench can change them through environment variables).
enum Tune {
    static func v(_ n: String, _ d: Double) -> Double { ProcessInfo.processInfo.environment["CW_" + n].flatMap(Double.init) ?? d }
    static let near = Int(v("near", 45)), mid = v("mid", 0.05), far = v("far", 0.02)
    static let floor = v("floor", 0.008), smin = v("smin", 3.5), k = v("k", 1.6)
    static let agc = Int(v("agc", 40)), eps = v("eps", 0.001), q = v("q", 0.3)
    static let nb = v("nb", 1.4)
    static let clipN = v("clipN", 7), clipP = v("clipP", 9)
}

/// One channel: narrow filter on the tone, amplitude and noise estimate, soft decision, Viterbi.
final class Channel {
    static let center = 440            // common delay (samples) of the filter centres
    static let rate = 8000.0 / Double(Blanker.block)
    static let ahead = 150 - Tune.agc  // look-ahead (0.6 s in all) to follow QSB
    let L: Int
    private var hann: [Float]
    private let enbw: Double
    let vit: MorseViterbi
    private var pw: [Double] = []      // power in the channel
    private var side: [Double] = []    // instantaneous noise power at the sides
    private var gain = 1.0
    private var rawP: [Double] = [], rawS: [Double] = []
    private var amp2 = 0.0, noise2 = 1e-12, sideSlow = 0.0
    private var count = 0
    private(set) var snr = 0.0
    private(set) var level = 0.0
    private var scoreHist: [Double] = []
    private var held = 0, gap = 0, carriers: [ClosedRange<Int>] = []
    /// True if there was a continuous carrier at that step: the "letters" that ended up inside it are not CW.
    func inCarrier(_ step: Int) -> Bool { carriers.contains { step > $0.lowerBound + 12 && step <= $0.upperBound + 25 } }

    init(windowMs: Double) {
        L = Int(windowMs * 8)
        hann = (0..<L).map { [L] in Float(0.5 - 0.5 * cos(2 * .pi * (Double($0) + 0.5) / Double(L))) }
        let s = hann.reduce(0, +); hann = hann.map { $0 / s }
        enbw = 1.5 / (windowMs / 1000)
        vit = MorseViterbi(stepsPerSecond: Self.rate)
    }

    private func power(_ x: UnsafePointer<Float>, _ hz: Double) -> Double {
        // recursive complex rotation: short window, negligible error
        let w = 2 * Double.pi * hz / 8000
        var cr: Float = 1, ci: Float = 0
        let dr = Float(cos(w)), di = Float(sin(w))
        var re: Float = 0, im: Float = 0
        hann.withUnsafeBufferPointer { h in
            for k in 0..<L {
                let v = x[k] * h[k]
                re += v * cr; im += v * ci
                let t = cr * dr - ci * di
                ci = cr * di + ci * dr; cr = t
            }
        }
        return Double(re * re + im * im)
    }

    /// `x` points to the last 880 samples.
    func push(_ x: UnsafePointer<Float>, tone: Double, under: Double?, noise: (Double) -> Double?) {
        let p = x + (Self.center - L / 2)
        let raw = power(p, tone)
        let d = 8000.0 / Double(L)
        var sides: [Double] = []
        if let here = under {
            // scaled to the noise present on the tone; where the radio's filter cuts there is no reference
            func take(_ ms: [Double]) {
                for m in ms {
                    let f = tone + m * d
                    if let there = noise(f), there > here / 8 { sides.append(power(p, f) * min(here / there, 4)) }
                }
            }
            take([-6.5, -5.0, -3.5, 3.5, 5.0, 6.5])
            if sides.count < 4 { take([-2.3, 2.3]) }   // narrow filter: get closer to the tone
        }
        sides.sort()
        // average of the middle three: ignores QRM on one or two sides
        let mid: Double
        switch sides.count {
        case 5...: mid = (sides[1] + sides[2] + sides[3]) / 3 / 0.68
        case 3...4: mid = (sides[0] + sides[1]) / 2 / 0.55
        case 1...2: mid = sides[0] / (sides.count == 2 ? 0.5 : 1)
        default: mid = -1             // no side reference: the percentile decides
        }
        // Counter-AGC: the radio compresses signal and noise together, so the ratio
        // to the side noise (moving median) cancels pumping and recovery after static crashes.
        if Tune.agc > 0 {
            rawP.append(raw); rawS.append(mid)
            let W = Tune.agc
            guard rawP.count >= 2 * W + 1 else { return }
            let ok = rawS.filter { $0 >= 0 }.sorted(), peak = rawP.max()!
            // without sides the last known scale is kept
            if ok.count > W { gain = max(ok[Int(Double(ok.count - 1) * Tune.q)] + Tune.eps * peak, 1e-14) }
            let g = gain
            pw.append(rawP[W] / g); side.append(max(0, rawS[W]) / g)
            rawP.removeFirst(); rawS.removeFirst()
        } else { pw.append(raw); side.append(mid) }
        count += 1
        if pw.count > 1000 { pw.removeFirst(200); side.removeFirst(200) }
        guard pw.count > Self.ahead else { return }
        let i = pw.count - 1 - Self.ahead
        if count % 5 == 0 || amp2 == 0 { estimate(i) }
        emit(i)
    }

    private func estimate(_ i: Int) {
        func pct(_ a: Int, _ b: Int, _ q: Double, _ v: [Double]) -> Double {
            let s = v[max(0, a)...min(v.count - 1, b)].sorted()
            return s[min(s.count - 1, Int(Double(s.count) * q))]
        }
        let e = pw.count - 1
        let sd = side[max(0, i - 500)...e]
        sideSlow = sd.reduce(0, +) / Double(sd.count)
        // worst case for the percentile: steady carrier → high noise → silent channel
        let q = pct(i - 600, e, 0.2, pw) / 0.45
        noise2 = max(min(sideSlow, 4 * pct(i - 500, e, 0.5, side)), q, 1e-14)
        // three time scales: the shortest follows fast QSB, the others hold through pauses
        let near = pct(i - Tune.near, i + Tune.near, 0.88, pw)
        let mid = pct(i - Self.ahead, e, 0.88, pw)
        let far = pct(i - 600, e, 0.85, pw)
        amp2 = max(near, Tune.mid * mid, Tune.far * far)
        snr = 10 * log10(max(max(amp2, far) / noise2 - 1, 0.01) * enbw / 2500)
    }

    private func emit(_ i: Int) {
        // instantaneous noise: during a static crash the sides rise and the evidence drops to zero
        let a = max(0, i - 2), b = min(side.count - 1, i + 2)
        let inst = side[a...b].reduce(0, +) / Double(b - a + 1)
        let n0 = max(noise2, 0.8 * inst) + Tune.floor * amp2
        let x = pw[i] / n0
        // under a static crash s falls towards 0 and the verdict becomes "don't know", not "key up"
        let base = noise2 + Tune.floor * amp2
        let s = max(amp2 / base, Tune.smin) * (base / n0)
        // uncertain amplitude (QSB): mixture of three hypotheses
        var m = -Double.infinity
        for (g, lw) in [(0.5, -1.4), (1.0, -0.7), (1.8, -1.4)] {
            let sg = s * g
            let v = lw - sg + logI0(2 * (x * sg).squareRoot())
            m = m > v ? m + log1p(exp(v - m)) : v + log1p(exp(m - v))
        }
        let llr = max(-Tune.clipN, min(Tune.clipP, m)) * enbw / Self.rate * Tune.k
        level = min(1, max(0, 0.5 + m / 14))
        vit.step(llr)
        // key down for more than 1.3 s: it is a carrier (tune-up, beacon), not a dash
        if m > 0 { held += 1 + gap; gap = 0 } else { gap += 1; if gap > 10 { held = 0; gap = 0 } }
        if held > 325 {
            if let l = carriers.last, l.lowerBound == vit.t - held { carriers.removeLast() }
            carriers.append(vit.t - held...vit.t); if carriers.count > 20 { carriers.removeFirst() }
        }
        scoreHist.append(vit.best)
        if scoreHist.count > 1500 { scoreHist.removeFirst(500) }
    }

    /// Evidence accumulated per second over the last ~5 s: measures how well the CW model explains the signal.
    var quality: Double {
        guard scoreHist.count > 100 else { return 0 }
        let k = min(1250, scoreHist.count - 1)
        return (scoreHist.last! - scoreHist[scoreHist.count - 1 - k]) / Double(k) * Self.rate
    }
}
