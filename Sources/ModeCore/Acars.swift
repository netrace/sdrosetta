import Foundation

/// ACARS: short messages between aircraft and ground on the VHF air band (131.725, 131.525, 131.550 MHz…), AM with 1200 and 2400 Hz tones.
/// The low tone means "this bit differs from the one before".
final class AcarsDecoder {
    private var stretch = Stretch(from: 2 * FS), turn = 0; private let fm = FmDiscriminator(rate: 24000, half: 1700), finder: SyncFinder; private var id = 24_000_000, out: [Reading] = [], now = 0.0
    private static func bits(_ b: UInt8) -> [UInt8] { (0..<8).map { b >> $0 & 1 } }
    init() {
        let head = [0xAB, 0x2A, 0x16, 0x16, 0x01].flatMap { Self.bits($0) }; var was: UInt8 = 1
        finder = SyncFinder(sps: 10, words: [.init(name: "ACARS", levels: head.map { b in defer { was = b }; return b == was ? 1 : -1 }, limit: 0.8, before: 0, after: 40 + 8 * 60)])
    }
    func push(_ x: [Float], now: Double) -> [Reading] {
        self.now = now; out = []
        let y = stretch.push(x); var i = y, q = y
        for k in y.indices { let a = 2 * Float.pi * 1800 * Float((turn + k) % 24000) / 24000; i[k] = y[k] * cos(a); q[k] = -y[k] * sin(a) }
        turn = (turn + y.count) % 24000
        finder.push(fm.push(i, q)) { self.read($0) }; return out
    }
    private var held: [SyncFinder.Hit] = []
    private func read(_ h: SyncFinder.Hit) {
        var was: UInt8 = 0, b: [UInt8] = []      // SOH ends with a zero
        for n in 0..<238 {
            var c: UInt8 = 0
            for k in 0..<8 { let v = finder.level(h, 40 + 8 * n + k); if v == 0 { return }; let bit = v > 0 ? was : 1 - was; was = bit; c |= bit << k }
            b.append(c); let e = b.count - 3
            if e >= 12, b[e] == 0x83 || b[e] == 0x97 { if Self.crc(b) == 0 { emit(Array(b[..<e]), more: b[e] == 0x97, at: h); return } }
        }
    }
    static func crc(_ d: [UInt8]) -> UInt16 { d.reduce(0) { c, b in (0..<8).reduce(c ^ UInt16(b)) { r, _ in r & 1 == 1 ? r >> 1 ^ 0x8408 : r >> 1 } } }
    private func emit(_ b: [UInt8], more: Bool, at h: SyncFinder.Hit) {
        let c = b.map { $0 & 0x7F }; func s(_ r: Range<Int>) -> String { String(decoding: c[r.clamped(to: 0..<c.count)].map { $0 < 32 ? 32 : $0 }, as: UTF8.self) }
        let plane = s(1..<8).trimmingCharacters(in: CharacterSet(charactersIn: ". ")), label = c.count > 10 && c[10] == 0x7F ? "_d" : s(9..<11), block = c.count > 11 ? c[11] : 0
        var text = c.count > 13 ? s(13..<c.count) : "", flight = ""
        // from the aircraft: number of the message and flight before the text
        if (48...57).contains(block), text.count >= 10 { flight = String(text.dropFirst(4).prefix(6)); text = String(text.dropFirst(10)) }
        text = text.split(separator: " ").joined(separator: " "); id += 1
        let bits = [plane, flight.trimmingCharacters(in: .whitespaces), label] + (text.isEmpty ? [] : [text + (more ? " …" : "")])
        out.append(Reading(id: id, mode: "ACARS", start: now, freq: 1800, snr: nil, text: bits.filter { !$0.isEmpty }.joined(separator: " · "), from: nil, to: nil, grid: nil))
    }
}
