import Foundation

/// A decoded HFDL transmission, ready to print: header and lines, in aviation English like cockpit printouts.
public struct HfdlMessage: Sendable, Equatable {
    public enum Way: Sendable { case down, up, squitter }
    public let start: Double, rate: Int, way: Way        // seconds from the start of listening
    public let head: String, body: [String]
    public var text: String { ([head] + body.map { "  " + $0 }).joined(separator: "\n") }
}
/// An aircraft heard, with what has been learned about it from the various messages.
public struct HfdlFlight: Sendable, Equatable, Identifiable {
    public let id: Int
    public var icao: String?, reg: String?, flight: String?, code: String?      // `code` = flight as ACARS writes it
    public var lat: Double?, lon: Double?, fix: Int?                             // UTC time of the position, in seconds
    public var last = 0.0, count = 0
    public var name: String { flight ?? code ?? reg ?? icao.map { "ICAO " + $0 } ?? "UNKNOWN" }
    public var company: String? { HfdlLog.company(flight) ?? HfdlLog.company(code) }
    public var country: String? { HfdlLog.state(icao) }
    public var position: String? { lat.flatMap { a in lon.map { HfdlLog.point(a, $0) } } }
}

/// A ground station: channels announced and channels the aircraft say they hear.
public struct HfdlStation: Sendable, Equatable, Identifiable {
    public let id: Int, name: String
    public var active: [Int] = [], received: [Int: Int] = [:], last = 0.0
    public var all: [Int] { HfdlLog.ground[id]?.kHz ?? [] }
    /// The whole network, including stations never heard (`last` = 0).
    public static let network = HfdlLog.ground.keys.sorted().map { HfdlStation(id: $0, name: HfdlLog.gs($0)) }
    public static func clock(_ t: Int) -> String { HfdlLog.clock(t) }
}

/// Interprets the frames and remembers who is who: the network calls aircraft by a number, assigned at log-on.
public final class HfdlLog {
    public init() {}
    public var base = 0.0            // absolute time of the start of listening, added to the times of aircraft and stations
    struct Ground { let name: String, lat: Double, lon: Double, kHz: [Int] }
    static let ground: [Int: Ground] = [
        1: .init(name: "SAN FRANCISCO", lat: 38.385, lon: -121.760, kHz: [21934, 17919, 13276, 11327, 10081, 8927, 6559, 5508]),
        2: .init(name: "MOLOKAI", lat: 21.184, lon: -157.187, kHz: [21937, 17919, 13324, 13312, 13276, 11348, 11312, 10027, 8936, 8912, 6565, 5514]),
        3: .init(name: "REYKJAVIK", lat: 63.847, lon: -22.456, kHz: [17985, 15025, 11184, 8977, 6712, 5720, 3900]),
        4: .init(name: "RIVERHEAD", lat: 40.882, lon: -72.638, kHz: [21931, 17919, 13276, 11387, 8912, 6661, 5652]),
        5: .init(name: "AUCKLAND", lat: -37.016, lon: 174.810, kHz: [17916, 13351, 10084, 8921, 6535, 5583]),
        6: .init(name: "HAT YAI", lat: 6.938, lon: 100.388, kHz: [21949, 17928, 13270, 10066, 8825, 6535, 5655]),
        7: .init(name: "SHANNON", lat: 52.744, lon: -8.927, kHz: [11384, 10081, 8942, 8843, 6532, 5547, 3455, 2998]),
        8: .init(name: "JOHANNESBURG", lat: -26.130, lon: 28.206, kHz: [21949, 17922, 13321, 11321, 8834, 5529, 4681, 3016]),
        9: .init(name: "BARROW", lat: 71.258, lon: -156.577, kHz: [21937, 21928, 17934, 17919, 11354, 10093, 10027, 8936, 8927, 6646, 5544, 5538, 5529, 4687, 4654, 3497, 3007, 2992, 2944]),
        10: .init(name: "MUAN", lat: 35.032, lon: 126.239, kHz: [21931, 17958, 13342, 10060, 8939, 6619, 5502, 2941]),
        11: .init(name: "ALBROOK", lat: 9.085, lon: -79.374, kHz: [17901, 13264, 10063, 8894, 6589, 5589]),
        13: .init(name: "SANTA CRUZ", lat: -17.671, lon: -63.157, kHz: [21997, 17916, 13315, 11318, 8957, 6628, 4660]),
        14: .init(name: "KRASNOYARSK", lat: 56.153, lon: 92.583, kHz: [21990, 17912, 13321, 10087, 8886, 6596, 5622]),
        15: .init(name: "BAHRAIN", lat: 26.309, lon: 50.472, kHz: [21982, 17967, 13312, 10030, 8885, 6646, 5544, 2986]),
        16: .init(name: "GUAM", lat: 13.489, lon: 144.828, kHz: [21928, 17919, 13312, 11306, 8927, 6652, 5451]),
        17: .init(name: "CANARIAS", lat: 27.961, lon: -15.406, kHz: [21955, 17928, 13303, 11348, 8948, 6529])]
    static func gs(_ i: Int) -> String { ground[i]?.name ?? "GS \(i)" }
    /// Frequencies are transmitted as positions in the station's table.
    static func freqs(_ g: Int, _ mask: Int) -> String {
        guard mask != 0 else { return "NIL" }
        let t = ground[g]?.kHz ?? []
        return (0..<20).filter { mask >> $0 & 1 == 1 }.map { $0 < t.count ? String(t[$0]) : "CH\($0)" }.joined(separator: " ")
    }

    public private(set) var fleet: [HfdlFlight] = []
    public var ground: [HfdlStation] { Array(seen.values) }
    private var seen: [Int: HfdlStation] = [:]
    private func station(_ g: Int, _ f: (inout HfdlStation) -> Void) { var s = seen[g] ?? HfdlStation(id: g, name: Self.gs(g)); s.last = now; f(&s); seen[g] = s }
    private static func list(_ g: Int, _ mask: Int) -> [Int] { let t = ground[g]?.kHz ?? []; return (0..<t.count).filter { mask >> $0 & 1 == 1 }.map { t[$0] } }
    private var numbers: [Int: Int] = [:], nextID = 1        // station << 8 | number → aircraft
    private var now = 0.0

    // MARK: checks

    static func crc(_ b: ArraySlice<UInt8>, _ n: Int) -> Bool {
        let s = b.startIndex; guard n >= 1, b.count >= n + 2 else { return false }
        return Fsk.crc(b[s..<s + n]) == UInt16(b[s + n]) | UInt16(b[s + n + 1]) << 8
    }
    private static func split(_ b: [UInt8]) -> (len: Int, parts: [(aircraft: Int, sizes: [Int])], up: Bool)? {
        guard b.count > 8 else { return nil }
        if b[0] & 2 != 0 { let n = Int(b[0] >> 2 & 15); guard b.count > 6 + n else { return nil }; return (6 + n, [(Int(b[2]), b[6..<6 + n].map { Int($0) + 1 })], false) }
        var h = 2, p: [(Int, [Int])] = []
        for _ in 0...Int(b[0] >> 4 & 7) { guard b.count > h + 20 else { return nil }; let n = Int(b[h + 1] >> 4); p.append((Int(b[h]), b[h + 2..<h + 2 + n].map { Int($0) + 1 })); h += 2 + n }
        return (h, p, true)
    }
    static func valid(_ b: [UInt8]) -> Bool {
        guard b.count >= 66 else { return false }
        if b[0] & 1 == 0 { return crc(b[...], 64) }
        guard let h = split(b) else { return false }
        return crc(b[...], h.len)
    }

    // MARK: reading

    func read(_ b: [UInt8], start: Double, rate: Int) -> HfdlMessage? {
        guard Self.valid(b) else { return nil }
        now = base + start
        let g = Int(b[1] & 0x7f), station = Self.gs(g)
        self.station(g) { _ in }
        if b[0] & 1 == 0 { return HfdlMessage(start: start, rate: rate, way: .squitter, head: "SQUITTER  \(station)", body: squitter(b, g)) }
        let h = Self.split(b)!; var at = h.len + 2, lines: [String] = [], who = ""
        for p in h.parts {
            if p.sizes.isEmpty { lines.append(h.up ? "\(label(g, p.aircraft))  ACK" : "ACK") }
            for n in p.sizes {
                guard at + n <= b.count else { break }
                let l = b[at..<at + n]; at += n
                let ok = n > 2 && Self.crc(l, n - 2)
                let r = ok ? link(Array(l.dropLast(2)), g, p.aircraft, h.up) : ["MSG GARBLED"]
                // on the uplink each line says who it is addressed to; on the downlink only one speaks
                if h.up { let w = p.aircraft == 255 ? "" : label(g, p.aircraft) + "  "; lines.append(w + r[0]); lines += r.dropFirst().map { "  " + $0 } } else { lines += r }
            }
        }
        who = h.up ? "\(station) > \(h.parts.count == 1 && h.parts[0].aircraft != 255 ? label(g, h.parts[0].aircraft) : "ALL ACFT")" : "\(speaker(g, h.parts[0].aircraft)) > \(station)"
        lastLogon = nil
        return HfdlMessage(start: start, rate: rate, way: h.up ? .up : .down, head: (h.up ? "UPLINK    " : "DOWNLINK  ") + who, body: lines)
    }

    private var lastLogon: Int?                 // whoever is logging on does not have a number yet
    private func key(_ g: Int, _ n: Int) -> Int { g << 8 | n }
    private func index(_ id: Int?) -> Int? { id.flatMap { i in fleet.firstIndex { $0.id == i } } }
    /// A number can pass to another aircraft: after an hour of silence it is no longer valid.
    private func who(_ g: Int, _ n: Int) -> Int? { index(numbers[key(g, n)]).flatMap { now - fleet[$0].last < 3600 ? $0 : nil } }
    private func label(_ g: Int, _ n: Int) -> String { who(g, n).map { "\(fleet[$0].name) (AC\(n))" } ?? "AC\(n)" }
    private func speaker(_ g: Int, _ n: Int) -> String { if n == 255 { return index(lastLogon).map { fleet[$0].name } ?? "NEW ACFT" }; return label(g, n) }

    /// Finds or creates the aircraft; ICAO address and registration are certain, the number can be reassigned.
    private func note(_ g: Int, _ n: Int, icao: String? = nil, reg: String? = nil) -> Int {
        var i = icao.flatMap { a in fleet.firstIndex { $0.icao == a } } ?? reg.flatMap { r in fleet.firstIndex { $0.reg == r } }
        if n != 255, let j = who(g, n) {
            let same = (reg == nil || fleet[j].reg == nil || fleet[j].reg == reg) && (icao == nil || fleet[j].icao == nil || fleet[j].icao == icao)
            if let k = i, k != j, same {       // two half records of the same aircraft
                let o = fleet[j], id = fleet[k].id
                fleet[k].icao = fleet[k].icao ?? o.icao; fleet[k].reg = fleet[k].reg ?? o.reg; fleet[k].flight = fleet[k].flight ?? o.flight; fleet[k].code = fleet[k].code ?? o.code
                if fleet[k].lat == nil { fleet[k].lat = o.lat; fleet[k].lon = o.lon; fleet[k].fix = o.fix }
                fleet[k].count += o.count; for (a, b) in numbers where b == o.id { numbers[a] = id }
                fleet.remove(at: j); i = index(id)
            } else if i == nil, same { i = j }
        }
        if i == nil { fleet.append(HfdlFlight(id: nextID)); nextID += 1; i = fleet.count - 1; if fleet.count > 300 { fleet.removeFirst(); i = fleet.count - 1 } }
        if let icao { fleet[i!].icao = icao }; if let reg { fleet[i!].reg = reg }
        fleet[i!].last = now; if n != 255 { numbers[key(g, n)] = fleet[i!].id }
        return i!
    }

    /// Same flight written the same way, with no conflicting data: it is the same aircraft heard at two moments.
    private func unify(_ i: Int) -> Int {
        let a = fleet[i]
        func clash(_ x: String?, _ y: String?) -> Bool { x != nil && y != nil && x != y }
        guard let j = fleet.firstIndex(where: { b in b.id != a.id && a.last - b.last < 3600 && [a.flight, a.code].contains { $0 != nil && ($0 == b.flight || $0 == b.code) } && !clash(a.icao, b.icao) && !clash(a.reg, b.reg) }) else { return i }
        let b = fleet[j]
        fleet[i].icao = a.icao ?? b.icao; fleet[i].reg = a.reg ?? b.reg; fleet[i].flight = a.flight ?? b.flight; fleet[i].code = a.code ?? b.code; fleet[i].count += b.count
        if a.lat == nil { fleet[i].lat = b.lat; fleet[i].lon = b.lon; fleet[i].fix = b.fix }
        for (k, v) in numbers where v == b.id { numbers[k] = a.id }
        if lastLogon == b.id { lastLogon = a.id }
        fleet.remove(at: j); return index(a.id)!
    }

    private func squitter(_ b: [UInt8], _ g: Int) -> [String] {
        func m(_ v: Int...) -> Int { v.reduce(0, |) }
        let v = b.map(Int.init)
        let own = m(v[54] >> 4, v[55] << 4, v[56] << 12), two = v[57] & 0x7f, twoF = m(v[58], v[59] << 8, (v[60] & 15) << 16), three = m(v[60] >> 4, (v[61] & 7) << 4), threeF = m(v[61] >> 4, v[62] << 4, v[63] << 12)
        var out: [String] = []
        let w = [g, two, three].map { Self.gs($0).count }.max()!
        for (i, f, s) in [(g, own, v[1] & 0x80 != 0), (two, twoF, v[57] & 0x80 != 0), (three, threeF, v[61] & 8 != 0)] where i != 0 {
            station(i) { $0.active = Self.list(i, f) }
            out.append("ACTIVE FREQ  \(Self.gs(i).padding(toLength: w, withPad: " ", startingAt: 0))  \(Self.freqs(i, f))\(s ? "" : "  NO UTC SYNC")")
        }
        out.append("FRAME \(v[2] | (v[3] & 15) << 8)  SYSTEM TABLE V\(v[53] | (v[54] & 15) << 8)")
        let c = ["", "NOTICE  CHANNEL GOING DOWN", "NOTICE  FREQUENCY CHANGE UPCOMING", "NOTICE  GROUND STATION GOING DOWN"][v[0] >> 6]
        return c.isEmpty ? out : [c] + out
    }

    static func icao(_ b: ArraySlice<UInt8>) -> String { b.map { v in String(format: "%02X", (0..<8).reduce(0) { $0 | (Int(v) >> $1 & 1) << (7 - $1) }) }.joined() }
    private func link(_ b: [UInt8], _ g: Int, _ n: Int, _ up: Bool) -> [String] {
        func ident() -> (String, Int)? {
            guard b.count >= 4 else { return nil }
            let a = Self.icao(b[1..<4]), i = note(g, 255, icao: a); fleet[i].count += up ? 0 : 1
            let f = fleet[i], more = [f.flight ?? f.code ?? f.reg, f.country].compactMap { $0 }.joined(separator: "  ")
            return ("ICAO \(a)" + (more.isEmpty ? "" : "  " + more), i)
        }
        var out: [String] = [], rest = 1
        switch b[0] {
        case 0x0D, 0x1D: if n != 255, !up { let i = note(g, n); fleet[i].count += 1 }
        case 0x2F, 0x3F:
            guard let (t, i) = ident() else { return ["MSG TOO SHORT"] }
            for (k, v) in numbers where v == fleet[i].id && k >> 8 == g { numbers[k] = nil }
            let why = b.count > 4 ? (b[0] == 0x2F ? [1: "AC ID NOT AVAILABLE", 2: "RLS NOT SUPPORTED"] : [1: "NOT WITHIN SLOT", 2: "DOWNLINK IN UPLINK SLOT", 3: "RLS PROTOCOL ERROR", 4: "INVALID AC ID", 5: "RLS NOT SUPPORTED", 6: "OTHER"])[Int(b[4])] : nil
            return [(b[0] == 0x2F ? "LOGON DENIED   " : "LOGOFF         ") + t + (why.map { "  REASON \($0)" } ?? "")]
        case 0x9F, 0x5F:
            guard let (t, i) = ident() else { return ["MSG TOO SHORT"] }
            if b.count > 4 { numbers[key(g, Int(b[4]))] = fleet[i].id }
            out = ["LOGON CONFIRM  \(t)" + (b.count > 4 ? "  ASSIGNED AC\(b[4])" : "")]; rest = 8
        case 0x8F, 0xBF, 0x4F:
            guard let (t, i) = ident() else { return ["MSG TOO SHORT"] }
            lastLogon = fleet[i].id; out = [(b[0] == 0x4F ? "LOGON RESUME   " : "LOGON REQUEST  ") + t]; rest = 4
        default: return [String(format: "LPDU TYPE %02X", b[0])]
        }
        guard b.count > rest + 1, b[rest] == 0xFF else { return out.isEmpty ? ["NETWORK DATA  \(b.count - 1) BYTES"] : out }
        return out + net(Array(b[(rest + 1)...]), g, n, up)
    }

    private func net(_ b: [UInt8], _ g: Int, _ n: Int, _ up: Bool) -> [String] {
        let v = b.map(Int.init)
        switch b[0] {
        case 0xD0: return ["SYSTEM TABLE  PART \((v.count > 1 ? v[1] & 15 : 0) + 1) OF \((v.count > 1 ? v[1] >> 4 : 0) + 1)"]
        case 0xD2: return ["SYSTEM TABLE REQUEST"]
        case 0xDE: return ["DELAYED ECHO"]
        case 0xFF: return acars(b.dropFirst().map { $0 & 0x7f }, g, n, up)
        case 0xD1, 0xD5:
            guard v.count >= 14 else { return ["REPORT TOO SHORT"] }
            let f = String(decoding: b[1..<7].map { $0 & 0x7f }, as: UTF8.self).trimmingCharacters(in: .whitespaces.union(.controlCharacters))
            func deg(_ v: Int) -> Double { Double(v & 0x80000 != 0 ? v - 0x100000 : v) * 180 / Double(0x7ffff) }
            let la = deg(v[7] | v[8] << 8 | (v[9] & 15) << 16), lo = deg(v[9] >> 4 | v[10] << 4 | v[11] << 12), t = 2 * (v[12] | v[13] << 8)
            var i = (n == 255 ? index(lastLogon) : who(g, n)) ?? note(g, n)
            if n != 255, !f.isEmpty, let old = fleet[i].flight, old != f { numbers[key(g, n)] = nil; i = note(g, n); fleet[i].count += 1 }
            if !f.isEmpty { fleet[i].flight = f; i = unify(i) }
            var out = ["FLIGHT  \(f.isEmpty ? "NOT REPORTED" : f)" + (Self.company(f).map { "  \($0)" } ?? "")]
            if abs(la) <= 90, abs(lo) < 179.99, !(la == 0 && lo == 0) {
                fleet[i].lat = la; fleet[i].lon = lo; fleet[i].fix = t
                var s = "PSN     \(Self.point(la, lo))  AT \(Self.clock(t))"
                if let q = Self.ground[g] { let (d, c) = Self.away(q.lat, q.lon, la, lo); s += String(format: "  %.0fNM BRG %03.0f FROM %@", d, c, q.name) }
                out.append(s)
            } else { out.append("PSN     NOT REPORTED  AT \(Self.clock(t))") }
            if b[0] == 0xD5 {
                var p = 14
                while p + 6 <= v.count, p < 50 {
                    let s = v[p] & 0x7f, heard = v[p + 1] | v[p + 2] << 8 | (v[p + 3] & 15) << 16, tuned = v[p + 3] >> 4 | v[p + 4] << 4 | v[p + 5] << 12
                    if s != 0 { station(s) { x in for k in Self.list(s, heard) { x.received[k, default: 0] += 1 } }; out.append("FREQ    \(Self.gs(s))  RCVD \(Self.freqs(s, heard))  TUNED \(Self.freqs(s, tuned))") }
                    p += 6
                }
            } else if v.count >= 46 {
                func sum(_ a: Int) -> Int { v[a..<a + 4].reduce(0, +) }
                out.append("LINK    \(Self.gs(v[16] & 0x7f)) \(Self.freqs(v[16] & 0x7f, 1 << min(v[17], 19)))  LEG \(v[15])  FREQ SEARCHES \(v[20] | v[21] << 8)")
                out.append("STATS   RX \(sum(26)) ERR \(sum(30))  TX \(sum(37)) ACKD \(sum(41))")
                let why = ["FIRST SEARCH THIS LEG", "TOO MANY NACKS", "SQUITTERS LOST", "HFDL DISABLED", "GND STN FREQ CHANGE", "GND STN OR CHANNEL DOWN", "POOR UPLINK QUALITY", "NO CHANGE"]
                let c = v[45] & 15; if c < 7 { out.append("LAST FREQ CHANGE  \(why[c])") }
            }
            return out
        default: return [String(format: "NETWORK MSG TYPE %02X", b[0])]
        }
    }

    private static let labels = ["Q0": "LINK TEST", "SA": "MEDIA ADVISORY", "_d": "ACKNOWLEDGE", "H1": "AVIONICS MSG", "5Z": "AIRLINE MSG", "B6": "ADS-C REPORT", "A6": "ADS-C REQUEST", "BA": "CPDLC DOWNLINK", "AA": "CPDLC UPLINK", "B0": "AFN LOGON", "A0": "AFN MSG",
        "B9": "ATIS REQUEST", "A9": "ATIS", "RA": "COMMAND MSG", "B1": "OCEANIC CLEARANCE REQUEST", "A1": "OCEANIC CLEARANCE", "B2": "CLEARANCE READBACK", "QX": "INTERCEPT", "Q5": "UNABLE TO DELIVER", "5U": "WEATHER REQUEST", "80": "POSITION OR OPS MSG", "10": "OPS MSG"]
    private func acars(_ c: [UInt8], _ g: Int, _ n: Int, _ up: Bool) -> [String] {
        guard c.count > 13, c[0] == 1 else { return ["DATA  \(c.count) BYTES"] }
        let str = { (r: ArraySlice<UInt8>) in String(decoding: r.map { $0 < 32 || $0 == 127 ? 32 : $0 }, as: UTF8.self).split(separator: " ").joined(separator: " ") }
        let reg = str(c[2..<9]).trimmingCharacters(in: CharacterSet(charactersIn: ". ")), code = c[11] == 127 ? "_d" : str(c[10..<12])
        let i = note(g, n, reg: reg.isEmpty ? nil : reg)
        var body: ArraySlice<UInt8> = [], out = ["ACARS   \(reg)  \(code == "_d" ? "" : code + " ")\(Self.labels[code] ?? "MSG")"]
        if c.count > 14, c[13] == 2 { body = c[14...]; if let e = body.firstIndex(where: { $0 == 3 || $0 == 23 }) { body = body[..<e] } }
        if !up, body.count >= 10 {
            let f = str(body.dropFirst(4).prefix(6)); body = body.dropFirst(10)
            if !f.isEmpty { fleet[i].code = f; _ = unify(i); out.append("FLIGHT  \(f)" + (Self.company(f).map { "  \($0)" } ?? "")) }
        }
        let t = str(body)
        if code == "SA", let m = Self.media(t) { out += m } else if !t.isEmpty { out += Self.wrap(t) }
        return out
    }
    /// Notice about which radio links the aircraft has lost or found.
    static func media(_ t: String) -> [String]? {
        let c = Array(t), link: [Character: String] = ["V": "VHF", "S": "SATCOM", "H": "HF", "G": "GLOBALSTAR", "C": "ICO SATCOM", "2": "VDL2", "X": "INMARSAT", "I": "IRIDIUM"]
        guard c.count >= 9, c[0] == "0", c[1] == "E" || c[1] == "L", let l = link[c[2]], c[3..<9].allSatisfy(\.isNumber) else { return nil }
        let have = c[9...].prefix { $0 != "/" }.compactMap { link[$0] }
        return ["LINK    \(l) \(c[1] == "E" ? "ESTABLISHED" : "LOST") AT \(String(c[3..<7])):\(String(c[7..<9]))Z", "AVAIL   \(have.isEmpty ? "NIL" : have.joined(separator: " "))"]
    }
    static func wrap(_ t: String, _ w: Int = 64) -> [String] {
        var out: [String] = [], cur = ""
        for word in t.split(separator: " ") {
            var x = String(word)
            if !cur.isEmpty, cur.count + 1 + x.count > w { out.append(cur); cur = "" }
            while x.count > w { out.append(String(x.prefix(w))); x = String(x.dropFirst(w)) }
            cur += cur.isEmpty ? x : " " + x
        }
        if !cur.isEmpty { out.append(cur) }
        return out.map { "TEXT    " + $0 }
    }

    // MARK: formats

    static func clock(_ t: Int) -> String { String(format: "%02d%02d:%02dZ", t / 3600 % 24, t / 60 % 60, t % 60) }
    /// Degrees and minutes, as in flight plans: N3953E03804.
    static func point(_ la: Double, _ lo: Double) -> String {
        let a = Int((abs(la) * 60).rounded()), o = Int((abs(lo) * 60).rounded())
        return String(format: "%@%02d%02d%@%03d%02d", la < 0 ? "S" : "N", a / 60, a % 60, lo < 0 ? "W" : "E", o / 60, o % 60)
    }
    /// Nautical miles and bearing from the first point to the second.
    static func away(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> (Double, Double) {
        let r = Double.pi / 180, p = a * r, q = c * r, l = (d - b) * r
        let h = pow(sin((q - p) / 2), 2) + cos(p) * cos(q) * pow(sin(l / 2), 2)
        let z = atan2(sin(l) * cos(q), cos(p) * sin(q) - sin(p) * cos(q) * cos(l)) / r
        return (2 * asin(min(1, h.squareRoot())) * 3440.065, (z + 360).truncatingRemainder(dividingBy: 360).rounded().truncatingRemainder(dividingBy: 360))
    }
    private static let companies: [String: String] = {
        var d: [String: String] = [:]
        for l in """
            UAE EK EMIRATES|QTR QR QATAR AIRWAYS|ETD EY ETIHAD|SVA SV SAUDIA|KNE XY FLYNAS|MSR MS EGYPTAIR|ETH ET ETHIOPIAN|MAU MK AIR MAURITIUS|ELY LY EL AL|THY TK TURKISH|GFA GF GULF AIR|OMA WY OMAN AIR|KAC KU KUWAIT AIRWAYS|RJA RJ ROYAL JORDANIAN|\
            MEA ME MIDDLE EAST|RAM AT ROYAL AIR MAROC|KQA KQ KENYA AIRWAYS|SAA SA SOUTH AFRICAN|BAW BA BRITISH AIRWAYS|VIR VS VIRGIN ATLANTIC|DLH LH LUFTHANSA|AFR AF AIR FRANCE|KLM KL KLM|SWR LX SWISS|AUA OS AUSTRIAN|ITY AZ ITA AIRWAYS|IBE IB IBERIA|\
            TAP TP TAP PORTUGAL|SAS SK SAS|FIN AY FINNAIR|ICE FI ICELANDAIR|EIN EI AER LINGUS|LOT LO LOT|AAL AA AMERICAN|DAL DL DELTA|UAL UA UNITED|ACA AC AIR CANADA|WJA WS WESTJET|FDX FX FEDEX|UPS 5X UPS|GTI 5Y ATLAS AIR|CLX CV CARGOLUX|\
            CPA CX CATHAY PACIFIC|CCA CA AIR CHINA|CES MU CHINA EASTERN|CSN CZ CHINA SOUTHERN|CHH HU HAINAN|SIA SQ SINGAPORE|THA TG THAI|MAS MH MALAYSIA|AIC AI AIR INDIA|IGO 6E INDIGO|PIA PK PAKISTAN INTL|JAL JL JAPAN AIRLINES|ANA NH ALL NIPPON|\
            KAL KE KOREAN AIR|AAR OZ ASIANA|QFA QF QANTAS|ANZ NZ AIR NEW ZEALAND|TAM JJ LATAM BRASIL|AVA AV AVIANCA|UZB HY UZBEKISTAN|KZR KC AIR ASTANA|CLH CL LUFTHANSA CITYLINE|BOX 3S AEROLOGIC|TSC TS AIR TRANSAT|CFG DE CONDOR|AEA UX AIR EUROPA|FJO  FALCONJET
            """.split(separator: "|") {
            let w = l.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false); guard w.count == 3 else { continue }
            for k in w[0..<2] where !k.isEmpty { d[String(k)] = String(w[2]).trimmingCharacters(in: .whitespaces) }
        }
        return d
    }()
    static func company(_ f: String?) -> String? {
        guard let f, f.contains(where: \.isNumber) else { return nil }
        let a = f.prefix(3); if a.count == 3, a.allSatisfy(\.isLetter) { return companies[String(a)] }
        return companies[String(f.prefix(2))]
    }
    /// State of registry from the ICAO address blocks.
    private static let states: [(Int, Int, String)] = [(0x008000, 0x00FFFF, "SOUTH AFRICA"), (0x010000, 0x017FFF, "EGYPT"), (0x020000, 0x027FFF, "MOROCCO"), (0x040000, 0x040FFF, "ETHIOPIA"), (0x04C000, 0x04CFFF, "KENYA"), (0x060000, 0x0603FF, "MAURITIUS"), (0x06A000, 0x06A3FF, "QATAR"),
        (0x100000, 0x1FFFFF, "RUSSIA"), (0x300000, 0x33FFFF, "ITALY"), (0x340000, 0x37FFFF, "SPAIN"), (0x380000, 0x3BFFFF, "FRANCE"), (0x3C0000, 0x3FFFFF, "GERMANY"), (0x400000, 0x43FFFF, "UNITED KINGDOM"), (0x440000, 0x447FFF, "AUSTRIA"), (0x448000, 0x44FFFF, "BELGIUM"), (0x458000, 0x45FFFF, "DENMARK"),
        (0x460000, 0x467FFF, "FINLAND"), (0x468000, 0x46FFFF, "GREECE"), (0x470000, 0x477FFF, "HUNGARY"), (0x478000, 0x47FFFF, "NORWAY"), (0x480000, 0x487FFF, "NETHERLANDS"), (0x488000, 0x48FFFF, "POLAND"), (0x490000, 0x497FFF, "PORTUGAL"), (0x498000, 0x49FFFF, "CZECHIA"), (0x4A0000, 0x4A7FFF, "ROMANIA"),
        (0x4A8000, 0x4AFFFF, "SWEDEN"), (0x4B0000, 0x4B7FFF, "SWITZERLAND"), (0x4B8000, 0x4BFFFF, "TURKIYE"), (0x4CA000, 0x4CAFFF, "IRELAND"), (0x4CC000, 0x4CCFFF, "ICELAND"), (0x4D0000, 0x4D03FF, "LUXEMBOURG"), (0x508000, 0x50FFFF, "UKRAINE"), (0x706000, 0x706FFF, "KUWAIT"), (0x710000, 0x717FFF, "SAUDI ARABIA"),
        (0x718000, 0x71FFFF, "SOUTH KOREA"), (0x730000, 0x737FFF, "IRAN"), (0x738000, 0x73FFFF, "ISRAEL"), (0x740000, 0x747FFF, "JORDAN"), (0x748000, 0x74FFFF, "LEBANON"), (0x750000, 0x757FFF, "MALAYSIA"), (0x760000, 0x767FFF, "PAKISTAN"), (0x768000, 0x76FFFF, "SINGAPORE"), (0x780000, 0x7BFFFF, "CHINA"),
        (0x7C0000, 0x7FFFFF, "AUSTRALIA"), (0x800000, 0x83FFFF, "INDIA"), (0x840000, 0x87FFFF, "JAPAN"), (0x880000, 0x887FFF, "THAILAND"), (0x888000, 0x88FFFF, "VIET NAM"), (0x894000, 0x894FFF, "BAHRAIN"), (0x896000, 0x896FFF, "UAE"), (0x8A0000, 0x8A7FFF, "INDONESIA"),
        (0xA00000, 0xAFFFFF, "UNITED STATES"), (0xC00000, 0xC3FFFF, "CANADA"), (0xE00000, 0xE3FFFF, "ARGENTINA"), (0xE40000, 0xE7FFFF, "BRAZIL")]
    static func state(_ a: String?) -> String? { a.flatMap { Int($0, radix: 16) }.flatMap { v in states.first { v >= $0.0 && v <= $0.1 }?.2 } }
}
