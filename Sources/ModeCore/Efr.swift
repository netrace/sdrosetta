import Foundation

/// Telecomando EFR (DCF49 129,1 kHz, HGA22 135,6, DCF39 139,0): FSK a 200 baud, scarto 340 Hz, caratteri 8E1 in trame FT1.2 (68 L L 68 … somma 16).
/// Fra una trama e l'altra resta la nota di riposo, che il filtro delle portanti toglierebbe: si ascolta l'audio intatto.
final class EfrDecoder {
    struct Frame: Equatable { var start: Double, freq: Double, bytes: [UInt8] }      // `bytes`: da C all'ultimo dato
    private var told: [Frame] = [], count = 0, last: (f: Double, at: Double)?

    /// `x`: gli ultimi 10 s, che finiscono a `now`.
    func push(_ x: [Float], _ psd: Psd, now: Double) -> (hits: [Hit], reads: [Reading]) {
        guard x.count > 20000 else { return ([], []) }
        var out: [Reading] = [], hits: [Hit] = [], used: [Double] = []
        let from = now - Double(x.count) / FS
        for k in (psd.bin(250)..<psd.bin(3300)).filter({ psd.p[$0] > 40 * psd.floor[$0] && psd.p[$0] >= psd.p[$0 - 1] && psd.p[$0] > psd.p[$0 + 1] }).sorted(by: { psd.p[$0] > psd.p[$1] }).prefix(6) where used.count < 4 {
            let f = Double(k) * psd.hz; if used.contains(where: { abs($0 - f) < 60 }) { continue }
            for sh in [340.0, -340] {
                let g = f + sh; guard g > 200, g < 3400, psd.avg(g - 40, g + 40) > 3 * Double(psd.floor[psd.bin(g)]), psd.avg(g - 40, g + 40) > 2 * psd.avg(f + 2 * sh - 40, f + 2 * sh + 40) else { continue }
                used.append(f)
                for var m in Self.frames(x, mark: f, space: g) {
                    m.start += from
                    if told.contains(where: { $0.bytes == m.bytes && abs($0.start - m.start) < 0.3 }) { continue }
                    told.append(m); last = (m.freq, now); count += 1
                    let (t, d) = Self.text(m.bytes), s = psd.snr(min(f, g) - 200, max(f, g) + 200)
                    var r = Reading(id: 32_000_000 + count, mode: "EFR", start: m.start, freq: m.freq, snr: s.isFinite ? Int(s.rounded()) : nil, text: t, from: nil, to: nil, grid: nil); r.detail = d
                    out.append(r)
                }
            }
        }
        told.removeAll { $0.start < now - 30 }
        // fra due trame passano anche decine di secondi: finché resta la nota di riposo il modo è quello
        if let l = last, now - l.at < 60, psd.avg(l.f - 175, l.f - 165) > 5 * Double(psd.floor[psd.bin(l.f - 170)]) || psd.avg(l.f + 165, l.f + 175) > 5 * Double(psd.floor[psd.bin(l.f + 170)]) {
            var h = Hit(mode: "EFR", lo: l.f - 270, hi: l.f + 270, certainty: .verified, score: 2, detail: "telecomando di rete, somma di controllo corretta"); h.snr = psd.snr(h.lo, h.hi); hits.append(h)
        }
        return (hits, out)
    }

    static func frames(_ x: [Float], mark: Double, space: Double) -> [Frame] {
        // la riga dello spettro è larga 4 Hz: basta per un filtro di 5 ms
        let step = 5, bit = 8.0, w = [Float](repeating: 1 / 40, count: 40), a = baseband(x, mark, w, step: step), b = baseband(x, space, w, step: step), n = min(a.count, b.count)
        let d: [Float] = (0..<n).map { let p = a[$0].mag, q = b[$0].mag; return (p - q) / max(p + q, 1e-12) }
        /// Un carattere col bit di partenza in `t`; `ok`: parità giusta. Un bit solo incerto si rovescia se la parità lo chiede.
        func char(_ t: Double) -> (v: UInt8, ok: Bool, weak: Float)? {
            func at(_ k: Double) -> Float { let i = Int((t + (k + 0.5) * bit).rounded()); return i < n ? d[i] : 0 }
            guard at(0) < 0, at(10) > 0 else { return nil }
            var v = 0, one = 0, weak: (Float, Int) = (9, 0)
            for k in 0..<9 { let s = at(Double(k + 1)); if s > 0 { one += 1; if k < 8 { v |= 1 << k } }; if abs(s) < weak.0 { weak = (abs(s), k) } }
            if one & 1 == 0 { return (UInt8(v), true, weak.0) }
            if weak.1 < 8 { v ^= 1 << weak.1 }
            return (UInt8(v), false, weak.0)
        }
        /// Inizio del bit di partenza vicino a `t`.
        func edge(_ t: Double, _ span: Double) -> Double? {
            var i = max(1, Int(t - 0.4 * bit)); let e = min(n - 1, Int(t + span))
            while i < e { if d[i - 1] > 0, d[i] <= 0 { return Double(i) - 0.5 }; i += 1 }
            return nil
        }
        var out: [Frame] = [], i = 1
        while i < n - 60 {
            guard d[i - 1] > 0, d[i] <= 0, let c = char(Double(i) - 0.5), c.v == 0x68 else { i += 1; continue }
            var t = Double(i) - 0.5, v: [UInt8] = [c.v], bad = c.ok ? 0 : 1, need = 4
            while v.count < need {
                // i caratteri si seguono senza pause, o quasi
                guard let e = edge(t + 11 * bit, 3 * bit), let c = char(e) else { break }
                t = e; v.append(c.v); if !c.ok { bad += 1 }
                if v.count == 4 { guard v[1] == v[2], v[3] == 0x68, v[1] >= 3 else { break }; need = Int(v[1]) + 6 }
            }
            guard need > 4, v.count == need, v[need - 1] == 0x16, bad <= 1 + need / 12 else { i += 1; continue }
            let body = Array(v[4..<need - 2]); guard body.reduce(UInt8(0), &+) == v[need - 2] else { i += 1; continue }
            out.append(Frame(start: (Double(i) * 5 + 20) / FS, freq: (mark + space) / 2, bytes: body)); i = Int(t + 10 * bit)
        }
        return out
    }

    /// Trame dell'ora: controllo 7, indirizzo 0, poi sette byte come nella IEC 60870 (CP56Time2a). Le altre si mostrano in esadecimale: il significato dipende da chi le manda.
    static func text(_ b: [UInt8]) -> (String, String) {
        func hex(_ b: ArraySlice<UInt8>) -> String { b.map { String(format: "%02X", $0) }.joined(separator: " ") }
        if b.count == 10, b[0] & 15 == 7, b[1] == 0, b[2] == 0 {
            let ms = Int(b[3]) | Int(b[4]) << 8, mi = Int(b[5] & 63), h = Int(b[6] & 31), d = Int(b[7] & 31), w = Int(b[7] >> 5), mo = Int(b[8] & 15), y = 2000 + Int(b[9] & 127)
            if ms < 60000, mi < 60, h < 24, (1...12).contains(mo), d > 0, d <= Civil.month(y, mo), w == 0 || w == Civil(y, mo, d, h, mi).week {
                let s = b[6] & 128 != 0
                return (String(format: "%04d-%02d-%02d %02d:%02d:%02d ", y, mo, d, h, mi, ms / 1000) + (s ? "CEST" : "CET"), "ora trasmessa, " + (s ? "ora legale" : "ora solare"))
            }
        }
        guard b.count > 2 else { return ("C=" + hex(b[...]), "telegramma") }
        // testo in chiaro, se c'è
        let data = b[3...], plain = data.count > 3 && data.allSatisfy { $0 >= 32 && $0 < 127 }
        return (String(format: "C=%02X A=%02X CI=%02X", b[0], b[1], b[2]) + (data.isEmpty ? "" : " [" + hex(data) + "]") + (plain ? " «" + String(decoding: data, as: UTF8.self) + "»" : ""), "telegramma, indirizzo \(b[1])")
    }
    /// Bit di una trama, per le prove.
    static func encode(_ body: [UInt8]) -> [Bool] {
        let l = UInt8(body.count), v = [0x68, l, l, 0x68] + body + [body.reduce(0, &+), 0x16]
        return v.flatMap { c in [false] + (0..<8).map { c >> UInt8($0) & 1 == 1 } + [c.nonzeroBitCount & 1 == 1, true] }
    }
}
