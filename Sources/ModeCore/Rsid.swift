import Foundation

/// RSID: identifier that fldigi and others send before the transmission. 15 symbols, 16 tones at 10.77 Hz.
enum Rsid {
    static let sym = 1024 / 11025.0, spacing = 11025 / 1024.0
    static let table: [Int: String] = {
        var t: [Int: String] = [1:"PSK31",110:"QPSK31",2:"PSK63",3:"QPSK63",4:"PSK125",5:"QPSK125",126:"PSK250",127:"QPSK250",173:"PSK500",
            183:"PSK125R",186:"PSK250R",187:"PSK500R",7:"PSKFEC31",8:"PSK10",9:"MT63-500L",10:"MT63-500S",12:"MT63-1000L",13:"MT63-1000S",15:"MT63-2000L",17:"MT63-2000S",
            22:"PSK63F",23:"PSK220F",26:"CW",34:"PACTOR-1 FEC",113:"Packet 110",35:"Packet 300",36:"Packet 1200",39:"RTTY 45",40:"RTTY 50",41:"RTTY 75",42:"SITOR-B / NAVTEX",
            43:"Throb 1",44:"Throb 2",45:"Throb 4",46:"ThrobX 1",47:"ThrobX 2",146:"ThrobX 4",60:"MFSK8",57:"MFSK16",147:"MFSK32",148:"MFSK11",152:"MFSK22",
            76:"PAX",77:"PAX2",78:"DominoF",79:"Meteofax",81:"SSTV",84:"DominoEX 4",85:"DominoEX 5",86:"DominoEX 8",87:"DominoEX 11",88:"DominoEX 16",90:"DominoEX 22",
            92:"DominoEX 4",93:"DominoEX 5",97:"DominoEX 8",98:"DominoEX 11",99:"DominoEX 16",101:"DominoEX 22",104:"Feld Hell",105:"PSK Hell",106:"Hell 80",107:"FM Hell 105",108:"FM Hell 245",
            114:"ALE 2G",125:"ALE 400",131:"FreeDV (FDMDV)",132:"JT65A",134:"JT65B",135:"JT65C",136:"THOR 4",137:"THOR 8",138:"THOR 16",139:"THOR 5",143:"THOR 11",145:"THOR 22",172:"MIL-188-110A"]
        for (c, n) in [(203,"4/125"),(75,"4/250"),(74,"4/500"),(229,"4/1000"),(238,"4/2000"),(163,"8/125"),(69,"8/250"),(72,"8/500"),(116,"8/1000"),(214,"8/2000"),(70,"16/500"),(73,"16/1000"),(234,"16/2000"),(71,"32/1000"),(221,"32/2000"),(211,"64/2000")] { t[c] = "Olivia " + n }
        for (c, n) in [(204,"4/125"),(55,"4/250"),(54,"4/500"),(255,"4/1000"),(254,"4/2000"),(169,"8/125"),(49,"8/250"),(52,"8/500"),(117,"8/1000"),(247,"8/2000"),(275,"16/250"),(50,"16/500"),(53,"16/1000"),(259,"16/2000"),(51,"32/1000"),(201,"32/2000"),(194,"64/500"),(193,"64/1000"),(191,"64/2000")] { t[c] = "Contestia " + n }
        return t
    }()
    static func gf(_ a: Int, _ b: Int) -> Int {
        var a = a, b = b, r = 0
        while b > 0 { if b & 1 == 1 { r ^= a }; a <<= 1; if a & 16 != 0 { a ^= 0x19 }; b >>= 1 }
        return r
    }
    static func encode(_ code: Int) -> [Int] {
        var r = [Int](repeating: 0, count: 15)
        r[0] = code >> 8; r[1] = (code >> 4) & 15; r[2] = code & 15
        for i in [2, 4, 8, 9, 11, 15, 7, 14, 5, 10, 13, 3] {
            for j in stride(from: 14, to: 0, by: -1) { r[j] = r[j - 1] ^ gf(r[j], i) }
            r[0] = gf(r[0], i)
        }
        return r
    }
    static let codes: [(Int, [Int])] = table.keys.sorted().map { ($0, encode($0)) }

    /// Searches a stretch of audio. Returns (mode, centre).
    static func find(_ x: [Float], _ spec: Spec) -> [(String, Double, Double)] {
        let len = Int(sym * FS), step = sym * FS / 4, lo = 250.0, half = spacing / 2
        let cols = Int((3300 - lo) / half), nr = Int((Double(x.count - len)) / step)
        guard nr > 57 else { return [] }
        var rows: [[Float]] = []
        x.withUnsafeBufferPointer { b in
            for r in 0..<nr {
                let p = spec.power(b.baseAddress! + Int(Double(r) * step), len)
                rows.append((0..<cols + 32).map { let k = Int(((lo + Double($0) * half) / spec.hz).rounded()); return k < p.count ? p[k] : 0 })
            }
        }
        // winning tone and its weight for each row and position
        var win = [[UInt8]](), wt = [[Float]]()
        for r in rows {
            var w = [UInt8](repeating: 0, count: cols), q = [Float](repeating: 0, count: cols)
            for c in 0..<cols {
                var s: Float = 1e-20, m: Float = 0, k = 0
                for t in 0..<16 { let v = r[c + 2 * t]; s += v; if v > m { m = v; k = t } }
                w[c] = UInt8(k); q[c] = m / s
            }
            win.append(w); wt.append(q)
        }
        var out: [(String, Double, Double)] = []
        for t0 in 0..<(nr - 56) {
            for c in 0..<cols {
                var g: Float = 0
                for i in 0..<15 { g += wt[t0 + 4 * i][c] }
                if g < 6 { continue }
                for (code, s) in codes {
                    var bad = 0, i = 0
                    while i < 15, bad <= 3 { if Int(win[t0 + 4 * i][c]) != s[i] { bad += 1 }; i += 1 }
                    if bad <= 3 {   // with 5 mistakes a crowd of tones imitates one every few minutes; with 3, every many hours
                        let f = lo + Double(c) * half + 7 * spacing, q = Double(15 - bad) / 15
                        if Tune.on {
                            var ex: Float = 0, mis: Float = 0; for i in 0..<15 { let r = rows[t0 + 4 * i]; var s0: Float = 1e-20; for t in 0..<16 { s0 += r[c + 2 * t] }; ex += r[c + 2 * s[i]] / s0; if Int(win[t0 + 4 * i][c]) != s[i] { mis += wt[t0 + 4 * i][c] } }
                            Tune.note(String(format: "RSID %@ %.0f sbagli %d attesi %.2f altri %.2f", table[code]!, f, bad, ex / 15, mis / Float(max(1, bad))))
                        }
                        if let k = out.firstIndex(where: { abs($0.1 - f) < 60 }) { if q > out[k].2 { out[k] = (table[code]!, f, q) } }
                        else { out.append((table[code]!, f, q)) }
                    }
                }
            }
        }
        return out
    }
}
