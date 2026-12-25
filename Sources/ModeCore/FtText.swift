import Foundation

/// Un messaggio FT8 o FT4 letto: il CRC garantisce il testo.
public struct FtMessage: Sendable, Equatable {
    public let mode: String, start: Double, freq: Double, snr: Int, text: String     // `start` in secondi di ascolto, `freq` audio
    public let from: String?, to: String?, grid: String?
    public var cq: Bool { text.hasPrefix("CQ") }
}

/// Dai 77 bit alle parole. I nominativi lunghi viaggiano ridotti a un codice: si riconoscono se già sentiti per intero.
final class FtText {
    struct Line { var text: String, from: String?, to: String?, grid: String? }
    private var h22: [Int: String] = [:], h12: [Int: String] = [:], h10: [Int: String] = [:]
    private static let full = Array(" 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ+-./?"), an = Array(" 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ/"), tokens = 2063592, m22 = 4194304

    static func hash(_ c: String) -> Int {
        var n: UInt64 = 0
        for x in Array(c.padding(toLength: 11, withPad: " ", startingAt: 0)) { n = n &* 38 &+ UInt64(an.firstIndex(of: x) ?? 0) }
        return Int((47055833459 &* n) >> 42)
    }
    private func learn(_ c: String) { let h = Self.hash(c); h22[h] = c; h12[h >> 10] = c; h10[h >> 12] = c }

    private enum Who { case token(String), call(String), hashed(String?) 
        var text: String { switch self { case .token(let s), .call(let s): s; case .hashed(let s): s.map { "<\($0)>" } ?? "<…>" } }
        var call: String? { switch self { case .token: nil; case .call(let s): s; case .hashed(let s): s } }
    }
    private func who(_ v: Int, _ suffix: String?) -> Who? {
        if v < Self.tokens {
            if v < 3 { return .token(["DE", "QRZ", "CQ"][v]) }
            if v <= 1002 { return .token(String(format: "CQ %03d", v - 3)) }
            guard v <= 532443 else { return nil }
            var n = v - 1003, s = ""; for _ in 0..<4 { s = String(n % 27 == 0 ? " " : Character(UnicodeScalar(UInt8(64 + n % 27)))) + s; n /= 27 }
            return .token("CQ " + s.trimmingCharacters(in: .whitespaces))
        }
        var n = v - Self.tokens
        if n < Self.m22 { return .hashed(h22[n]) }
        n -= Self.m22
        var c = [Character](repeating: " ", count: 6)
        for i in [5, 4, 3] { c[i] = n % 27 == 0 ? " " : Character(UnicodeScalar(UInt8(64 + n % 27))); n /= 27 }
        c[2] = Self.an[1 + n % 10]; n /= 10; c[1] = Self.an[1 + n % 36]; n /= 36
        guard n < 37 else { return nil }; c[0] = Self.an[n]
        var s = String(c).trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("3D0") { s = "3DA0" + s.dropFirst(3) } else if s.first == "Q", s.dropFirst().first?.isLetter == true { s = "3X" + s.dropFirst() }
        guard s.count >= 3, !s.contains(" ") else { return nil }
        if let suffix { s += suffix }
        return .call(s)
    }

    /// `sure` falso: decodifica al limite, si accettano solo i formati con nominativi credibili.
    func read(_ b: [UInt8], sure: Bool) -> Line? {
        func v(_ a: Int, _ n: Int) -> Int { b[a..<a + n].reduce(0) { $0 << 1 | Int($1) } }
        func join(_ p: [String?]) -> String { p.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ") }
        func keep(_ p: [Who]) -> Bool {
            for case .call(let c) in p { if !sure, !SpokenCalls.valid(String(c.split(separator: "/")[0])) { return false } }
            for case .call(let c) in p { learn(c) }
            return true
        }
        let i3 = v(74, 3), n3 = v(71, 3)
        switch i3 {
        case 1, 2:
            let suf = i3 == 1 ? "/R" : "/P"
            guard let a = who(v(0, 28), b[28] == 1 ? suf : nil), let c = who(v(29, 28), b[57] == 1 ? suf : nil), keep([a, c]) else { return nil }
            if case .token = c { return nil }
            let g = v(59, 15), r = b[58] == 1; var extra: String, grid: String?
            if g < 32400 {
                extra = String([Character(UnicodeScalar(UInt8(65 + g / 1800))), Character(UnicodeScalar(UInt8(65 + g / 100 % 18)))]) + String(format: "%02d", g % 100)
                grid = extra; if r { extra = "R " + extra }
            } else {
                switch g - 32400 { case 0: return nil; case 1: extra = ""; case 2: extra = "RRR"; case 3: extra = "RR73"; case 4: extra = "73"
                default: let d = g - 32435; guard d >= -50, d <= 50 else { return nil }; extra = (r ? "R" : "") + String(format: "%+03d", d) }
            }
            // RR73 è anche un locatore, in mezzo all'Artico: vale come saluto
            if grid == "RR73" { grid = nil }
            return Line(text: join([a.text, c.text, extra]), from: c.call, to: a.call, grid: grid)
        case 3:       // gare tipo RTTY Roundup
            guard let a = who(v(1, 28), nil), let c = who(v(29, 28), nil), keep([a, c]) else { return nil }
            if case .token = c { return nil }
            let s = v(61, 13), place = Self.places
            let e = s > 8000 ? (s - 8001 < place.count ? place[s - 8001] : nil) : String(format: "%04d", s)
            guard let e else { return nil }
            return Line(text: join([b[0] == 1 ? "TU;" : nil, a.text, c.text, (b[57] == 1 ? "R" : "") + "5\(v(58, 3) + 2)9", e]), from: c.call, to: a.call, grid: nil)
        case 4:
            var n = b[12..<70].reduce(UInt64(0)) { $0 << 1 | UInt64($1) }, s = ""
            for _ in 0..<11 { s = String(Self.an[Int(n % 38)]) + s; n /= 38 }
            s = s.trimmingCharacters(in: .whitespaces)
            guard n == 0, s.count >= 3, !s.contains(" "), s.contains(where: \.isNumber), s.contains(where: \.isLetter), sure || s.contains("/") || SpokenCalls.valid(s) else { return nil }
            learn(s)
            let other = h12[v(0, 12)], o = other.map { "<\($0)>" } ?? "<…>", flip = b[70] == 1
            if b[73] == 1 { return Line(text: "CQ " + s, from: s, to: nil, grid: nil) }
            return Line(text: join([flip ? s : o, flip ? o : s, ["", "RRR", "RR73", "73"][v(71, 2)]]), from: flip ? other : s, to: flip ? s : other, grid: nil)
        case 0 where n3 == 0:
            guard sure else { return nil }
            var d = [Int](repeating: 0, count: 9); for i in 0..<71 { d[(i + 1) / 8] |= Int(b[i]) << (7 - (i + 1) % 8) }
            var s = ""
            for _ in 0..<13 { var r = 0; for i in 0..<9 { r = r << 8 | d[i]; d[i] = r / 42; r %= 42 }; s = String(Self.full[r]) + s }
            s = s.trimmingCharacters(in: .whitespaces)
            return s.isEmpty ? nil : Line(text: s, from: nil, to: nil, grid: nil)
        case 0 where n3 == 1:     // spedizioni: due corrispondenti in un colpo
            guard let a = who(v(0, 28), nil), let c = who(v(28, 28), nil), keep([a, c]) else { return nil }
            let h = h10[v(56, 10)]
            return Line(text: "\(a.text) RR73; \(c.text) \(h.map { "<\($0)>" } ?? "<…>") " + String(format: "%+03d", 2 * v(66, 5) - 30), from: h, to: c.call, grid: nil)
        case 0 where n3 == 5:
            guard sure else { return nil }
            return Line(text: "TELEMETRY " + String((0..<18).map { k -> Character in let a = 4 * k - 1; return Array("0123456789ABCDEF")[a < 0 ? v(0, 3) : v(a, 4)] }), from: nil, to: nil, grid: nil)
        default: return nil
        }
    }
    private static let places = "AL AK AZ AR CA CO CT DE FL GA HI ID IL IN IA KS KY LA ME MD MA MI MN MS MO MT NE NV NH NJ NM NY NC ND OH OK OR PA RI SC SD TN TX UT VT VA WA WV WI WY NB NS QC ON MB SK AB BC NWT NF LB NU YT PEI DC".split(separator: " ").map(String.init)

    /// I 50 bit di FST4W: come il WSPR, ma con i nominativi scritti alla maniera di FT8.
    func beacon(_ b: [UInt8]) -> (text: String, call: String?, grid: String?, dbm: Int?)? {
        func v(_ a: Int, _ n: Int) -> Int { b[a..<a + n].reduce(0) { $0 << 1 | Int($1) } }
        func square(_ g: Int) -> String { String([Character(UnicodeScalar(UInt8(65 + g / 1800))), Character(UnicodeScalar(UInt8(65 + g / 100 % 18)))]) + String(format: "%02d", g % 100) }
        func an(_ i: Int) -> Character { Self.an[i + 1] }
        if b[49] == 0, b[48] == 1 {         // locatore a sei lettere e nominativo ridotto a un codice
            guard b[47] == 0 else { return nil }
            let g = v(22, 25), x = g / 25 % 25, y = g % 25, who = h22[v(0, 22)]; guard g / 625 < 32400, x < 24 && y < 24 || x == 24 && y == 24 else { return nil }
            let q = square(g / 625) + (x == 24 ? "" : String([Character(UnicodeScalar(UInt8(65 + x))), Character(UnicodeScalar(UInt8(65 + y)))]))
            return ("\(who.map { "<\($0)>" } ?? "<…>") \(q)", who, q, nil)
        }
        let p = v(44, 5), dbm = Int((Double(p) * 10 / 3).rounded())
        guard case .call(let c)? = who(v(0, 28), nil), SpokenCalls.valid(c) else { return nil }
        if b[49] == 0 {
            let p = v(43, 5), g = v(28, 15), dbm = Int((Double(p) * 10 / 3).rounded()); guard p <= 18, g < 32400 else { return nil }
            learn(c); return ("\(c) \(square(g)) \(dbm)", c, square(g), dbm)
        }
        guard p <= 18 else { return nil }
        var x = v(28, 16), s = ""
        if x < 46656 { repeat { s = String(an(x % 36)) + s; x /= 36 } while x > 0; s += "/" + c } else {
            x -= 46656
            switch x { case ..<36: s = String(an(x)); case ..<1296: s = String([an(x / 36), an(x % 36)]); case ..<12960: s = String([an(x / 360), an(x / 10 % 36), an(x % 10)]); default: return nil }
            s = c + "/" + s
        }
        learn(s); return ("\(s) \(dbm)", s, nil, dbm)
    }

    // MARK: scrittura, per i segnali di prova
    static func pack(_ text: String) -> [UInt8]? {
        let w = text.split(separator: " ").map(String.init); guard w.count >= 2 else { return nil }
        func bits(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> (n - 1 - $0) & 1) } }
        func call(_ s: String) -> Int? {
            if s == "CQ" { return 2 }
            var c = Array(s); if c.count > 2, !c[2].isNumber || c.count > 1 && c[1].isNumber && !(c.count > 2 && c[2].isNumber) { c.insert(" ", at: 0) }
            while c.count < 6 { c.append(" ") }
            guard c.count == 6, let a = an.firstIndex(of: c[0]), let b = an.firstIndex(of: c[1]), b > 0, let d = c[2].wholeNumberValue else { return nil }
            var n = (a * 36 + b - 1) * 10 + d
            for x in c[3...] { n = n * 27 + (x == " " ? 0 : Int(x.asciiValue!) - 64) }
            return tokens + m22 + n
        }
        guard let a = call(w[0]), let c = call(w[1]) else { return nil }
        var r = 0, g = 32401
        if w.count > 2 {
            let e = Array(w[2]).map { Int($0.asciiValue!) }
            if let k = ["RRR", "RR73", "73"].firstIndex(of: w[2]) { g = 32402 + k }
            else if let d = Int(w[2].hasPrefix("R") ? String(w[2].dropFirst()) : w[2]) { r = w[2].hasPrefix("R") ? 1 : 0; g = 32435 + d }
            else { g = ((e[0] - 65) * 18 + e[1] - 65) * 100 + (e[2] - 48) * 10 + e[3] - 48 }
        }
        return bits(a, 28) + [0] + bits(c, 28) + [0] + bits(r, 1) + bits(g, 15) + bits(1, 3)
    }
}
