import Foundation

/// Maritime selective calling (ITU-R M.493): 100 baud, each character sent twice, 5 places apart.
/// Locks on to the phasing sequence, adds up the two copies and accepts only if the check character matches.
enum Dsc {
    struct Call: Equatable { var text: String, from: String?, to: String?, detail: String, start: Double, freq: Double }

    /// Ten bits of a value: seven of data, least significant first, and three that count the zeros.
    static let words: [[Float]] = (0..<128).map { v in
        let z = 7 - v.nonzeroBitCount
        return (0..<7).map { v >> $0 & 1 == 1 ? 1 : -1 } + [2, 1, 0].map { z >> $0 & 1 == 1 ? Float(1) : -1 }
    }
    private static let phasing: [Float] = {       // the first 16 words; -1 = the message already starts here
        let dx = [125, 125, 125, 125, 125, 125, -1, -1], rx = [111, 110, 109, 108, 107, 106, 105, 104]
        return zip(dx, rx).flatMap { a, b in (a < 0 ? [Float](repeating: 0, count: 10) : words[a]) + words[b] }
    }()

    static func read(_ x: [Float], near f0: Double) -> [Call] {
        var out: [Call] = []
        for df in [0.0, -12, 12, -25, 25] {
            for c in at(x, f0 + df) where !out.contains(where: { abs($0.start - c.start) < 1 }) { out.append(c) }
            if !out.isEmpty { break }
        }
        return out.sorted { $0.start < $1.start }
    }
    private static func at(_ x: [Float], _ f: Double) -> [Call] {
        let (d, dt) = Fsk.disc(x, f, 170, 100, os: 8)
        return scan(d, 8).map { var c = $0; c.start *= dt; c.freq = f; return c }
    }
    /// Calls in a waveform between −1 and 1, `os` samples per bit; `start` comes out in samples.
    static func scan(_ d: [Float], _ os: Int) -> [Call] {
        let n = d.count; guard n > 400 * os else { return [] }
        var tops: [(q: Float, at: Int)] = []
        for s in 0..<(n - 400 * os) {
            var a: Float = 0; for (i, p) in phasing.enumerated() where p != 0 { a += p * d[s + i * os] }
            let q = abs(a) / 140
            if q > 0.38 { tops.append((a / 140, s)) }
        }
        var used: [Int] = [], out: [Call] = []
        for t in tops.sorted(by: { abs($0.q) > abs($1.q) }) where used.count < 6 && !used.contains(where: { abs($0 - t.at) < 100 * os }) {
            used.append(t.at)
            if var c = message(d, t.at, os, t.q > 0 ? 1 : -1) { c.start = Double(t.at); out.append(c) }
        }
        return out
    }
    private static func message(_ d: [Float], _ s: Int, _ os: Int, _ pol: Float) -> Call? {
        func soft(_ word: Int) -> [Float]? {
            let a = s + word * 10 * os; guard a + 9 * os < d.count else { return nil }
            return (0..<10).map { pol * d[a + $0 * os] }
        }
        var msg: [Int] = [], weak = 0
        for i in 0..<48 {
            // the second copy of the last character may be missing
            guard let a = soft(12 + 2 * i) else { break }
            let b = soft(17 + 2 * i) ?? [Float](repeating: 0, count: 10), v = zip(a, b).map { $0 + $1 }
            var best = (Float(-99), 0), second: Float = -99
            for w in 0..<128 { var q: Float = 0; for j in 0..<10 { q += v[j] * words[w][j] }; if q > best.0 { second = best.0; best = (q, w) } else if q > second { second = q } }
            if best.0 - second < 0.8 { weak += 1 }
            msg.append(best.1)
            // end: the closing character, then the check, which is the sum of everything from the first specifier to the closing
            if i >= 9, msg[i - 1] == 117 || msg[i - 1] == 122 || msg[i - 1] == 127, msg[0] == msg[1] {
                let sum = msg[1..<i].reduce(0, ^)
                if Tune.on { Tune.note("dsc \(msg) controllo \(sum) deboli \(weak)") }
                // the check is worth only seven bits: almost everything else must also be clear and the structure sensible
                if sum == msg[i], weak * 5 <= i { return parse(Array(msg[1..<i])) }
            }
        }
        if Tune.on, msg.count > 10 { Tune.note("dsc non torna \(msg)") }
        return nil
    }

    // MARK: meaning

    private static let categories = [100: "routine", 106: "servizio", 108: "sicurezza", 110: "urgenza", 112: "soccorso"]
    private static let natures = [100: "incendio o esplosione", 101: "falla", 102: "collisione", 103: "incaglio", 104: "sbandamento, pericolo di rovesciarsi", 105: "affondamento", 106: "nave alla deriva", 107: "pericolo non specificato", 108: "abbandono nave", 109: "pirateria", 110: "uomo in mare", 112: "radioboa EPIRB"]
    private static let commands = [100: "fonia FM", 101: "fonia FM duplex", 103: "interrogazione", 104: "impossibile eseguire", 105: "fine chiamata", 106: "dati", 109: "fonia SSB", 110: "conferma di soccorso", 112: "inoltro di soccorso", 113: "telex FEC", 115: "telex ARQ", 118: "prova", 121: "posizione nave"]

    /// Five two-digit characters: nine MMSI digits and a zero.
    private static func mmsi(_ a: ArraySlice<Int>) -> String? {
        guard a.count == 5, a.allSatisfy({ $0 < 100 }) else { return nil }
        let s = a.map { String(format: "%02d", $0) }.joined()
        return s.hasSuffix("0") ? String(s.dropLast()) : nil
    }
    private static func position(_ a: ArraySlice<Int>) -> String? {
        guard a.count == 5, a.allSatisfy({ $0 < 100 }) else { return nil }
        let s = Array(a.map { String(format: "%02d", $0) }.joined()); if s.allSatisfy({ $0 == "9" }) { return "posizione ignota" }
        guard let q = s[0].wholeNumberValue, q < 4, Int(String(s[1...2]))! <= 90, Int(String(s[5...7]))! <= 180, Int(String(s[3...4]))! < 60, Int(String(s[8...9]))! < 60 else { return nil }
        return "\(String(s[1...2]))°\(String(s[3...4]))′\(q < 2 ? "N" : "S") \(String(s[5...7]))°\(String(s[8...9]))′\(q % 2 == 0 ? "E" : "W")"
    }
    private static func time(_ a: ArraySlice<Int>) -> String? {
        guard a.count == 2, let h = a.first, let m = a.last else { return nil }
        if h == 88, m == 88 { return "ora ignota" }
        return h < 24 && m < 60 ? String(format: "%02d:%02d UTC", h, m) : nil
    }
    /// Frequencies or channels: three characters each, four if the first digit is 4 (10 Hz steps).
    private static func channels(_ a: [Int]) -> String? {
        if a.allSatisfy({ $0 == 126 }) { return "" }
        if let p = a.first, p == 55, a.count >= 6 { return position(a[1...5]).map { $0 + (a.count >= 8 ? time(a[6...7]).map { " " + $0 } ?? "" : "") } }
        var i = 0, o: [String] = []
        while i < a.count {
            if a[i] == 126 { i += 1; continue }
            let n = a[i] / 10 == 4 ? 4 : 3; guard i + n <= a.count, a[i..<i + n].allSatisfy({ $0 < 100 }) else { return nil }
            let s = a[i..<i + n].map { String(format: "%02d", $0) }.joined(), v = Int(s)!
            switch s.first! {
            case "0", "1", "2": o.append(String(format: "%.1f kHz", Double(v) / 10))
            case "3": o.append("canale HF \(v % 100000)")
            case "4": o.append(String(format: "%.2f kHz", Double(v % 10_000_000) / 100))
            case "9": o.append("canale VHF \(v % 1000)")
            default: return nil
            }
            i += n
        }
        return o.isEmpty ? "" : "su " + (o.count == 1 || o[0] == o[1] ? o[0] : o[0] + " e " + o[1])
    }
    /// Structure: a specifier, the fields that belong to it, the closing.
    static func parse(_ m: [Int]) -> Call? {
        guard m.count >= 9, let end = m.last else { return nil }
        let b = Array(m.dropFirst().dropLast())
        func who(_ s: String) -> String { s + (country(s).map { " (\($0))" } ?? "") }
        var c = Call(text: "", from: nil, to: nil, detail: "", start: 0, freq: 0), p: [String] = []
        if m[0] == 112 {
            guard b.count == 14, let f = mmsi(b[0..<5]), let n = natures[b[5]], let pos = position(b[6..<11]), let t = time(b[11..<13]) else { return nil }
            c.from = f; c.detail = "soccorso"; p = ["SOCCORSO da \(who(f)): \(n)", pos, t]; if let k = commands[b[13]] { p.append("risposta in " + k) }
            c.text = p.joined(separator: ", "); return c
        }
        var i = 0, head: String
        switch m[0] {
        case 116: head = "A tutte le navi"
        case 114, 120, 123:
            guard b.count > 10, let t = mmsi(b[0..<5]) else { return nil }
            c.to = t; i = 5; head = m[0] == 114 ? "Al gruppo \(t)" : "A \(who(t))"
        case 102: guard b.count > 10, b[0..<5].allSatisfy({ $0 < 100 }) else { return nil }; i = 5; head = "Alle navi in zona"
        default: return nil
        }
        guard b.count >= i + 6, let k = categories[b[i]], let f = mmsi(b[(i + 1)..<(i + 6)]) else { return nil }
        i += 6; c.from = f; c.detail = k; p = ["\(head) da \(who(f))", k]
        if i < b.count {
            let a = b[i]; guard let w = commands[a] ?? (a == 126 ? "" : nil) else { return nil }
            if !w.isEmpty { p.append(w) }
            // distress relays and acknowledgements carry the data of the ship in distress
            if a == 110 || a == 112, b.count >= i + 14, let s = mmsi(b[(i + 1)..<(i + 6)]), let n = natures[b[i + 6]], let pos = position(b[(i + 7)..<(i + 12)]) {
                p += ["nave in pericolo \(who(s))", n, pos]; if let t = time(b[(i + 12)..<(i + 14)]) { p.append(t) }
            } else if b.count > i + 2 {
                guard let s = channels(Array(b[(i + 2)...])) else { return nil }
                if !s.isEmpty { p.append(s) }
            }
        }
        if end == 117 { p.append("chiede conferma") } else if end == 122 { p.append("conferma") }
        c.text = p.joined(separator: ", "); return c
    }

    /// Country from the three MMSI digits; coast stations start with 00, groups with 0.
    static func country(_ s: String) -> String? {
        let coast = s.hasPrefix("00"), d = Int(String((coast ? String(s.dropFirst(2)) : s.hasPrefix("0") ? String(s.dropFirst()) : s).prefix(3))) ?? 0
        guard let n = lands[d] else { return coast ? "costiera" : nil }
        return coast ? "costiera, " + n : n
    }
    private static let lands: [Int: String] = {
        var t: [Int: String] = [:]
        for l in "Albania 201;Austria 203;Azzorre 204;Belgio 205;Bulgaria 207;Cipro 209 210 212;Germania 211 218;Georgia 213;Malta 215 229 248 249 256;Danimarca 219 220;Spagna 224 225;Francia 226 227 228;Finlandia 230;Fær Øer 231;Regno Unito 232 233 234 235;Gibilterra 236;Grecia 237 239 240 241;Croazia 238;Marocco 242;Paesi Bassi 244 245 246;Italia 247;Irlanda 250;Islanda 251;Lussemburgo 253;Monaco 254;Madera 255;Norvegia 257 258 259;Polonia 261;Montenegro 262;Portogallo 263;Romania 264;Svezia 265 266;Svizzera 269;Turchia 271;Ucraina 272;Russia 273;Lettonia 275;Estonia 276;Lituania 277;Slovenia 278;Alaska 303;Antigua 304 305;Bahamas 308 309 311;Bermuda 310;Belize 312;Barbados 314;Canada 316;Cayman 319;Stati Uniti 338 366 367 368 369;Panama 351 352 353 354 355 356 357 370 371 372 373 374;St. Vincent 375 376 377;Arabia Saudita 403;Cina 412 413 414;Taiwan 416;India 419;Iran 422;Israele 428;Giappone 431 432;Corea del Sud 440 441;Kuwait 447;Libano 450;Oman 461;Pakistan 463;Qatar 466;Siria 468;Emirati Arabi 470 471;Hong Kong 477;Australia 503;Nuova Zelanda 512;Indonesia 525;Malaysia 533;Isole Marshall 538;Filippine 548;Singapore 563 564 565 566;Thailandia 567;Vietnam 574;Sudafrica 601;Algeria 605;Egitto 622;Liberia 636 637;Libia 642;Tunisia 672;Argentina 701;Brasile 710;Cile 725;Perù 760;Uruguay 770;Venezuela 775".split(separator: ";") {
            let w = l.split(separator: " "), k = w.compactMap { Int($0) }, n = w.filter { Int($0) == nil }.joined(separator: " "); for x in k { t[x] = n }
        }
        return t
    }()

    // MARK: writing, for the test signals
    static func encode(_ m: [Int]) -> [Bool] {          // m: from the specifier to the closing included
        let msg = [m[0]] + m + [m.reduce(0, ^), m.last!, m.last!]
        let dx = [Int](repeating: 125, count: 6) + msg, rx = [111, 110, 109, 108, 107, 106, 105, 104] + msg
        var b: [Bool] = (0..<200).map { $0 % 2 == 0 }
        for k in 0..<dx.count { for w in [dx[k], rx[k]] { b += words[w].map { $0 > 0 } } }
        return b
    }
}
