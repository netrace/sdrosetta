import Foundation
@testable import ModeCore

/// PACTOR-3 transmitter: each packet of `level` (0 to 5) carries a piece of the text; `kind` 0 = plain characters.
/// `pieces`: what each packet carries, filled up with idle, in place of a text that goes round; nil, the packet is lost. `turns`: packets sent as a break-in (three characters, level 1 short only).
/// `numbers`: the packet counter of each one, if not its place (a repetition has the counter of the one before).
enum GenPactor3 {
    static func make(_ text: String, level: Int, long: Bool, fc: Double = 1500, packets n0: Int = 3, pieces: [String?]? = nil, turns: Set<Int> = [], numbers: [Int]? = nil) -> (x: [Float], sent: String) {
        let packets = pieces?.count ?? n0, ch = Pactor3Reader.sets[level], two = level > 2
        let rows = long ? 320 : 72, n = rows * ch.count * (two ? 2 : 1), keep = Pactor3Reader.kept(level), per = keep.reduce(0) { $0 + ($1.0 ? 1 : 0) + ($1.1 ? 1 : 0) }
        let size = n / per * keep.count / 8 - 1, room = size - 3, src = Array(text.utf8), code = Pactor3Reader.code(level), cycle = long ? 30_000 : 10_000
        var x = [Float](repeating: 0, count: 8000 + cycle * packets + 32_000), sent: [UInt8] = []
        for p in 0..<packets {
            let turn = turns.contains(p), n = turn ? 112 : n, rows = turn ? 56 : rows, room = turn ? 3 : room
            if let pieces, pieces[p] == nil { continue }
            let body = pieces.map { v in Array(v[p]!.utf8.prefix(room)) + [UInt8](repeating: 0x1E, count: max(0, room - v[p]!.utf8.count)) } ?? (0..<room).map { src[(p * room + $0) % src.count] }; sent += body
            var f = body + [UInt8((numbers?[p] ?? p) & 3)]; let c = f.reduce(UInt16(0xFFFF)) { $0 >> 8 ^ Pactor3Reader.crc[Int(($0 ^ UInt16($1)) & 255)] } ^ 0xFFFF; f += [UInt8(c & 255), UInt8(c >> 8)]; precondition(Pactor3Reader.right(f))
            for i in f.indices { let k = Pactor3Reader.crc[i / 2 & 255]; f[i] ^= UInt8(i & 1 == 0 ? k >> 8 : k & 255) }; f.append(0)
            var reg = 0, out: [Int] = []
            for (t, b) in f.flatMap({ v in (0..<8).map { Int(v >> $0 & 1) } }).enumerated() { reg = (reg << 1 | b) & ((1 << code.k) - 1); let k = keep[t % keep.count]; if k.0 { out.append((reg & code.a).nonzeroBitCount & 1) }; if k.1 { out.append((reg & code.b).nonzeroBitCount & 1) } }
            var air = [Int](repeating: 0, count: n); for (k, i) in Pactor3Reader.order(level, n, long).enumerated() { air[i] = out[k] }
            let swap = p & 1 == 1, slow = level < 2, first = slow ? swap : !swap, lead = slow ? (swap ? 1 : -1) : 0, head = Pactor3Reader.steps[(long ? 8 : 0) | (level & 3) << 1 | p & 1]
            for (r, v) in ch.enumerated() {
                let tone = swap && !turn ? Pactor3Reader.swapped[v] : v; var ph = C(re: 1), s = [ph]
                if turn { for k in 0..<24 { ph = ph * (k < 20 && Pactor3Reader.breakIn >> k & 1 == 0 ? Pactor3Reader.step(1, 1) : Pactor3Reader.step(0, 0)); s.append(ph) } } else { for k in 0..<8 { ph = ph * (tone == 12 ? head[first ? 2 * k + 1 : 2 * k] : tone == 5 ? head[first ? 2 * k : 2 * k + 1] : Pactor3Reader.step(k & 1, tone & 1)); s.append(ph) } }
                for q in 0..<rows { let i = q * ch.count + r; ph = ph * (two ? Pactor3Reader.step(air[2 * i], air[2 * i + 1]) : (air[i] == 1) != (level == 0) ? Pactor3Reader.step(0, 0) : Pactor3Reader.step(1, 1)); s.append(ph) }
                s.append(ph)
                let w = 2 * Double.pi * (480 + 120 * Double(tone) + fc - 1500) / 8000, t0 = 8000 + p * cycle + (tone < 9 ? lead * 40 : 0), a = Float(0.3 / Double(ch.count).squareRoot() * 60)
                for (k, z) in s.enumerated() { for (j, g) in Pactor3Reader.pulse.enumerated() { let i = t0 + k * 80 + j - 240, u = w * Double(i); x[i] += a * g * (z.re * Float(cos(u)) - z.im * Float(sin(u))) } }
            }
        }
        return (x, String(decoding: sent, as: UTF8.self))
    }
    static func bench() {
        let msg = "IU2VTP DE IK4MRT QUESTO E UN MESSAGGIO DI PROVA NUMERO 73 CIAO A TUTTI "
        let jobs = (0..<6).flatMap { l in [false, true].map { (l, $0) } }; var rows = [String](repeating: "", count: jobs.count); let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: jobs.count) { k in
            let (l, long) = jobs[k], (x, sent) = make(msg, level: l, long: long, fc: 1487); var row = "livello \(l + 1) \(long ? "lungo" : "corto")"
            let on = x.filter { $0 != 0 }, power = on.reduce(0.0) { $0 + Double($1 * $1) } / Double(on.count)
            for snr in [20.0, 14, 10, 6, 2, -2, -5, -8] {
                let sg = (power * 4000 / 3000 / pow(10, snr / 10)).squareRoot(), d = Pactor3Reader(); var t = ""
                let y = x.map { $0 + Float(sg * (-2 * log(Double.random(in: 1e-12..<1))).squareRoot() * cos(2 * .pi * Double.random(in: 0..<1))) }
                for i in stride(from: 0, to: y.count, by: 20000) { let c = Array(y[i..<min(y.count, i + 20000)]); if let q = d.push(c, now: Double(i + c.count) / 8000).reads.last { t = q.text } }
                row += String(format: "  %3.0f dB %3d%%", snr, Gen110C.alike(t.replacingOccurrences(of: " … ", with: ""), sent) * 100 / sent.count)      // " … ": letters lost, no letter read
            }
            lock.lock(); rows[k] = row; lock.unlock()
        }
        rows.forEach { print($0) }
        let t0 = Date(), hours = 0.5, all = NSLock(); var bad = 0
        DispatchQueue.concurrentPerform(iterations: 6) { _ in
            let d = Pactor3Reader(), e = Mil110CReader(); var g = SystemRandomNumberGenerator(), n = 0, t = 0.0
            for _ in 0..<Int(hours * 3600 / 2.5 / 6) { t += 2.5; let c = (0..<20000).map { _ in 0.1 * Float((-2 * log(Double.random(in: 1e-12..<1, using: &g))).squareRoot() * cos(2 * .pi * Double.random(in: 0..<1, using: &g))) }; n += d.push(c, now: t).hits.count + e.push(c, now: t).hits.filter { $0.certainty == .verified }.count }
            all.lock(); bad += n; all.unlock()
        }
        print("solo rumore, \(Int(hours * 60)) minuti: \(bad) falsi, \(Int(Date().timeIntervalSince(t0))) s")
    }
}
