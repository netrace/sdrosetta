import Foundation
@testable import ModeCore

struct RNG: RandomNumberGenerator { var s: UInt64
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func u() -> Double { Double(next() >> 11) / 9007199254740992 }
    mutating func g() -> Double { (-2 * log(max(u(), 1e-300))).squareRoot() * cos(2 * .pi * u()) }
    mutating func i(_ n: Int) -> Int { Int(next() % UInt64(n)) }
}
let fs = 8000.0
nonisolated(unsafe) var quotes = "CQ CQ CQ DE IK2ABC IK2ABC PSE K  TNX FER CALL UR RST 599 599 NAME MARIO QTH MILANO HW CPY? DE IZ0XYZ  RIG IS FT817 PWR 5 WATTS ANT DIPOLE UP 10 MTRS WX SUNNY TEMP 21 C  73 ES GD DX "

/// Continuous-phase FSK: list of (frequency, duration)
func fsk(_ seq: [(Double, Double)]) -> [Float] {
    var o = [Float](), ph = 0.0, t = 0.0, n = 0
    for (f, d) in seq { t += d; while Double(n) / fs < t { ph += 2 * .pi * f / fs; o.append(Float(sin(ph))); n += 1 } }
    return o
}
func tones(_ s: [Int], _ sym: Double, _ sp: Double, _ f0: Double) -> [Float] { fsk(s.map { (f0 + Double($0) * sp, sym) }) }

func rtty(_ f: Double, _ baud: Double, _ shift: Double, _ dur: Double, inv: Bool, _ r: inout RNG) -> [Float] {
    let bit = 1 / baud, ltr = Fsk.ltrs, fig = Fsk.figs
    var q: [(Double, Double)] = [], isF = false, t = 0.0
    let hi = f + shift / 2 * (inv ? -1 : 1), lo = f - shift / 2 * (inv ? -1 : 1)
    func send(_ c: Int) { q.append((lo, bit)); for b in 0..<5 { q.append((c >> b & 1 == 1 ? hi : lo, bit)) }; q.append((hi, 1.5 * bit)); t += 7.5 * bit }
    q.append((hi, 0.5)); let start = r.i(60)
    var i = start
    let s = Array(quotes)
    while t < dur {
        let c = s[i % s.count]; i += 1
        if c == " " { send(4); isF = false; continue }
        if let k = ltr.firstIndex(of: c), c.isLetter { if isF { send(31); isF = false }; send(k) }
        else if let k = fig.firstIndex(of: c) { if !isF { send(27); isF = true }; send(k) }
    }
    return fsk(q)
}
func bitsFsk(_ b: [Bool], _ baud: Double, _ f: Double, _ shift: Double) -> [Float] { fsk(b.map { (f + ($0 ? 1 : -1) * shift / 2, 1 / baud) }) }
func navtex(_ f: Double, _ dur: Double, _ r: inout RNG) -> [Float] {
    let inv = Dictionary(uniqueKeysWithValues: Fsk.ccir.map { ($0.value, $0.key) })
    let msg = Array("ZCZC NA42 ROMA RADIO NAVIGATIONAL WARNING VESSELS ARE REQUESTED TO KEEP CLEAR GALE WARNING LIGURIAN SEA NNNN ").map { inv[$0] ?? 0x5C }
    var codes: [Int] = [], k = 0
    while Double(codes.count) * 0.07 < dur { codes.append(msg[k % msg.count]); codes.append(k >= 2 ? msg[(k - 2) % msg.count] : 0x0F); k += 1 }
    return bitsFsk(codes.flatMap { c in (0..<7).map { c >> $0 & 1 == 1 } }, 100, f, 170)
}
func dsc(_ f: Double, _ r: inout RNG) -> [Float] {
    var b: [Bool] = (0..<200).map { $0 % 2 == 0 }
    func w(_ v: Int) { for j in 0..<7 { b.append(v >> j & 1 == 1) }; let z = 7 - v.nonzeroBitCount; for j in [2, 1, 0] { b.append(z >> j & 1 == 1) } }
    // two interleaved series: each word returns 5 places later, as in real calls
    let msg = (0..<22).map { _ in r.i(118) }
    let dx = [Int](repeating: 125, count: 6) + msg, rx = [111, 110, 109, 108, 107, 106, 105, 104] + msg
    for k in 0..<dx.count { w(dx[k]); w(rx[k]) }
    return bitsFsk(b, 100, f, 170)
}
func packet(_ f: Double, _ r: inout RNG) -> [Float] {
    var by: [UInt8] = []
    for (c, last) in [("APRS  ", false), ("IK2ABC", true)] { by += c.utf8.map { $0 << 1 }; by.append(last ? 0x61 : 0x60) }
    by += [0x03, 0xF0]; by += Array("Prova packet 300 baud da Milano \(r.i(999))".utf8)
    let c = Fsk.crc(by[...]); by += [UInt8(c & 255), UInt8(c >> 8)]
    var bits: [Bool] = []
    let flag = [false, true, true, true, true, true, true, false]
    for _ in 0..<40 { bits += flag }
    var ones = 0
    for v in by { for j in 0..<8 { let b = v >> j & 1 == 1; bits.append(b); if b { ones += 1; if ones == 5 { bits.append(false); ones = 0 } } else { ones = 0 } } }
    for _ in 0..<4 { bits += flag }
    var lvl = true, out: [Bool] = []
    for b in bits { if !b { lvl.toggle() }; out.append(lvl) }
    return bitsFsk(out, 300, f, 200)
}
func psk(_ f: Double, _ R: Double, _ dur: Double, mode: Int, _ r: inout RNG) -> [Float] {   // 0 text, 1 idle, 2 QPSK
    let inv = Dictionary(uniqueKeysWithValues: Psk.vari.map { ($0.value, $0.key) })
    var rot: [Double] = []
    let n = Int(dur * R), s = Array(quotes.lowercased().capitalized); var i = r.i(60)
    if mode == 0 { while rot.count < n { for b in inv[s[i % s.count]]! + "00" { rot.append(b == "1" ? 0 : .pi) }; i += 1 } }
    else { for _ in 0..<n { rot.append(mode == 1 ? .pi : Double(r.i(4)) * .pi / 2) } }
    var ph = [0.0]; for v in rot { ph.append(ph.last! + v) }
    let T = fs / R
    return (0..<Int(Double(n) * T)).map { k in
        let x = Double(k) / T, a = Int(x), w = 0.5 - 0.5 * cos(.pi * (x - Double(a))), p = 2 * .pi * f / fs * Double(k)
        let re = cos(ph[a]) * (1 - w) + cos(ph[a + 1]) * w, im = sin(ph[a]) * (1 - w) + sin(ph[a + 1]) * w
        return Float(re * cos(p) - im * sin(p))
    }
}
func olivia(_ f: Double, _ n: Int, _ bw: Double, _ dur: Double, contestia: Bool, _ r: inout RNG, text: String? = nil) -> [Float] {
    let bps = n.trailingZeroBitCount, L = contestia ? 32 : 64, sh = contestia ? 5 : 13, key: UInt64 = contestia ? 0xEDB88320 : 0xE257E6D0291574EC
    let sp = bw / Double(n), s = Array(text ?? quotes); var i = text == nil ? r.i(60) : 0, out: [Int] = []
    while text == nil ? Double(out.count) / sp < dur : i < s.count {
        var blk = [Int](repeating: 0, count: L)
        for fb in 0..<bps {
            var c = text != nil && i >= s.count ? 0 : Int(s[i % s.count].asciiValue!); i += 1
            if contestia, c > 0 { c = c == 32 ? 59 : c - 32 }
            var neg = c >= L; if neg { c -= L }; if c.nonzeroBitCount & 1 == 1 { neg.toggle() }
            for t in 0..<L {
                var m = (c & t).nonzeroBitCount & 1 == 1; if neg { m.toggle() }
                if key >> UInt64((fb * sh + t) & (L - 1)) & 1 == 1 { m.toggle() }
                if m { blk[t] |= 1 << ((fb + t) % bps) }
            }
        }
        out += blk.map { $0 ^ ($0 >> 1) }
    }
    return tones(out, 1 / sp, sp, f - bw / 2 + sp / 2)
}
func slot(_ m: SyncMode, _ f: Double, _ r: inout RNG) -> [Float] {
    var s = [Int](repeating: 0, count: m.nsym)
    if m.name == "JT65" { for i in s.indices { s[i] = SyncMode.jt65[i] == 1 ? 0 : 2 + r.i(64) } }
    else if m.name == "WSPR" { for i in s.indices { s[i] = SyncMode.wspr[i] + 2 * r.i(2) } }
    else {
        for i in s.indices { s[i] = m.name == "JT9" ? 1 + r.i(8) : r.i(m.tones) }
        for (k, t) in m.sync { s[k] = t[0] }
    }
    // smoothed tones as in GFSK
    let raw = s.map { f + Double($0) * m.spacing }
    var o = [Float](), ph = 0.0
    let N = Int(Double(m.nsym) * m.sym * fs), T = m.sym * fs, g = m.name.hasPrefix("FT") ? 0.25 : 0.0
    for k in 0..<N {
        let x = Double(k) / T, a = min(m.nsym - 1, Int(x)), u = x - Double(a)
        var fr = raw[a]
        if g > 0 { if u < g, a > 0 { fr = raw[a - 1] + (raw[a] - raw[a - 1]) * (0.5 + u / g / 2) } else if u > 1 - g, a < m.nsym - 1 { fr = raw[a] + (raw[a + 1] - raw[a]) * (u - 1 + g) / g / 2 } }
        ph += 2 * .pi * fr / fs; o.append(Float(sin(ph)))
    }
    return o
}
func sstv(_ period: Double, _ sync: Double, _ dur: Double, vis: Int?, _ r: inout RNG) -> [Float] {
    var q: [(Double, Double)] = []
    if let v = vis {
        q += [(1900, 0.3), (1200, 0.01), (1900, 0.3), (1200, 0.03)]
        for j in 0..<7 { q.append((v >> j & 1 == 1 ? 1100 : 1300, 0.03)) }
        q.append((v.nonzeroBitCount & 1 == 1 ? 1100 : 1300, 0.03)); q.append((1200, 0.03))
    }
    let n = 80; var img = (0..<n).map { _ in 1500 + 800 * r.u() }
    for i in 1..<n { img[i] = 0.75 * img[i - 1] + 0.25 * img[i] }
    var t = 0.0
    while t < dur {
        q.append((1200, sync / 1000)); q.append((1500, 0.001))
        for i in 0..<n { img[i] = min(2300, max(1500, img[i] + 60 * r.g())); q.append((img[i], (period - sync - 1) / 1000 / Double(n))) }
        t += period / 1000
    }
    return fsk(q)
}
func fax(_ dur: Double, _ r: inout RNG) -> [Float] {
    let n = 300; var line = [Bool](repeating: true, count: n), q: [(Double, Double)] = [], t = 0.0, edges = (0..<9).map { _ in r.i(n) }
    while t < dur {
        for i in edges.indices { edges[i] = min(n - 1, max(0, edges[i] + r.i(5) - 2)) }
        line = (0..<n).map { p in p > 6 && !edges.contains { abs($0 - p) < 5 } }
        for v in line { q.append((v ? 2300 : 1500, 0.5 / Double(n))) }
        t += 0.5
    }
    return fsk(q)
}
let font5: [Character: [Int]] = ["A":[0x7E,0x11,0x11,0x11,0x7E],"B":[0x7F,0x49,0x49,0x49,0x36],"C":[0x3E,0x41,0x41,0x41,0x22],"D":[0x7F,0x41,0x41,0x22,0x1C],"E":[0x7F,0x49,0x49,0x49,0x41],"F":[0x7F,0x09,0x09,0x09,0x01],"G":[0x3E,0x41,0x49,0x49,0x7A],"H":[0x7F,8,8,8,0x7F],"I":[0,0x41,0x7F,0x41,0],"K":[0x7F,8,0x14,0x22,0x41],"L":[0x7F,0x40,0x40,0x40,0x40],"M":[0x7F,2,12,2,0x7F],"N":[0x7F,4,8,16,0x7F],"O":[0x3E,0x41,0x41,0x41,0x3E],"P":[0x7F,9,9,9,6],"Q":[0x3E,0x41,0x51,0x21,0x5E],"R":[0x7F,9,0x19,0x29,0x46],"S":[0x46,0x49,0x49,0x49,0x31],"T":[1,1,0x7F,1,1],"U":[0x3F,0x40,0x40,0x40,0x3F],"W":[0x3F,0x40,0x38,0x40,0x3F],"X":[0x63,0x14,8,0x14,0x63],"Y":[7,8,0x70,8,7],"Z":[0x61,0x51,0x49,0x45,0x43],"5":[0x27,0x45,0x45,0x45,0x39],"9":[6,0x49,0x49,0x29,0x1E],"7":[1,0x71,9,5,3],"2":[0x42,0x61,0x51,0x49,0x46]]
func hell(_ f: Double, _ dur: Double, _ r: inout RNG) -> [Float] {
    var a: [Float] = []; let s = Array(quotes); var i = r.i(50)
    while Double(a.count) / 245 < dur {
        let g = [0] + (font5[s[i % s.count]] ?? [0, 0, 0, 0, 0]) + [0]; i += 1
        for c in g { for row in 0..<7 { let on: Float = c >> (6 - row) & 1 == 1 ? 1 : 0; a.append(on); a.append(on) } }
    }
    return keyed(a, 1 / 245.0, f, 0.0015)
}
/// stepped amplitude with smoothing
func keyed(_ a: [Float], _ dt: Double, _ f: Double, _ rise: Double) -> [Float] {
    var v: Float = 0; let k = Float(1 / (rise * fs))
    return (0..<Int(Double(a.count) * dt * fs)).map { n in
        let t = a[min(a.count - 1, Int(Double(n) / fs / dt))]; v += max(-k, min(k, t - v)); return v * Float(sin(2 * .pi * f / fs * Double(n)))
    }
}
let morse: [Character: String] = ["A":".-","B":"-...","C":"-.-.","D":"-..","E":".","F":"..-.","G":"--.","H":"....","I":"..","J":".---","K":"-.-","L":".-..","M":"--","N":"-.","O":"---","P":".--.","Q":"--.-","R":".-.","S":"...","T":"-","U":"..-","V":"...-","W":".--","X":"-..-","Y":"-.--","Z":"--..","0":"-----","1":".----","2":"..---","3":"...--","4":"....-","5":".....","6":"-....","7":"--...","8":"---..","9":"----.","?":"..--.."]
func cw(_ f: Double, _ wpm: Double, _ dur: Double, _ r: inout RNG) -> [Float] {
    var a: [Float] = []; let s = Array(quotes); var i = r.i(60); let dot = 1.2 / wpm
    while Double(a.count) * dot < dur {
        let c = s[i % s.count]; i += 1
        if c == " " { a += [0, 0, 0, 0]; continue }
        for e in morse[c]! { a += e == "." ? [1, 0] : [1, 1, 1, 0] }; a += [0, 0]
    }
    return keyed(a, dot, f, 0.004)
}
func ale(_ dur: Double, _ r: inout RNG) -> [Float] {
    var bits: [Int] = []; while Double(bits.count) / 375 < dur { let w = (0..<49).map { _ in r.i(2) }; bits += w + w + w }
    let map = [0, 1, 3, 2, 7, 6, 4, 5]   // tribit → tone
    return fsk(stride(from: 0, to: bits.count - 2, by: 3).map { (750 + 250 * Double(map[bits[$0] * 4 + bits[$0 + 1] * 2 + bits[$0 + 2]]), 1 / 125.0) })
}
func serial(_ frame: Int, _ known: (Int) -> Bool, _ dur: Double, _ r: inout RNG) -> [Float] {
    let fixed = (0..<frame).map { _ in r.i(8) }, N = Int(dur * 2400)
    let s = (0..<N).map { known($0 % frame) ? fixed[$0 % frame] : r.i(8) }
    let T = fs / 2400
    return (0..<Int(Double(N) * T)).map { k in
        let x = Double(k) / T, c = Int(x); var re = 0.0, im = 0.0
        for j in max(0, c - 5)...min(N - 1, c + 6) {
            let u = x - Double(j), a = 0.25
            let d = 1 - 4 * a * a * u * u
            let p = (u == 0 ? 1 : sin(.pi * u) / (.pi * u)) * (abs(d) < 1e-6 ? .pi / 4 : cos(.pi * a * u) / d)
            re += p * cos(.pi / 4 * Double(s[j])); im += p * sin(.pi / 4 * Double(s[j]))
        }
        let w = 2 * .pi * 1800 / fs * Double(k)
        return Float(re * cos(w) - im * sin(w))
    }
}

struct Chan { var snr = 10.0, fade = false, impulses = 0.0, filter: (Double, Double)? = (300, 2700), carrier = false }
func channel(_ s: [Float], pre: Double, total: Double, _ c: Chan, _ r: inout RNG) -> [Float] {
    let n = Int(total * fs), p = Int(pre * fs)
    var x = [Float](repeating: 0, count: n)
    var e = 0.0; for v in s { e += Double(v * v) }; e /= Double(max(1, s.count))
    if c.fade {  // two Rayleigh paths, 0.5 Hz spread, 1 ms
        func g() -> [Double] { let k = (0..<8).map { _ in (0.5 * r.g() / 1.0, 2 * .pi * r.u()) }; return (0..<n / 80 + 2).map { i in k.reduce(0.0) { $0 + cos(2 * .pi * $1.0 * Double(i) / 100 + $1.1) } / 2.0 } }
        let a = g(), b = g()
        for i in s.indices where i + p < n { let j = i / 80, u = Double(i % 80) / 80; let ga = a[j] * (1 - u) + a[j + 1] * u, gb = b[j] * (1 - u) + b[j + 1] * u
            x[i + p] = Float((ga * Double(s[i]) + gb * Double(i >= 8 ? s[i - 8] : 0)) / 2.0.squareRoot()) }
    } else { for i in s.indices where i + p < n { x[i + p] = s[i] } }
    if e == 0 { e = 0.5 }
    let sg = (e / pow(10, c.snr / 10) * 4000 / 2500).squareRoot()
    for i in 0..<n { x[i] += Float(sg * r.g()) }
    if c.impulses > 0 { var t = 0.0; while true { t += -log(r.u()) / c.impulses; let k = Int(t * fs); if k + 40 >= n { break }; let a = 25 * sg * (0.5 + r.u()); for j in 0..<40 { x[k + j] += Float(a * r.g() * exp(-Double(j) / 10)) } } }
    if c.carrier { let f = 400 + 2100 * r.u(); let a = 1.5 * (2 * e).squareRoot(); for i in 0..<n { x[i] += Float(a * sin(2 * .pi * f / fs * Double(i))) } }
    if let (lo, hi) = c.filter {
        let L = 201, h = (0..<L).map { i -> Float in let t = Double(i - 100); let w = 0.5 - 0.5 * cos(2 * .pi * (Double(i) + 0.5) / Double(L)); let v = t == 0 ? 2 * (hi - lo) / fs : (sin(2 * .pi * hi / fs * t) - sin(2 * .pi * lo / fs * t)) / (.pi * t); return Float(v * w) }
        var y = [Float](repeating: 0, count: n); x += [Float](repeating: 0, count: L)
        x.withUnsafeBufferPointer { a in h.withUnsafeBufferPointer { b in for i in 0..<n { var q: Float = 0; for j in 0..<L { q += a[i + j] * b[j] }; y[i] = q } } }
        x = y
    }
    let m = x.map(abs).max()!; return x.map { $0 / m * 0.5 }
}
