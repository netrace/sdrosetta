import Foundation

/// Un lettore che segue un segnale e ne accumula il testo.
protocol LiveText: AnyObject {
    var mode: String { get }
    var band: (Double, Double) { get }
    var over: Bool { get }
    func push(_ x: [Float]) -> Reading?
}
extension OliviaReader: LiveText {}

/// Modi il cui testo cresce in una sola voce, invece che un messaggio per riga.
public enum Streamed {
    static let families = ["Olivia", "Contestia", "MFSK", "THOR", "DominoEX", "MT63", "Throb", "PSK63R", "PSK125R", "PSK250R", "PSK500R", "PSK63F", "MIL-188-110A", "PACTOR", "SITOR-A"]
    public static func has(_ m: String) -> Bool { families.contains { m.hasPrefix($0) } }
    /// Modo ADIF di una famiglia.
    public static func adif(_ m: String) -> String { m.hasPrefix("Olivia") ? "OLIVIA" : m.hasPrefix("Contestia") ? "CONTESTI" : m.hasPrefix("DominoEX") ? "DOMINO" : m.hasPrefix("THOR") ? "THOR" : m.hasPrefix("MT63") ? "MT63" : m.hasPrefix("Throb") ? "THRB" : m.hasPrefix("PSK") ? "PSK" : m.hasPrefix("PACTOR") ? "PAC" : m.hasPrefix("SITOR") ? "TOR" : "MFSK" }
    /// Chi trasmette, dall'ultimo «DE nominativo».
    static func sender(_ t: String) -> String? {
        let w = t.uppercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "/" }).map(String.init)
        return w.indices.dropFirst().last { w[$0 - 1] == "DE" && SpokenCalls.valid(w[$0]) }.map { w[$0] }
    }
    static func clean(_ c: Int) -> String { c == 13 ? "" : c == 10 ? "\n" : c >= 32 && c < 127 || c > 160 && c < 256 ? String(UnicodeScalar(UInt32(c))!) : "" }
}

/// Codice convoluzionale (K=7) letto a pezzi: si ridecodifica un po' di passato e si tengono i bit lontani dalla fine.
struct ConvStream {
    private var s: [Float] = [], begun = false
    /// Nuovi bit certi e bontà del tratto; con `end` escono tutti.
    mutating func push(_ x: [Float], end: Bool = false) -> (bits: [UInt8], fit: Float) {
        s += x; let head = begun ? 80 : 0, tail = end ? 0 : 50
        guard s.count / 2 > head + tail + 40 else { return ([], 1) }
        let n = s.count / 2, v = Stanag.viterbi(Array(s[..<(2 * n)])); guard !v.bits.isEmpty else { return ([], 1) }
        let out = Array(v.bits[head..<(n - tail)]); s.removeFirst(2 * (n - tail - 80)); begun = true
        return (out, v.fit)
    }
}
/// Bit → lettere con l'alfabeto MFSK: un codice finisce quando dopo due zeri arriva un uno.
struct MfskText {
    private var reg = 1
    mutating func push(_ bits: [UInt8], secondary: Bool = false) -> (text: String, good: Int, bad: Int) {
        var t = "", good = 0, bad = 0
        for b in bits {
            reg = (reg << 1 | Int(b)) & 0xFFFFFF
            if reg & 7 == 1 {
                let c = Varicode.fromMfsk[reg >> 1]; reg = 1
                if let c { good += 1; if c < 256 { t += Streamed.clean(c) } } else { bad += 1 }
            }
        }
        return (t, good, bad)
    }
    mutating func reset() { reg = 1 }
}

/// Testo di MFSK, DominoEX e THOR.
final class ToneReader: LiveText {
    private(set) var mode: String, over = false
    var band: (Double, Double) { (f0 - spacing / 2, f0 + (Double(n) - 0.5) * spacing) }
    private let id: Int, n: Int, T: Double, spacing: Double, ifk: Bool, bps: Int, depth: Int
    private static let g = 2                                    // toni di guardia per lato
    private var f0: Double, buf: [Float], base: Int, at = 0.0, first = 0.0, rows: [[Float]] = [], gone = 0
    private var shift = 0, rev = false, fec = true, odd = false
    private var conv = ConvStream(), letters = MfskText(), nib: [Int] = [], text = "", weak = 0, sour = 0, fits: Float = 0, count = 0

    struct Plan { var baud: Double, spacing: Double, tones: Int, ifk = false, depth = 10 }
    static func plan(_ m: String) -> Plan? {
        switch m {
        case "MFSK8": return Plan(baud: 7.8125, spacing: 7.8125, tones: 32, depth: 5)
        case "MFSK16": return Plan(baud: 15.625, spacing: 15.625, tones: 16)
        case "MFSK31": return Plan(baud: 31.25, spacing: 31.25, tones: 8)
        case "MFSK32": return Plan(baud: 31.25, spacing: 31.25, tones: 16)
        case "MFSK64": return Plan(baud: 62.5, spacing: 62.5, tones: 16)
        case "MFSK128": return Plan(baud: 125, spacing: 125, tones: 16, depth: 20)
        default:
            guard m.hasPrefix("DominoEX / THOR "), let s = Mfsk.speeds.first(where: { $0.2 == m.dropFirst(16) }) else { return nil }
            return Plan(baud: s.0, spacing: s.1, tones: 18, ifk: true)
        }
    }

    /// `audio` finisce all'istante `now`.
    init?(_ hit: Hit, id: Int, audio: [Float], now: Int) {
        guard let p = Self.plan(hit.mode) else { return nil }
        mode = hit.mode; self.id = id; n = p.tones; T = FS / p.baud; spacing = p.spacing; ifk = p.ifk; depth = p.depth; bps = p.ifk ? 4 : p.tones.trailingZeroBitCount
        f0 = hit.lo + spacing / 2; buf = audio; base = now - audio.count
        let look = min(48, Int(Double(audio.count) / T) - 3); guard look >= 24 else { return nil }
        // frequenza e tempo: si cerca dove l'energia di ogni simbolo sta in un tono solo
        let from = Double(now) - Double(look + 2) * T; var best: (Float, Double, Double) = (0, 0, 0)
        for d in -4...4 { for q in 0..<8 {
            let f = f0 + Double(d) * spacing / 8, s0 = from + Double(q) * T / 8
            var m: Float = 0; for k in 0..<look { m += Self.peak(energy(s0 + Double(k) * T, f)) }
            if m > best.0 { best = (m, f, s0) }
        } }
        guard best.0 / Float(look) > 0.42 else { return nil }
        f0 = best.1; at = best.2
        // all'indietro finché c'è
        var miss = 0, back = at
        while back - 8 * T > Double(base), miss < 3 {
            back -= 8 * T; var top: (Float, Double) = (0, back)
            for e in [0, -0.125, 0.125] { let q = strength(back + e * T); if q > top.0 + (e == 0 ? 0 : 0.01) { top = (q, back + e * T) } }
            if top.0 > 0.36 { back = top.1; at = back; miss = 0 } else { miss += 1 }
        }
        first = at; advance()
        guard choose() else { return nil }
    }
    private static func peak(_ e: [Float]) -> Float { e.max()! / max(e.reduce(0, +), 1e-20) }
    private func strength(_ p: Double) -> Float { (0..<8).reduce(Float(0)) { $0 + Self.peak(energy(p + Double($1) * T, f0)) } / 8 }
    private func energy(_ p: Double, _ f: Double) -> [Float] {
        let i = Int(p.rounded()) - base, len = Int(T.rounded()), g = Self.g; var e = [Float](repeating: 0, count: n + 2 * g)
        guard i >= 0, i + len <= buf.count else { return e }
        buf.withUnsafeBufferPointer { b in
            for t in 0..<n + 2 * g {
                let w = 2 * Double.pi * (f + Double(t - g) * spacing) / FS, d = C(re: Float(cos(w)), im: Float(sin(w))); var r = C(re: 1, im: 0), x: Float = 0, y: Float = 0
                for k in i..<i + len { x += b[k] * r.re; y += b[k] * r.im; r = r * d }
                e[t] = x * x + y * y
            }
        }
        return e
    }
    /// Simboli nuovi, otto per volta, correggendo il tempo.
    private func advance() {
        while at + 9.2 * T < Double(base + buf.count) {
            var top: (Float, Double) = (0, at)
            for e in [0, -0.125, 0.125] { let q = strength(at + e * T); if q > top.0 + (e == 0 ? 0 : 0.012) { top = (q, at + e * T) } }
            for k in 0..<8 { let e = energy(top.1 + Double(k) * T, f0), s = max(e.reduce(0, +), 1e-20); rows.append(e.map { ($0 / s).squareRoot() }) }
            weak = top.0 < 0.30 ? weak + 1 : 0; at = top.1 + 8 * T
        }
        let k = Int(at - T) - base; if k > 80_000 { buf.removeFirst(k); base += k }
    }

    // MARK: simboli → bit
    /// Bit morbidi del simbolo `t`.
    private func bits(_ t: Int, _ shift: Int, _ rev: Bool) -> [Float] {
        var one = [Float](repeating: 0, count: bps), zero = one
        if ifk { let v = steps(t, rev); for i in 0..<16 { for b in 0..<4 { if i >> (3 - b) & 1 == 1 { one[b] = max(one[b], v[i]) } else { zero[b] = max(zero[b], v[i]) } } } }
        else { for k in 0..<n {
            let p = rows[t][Self.g + shift + (rev ? n - 1 - k : k)], j = k ^ (k >> 1)
            for b in 0..<bps { if j >> (bps - 1 - b) & 1 == 1 { one[b] = max(one[b], p) } else { zero[b] = max(zero[b], p) } }
        } }
        return (0..<bps).map { one[$0] - zero[$0] }
    }
    /// DominoEX/THOR: il valore è il salto dal tono precedente, meno due, modulo 18. Quanto pesa ciascuno dei sedici.
    private func steps(_ t: Int, _ rev: Bool) -> [Float] {
        let a = rows[t - 1], b = rows[t], m = n + 2 * Self.g
        return (0..<16).map { v in
            var s: Float = 0
            for d in [v + 2, v + 2 - 18] { let e = rev ? -d : d; for k in max(0, -e)..<min(m, m - e) { s = max(s, a[k] * b[k + e]) } }
            return s
        }
    }
    /// Disfa l'intercalatore: il bit i del gruppo u viaggia i·depth simboli dopo.
    private func coded(_ r: Range<Int>, _ shift: Int, _ rev: Bool) -> [Float] {
        let last = r.upperBound + (bps - 1) * depth, soft = (r.lowerBound..<last).map { bits($0, shift, rev) }
        return (0..<r.count).flatMap { u in (0..<bps).map { soft[u + $0 * depth][$0] } }
    }
    private var ready: Int { rows.count - gone - (bps - 1) * depth }

    /// Quale lettura torna: toni spostati di uno, banda rovesciata, con o senza correzione.
    private func choose() -> Bool {
        let lo = ifk ? 1 : 0; gone = lo
        guard rows.count > (bps - 1) * depth + 40 else { return false }
        let r = max(lo, rows.count - (bps - 1) * depth - 160)..<(rows.count - (bps - 1) * depth)
        var best: (Float, Int, Bool, Bool) = (0, 0, false, false)
        for rv in [false, true] { for sh in ifk ? [0] : [0, -1, 1] { for o in bps % 2 == 0 ? [false] : [false, true] {
            let c = coded(r, sh, rv), v = Stanag.viterbi(o ? Array(c.dropFirst()) : c), ones = v.bits.reduce(0) { $0 + Int($1) }
            // tutto zero o tutto uno torna sempre
            var m = MfskText(); let w = m.push(v.bits)
            if v.fit > best.0, ones > v.bits.count / 20, w.good >= 3, w.good > 4 * w.bad { best = (v.fit, sh, rv, o) }
        } } }
        if best.0 > 0.90 { shift = best.1; rev = best.2; odd = best.3; if ifk { mode = "THOR" + mode.dropFirst(15) }; return true }
        guard ifk else { return false }
        for rv in [false, true] {
            var s = [Int](), t = "", good = 0, bad = 0
            for k in max(1, rows.count - 160)..<rows.count { domino(hard(k, rv), &s, &t, &good, &bad) }
            if good >= 10, good > 12 * bad { fec = false; rev = rv; mode = "DominoEX" + mode.dropFirst(15); return true }
        }
        return false
    }
    private func hard(_ t: Int, _ rev: Bool) -> Int { let v = steps(t, rev); return v.indices.max { v[$0] < v[$1] }! }
    /// DominoEX senza correzione: un gruppo sotto 8 comincia una lettera nuova.
    private func domino(_ v: Int, _ s: inout [Int], _ t: inout String, _ good: inout Int, _ bad: inout Int) {
        if v < 8, !s.isEmpty {
            let c = s.prefix(3) + [Int](repeating: 0, count: max(0, 3 - s.count))
            if s.count <= 3, s[0] < 8, let k = Varicode.fromDomino[c.reduce(0) { $0 << 4 | $1 }], k >= 256 || k == 0 || k == 8 || k == 10 || k == 13 || k >= 32 && k < 127 || k > 160 { good += 1; if k < 256 { t += Streamed.clean(k) } } else { bad += 1 }
            s = []
        }
        s.append(v)
    }

    func push(_ x: [Float]) -> Reading? {
        buf += x; if !x.isEmpty { advance() }
        let had = text.count; over = Double(weak) * 8 * T > 8 * FS || sour > 6
        if fec {
            if ready > 0 {
                var c = coded(gone..<gone + ready, shift, rev); gone += ready
                if odd { c.removeFirst(); odd = false }
                let v = conv.push(c, end: over)
                if !v.bits.isEmpty {
                    if v.fit > 0.84 { let t = letters.push(v.bits); text += t.text; fits += v.fit; count += 1; sour = 0 }
                    else { letters.reset(); sour += 1; if !text.hasSuffix(" … ") && !text.isEmpty { text += " … " } }
                }
            }
        } else if rows.count > gone {
            var good = 0, bad = 0, t = ""; for k in gone..<rows.count { domino(hard(k, rev), &nib, &t, &good, &bad) }
            gone = rows.count
            if good > 2 * bad || good + bad < 3 { text += t; fits += 1; count += 1; if good > 0 { sour = 0 } } else { sour += 1 }
        }
        if gone > 4000 { let k = gone - 200; rows.removeFirst(k); gone -= k }
        guard text.count != had || over, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var r = Reading(id: id, mode: mode, start: first / FS, freq: f0 + Double(n - 1) * spacing / 2, snr: nil, text: text, from: Streamed.sender(text), to: nil, grid: nil)
        r.checked = fec && fits / Float(max(1, count)) > 0.9; r.done = over
        return r
    }
}
