import Foundation

/// Reads the radio description files of OmniRig (VE3NEA) and speaks to the radio as they say.
/// Format studied from OmniRig's sources (RigCmds.pas, RigObj.pas, AutoRig.pas, MIT licence): see CREDITS.md.
/// `pmTx` is never used: this program does not transmit.
public struct OmniRigFile: RigLanguage {
    public struct Trouble: Error, CustomStringConvertible { public let description: String }
    enum Format: String { case text = "vftext", binL = "vfbinl", binB = "vfbinb", bcdLU = "vfbcdlu", bcdLS = "vfbcdls", bcdBU = "vfbcdbu", bcdBS = "vfbcdbs", yaesu = "vfyaesu", dpIcom = "vfdpicom", textUD = "vftextud", float = "vffloat" }
    struct Value { var start = 0, len = 0, format = Format.text, mult = 1.0, add = 0.0, param = "" }
    struct Mask { var mask: [UInt8] = [], flags: [UInt8] = [], param = ""; func fits(_ b: [UInt8]) -> Bool { b.count == mask.count && zip(zip(b, mask), flags).allSatisfy { $0.0 & $0.1 == $1 } } }
    struct Entry { var code: [UInt8] = [], length = 0, end: [UInt8] = [], check: Mask?, value: Value?, values: [Value] = [], flags: [Mask] = [] }
    private(set) var first: [Entry] = [], status: [Entry] = [], write: [String: Entry] = [:]
    /// Lines that could not be understood: their section is left out.
    public private(set) var faults: [String] = []
    /// Does the file change settings of the radio when it connects?
    public var changesSettings: Bool { !first.isEmpty }

    public init(_ u: URL) throws {
        guard let d = try? Data(contentsOf: u), d.count < 1_000_000 else { throw Trouble(description: "Il file della radio non si legge") }
        let s = d.starts(with: [0xFF, 0xFE]) ? String(data: d, encoding: .utf16) : String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1)
        try self.init(text: s ?? "")
    }
    public init(text: String) throws {
        var parts: [(String, [(String, String)])] = []
        for l in text.replacingOccurrences(of: "\r", with: "\n").split(separator: "\n") {
            let t = l.trimmingCharacters(in: .whitespaces); if t.isEmpty || t.hasPrefix(";") { continue }
            if t.hasPrefix("["), let e = t.firstIndex(of: "]") { parts.append((t[t.index(after: t.startIndex)..<e].trimmingCharacters(in: .whitespaces).lowercased(), [])) }
            else if let e = t.firstIndex(of: "="), !parts.isEmpty { parts[parts.count - 1].1.append((t[..<e].trimmingCharacters(in: .whitespaces).lowercased(), t[t.index(after: e)...].trimmingCharacters(in: .whitespaces))) }
        }
        for (name, lines) in parts where !lines.isEmpty {
            do {
                var e = Entry()
                for (k, v) in lines where !v.isEmpty {
                    if k == "command" { e.code = try Self.bytes(v) }
                    else if k == "replylength" { guard let n = Int(v), n >= 0 else { throw Trouble(description: v) }; e.length = n }
                    else if k == "replyend" { e.end = try Self.bytes(v) }
                    else if k == "validate" { e.check = try Self.mask(v) }
                    else if k.hasPrefix("value") { let x = try Self.value(v); if name.hasPrefix("status") { e.values.append(x) } else { e.value = x } }
                    else if k.hasPrefix("flag") { e.flags.append(try Self.mask(v)) }
                }
                guard !e.code.isEmpty else { throw Trouble(description: "Command") }
                if let v = e.value, v.start < 0 || v.len < 1 || v.start + v.len > e.code.count { throw Trouble(description: "Value") }
                if name.hasPrefix("init") { first.append(e) } else if name.hasPrefix("status") { if e.length == 0, e.end.isEmpty { throw Trouble(description: "ReplyLength") }; status.append(e) } else { write[name] = e }
            } catch { faults.append("[\(name)] \(error)") }
        }
        let known = Set(status.flatMap { $0.values.map(\.param) })
        guard !known.isDisjoint(with: ["pmfreq", "pmfreqa", "pmfreqb"]) else { throw Trouble(description: "Questo file di OmniRig non dice come leggere la frequenza") }
    }
    private static func bytes(_ s: String) throws -> [UInt8] {
        if s.hasPrefix("(") { guard s.hasSuffix(")") else { throw Trouble(description: s) }; return Array(s.dropFirst().dropLast().utf8) }
        let h = Array(s.filter { $0 != "." && $0 != " " }); guard h.count % 2 == 0 else { throw Trouble(description: s) }
        return try stride(from: 0, to: h.count, by: 2).map { guard let b = UInt8(String(h[$0...($0 + 1)]), radix: 16) else { throw Trouble(description: s) }; return b }
    }
    private static func mask(_ s: String) throws -> Mask {
        let p = s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }; var m = Mask(); m.mask = try bytes(p[0])
        func whole() { m.flags = m.mask; if p[0].hasPrefix("(") { for i in m.mask.indices { if m.mask[i] == 0x2E { m.mask[i] = 0; m.flags[i] = 0 } else { m.mask[i] = 0xFF } } } else { for i in m.mask.indices where m.mask[i] != 0 { m.mask[i] = 0xFF } } }
        if p.count == 1 { whole() }
        else if p.count == 2, p[1].lowercased().hasPrefix("pm") { m.param = p[1].lowercased(); whole() }
        else { m.flags = try bytes(p[1]); if p.count > 2 { m.param = p[2].lowercased() } }
        guard m.mask.count == m.flags.count else { throw Trouble(description: s) }; return m
    }
    private static func value(_ s: String) throws -> Value {
        let p = s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard p.count == 5 || p.count == 6, let a = Int(p[0]), let n = Int(p[1]), let f = Format(rawValue: p[2].lowercased()), let m = Double(p[3]), let d = Double(p[4]) else { throw Trouble(description: s) }
        return Value(start: a, len: n, format: f, mult: m, add: d, param: p.count == 6 ? p[5].lowercased() : "")
    }

    // MARK: numbers
    static func number(_ all: [UInt8], _ v: Value) -> Double? {
        guard v.start >= 0, v.len > 0, v.start + v.len <= all.count else { return nil }; var b = Array(all[v.start..<(v.start + v.len)])
        func bcd(_ x: [UInt8]) -> Double? { var r = 0.0; for c in x { guard c >> 4 < 10, c & 15 < 10 else { return nil }; r = r * 100 + Double(c >> 4) * 10 + Double(c & 15) }; return r }
        func bin(_ x: [UInt8]) -> Double { var r = x[0] & 0x80 != 0 ? -1 : 0; for c in x { r = r << 8 | Int(c) }; return Double(r) }
        func signed(_ x: [UInt8]) -> Double? { bcd([0] + x.dropFirst()).map { x[0] == 0 ? $0 : -$0 } }
        let t = String(decoding: b, as: UTF8.self).trimmingCharacters(in: .whitespaces), r: Double?
        switch v.format {
        case .text: r = Int(t).map(Double.init)
        case .float: r = Double(t)
        case .dpIcom: r = Double(t.prefix { $0.isNumber || $0 == "." }).map { $0 * 1e6 }
        case .textUD: r = Double(t.dropFirst()).map { t.hasPrefix("D") ? -$0 : $0 }
        case .binL: r = bin(b.reversed())
        case .binB: r = bin(b)
        case .bcdBU: r = bcd(b)
        case .bcdLU: r = bcd(b.reversed())
        case .bcdBS: r = signed(b)
        case .bcdLS: r = signed(b.reversed())
        case .yaesu: let n = b[0] & 0x80 != 0; b[0] &= 0x7F; r = bin(b) * (n ? -1 : 1)
        }
        return r.map { ($0 * v.mult + v.add).rounded() }
    }
    static func write(_ x: Int, _ v: Value) -> [UInt8]? {
        let y = Int((Double(x) * v.mult + v.add).rounded()), n = v.len
        func digits(_ k: Int) -> [UInt8]? { let s = String(abs(y)); return s.count > k ? nil : Array((String(repeating: "0", count: k - s.count) + s).utf8) }
        func bcd() -> [UInt8]? { digits(n * 2).map { d in (0..<n).map { (d[$0 * 2] - 48) << 4 | (d[$0 * 2 + 1] - 48) } } }
        func bin(_ z: Int) -> [UInt8] { (0..<n).map { UInt8(truncatingIfNeeded: z >> (8 * (n - 1 - $0))) } }
        switch v.format {
        case .text: return y < 0 ? digits(n - 1).map { [0x2D] + $0 } : digits(n)
        case .textUD: return digits(n - 1).map { [y < 0 ? 0x44 : 0x55] + $0 }
        case .dpIcom: let s = String(format: "%.6f", Double(y) / 1e6); return s.count > n ? nil : Array((String(repeating: "0", count: n - s.count) + s).utf8)
        case .float: let s = String(format: "%\(n).2f", Double(y)); return s.count > n ? nil : Array(s.utf8)
        case .binL: return bin(y).reversed()
        case .binB: return bin(y)
        case .bcdBU: return y < 0 ? nil : bcd()
        case .bcdLU: return y < 0 ? nil : bcd()?.reversed()
        case .bcdBS: guard var b = bcd() else { return nil }; if y < 0 { b[0] = 0xFF }; return b
        case .bcdLS: guard var b = bcd() else { return nil }; if y < 0 { b[0] = 0xFF }; return b.reversed()
        case .yaesu: var b = bin(abs(y)); if y < 0 { b[0] |= 0x80 }; return b
        }
    }

    // MARK: talking
    private func command(_ e: Entry, _ code: [UInt8]? = nil, _ read: @escaping ([UInt8], inout RigReading) -> Void) -> RigCommand {
        guard e.length > 0 || !e.end.isEmpty else { return RigCommand(code: code ?? e.code) }
        return RigCommand(code: code ?? e.code, take: { b, r in
            // like OmniRig: the terminator, if there is one, decides; otherwise the length
            let n: Int
            if !e.end.isEmpty { guard b.count >= e.end.count, let k = (0...(b.count - e.end.count)).first(where: { Array(b[$0..<($0 + e.end.count)]) == e.end }) else { return nil }; n = k + e.end.count }
            else { guard b.count >= e.length else { return nil }; n = e.length }
            let a = Array(b[..<n]); b.removeSubrange(..<n)
            if let c = e.check, !c.fits(a) { return false }
            read(a, &r); return true
        })
    }
    var start: [RigCommand] { first.map { command($0) { _, _ in } } }
    private static let modes: Set = ["pmcw_u", "pmcw_l", "pmssb_u", "pmssb_l", "pmdig_u", "pmdig_l", "pmam", "pmfm"]
    private final class Seen: @unchecked Sendable { var freq: [String: Int] = [:], vfo = "", split = false, rit = false }
    private let seen = Seen()
    var ask: [RigCommand] {
        status.map { e in
            var c = command(e) { a, r in
                for v in e.values { if let x = Self.number(a, v), abs(x) < 1e12 { seen.freq[v.param] = Int(x) } }
                // a mode the file does not know must not leave the previous one standing
                if e.flags.contains(where: { Self.modes.contains($0.param) }) { r.set(nil, "?") }
                for f in e.flags where f.fits(a) {
                    switch f.param {
                    case "pmvfoa", "pmvfoaa", "pmvfoab": seen.vfo = "a"
                    case "pmvfob", "pmvfoba", "pmvfobb": seen.vfo = "b"
                    case "pmriton": seen.rit = true
                    case "pmritoff": seen.rit = false
                    case "pmcw_u", "pmcw_l": r.set(.cw, "CW")
                    case "pmssb_u": r.set(.usb, "USB")
                    case "pmssb_l": r.set(.lsb, "LSB")
                    case "pmdig_u": r.set(.usb, "DIG-U")
                    case "pmdig_l": r.set(.lsb, "DIG-L")
                    case "pmam": r.set(.am, "AM")
                    case "pmfm": r.set(.fm, "FM")
                    default: break }
                }
                let f = seen.vfo == "b" ? seen.freq["pmfreqb"] ?? seen.freq["pmfreq"] : seen.vfo == "a" ? seen.freq["pmfreqa"] ?? seen.freq["pmfreq"] : seen.freq["pmfreq"] ?? seen.freq["pmfreqa"] ?? seen.freq["pmfreqb"]
                r.hz = (f ?? 0) + (seen.rit ? seen.freq["pmritoffset"] ?? 0 : 0); r.vfoB = seen.vfo == "b"
            }
            // only the frequency is needed: the rest may be refused by a radio of another version
            if !e.values.contains(where: { $0.param == "pmfreq" || $0.param == "pmfreqa" }) { c.optional = true }
            return c
        }
    }
    func tune(_ hz: Int, _ now: RigReading) -> [RigCommand] {
        let order = seen.vfo == "b" ? ["pmfreqb", "pmfreq"] : seen.vfo == "a" ? ["pmfreqa", "pmfreq"] : ["pmfreq", "pmfreqa"]
        guard let e = order.lazy.compactMap({ write[$0] }).first, let v = e.value, let x = Self.write(hz, v) else { return [] }
        var c = e.code; c.replaceSubrange(v.start..<(v.start + v.len), with: x); return [command(e, c) { _, _ in }]
    }
    func mode(_ m: KiwiMode, _ now: RigReading) -> [RigCommand] {
        let names: [String] = switch m { case .usb: ["pmssb_u", "pmdig_u"]; case .lsb: ["pmssb_l", "pmdig_l"]; case .cw: ["pmcw_u", "pmcw_l"]; case .am: ["pmam"]; case .fm: ["pmfm"] }
        return names.lazy.compactMap { write[$0] }.first.map { [command($0) { _, _ in }] } ?? []
    }
    public var canTune: Bool { ["pmfreq", "pmfreqa", "pmfreqb"].contains { write[$0]?.value != nil } }
}
