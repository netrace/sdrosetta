#if canImport(Darwin)
import Foundation
import ModeCore

/// A radio that is not there, on a pseudo-terminal (or a TCP port, as rigctld): it answers like the real ones and refuses what it does not know.
final class FakeRig: @unchecked Sendable {
    enum Kind: String, CaseIterable { case icom, kenwood, elecraft, yaesu, yaesu8, ft817, rigctld }
    let kind: Kind; private(set) var path = ""; private var fd: Int32 = -1, buf: [UInt8] = []
    private let lock = NSLock(); private var _hz = 14_074_000, _mode = 1, _dead = false, _keyed = 0      // mode: 0 LSB 1 USB 2 AM 3 CW 4 RTTY 5 FM
    var hz: Int { get { lock.withLock { _hz } } set { lock.withLock { _hz = newValue } } }
    var mode: Int { get { lock.withLock { _mode } } set { lock.withLock { _mode = newValue } } }
    var dead: Bool { get { lock.withLock { _dead } } set { lock.withLock { _dead = newValue } } }
    var keyed: Int { lock.withLock { _keyed } }      // commands that would transmit: must stay zero
    init(_ k: Kind) {
        kind = k
        if k == .rigctld {
            let s = socket(AF_INET, SOCK_STREAM, 0); var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1"); var n = socklen_t(MemoryLayout<sockaddr_in>.size)
            withUnsafeMutablePointer(to: &a) { p in p.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = bind(s, $0, n); listen(s, 1); getsockname(s, $0, &n) } }
            path = "127.0.0.1:\(UInt16(bigEndian: a.sin_port))"
            Thread { while true { self.fd = accept(s, nil, nil); var one: Int32 = 1; setsockopt(self.fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4); self.serve(); close(self.fd) } }.start()
        } else {
            var m: Int32 = 0, s: Int32 = 0, name = [CChar](repeating: 0, count: 128); openpty(&m, &s, &name, nil, nil)      // the far end stays open, or reading fails between one user and the next
            var t = termios(); tcgetattr(s, &t); cfmakeraw(&t); tcsetattr(s, TCSANOW, &t)
            fd = m; path = String(cString: name); Thread { self.serve() }.start()
        }
    }
    private func out(_ b: [UInt8]) { if !dead { _ = b.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } } }
    private func out(_ s: String) { out(Array(s.utf8)) }
    private func serve() {
        var b = [UInt8](repeating: 0, count: 256); buf = []
        while true {
            let n = read(fd, &b, 256); if n <= 0 { return }; buf += b[..<n]
            switch kind {
            case .icom: while let e = buf.firstIndex(of: 0xFD) { let f = Array(buf[...e]); buf.removeSubrange(...e); out(f); civ(f) }      // the wire gives the echo first
            case .ft817: while buf.count >= 5 { let f = Array(buf[..<5]); buf.removeSubrange(..<5); old(f) }
            case .rigctld: while let e = buf.firstIndex(of: 10) { let l = String(decoding: buf[..<e], as: UTF8.self); buf.removeSubrange(...e); net(l) }
            default: while let e = buf.firstIndex(of: 0x3B) { let l = String(decoding: buf[..<e], as: UTF8.self); buf.removeSubrange(...e); ascii(l) } }
        }
    }
    private func bcd(_ v: Int, _ n: Int) -> [UInt8] { var v = v; return (0..<n).map { _ in defer { v /= 100 }; return UInt8(v / 10 % 10) << 4 | UInt8(v % 10) } }
    private func unbcd(_ b: ArraySlice<UInt8>) -> Int { b.reversed().reduce(0) { $0 * 100 + Int($1 >> 4) * 10 + Int($1 & 15) } }
    private func civ(_ f: [UInt8]) {
        guard f.count > 5, f[2] == 0x94 else { return }; let c = Array(f[4..<(f.count - 1)]), head: [UInt8] = [0xFE, 0xFE, 0xE0, 0x94]
        func say(_ b: [UInt8]) { out(head + b + [0xFD]) }
        switch (c[0], c.count) {
        case (3, 1): say([3] + bcd(hz, 5)); case (4, 1): say([4, UInt8(mode), 1])
        case (5, 6): hz = unbcd(c[1...]); say([0xFB]); case (6, 2), (6, 3): mode = Int(c[1]); say([0xFB])
        case (0x25, 2): say(c + bcd(c[1] == 0 ? hz : 7_000_000, 5)); case (0x25, 7): if c[1] == 0 { hz = unbcd(c[2...]) }; say([0xFB])
        case (0x26, 2): say(c + [UInt8(mode), 0, 1])
        case (0x14, 2): say(c + [1, 0x28]); case (0x0F, 1): say([0x0F, 0]); case (0x1A, _), (0x07, _), (0x21, _): say([0xFB])
        case (0x1C, 2): say([0x1C, 0, 0]); case (0x1C, _), (0x17, _): lock.withLock { _keyed += 1 }; say([0xFB])
        default: say([0xFA]) }
    }
    private func old(_ f: [UInt8]) {
        switch f[4] {
        case 1: hz = unbcd(ArraySlice(f[..<4].reversed())) * 10; out([0]); case 7: mode = [0: 0, 1: 1, 2: 3, 4: 2, 8: 5][Int(f[0])] ?? 4; out([0])
        case 3: out(Array(bcd(hz / 10, 4).reversed()) + [[0, 1, 4, 2, 0x0A, 8][mode]]); case 0xF7: out([0xA0]); case 8: lock.withLock { _keyed += 1 }; out([0]); default: out([0]) }
    }
    private func ascii(_ l: String) {
        let ya = kind == .yaesu || kind == .yaesu8, digits = kind == .yaesu ? 9 : 8, m = [1, 2, 5, 3, 6, 4][mode]
        switch l.prefix(2) {
        case "IF" where l.count == 2: out(ya ? "IF001" + String(format: "%0\(digits)d", hz) + "+000000\(m)00000;" : "IF" + String(format: "%011d", hz) + "00000+0000000000\(m)" + "0000000;")
        case "FA" where l.count == 2: out("FA" + String(format: "%0\(ya ? digits : 11)d;", hz)); case "FA": if l.count == (ya ? digits : 11) + 2 { hz = Int(l.dropFirst(2)) ?? 0 } else { out("?;") }
        case "FB" where l.count == 2: out("FB" + String(format: "%0\(ya ? digits : 11)d;", 7_000_000))
        case "TX" where l.count == 2 && ya: out("TX0;")      // Yaesu: a question; for Kenwood it transmits
        case "MD": let c = Int(l.last.map(String.init) ?? "") ?? 0; mode = [1: 0, 2: 1, 5: 2, 3: 3, 6: 4, 4: 5][c] ?? 1; if ya, !l.hasPrefix("MD0") { out("?;") }
        case "DT" where kind == .elecraft: out("DT0;")
        case "TX": lock.withLock { _keyed += 1 }; default: out("?;") }
    }
    private func net(_ l: String) {
        let w = l.split(separator: " ").map(String.init), names = ["LSB", "USB", "AM", "CW", "RTTY", "FM"]
        switch w.first {
        case "f": out("\(hz)\n"); case "m": out("\(names[mode])\n2400\n"); case "F": hz = Int(Double(w[1]) ?? 0); out("RPRT 0\n")
        case "M": if let k = names.firstIndex(of: w[1]) { mode = k; out("RPRT 0\n") } else { out("RPRT -1\n") }; case "T": lock.withLock { _keyed += 1 }; out("RPRT 0\n"); default: out("RPRT -4\n") }
    }
}

enum RigBench {
    /// `--rig [FOLDER]`: every kind of radio read and tuned; with a folder of OmniRig files, also those that speak to a radio imitated here, and every file is loaded.
    static func run(_ folder: String?) -> Bool {
        var fine = true
        func check(_ name: String, _ m: RigModel, _ f: FakeRig) {
            var s = RigSetup(); s.port = f.path; s.host = f.path; let l = RigLink(), lock = NSLock(); var last = RigReading(), state = RigLink.State.off, bad: [String] = []
            l.onReading = { r in lock.withLock { last = r } }; l.onState = { x in lock.withLock { state = x } }
            func until(_ what: String, _ t: Double = 4, _ ok: (RigReading, RigLink.State) -> Bool) { let e = Date() + t; while Date() < e { if lock.withLock({ ok(last, state) }) { return }; Thread.sleep(forTimeInterval: 0.02) }; bad.append("\(what): \(lock.withLock { "\(last.hz) \(last.name) \(state)" })") }
            l.start(m, s); until("first reading") { $1 == .on && $0.hz == 14_074_000 && $0.mode == .usb }
            f.hz = 7_030_120; f.mode = 3; until("dial turned") { r, _ in r.hz == 7_030_120 && r.mode == .cw }
            l.tune(hz: 3_573_000, mode: .usb); until("tuned") { r, _ in r.hz == 3_573_000 && r.mode == .usb }; if f.hz != 3_573_000 || f.mode != 1 { bad.append("the radio is at \(f.hz) \(f.mode)") }
            if f.kind != .ft817 || !name.contains("ini") { f.mode = 4; until("RTTY") { r, _ in r.name.contains("RTTY") || r.name.contains("DIG") || r.name == "DATA" || r.name == "?" }; f.mode = 1 }
            for k in 1...20 { l.tune(hz: 3_573_000 + k * 1000, mode: nil); Thread.sleep(forTimeInterval: 0.01) }; until("twenty steps") { r, _ in r.hz == 3_593_000 }
            f.dead = true; until("switched off", 7) { if case .failed = $1 { return true }; return false }; f.dead = false; until("back on", 5) { $1 == .on }
            l.stop(); if f.keyed > 0 { bad.append("it would have transmitted") }
            if !bad.isEmpty { fine = false }; lock.withLock { print("\(name.padding(toLength: 26, withPad: " ", startingAt: 0)) \(bad.isEmpty ? "ok" : bad.joined(separator: " | "))") }
        }
        func built(_ n: String) -> RigModel { RigModel.built.first { $0.name == n }! }
        var jobs: [(String, RigModel, FakeRig.Kind)] = [("IC-7300", built("IC-7300"), .icom), ("TS-2000", built("TS-2000"), .kenwood), ("Elecraft K3", built("Elecraft K3"), .elecraft), ("FT-991", built("FT-991"), .yaesu), ("FT-950", built("FT-950"), .yaesu8), ("FT-817", built("FT-817"), .ft817), ("rigctld", .net, .rigctld)]
        if let folder {
            var good = 0, bad: [String] = [], part: [String] = []
            for f in ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted() where f.lowercased().hasSuffix(".ini") {
                do { let o = try OmniRigFile(URL(fileURLWithPath: folder + "/" + f)); good += 1; if !o.faults.isEmpty || !o.canTune { part.append("\(f): \(o.canTune ? "" : "read only ")\(o.faults.joined(separator: "; "))") } } catch { bad.append("\(f): \(error)") }
            }
            print("OmniRig files: \(good) read, \(bad.count) refused"); for x in bad + part { print("   " + x) }
            for (f, k) in [("IC-7300", FakeRig.Kind.icom), ("TS-2000", .kenwood), ("Kenwood", .kenwood), ("FT-991", .yaesu), ("FT-950", .yaesu8), ("FT-817", .ft817)] where FileManager.default.fileExists(atPath: "\(folder)/\(f).ini") { jobs.append((f + ".ini", RigModel(name: f, family: .file(URL(fileURLWithPath: "\(folder)/\(f).ini")), baud: 9600), k)) }
        }
        DispatchQueue.concurrentPerform(iterations: jobs.count) { let (n, m, k) = jobs[$0]; check(n, m, FakeRig(k)) }
        return fine
    }
    /// `--fakerig KIND SECONDS`: one that stays there for a test copy of the app; it prints its port and what happens to it, and after 12 s somebody turns the dial.
    static func stay(_ k: String, _ t: Double) {
        guard let kind = FakeRig.Kind(rawValue: k) else { print(FakeRig.Kind.allCases.map(\.rawValue)); return }
        let f = FakeRig(kind); print(f.path); fflush(stdout); var last = "", began = Date(), turned = false
        while Date().timeIntervalSince(began) < t { let s = "\(f.hz) \(["LSB", "USB", "AM", "CW", "RTTY", "FM"][f.mode])"; if s != last { last = s; print(String(format: "%4.1f s ", Date().timeIntervalSince(began)) + s); fflush(stdout) }; if !turned, Date().timeIntervalSince(began) > 12 { turned = true; f.hz = 7_074_000 }; Thread.sleep(forTimeInterval: 0.05) }
        print("transmit commands: \(f.keyed)")
    }
}
#endif
