import Foundation
import Accelerate

// MARK: PSK

enum Psk {
    static let vari: [String: Character] = {
        let s = """
        32 1 33 111111111 34 101011111 35 111110101 36 111011011 37 1011010101 38 1010111011 39 101111111 40 11111011 41 11110111 42 101101111 43 111011111 44 1110101 45 110101 46 1010111 47 110101111 48 10110111 49 10111101 50 11101101 51 11111111 52 101110111 53 101011011 54 101101011 55 110101101 56 110101011 57 110110111 58 11110101 59 110111101 60 111101101 61 1010101 62 111010111 63 1010101111 64 1010111101 65 1111101 66 11101011 67 10101101 68 10110101 69 1110111 70 11011011 71 11111101 72 101010101 73 1111111 74 111111101 75 101111101 76 11010111 77 10111011 78 11011101 79 10101011 80 11010101 81 111011101 82 10101111 83 1101111 84 1101101 85 101010111 86 110110101 87 101011101 88 101110101 89 101111011 90 1010101101 91 111110111 92 111101111 93 111111011 94 1010111111 95 101101101 96 1011011111 97 1011 98 1011111 99 101111 100 101101 101 11 102 111101 103 1011011 104 101011 105 1101 106 111101011 107 10111111 108 11011 109 111011 110 1111 111 111 112 111111 113 110111111 114 10101 115 10111 116 101 117 110111 118 1111011 119 1101011 120 11011111 121 1011101 122 111010101 123 1010110111 124 110111011 125 1010110101 126 1011010111 13 11111 10 11101
        """.split { $0 == " " || $0 == "\n" }
        var t: [String: Character] = [:]
        for i in stride(from: 0, to: s.count, by: 2) { t[String(s[i + 1])] = Character(UnicodeScalar(UInt8(s[i])!)) }
        return t
    }()

    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        var out: [Hit] = []
        for R in [31.25, 62.5, 125.0, 250.0] {
            // candidati: energia concentrata in ±R/2 e poca subito fuori
            var c: [(Double, Double)] = []
            var f = 250.0
            while f < 3300 {
                let a = psd.avg(f - R / 2, f + R / 2), l = psd.avg(f - 2 * R, f - 1.2 * R), u = psd.avg(f + 1.2 * R, f + 2 * R)
                let r = a / max(l, u, 1e-20)
                if r > 1.7 { c.append((f, r)) }
                f += max(psd.hz, R / 10)
            }
            var used: [Double] = []
            for (f0, _) in c.sorted(by: { $0.1 > $1.1 }) where used.count < 10 && !used.contains(where: { abs($0 - f0) < R * 0.6 }) {
                used.append(f0)
                if let h = test(x, f0, R, psd) { out.append(h) }
            }
        }
        return out.filter { h in
            if h.certainty == .verified { return true }
            let w = h.hi - h.lo, q = h.mode.hasPrefix("Q")
            return !out.contains { o in
                guard o.mode.hasPrefix("Q") == q, abs((o.hi - o.lo) - w) > 1, abs(o.center - h.center) < 0.6 * max(w, o.hi - o.lo) else { return false }
                // il riposo del PSK31 evanescente, alternanza pura, passa anche per un PSK63 senza testo, lì o su una delle sue due righe
                if !q { return o.hi - o.lo < w }
                // un QPSK veloce dà un'ombra più lenta e più confusa
                return o.score > h.score
            }
        }
    }

    static func test(_ x: [Float], _ f0: Double, _ R: Double, _ psd: Psd) -> Hit? {
        let T = Int(FS / R), step = T / 16
        var w = hann(T); var g = 1 / w.reduce(0, +); vDSP_vsmul(w, 1, &g, &w, 1, vDSP_Length(T))
        let b = baseband(x, f0, w, step: step)
        guard b.count > 16 * 40 else { return nil }
        // istante di simbolo: massimo dell'energia; il minimo (transizioni) deve essere ben più basso
        var e = [Float](repeating: 0, count: 16)
        let med = b.map { $0.mag2 }.median
        for i in b.indices { e[i & 15] += min(b[i].mag2, 6 * med) }
        let ph = e.indices.max { e[$0] < e[$1] }!, dip = e.min()! / e[ph]
        guard dip < 0.88 else { return nil }
        let s = stride(from: ph, to: b.count, by: 16).map { b[$0] }
        var u: [C] = []
        for i in 1..<s.count { u.append((s[i] * s[i - 1].conj).unit) }
        var m2 = C(), m4 = C()
        for v in u { let q = v * v; m2 = m2 + q; m4 = m4 + q * q }
        let n = Float(u.count), b2 = m2.mag / n, b4 = m4.mag / n
        let bpsk = b2 > 0.42, qpsk = !bpsk && b4 > 0.42 && b2 < 0.3
        guard bpsk || qpsk else { return nil }
        // correzione fine: l'errore di frequenza ruota tutte le differenze dello stesso angolo
        let order: Float = bpsk ? 2 : 4, th = atan2(bpsk ? m2.im : m4.im, bpsk ? m2.re : m4.re) / order
        let rot = C(re: cos(-th), im: sin(-th))
        let fc = f0 + Double(th) / (2 * .pi) * R
        let v = u.map { $0 * rot }
        let name = (bpsk ? "PSK" : "QPSK") + String(Int(R == 62.5 ? 63 : R))
        var h = Hit(mode: name, lo: fc - R / 2, hi: fc + R / 2, certainty: .probable, score: Double(bpsk ? b2 : b4))
        h.snr = psd.snr(fc - R, fc + R)
        let flips = Float(v.filter { $0.re < 0 }.count) / n
        if qpsk {
            // devono comparire tutte e quattro le fasi
            var q = [0, 0, 0, 0]
            for a in v { q[Int((atan2(a.im, a.re) / (.pi / 2)).rounded() + 4) & 3] += 1 }
            guard Float(q.min()!) / n > 0.06, !Morse.alternates(x, fc, psd, from: max(50, 1.8 * R)) else { return nil }
            return h
        }
        guard flips > 0.12 else { return nil }
        // la rotazione è ambigua di 180°: vale il verso che dà testo sensato
        var best = ("", 0.0)
        for pol in [false, true] {
            let t = decode(v.map { ($0.re >= 0) != pol })
            if t.1 > best.1 { best = t }
        }
        let idle = flips > 0.93
        if idle, !twoLines(b, FS / Double(step), R) { return nil }
        // ai fianchi di una portante molto più forte il "riposo" è solo un battimento
        if idle, max(psd.avg(fc - 2.5 * R, fc - R), psd.avg(fc + R, fc + 2.5 * R)) > 10 * psd.avg(fc - R / 2, fc + R / 2) { return nil }
        // bit a caso danno quasi solo i codici più corti: e, t, o e spazio. Un testo vero ha anche altre lettere
        let rich = Double(best.0.filter { !"eto ·".contains($0) }.count) / Double(max(1, best.0.count))
        if !idle, best.0.count >= 20, rich < 0.2 { return nil }
        if best.1 > 0.75 && best.0.count >= 8 && !idle { h.certainty = .verified; h.text = best.0; h.detail = "testo varicode valido" }
        else if idle { h.detail = "a riposo (nessun testo)"; h.score *= 0.7 }
        else if b2 < 0.55 { return nil }
        return h
    }
    /// A riposo il PSK è fatto di due righe distanti R; una portante sola, spostata di R/2, inganna il confronto di fase.
    private static func twoLines(_ b: [C], _ fs: Double, _ R: Double) -> Bool {
        let n = b.count, dq = max(0.5 * fs / Double(n), 0.05)
        func p(_ q: Double) -> Float {
            var s = C(), r = C(re: 1, im: 0); let a = -2 * Double.pi * q / fs, d = C(re: Float(cos(a)), im: Float(sin(a)))
            for i in 0..<n { s = s + b[i] * r; r = r * d; if i & 255 == 255 { r = r.unit } }
            return s.mag2
        }
        var top: (Float, Double) = (0, 0)
        for q in stride(from: -0.9 * R, through: 0.9 * R, by: dq) { let v = p(q); if v > top.0 { top = (v, q) } }
        let o = top.1 > 0 ? top.1 - R : top.1 + R
        let other = stride(from: o - 1, through: o + 1, by: dq).map(p).max()!
        return other > 0.08 * top.0
    }
    /// testo e frazione di caratteri plausibili
    static func decode(_ bits: [Bool]) -> (String, Double) {
        var code = "", text = "", good = 0.0, tot = 0.0
        var synced = false
        for b in bits {
            code.append(b ? "1" : "0")
            if code.hasSuffix("00") {
                code.removeLast(2)
                if synced, !code.isEmpty {
                    tot += 1
                    if let c = vari[code] {
                        text.append(c)
                        good += c.isLetter || c.isNumber || c.isWhitespace ? 1 : ".,?-/=:'+*!".contains(c) ? 0.7 : 0
                    } else { text.append("·") }
                }
                synced = true; code = ""
            } else if code.count > 14 { tot += 1; code = String(code.suffix(1)) }
        }
        return (text, tot < 5 ? 0 : good / tot)
    }
}

// MARK: FSK a due toni

enum Fsk {
    static let ltrs = Array("␀E\nA SIU\rDRJNFCKTZLWHYPQOBG↑MXV↓"), figs = Array("␀3\n- '87\r$4',!:(5\")2#6019?&↑./;↓")
    static let ccir: [Int: Character] = [0x17:"J",0x1B:"F",0x1D:"C",0x1E:"K",0x27:"W",0x2B:"Y",0x2D:"P",0x2E:"Q",0x35:"G",0x39:"M",0x3A:"X",0x3C:"V",0x47:"A",0x4B:"S",0x4D:"I",0x4E:"U",0x53:"D",0x55:"R",0x56:"E",0x59:"N",0x5C:" ",0x63:"Z",0x65:"L",0x69:"H",0x6C:"\n",0x71:"O",0x72:"B",0x74:"T",0x78:"\r"]
    static let ccirF: [Int: Character] = [0x17:"'",0x1B:"!",0x1D:":",0x1E:"(",0x27:"2",0x2B:"6",0x2D:"0",0x2E:"1",0x35:"&",0x39:".",0x3A:"/",0x3C:";",0x47:"-",0x4D:"8",0x4E:"7",0x55:"4",0x56:"3",0x59:",",0x5C:" ",0x65:")",0x6C:"\n",0x71:"9",0x72:"?",0x74:"5",0x78:"\r"]

    static func find(_ x: [Float], _ psd: Psd) -> [Hit] {
        var out: [Hit] = []
        for shift in [85.0, 170, 200, 450, 850] {
            var c: [(Double, Double)] = []
            var f = 230 + shift / 2
            while f < 3300 - shift / 2 {
                let a = psd.avg(f - shift / 2 - 18, f - shift / 2 + 18), b = psd.avg(f + shift / 2 - 18, f + shift / 2 + 18)
                let m = psd.avg(f - shift * 0.12, f + shift * 0.12), o = max(psd.avg(f - shift / 2 - 110, f - shift / 2 - 70), psd.avg(f + shift / 2 + 70, f + shift / 2 + 110))
                let r = min(a, b) / max(m * 0.8, o, 1e-20)
                if r > 1.35, max(a, b) < 40 * min(a, b) { c.append((f, r * min(a, b))) }
                f += psd.hz
            }
            var used: [Double] = []
            for (f0, _) in c.sorted(by: { $0.1 > $1.1 }) where used.count < 6 && !used.contains(where: { abs($0 - f0) < 25 }) {
                used.append(f0)
                // 85 Hz (DDH47): due toni così vicini li hanno anche PSK e CW, quindi vale solo un testo certo
                if var h = test(x, f0, shift, psd).flatMap({ shift < 100 && $0.certainty < .verified ? nil : $0 }) ?? (shift >= 450 ? Odd.sync(x, f0, shift, psd) : nil) {
                    // la decodifica tollera errori di decine di Hz: centro e scarto si leggono dallo spettro
                    var top = (-1e9, f0, shift)
                    for s in shift < 100 ? [85.0] : shift < 300 ? [170.0, 200] : [shift] { for d in stride(from: -45.0, through: 45, by: 3) {
                        let a = f0 + d - s / 2, b = f0 + d + s / 2, v = log(psd.avg(a - 14, a + 14)) + log(psd.avg(b - 14, b + 14))
                        if v > top.0 { top = (v, f0 + d, s) }
                    } }
                    let bw = h.hi - h.lo - shift
                    h.lo = top.1 - top.2 / 2 - bw / 2; h.hi = top.1 + top.2 / 2 + bw / 2
                    h.detail = h.detail.replacingOccurrences(of: "scarto \(Int(shift)) Hz", with: "scarto \(Int(top.2)) Hz")
                    out.append(h)
                }
            }
        }
        // Packet a 300 baud: raffiche brevi, i due toni si fondono. Il CRC non lascia dubbi, quindi si prova largo.
        var c: [(Double, Double)] = []
        for f in stride(from: 450.0, to: 3000, by: 20) {
            let r = psd.avg(f - 170, f + 170) / max(psd.avg(f - 420, f - 300), psd.avg(f + 300, f + 420), 1e-20)
            if r > 1.3 { c.append((f, r)) }
        }
        var used: [Double] = []
        for (f, _) in c.sorted(by: { $0.1 > $1.1 }) where used.count < 6 && !used.contains(where: { abs($0 - f) < 35 }) {
            used.append(f)
            let (d, dt) = disc(x, f, 200, 300, os: 9), sp = 1 / 300 / dt
            for ph in 0..<8 { if let n = hdlc((0..<Int(Double(d.count - 10) / sp)).map { d[Int((Double(ph) + Double($0) * sp).rounded())] > 0 }) {
                var h = Hit(mode: "Packet 300", lo: f - 250, hi: f + 250, certainty: .verified, score: 1, detail: "CRC corretto", text: n)
                h.snr = psd.snr(h.lo, h.hi); return out + [h]
            } }
        }
        return out
    }

    /// Discriminatore −1…1 adattato alla velocità, `os` campioni per bit.
    static func disc(_ x: [Float], _ f: Double, _ shift: Double, _ baud: Double, os: Double) -> (d: [Float], dt: Double) {
        let T = Int(FS / baud), step = max(1, Int(FS / baud / os))
        let w = [Float](repeating: 1 / Float(T), count: T)
        let hi = baseband(x, f + shift / 2, w, step: step), lo = baseband(x, f - shift / 2, w, step: step)
        let n = min(hi.count, lo.count)
        var a = (0..<n).map { hi[$0].mag }, b = (0..<n).map { lo[$0].mag }
        // fading selettivo: ogni tono è riferito al proprio massimo recente
        func norm(_ v: inout [Float]) {
            let blk = max(8, Int(1.5 * baud * os)); var g = [Float]()
            for i in stride(from: 0, to: v.count, by: blk) { g.append(Array(v[i..<min(v.count, i + blk)]).pct(0.9)) }
            let floorG = g.median * 0.15
            for i in v.indices { v[i] /= max(g[i / blk], floorG, 1e-12) }
        }
        norm(&a); norm(&b)
        return ((0..<n).map { (a[$0] - b[$0]) / max(a[$0] + b[$0], 1e-6) }, Double(step) / FS)
    }

    static func test(_ x: [Float], _ f: Double, _ shift: Double, _ psd: Psd) -> Hit? {
        var best: Hit?
        func offer(_ h: Hit) { if best == nil || (h.certainty, h.score) > (best!.certainty, best!.score) { best = h } }
        func hit(_ n: String, _ c: Certainty, _ s: Double, _ baud: Double) -> Hit {
            var h = Hit(mode: n, lo: f - shift / 2 - baud / 2, hi: f + shift / 2 + baud / 2, certainty: c, score: s)
            h.snr = psd.snr(h.lo, h.hi); return h
        }
        // 1. telescrivente asincrona
        for baud in shift < 100 ? [50.0] : [45.45, 50, 75] {
            let (d, dt) = disc(x, f, shift, baud, os: 12)
            for pol in [Float(1), -1] {
                let r = uart(d, pol, 1 / baud / dt)
                guard r.chars >= 14, r.quality > 0.8 else { continue }
                let b = baud == 45.45 ? "45" : String(Int(baud))
                var h = hit("RTTY " + b, r.quality > 0.9 && r.plausible > 0.6 ? .verified : .probable, r.quality, baud)
                h.text = r.text
                h.detail = "scarto \(Int(shift)) Hz" + (pol < 0 ? ", invertito" : "")
                offer(h)
            }
        }
        if let b = best, b.certainty == .verified { return b }
        // 2. sincrone: si trova l'occhio, poi si provano i codici
        for baud in [100.0, 200] where shift < 300 && shift > 100 {
            let (d, _) = disc(x, f, shift, baud, os: 8)
            guard d.count > 8 * 60 else { continue }
            var eye = [Float](repeating: 0, count: 8)
            for i in d.indices { eye[i & 7] += abs(d[i]) / Float(d.count / 8) }
            let ph = eye.indices.max { eye[$0] < eye[$1] }!
            if baud == 100, eye[ph] > 0.33, eye[ph] <= 0.5 || eye[(ph + 4) & 7] >= 0.86 * eye[ph] {
                // segnale debole: l'occhio è quasi chiuso, ma il codice e la ripetizione di ogni carattere restano
                let q = stride(from: ph, to: d.count, by: 8).map { d[$0] > 0 }
                for pol in [false, true] { if let s = sitor(q.map { $0 != pol }) { var h = hit("SITOR-B / NAVTEX", s.0 > 0.72 ? .verified : .probable, s.0, 100); h.text = s.0 > 0.72 ? s.1 : ""; h.detail = s.0 > 0.72 ? "codice 4 su 7 valido" : "segnale debole, codice 4 su 7 in parte"; offer(h) } }
                for pol in [false, true] { if let s = dsc(q.map { $0 != pol }) { var h = hit("DSC", .verified, s, 100); h.detail = "chiamata selettiva navale"; offer(h) } }
            }
            guard eye[ph] > 0.5, eye[(ph + 4) & 7] < 0.86 * eye[ph] else { continue }
            let bits = stride(from: ph, to: d.count, by: 8).map { d[$0] > 0 }
            // rapporto fra transizioni reali e attese: scarta i toni fermi
            let tr = Double(zip(bits, bits.dropFirst()).filter { $0 != $1 }.count) / Double(bits.count)
            if baud == 100 {
                for pol in [false, true] {
                    let q = bits.map { $0 != pol }
                    if let s = sitor(q) { var h = hit("SITOR-B / NAVTEX", s.0 > 0.72 ? .verified : .probable, s.0, 100); h.text = s.0 > 0.72 ? s.1 : ""; h.detail = s.0 > 0.72 ? "codice 4 su 7 valido" : "segnale debole, codice 4 su 7 in parte"; offer(h) }
                    if let s = dsc(q) { var h = hit("DSC", .verified, s, 100); h.detail = "chiamata selettiva navale"; offer(h) }
                }
            }
            if best == nil, tr > 0.25, tr < 0.75, eye[ph] > 0.68 {
                var h = hit("FSK 2 toni", .described, Double(eye[ph]), baud)
                h.detail = "scarto \(Int(shift)) Hz, \(Int(baud)) baud"
                if shift == 200 { h.detail += ", forse PACTOR-1" }
                offer(h)
            }
        }
        return best
    }

    /// Ricevitore start/stop: quante volte la trama torna, e con quali caratteri.
    static func uart(_ d: [Float], _ pol: Float, _ bit: Double) -> (chars: Int, quality: Double, plausible: Double, text: String) {
        var i = 1, ok = 0, bad = 0, text = "", fig = false, good = 0, printable = 0
        let at = { (p: Double) -> Float in let k = Int(p.rounded()); return k < d.count ? d[k] * pol : 0 }
        let need = Int(bit * 7.6)
        var soft = 0.0, softN = 0.0, jit = 0.0, jitN = 0.0
        while i + need < d.count {
            guard d[i - 1] * pol > 0, d[i] * pol <= 0 else { i += 1; continue }
            let t = Double(i)
            if at(t + 0.5 * bit) >= 0 { i += 1; continue }      // falso inizio
            var c = 0
            for b in 0..<5 { let v = at(t + (1.5 + Double(b)) * bit); if v > 0 { c |= 1 << b }; soft += Double(abs(v)); softN += 1 }
            let stop = at(t + 6.5 * bit)
            if stop > 0 {
                ok += 1
                // le transizioni devono cadere a multipli del bit: distingue 45 da 50 baud e scarta il resto
                for k in (i + Int(bit * 0.5))..<(i + Int(bit * 6.3)) where (d[k - 1] > 0) != (d[k] > 0) {
                    let u = Double(k - i) / bit, r = u - u.rounded(); jit += abs(r) < 0.2 ? 1 : 0; jitN += 1
                }
                if c == 27 { fig = true } else if c == 31 { fig = false }
                else {
                    let ch = (fig ? figs : ltrs)[c]
                    if ch != "\r" { text.append(ch) }
                    printable += 1; if ch.isLetter || ch.isWhitespace || (ch.isNumber) { good += 1 }
                    if ch == " " { fig = false }
                }
                i += Int(bit * 6.6)
            } else { bad += 1; i += Int(bit * 2) }
        }
        let n = ok + bad, q = n == 0 ? 0 : Double(ok) / Double(n)
        // la trama deve riempire il tempo: 7,5 bit per carattere, con pause tollerate
        let fill = min(1, Double(ok) * 7.5 * bit / Double(d.count) / 0.5)
        let sharp = softN > 0 ? min(1, soft / softN / 0.6) : 0
        let clean = jitN > 8 ? max(0, min(1, (jit / jitN - 0.42) / 0.3)) : 0
        return (ok, q * fill * sharp * clean, printable == 0 ? 0 : Double(good) / Double(printable), text)
    }

    static func sitor(_ b: [Bool]) -> (Double, String)? {
        var best = (0.0, 0)
        for a in 0..<7 {
            var ok = 0, n = 0, i = a
            var kinds = Set<Int>()
            while i + 7 <= b.count { var w = 0; for j in 0..<7 where b[i + j] { w |= 1 << j }; if w.nonzeroBitCount == 4 { ok += 1; kinds.insert(w) }; n += 1; i += 7 }
            let r = Double(ok) / Double(max(n, 1))
            if n >= 40, kinds.count >= 2, r > best.0 { best = (r, a) }
        }
        guard best.0 > 0.48 else { return nil }     // a caso: 0,27
        var codes: [Int] = [], i = best.1
        while i + 7 <= b.count { var w = 0; for j in 0..<7 where b[i + j] { w |= 1 << j }; codes.append(w); i += 7 }
        // impulsi regolari (radar, ronzii) danno sempre lo stesso giro di codici; qui invece se ne ripete a 5 posti circa metà
        if codes.count > 20, Double(zip(codes, codes.dropFirst(5)).filter { $0 == $1 }.count) > 0.8 * Double(codes.count - 5) { return nil }
        // Ogni carattere è trasmesso due volte a 5 posti di distanza: si sceglie la parità che si ripete di più
        var texts: [(Int, String)] = []
        for par in 0..<2 {
            var t = "", fig = false, same = 0
            for k in stride(from: par, to: codes.count - 5, by: 2) {
                let a = codes[k], r = codes[k + 5]; if a == r { same += 1 }
                let c = a.nonzeroBitCount == 4 ? a : r
                if c == 0x36 { fig = true } else if c == 0x5A { fig = false }
                else if let ch = (fig ? ccirF : ccir)[c], ch != "\r" { t.append(ch) }
            }
            texts.append((same, t))
        }
        let top = texts.max { $0.0 < $1.0 }!
        // un radar o un ronzio può dare sempre le stesse tre o quattro lettere in giro («EPGEPGEPG»)
        let many = Dictionary(top.1.map { ($0, 1) }, uniquingKeysWith: +).values.sorted(by: >)
        if top.1.count >= 24, many.count >= 3, Double(many.prefix(4).reduce(0, +)) > 0.9 * Double(top.1.count) { return nil }
        if best.0 <= 0.72 {
            // con pochi codici validi decide la ripetizione: a caso due posti coincidono 1 volta su 128
            guard codes.count >= 100, Double(top.0) > 0.12 * Double(codes.count / 2), Set(codes.filter { $0.nonzeroBitCount == 4 }).count >= 8 else { return nil }
        }
        return (best.0, top.1)
    }
    static func dsc(_ b: [Bool]) -> Double? {
        var best = 0.0
        for a in 0..<10 {
            var ok = 0, i = a, run = [Int]()     // -1 = parola non valida
            while i + 10 <= b.count {
                var v = 0; for j in 0..<7 where b[i + j] { v |= 1 << j }
                let z = 7 - v.nonzeroBitCount
                let c = (b[i + 7] ? 4 : 0) + (b[i + 8] ? 2 : 0) + (b[i + 9] ? 1 : 0)
                run.append(z == c ? v : -1); i += 10
            }
            // la chiamata dura pochi secondi: basta un tratto di 25 parole
            // e ogni parola torna 5 posti dopo: una telescrivente a riposo dà parole valide, ma sempre le stesse due
            for s in 0..<max(0, run.count - 24) {
                let good = run[s..<s + 25].filter { $0 >= 0 }
                guard good.count > ok, Set(good).count >= 6 else { continue }
                var twice = 0
                for k in s..<min(s + 25, run.count - 5) where run[k] >= 0 && run[k] == run[k + 5] { twice += 1 }
                if twice >= 4 { ok = good.count }
            }
            best = max(best, Double(ok) / 25)
        }
        return best >= 0.72 ? best : nil
    }
    /// Trama AX.25: NRZI, bit stuffing e CRC-16.
    static func hdlc(_ raw: [Bool]) -> String? {
        var bits: [Bool] = []
        for i in 1..<raw.count { bits.append(raw[i] == raw[i - 1]) }
        var frame: [Bool] = [], ones = 0, open = false
        for b in bits {
            if b { ones += 1; if open { frame.append(true) }; if ones > 6 { open = false } }
            else {
                if ones == 6 {
                    if open, frame.count >= 7 + 136 { frame.removeLast(min(frame.count, 7)); if let s = check(frame) { return s } }
                    frame = []; open = true
                } else if ones != 5, open { frame.append(false) }
                ones = 0
            }
        }
        return nil
    }
    private static func check(_ f: [Bool]) -> String? {
        guard f.count % 8 == 0, f.count >= 136 else { return nil }
        var by = [UInt8](); for i in stride(from: 0, to: f.count, by: 8) { var v: UInt8 = 0; for j in 0..<8 where f[i + j] { v |= 1 << j }; by.append(v) }
        guard crc(by.dropLast(2)) == UInt16(by[by.count - 2]) | UInt16(by[by.count - 1]) << 8 else { return nil }
        let call = { (o: Int) in String(decoding: by[o..<o + 6].map { $0 >> 1 }, as: UTF8.self).trimmingCharacters(in: .whitespaces) }
        // il CRC da solo ogni tanto torna per caso: anche i nominativi devono esserlo
        for c in [call(7), call(0)] { guard c.count >= 3, c.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else { return nil } }
        return "\(call(7))>\(call(0))"
    }
    static func crc(_ d: ArraySlice<UInt8>) -> UInt16 {
        var c: UInt16 = 0xFFFF
        for b in d { c ^= UInt16(b); for _ in 0..<8 { c = c & 1 == 1 ? (c >> 1) ^ 0x8408 : c >> 1 } }
        return ~c
    }
}
