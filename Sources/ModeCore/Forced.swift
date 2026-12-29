import Accelerate
import Foundation

/// Decoding requested by the user: a hand-picked band and a mode, or "find it yourself" inside that band.
/// Thresholds are loose here, because whoever is looking has already decided that something is there: what comes out is always marked as unverified.
public final class ForcedReader {
    public enum State: Equatable, Sendable { case searching, reading(String), noReader(String) }
    /// Modes that can be imposed, in groups: everything the program can read.
    public static let modes: [(group: String, names: [String])] = [("Voce", ["Voce", "Voce LSB", "Voce AM"])] + streams + [("Militari", StanagReader.modes + [MilReader.mode, Mil110C.mode])] + SelfReader.groups
        + (Codec2.api == nil ? [] : [("Voce digitale", FreeDvReader.codes.keys.sorted())])
    /// Those that follow one signal without an error check: the ones worth proposing for a signal of the same width.
    static let streams: [(group: String, names: [String])] = [
        ("Telegrafia", ["CW", "Feld Hell"]),
        ("Telescrivente", ["RTTY 45", "RTTY 50", "RTTY 75", "RTTY 100", "SITOR-B / NAVTEX"]),
        ("PSK", ["PSK31", "PSK63", "PSK125", "PSK250", "PSK500", "QPSK31", "QPSK63", "QPSK125", "QPSK250"]),
        ("MFSK", ["MFSK8", "MFSK16", "MFSK31", "MFSK32", "MFSK64", "MFSK128"] + Mfsk.speeds.map { "DominoEX / THOR " + $0.2 }),
        ("Olivia", walsh.map { "Olivia " + $0 }),
        ("Contestia", walsh.map { "Contestia " + $0 }),
        ("MT63 e Throb", ["MT63-500", "MT63-1000", "MT63-2000"] + Throb.plans.map(\.name)),
        ("PSK con correzione", PskR.plans.map(\.0)),
        ("Immagini", ["Meteofax 120", "Meteofax 60", "Meteofax 90", "Meteofax 240"] + SstvDecoder.modes.map { "SSTV " + $0.name }),
    ]
    private static let walsh = ["4/125", "4/250", "4/500", "8/250", "8/500", "8/1000", "16/500", "16/1000", "16/2000", "32/1000", "32/2000", "64/2000"]
    /// Voice as it is, turned over (LSB heard in USB: the right edge is the carrier) or on its carrier.
    public static func voice(_ m: String?) -> BandLens.Kind? { m == "Voce" ? .plain : m == "Voce LSB" ? .lower : m == "Voce AM" ? .am : nil }
    /// Modes that give one message per row.
    public static func rows(_ m: String?) -> Bool { m.map(SelfReader.handles) ?? false }
    /// Seconds already gone by that are worth reading again.
    static func past(_ m: String?) -> Double {
        guard let m else { return 60 }
        if voice(m) != nil || m.hasPrefix("FreeDV") { return 5 }          // the voice of before has already been transcribed
        return m.hasPrefix("SSTV") || m.hasPrefix("Meteofax") || SelfReader.handles(m) ? 150 : 60
    }
    /// The mode to propose for an already recognised signal, if it can be imposed here.
    public static func offer(_ m: String) -> String? {
        if let n = modes.lazy.flatMap(\.names).first(where: { $0 == m }) { return n }
        if m.hasPrefix("MT63-") { return "MT63-" + m.dropFirst(5).prefix { $0.isNumber } }
        if m.hasPrefix("DominoEX ") || m.hasPrefix("THOR ") { return "DominoEX / THOR " + m.split(separator: " ")[1] }
        return ["Meteofax": "Meteofax 120", "Radio AM": "Voce AM", "Voce o altro non digitale": "Voce", "WWVH": "WWV", "MSK 200": "DGPS"][m]
    }
    /// Typical width (Hz): used to draw the band when only the mode is chosen.
    public static func width(_ m: String) -> Double {
        if voice(m) != nil { return m == "Voce AM" ? 3000 : 2500 }; if let w = SelfReader.width(m) { return w }; if m.hasPrefix("FreeDV") { return 1200 }
        if m == "CW" { return 100 }; if m == "Feld Hell" { return 350 }; if m.hasPrefix("RTTY") || m.hasPrefix("SITOR") { return 270 }
        if m.hasPrefix("PSK") || m.hasPrefix("QPSK"), let r = Double(m.drop { !$0.isNumber }.prefix { $0.isNumber }) { return 2 * r }
        if m.hasPrefix("MT63-"), let w = Double(m.dropFirst(5)) { return w }
        if let p = Throb.plan(m) { return Double(p.n) * Double(p.gap) }
        if let p = ToneReader.plan(m) { return Double(p.tones) * p.spacing }
        if let w = m.split(separator: "/").last.flatMap({ Double($0) }) { return w }
        return m.hasPrefix("Meteofax") || m.hasPrefix("SSTV") ? 1200 : m.hasPrefix("STANAG") ? 2400 : 300
    }

    public let id: Int, asked: String?, lo: Double, hi: Double
    public private(set) var state = State.searching
    private var early: Reading?, name: String?, buf: [Float], end: Int, first: Double      // untouched audio up to `end` (absolute samples)
    private var text: (([Float]) -> String?)?, live: LiveText?, stanag: StanagReader?, picture: (([Float], Int) -> [RadioImage])?, said = "", freq: Double, only: Shifter?, own: SelfReader?, lens: BandLens?, dv: FreeDvReader?, sound: [Float] = []

    init(id: Int, mode: String?, lo: Double, hi: Double, audio: [Float], now: Int) {
        self.id = id; asked = mode; name = mode; self.lo = lo; self.hi = hi; buf = audio; end = now; first = Double(now - audio.count) / FS; freq = (lo + hi) / 2
    }

    /// Voice that came out since the last call, at 8 kHz: chosen by hand or FreeDV.
    func takeVoice() -> [Float] { defer { sound = [] }; return sound }
    var digital: Bool { dv != nil }
    /// `new` follows what was already given; the first time it may be empty.
    func push(_ new: [Float]) -> (Reading?, [RadioImage]) {
        buf += new; end += new.count; if buf.count > Int(150 * FS) { buf.removeFirst(buf.count - Int(150 * FS)) }
        guard buf.count > Int(3 * FS) else { return (nil, []) }
        var fed = new
        if name == nil { guard search() else { return (nil, []) } }
        guard let m = name else { return (nil, []) }
        if text == nil, live == nil, stanag == nil, picture == nil, own == nil, lens == nil, dv == nil { guard open(m) else { return (nil, []) }; fed = [] }
        if let l = lens { sound += l.push(fed); state = .reading(m); return (nil, []) }
        if let d = dv {
            let r = d.push(fed); sound += d.takeVoice(); state = d.synced ? .reading(m) : .searching
            return (r.flatMap { reading(m, $0.text, $0.detail) }, [])
        }
        if let o = own { let t = o.push(fed); if !t.isEmpty { state = .reading(m) }; return (reading(m, t, ""), []) }
        if let p = picture { let g = p(fed, end); if !g.isEmpty { state = .reading(m) }; return (nil, g) }
        if let s = stanag {
            if !fed.isEmpty { s.push(fed) }
            if s.over { stanag = nil; state = .searching; return (nil, []) }
            state = .reading(m); return (reading(m, s.text, s.detail), [])
        }
        if !fed.isEmpty, let o = only { fed = o.push(fed) }
        if let l = live {
            let r = l.push(fed) ?? early; early = nil; if l.over { live = nil; state = .searching } else { state = .reading(l.mode) }
            guard let r else { return (nil, []) }
            freq = r.freq; return (reading(l.mode, r.text, r.detail), [])
        }
        guard let t = text?(fed) else { return (nil, []) }
        if !t.isEmpty { state = .reading(m) }
        return (reading(m, t, ""), [])
    }
    private func reading(_ m: String, _ t: String, _ d: String) -> Reading? {
        guard !t.isEmpty, t != said else { return nil }; said = t
        var r = Reading(id: id, mode: m, start: max(0, first), freq: freq, snr: nil, text: t, from: nil, to: nil, grid: nil); r.detail = d; r.checked = false; r.done = false; r.forced = true; return r
    }

    /// Without a chosen mode: the recognisers look only at the isolated band, so a stronger neighbour neither covers nor confuses.
    private func search() -> Bool {
        let x = Self.isolate(Array(buf.suffix(Int(10 * FS))), lo, hi), p = Psd(x, Spec(Psd.n))
        guard x.count > Int(6 * FS) else { return false }
        var h = Psk.find(x, p) + Fsk.find(x, p) + Mfsk.find(x, p) + Hell.find(x, p) + Picture.find(x, p)
        // modes with error correction are recognised by reading: worth more than plain PSK, which looks like them
        let m = Multi.find(x, p) { t in Self.isolate(Array(self.buf.suffix(Int(t * FS))), self.lo, self.hi) }
        if !m.isEmpty { h = m }
        if hi - lo > 1500 { h += Serial.find(x, p) }
        if hi - lo < 500 { let f = Self.peak(p, lo, hi); if let k = Morse.test(x, f, p) { h.append(k) } }
        h = h.filter { $0.center > lo - 20 && $0.center < hi + 20 }
        guard let b = h.filter({ $0.certainty >= .probable }).max(by: { ($0.certainty, $0.score) < ($1.certainty, $1.score) }) else {
            if hi - lo > 1200, Voice.present(x) { name = "Voce"; return true }
            return false
        }
        guard let n = Self.offer(b.mode) else { state = .noReader(b.mode); return false }
        name = n; freq = b.center; return true
    }

    private func open(_ m: String) -> Bool {
        if let k = Self.voice(m) { lens = BandLens(lo: lo, hi: hi, rate: FS, kind: k); sound += lens!.push(buf); return true }
        if SelfReader.handles(m) { own = SelfReader(m, lo: lo, hi: hi, audio: buf, now: end); return true }
        let tail = Array(buf.suffix(Int(10 * FS))), psd = Psd(tail, Spec(Psd.n))
        // text readers receive only the chosen band: that is why it is drawn
        let whole = m.hasPrefix("STANAG") || m.hasPrefix("SSTV") || m.hasPrefix("Meteofax"), room = m == "CW" ? 60.0 : 35
        if FreeDvReader.handles(m) {
            // the hand is not precise enough for the lock: the recogniser, if it sees it, gives the centre
            let c = Nomi.find(tail, psd).first { $0.mode.hasPrefix("FreeDV") && $0.center > lo && $0.center < hi }?.center ?? (lo + hi) / 2; freq = c
            dv = FreeDvReader(Hit(mode: m, lo: c - 600, hi: c + 600, certainty: .verified, score: 1), id: id, audio: buf, now: end); return dv != nil
        }
        only = whole ? nil : Shifter(lo - room, hi + room, 0); let x = only?.push(buf) ?? buf
        if m == "CW" {
            freq = Self.peak(psd, lo, hi); let r = CwReader(id: id, tone: freq, audio: x, trust: true)
            text = { if !$0.isEmpty { r.push($0) }; return r.text.trimmingCharacters(in: .whitespaces) }
        } else if m.hasPrefix("PSK") || m.hasPrefix("QPSK"), let n = Double(m.drop { !$0.isNumber }) {
            let R = n == 63 ? 62.5 : n == 31 ? 31.25 : n
            freq = stride(from: lo + R / 2, through: max(lo + R / 2, hi - R / 2), by: 2).max { psd.avg($0 - R / 2, $0 + R / 2) < psd.avg($1 - R / 2, $1 + R / 2) } ?? freq
            let r = PskStream(freq, R, quad: m.hasPrefix("Q")); text = { r.push($0) }; _ = r.push(x)
        } else if m.hasPrefix("RTTY"), let b = Double(m.dropFirst(5)) {
            let (f, s) = Self.pair(psd, lo, hi); freq = f; let r = RttyStream(f, s, b == 45 ? 45.45 : b); text = { r.push($0) }; _ = r.push(x)
        } else if m.hasPrefix("SITOR") {
            let (f, _) = Self.pair(psd, lo, hi); freq = f; var log = ""
            let r = SitorBReader(Hit(mode: m, lo: f - 135, hi: f + 135, certainty: .probable, score: 1), id: id, audio: [], now: 0)
            let take = { (n: [Float]) in if let g = r.push(n) { log = g.text } }
            for i in stride(from: 0, to: x.count, by: 20000) { take(Array(x[i..<min(x.count, i + 20000)])) }
            text = { if !$0.isEmpty { take($0) }; return log }
        } else if m == "Feld Hell" {
            // the text is drawn: it comes out as an image
            let f = (lo + hi) / 2, id = self.id, t0 = first
            picture = { [unowned self] _, end in
                guard let g = HellImage.draw(Array(self.buf.suffix(Int(60 * FS))), end: Double(end) / FS, f: f) else { return [] }
                return [RadioImage(id: id, mode: m, start: max(0, t0), width: g.width, height: g.height, rows: g.height, color: false, pixels: g.pixels, done: false)]
            }
        } else if m.hasPrefix("Meteofax"), let lpm = Int(m.dropFirst(9)) {
            // white is the strongest line at the top: it is moved to 2300 Hz even if the radio is tuned off to one side
            let white = Self.peak(psd, lo + 0.6 * (hi - lo), hi + 40), d = abs(white - 2300) < 25 ? 0 : 2300 - white, s = Shifter(lo - 60, hi + 60, d), fax = FaxDecoder(), id = self.id; var all: [Float] = []
            picture = { new, end in let y = s.push(all.isEmpty ? x : new); all = (all + y).suffix(Int(150 * FS)); return fax.push(y, now: end, history: { all }, lpm: lpm).map { Self.own($0, id, m) } }
        } else if m.hasPrefix("SSTV") {
            let c = (lo + hi) / 2, d = abs(c - 1750) < 200 ? 0 : 1750 - c, s = Shifter(lo - 80, hi + 80, d), tv = SstvDecoder(), n = String(m.dropFirst(5)), id = self.id; var all: [Float] = []
            picture = { new, end in let y = s.push(all.isEmpty ? x : new); all = (all + y).suffix(Int(150 * FS)); return tv.push(y, now: end, history: { all }, period: n, header: nil).map { Self.own($0, id, m) } }
        } else if m.hasPrefix("STANAG") {
            stanag = StanagReader(id: id, audio: Array(x.suffix(Int(40 * FS))), slow: m == StanagReader.modes[1]); return stanag != nil
        } else {
            // tones: someone drawing by hand is off by a few tones, so positions around the centre are tried
            let w = Self.width(m), c = (lo + hi) / 2, plan = ToneReader.plan(m), multi = Multi.handles(m) || m.hasPrefix("MT63")
            let parts = m.split(whereSeparator: { $0 == " " || $0 == "/" }), n: Double = parts.count > 1 ? Double(parts[1]) ?? 8 : 8
            var step = plan?.spacing ?? 2 * w / n; if multi { step = max(4, w / 40) }
            let reach = max(4 * step, abs(hi - lo - w) / 2 + step), audio = Array(x.suffix(Int((plan == nil ? 150 : 90) * FS)))
            var at = [0.0]; for k in stride(from: step, through: reach, by: step) { at += [k, -k] }
            at = Array(at.prefix(13)); var got = [LiveText?](repeating: nil, count: at.count); let l = NSLock(), now = end, id = self.id
            DispatchQueue.concurrentPerform(iterations: at.count) { i in
                let h = Hit(mode: m, lo: c + at[i] - w / 2, hi: c + at[i] + w / 2, certainty: .verified, score: 1)
                var r: LiveText?
                if multi { r = Multi.reader(h, id: id, audio: audio, now: now) } else if plan == nil { r = OliviaReader(h, id: id, audio: audio, now: now) } else { r = ToneReader.open(h, id: id, audio: audio, now: now) }
                l.lock(); got[i] = r; l.unlock()
            }
            // more than one alignment may look good: the one that gives letters counts
            var top = -1
            for case let o? in got {
                let t = o.push([]), v = (t?.text ?? "").unicodeScalars.reduce(0) { $0 + ($1.properties.isAlphabetic && $1.isASCII || $1.value == 32 || $1.value > 47 && $1.value < 58 ? 1 : -2) }
                if max(0, v) > top { top = max(0, v); live = o; early = t }
            }
            return live != nil
        }
        return true
    }
    private static func own(_ g: RadioImage, _ id: Int, _ m: String) -> RadioImage {
        // several images in a row in the same band stay separate
        RadioImage(id: id * 100 + g.id % 100, mode: m, start: g.start, width: g.width, height: g.height, rows: g.rows, color: g.color, pixels: g.pixels, done: g.done)
    }

    static func peak(_ p: Psd, _ lo: Double, _ hi: Double) -> Double {
        let a = p.bin(lo), b = max(a + 1, p.bin(hi)), k = (a...b).max { p.p[$0] < p.p[$1] }!
        guard k > 0, k + 1 < p.p.count else { return Double(k) * p.hz }
        let u = Double(p.p[k - 1]), v = Double(p.p[k]), w = Double(p.p[k + 1]), d = u - 2 * v + w
        return (Double(k) + (d < 0 ? 0.5 * (u - w) / d : 0)) * p.hz
    }
    /// The two tones of a teleprinter inside the band: centre and shift.
    static func pair(_ p: Psd, _ lo: Double, _ hi: Double) -> (Double, Double) {
        var top = (-1.0, (lo + hi) / 2, 170.0); let w = hi - lo
        for s in [85.0, 170, 200, 425, 450, 850] where s < w + 60 { for f in stride(from: lo - 20 + s / 2, through: hi + 20 - s / 2, by: 3) {
            let a = p.avg(f - s / 2 - 14, f - s / 2 + 14), b = p.avg(f + s / 2 - 14, f + s / 2 + 14), v = min(a, b) + 0.02 * max(a, b)
            if v > top.0 { top = (v, f, s) }
        } }
        return (top.1, top.2)
    }
    /// Only the chosen band, plus an even, low background everywhere: recognisers always compare a signal with what surrounds it.
    static func isolate(_ x: [Float], _ lo: Double, _ hi: Double) -> [Float] {
        let p = Psd(x, Spec(Psd.n)), a = p.bin(max(0, lo - 20)), b = max(a + 8, p.bin(hi + 20)), base = Array(p.p[a...min(b, p.p.count - 1)]).pct(0.15), all = p.p.reduce(0, +)
        var rms: Float = 0; vDSP_rmsqv(x, 1, &rms, vDSP_Length(x.count))
        let level = rms * (base * Float(p.p.count) / max(all, 1e-20)).squareRoot()
        var y = Shifter(lo - 20, hi + 20, 0).push(x), s: UInt32 = 1
        for i in y.indices { var v: Float = 0; for _ in 0..<4 { s = s &* 1664525 &+ 1013904223; v += Float(s >> 8) / Float(1 << 24) - 0.5 }; y[i] += v * 1.73 * level }
        return y
    }
}

/// Band filter, with frequency shift, that can be fed in pieces.
final class Shifter {
    private let c: Double, d: Double, win: [Float]; private var tail: [Float], n = 0
    init(_ lo: Double, _ hi: Double, _ shift: Double) {
        c = (lo + hi) / 2; d = shift; let half = max(30, (hi - lo) / 2), L = 401
        var w = (0..<L).map { i -> Float in let t = Double(i - L / 2), v = 2 * half / FS, a = Double.pi * v * t; return Float((t == 0 ? 1 : sin(a) / a) * v) }
        let h = hann(L); for i in 0..<L { w[i] *= h[i] * 2 }
        win = w; tail = [Float](repeating: 0, count: L)
    }
    func push(_ x: [Float]) -> [Float] {
        guard !x.isEmpty else { return [] }
        let b = tail + x, z = baseband(b, c, win, step: 1); tail = Array(b.suffix(win.count))
        // baseband restarts from phase zero at each piece
        let p0 = -2 * Double.pi * (c / FS * Double(n)).truncatingRemainder(dividingBy: 1), w = 2 * Double.pi * (c + d) / FS
        defer { n += x.count }
        return z.indices.map { i in let a = p0 + (w * Double(n + i)).truncatingRemainder(dividingBy: 2 * .pi); return z[i].re * Float(cos(a)) - z[i].im * Float(sin(a)) }
    }
}

/// Two-phase PSK read continuously: symbol timing and frequency adjust as it goes by.
final class PskStream {
    private let T: Int, step: Int, f: Double, win: [Float]
    private var buf: [Float] = [], n = 0, energy = [Float](repeating: 0, count: 16), k = 0, held: [C] = [], last = C(), m2 = C(), all: Float = 1e-9, top: Float = 0, turn: Float = 0
    private var codes: [QpskCode], code = [UInt32](repeating: 1, count: 2), synced = [false, false], out = ["", ""], worth = [0.0, 0.0]
    init(_ f: Double, _ R: Double, quad: Bool = false) { codes = quad ? (0..<8).map { QpskCode($0 & 3, $0 > 3) } : []; self.f = f; T = Int(FS / R); step = T / 16; var w = hann(T), g = 1 / w.reduce(0, +); vDSP_vsmul(w, 1, &g, &w, 1, vDSP_Length(T)); win = w }
    func push(_ x: [Float]) -> String {
        buf += x; let use = (buf.count - T) / T * T; guard use > 0 else { return text }
        let z = baseband(Array(buf[0..<(use + T)]), f, win, step: step), a = -2 * Double.pi * (f / FS * Double(n)).truncatingRemainder(dividingBy: 1), r = C(re: Float(cos(a)), im: Float(sin(a)))
        buf.removeFirst(use); n += use; held += z.map { $0 * r }
        while held.count >= 32 {
            for i in 0..<16 { energy[i] = energy[i] * 0.97 + held[i].mag2 }
            // choosing among 16 instants in a circle: near the edge the next block is examined too
            let ph = energy.indices.max { energy[$0] < energy[$1] }!
            var at = ph; if k - 16 > 8, ph < 8 { at = ph + 16 }; k = at > 15 ? 16 + 12 : ph > 12 ? 16 + 9 : 0
            take(held[at]); held.removeFirst(16)
        }
        return text
    }
    private func take(_ s: C) {
        defer { last = s }
        guard last.mag2 > 0 else { return }
        let v = s * last.conj, u = v.unit, g = v.mag; var q = u * u
        if !codes.isEmpty {
            q = q * q; m2 = C(re: m2.re * 0.98 + q.re * g, im: m2.im * 0.98 + q.im * g); all = all * 0.98 + g; top = max(top * 0.9995, all)
            var th = atan2(m2.im, m2.re) / 4; while th - turn > .pi / 4 { th -= .pi / 2 }; while th - turn < -.pi / 4 { th += .pi / 2 }; turn = th
            // four rotations and two senses are possible: the code says which is right
            if m2.mag / all > 0.25, all > 0.04 * top { let w = u * C(re: cos(turn), im: -sin(turn)); for i in codes.indices { codes[i].push(w) } }
            return
        }
        m2 = C(re: m2.re * 0.98 + q.re * g, im: m2.im * 0.98 + q.im * g); all = all * 0.98 + g
        var th = atan2(m2.im, m2.re) / 2; while th - turn > .pi / 2 { th -= .pi }; while th - turn < -.pi / 2 { th += .pi }; turn = th
        // coherence: 0.14 on noise alone; and when the signal stops only what leaks from the neighbours remains
        top = max(top * 0.9995, all)
        let clear = m2.mag / all > 0.4 && all > 0.04 * top,
             bit = u.re * cos(turn) + u.im * sin(turn) >= 0
        for i in 0..<2 {
            code[i] = code[i] << 1 | ((bit != (i == 1)) ? 1 : 0)
            if code[i] & 3 == 0 {
                let c = code[i] >> 2; code[i] = 1
                if synced[i], c > 1, clear {
                    let s = String(c, radix: 2).dropFirst(), t = String(s.drop { $0 == "0" })
                    if let ch = Psk.vari[t] { out[i].append(ch); worth[i] = worth[i] * 0.98 + (ch.isLetter && !"eot".contains(ch) || ch.isNumber ? 1 : ch.isLetter || ch == " " ? 0.3 : -0.3) } else if !t.isEmpty { out[i].append("·"); worth[i] = worth[i] * 0.98 - 1 }
                    if out[i].count > 4000 { out[i] = String(out[i].suffix(3000)) }
                }
                synced[i] = true
            } else if code[i] > 1 << 20 { code[i] = 1; synced[i] = false }
        }
    }
    private var text: String {
        if !codes.isEmpty { let top = codes.map(\.fit).max()!; guard top > 0.75 else { return "" }
            // some wrong rotations are valid code too, but what they spell is not
            return codes.filter { $0.fit > 0.95 * top }.max { $0.sense < $1.sense }!.text }
        return out[worth[0] >= worth[1] ? 0 : 1]
    }
}

/// 5-bit teleprinter read continuously, in both senses: the one in which the framing matches counts.
final class RttyStream {
    private let f: Double, shift: Double, baud: Double
    private var buf: [Float] = [], at = 0, out = ["", ""], fig = [false, false], worth = [0.0, 0.0], next = [0, 0], base = 0
    init(_ f: Double, _ s: Double, _ b: Double) { self.f = f; shift = s; baud = b }
    func push(_ x: [Float]) -> String {
        buf += x; guard buf.count > Int(3 * FS) else { return text }
        let (d, dt) = Fsk.disc(buf, f, shift, baud, os: 12), bit = 1 / baud / dt, sp = Int((dt * FS).rounded())
        for i in 0..<2 { read(i, i == 0 ? d : d.map { -$0 }, bit, sp) }
        // a second and a half stays: used to measure the levels of the two tones
        let cut = max(0, (min(next[0], next[1]) - base - Int(1.5 * FS)) / sp * sp); buf.removeFirst(min(cut, buf.count)); base += cut
        return text
    }
    private func read(_ k: Int, _ d: [Float], _ bit: Double, _ sp: Int) {
        var i = max(1, (next[k] - base) / sp); let need = Int(bit * 8.5)
        while i + need < d.count {
            guard d[i - 1] > 0, d[i] <= 0 else { i += 1; continue }
            let v = (0..<7).map { d[i + Int(((Double($0) + 0.5) * bit).rounded())] }
            guard v[0] < 0 else { i += 1; continue }
            let sure = v.reduce(0) { $0 + abs($1) } / 7
            guard v[6] > 0, sure > 0.3 else { worth[k] = worth[k] * 0.97 - 1; i += Int(bit * 2); continue }
            var c = 0; for b in 0..<5 where v[b + 1] > 0 { c |= 1 << b }
            worth[k] = worth[k] * 0.97 + 1
            if c == 27 { fig[k] = true } else if c == 31 { fig[k] = false } else {
                let ch = (fig[k] ? Fsk.figs : Fsk.ltrs)[c]; if ch != "\r", ch != "␀" { out[k].append(ch) }
                if ch == " " { fig[k] = false }
                worth[k] += ch.isLetter ? 0.3 : 0
            }
            if out[k].count > 4000 { out[k] = String(out[k].suffix(3000)) }
            i += Int(bit * 6.6)
        }
        next[k] = base + i * sp
    }
    private var text: String { let i = worth[0] + 3 >= worth[1] ? 0 : 1; return worth[i] > 4 ? out[i] : "" }
}
