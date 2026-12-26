import Foundation
import Accelerate

/// HF selective calling (CCIR 493-4): used by relief networks, NGOs and Australian travellers with Codan, Barrett and similar radios.
/// Same characters as DSC, 100 baud and 170 Hz, but addresses of 4 or 6 digits and no check on the whole.
/// Format: the "UN open 6-digit selcall" sheet published by HFLINK. Works continuously: a short call lasts six seconds.
final class SelcallHf {
    struct Call: Equatable { var text = "", from = "", to = "", detail = "", checked = true }

    /// Each character returns 5 places later; even places hold the first copy, odd ones the second.
    /// Here the 12 words that precede the message: 125 and, alternating, the countdown from 109 to 104.
    private static let phasing: [Float] = (0..<6).flatMap { Dsc.words[125] + Dsc.words[109 - $0] }
    private static let hop = 10, bitHop = 8, lowBin = 12, bins = 200, shiftBins = 11      // 512 points: 15.6 Hz per line
    private static let head = 120 * bitHop
    private let spec = Spec(512)
    private var tail: [Float] = [], mags: [Float] = [], first = 0, searched = 0      // `first`: absolute number of the first column in `mags`
    private var origin: Double?, waiting: [(q: Float, at: Int, bin: Int)] = [], told: [(text: String, at: Int)] = [], count = 0
    private(set) var heard = (at: -99.0, freq: 0.0)            // last call read

    func push(_ x: [Float], now: Double) -> [Reading] {
        if origin == nil { origin = now - Double(x.count) / FS }
        tail += x
        let n = (tail.count - 80) / Self.hop; guard n > 0 else { return [] }
        mags.reserveCapacity(mags.count + n * Self.bins)
        tail.withUnsafeBufferPointer { p in
            for i in 0..<n { mags.append(contentsOf: spec.power(p.baseAddress! + i * Self.hop, 80)[Self.lowBin..<Self.lowBin + Self.bins].lazy.map { $0.squareRoot() }) }
        }
        tail.removeFirst(n * Self.hop)
        search()
        var out: [Reading] = []
        let have = first + mags.count / Self.bins
        waiting.removeAll { w in
            // neighbouring words look alike: before trusting a lock, wait in case a better one arrives
            guard searched > w.at + 900 else { return false }
            switch read(w, have) {
            case nil: return have - w.at < 1200 * Self.bitHop       // the message continues, but not forever
                ? false : true
            case .some(nil): return true
            case .some(.some(let c)):
                guard !told.contains(where: { $0.text == c.0.text && abs($0.at - w.at) < 100 * Self.bitHop }) else { return true }
                told.append((c.0.text, w.at)); if told.count > 20 { told.removeFirst() }
                let t = origin! + Double(w.at * Self.hop) / FS, f = (Double(w.bin + Self.lowBin) + Double(Self.shiftBins) / 2) * spec.hz
                var r = Reading(id: 8_100_000 + count, mode: "Selcall HF", start: t, freq: f, snr: c.1, text: c.0.text, from: c.0.from, to: c.0.to, grid: nil)
                r.detail = c.0.detail; r.checked = c.0.checked; count += 1; heard = (now, f); out.append(r); return true
            }
        }
        // the last seconds are enough, plus what the pending messages need
        let keep = min(searched, waiting.map(\.at).min() ?? Int.max) - 8
        if keep > first { mags.removeFirst((keep - first) * Self.bins); first = keep }
        return out
    }

    private func search() {
        let end = first + mags.count / Self.bins - Self.head; guard end > searched else { return }
        let os = Self.bitHop, B = Self.bins, per = (end - searched + os - 1) / os, len = per + 120
        var d = [Float](repeating: 0, count: len), q = [Float](repeating: 0, count: per)
        for ph in 0..<os { for c in 0..<(B - Self.shiftBins) {
            var used = 0
            mags.withUnsafeBufferPointer { m in
                var k = (searched + ph - first) * B + c
                while used < len, k + Self.shiftBins < m.count { let a = m[k + Self.shiftBins], b = m[k]; d[used] = (a - b) / max(a + b, 1e-12); used += 1; k += os * B }
            }
            let m = min(per, used - 119); guard m > 0 else { continue }
            vDSP_conv(d, 1, Self.phasing, 1, &q, 1, vDSP_Length(m), 120)
            for i in 0..<m where abs(q[i]) > 0.4 * 120 { offer((q[i] / 120, searched + ph + i * os, c)) }
        } }
        searched = end
    }
    private func offer(_ w: (q: Float, at: Int, bin: Int)) {
        let near = waiting.indices.filter { abs(waiting[$0].at - w.at) < 900 && abs(waiting[$0].bin - w.bin) < 8 }
        if near.contains(where: { abs(waiting[$0].q) >= abs(w.q) }) { return }
        for i in near.reversed() { waiting.remove(at: i) }
        if waiting.count < 12 { waiting.append(w) }
    }

    private static let ends = [117, 119, 122, 127]
    /// nil: a piece is still missing; .some(nil): it is not a call.
    private func read(_ w: (q: Float, at: Int, bin: Int), _ have: Int) -> (Call, Int)?? {
        let pol: Float = w.q > 0 ? 1 : -1
        func word(_ i: Int) -> [Float]? {
            let a = w.at + i * 10 * Self.bitHop; guard a + 9 * Self.bitHop < have else { return nil }
            // weighted by strength: of two copies the one that arrived outside the fade counts more
            var v = [Float](repeating: 0, count: 10), e: Float = 1e-12
            for j in 0..<10 { let k = (a + j * Self.bitHop - first) * Self.bins + w.bin; let p = mags[k], q = mags[k + Self.shiftBins]; v[j] = pol * (q - p) / max(p + q, 1e-12); e += p + q }
            return v + [e * e]
        }
        func sum(_ l: [Float]...) -> [Float] {
            let e = l.reduce(0) { $0 + $1[10] } / Float(l.count)
            return (0..<10).map { j in l.reduce(0) { $0 + $1[j] * $1[10] } / e }
        }
        func best(_ v: [Float]) -> (v: Int, margin: Float) {
            var top: (Float, Int) = (-99, 0), second: Float = -99
            for k in 0..<128 { var q: Float = 0; for j in 0..<10 { q += v[j] * Dsc.words[k][j] }; if q > top.0 { second = top.0; top = (q, k) } else if q > second { second = q } }
            return (top.1, top.0 - second)
        }
        /// The two copies, each read on its own, are valid and different characters.
        func clash(_ a: [Float], _ b: [Float]) -> Bool { let x = best(sum(a)), y = best(sum(b)); return x.v != y.v && min(x.margin, y.margin) > 1.6 && max(a[10], b[10]) < 9 * min(a[10], b[10]) }
        var msg: [Int] = [], margin: [Float] = [], doubt = false
        for i in 0..<52 {
            // the end is three identical characters: only one copy of the second and third arrives
            guard let a = word(12 + 2 * i), let b = word(17 + 2 * i), let c = word(14 + 2 * i), let d = word(16 + 2 * i) else { return nil }
            let s = best(sum(a, b))
            if i >= 6, Self.ends.contains(s.v), best(sum(c, d)).v == s.v {
                // end detector: the last copy must look like it too
                let last = best(sum(a, b, c, d))
                guard last.v == s.v else { return .some(nil) }
                if Tune.on { Tune.note("selcall \(msg) fine \(s.v) margine \(margin.min() ?? 0) aggancio \(w.q)") }
                guard var k = Self.parse(msg, end: s.v), margin.filter({ $0 < 1.2 }).count * 8 <= msg.count, let low = margin.min(), low > 0.5 else { return .some(nil) }
                if low < 2 || doubt { k.checked = false }
                return .some((k, snr(w, 24 + 2 * i)))
            }
            if clash(a, b) { doubt = true }
            msg.append(s.v); margin.append(s.margin)
            if i == 4, !Self.opening(msg) { return .some(nil) }
        }
        return .some(nil)
    }
    private func snr(_ w: (q: Float, at: Int, bin: Int), _ words: Int) -> Int {
        var hi = 0.0, lo = 1e-20
        for i in 0..<words * 10 { let k = (w.at + i * Self.bitHop - first) * Self.bins + w.bin; guard k + Self.shiftBins < mags.count else { break }; let a = Double(mags[k]), b = Double(mags[k + Self.shiftBins]); hi += max(a * a, b * b); lo += min(a * a, b * b) }
        return Int((10 * log10(max(0.05, hi / lo - 1) * 100 / 2500)).rounded())
    }

    // MARK: meaning

    private static let formats: Set<Int> = [120, 123, 125, 126], categories = [100: "", 106: "servizio", 108: "sicurezza", 110: "urgenza", 112: "soccorso"]
    /// Specifier, two or three pairs of digits, category.
    private static func opening(_ m: [Int]) -> Bool {
        guard m.count >= 5, formats.contains(m[0]), m[1] < 100, m[2] < 100 else { return false }
        return categories[m[3]] != nil && m[4] < 100 || m[3] < 100 && categories[m[4]] != nil
    }
    private static func digits(_ a: ArraySlice<Int>) -> String { a.map { String(format: "%02d", $0) }.joined() }

    /// `m`: from the specifier to the last character before the closing `end`.
    static func parse(_ m: [Int], end: Int) -> Call? {
        guard opening(m) else { return nil }
        let n = m[3] < 100 ? 3 : 2, to = digits(m[1...n]), rest = Array(m[(n + 2)...]), k = rest.prefix { $0 < 100 }.count
        guard k == 2 || k == 3 else { return nil }
        var c = Call(from: digits(rest[0..<k]), to: to), d = Array(rest[k...])
        // an address all zeros in the final part stands for many
        let whom = to.hasSuffix("000") ? "A tutti (\(to))" : to.hasSuffix("00") ? "Al gruppo \(to)" : "A \(to)"
        var what: String
        switch d.first {
        case nil where end == 119: what = "EMERGENZA"
        case nil where m[0] == 125: what = "prova di canale"
        case nil where end == 117 || end == 127: what = "chiamata"
        case nil: return nil
        case 104 where d.count == 2 && d[1] == 105: what = "fine collegamento"
        case 125 where d == [125, 125]: what = "chiede la posizione"
        case 103 where d == [103, 103]: what = "chiede lo stato della radio"
        case 118: what = "comando di blocco della radio"
        case 102:
            what = "chiamata telefonica"
            if d.count >= 10, d[1] <= 16, d[1] > 2, d[2..<10].allSatisfy({ $0 < 100 }) { what += " al numero " + String(digits(d[2..<10]).prefix(d[1])) }
        case 116:
            d.removeFirst(); while let l = d.last, l == 0 || l == 32 { d.removeLast() }
            let plain = d.count >= 1 && d.allSatisfy { $0 >= 32 && $0 < 127 } && d.filter { $0 == 32 || $0 >= 48 && $0 <= 57 || $0 >= 65 && $0 <= 90 || $0 >= 97 && $0 <= 122 }.count * 4 >= d.count * 3
            what = plain ? "messaggio: " + String(decoding: d.map { UInt8($0) }, as: UTF8.self) : "messaggio in codice"
        case 121 where d.count > 1 && d[1] == 110:
            // Codan variant: digits as in DSC, but the quadrant is not reliable
            what = "posizione"
            let s = digits(d[2...].prefix(7).prefix { $0 < 100 }), v = { (a: Int, b: Int) in Int(s.dropFirst(a).prefix(b))! }
            if s.count == 14, v(1, 2) <= 90, v(3, 2) < 60, v(5, 3) <= 180, v(8, 2) < 60, v(10, 2) < 24, v(12, 2) < 60 {
                what += String(format: " %02d°%02d′ %03d°%02d′ alle %02d:%02d, emisfero non indicato", v(1, 2), v(3, 2), v(5, 3), v(8, 2), v(10, 2), v(12, 2)); c.checked = false
            } else { what += " in codice" }
        case 121, 122:
            guard let p = position(Array(d.dropFirst())) else { return nil }
            what = (d[0] == 122 ? "EMERGENZA, " : "") + p
        default: what = "comando \(d[0]) non noto"; c.checked = false
        }
        c.detail = categories[m[n + 1]]!; if c.detail.isEmpty { c.detail = "chiamata selettiva" }
        if what.hasPrefix("EMERGENZA") { c.detail = "soccorso" }
        c.text = "\(whom) da \(c.from), \(what)"; return c
    }
    /// Status, four latitude pairs, four longitude pairs, check.
    private static func position(_ d: [Int]) -> String? {
        guard d.count >= 10 else { return nil }
        let sum = d[1...8].reduce(0, ^); guard d[9] == sum || d[9] == sum ^ d[0] else { return nil }      // the two versions of the sheet: with or without the status
        if d[0] & 0x30 != 0 { return "posizione non disponibile" }
        guard d[1...8].allSatisfy({ $0 < 100 }) else { return nil }
        let a = Int(digits(d[1...4]))!, o = Int(digits(d[5...8]))!          // degrees, minutes and thousandths
        guard a / 100_000 <= 90, a % 100_000 < 60_000, o / 100_000 <= 180, o % 100_000 < 60_000 else { return nil }
        func show(_ v: Int, _ w: Int) -> String { String(format: "%0\(w)d°%02d,%03d′", v / 100_000, v % 100_000 / 1000, v % 1000) }
        return "posizione \(show(a, 2))\(d[0] & 1 == 1 ? "N" : "S") \(show(o, 3))\(d[0] & 2 == 2 ? "E" : "W")"
    }

    // MARK: writing, for the test signals
    /// `m`: from the specifier to the last character before the closing.
    static func encode(_ m: [Int], end: Int, dots: Int = 200) -> [Bool] {
        let msg = m + [end, end, end], dx = [Int](repeating: 125, count: 6) + msg, rx = [109, 108, 107, 106, 105, 104, m[0], m[0]] + msg
        var b: [Bool] = (0..<dots).map { $0 % 2 == 1 }
        // it closes with the third end character in the upper row and the first in the lower one
        for k in 0..<dx.count { for w in [dx[k], rx[k]] { b += Dsc.words[w].map { $0 > 0 } } }
        return b
    }
}
