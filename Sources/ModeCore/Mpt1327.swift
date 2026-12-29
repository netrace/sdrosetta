import Foundation

/// MPT1327: the control channel of analogue trunked networks. 1200 bit/s inside FM audio, 1200 Hz for a one and 1800 Hz for a zero.
final class Mpt1327 {
    private var stretch = Stretch(from: 2 * FS), turn = 0, id = 27_000_000, out: [Reading] = [], now = 0.0, rows: [String: (id: Int, at: Double, text: String)] = [:], sys = ""
    private let fm = FmDiscriminator(rate: 24000, half: 1000), shape = Fir([Float](repeating: 1 / 14, count: 14)), finder: SyncFinder
    init() { finder = SyncFinder(sps: 20, words: [.init(name: "MPT1327", levels: (0..<16).map { 0xC4D7 >> (15 - $0) & 1 == 1 ? -1 : 1 }, limit: 0.85, before: 49, after: 82)]) }
    func push(_ x: [Float], now: Double) -> [Reading] {
        self.now = now; out = []
        let y = stretch.push(x); var i = y, q = y
        for k in y.indices { let a = 2 * Float.pi * 1500 * Float((turn + k) % 24000) / 24000; i[k] = y[k] * cos(a); q[k] = -y[k] * sin(a) }
        turn = (turn + y.count) % 24000
        finder.push(shape.push(fm.push(i, q))) { self.word($0) }; rows = rows.filter { now - $0.value.at < 120 }; return out
    }
    static func check(_ d: UInt64) -> UInt64 {      // 48 bits → the 16 that follow
        var r: UInt64 = 0; for i in stride(from: 47, through: 0, by: -1) { let f = (d >> UInt64(i) ^ r >> 14) & 1; r = r << 1 & 0x7FFF; if f == 1 { r ^= 0x6815 } }
        r ^= 1; return r << 1 | UInt64((d.nonzeroBitCount + r.nonzeroBitCount) & 1)
    }
    private static func who(_ v: Int) -> String { [0: "–", 8101: "PSTN", 8102: "PABX", 8103: "DNI", 8185: "REGI", 8186: "INCI", 8187: "DIVERTI", 8188: "SDMI", 8189: "IPFIXI", 8190: "TSCI", 8191: "ALLI"][v] ?? "\(v)" }
    private func word(_ h: SyncFinder.Hit) {
        // the same word upside down opens the messages on the traffic channels: the bits stay as they are
        let s: Float = h.gain > 0 ? 1 : -1
        func bits(_ a: Int, _ n: Int) -> UInt64 { (0..<n).reduce(UInt64(0)) { $0 << 1 | (finder.level(h, a + $1) * s < 0 ? 1 : 0) } }
        if s > 0 { let c = bits(-48, 48); if c >> 47 == 0, c & 0xFFFF == 0xAAAA, Self.check(c) == 0xC4D7 { let t = String(format: "%04X", Int(c >> 32 & 0x7FFF)); if t != sys { sys = t; say("sys", "SYS " + t, "canale di controllo") } } }
        let d = bits(16, 48); guard Self.check(d) == bits(64, 16), d >> 47 == 1 else { return }
        func f(_ a: Int, _ b: Int) -> Int { Int(d >> UInt64(48 - b)) & (1 << (b - a + 1) - 1) }
        let p = f(2, 8), one = f(9, 21)
        if f(22, 22) == 0 { say("go\(p).\(one)", "\(p)/\(Self.who(f(34, 46))) → \(p)/\(Self.who(one))", "canale \(f(24, 33))" + (f(23, 23) == 1 ? " · dati" : ""), "\(p)/\(f(34, 46))", "\(p)/\(one)"); return }
        guard f(23, 25) == 0 else { return }
        switch f(26, 27) {
        case 1, 2: let two = f(31, 43); if one != 0, two != 0, one < 8185 || two < 8185 { say("ah\(p).\(one).\(two)", "\(p)/\(Self.who(two)) → \(p)/\(Self.who(one))", f(26, 27) == 1 ? "risposta" : "richiesta", "\(p)/\(two)", "\(p)/\(one)") }
        case 0: if sys.isEmpty { say("sys", "canale di controllo", "") }
        case 3 where f(28, 30) == 2: say("clear", "canale \(f(2, 11)) libero", "")
        default: break
        }
    }
    /// The control channel repeats itself all the time: the same line counts once every two minutes.
    private func say(_ key: String, _ text: String, _ detail: String, _ from: String? = nil, _ to: String? = nil) {
        let t = (sys.isEmpty || key == "sys" ? "" : "SYS \(sys) · ") + text + (detail.isEmpty ? "" : " · " + detail)
        if let r = rows[key], r.text == t { rows[key]!.at = now; return }
        id += 1; rows[key] = (id, now, t); out.append(Reading(id: id, mode: "MPT1327", start: now, freq: 1500, snr: nil, text: t, from: nil, to: nil, grid: nil))
    }
}
