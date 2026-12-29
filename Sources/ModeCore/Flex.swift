import Foundation

/// FLEX pagers: frames of 1.875 s at 1600, 3200 or 6400 bit/s, with two or four frequencies.
/// The first 0.115 s are always at 1600 baud and say how the rest is made.
final class Flex {
    let out = DigitalVoice.Out(); private let finder: SyncFinder, shape = Fir([Float](repeating: 1 / 12, count: 12)); private var serial = 0, group: [Int: [Int]] = [:], parts: [Int: String] = [:]
    static let marker: UInt32 = 0xA6C6_AAAA, kinds: [(code: UInt16, baud: Int, levels: Int)] = [(0x870C, 1600, 2), (0xB068, 1600, 4), (0x7B18, 3200, 2), (0xDEA0, 3200, 4), (0x4C7C, 3200, 4)]
    init() {
        // in the synchronisation a one is the low frequency, in the data the high one
        let l = (0..<32).map { Self.marker >> (31 - $0) & 1 == 1 ? Float(-1) : 1 }
        finder = SyncFinder(sps: 30, words: [.init(name: "FLEX", levels: l, limit: 0.85, before: 16, after: 32 + 16 + 48 + 40 + 2816 + 2)])
    }
    func push(_ hz: [Float]) { finder.push(shape.push(hz)) { self.frame($0) } }
    /// Level at `d` samples from the middle of the first bit of the marker: at 1600 baud two readings make the wider average.
    private func level(_ h: SyncFinder.Hit, _ d: Double, _ slow: Bool) -> Float { slow ? (finder.level(h, at: d - 6) + finder.level(h, at: d + 6)) / 2 : finder.level(h, at: d) }
    /// 32 bits as they arrive, the first in the lowest place → 21 bits of data, corrected.
    static func word(_ w: UInt32) -> UInt32? { var r: UInt32 = 0; for i in 0..<32 where w >> UInt32(i) & 1 == 1 { r |= 1 << UInt32(31 - i) }; return Pocsag.repair(r).map { v in (0..<21).reduce(UInt32(0)) { $0 | (v >> UInt32(31 - $1) & 1) << UInt32($1) } } }
    private func frame(_ h: SyncFinder.Hit) {
        func slow(_ k: Int) -> Bool { level(h, Double(k) * 30, true) > 0 }
        let a = (0..<16).reduce(UInt16(0)) { $0 << 1 | (slow($1 - 16) ? 0 : 1) }, c = (0..<16).reduce(UInt16(0)) { $0 << 1 | (slow($1 + 32) ? 0 : 1) }
        guard (a ^ ~c).nonzeroBitCount < 4, let k = Self.kinds.first(where: { ($0.code ^ a).nonzeroBitCount < 4 }) else { return }
        guard let f = Self.word((0..<32).reduce(UInt32(0)) { $0 | (slow(64 + $1) ? 1 : 0) << UInt32($1) }) else { return }
        // the sum of the groups of four bits is fifteen
        guard (stride(from: 0, to: 20, by: 4).reduce(0) { $0 + (f >> UInt32($1) & 15) } + (f >> 20 & 1)) & 15 == 15 else { return }
        out.beat?("FLEX")
        let cycle = Int(f >> 4 & 15), number = Int(f >> 8 & 127), n = k.baud == 1600 ? 1 : 2
        var phases = [[UInt32]](repeating: [UInt32](repeating: 0, count: 88), count: 4); let start = Double(96 + 40) * 30 - 15, step = 30 / Double(n)
        for s in 0..<(2816 * n) {
            let v = level(h, start + (Double(s) + 0.5) * step, n == 1), i = s / n, w = (i >> 5 & ~7) | (i & 7), bit = UInt32(i >> 3 & 31), p = s % n * 2
            if v > 0 { phases[p][w] |= 1 << bit }; if k.levels == 4, abs(v) < 0.667 { phases[p + 1][w] |= 1 << bit }
        }
        for p in 0..<4 where p % 2 < k.levels / 2 && p / 2 < n { read(phases[p].map(Self.word), phase: ["A", "B", "C", "D"][p], bits: k.baud * k.levels / 2, at: String(format: "%d.%03d", cycle, number), frame: cycle * 128 + number) }
    }
    private static let digits = Array("0123456789*U -)(")
    func read(_ w: [UInt32?], phase: String, bits: Int, at: String, frame: Int) {
        guard let head = w[0], head != 0, head != 0x1FFFFF else { return }
        let v = Int(head >> 10 & 63), a = Int(head >> 8 & 3) + 1; guard v > a, 2 * v - a <= 88 else { return }
        var i = a
        while i < v {
            let j = v + i - a; defer { i += 1 }
            guard let who = w[i], let vec = w[j], who != 0, who != 0x1FFFFF else { continue }
            let long = who < 0x8001 || who > 0x1E0000 && who < 0x1F0001 || who > 0x1F7FFE
            if long { i += 1 }                                  // two words of address, two of vector
            let cap = long ? nil : Int(who) - 0x8000, kind = Int(vec >> 4 & 7), first = Int(vec >> 7 & 127), len = Int(vec >> 14 & 127)
            if kind == 1, let cap { let g = Int(vec >> 17 & 15); group[g, default: []].append(cap); if group[g]!.count > 200 { group[g]!.removeFirst() }; continue }
            var text = "", note = ""
            switch kind {
            case 5, 0:
                guard len > 0, first > 0, first + len <= 88 else { continue }
                var words = Array(w[first..<(first + len)]); let top: UInt32?
                if long { guard j + 1 < 88 else { continue }; top = w[j + 1]; words.removeLast() } else { top = words.removeFirst() }
                guard let top else { continue }; let piece = top >> 11 & 3, more = top >> 10 & 1 == 1
                var s: [UInt8] = []; for (n, x) in words.enumerated() { for k in 0..<3 where n > 0 || k > 0 || piece != 3 { s.append(x.map { UInt8($0 >> UInt32(7 * k) & 127) } ?? 0xFF) } }
                text = Self.clean(s.filter { $0 != 3 }); let key = (cap ?? Int(who)) << 6 | Int(top >> 13 & 63)
                if piece != 3 || more { text = (parts[key] ?? (piece == 3 ? "" : "… ")) + text; parts[key] = more ? text : nil; if parts.count > 200 { parts = [:] }; if more { continue } }
                if kind == 0 { note = "messaggio riservato" }
            case 3, 4, 7:
                let last = first + Int(vec >> 14 & 7); guard first > 0, last < 88 else { continue }
                var b: [UInt8] = [], lost = false
                for x in long ? [j + 1 < 88 ? w[j + 1] : nil] + Array(w[first..<max(first, last)]) : Array(w[first...last]) { if x == nil { lost = true }; b += (0..<21).map { UInt8((x ?? 0) >> UInt32($0) & 1) } }
                b.removeFirst(kind == 7 ? 10 : 2); if lost { note = "numero incompleto" }
                text = String(stride(from: 0, to: b.count - 3, by: 4).map { n in (0..<4).reduce(0) { $0 | Int(b[n + $1]) << $1 } }.filter { $0 != 12 }.map { Self.digits[$0] })
            case 2: text = "solo avviso"
            default: text = "messaggio binario"
            }
            var to = cap.map(String.init) ?? "indirizzo lungo"
            if let cap, (2029568...2029583).contains(cap), let all = group.removeValue(forKey: cap - 2029568) { to = all.prefix(12).map(String.init).joined(separator: ", ") + (all.count > 12 ? " +\(all.count - 12)" : "") }
            serial += 1; out.emit?(DigitalCall(mode: "FLEX", key: "flex\(serial)", to: to, text: to + (text.isEmpty ? "" : " · " + text), detail: "\(bits) bit/s · \(phase) \(at)" + (note.isEmpty ? "" : " · " + note), done: true))
        }
    }
    private static func clean(_ s: [UInt8]) -> String { String(decoding: s.map { $0 == 0xFF ? 0xFF : $0 < 32 || $0 == 127 ? 32 : $0 }, as: UTF8.self).split(separator: " ").joined(separator: " ").replacingOccurrences(of: "\u{FFFD}\u{FFFD}\u{FFFD}", with: "…") }
}
