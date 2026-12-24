import Foundation

/// Una trama JS8 letta: il CRC garantisce i bit.
struct Js8Frame { var mode: String, start: Double, freq: Double, snr: Int, bits: [UInt8], sure: Bool }

/// Dalle trame JS8 al testo. Un messaggio è fatto di più trame, una per turno, sulla stessa frequenza.
/// Formato e tabelle da JS8Core, (c) 2018 Jordan Sherer, licenza MIT; la lettura è scritta qui.
final class Js8 {
    static let modes = ["JS8 normale", "JS8 veloce", "JS8 turbo", "JS8 lento"]
    static func tones(_ code: [UInt8], _ mode: String) -> [Int] {
        let c = SyncMode.all.first { $0.name == mode }!.sync.map { $0.1[0] }
        func data(_ a: Int) -> [Int] { (0..<29).map { let i = a + 3 * $0; return Int(code[i] * 4 + code[i + 1] * 2 + code[i + 2]) } }
        return c[0..<7] + data(0) + c[7..<14] + data(87) + c[14..<21]
    }

    // MARK: tabelle del protocollo

    private static let an = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ /@"), base = 37 * 36 * 10 * 27 * 27 * 27
    private static let groups = "<....> @ALLCALL @JS8NET @DX/NA @DX/SA @DX/EU @DX/AS @DX/AF @DX/OC @DX/AN @REGION/1 @REGION/2 @REGION/3 @GROUP/0 @GROUP/1 @GROUP/2 @GROUP/3 @GROUP/4 @GROUP/5 @GROUP/6 @GROUP/7 @GROUP/8 @GROUP/9 @COMMAND @CONTROL @NET @NTS @RESERVE/0 @RESERVE/1 @RESERVE/2 @RESERVE/3 @RESERVE/4 @APRSIS @RAGCHEW @JS8 @EMCOMM @ARES @MARS @AMRRON @RACES @RAYNET @RADAR @SKYWARN @CQ @HB @QSO @QSOPARTY @CONTEST @FIELDDAY @SOTA @IOTA @POTA @QRP @QRO".split(separator: " ").map(String.init)
    private static let commands: [Int: String] = [0: "SNR?", 1: "DIT DIT", 2: "NACK", 3: "HEARING?", 4: "GRID?", 5: ">", 6: "STATUS?", 7: "STATUS", 8: "HEARING", 9: "MSG", 10: "MSG TO:", 11: "QUERY", 12: "QUERY MSGS", 13: "QUERY CALL", 14: "ACK", 15: "GRID", 16: "INFO?", 17: "INFO", 18: "FB", 19: "HW CPY?", 20: "SK", 21: "RR", 22: "QSL?", 23: "QSL", 24: "CMD", 25: "SNR", 26: "NO", 27: "YES", 28: "73", 29: "HEARTBEAT SNR", 30: "AGN?", 31: ""]
    private static let cq = ["CQ CQ CQ", "CQ DX", "CQ QRP", "CQ CONTEST", "CQ FIELD", "CQ FD", "CQ CQ", "CQ"]
    private static let huff: [String: Character] = {
        let s = "E 100 T 1101 A 0011 O 11111 I 11100 N 10111 S 10100 H 00011 R 00000 D 111011 L 110011 C 110001 U 101101 M 101011 W 001011 F 001001 G 000101 Y 000011 P 1111011 B 1111001 . 1110100 V 1100101 K 1100100 - 1100001 + 1100000 ? 1011001 ! 1011000 \" 1010101 X 1010100 0 0010101 J 0010100 1 0010001 Q 0010000 2 0001001 Z 0001000 3 0000101 5 0000100 4 11110101 9 11110100 8 11110001 6 11110000 7 11101011 / 11101010".split(separator: " ")
        var t: [String: Character] = ["01": " "]; for i in stride(from: 0, to: s.count, by: 2) { t[String(s[i + 1])] = Character(String(s[i])) }
        return t
    }()

    // MARK: una trama

    enum Piece: Equatable {
        case beacon(from: String, what: String, grid: String?)       // richiamo o CQ
        case identity(from: String, grid: String?)                   // nominativo composto; il resto segue
        case order(to: String, what: String)                         // comando di un nominativo composto
        case directed(from: String, to: String, what: String)
        case data(String)
    }
    static func parse(_ b: [UInt8]) -> Piece? {
        func v(_ a: Int, _ n: Int) -> Int { b[a..<a + n].reduce(0) { $0 << 1 | Int($1) } }
        if b[72] == 1 { return words(b[0..<72]).map { .data($0) } }
        switch v(0, 3) {
        case 0, 1, 2:
            guard let c = long(v(3, 50)) else { return nil }
            let x = v(53, 16), k = v(69, 3)
            if v(0, 3) == 0 { return .beacon(from: c, what: x >> 15 == 1 ? cq[k] : "HB", grid: grid(x & 0x7FFF)) }
            if x > 32400, x >= 32410, x < 32767 {
                let o = x - 32410; guard o < 256 else { return nil }
                if o >= 128 { return .order(to: c, what: (o >= 192 ? "HEARTBEAT SNR " : "SNR ") + number(o & 63)) }
                guard let w = commands[o] else { return nil }; return .order(to: c, what: w)
            }
            guard v(0, 3) == 1 else { return nil }
            return .identity(from: c, grid: grid(x))
        case 3:
            guard let f = call(v(3, 28), b[64] == 1), let t = call(v(31, 28), b[65] == 1), let w = commands[v(59, 5)] else { return nil }
            let n = v(66, 6)
            return .directed(from: f, to: t, what: n == 0 ? w : (w + " " + number(n)).trimmingCharacters(in: .whitespaces))
        case 4, 5: return text(b[2..<72]).map { .data($0) }
        default: return words(b[2..<72]).map { .data($0) }
        }
    }
    private static func number(_ n: Int) -> String { String(format: "%+03d", n - 31) }
    private static func grid(_ v: Int) -> String? {
        guard v < 32400 else { return nil }
        let lon = 179 - v / 180, lat = v % 180          // il campo cresce verso ovest
        return String([Character(UnicodeScalar(UInt8(65 + lon / 10))), Character(UnicodeScalar(UInt8(65 + lat / 10)))]) + "\(lon % 10)\(lat % 10)"
    }
    private static func call(_ v: Int, _ portable: Bool) -> String? {
        if v > base { return v - base - 1 < groups.count ? groups[v - base - 1] : nil }
        var n = v, c = [Character](repeating: " ", count: 6)
        for i in [5, 4, 3] { c[i] = n % 27 == 26 ? " " : an[n % 27 + 10]; n /= 27 }
        c[2] = an[n % 10]; n /= 10; c[1] = an[n % 36]; n /= 36
        guard n < 37 else { return nil }; c[0] = an[n]
        var s = String(c).trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("3D0") { s = "3DA0" + s.dropFirst(3) } else if s.first == "Q", s.dropFirst().first?.isLetter == true { s = "3X" + s.dropFirst() }
        guard s.count >= 3, !s.contains(" "), s.contains(where: \.isLetter) else { return nil }
        return portable ? s + "/P" : s
    }
    /// Nominativi composti: undici posti, due dei quali possono essere solo barre.
    private static func long(_ v: Int) -> String? {
        var n = v, c = [Character](repeating: " ", count: 11)
        for i in stride(from: 10, through: 0, by: -1) {
            let r = i == 0 ? 39 : i == 3 || i == 7 ? 2 : 38, d = n % r; n /= r
            c[i] = i == 3 || i == 7 ? (d == 1 ? "/" : " ") : an[d]
        }
        let s = String(c.filter { $0 != " " })
        guard n == 0, s.count >= 3, s.contains(where: \.isLetter), s.hasPrefix("@") || s.contains(where: \.isNumber) else { return nil }
        return s
    }
    /// Il riempimento è uno zero seguito da tutti uno.
    private static func trimmed(_ b: ArraySlice<UInt8>) -> [UInt8] { b.lastIndex(of: 0).map { Array(b[b.startIndex..<$0]) } ?? [] }
    private static func text(_ b: ArraySlice<UInt8>) -> String? {
        var s = "", k = ""
        for x in trimmed(b) { k += String(x); if let c = huff[k] { s.append(c); k = "" } else if k.count > 8 { return nil } }
        return s.isEmpty ? nil : s
    }
    private static func words(_ b: ArraySlice<UInt8>) -> String? {
        let b = trimmed(b); var s = "", i = 0
        while i + 4 <= b.count {
            var more = 0, k = 0, first = 0, span = 7
            while true {
                guard i + 4 <= b.count else { return nil }      // una trama vera finisce sempre a fine parola
                let g = b[i..<i + 4].reduce(0) { $0 << 1 | Int($1) }; i += 4
                if g < 7 { more = more * 7 + g; break }
                more = more * 9 + g - 7; first += span; span *= 9; k += 1
                if k > 5 { return nil }
            }
            guard let w = Js8Words.word(more + first) else { return nil }
            s += w
            if i < b.count { if b[i] == 1 { s += " " }; i += 1 }
        }
        return s.isEmpty ? nil : s
    }

    // MARK: messaggi

    private struct Talk { var r: Reading, last: Double, period: Double, step: Double, open: Bool }
    private var talks: [Talk] = [], nextID = 1

    func add(_ f: Js8Frame) -> Reading? {
        guard let p = Self.parse(f.bits) else { return nil }
        let first = f.bits[74] == 1, last = f.bits[73] == 1
        let m = SyncMode.all.first { $0.name == f.mode }!, period = f.mode == "JS8 normale" ? 15.0 : f.mode == "JS8 veloce" ? 10 : f.mode == "JS8 turbo" ? 6 : 30
        talks.removeAll { f.start - $0.last > 6 * $0.period }
        let i = talks.firstIndex { $0.r.mode == f.mode && $0.open && abs($0.r.freq - f.freq) < 1.2 * m.spacing && f.start - $0.last > 0.5 * period }
        // al limite della leggibilità il CRC corto non basta: serve un nominativo credibile o un messaggio già avviato lì
        if !f.sure {
            switch p {
            case .data: if i == nil { return nil }
            case .directed(let a, let b, _): guard Self.known(a), Self.known(b) else { return nil }
            case .beacon(let a, _, _), .identity(let a, _), .order(let a, _): guard Self.known(a) else { return nil }
            }
        }
        var t: Talk
        if !first, let i { t = talks.remove(at: i); if f.start - t.last > 1.5 * period { t.r.text += " … " } }
        else {
            t = Talk(r: Reading(id: nextID, mode: f.mode, start: f.start, freq: f.freq, snr: f.snr, text: first ? "" : "… "), last: f.start, period: period, step: m.spacing, open: true); nextID += 1
        }
        switch p {
        case .beacon(let a, let w, let g): t.r.from = a; t.r.grid = g; t.r.text += "\(a): \(w)" + (g.map { " " + $0 } ?? "")
        case .identity(let a, let g): t.r.from = a; t.r.grid = g ?? t.r.grid; t.r.text += "\(a): "
        case .order(let to, let w): t.r.to = to; t.r.text += to + " " + w + " "
        case .directed(let a, let to, let w):
            if a != Self.groups[0] { t.r.from = a }; if to != Self.groups[0] { t.r.to = to }
            t.r.text += "\(a): \(to) \(w) "
        case .data(let s): t.r.text += s
        }
        t.last = f.start; t.open = !last; t.r.done = last
        // chi si presenta per intero in testa al messaggio, oppure manda il suo locatore
        if t.r.from == nil, let h = t.r.text.range(of: #"^[A-Z0-9/]{3,11}(?=: )"#, options: .regularExpression), Self.known(String(t.r.text[h])) { t.r.from = String(t.r.text[h]) }
        if t.r.grid == nil, let h = t.r.text.range(of: #"(?<= GRID )[A-R]{2}[0-9]{2}([A-X]{2})?\b"#, options: .regularExpression) { t.r.grid = String(t.r.text[h]) }
        talks.append(t)
        var r = t.r; while r.text.hasSuffix(" ") { r.text.removeLast() }
        return r
    }
    private static func known(_ c: String) -> Bool { c.hasPrefix("@") || c.split(separator: "/").contains { SpokenCalls.valid(String($0)) } }

    // MARK: scrittura, per i segnali di prova

    /// Trame di un messaggio diretto seguito da testo libero.
    static func encode(from: String, to: String, command: Int, text: String) -> [[UInt8]] {
        func bits(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> (n - 1 - $0) & 1) } }
        func pack(_ s: String) -> Int {
            if let g = groups.firstIndex(of: s) { return base + 1 + g }
            var c = Array(s); if !c[2].isNumber { c.insert(" ", at: 0) }; while c.count < 6 { c.append(" ") }
            let x = c.map { an.firstIndex(of: $0)! }; return ((((x[0] * 36 + x[1]) * 10 + x[2]) * 27 + x[3] - 10) * 27 + x[4] - 10) * 27 + x[5] - 10
        }
        var out = [bits(3, 3) + bits(pack(from), 28) + bits(pack(to), 28) + bits(command, 5) + bits(0, 8)]
        let code = Dictionary(uniqueKeysWithValues: huff.map { ($0.value, $0.key) }); var cur: [UInt8] = [1, 0]
        func close() { cur.append(0); while cur.count < 72 { cur.append(1) }; out.append(cur); cur = [1, 0] }
        for c in text { let k = code[c]!.map { UInt8($0 == "1" ? 1 : 0) }; if cur.count + k.count >= 72 { close() }; cur += k }
        if cur.count > 2 { close() }
        return out.enumerated().map { $1 + [0, $0 == out.count - 1 ? 1 : 0, $0 == 0 ? 1 : 0] }
    }
}
