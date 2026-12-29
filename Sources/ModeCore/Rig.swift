import Foundation

/// CAT: reads frequency and mode from the user's radio and sets them. It never transmits: no command here keys the radio.
/// Three ways: the makers' own commands (below), an OmniRig description file (`OmniRigFile.swift`), or `rigctld` of Hamlib over the network.
public struct RigReading: Equatable, Sendable {
    public var hz = 0
    /// nil: a mode whose sideband the radio does not tell (DIG, RTTY…); `name` says which.
    public var mode: KiwiMode?
    public var name = ""
    var vfoB = false, digits = 9, data = 0, code = 0
    public init() {}
    mutating func set(_ m: KiwiMode?, _ n: String) { mode = m; name = n }
    public static func == (a: RigReading, b: RigReading) -> Bool { a.hz == b.hz && a.mode == b.mode && a.name == b.name }
}

/// One question to the radio. `take` looks at the bytes received so far: nil = wait for more, false = refused or not understood.
struct RigCommand {
    var code: [UInt8]
    var take: ((inout [UInt8], inout RigReading) -> Bool?)?
    /// Some radios do not answer everything: then it is not a sign that the radio is off.
    var optional = false
}
protocol RigLanguage {
    var start: [RigCommand] { get }
    var ask: [RigCommand] { get }
    func tune(_ hz: Int, _ now: RigReading) -> [RigCommand]
    func mode(_ m: KiwiMode, _ now: RigReading) -> [RigCommand]
}
extension RigLanguage { var start: [RigCommand] { [] } }

/// What the user chose in the settings.
public struct RigSetup: Codable, Equatable, Sendable {
    public var model = "", port = "", baud = 0, twoStops = false, address = 0
    /// DTR and RTS on: some cables take their power from there. Off by default, because in others those lines key the transmitter.
    public var lines = false
    public var host = "127.0.0.1:4532"
    public init() {}
}

public struct RigModel: Identifiable, Sendable {
    public enum Family: Sendable { case icom(Int), kenwood, elecraft, yaesu, yaesuOld, net, file(URL) }
    public let name: String, family: Family, baud: Int; public var twoStops = false
    public init(name: String, family: Family, baud: Int, twoStops: Bool = false) { self.name = name; self.family = family; self.baud = baud; self.twoStops = twoStops }
    public var id: String { if case .file = family { return "file:" + name }; return name }
    public var maker: String { switch family { case .icom: "Icom"; case .kenwood: "Kenwood"; case .elecraft: "Elecraft"; case .yaesu, .yaesuOld: "Yaesu"; case .net: "Hamlib"; case .file: "OmniRig" } }
    public var address: Int? { if case .icom(let a) = family { return a }; return nil }
    public static let net = RigModel(name: "rigctld", family: .net, baud: 0)

    /// Factory CI-V addresses; speeds are those the maker sets, or the usual one where the radio finds it by itself.
    private static let icom: [(String, Int, Int)] = [
        ("IC-275", 0x10, 9600), ("IC-703", 0x68, 9600), ("IC-705", 0xA4, 19200), ("IC-706", 0x48, 9600), ("IC-706MKII", 0x4E, 9600), ("IC-706MKIIG", 0x58, 9600), ("IC-718", 0x5E, 9600), ("IC-725", 0x28, 1200), ("IC-726", 0x30, 1200), ("IC-728", 0x38, 1200), ("IC-729", 0x3A, 1200), ("IC-736", 0x40, 1200), ("IC-737", 0x3C, 1200), ("IC-738", 0x44, 1200), ("IC-746", 0x56, 9600), ("IC-746PRO", 0x66, 9600), ("IC-756", 0x50, 9600), ("IC-756PRO", 0x5C, 9600), ("IC-756PROII", 0x64, 9600), ("IC-756PROIII", 0x6E, 9600), ("IC-761", 0x1E, 1200), ("IC-765", 0x2C, 1200), ("IC-775", 0x46, 9600), ("IC-78", 0x62, 9600), ("IC-781", 0x26, 1200), ("IC-820", 0x42, 9600), ("IC-821", 0x4C, 9600), ("IC-905", 0xAC, 19200), ("IC-910", 0x60, 9600), ("IC-970", 0x2E, 9600), ("IC-7000", 0x70, 9600), ("IC-7100", 0x88, 19200), ("IC-7200", 0x76, 19200), ("IC-7300", 0x94, 19200), ("IC-7300MK2", 0xB6, 19200), ("IC-7410", 0x80, 19200), ("IC-7600", 0x7A, 19200), ("IC-7610", 0x98, 19200), ("IC-7700", 0x74, 19200), ("IC-7760", 0xB2, 19200), ("IC-7800", 0x6A, 19200), ("IC-7850", 0x8E, 19200), ("IC-7851", 0x8E, 19200), ("IC-9100", 0x7C, 19200), ("IC-9700", 0xA2, 19200), ("IC-R75", 0x5A, 9600), ("IC-R8500", 0x4A, 9600), ("IC-R8600", 0x96, 19200), ("IC-R9000", 0x2A, 1200), ("IC-R9500", 0x72, 19200), ("Xiegu G90", 0x88, 19200), ("Xiegu X6200", 0xA4, 19200)]
    public static let built: [RigModel] = icom.map { .init(name: $0.0, family: .icom($0.1), baud: $0.2) }
        + ["K2", "KX2", "KX3", "K3", "K4"].map { .init(name: "Elecraft " + $0, family: .elecraft, baud: $0 == "K2" ? 4800 : 38400) }
        + [("TS-480", 9600), ("TS-590", 115200), ("TS-890", 115200), ("TS-990", 115200), ("TS-2000", 9600)].map { .init(name: $0.0, family: .kenwood, baud: $0.1) }
        + [.init(name: "Kenwood (altri e compatibili)", family: .kenwood, baud: 9600)]
        + ["FT-450", "FT-710", "FT-891", "FT-950", "FT-991", "FT-2000", "FTDX10", "FTDX101", "FTDX1200", "FTDX3000", "FTDX5000", "FTDX9000"].map { .init(name: $0, family: .yaesu, baud: ["FT-450", "FT-891", "FT-950", "FT-2000", "FTDX5000", "FTDX9000"].contains($0) ? 4800 : 38400) }
        + ["FT-817", "FT-818", "FT-857", "FT-897"].map { .init(name: $0, family: .yaesuOld, baud: 4800, twoStops: true) }
        + [net]
    func language(_ s: RigSetup) throws -> any RigLanguage {
        switch family {
        case .icom(let a): Civ(address: UInt8(s.address > 0 && s.address < 256 ? s.address : a))
        case .kenwood: KenwoodTalk(elecraft: false)
        case .elecraft: KenwoodTalk(elecraft: true)
        case .yaesu: YaesuTalk()
        case .yaesuOld: YaesuOldTalk()
        case .net: HamlibTalk()
        case .file(let u): try OmniRigFile(u)
        }
    }
}

// MARK: the makers' commands

/// Icom CI-V. On one wire the radio's answer comes after the echo of the question: what is not for us is skipped.
struct Civ: RigLanguage {
    let address: UInt8; private let me: UInt8 = 0xE0
    init(address: UInt8) { self.address = address }
    private func frame(_ b: [UInt8]) -> [UInt8] { [0xFE, 0xFE, address, me] + b + [0xFD] }
    private func question(_ b: [UInt8], optional: Bool = false, _ read: @escaping ([UInt8], inout RigReading) -> Bool) -> RigCommand {
        RigCommand(code: frame(b), take: { buf, r in
            while let e = buf.firstIndex(of: 0xFD) {
                let f = Array(buf[..<e]); buf.removeSubrange(...e)
                guard let s = f.lastIndex(of: 0xFE), f.count > s + 3, f[s + 1] == me, f[s + 2] == address else { continue }
                let body = Array(f[(s + 3)...]); if body == [0xFA] { return false }; if body == [0xFB] || body.first == b.first { return read(body, &r) }
            }
            return nil
        }, optional: optional)
    }
    private static let modes: [UInt8: (KiwiMode?, String)] = [0: (.lsb, "LSB"), 1: (.usb, "USB"), 2: (.am, "AM"), 3: (.cw, "CW"), 4: (nil, "RTTY"), 5: (.fm, "FM"), 6: (nil, "WFM"), 7: (.cw, "CW-R"), 8: (nil, "RTTY-R"), 0x12: (nil, "PSK"), 0x13: (nil, "PSK-R"), 0x17: (nil, "DV"), 0x22: (nil, "DD"), 0x23: (nil, "ATV")]
    var ask: [RigCommand] {
        [question([3]) { b, r in
            var v = 0; for x in b.dropFirst().reversed() { guard x >> 4 < 10, x & 15 < 10 else { return false }; v = v * 100 + Int(x >> 4) * 10 + Int(x & 15) }
            guard b.count >= 5 else { return false }; r.hz = v; return true
        }, question([4]) { b, r in
            guard b.count >= 2 else { return false }; let m = Self.modes[b[1]] ?? (nil, String(format: "%02X", b[1])); r.set(m.0, m.1); return true
        }]
    }
    func tune(_ hz: Int, _ now: RigReading) -> [RigCommand] {
        var v = hz, b: [UInt8] = [5]; for _ in 0..<5 { b.append(UInt8(v / 10 % 10) << 4 | UInt8(v % 10)); v /= 100 }
        return [question(b) { _, _ in true }]
    }
    func mode(_ m: KiwiMode, _ now: RigReading) -> [RigCommand] {
        [question([6, [.lsb: 0, .usb: 1, .am: 2, .cw: 3, .fm: 5][m]!]) { _, _ in true }]
    }
}

private func text(_ s: String, optional: Bool = false, _ read: ((String, inout RigReading) -> Bool)? = nil) -> RigCommand {
    let want = String(s.prefix(2))
    return RigCommand(code: Array(s.utf8), take: read.map { read in { buf, r in
        while let e = buf.firstIndex(of: UInt8(ascii: ";")) {
            let a = String(decoding: buf[..<e], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines); buf.removeSubrange(...e)
            if a == "?" || a == "E" || a == "O" { return false }
            if a.hasPrefix(want), a.count > 2 { return read(a, &r) }      // the echo of a question is two letters long
        }
        return nil
    } }, optional: optional)
}
private func cut(_ s: String, _ a: Int, _ n: Int) -> String { String(s.dropFirst(a).prefix(n)) }

/// Kenwood, and Elecraft which follows it: everything is in the answer to `IF;`.
struct KenwoodTalk: RigLanguage {
    let elecraft: Bool
    var ask: [RigCommand] {
        let all = text("IF;") { a, r in
            guard a.count >= 31, let f = Int(cut(a, 2, 11)) else { return false }
            let rit = cut(a, 23, 1) == "1" ? Int(cut(a, 18, 5).replacingOccurrences(of: " ", with: "")) ?? 0 : 0
            r.hz = f + rit; r.vfoB = cut(a, 30, 1) == "1"; r.code = Int(cut(a, 29, 1)) ?? 0
            switch r.code {
            case 1: r.set(.lsb, "LSB"); case 2: r.set(.usb, "USB"); case 3: r.set(.cw, "CW"); case 4: r.set(.fm, "FM"); case 5: r.set(.am, "AM"); case 7: r.set(.cw, "CW-R")
            case 6: r.set(nil, elecraft ? "DATA" : "RTTY"); case 9: r.set(nil, elecraft ? "DATA-R" : "RTTY-R")
            default: r.set(nil, cut(a, 29, 1)) }
            return true
        }
        // Elecraft: DATA is the upper sideband in DATA A and PSK D, the lower one in AFSK A; FSK D shows the mark
        return elecraft ? [all, text("DT;", optional: true) { a, r in
            guard r.code == 6 || r.code == 9 else { return true }
            switch cut(a, 2, 1) { case "0", "3": r.set(r.code == 6 ? .usb : .lsb, "DATA"); case "1": r.set(r.code == 6 ? .lsb : .usb, "AFSK"); default: r.set(nil, "RTTY") }
            return true
        }] : [all]
    }
    func tune(_ hz: Int, _ now: RigReading) -> [RigCommand] { [text((now.vfoB ? "FB" : "FA") + String(format: "%011d;", hz))] }
    func mode(_ m: KiwiMode, _ now: RigReading) -> [RigCommand] { [text("MD\([.lsb: 1, .usb: 2, .cw: 3, .fm: 4, .am: 5][m]!);")] }
}

/// Yaesu since the FT-450 and FT-950: 8 or 9 digits of frequency according to the model, learnt from the answer.
struct YaesuTalk: RigLanguage {
    var ask: [RigCommand] {
        [text("IF;") { a, r in
            let n = a.count - 18; guard n == 8 || n == 9, let f = Int(cut(a, 5, n)) else { return false }
            let clar = cut(a, 5 + n + 5, 1) == "1" ? Int(cut(a, 5 + n, 5)) ?? 0 : 0
            r.digits = n; r.hz = f + clar
            switch cut(a, 5 + n + 7, 1) {
            case "1": r.set(.lsb, "LSB"); case "2": r.set(.usb, "USB"); case "3": r.set(.cw, "CW"); case "4": r.set(.fm, "FM"); case "5": r.set(.am, "AM"); case "6": r.set(nil, "RTTY"); case "7": r.set(.cw, "CW-L")
            case "8": r.set(.lsb, "DATA-L"); case "9": r.set(nil, "RTTY-U"); case "A": r.set(.fm, "DATA-FM"); case "B": r.set(.fm, "FM-N"); case "C": r.set(.usb, "DATA-U"); case "D": r.set(.am, "AM-N")
            case let x: r.set(nil, x) }
            return true
        }]
    }
    func tune(_ hz: Int, _ now: RigReading) -> [RigCommand] { [text("FA" + String(format: "%0\(now.digits)d;", hz))] }
    func mode(_ m: KiwiMode, _ now: RigReading) -> [RigCommand] { [text("MD0\([.lsb: 1, .usb: 2, .cw: 3, .fm: 4, .am: 5][m]!);")] }
}

/// FT-817, 818, 857 and 897: five bytes each way, no marks between them.
struct YaesuOldTalk: RigLanguage {
    var ask: [RigCommand] {
        [RigCommand(code: [0, 0, 0, 0, 3], take: { b, r in
            guard b.count >= 5 else { return nil }
            var v = 0; for x in b[..<4] { guard x >> 4 < 10, x & 15 < 10 else { b = []; return false }; v = v * 100 + Int(x >> 4) * 10 + Int(x & 15) }
            r.hz = v * 10
            switch b[4] & 0x7F { case 0: r.set(.lsb, "LSB"); case 1: r.set(.usb, "USB"); case 2: r.set(.cw, "CW"); case 3: r.set(.cw, "CW-R"); case 4: r.set(.am, "AM"); case 6: r.set(nil, "WFM"); case 8: r.set(.fm, "FM"); case 0x0A: r.set(nil, "DIG"); case 0x0C: r.set(.fm, "PKT"); case let x: r.set(nil, String(format: "%02X", x)) }
            b = []; return true
        })]
    }
    private func order(_ b: [UInt8]) -> RigCommand { RigCommand(code: b, take: { b, _ in b.isEmpty ? nil : { b = []; return true }() }, optional: true) }
    func tune(_ hz: Int, _ now: RigReading) -> [RigCommand] {
        var v = (hz + 5) / 10, b: [UInt8] = []; for _ in 0..<4 { b.insert(UInt8(v / 10 % 10) << 4 | UInt8(v % 10), at: 0); v /= 100 }
        return [order(b + [1])]
    }
    func mode(_ m: KiwiMode, _ now: RigReading) -> [RigCommand] { [order([[.lsb: 0, .usb: 1, .cw: 2, .am: 4, .fm: 8][m]!, 0, 0, 0, 7])] }
}

/// `rigctld` of Hamlib: it knows hundreds of radios and lets several programs share one.
struct HamlibTalk: RigLanguage {
    private func ask(_ s: String, lines n: Int, _ read: @escaping ([String], inout RigReading) -> Bool) -> RigCommand {
        RigCommand(code: Array((s + "\n").utf8), take: { b, r in
            let l = String(decoding: b, as: UTF8.self).components(separatedBy: "\n").dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
            if let e = l.first(where: { $0.hasPrefix("RPRT") }) { b = []; return e == "RPRT 0" }
            guard l.count >= n else { return nil }; b = []; return read(l, &r)
        })
    }
    var ask: [RigCommand] {
        [ask("f", lines: 1) { l, r in guard let f = Double(l[0]) else { return false }; r.hz = Int(f); return true },
         ask("m", lines: 2) { l, r in
            let m: KiwiMode? = switch l[0] { case "USB", "PKTUSB", "ECSSUSB": .usb; case "LSB", "PKTLSB", "ECSSLSB": .lsb; case "CW", "CWR", "CWN": .cw; case "AM", "AMS", "AMN", "PKTAM": .am; case "FM", "FMN", "PKTFM", "PKTFMN": .fm; default: nil }
            r.set(m, l[0]); return true
        }]
    }
    func tune(_ hz: Int, _ now: RigReading) -> [RigCommand] { [ask("F \(hz)", lines: .max) { _, _ in true }] }
    func mode(_ m: KiwiMode, _ now: RigReading) -> [RigCommand] { [ask("M \(m == .fm ? "FM" : m.rawValue) 0", lines: .max) { _, _ in true }] }
}

// MARK: the line

/// Keeps the connection up and asks the radio several times a second. Everything happens on its own thread.
public final class RigLink: @unchecked Sendable {
    public enum State: Equatable, Sendable { case off, looking, on, failed(String) }
    public var onState: ((State) -> Void)?, onReading: ((RigReading) -> Void)?
    private let lock = NSLock(); private var gen = 0, wantHz: Int?, wantMode: KiwiMode?
    public init() {}
    /// Serial ports of this Mac, without those that are never a radio.
    public static func ports() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []).filter { $0.hasPrefix("cu.") && !$0.contains("Bluetooth") && !$0.contains("debug-console") && !$0.contains("wlan-debug") }.sorted()
    }
    public func start(_ m: RigModel, _ s: RigSetup) {
        let g = lock.withLock { gen += 1; wantHz = nil; wantMode = nil; return gen }
        let t = Thread { [weak self] in self?.run(g, m, s) }; t.name = "CAT"; t.start()
    }
    public func stop() { lock.withLock { gen += 1 }; onState?(.off) }
    public func tune(hz: Int?, mode: KiwiMode?) { lock.withLock { if let hz { wantHz = hz }; if let mode { wantMode = mode } } }

    private func alive(_ g: Int) -> Bool { lock.withLock { gen == g } }
    private func run(_ g: Int, _ m: RigModel, _ s: RigSetup) {
        var said: State?, tell = { (x: State) in if self.alive(g), x != said { said = x; self.onState?(x) } }
        func rest(_ t: Double) { let e = Date() + t; while Date() < e, alive(g) { Thread.sleep(forTimeInterval: 0.05) } }
        let talk: any RigLanguage
        do { talk = try m.language(s) } catch { tell(.failed("\(error)")); return }
        tell(.looking)
        while alive(g) {
            guard let line = Line.open(m, s) else {
                if case .net = m.family { tell(.failed("rigctld non risponde a questo indirizzo")) } else { tell(.failed("La porta non si apre: il cavo è staccato o la usa un altro programma")) }
                rest(2); continue
            }
            var now = RigReading(), told: RigReading?, silent = 0
            for c in talk.start where alive(g) { _ = line.say(c, &now) }
            loop: while alive(g) {
                let (hz, mode) = lock.withLock { let w = (wantHz, wantMode); wantHz = nil; wantMode = nil; return w }
                // first the mode: many radios move the frequency when it changes
                if let mode, told != nil, mode != now.mode { for c in talk.mode(mode, now) { _ = line.say(c, &now) } }
                if let hz, told != nil { for c in talk.tune(hz, now) { _ = line.say(c, &now) } }
                var next = now, ok = true
                for c in talk.ask {
                    guard alive(g) else { break loop }
                    switch line.say(c, &next) { case .lost: tell(.failed("Collegamento perso")); break loop; case .done(true): break; default: if !c.optional { ok = false } }
                    if !ok { break }
                }
                if ok, next.hz > 0 {
                    silent = 0; now = next; tell(.on)
                    let moved = lock.withLock { wantHz != nil || wantMode != nil }      // the user is already elsewhere: do not take the dial back
                    if !moved, next != told { told = next; if alive(g) { onReading?(next) } }
                } else { silent += 1; if silent >= 3 { told = nil; tell(.failed("La radio non risponde: controlla che sia accesa, la velocità e il modello")) } }
                rest(silent >= 3 ? 1 : 0.15)
            }
            line.close(); if alive(g) { rest(2) }
        }
    }

    /// A serial port or a network connection: the same calls serve both.
    final class Line {
        enum Answer: Equatable { case done(Bool), silence, lost }
        private let fd: Int32, wait: Double, raw: Bool
        private init(_ f: Int32, wait: Double, raw: Bool) { fd = f; self.wait = wait; self.raw = raw }
        static func open(_ m: RigModel, _ s: RigSetup) -> Line? { if case .net = m.family { return net(s.host) }; return serial(s, baud: s.baud > 0 ? s.baud : m.baud) }
        private static func net(_ host: String) -> Line? {
            let p = host.split(separator: ":"); guard let h = p.first.map(String.init) else { return nil }
            var hint = addrinfo(), res: UnsafeMutablePointer<addrinfo>?; hint.ai_socktype = SOCK_STREAM
            guard getaddrinfo(h, p.count > 1 ? String(p[1]) : "4532", &hint, &res) == 0 else { return nil }; defer { freeaddrinfo(res) }
            var a = res
            while let i = a?.pointee {
                let f = socket(i.ai_family, i.ai_socktype, i.ai_protocol); var one: Int32 = 1; setsockopt(f, SOL_SOCKET, SO_NOSIGPIPE, &one, 4); _ = fcntl(f, F_SETFL, O_NONBLOCK)
                if connect(f, i.ai_addr, i.ai_addrlen) == 0 || errno == EINPROGRESS {
                    var q = pollfd(fd: f, events: Int16(POLLOUT), revents: 0), e: Int32 = 0, n = socklen_t(4)
                    if poll(&q, 1, 2000) > 0, getsockopt(f, SOL_SOCKET, SO_ERROR, &e, &n) == 0, e == 0 { return Line(f, wait: 2, raw: false) }
                }
                Darwin.close(f); a = i.ai_next
            }
            return nil
        }
        private static func serial(_ s: RigSetup, baud: Int) -> Line? {
            guard !s.port.isEmpty else { return nil }
            let f = Darwin.open(s.port.hasPrefix("/") ? s.port : "/dev/" + s.port, O_RDWR | O_NOCTTY | O_NONBLOCK); guard f >= 0 else { return nil }
            guard ioctl(f, UInt(0x2000740D)) == 0 else { Darwin.close(f); return nil }      // TIOCEXCL: nobody else at the same time
            // the system raises DTR and RTS on opening, and on some interfaces they key the transmitter: down at once
            var bits = Int32(TIOCM_DTR | TIOCM_RTS); _ = ioctl(f, s.lines ? UInt(0x8004746C) : UInt(0x8004746B), &bits)
            var t = termios(); guard tcgetattr(f, &t) == 0 else { Darwin.close(f); return nil }
            cfmakeraw(&t); t.c_cflag |= UInt(CS8 | CLOCAL | CREAD); t.c_cflag &= ~UInt(PARENB | CRTSCTS); if s.twoStops { t.c_cflag |= UInt(CSTOPB) } else { t.c_cflag &= ~UInt(CSTOPB) }
            cfsetspeed(&t, UInt(baud)); guard tcsetattr(f, TCSANOW, &t) == 0 else { Darwin.close(f); return nil }
            tcflush(f, TCIOFLUSH); return Line(f, wait: baud < 4800 ? 1 : 0.5, raw: true)
        }
        private func read(_ t: Double) -> [UInt8]? {      // nil: the line is gone
            var q = pollfd(fd: fd, events: Int16(POLLIN), revents: 0); guard poll(&q, 1, Int32(max(0, t) * 1000)) > 0 else { return [] }
            var b = [UInt8](repeating: 0, count: 512); let n = Darwin.read(fd, &b, 512)
            return n > 0 ? Array(b[..<n]) : n < 0 && (errno == EAGAIN || errno == EINTR) ? [] : nil
        }
        func say(_ c: RigCommand, _ r: inout RigReading) -> Answer {
            while true { guard let old = read(0) else { return .lost }; if old.isEmpty { break } }      // leftovers of before
            var i = 0; while i < c.code.count {
                let n = c.code[i...].withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
                if n > 0 { i += n } else if errno == EAGAIN { Thread.sleep(forTimeInterval: 0.005) } else { return .lost }
            }
            guard let take = c.take else { if raw { Thread.sleep(forTimeInterval: 0.05) }; return .done(true) }
            var buf: [UInt8] = []; let end = Date() + wait
            while Date() < end {
                guard let b = read(end.timeIntervalSinceNow) else { return .lost }; if b.isEmpty { continue }
                buf += b; if let ok = take(&buf, &r) { return .done(ok) }
            }
            return .silence
        }
        func close() { Darwin.close(fd) }
    }
}
