import Foundation
import Accelerate

/// Parti comuni ai modi lenti (WSPR, JT65, JT9): memoria audio e posti dove il sincronismo emerge.
class SlowReader {
    let m: SyncMode, search: SyncSearch, tail: Int
    private(set) var buf: [Float] = [], base = 0
    private var tried: [(f: Double, end: Double, score: Float)] = []
    var dur: Int { Int(Double(m.nsym) * m.sym * FS) }

    init(_ name: String, weak: Float) {
        m = SyncMode.all.first { $0.name == name }!; search = SyncSearch(m); search.weakLimit = weak; tail = Int(6 * FS)
    }
    /// Restituisce ciò che trova il sincronismo da solo; `read` riceve i posti da provare, dal più forte.
    func push(_ x: [Float], _ read: (SyncSearch.Found) -> Bool) -> [SyncSearch.Found] {
        buf += x
        let keep = dur + tail
        if buf.count > keep { base += buf.count - keep; buf.removeFirst(buf.count - keep) }
        let found = search.push(x), now = Double(base + buf.count) / FS
        tried.removeAll { now - $0.end > 60 }
        var got: [SyncSearch.Found] = []
        for w in search.weak {
            if got.contains(where: { abs($0.f - w.f) < 0.8 * m.width && abs($0.end - w.end) < 5 }) { continue }
            // lo stesso posto torna a ogni passo: si riprova solo se il sincronismo è cresciuto
            if tried.contains(where: { abs($0.f - w.f) < 1.1 * m.spacing && abs($0.end - w.end) < 1.1 * m.sym && w.score < $0.score + 0.01 }) { continue }
            tried.append((w.f, w.end, w.score))
            if read(w) { got.append(w) }
        }
        return found
    }
    /// Banda base attorno a `f`, con `lead` secondi in più prima e dopo. Campioni a FS/step.
    func cut(_ f: Double, from: Double, seconds: Double, step: Int, win: [Float]) -> [C] {
        let a = Int(from * FS) - base - win.count / 2, n = Int(seconds * FS) + win.count
        var x = [Float](repeating: 0, count: n)
        for i in max(0, -a)..<max(max(0, -a), min(n, buf.count - a)) { x[i] = buf[a + i] }
        return baseband(x, f, win, step: step)
    }
}

enum Slow {
    /// Prova che non dipende dal codice: se i toni sono quelli giusti, `n` simboli vicini si sommano in fase (1); con toni inventati no (1/n).
    static func coherence(_ c: [C], _ n: Int) -> Float {
        var a: Float = 0, b: Float = 1e-20, k = 0
        while k + n <= c.count { var s = C(); for j in k..<k + n { s = s + c[j]; b += c[j].mag2 }; a += s.mag2; k += n }
        return a / (Float(n) * b)
    }
}

/// WSPR: 50 bit in 110 secondi. Il codice non ha un CRC, quindi si accetta solo ciò che spiega bene tutti i simboli.
final class WsprDecoder: SlowReader {
    private static let order = Conv.order(162), rate = 100.0
    private var heard: [Int: String] = [:]                       // nominativi composti, per codice
    private var told: [(String, Double)] = []
    private var nextID = 5_000_001            // ogni modo ha i suoi numeri: l'interfaccia li mette in un solo elenco
    init() { super.init("WSPR", weak: 0.572) }

    func push(_ x: [Float]) -> (found: [SyncSearch.Found], read: [Reading]) {
        var out: [Reading] = []
        let f = push(x) { w in
            guard let r = attempt(w) else { return false }
            if !told.contains(where: { $0.0 == r.text && abs($0.1 - r.start) < 30 }) { told.append((r.text, r.start)); out.append(r) }
            return true
        }
        told.removeAll { Double(base) / FS - $0.1 > 300 }
        return (f, out)
    }

    private func attempt(_ w: SyncSearch.Found) -> Reading? {
        let T = m.sym * Self.rate, lead = 2.0, t0 = w.end - Double(m.nsym) * m.sym, len = Int(T)
        let z = cut(w.f + 1.5 * m.spacing, from: t0 - lead, seconds: Double(m.nsym) * m.sym + 2 * lead, step: 80, win: hann(120).map { $0 / 60 })
        guard z.count > Int(Double(m.nsym) * T) else { return nil }
        // toni di ogni simbolo, con scarto `df` e deriva `dr` (Hz da un capo all'altro)
        func symbols(_ dt: Int, _ df: Double, _ dr: Double) -> [[C]] {
            var ph = 0.0
            return (0..<m.nsym).map { k in
                let f = df + dr * (Double(k) / Double(m.nsym - 1) - 0.5), at = Int((lead * Self.rate + Double(dt) + Double(k) * T).rounded())
                var o = [C](repeating: C(), count: 4)
                guard at >= 0, at + len <= z.count else { ph += f * m.sym; return o }
                for t in 0..<4 {
                    let a = -2 * Double.pi * ((Double(t) - 1.5) * m.spacing + f) / Self.rate, d = C(re: Float(cos(a)), im: Float(sin(a)))
                    var r = C(re: 1, im: 0), s = C()
                    for i in 0..<len { s = s + z[at + i] * r; r = r * d }
                    // da un simbolo all'altro resta solo la fase dovuta allo scarto e al mezzo passo dei toni
                    let p = -2 * Double.pi * (ph + (Double(t) - 1.5) * Double(k)); o[t] = s * C(re: Float(cos(p)), im: Float(sin(p)))
                }
                ph += f * m.sym
                return o
            }
        }
        func score(_ s: [[C]]) -> Float {
            var a: Float = 0, b: Float = 1e-20
            for k in 0..<s.count { let v = SyncMode.wspr[k], y = s[k][v].mag2 + s[k][v + 2].mag2, n = s[k][1 - v].mag2 + s[k][3 - v].mag2; a += y - n; b += y + n }
            return a / b
        }
        var best: (Float, Int, Double, Double) = (-1, 0, 0, 0)
        func go(_ dts: [Int], _ dfs: [Double], _ drs: [Double]) {
            for r in drs { for d in dts { for f in dfs { let v = score(symbols(d, f, r)); if v > best.0 { best = (v, d, f, r) } } } }
        }
        go([-9, 0, 9], [-0.6, -0.3, 0, 0.3, 0.6], [0])
        guard best.0 > 0.10 else { return nil }
        go([best.1], [-0.3, 0, 0.3].map { best.2 + $0 }, [-3, -2, -1, 1, 2, 3])
        go([-5, 0, 5].map { best.1 + $0 }, [-0.15, 0, 0.15].map { best.2 + $0 }, [-0.5, 0, 0.5].map { best.3 + $0 })
        guard best.0 > 0.15 else { return nil }
        let s = symbols(best.1, best.2, best.3)
        for g in [1, 2, 3] {
            let soft = Self.soft(s, g)
            guard let d = Conv.decode(Self.order.map { soft[$0] }, bits: 50) else { continue }
            let code = Conv.encode(d.bits)
            var tone = [Int](repeating: 0, count: 162); for (i, p) in Self.order.enumerated() { tone[p] = SyncMode.wspr[p] + 2 * Int(code[i]) }
            var sg: Float = 0, no: Float = 1e-20
            for k in 0..<162 { sg += s[k][tone[k]].mag2; no += s[k][tone[k] ^ 2].mag2 }
            // quota dell'energia nel tono giusto fra i due possibili: a caso, con il percorso migliore, resta bassa
            let share = sg / (sg + no)
            let right = (0..<162).map { s[$0][tone[$0]] }, c = Slow.coherence(right, 7) + Slow.coherence(right, 3) + d.fit
            // il sincronismo misura la forza del segnale per conto suo: se i dati sembrano molto più netti, è un falso allineamento
            let force = max(0, 2 * share - 1) / max(1 - share, 1e-6), even = best.0 > 0.72 * force / (force + 4)
            let fs = 4 * best.0 / max(1 - best.0, 1e-6), low = share < 0.92 * (fs + 1) / (fs + 2)
            // col fading la fase non tiene: allora serve un codice quasi perfetto, e nessun vicino forte che possa sbavare fin qui
            guard even, !low, c > 1.87 || (d.fit > 0.86 && share > 0.80 && !crowded(z, best, T, len, 1.5 * sg)), let l = text(d.bits) else { continue }
            // le stazioni WSPR stanno fra 1400 e 1600 Hz: altrove si crede solo a un segnale netto
            let hz = w.f + 1.5 * m.spacing + best.2; guard (1380...1620).contains(hz) || c > 2 || d.fit > 0.92 else { continue }
            let snr = 10 * log10(max(Double(sg / no) - 1, 0.01)) - 10 * log10(2500 / m.spacing)
            defer { nextID += 1 }
            var r = Reading(id: nextID, mode: "WSPR", start: t0 + Double(best.1) / Self.rate, freq: w.f + 1.5 * m.spacing + best.2, snr: Int(snr.rounded()), text: l.text, from: l.call, to: nil, grid: l.grid)
            r.power = l.dbm; r.checked = c > 2 || d.fit > 0.92
            return r
        }
        return nil
    }
    /// Vero se lì accanto (±15 Hz) c'è una stazione più forte.
    private func crowded(_ z: [C], _ b: (Float, Int, Double, Double), _ T: Double, _ len: Int, _ limit: Float) -> Bool {
        for q in stride(from: -10.0, through: 10, by: 1) where abs(q) > 2.4 {
            let a = -2 * Double.pi * (q * m.spacing + b.2) / Self.rate, d = C(re: Float(cos(a)), im: Float(sin(a))); var p: Float = 0
            for k in stride(from: 0, to: 162, by: 2) {
                let at = Int((2 * Self.rate + Double(b.1) + Double(k) * T).rounded()); guard at >= 0, at + len <= z.count else { continue }
                var r = C(re: 1, im: 0), s = C(); for i in 0..<len { s = s + z[at + i] * r; r = r * d }; p += 2 * s.mag2
            }
            if p > limit { return true }
        }
        return false
    }
    /// Bit morbidi, sommando in fase `g` simboli alla volta.
    private static func soft(_ s: [[C]], _ g: Int) -> [Float] {
        var o = [Float](repeating: 0, count: 162), k = 0
        while k < 162 {
            let n = min(g, 162 - k); var one = [Float](repeating: 0, count: n), nul = one
            for v in 0..<(1 << n) {
                var c = C(); for j in 0..<n { c = c + s[k + j][SyncMode.wspr[k + j] + 2 * (v >> j & 1)] }
                let a = c.mag; for j in 0..<n { if v >> j & 1 == 1 { one[j] = max(one[j], a) } else { nul[j] = max(nul[j], a) } }
            }
            for j in 0..<n { o[k + j] = one[j] - nul[j] }
            k += n
        }
        return o
    }

    // MARK: testo

    private static let an = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ ")
    private func text(_ b: [UInt8]) -> (text: String, call: String?, grid: String?, dbm: Int)? {
        func v(_ a: Int, _ n: Int) -> Int { b[a..<a + n].reduce(0) { $0 << 1 | Int($1) } }
        var n = v(0, 28); let g = v(28, 15), p = v(43, 7) - 64
        var c = [Character](repeating: " ", count: 6)
        for i in [5, 4, 3] { c[i] = Self.an[n % 27 + 10]; n /= 27 }
        c[2] = Self.an[n % 10]; n /= 10; c[1] = Self.an[n % 36]; n /= 36
        guard n < 37 else { return nil }; c[0] = Self.an[n]
        if p < 0 {              // locatore a sei lettere, nominativo ridotto a un codice
            let q = String([c[5], c[0], c[1], c[2], c[3], c[4]]), dbm = -(p + 1), l = Array(q)
            guard Self.power(dbm), l[0] >= "A", l[0] <= "R", l[1] >= "A", l[1] <= "R", l[2].isNumber, l[3].isNumber, l[4] >= "A", l[4] <= "X", l[5] >= "A", l[5] <= "X" else { return nil }
            let who = heard[g]; return ("\(who.map { "<\($0)>" } ?? "<…>") \(q) \(dbm)", who, q, dbm)
        }
        var call = String(c).trimmingCharacters(in: .whitespaces)
        if call.hasPrefix("3D0") { call = "3DA0" + call.dropFirst(3) } else if call.first == "Q", call.dropFirst().first?.isLetter == true { call = "3X" + call.dropFirst() }
        guard call.count >= 3, !call.contains(" "), call.contains(where: \.isLetter) else { return nil }
        if [0, 3, 7].contains(p % 10) {
            guard p <= 60, g < 32400, SpokenCalls.valid(call) else { return nil }
            let lon = 179 - g / 180, lat = g % 180
            let q = String([Character(UnicodeScalar(UInt8(65 + lon / 10))), Character(UnicodeScalar(UInt8(65 + lat / 10)))]) + "\(lon % 10)\(lat % 10)"
            heard[Self.hash(call)] = call
            return ("\(call) \(q) \(p)", call, q, p)
        }
        // nominativo con prefisso o suffisso
        let u = p % 10, add = u > 7 ? u - 7 : u > 3 ? u - 3 : u, dbm = p - add
        guard Self.power(dbm), SpokenCalls.valid(call) else { return nil }
        var x = g + 32768 * (add - 1); let full: String
        if x < 60000 {
            guard x < 50653 else { return nil }
            var pre: [Character] = []; for _ in 0..<3 { pre.insert(Self.an[x % 37], at: 0); x /= 37 }
            let s = String(pre).trimmingCharacters(in: .whitespaces); guard s.range(of: "^([A-Z]{1,2}[0-9]?|[0-9][A-Z][0-9]?|[A-Z][0-9][A-Z])$", options: .regularExpression) != nil else { return nil }
            full = s + "/" + call
        } else {
            x -= 60000
            guard x < 126 else { return nil }
            full = call + "/" + (x < 36 ? String(Self.an[x]) : "\((x - 26) / 10)\((x - 26) % 10)")
        }
        heard[Self.hash(full)] = full
        return ("\(full) \(dbm)", full, nil, dbm)
    }
    private static func power(_ d: Int) -> Bool { d >= 0 && d <= 60 && [0, 3, 7].contains(d % 10) }

    /// Codice a 15 bit del nominativo: la funzione «lookup3» di Bob Jenkins, di pubblico dominio.
    static func hash(_ s: String) -> Int {
        let k = Array(s.utf8); func rot(_ x: UInt32, _ n: UInt32) -> UInt32 { x << n | x >> (32 - n) }
        var a = 0xdeadbeef &+ UInt32(k.count) &+ 146, b = a, c = a, i = 0
        func w(_ o: Int) -> UInt32 { (0..<4).reduce(0) { $0 | (o + $1 < k.count ? UInt32(k[o + $1]) << UInt32(8 * $1) : 0) } }
        while k.count - i > 12 {
            a = a &+ w(i); b = b &+ w(i + 4); c = c &+ w(i + 8); i += 12
            a = a &- c; a ^= rot(c, 4); c = c &+ b; b = b &- a; b ^= rot(a, 6); a = a &+ c; c = c &- b; c ^= rot(b, 8); b = b &+ a
            a = a &- c; a ^= rot(c, 16); c = c &+ b; b = b &- a; b ^= rot(a, 19); a = a &+ c; c = c &- b; c ^= rot(b, 4); b = b &+ a
        }
        a = a &+ w(i); b = b &+ w(i + 4); c = c &+ w(i + 8)
        c ^= b; c = c &- rot(b, 14); a ^= c; a = a &- rot(c, 11); b ^= a; b = b &- rot(a, 25); c ^= b; c = c &- rot(b, 16)
        a ^= c; a = a &- rot(c, 4); b ^= a; b = b &- rot(a, 14); c ^= b; c = c &- rot(b, 24)
        return Int(c & 32767)
    }

    // MARK: scrittura, per i segnali di prova
    static func encode(_ call: String, _ grid: String, _ dbm: Int) -> [Int] {
        var c = Array(call); if !c[2].isNumber { c.insert(" ", at: 0) }; while c.count < 6 { c.append(" ") }
        let x = c.map { an.firstIndex(of: $0)! }, g = Array(grid).map { Int($0.asciiValue!) }
        let n = ((((x[0] * 36 + x[1]) * 10 + x[2]) * 27 + x[3] - 10) * 27 + x[4] - 10) * 27 + x[5] - 10
        let q = (179 - 10 * (g[0] - 65) - (g[2] - 48)) * 180 + 10 * (g[1] - 65) + g[3] - 48
        func bits(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> (n - 1 - $0) & 1) } }
        let code = Conv.encode(bits(n, 28) + bits(q, 15) + bits(dbm + 64, 7))
        var t = SyncMode.wspr; for (i, p) in order.enumerated() { t[p] += 2 * Int(code[i]) }
        return t
    }
}

/// Misure interne stampate dal banco con --misure.
enum Tune {
    nonisolated(unsafe) static var on = false
    static func note(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }
}
