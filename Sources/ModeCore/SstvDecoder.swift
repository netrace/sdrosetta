import Foundation

/// Audio demodulated around 1750 Hz, with absolute positions: used by SSTV and weather fax.
final class FmTrack {
    static let center = 1750.0
    let center: Double
    private(set) var z: [C] = [], z0 = 0                   // z0: absolute sample of z[0]
    private var raw: [Float] = []
    private let win: [Float] = { let w = hann(14), s = w.reduce(0, +); return w.map { $0 / s } }()
    var end: Int { z0 + z.count }

    init(_ x: [Float], from: Int, center: Double = FmTrack.center) { self.center = center; z0 = from + win.count / 2; raw = x; grow() }
    func add(_ x: [Float]) { raw += x; grow() }
    /// `raw` always begins half a filter before the next sample to compute.
    private func grow() {
        guard raw.count > win.count + 1 else { return }
        let b = baseband(raw, center, win, step: 1), first = end - win.count / 2
        // the phase restarts from zero at each piece: it is brought back to the absolute one
        let p = -2 * Double.pi * (center * Double(first) / FS).truncatingRemainder(dividingBy: 1), w = C(re: Float(cos(p)), im: Float(sin(p)))
        z += b.map { $0 * w }; raw.removeFirst(b.count)
    }
    func drop(before k: Int) { let n = min(max(0, k - z0), z.count); if n > 80_000 { z.removeFirst(n); z0 += n } }
    /// Average frequency between two instants (in absolute samples), weighted by amplitude.
    @inline(__always) func freq(_ a: Double, _ b: Double) -> Float {
        let i = max(1, Int(a.rounded()) - z0), j = min(z.count, max(i + 1, Int(b.rounded()) - z0)); guard i < j else { return 0 }
        var re: Float = 0, im: Float = 0
        for k in i..<j { let u = z[k], v = z[k - 1]; re += u.re * v.re + u.im * v.im; im += u.im * v.re - u.re * v.im }
        return Float(center) + atan2f(im, re) * Float(FS / (2 * .pi))
    }
    /// How much the stretch is a pure tone at `f`: 1 entirely, about 0 otherwise.
    func purity(_ a: Int, _ n: Int, _ f: Double) -> Float {
        let i = a - z0; guard i >= 0, i + n <= z.count else { return 0 }
        let w = -2 * Double.pi * (f - center) / FS, d = C(re: Float(cos(w)), im: Float(sin(w)))
        var r = C(re: 1, im: 0), s = C(), e: Float = 1e-20
        for k in i..<i + n { s = s + z[k] * r; e += z[k].mag2; r = r * d }
        return s.mag2 / (Float(n) * e)
    }
}

/// SSTV images. It starts from the VIS code or, with the image already under way, from the recognised line period:
/// then it goes back in the audio memory to where the sync was already present.
final class SstvDecoder {
    enum Kind { case gbr(scottie: Bool), robot36, robot72, pd }
    struct Mode { var name: String, kind: Kind, period: Double, sync: Double, scan: Double, width: Int, height: Int
        var perLine: Int { if case .pd = kind { return 2 }; return 1 } }                // image rows for each pulse
    /// Durations in milliseconds, from the public descriptions of the modes.
    static let modes: [Mode] = {
        let p = Dictionary(uniqueKeysWithValues: Picture.sstv)
        func m(_ n: String, _ k: Kind, _ s: Double, _ c: Double, _ w: Int, _ h: Int) -> Mode { Mode(name: n, kind: k, period: p[n]!, sync: s, scan: c, width: w, height: h) }
        return [m("Martin M1", .gbr(scottie: false), 4.862, 146.432, 320, 256), m("Martin M2", .gbr(scottie: false), 4.862, 73.216, 320, 256),
                m("Scottie S1", .gbr(scottie: true), 9, 138.24, 320, 256), m("Scottie S2", .gbr(scottie: true), 9, 88.064, 320, 256), m("Scottie DX", .gbr(scottie: true), 9, 345.6, 320, 256),
                m("Robot 36", .robot36, 9, 88, 320, 240), m("Robot 72", .robot72, 9, 138, 320, 240),
                m("PD50", .pd, 20, 91.52, 320, 256), m("PD90", .pd, 20, 170.24, 320, 256), m("PD120", .pd, 20, 121.6, 640, 496), m("PD160", .pd, 20, 195.584, 512, 400),
                m("PD180", .pd, 20, 183.04, 640, 496), m("PD240", .pd, 20, 244.48, 640, 496), m("PD290", .pd, 20, 228.8, 800, 616)]
    }()

    private struct Job {
        var m: Mode, img: RadioImage, first: Double, period: Double      // absolute samples of the first pulse, samples per line
        var marks: [(n: Int, at: Double, q: Float)] = [], next = 0, exact: Bool, ref: Float,        // ref: typical strength of a pulse of this image
            shift = 0.0, drawn = (0.0, 0.0), told = 0, odd = 0
    }
    private var fm: FmTrack?, job: Job?, nextID = 1, ended = -1.0
    private(set) var busy: String?          // mode of the current image

    /// `history`: recent audio ending at time `now` (absolute samples); `header`: VIS code and sample at which it ends.
    func push(_ new: [Float], now: Int, history: () -> [Float], period: String?, header: (String, Int)?) -> [RadioImage] {
        var out: [RadioImage] = []
        fm?.add(new)
        if let h = header, let m = Self.modes.first(where: { $0.name == h.0 }), job == nil || abs(Double(h.1) - job!.first) > 2 * FS {
            if var j = job { finish(&j); if j.told > 0 { out.append(j.img) } }
            open(m, now, history, vis: h.1)
        } else if job == nil, let p = period, let m = Self.modes.first(where: { $0.name == p }) { open(m, now, history, vis: nil) }
        guard var j = job, let fm else { busy = nil; return out }
        follow(&j, fm)
        // consecutive lines without a pulse: the transmission is over
        let wait = max(8, Int(5 * FS / j.period)), tail = j.marks.suffix(wait)       // a fade can last a few seconds
        let lost = tail.count == wait && tail.reduce(0) { $0 + $1.q } < 0.5 * j.ref * Float(wait)
        let lines = j.m.height / j.m.perLine, full = j.next >= lines
        if lost {
            let last = j.marks[max(0, Self.edge(j.marks.map(\.q), j.ref) - 1)].n
            j.next = min(j.next, last + 1)
        }
        let good = j.marks.filter { $0.q > 0.6 * j.ref }.count
        if good >= 8, good * 2 > j.marks.count {
            draw(&j, fm)
            if lost || full { finish(&j) }
            if j.img.rows > j.told || j.img.done { j.told = j.img.rows; out.append(j.img) }
        }
        if lost || full || (good < 4 && j.marks.count > 14) {
            if j.told > 0, !j.img.done { finish(&j); out.append(j.img) }
            job = nil; self.fm = nil; busy = nil; ended = j.first + (Double(j.next) + 0.5) * j.period } else { job = j; busy = j.m.name; fm.drop(before: Int(j.first) - 16000) }
        return out
    }
    private func finish(_ j: inout Job) { j.img.done = true }

    private func open(_ m: Mode, _ now: Int, _ history: () -> [Float], vis: Int?) {
        let x = history(), from = now - x.count, f = FmTrack(x, from: from), P = m.period * FS / 1000, s = Int(m.sync * FS / 1000)
        fm = f; job = nil
        func new(_ first: Double, _ exact: Bool, _ ref: Float) { job = Job(m: m, img: RadioImage(id: nextID, mode: "SSTV " + m.name, start: first / FS, width: m.width, height: m.height, rows: 0, color: true, pixels: [UInt8](repeating: 0, count: m.width * m.height * 3)), first: first, period: P, exact: exact, ref: ref); nextID += 1 }
        if let v = vis {
            var a = Double(v); if case .gbr(true) = m.kind { a += (9 + 1.5 + m.scan + 1.5 + m.scan) * FS / 1000 }
            new(a, true, 0.6); return
        }
        // phase: where the pulses fall in the last seconds
        let k = min(12, max(4, Int(9 * FS / P))), base = f.end - Int(Double(k) * P) - s; guard base > max(f.z0, Int(ended)) else { fm = nil; return }
        var fold: [Float] = []
        for o in stride(from: 0, to: Int(P), by: 6) {
            var q: Float = 0; for n in 0..<k { q += min(0.9, f.purity(base + o + Int(Double(n) * P), s, 1200)) }
            fold.append(q / Float(k))
        }
        let i = fold.indices.max { fold[$0] < fold[$1] }!, ref = fold[i]
        guard ref > 0.3, ref > 2 * fold.sorted()[fold.count / 2] else { fm = nil; return }
        // backwards as long as there are pulses, following the clock offset
        var at = Double(base + i * 6) + Double(k) * P, step = P, seen: [(Double, Float)] = []
        while at - step > Double(max(f.z0, Int(ended) + 1)) {
            let e = at - step, (d, q) = peak(f, e, s, 12, 0)
            at = e; if q > 0.6 * ref { at += 0.4 * d; step -= 0.02 * d }
            seen.append((at, q)); if seen.count >= 10, seen.suffix(10).reduce(0, { $0 + $1.1 }) < 5 * ref { break }
        }
        let n = Self.edge(seen.map(\.1), ref); if n > 0 { new(seen[n - 1].0, false, ref) } else { fm = nil }
    }
    /// How many pulses, counting from the first, belong to the image: the point where they go from strong to weak.
    private static func edge(_ q: [Float], _ ref: Float) -> Int {
        var s: Float = 0, top: (Float, Int) = (0, 0)
        for (i, v) in q.enumerated() { s += min(v, ref) - 0.6 * ref; if s > top.0 { top = (s, i + 1) } }
        return top.1
    }
    /// Offset and strength of the pulse nearest to the expected instant.
    private func peak(_ f: FmTrack, _ at: Double, _ s: Int, _ reach: Int, _ shift: Double) -> (Double, Float) {
        var b: (Float, Int) = (0, 0)
        for d in stride(from: -reach, through: reach, by: 3) { let q = f.purity(Int(at.rounded()) + d, s, 1200 + shift); if q > b.0 { b = (q, d) } }
        for d in [b.1 - 2, b.1 - 1, b.1 + 1, b.1 + 2] { let q = f.purity(Int(at.rounded()) + d, s, 1200 + shift); if q > b.0 { b = (q, d) } }
        return (Double(b.1) + at.rounded() - at, b.0)
    }
    /// Pulses of the lines received, then the straight line that joins them all: position and true duration of the line.
    private func follow(_ j: inout Job, _ f: FmTrack) {
        let s = Int(j.m.sync * FS / 1000), lines = j.m.height / j.m.perLine
        while j.next < lines {
            let e = j.first + Double(j.next) * j.period
            guard e + 1.05 * j.period + 200 < Double(f.end) else { break }
            let (d, q) = peak(f, e, s, j.marks.count < 6 ? (j.exact ? 160 : 24) : j.marks.last!.q < 0.6 * j.ref ? 44 : 10, j.shift)
            j.marks.append((j.next, e + d, q)); j.next += 1
            if j.marks.count == 6 || j.next % 4 == 0 { fit(&j, f, s) }
        }
        fit(&j, f, s)
        if j.exact, j.marks.count >= 8 { let q = j.marks.map(\.q).sorted(); j.ref = max(0.3, min(0.9, q[q.count * 2 / 3])) }
    }
    private func fit(_ j: inout Job, _ f: FmTrack, _ s: Int) {
        let g = j.marks.filter { $0.q > 0.6 * j.ref }; guard g.count >= 5 else { return }
        var use = g
        for pass in 0..<3 {
            let w = use.reduce(0.0) { $0 + Double($1.q) }, mx = use.reduce(0.0) { $0 + Double($1.q) * Double($1.n) } / w, my = use.reduce(0.0) { $0 + Double($1.q) * $1.at } / w
            let xx = use.reduce(0.0) { $0 + Double($1.q) * pow(Double($1.n) - mx, 2) }, xy = use.reduce(0.0) { $0 + Double($1.q) * (Double($1.n) - mx) * ($1.at - my) }
            // as long as the lines are few the nominal duration is worth more than the measurement
            let nominal = j.m.period * FS / 1000, trust = 400.0
            let slope = (xy + trust * nominal) / (xx + trust)
            guard abs(slope / nominal - 1) < 0.004 else { return }
            j.period = slope; j.first = my - slope * mx
            if pass < 2 { use = g.filter { abs($0.at - j.first - Double($0.n) * j.period) < (pass == 0 ? 30 : 10) }; if use.count < 5 { return } }
        }
        let df = use.suffix(40).map { Double(f.freq($0.at + 6, $0.at + Double(s) - 6)) - 1200 }.sorted()
        if abs(df[df.count / 2]) < 80 { j.shift = df[df.count / 2] }
    }

    private func draw(_ j: inout Job, _ f: FmTrack) {
        // if the straight line has moved everything is redrawn, otherwise only the new rows
        let end = Double(j.next) * j.period, moved = abs(j.first - j.drawn.0) + abs(end - Double(j.next) * j.drawn.1) > 1.5
        let ms = FS / 1000, w = j.m.width, L = j.m.perLine, shift = Float(j.shift); var from = moved ? 0 : j.img.rows / L
        if case .robot36 = j.m.kind, moved || from % 2 == 1 { from = max(0, from - 1) }
        if moved { j.drawn = (j.first, j.period) }
        /// a strip of `ms` milliseconds, in values 0…255
        func strip(_ at: Double, _ dur: Double, _ n: Int) -> [Float] {
            let p = dur * ms * (j.period / (j.m.period * ms)) / Double(n), wide = max(p, 4), z = at + p * Double(n)
            return (0..<n).map { let c = min(max(at + (Double($0) + 0.5) * p, at + wide / 2), z - wide / 2); return min(255, max(0, (f.freq(c - wide / 2, c + wide / 2) - shift - 1500) * 255 / 800)) }
        }
        func rgb(_ y: Float, _ ry: Float, _ by: Float) -> (Float, Float, Float) { (y + 1.402 * (ry - 128), y - 0.714 * (ry - 128) - 0.344 * (by - 128), y + 1.772 * (by - 128)) }
        func put(_ row: Int, _ r: [Float], _ g: [Float], _ b: [Float]) {
            guard row < j.m.height else { return }
            for i in 0..<w { let o = (row * w + i) * 3; j.img.pixels[o] = UInt8(min(255, max(0, r[i]))); j.img.pixels[o + 1] = UInt8(min(255, max(0, g[i]))); j.img.pixels[o + 2] = UInt8(min(255, max(0, b[i]))) }
        }
        func yuv(_ row: Int, _ y: [Float], _ ry: [Float], _ by: [Float]) {
            let v = (0..<w).map { i in rgb(y[i], ry[i * ry.count / w], by[i * by.count / w]) }; put(row, v.map(\.0), v.map(\.1), v.map(\.2))
        }
        if case .robot36 = j.m.kind, j.odd == 0 {      // the separator tells which of the two lines carries the red
            var v = 0; for n in 0..<j.next { let t = j.first + Double(n) * j.period + 100.5 * ms, q = f.freq(t, t + 3.5 * ms) - shift; if q > 1200, q < 2600 { v += (q < 1900) == (n % 2 == 0) ? 1 : -1 } }
            if j.next > 20 { j.odd = v >= 0 ? 1 : -1 }
        }
        for n in from..<max(from, j.next) {
            let t = j.first + Double(n) * j.period, c = j.m.scan
            switch j.m.kind {
            case .gbr(let scottie):
                let g = strip(scottie ? t - (2 * c + 1.5) * ms : t + (j.m.sync + 0.572) * ms, c, w), b = strip(scottie ? t - c * ms : t + (j.m.sync + 2 * 0.572 + c) * ms, c, w)
                put(n, strip(scottie ? t + (j.m.sync + 1.5) * ms : t + (j.m.sync + 3 * 0.572 + 2 * c) * ms, c, w), g, b)
            case .robot72:
                yuv(n, strip(t + 12 * ms, c, w), strip(t + 156 * ms, 69, 160), strip(t + 231 * ms, 69, 160))
            case .robot36:
                let y = strip(t + 12 * ms, c, w), k = strip(t + 106 * ms, 44, 160), red = (n % 2 == 0) == (j.odd >= 0)
                let o = n % 2 == 0 ? n + 1 : n - 1, u = o < j.next && o >= 0 ? strip(j.first + Double(o) * j.period + 106 * ms, 44, 160) : [Float](repeating: 128, count: 160)
                yuv(n, y, red ? k : u, red ? u : k)
            case .pd:
                let a = t + (j.m.sync + 2.08) * ms, ry = strip(a + c * ms, c, w), by = strip(a + 2 * c * ms, c, w)
                yuv(2 * n, strip(a, c, w), ry, by); yuv(2 * n + 1, strip(a + 3 * c * ms, c, w), ry, by)
            }
        }
        j.img.rows = j.next * L; j.img.start = j.first / FS
    }
}
