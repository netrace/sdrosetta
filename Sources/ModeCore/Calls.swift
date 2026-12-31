import Foundation

/// Amateur callsigns spoken by voice: letters in the phonetic alphabet (international and Italian) and digits as words.
public enum SpokenCalls {
    private static let phonetic: [String: Character] = {
        var d: [String: Character] = [:]
        for w in """
            alfa alpha bravo charlie delta echo foxtrot golf hotel india juliett juliet kilo lima mike november oscar papa quebec romeo sierra tango uniform victor whiskey whisky xray yankee zulu \
            america ancona amsterdam bologna bari boston baltimora como charly canada domodossola denmark empoli edison england firenze florida france genova germany george guatemala henry honolulu imola italia italy \
            japan jersey kappa kilowatt king livorno london milano mexico mary mario napoli norway nancy otranto ontario ocean oslo palermo padova portugal pacific quarto queen queens roma radio \
            savona santiago sugar spain torino tokyo udine united uruguay venezia victoria washington xilofono yokohama york zara zanzibar zebra zurigo
            """.split(whereSeparator: \.isWhitespace) { d[String(w)] = w.first!.uppercased().first! }
        d["hawaii"] = "H"; d["xilofono"] = "X"; return d
    }()
    private static let digits: [String: Character] = ["zero": "0", "one": "1", "uno": "1", "two": "2", "due": "2", "three": "3", "tre": "3", "tree": "3", "four": "4", "quattro": "4", "five": "5", "fife": "5", "cinque": "5",
        "six": "6", "sei": "6", "seven": "7", "sette": "7", "eight": "8", "otto": "8", "nine": "9", "niner": "9", "nove": "9"]
    /// Typical mix-ups of the transcriber: they count only among phonetic words.
    private static let sounds: [String: Character] = ["for": "4", "to": "2", "too": "2", "free": "3", "won": "1", "ate": "8", "go": "G", "goal": "G", "gulf": "G", "ghost": "G", "those": "G", "ca": "K", "cappa": "K", "golfo": "G", "zer": "Z", "zero": "0", "exray": "X", "ray": "X", "cassa": "K", "chilo": "K", "keto": "K", "pilo": "K",
        "eco": "E", "ecco": "E", "zurich": "Z", "charles": "C", "julia": "J", "maic": "M", "vittoria": "V", "vittorio": "V", "whisy": "W"]
    private static let single: Set<Character> = ["B", "F", "G", "I", "K", "M", "N", "R", "W"]      // single-letter prefixes
    private static let whole = try! NSRegularExpression(pattern: "^([BFGIKMNRW]|[A-PR-Z][A-Z]|[2-9][A-Z]|[A-Z][2-9])[0-9][A-Z]{1,3}$")
    /// The callsign if it is an amateur one, even with suffixes such as /P or -9; otherwise nothing.
    public static func amateur(_ s: String) -> String? {
        let t = s.uppercased(), p = t.split(whereSeparator: { $0 == "/" || $0 == "-" }).map(String.init)
        return p.contains(where: valid) ? t : nil
    }
    /// A plain callsign, or one as sent away from home: the prefix of another country before it, a suffix after it, or both. Not two callsigns, nor a report, nor a "/" with nothing beside it.
    static func sent(_ s: String) -> Bool {
        let p = s.split(separator: "/", omittingEmptySubsequences: false).map(String.init); guard p.count > 1 else { return valid(s) }
        func own(_ s: String) -> Bool { valid(s) && !fits(s, islands) }
        guard p.count < 4, p.filter(own).count == 1, let i = p.firstIndex(where: own), i < 2, p.count - i < 3 else { return false }
        return (i == 0 || fits(p[0], abroad)) && (i == p.count - 1 || fits(p[i + 1], suffix) || fits(p[i + 1], abroad))
    }
    private static func fits(_ s: String, _ r: NSRegularExpression) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static let suffix = try! NSRegularExpression(pattern: "^([0-9]|[A-Z]|MM|AM|PM|LH|LGT|QRPP?)$")
    /// Prefixes of islands that end with a letter, and so look like a short callsign.
    private static let islands = try! NSRegularExpression(pattern: "^(VP2[EMV]|VP6D|VK9[CLMNWX]|CE0[XYZ]|PY0[FST]|HK0[AM]|KH[57]K)$")
    /// F, EA, EA8, 9A, 3B8, and the islands.
    private static let abroad = try! NSRegularExpression(pattern: "^([BFGIKMNRW]|[A-PR-Z][A-Z]|[2-9][A-Z]|[A-Z][2-9])[0-9]?$|^(VP2[EMV]|VP6D|VK9[CLMNWX]|CE0[XYZ]|PY0[FST]|HK0[AM]|KH[57]K)$")
    static func valid(_ s: String) -> Bool { whole.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }

    /// Callsigns in the order they are spoken, repetitions included.
    public static func find(_ text: String) -> [String] {
        // one cell per word: character and whether it is certain; nil interrupts
        enum Item { case sign(Character, Bool), call(String), portable(String), stop }
        var items: [Item] = []
        let plain = text.folding(options: .diacriticInsensitive, locale: nil).replacingOccurrences(of: "x-ray", with: "xray", options: .caseInsensitive).replacingOccurrences(of: "x ray", with: "xray", options: .caseInsensitive)
        for raw in plain.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            let up = raw.uppercased()
            if valid(up) { items.append(.call(up)); continue }
            // "Italia4" → "Italia", "4"
            var parts: [String] = [], cur = ""
            for c in raw { if let l = cur.last, l.isNumber != c.isNumber { parts.append(cur); cur = "" }; cur.append(c) }; parts.append(cur)
            for p in parts {
                let w = p.lowercased()
                if let c = phonetic[w] ?? digits[w] { items.append(.sign(c, true)) }
                else if w.count == 1, let c = p.first { items.append(c.isNumber ? .sign(c, true) : c.isUppercase ? .sign(c, false) : .stop) }
                else if let c = sounds[w] { items.append(.sign(c, false)) }
                else if ["portable", "portatile"].contains(w) { items.append(.portable("/P")) }
                else if ["mobile"].contains(w) { items.append(.portable("/M")) }
                else if w == "barrato" || w == "stroke" || w == "slash" { continue }
                else if w.count >= 4, p.allSatisfy(\.isLetter), let k = phonetic.keys.sorted().first(where: { $0.count >= 4 && abs($0.count - w.count) <= 1 && Qso.distance($0, w) == 1 }) { items.append(.sign(phonetic[k]!, false)) }
                else { items.append(.stop) }
            }
        }
        var out: [String] = [], run: [(Character, Bool)] = []
        func flush() {
            defer { run = [] }
            // uncertain first and last words are usually ordinary words nearby
            guard run.count >= 4 else { return }
            var i = 0
            while i < run.count {
                var best: (len: Int, score: Double)?
                for n in 4...7 where i + n <= run.count {
                    let r = run[i..<i + n], s = String(r.map(\.0)), sure = r.filter(\.1).count
                    guard valid(s), sure * 2 >= n, r.filter({ $0.1 && $0.0.isLetter }).count >= 2 else { continue }
                    let tail = String(s.drop { !$0.isNumber }.drop { $0.isNumber })
                    // it ends well if nothing follows or the same callsign starts again
                    let next = String(run[(i + n)...].prefix(3).map(\.0)), again = i + n == run.count ? 2.0 : next.count == 3 && s.hasPrefix(next) ? 2.5 : 0
                    let v = again + Double(sure) / Double(n) + (tail.count >= 2 ? 0.5 : 0) + 0.05 * Double(n)
                    if best == nil || v > best!.score { best = (n, v) }
                }
                if let b = best { out.append(String(run[i..<i + b.len].map(\.0))); i += b.len } else { i += 1 }
            }
        }
        for x in items {
            switch x {
            case .sign(let c, let s): run.append((c, s))
            case .call(let c): flush(); out.append(c)
            case .portable(let p): let n = out.count; flush(); if out.count > n { out[out.count - 1] += p }
            case .stop: flush()
            }
        }
        flush()
        // "DL1H" next to "DL1HBC" is the same callsign cut short
        return out.filter { c in !out.contains { $0 != c && $0.hasPrefix(c) } }
    }

    /// Country from the prefix, for the most common ones on HF.
    public static func country(_ call: String) -> String? {
        // the prefix is what comes before the zone digit
        let c = Array(call.split(separator: "/").first(where: { $0.count > 3 }) ?? ""); guard let k = c.indices.last(where: { c[$0].isNumber }), k > 0 else { return nil }
        return lands[String(c[..<k])]
    }
    private static let lands: [String: String] = {
        var d: [String: String] = [:]
        for (p, c) in [("I IK IZ IW IU IN IS IT IQ IR", "Italia"), ("F TM", "Francia"), ("G M 2E 2M 2W GM GW GI GD GJ GU MM MW MI", "Regno Unito"), ("DL DA DB DC DD DF DG DH DJ DK DM DO DP DQ DR", "Germania"), ("EA EB EC ED EE EF EG EH", "Spagna"),
            ("K W N AA AB AC AD AE AF AG AI AJ AK KA KB KC KD KE KF KG KI KJ KK KM KN KO WA WB WC WD NA NB NC", "Stati Uniti"), ("VE VA VO VY", "Canada"), ("PY PP PT PU", "Brasile"), ("LU", "Argentina"), ("CT", "Portogallo"), ("HB", "Svizzera"), ("OE", "Austria"),
            ("ON OO OP OQ OR OS OT", "Belgio"), ("PA PB PC PD PE PF PG PH PI", "Paesi Bassi"), ("LX", "Lussemburgo"), ("OK OL", "Cechia"), ("OM", "Slovacchia"), ("SP SQ SN SO 3Z HF", "Polonia"), ("HA HG", "Ungheria"), ("S5", "Slovenia"), ("9A", "Croazia"), ("E7", "Bosnia"),
            ("YU YT", "Serbia"), ("Z3", "Macedonia del Nord"), ("4O", "Montenegro"), ("ZA", "Albania"), ("SV SW SX SY", "Grecia"), ("LZ", "Bulgaria"), ("YO YP YR", "Romania"), ("TA TC", "Turchia"), ("UR US UT UX UY UZ EM", "Ucraina"), ("R UA RA RK RN RU RV RW RX RZ", "Russia"),
            ("EU EV EW", "Bielorussia"), ("LY", "Lituania"), ("YL", "Lettonia"), ("ES", "Estonia"), ("OH", "Finlandia"), ("SM SA SK SE", "Svezia"), ("LA LB", "Norvegia"), ("OZ OU", "Danimarca"), ("EI EJ", "Irlanda"), ("TF", "Islanda"), ("9H", "Malta"), ("T7", "San Marino"), ("HV", "Vaticano"),
            ("3A", "Monaco"), ("C3", "Andorra"), ("5B", "Cipro"), ("4X 4Z", "Israele"), ("JA JE JF JG JH JI JK JL JM JN JR", "Giappone"), ("VK", "Australia"), ("ZL", "Nuova Zelanda"), ("ZS", "Sudafrica"), ("CN", "Marocco"), ("7X", "Algeria"), ("3V", "Tunisia"), ("SU", "Egitto")] {
            for k in p.split(separator: " ") { d[String(k)] = c }
        }
        return d
    }()
}
