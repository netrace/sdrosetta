import Foundation

/// MSK a 100 e 200 baud: stazioni navali VLF (cifrate: ci si ferma al nome) e correzioni DGPS fra 283 e 325 kHz, i cui messaggi RTCM SC-104 si leggono.
/// La prova è nel quadrato del segnale: due righe a distanza esatta di un baud, e niente in mezzo. Nessun'altra modulazione comune le ha.
final class MskDecoder {
    struct Found { var f: Double, baud: Double, b: [C], score: Float }        // `b`: 1000 campioni al secondo, centrati su `f`
    private let spec = Spec(8192)
    private var beacons: [(f: Double, id: Int, station: Int, kinds: Set<Int>, sats: Set<Int>, place: String, text: String, last: Double)] = [], count = 0

    func push(_ x: [Float], _ psd: Psd, now: Double) -> (hits: [Hit], reads: [Reading]) {
        guard x.count >= 72000 else { return ([], []) }
        var hits: [Hit] = [], out: [Reading] = [], c: [(f: Double, baud: Double, r: Double)] = []
        beacons.removeAll { now - $0.last > 120 }
        // gobbe larghe quanto il segnale e staccate da ciò che hanno attorno
        for baud in [200.0, 100] {
            var f = 200 + baud / 2
            while f < 3350 - baud / 2 {
                let a = psd.avg(f - 0.4 * baud, f + 0.4 * baud), side = max(psd.avg(f - 1.4 * baud, f - 0.95 * baud), psd.avg(f + 0.95 * baud, f + 1.4 * baud))
                // riempita davvero: una riga sola non è una gobba
                if a > 2.2 * side, min(psd.avg(f - 0.4 * baud, f - 0.1 * baud), psd.avg(f + 0.1 * baud, f + 0.4 * baud)) > 0.12 * a { c.append((f, baud, a / side)) }
                f += 2 * psd.hz
            }
        }
        var used: [Double] = []
        for k in c.sorted(by: { $0.r > $1.r }) where used.count < 5 && !used.contains(where: { abs($0 - k.f) < 0.35 * k.baud }) {
            if hits.contains(where: { abs($0.center - k.f) < 0.8 * k.baud }) { continue }
            used.append(k.f); guard let m = find(x, k.f, k.baud) else { continue }
            var h = Hit(mode: "MSK \(Int(m.baud))", lo: m.f - 0.6 * m.baud, hi: m.f + 0.6 * m.baud, certainty: .probable, score: 1, detail: "\(Int(m.baud)) baud, usata dalle stazioni navali VLF (cifrate) e dal DGPS"); h.snr = psd.snr(h.lo, h.hi)
            let msgs = Rtcm.read(Self.bits(m)); var i = beacons.firstIndex { abs($0.f - m.f) < 6 }
            if !msgs.isEmpty {
                if i == nil { count += 1; beacons.append((m.f, 34_000_000 + count, -1, [], [], "", "", now)); i = beacons.count - 1 }
                let j = i!; beacons[j].last = now; var note = ""
                for g in msgs { if g.station != beacons[j].station { beacons[j].station = g.station; beacons[j].kinds = []; beacons[j].sats = []; beacons[j].place = "" }; beacons[j].kinds.insert(g.kind); if !g.place.isEmpty { beacons[j].place = g.place }; beacons[j].sats.formUnion(g.sats); if !g.note.isEmpty { note = g.note } }
                let b = beacons[j], t = "stazione \(b.station)" + (b.place.isEmpty ? "" : " a \(b.place)") + ", messaggi RTCM " + b.kinds.sorted().map(String.init).joined(separator: " ") + (b.sats.isEmpty ? "" : ", correzioni per i satelliti " + b.sats.sorted().map(String.init).joined(separator: " ")) + (note.isEmpty ? "" : ": «\(note)»")
                if t != b.text {
                    beacons[j].text = t
                    var r = Reading(id: b.id, mode: "DGPS", start: now, freq: m.f, snr: h.snr.isFinite ? Int(h.snr.rounded()) : nil, text: t, from: nil, to: nil, grid: nil); r.detail = "correzioni GPS per la navigazione, \(Int(m.baud)) baud"; out.append(r)
                }
            }
            if i != nil { h.mode = "DGPS"; h.certainty = .verified; h.score = 2; h.detail = "correzioni GPS, \(Int(m.baud)) baud, parità corretta" }
            hits.append(h)
        }
        return (hits, out)
    }

    func find(_ x: [Float], _ f0: Double, _ baud: Double) -> Found? {
        let w = hann(baud == 200 ? 40 : 80), g = w.reduce(0, +)
        var b = baseband(x, f0, w.map { $0 / g }, step: 8); guard b.count > 8300 else { return nil }
        // il quadrato, portato a 250 Hz per usare la trasformata reale; ai lampi si taglia la testa
        let top = b.map(\.mag2).pct(0.9), y: [Float] = b.suffix(8192).enumerated().map { i, v in
            let s = v * v, k = v.mag2 > 2 * top ? 2 * top / v.mag2 : 1; return k * [s.re, -s.im, -s.re, s.im][i & 3]
        }
        let p = y.withUnsafeBufferPointer { spec.power($0.baseAddress!, 8192, window: hann(8192)) }, hz = 1000.0 / 8192
        let near = Array(p[Int((250 - baud) / hz)..<Int((250 + baud) / hz)]), mid = near.median
        // lontano dal centro si guarda anche oltre i bordi dello spettro: lì non c'è niente
        func peak(_ f: Double) -> Float { let i = Int((f / hz).rounded()); guard i > 0, i + 1 < p.count else { return 0 }; return max(p[i - 1], p[i], p[i + 1]) }
        var best: (Float, Double) = (0, 0)
        for o in stride(from: -0.7 * baud, through: 0.7 * baud, by: hz) { let v = min(peak(250 + o - baud / 2), peak(250 + o + baud / 2)); if v > best.0 { best = (v, o) } }
        let (v, o) = best, c = 250 + o
        // due portanti o un FSK con le righe nude ne hanno una anche in mezzo; un PSK solo quella
        guard v > 20 * mid, v > 3 * peak(c), v > 3 * peak(c - baud), v > 3 * peak(c + baud), v > 3 * peak(c - baud / 4), v > 3 * peak(c + baud / 4) else { return nil }
        // le righe dell'MSK sono ferme come l'orologio che le genera; quelle dei disturbi a pettine ballano
        func thin(_ f: Double) -> Bool { let i = Int((f / hz).rounded()); guard i >= 40, i + 40 < p.count else { return false }; return peak(f) > 8 * (p[i - 40...i - 5].reduce(0, +) + p[i + 5...i + 40].reduce(0, +)) / 72 }
        guard thin(c - baud / 2), thin(c + baud / 2) else { return nil }
        // e sono due sole: un radar a impulsi ne ha una ogni tanti hertz quanti sono gli impulsi
        for i in max(0, Int((c - 0.9 * baud) / hz))...min(p.count - 1, Int((c + 0.9 * baud) / hz)) where abs(abs(Double(i) * hz - c) - baud / 2) > 4 && p[i] > max(v / 2.5, 14 * mid) { return nil }
        // il segnale stesso non deve avere righe: due note ferme non portano dati
        let z: [Float] = b.suffix(8192).enumerated().map { i, v in [v.re, -v.im, -v.re, v.im][i & 3] }
        let q = z.withUnsafeBufferPointer { spec.power($0.baseAddress!, 8192, window: hann(8192)) }
        let band = q[Int((250 - baud / 2) / hz)..<Int((250 + baud / 2) / hz)]; guard band.max()! < 0.05 * band.reduce(0, +) else { return nil }
        let d = o / 2; for i in b.indices { let a = 2 * Double.pi * d * Double(i) / 1000; b[i] = b[i] * C(re: Float(cos(a)), im: Float(-sin(a))) }
        return Found(f: f0 + d, baud: baud, b: b, score: v / mid)
    }

    /// Bit dal segnale: le due righe del quadrato danno la fase della portante e l'orologio, poi si integra su due bit come in un OQPSK.
    static func bits(_ m: Found) -> [Bool] {
        let T = 1000 / m.baud, w = Double.pi * m.baud / 1000, n = m.b.count, step = 250, L = 750
        var up: [Double] = [], dn: [Double] = []
        func near(_ a: Double, _ l: Double?) -> Double { guard let l else { return a }; return a + 2 * .pi * ((l - a) / (2 * .pi)).rounded() }
        for k in stride(from: 0, through: n - 2 * L, by: step) {
            var a = (0.0, 0.0), b = a
            for i in k..<k + 2 * L { let s = m.b[i] * m.b[i], c = cos(w * Double(i)), d = sin(w * Double(i)), r = Double(s.re), q = Double(s.im); a.0 += r * c + q * d; a.1 += q * c - r * d; b.0 += r * c - q * d; b.1 += q * c + r * d }
            up.append(near(atan2(a.1, a.0), up.last)); dn.append(near(atan2(b.1, b.0), dn.last))
        }
        guard up.count > 2 else { return [] }
        func at(_ v: [Double], _ t: Double) -> Double { let u = min(Double(v.count - 1) - 1e-6, max(0, (t - Double(L)) / Double(step))), j = Int(u); return v[j] + (v[j + 1] - v[j]) * (u - Double(j)) }
        var c: [Float] = [], k = 0
        while true {
            // istante del bit: l'orologio scivola piano, si corregge a ogni passo
            var t = Double(k) * T; for _ in 0..<2 { t = Double(k) * T + (at(dn, t) - at(up, t)) / 2 / w }
            if t > Double(n) - T - 2 { break }
            let th = (at(up, t) + at(dn, t)) / 4, e = C(re: Float(cos(th)), im: Float(-sin(th))); var s: Float = 0
            if t > T { for i in Int((t - T).rounded(.up))...Int(t + T) { let r = m.b[i] * e; s += Float(cos(.pi * (Double(i) - t) / (2 * T))) * (k & 1 == 0 ? r.re : r.im) } }
            c.append(s); k += 1
        }
        return zip(c.indices, c.dropFirst()).map { k, v in (c[k] * v > 0) == (k & 1 == 0) }
    }
}

/// RTCM SC-104 versione 2: parole di 30 bit con la parità del GPS.
enum Rtcm {
    struct Message { var kind: Int, station: Int, z: Double, sats: [Int], place: String, note: String }
    private static let taps: [[Int]] = [[1, 2, 3, 5, 6, 10, 11, 12, 13, 14, 17, 18, 20, 23], [2, 3, 4, 6, 7, 11, 12, 13, 14, 15, 18, 19, 21, 24], [1, 3, 4, 5, 7, 8, 12, 13, 14, 15, 16, 19, 20, 22], [2, 4, 5, 6, 8, 9, 13, 14, 15, 16, 17, 20, 21, 23], [1, 3, 5, 6, 7, 9, 10, 14, 15, 16, 17, 18, 21, 22, 24], [3, 5, 6, 8, 9, 10, 11, 13, 15, 19, 22, 23, 24]]
    private static let masks = taps.map { $0.reduce(0) { $0 | 1 << (24 - $1) } }
    /// Sei bit di parità dei 24 dati, dati gli ultimi due bit della parola prima.
    static func parity(_ d: Int, _ d29: Int, _ d30: Int) -> Int { (0..<6).reduce(0) { p, i in p << 1 | (((d & masks[i]).nonzeroBitCount + ([0, 2, 5].contains(i) ? d29 : d30)) & 1) } }

    static func read(_ b: [Bool]) -> [Message] {
        guard b.count > 100 else { return [] }
        var out: [Message] = []
        for inv in [0, 1] {
            let v = b.map { ($0 ? 1 : 0) ^ inv }
            func word(_ i: Int) -> Int? {
                guard i >= 2, i + 30 <= v.count else { return nil }
                var d = 0, p = 0; for k in 0..<24 { d = d << 1 | (v[i + k] ^ v[i - 1]) }; for k in 24..<30 { p = p << 1 | v[i + k] }
                return parity(d, v[i - 2], v[i - 1]) == p ? d : nil
            }
            var i = 2
            while i + 60 <= v.count {
                guard let a = word(i), a >> 16 == 0x66, let h = word(i + 30) else { i += 1; continue }
                let n = h >> 3 & 31; var body: [Int] = []
                for k in 0..<n { if let w = word(i + 60 + 30 * k) { body.append(w) } else { break } }
                // il messaggio deve starci tutto, con ogni parola giusta: due parole sole possono venire dal caso
                guard body.count == n, n > 0 || word(i + 60).map({ $0 >> 16 == 0x66 }) == true else { i += 1; continue }
                out.append(message(a >> 10 & 63, a & 1023, Double(h >> 11) * 0.6, body)); i += 60 + 30 * n
            }
            if !out.isEmpty { break }
        }
        return out
    }
    private static func message(_ k: Int, _ station: Int, _ z: Double, _ w: [Int]) -> Message {
        var m = Message(kind: k == 0 ? 64 : k, station: station, z: z, sats: [], place: "", note: "")
        func field(_ at: Int, _ n: Int) -> Int { (at..<at + n).reduce(0) { $0 << 1 | (w[$1 / 24] >> (23 - $1 % 24) & 1) } }
        let bits = w.count * 24
        switch k {
        case 1, 9: for i in 0..<bits / 40 { let p = field(40 * i + 3, 5); m.sats.append(p == 0 ? 32 : p) }
        case 3 where w.count >= 4:
            let q = (0..<3).map { Double(Int32(truncatingIfNeeded: field(32 * $0, 32))) / 100 }, r = (q[0] * q[0] + q[1] * q[1]).squareRoot(), e2 = 0.00669438
            if r > 1000, abs((r * r + q[2] * q[2]).squareRoot() - 6_367_000) < 30_000 {
                var la = atan2(q[2], r * (1 - e2)); for _ in 0..<4 { la = atan2(q[2] + e2 * 6378137 / (1 - e2 * sin(la) * sin(la)).squareRoot() * sin(la), r) }
                let lo = atan2(q[1], q[0]) * 180 / .pi, l = la * 180 / .pi; m.place = String(format: "%.3f%@ %.3f%@", abs(l), l < 0 ? "S" : "N", abs(lo), lo < 0 ? "W" : "E")
            }
        case 16: m.note = String(decoding: (0..<bits / 8).map { UInt8(field(8 * $0, 8)) }.filter { $0 >= 32 && $0 < 127 }, as: UTF8.self)
        default: break
        }
        return m
    }
    /// Parole complete di parità, per le prove.
    static func encode(_ d: [Int]) -> [Bool] {
        var o: [Bool] = [], a = 0, b = 0
        for w in d { let p = parity(w, a, b); for k in 0..<24 { o.append((w >> (23 - k) & 1) ^ b == 1) }; for k in 0..<6 { o.append(p >> (5 - k) & 1 == 1) }; a = p >> 1 & 1; b = p & 1 }
        return o
    }
}
