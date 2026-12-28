import Accelerate
import Foundation

/// Lets only one band through, at any sample rate and in pieces of any length. It can also turn a voice the right way up (LSB heard in USB) or take it off its carrier (AM).
public final class BandLens {
    public enum Kind: Sendable, Equatable { case plain, lower, am }
    public let lo: Double, hi: Double, rate: Double, kind: Kind
    private let taps: [Float], back: Double, center: Double, level: Bool
    private var tailI: [Float], tailQ: [Float], down = 0.0, up = 0.0, dc: Float = 0, whole: Float = 0, inside: Float = 0, gain: Float = 1

    /// `level`: what is left sounds about as loud as the whole did. With `lower` the upper edge is where the carrier would be.
    public init(lo: Double, hi: Double, rate: Double, kind: Kind = .plain, level: Bool = false) {
        self.lo = lo; self.hi = hi; self.rate = rate; self.kind = kind; self.level = level; center = (lo + hi) / 2
        let half = min(max(25, (hi - lo) / 2), 0.45 * rate), n = max(101, Int(rate * 0.05) | 1)
        var w = (0..<n).map { i -> Float in let t = Double(i - n / 2), v = 2 * half / rate, a = Double.pi * v * t; return Float((t == 0 ? 1 : sin(a) / a) * v) }
        let h = hann(n); for i in 0..<n { w[i] *= h[i] }
        taps = w; tailI = [Float](repeating: 0, count: n - 1); tailQ = tailI; back = kind == .lower ? hi - center : center
    }
    public func push(_ x: [Float]) -> [Float] {
        guard !x.isEmpty else { return [] }
        let n = x.count, dn = 2 * Double.pi * center / rate, un = 2 * Double.pi * back / rate
        var i = tailI, q = tailQ; i.reserveCapacity(i.count + n); q.reserveCapacity(q.count + n)
        for k in 0..<n { let a = down + dn * Double(k); i.append(x[k] * Float(cos(a))); q.append(-x[k] * Float(sin(a))) }
        var a = [Float](repeating: 0, count: n), b = a
        vDSP_conv(i, 1, taps, 1, &a, 1, vDSP_Length(n), vDSP_Length(taps.count)); vDSP_conv(q, 1, taps, 1, &b, 1, vDSP_Length(n), vDSP_Length(taps.count))
        tailI = Array(i.suffix(taps.count - 1)); tailQ = Array(q.suffix(taps.count - 1))
        var y = [Float](repeating: 0, count: n); let s: Float = kind == .lower ? 1 : -1, slow = Float(1 / (0.05 * rate))
        if kind == .am { for k in 0..<n { let m = 2 * (a[k] * a[k] + b[k] * b[k]).squareRoot(); dc += (m - dc) * slow; y[k] = m - dc } }
        else { for k in 0..<n { let p = up + un * Double(k); y[k] = 2 * (a[k] * Float(cos(p)) + s * b[k] * Float(sin(p))) } }
        down = (down + dn * Double(n)).truncatingRemainder(dividingBy: 2 * .pi); up = (up + un * Double(n)).truncatingRemainder(dividingBy: 2 * .pi)
        if level { even(x, &y) }
        return y
    }
    /// Quick to turn down, slow to turn up: the pauses of Morse must not fill with noise.
    private func even(_ x: [Float], _ y: inout [Float]) {
        var p: Float = 0, q: Float = 0; vDSP_measqv(x, 1, &p, vDSP_Length(x.count)); vDSP_measqv(y, 1, &q, vDSP_Length(y.count))
        let t = Float(Double(x.count) / rate), fast = min(1, t / 0.08), slow = min(1, t / 3)
        whole = whole == 0 ? p : whole + (p - whole) * (p > whole ? fast : slow); inside = inside == 0 ? q : inside + (q - inside) * (q > inside ? fast : slow)
        let want = min(10, max(1, (whole / max(inside, 1e-12)).squareRoot())), from = gain, step = (want - from) / Float(y.count); gain = want
        for k in y.indices { y[k] = max(-0.98, min(0.98, y[k] * (from + step * Float(k)))) }
    }
}
