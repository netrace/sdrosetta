import Foundation
import Vectors

let FS = 8000.0

struct C { var re: Float = 0, im: Float = 0
    @inline(__always) var mag2: Float { re * re + im * im }
    @inline(__always) var mag: Float { mag2.squareRoot() }
    @inline(__always) static func * (a: C, b: C) -> C { C(re: a.re * b.re - a.im * b.im, im: a.re * b.im + a.im * b.re) }
    @inline(__always) static func + (a: C, b: C) -> C { C(re: a.re + b.re, im: a.im + b.im) }
    @inline(__always) var conj: C { C(re: re, im: -im) }
    @inline(__always) var unit: C { let m = max(mag, 1e-20); return C(re: re / m, im: im / m) }
}

/// Power spectrum of a stretch of real signal, zero-padded to a power of 2.
final class Spec {
    let n: Int, hz: Double
    private let setup: FFTSetup, lg: vDSP_Length
    private var re: [Float], im: [Float], buf: [Float]
    init(_ n: Int) {
        self.n = n; hz = FS / Double(n); lg = vDSP_Length(n.trailingZeroBitCount)
        setup = vDSP_create_fftsetup(lg, FFTRadix(kFFTRadix2))!
        re = [Float](repeating: 0, count: n / 2); im = re; buf = [Float](repeating: 0, count: n)
    }
    deinit { vDSP_destroy_fftsetup(setup) }
    static func fitting(_ len: Int, pad: Int) -> Spec {
        var n = 64; while n < len * pad { n *= 2 }
        return Spec(n)
    }
    func power(_ x: UnsafePointer<Float>, _ len: Int, window: [Float]? = nil) -> [Float] {
        vDSP_vclr(&buf, 1, vDSP_Length(n))
        if let w = window { vDSP_vmul(x, 1, w, 1, &buf, 1, vDSP_Length(len)) }
        else { buf.withUnsafeMutableBufferPointer { $0.baseAddress!.update(from: x, count: len) } }
        var out = [Float](repeating: 0, count: n / 2)
        re.withUnsafeMutableBufferPointer { r in im.withUnsafeMutableBufferPointer { m in
            var s = DSPSplitComplex(realp: r.baseAddress!, imagp: m.baseAddress!)
            buf.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, vDSP_Length(n / 2)) }
            vDSP_fft_zrip(setup, &s, 1, lg, FFTDirection(FFT_FORWARD))
            m[0] = 0
            vDSP_zvmags(&s, 1, &out, 1, vDSP_Length(n / 2))
        } }
        return out
    }
}

func hann(_ n: Int) -> [Float] { (0..<n).map { Float(0.5 - 0.5 * cos(2 * .pi * (Double($0) + 0.5) / Double(n))) } }

/// Moves `fc` to zero, filters with `win` and decimates by `step`.
func baseband(_ x: [Float], _ fc: Double, _ win: [Float], step: Int) -> [C] {
    let n = x.count, L = win.count
    guard n > L else { return [] }
    var a = [Float](repeating: 0, count: n), b = a
    let w = 2 * Double.pi * fc / FS
    var c = 1.0, s = 0.0; let dc = cos(w), ds = sin(w)
    for i in 0..<n {
        a[i] = x[i] * Float(c); b[i] = -x[i] * Float(s)
        let t = c * dc - s * ds; s = c * ds + s * dc; c = t
        if i & 4095 == 0 { let m = 1 / (c * c + s * s).squareRoot(); c *= m; s *= m }
    }
    let m = (n - L) / step
    var ra = [Float](repeating: 0, count: m), rb = ra
    vDSP_desamp(a, step, win, &ra, vDSP_Length(m), vDSP_Length(L))
    vDSP_desamp(b, step, win, &rb, vDSP_Length(m), vDSP_Length(L))
    return (0..<m).map { C(re: ra[$0], im: rb[$0]) }
}

extension Array where Element == Float {
    var median: Float { pct(0.5) }
    /// percentile by partial selection: no need to sort everything
    func pct(_ p: Double) -> Float {
        if isEmpty { return 0 }
        var v = self; let k = Swift.min(count - 1, Int(Double(count) * p))
        return v.withUnsafeMutableBufferPointer { b in
            var lo = 0, hi = b.count - 1
            while lo < hi {
                let x = b[(lo + hi) / 2]; var i = lo, j = hi
                while i <= j {
                    while b[i] < x { i += 1 }; while b[j] > x { j -= 1 }
                    if i <= j { b.swapAt(i, j); i += 1; j -= 1 }
                }
                if k <= j { hi = j } else if k >= i { lo = i } else { break }
            }
            return b[k]
        }
    }
    var mean: Float { isEmpty ? 0 : reduce(0, +) / Float(count) }
}

/// Removes the strongest steady carriers (heterodynes): they stay listed separately and do not cover the signals underneath.
func notch(_ x: [Float], _ psd: Psd) -> (clean: [Float], tones: [Double]) {
    var c: [(f: Double, p: Float)] = []
    for k in psd.bin(230)..<psd.bin(3250) {
        let v = psd.p[k]
        guard v >= psd.p[k - 1], v > psd.p[k + 1], Double(v) > 25 * max(psd.avg(Double(k - 9) * psd.hz, Double(k - 5) * psd.hz), psd.avg(Double(k + 5) * psd.hz, Double(k + 9) * psd.hz)) else { continue }
        c.append((Double(k) * psd.hz, v))
    }
    var out = x, tones: [Double] = []
    let step = 200, L = 1600, w = [Float](repeating: 1 / Float(L), count: L)
    for (f, p) in c.sorted(by: { $0.p > $1.p }).prefix(4) {
        // two twin lines one symbol rate apart are an idle PSK, not carriers
        if c.contains(where: { o in o.f != f && o.p > p / 3 && o.p < p * 3 && [31.25, 62.5, 125, 250].contains { abs(abs(o.f - f) - $0) < 5 } }) { continue }
        let b = baseband(out, f, w, step: step)
        guard b.count > 20 else { continue }
        let m = b.map { $0.mag }, avg = m.mean
        let sd = m.map { ($0 - avg) * ($0 - avg) }.mean.squareRoot()
        guard sd < 0.16 * avg, m.min()! > 0.5 * avg else { continue }
        tones.append(f)
        let W = 2 * Double.pi * f / FS
        for i in out.indices {
            let u = max(0, min(Double(b.count - 1) - 0.001, (Double(i) - Double(L) / 2) / Double(step))), j = Int(u), a = Float(u - Double(j))
            let re = b[j].re * (1 - a) + b[j + 1].re * a, im = b[j].im * (1 - a) + b[j + 1].im * a
            out[i] -= 2 * (re * Float(cos(W * Double(i))) - im * Float(sin(W * Double(i))))
        }
    }
    return (out, tones)
}

/// How far the given name can be trusted.
public enum Certainty: Int, Comparable, Sendable {
    case described = 0   // measurements only, mode unknown
    case probable = 1    // compatible signal structure
    case verified = 2    // sync or check code confirmed
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public struct Hit: Sendable {
    public var mode: String
    public var lo: Double, hi: Double          // audio Hz
    public var certainty: Certainty
    public var score: Double                   // 0…1, for equal certainty
    public var detail = ""
    public var text = ""
    public var snr = Double.nan
    /// Where the centre of the channel falls in the audio, when the signal says it (the reference frequency of DRM, from its pilots) and it is not the middle of what is heard.
    public var reference: Double? = nil
    public var center: Double { (lo + hi) / 2 }
    func overlaps(_ o: Hit) -> Bool {
        let w = min(hi, o.hi) - max(lo, o.lo)
        return w > 0.3 * min(hi - lo, o.hi - o.lo)
    }
}

/// Average spectrum of the last stretch, to find the candidates and measure the SNR.
struct Psd {
    static let n = 2048
    let hz = FS / Double(Psd.n)
    var p: [Float] = [], floor: [Float] = [], pass: [Bool] = [], passWidth = 0.0
    private var cum: [Double] = [0]
    init(_ x: [Float], _ spec: Spec) {
        let w = hann(Psd.n), hop = Psd.n / 2
        p = [Float](repeating: 0, count: Psd.n / 2)
        var c: Float = 0, i = 0
        x.withUnsafeBufferPointer { b in
            while i + Psd.n <= b.count {
                let q = spec.power(b.baseAddress! + i, Psd.n, window: w)
                vDSP_vadd(p, 1, q, 1, &p, 1, vDSP_Length(p.count)); c += 1; i += hop
            }
        }
        var k = 1 / max(c, 1); vDSP_vsmul(p, 1, &k, &p, 1, vDSP_Length(p.count))
        for v in p { cum.append(cum.last! + Double(v)) }
        // what the radio lets through: within 33 dB of the strongest stretch, ignoring narrow lines.
        // Outside there are only residues and images of the signal, not to be mistaken for stations.
        let sm = Int(70 / hz), i0 = Int(200 / hz), i1 = Int(3350 / hz)
        var med = [Float](repeating: 0, count: p.count)
        for k in stride(from: i0, to: i1, by: 6) { let v = Array(p[(k - sm)...(k + sm)]).median; for j in k..<min(k + 6, p.count) { med[j] = v } }
        let top = med.max()!
        pass = med.map { $0 > top / 2000 }
        passWidth = Double(pass.filter { $0 }.count) * hz
        // noise: low percentile within ±350 Hz, counting only the passband
        let h = Int(350 / hz), ref = Array(zip(p, pass).filter { $0.1 }.map { $0.0 }).pct(0.2)
        floor = p
        for k in stride(from: 0, to: p.count, by: 8) {
            let v = (max(0, k - h)..<min(p.count, k + h)).filter { pass[$0] && p[$0] > ref / 8 }.map { p[$0] }.pct(0.2) * 1.15
            for j in k..<min(k + 8, p.count) { floor[j] = max(v == 0 ? ref : v, 1e-14) }
        }
    }
    func passes(_ f: Double) -> Bool { pass[bin(f)] }
    func bin(_ f: Double) -> Int { min(p.count - 1, max(0, Int((f / hz).rounded()))) }
    /// average power per bin between two frequencies
    func avg(_ a: Double, _ b: Double) -> Double {
        let i = bin(a), j = max(i, bin(b))
        return (cum[j + 1] - cum[i]) / Double(j + 1 - i)
    }
    func snr(_ a: Double, _ b: Double) -> Double {
        let i = bin(a), j = max(i, bin(b))
        let fl = Double(floor[(i + j) / 2]), s = (cum[j + 1] - cum[i]) - fl * Double(j + 1 - i)
        return s > 0 && fl > 0 ? 10 * log10(s / (fl * 2500 / hz)) : .nan      // signal already over: nothing to measure
    }
}
