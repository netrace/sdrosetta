import Foundation

/// Messaggi da 72 bit di JT65 e JT9: due nominativi e un locatore o rapporto, oppure 13 caratteri liberi.
enum JtText {
    private static let an = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ "), free = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ +-./?")
    static let base = 37 * 36 * 10 * 27 * 27 * 27, grids = 32400
    struct Message { var text: String, from: String?, to: String?, grid: String?, free = false }

    private static func call(_ v: Int) -> String? {
        if v == base + 1 { return "CQ" }; if v == base + 2 { return "QRZ" }; if v == 267_796_945 { return "DE" }
        if v > base + 2, v <= base + 1002 { return String(format: "CQ %03d", v - base - 3) }
        guard v < base else { return nil }
        var n = v, c = [Character](repeating: " ", count: 6)
        for i in [5, 4, 3] { c[i] = an[n % 27 + 10]; n /= 27 }
        c[2] = an[n % 10]; n /= 10; c[1] = an[n % 36]; n /= 36; c[0] = an[n]
        let s = String(c).trimmingCharacters(in: .whitespaces)
        return SpokenCalls.valid(s) ? s : nil
    }
    static func parse(_ b: [UInt8]) -> Message? {
        func v(_ a: Int, _ n: Int) -> Int { b[a..<a + n].reduce(0) { $0 << 1 | Int($1) } }
        var p = v(0, 28), q = v(28, 28), g = v(56, 16)
        if g >= 32768 {
            g -= 32768; g += 32768 * (p & 1) + 65536 * (q & 1); p >>= 1; q >>= 1
            var o: [Character] = []
            for (x, n) in [(p, 5), (q, 5), (g, 3)] { var x = x, w: [Character] = []; for _ in 0..<n { w.insert(free[x % 42], at: 0); x /= 42 }; guard x == 0 else { return nil }; o += w }
            let s = String(o).trimmingCharacters(in: .whitespaces)
            return s.isEmpty ? nil : Message(text: s, from: nil, to: nil, grid: nil, free: true)
        }
        guard let to = call(p), let from = call(q), !["CQ", "QRZ", "DE"].contains(where: { from.hasPrefix($0) && from.count < 4 || from.hasPrefix("CQ ") }) else { return nil }
        var tail = "", grid: String?
        if g < grids {
            let lon = 179 - g / 180, lat = g % 180
            let s = String([Character(UnicodeScalar(UInt8(65 + lon / 10))), Character(UnicodeScalar(UInt8(65 + lat / 10)))]) + "\(lon % 10)\(lat % 10)"
            // rapporti fuori scala, scritti come locatori in mezzo all'Antartide
            if s.hasPrefix("KA") || s.hasPrefix("LA") { tail = (s.hasPrefix("L") ? "R" : "") + String(format: "%+03d", Int(s.suffix(2))! - 50) } else { grid = s; tail = s }
        } else {
            switch g - grids - 1 {
            case 0: break
            case let n where n <= 30: tail = String(format: "-%02d", n)
            case let n where n <= 60: tail = String(format: "R-%02d", n - 30)
            case 61: tail = "RO"; case 62: tail = "RRR"; case 63: tail = "73"
            default: return nil
            }
        }
        return Message(text: "\(to) \(from) \(tail)".trimmingCharacters(in: .whitespaces), from: from, to: to.hasPrefix("CQ") ? "CQ" : to == "QRZ" || to == "DE" ? nil : to, grid: grid)
    }
    /// Per i segnali di prova: «CQ IK4MRT JN54» o «G4XYZ IK4MRT R-12».
    static func pack(_ s: String) -> [UInt8] {
        let w = s.split(separator: " ").map(String.init)
        func c(_ s: String) -> Int {
            if s == "CQ" { return base + 1 }
            var t = Array(s); if !(t.count > 2 && t[2].isNumber) { t.insert(" ", at: 0) }; while t.count < 6 { t.append(" ") }
            let i = t.map { an.firstIndex(of: $0)! }
            return ((((i[0] * 36 + i[1]) * 10 + i[2]) * 27 + i[3] - 10) * 27 + i[4] - 10) * 27 + i[5] - 10
        }
        let t = w[2], l = Array(t.utf8).map(Int.init), g: Int
        if t == "RRR" { g = grids + 63 } else if t == "73" { g = grids + 64 } else if t.hasPrefix("R-") { g = grids + 31 + Int(t.dropFirst(2))! } else if t.hasPrefix("-") { g = grids + 1 + Int(t.dropFirst())! }
        else { g = (179 - (l[0] - 65) * 10 - l[2] + 48) * 180 + (l[1] - 65) * 10 + l[3] - 48 }
        return [(c(w[0]), 28), (c(w[1]), 28), (g, 16)].flatMap { v, n in (0..<n).map { UInt8(v >> (n - 1 - $0) & 1) } }
    }
}

/// Reed-Solomon (63,12) di JT65: corregge finché 2 × errori + simboli scartati ≤ 51.
enum Rs63 {
    private static let tab: (e: [Int], l: [Int]) = {
        var e = [Int](repeating: 0, count: 126), l = [Int](repeating: 0, count: 64), x = 1
        for i in 0..<63 { e[i] = x; e[i + 63] = x; l[x] = i; x <<= 1; if x > 63 { x ^= 0x43 } }
        return (e, l)
    }()
    @inline(__always) private static func mul(_ a: Int, _ b: Int) -> Int { a == 0 || b == 0 ? 0 : tab.e[tab.l[a] + tab.l[b]] }
    @inline(__always) private static func pow(_ n: Int) -> Int { tab.e[((n % 63) + 63) % 63] }
    /// Parola di codice: il coefficiente di x^i è all'indice i, i dati stanno in alto.
    static func encode(_ d: [Int]) -> [Int] {
        var gen = [1]; for r in 3..<54 { var n = [Int](repeating: 0, count: gen.count + 1); for (i, c) in gen.enumerated() { n[i + 1] ^= c; n[i] ^= mul(c, pow(r)) }; gen = n }
        var c = [Int](repeating: 0, count: 51) + d
        for i in stride(from: 62, through: 51, by: -1) { let q = c[i]; if q != 0 { for (j, k) in gen.enumerated() { c[i - 51 + j] ^= mul(q, k) } } }
        return Array(c[0..<51]) + d
    }
    static func decode(_ r: [Int], erased: [Int]) -> [Int]? {
        let N = 51, s = (0..<N).map { j in (0..<63).reduce(0) { $0 ^ (r[$1] == 0 ? 0 : tab.e[(tab.l[r[$1]] + $1 * (3 + j)) % 63]) } }
        if s.allSatisfy({ $0 == 0 }) { return r }
        guard erased.count < N else { return nil }
        // Berlekamp-Massey partendo dal polinomio dei simboli scartati
        var lam = [Int](repeating: 0, count: N + 2); lam[0] = 1
        for p in erased { for i in stride(from: N, through: 1, by: -1) { lam[i] ^= mul(lam[i - 1], pow(p)) } }
        var b = lam, L = erased.count
        for n in erased.count..<N {
            var d = 0; for i in 0...min(n, L) { d ^= mul(lam[i], s[n - i]) }
            b.insert(0, at: 0); b.removeLast()
            if d != 0 {
                let t = (0..<lam.count).map { lam[$0] ^ mul(d, b[$0]) }
                if 2 * L <= n + erased.count { L = n + 1 + erased.count - L; let inv = pow(-tab.l[d]); b = lam.map { mul($0, inv) } }
                lam = t
            }
        }
        guard let deg = lam.lastIndex(where: { $0 != 0 }), deg <= L, 2 * (deg - erased.count) + erased.count <= N else { return nil }
        var om = [Int](repeating: 0, count: N); for i in 0..<N { for j in 0...min(i, deg) { om[i] ^= mul(lam[j], s[i - j]) } }
        var out = r, roots = 0
        for p in 0..<63 {
            var v = 0; for i in 0...deg { v ^= mul(lam[i], pow(-p * i)) }
            guard v == 0 else { continue }
            roots += 1
            var num = 0, den = 0
            for i in 0..<N { num ^= mul(om[i], pow(-p * i)) }
            for i in stride(from: 1, through: deg, by: 2) { den ^= mul(lam[i], pow(-p * (i - 1))) }
            guard den != 0 else { return nil }
            if num != 0 { out[p] ^= mul(mul(num, pow(-tab.l[den])), pow(p * (1 - 3))) }
        }
        return roots == deg ? out : nil
    }
}

/// Lettura di JT65 (A) e JT9.
final class JtDecoder: SlowReader {
    private var told: [(String, Double)] = [], nextID: Int
    private let is65: Bool, rate: Double, order9 = Conv.order(206)
    init(_ name: String) { is65 = name == "JT65"; rate = is65 ? 400 : 100; nextID = is65 ? 2_000_001 : 3_000_001; super.init(name, weak: is65 ? 0.12 : 0.19) }

    func push(_ x: [Float]) -> (found: [SyncSearch.Found], read: [Reading]) {
        var out: [Reading] = []
        let f = push(x) { w in
            guard let r = attempt(w) else { return false }
            if !told.contains(where: { $0.0 == r.text && abs($0.1 - r.start) < 20 }) { told.append((r.text, r.start)); out.append(r) }
            return true
        }
        told.removeAll { Double(base) / FS - $0.1 > 300 }
        return (f, out)
    }
    static func gray(_ n: Int) -> Int { n ^ (n >> 1) }
    static func ungray(_ n: Int) -> Int { var v = n, s = n >> 1; while s > 0 { v ^= s; s >>= 1 }; return v }
    /// Toni di JT65: sincronismo 0, dati da 2 a 65.
    static func tones65(_ b: [UInt8]) -> [Int] {
        let d = (0..<12).map { i in b[6 * i..<6 * i + 6].reduce(0) { $0 << 1 | Int($1) } }, c = Rs63.encode(d)
        var k = 0; let mixed = (0..<63).map { gray(c[$0 / 9 + 7 * ($0 % 9)]) }
        return SyncMode.jt65.map { if $0 == 1 { return 0 }; k += 1; return mixed[k - 1] + 2 }
    }
    /// Toni di JT9: sincronismo 0, dati da 1 a 8.
    static func tones9(_ b: [UInt8]) -> [Int] {
        let c = Conv.encode(b), o = Conv.order(206); var s = [UInt8](repeating: 0, count: 207), k = 0
        for (i, p) in o.enumerated() { s[p] = c[i] }
        return (1...85).map { if SyncMode.jt9.contains($0) { return 0 }; k += 1; let j = 3 * (k - 1); return gray(Int(s[j]) << 2 | Int(s[j + 1]) << 1 | Int(s[j + 2])) + 1 }
    }

    private func attempt(_ w: SyncSearch.Found) -> Reading? {
        let T = m.sym * rate, len = Int(T), lead = 1.0, dec = Int(FS / rate), t0 = w.end - Double(m.nsym) * m.sym
        let f0 = w.f + (is65 ? 4 * m.spacing : 0), mid = is65 ? 33.0 : 4.0, wl = dec * 3 / 2
        let z = cut(f0 + mid * m.spacing, from: t0 - lead, seconds: Double(m.nsym) * m.sym + 2 * lead, step: dec, win: hann(wl).map { $0 * 2 / Float(wl) })
        func at(_ dt: Int, _ k: Int) -> Int { Int((lead * rate + Double(dt) + Double(k) * T).rounded()) }
        /// tono `t` del simbolo `k`, con la fase riportata all'inizio della trasmissione
        func bin(_ dt: Int, _ df: Double, _ dr: Double, _ k: Int, _ t: Int) -> C {
            let i = at(dt, k); guard i >= 0, i + len <= z.count else { return C() }
            let u = Double(k) / Double(m.nsym) - 0.5, a = -2 * Double.pi * ((Double(t) - mid) * m.spacing + df + dr * u) / rate, d = C(re: Float(cos(a)), im: Float(sin(a)))
            var r = C(re: 1, im: 0), s = C(); for q in i..<i + len { s = s + z[q] * r; r = r * d }
            let p = -2 * Double.pi * ((df + dr * (u - 0.5) / 2) * Double(k) * m.sym - mid * Double(k)); return s * C(re: Float(cos(p)), im: Float(sin(p)))
        }
        let marks = m.sync.map(\.0)
        func score(_ dt: Int, _ df: Double, _ dr: Double) -> Float { marks.reduce(0) { $0 + bin(dt, df, dr, $1, 0).mag2 } }
        var best: (Float, Int, Double, Double) = (0, 0, 0, 0)
        func go(_ a: [Int], _ b: [Double], _ c: [Double]) { for r in c { for d in a { for f in b { let v = score(d, f, r); if v > best.0 { best = (v, d, f, r) } } } } }
        let s = m.spacing, q = Int(T / 8)
        go([-q, 0, q], [-0.5, -0.25, 0, 0.25, 0.5].map { $0 * s }, [0])
        go([best.1], [-0.25, 0, 0.25].map { best.2 + $0 * s }, [-1.5, -0.75, 0.75, 1.5].map { $0 * s })
        go([-q / 2, 0, q / 2].map { best.1 + $0 }, [-0.12, 0, 0.12].map { best.2 + $0 * s }, [best.3])
        let (_, dt, df, dr) = best, data = (0..<m.nsym).filter { !marks.contains($0) }
        let raw = data.map { k in (0..<(is65 ? 64 : 8)).map { bin(dt, df, dr, k, $0 + (is65 ? 2 : 1)) } }, e = raw.map { $0.map(\.mag2) }
        let noise = e.map { $0.sorted()[$0.count / 2] }.reduce(0, +) / Float(e.count) / 0.693, sync = best.0 / Float(marks.count) / max(noise, 1e-20) - 1
        guard let (msg, sure) = is65 ? read65(e, sync) : read9(e, raw, sync, { bin(dt, df, dr, $0, 0) }, data) else { return nil }
        let snr = 10 * log10(max(Double(sync), 0.05) * m.spacing / 2500)
        defer { nextID += 1 }
        var r = Reading(id: nextID, mode: m.name, start: t0 + Double(dt) / rate, freq: f0 + df, snr: Int(snr.rounded()), text: msg.text, from: msg.from, to: msg.to, grid: msg.grid)
        r.checked = sure
        return r
    }

    private func read65(_ e: [[Float]], _ sync: Float) -> (JtText.Message, Bool)? {
        // per ogni simbolo il tono più forte e quanto stacca il secondo; poi ordine naturale del codice
        var sym = [Int](repeating: 0, count: 63), rel = [Float](repeating: 0, count: 63), pos = [Int](repeating: 0, count: 63)
        for i in 0..<63 {
            let p = i / 9 + 7 * (i % 9), v = e[i], a = v.indices.max { v[$0] < v[$1] }!; var b: Float = 0; for (j, x) in v.enumerated() where j != a { b = max(b, x) }
            sym[p] = Self.ungray(a); rel[p] = v[a] / max(v[a] + b, 1e-20); pos[p] = i
        }
        let rank = (0..<63).sorted { rel[$0] < rel[$1] }; var seed: UInt64 = 1
        func rnd() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float(seed >> 40) / 16777216 }
        for n in 0..<1500 {
            // prima si scartano i più dubbi in ordine, poi a caso con la stessa preferenza
            var out = Array(rank.prefix(min(n, 9) * 5))
            if n > 9 { out = (0..<63).map { ($0, Float($0) + 26 * (rnd() - 0.5)) }.sorted { $0.1 < $1.1 }.prefix(30 + n % 4 * 4).map { rank[$0.0] } }
            guard let c = Rs63.decode(sym, erased: out) else { continue }
            var sg: Float = 0, all: Float = 0, top = 0, same = [Int](repeating: 0, count: 64)
            for p in 0..<63 { if c[p] == sym[p] { same[c[p]] += 1 }; sg += e[pos[p]][Self.gray(c[p])]; all += e[pos[p]].reduce(0, +) }
            // una portante ferma riempie sempre lo stesso tono, e una parola di soli simboli uguali è valida: ogni tono conta al massimo quattro volte
            top = same.reduce(0) { $0 + min(4, $1) }
            // 26 simboli su 63 uguali a una parola di codice: per caso succede meno di una volta su un milione di tentativi. E
            // i toni letti devono avere la forza che il sincronismo misura per conto suo
            let force = sg / 63 / max((all - sg) / (63 * 63), 1e-20) - 1
            guard top >= 26, force > 0.5 * sync, force < 2.5 * sync + 1 else { continue }
            let b = c[51...].flatMap { v in (0..<6).map { UInt8(v >> (5 - $0) & 1) } }
            if Tune.on { FileHandle.standardError.write("JT65 uguali \(top) forza \(force) sinc \(sync) \(JtText.parse(b)?.text ?? "-") \(sym)\n".data(using: .utf8)!) }
            guard let m = JtText.parse(b), !m.free || top >= 32 else { return nil }
            return (m, true)
        }
        return nil
    }
    private func read9(_ e: [[Float]], _ raw: [[C]], _ sync: Float, _ mark: (Int) -> C, _ data: [Int]) -> (JtText.Message, Bool)? {
        var soft = [Float](repeating: 0, count: 207)
        for (i, v) in e.enumerated() { for b in 0..<3 {
            var one: Float = 0, nul: Float = 0
            for t in 0..<8 { let a = v[t].squareRoot(); if Self.ungray(t) >> (2 - b) & 1 == 1 { one = max(one, a) } else { nul = max(nul, a) } }
            soft[3 * i + b] = one - nul
        } }
        guard let d = Conv.decode(order9.map { soft[$0] }, bits: 72) else { return nil }
        let t = Self.tones9(d.bits); var line = (0..<85).map { t[$0] == 0 ? mark($0) : C() }, sg: Float = 0, all: Float = 0
        for (i, k) in data.enumerated() { line[k] = raw[i][t[k] - 1]; sg += line[k].mag2; all += e[i].reduce(0, +) }
        let force = sg / 69 / max((all - sg) / (69 * 7), 1e-20) - 1, c = Slow.coherence(line, 5) + Slow.coherence(line, 3)
        if Tune.on { FileHandle.standardError.write(String(format: "JT9 forza %.2f sinc %.2f coer %.2f fit %.2f %@\n", force, sync, c, d.fit, JtText.parse(d.bits)?.text ?? "-").data(using: .utf8)!) }
        guard force > 0.5 * sync, force < 2 * sync + 1, d.fit > 0.83 || (d.fit > 0.79 && c > 1), let m = JtText.parse(d.bits), !m.free || c + d.fit > 2 else { return nil }
        return (m, d.fit > 0.86 || c > 1.2)
    }
}
