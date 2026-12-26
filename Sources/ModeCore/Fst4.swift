import Foundation
import Accelerate

/// Codes of FST4 (77 bits) and FST4W (50 bits): 24-bit CRC and LDPC (240,101) or (240,74), synchronisation of five eight-tone words.
/// The check tables are those of the protocol, published with WSJT-X; everything else is written here.
final class Fst4Code {
    typealias Word = SIMD4<UInt64>              // 240 bits, the first is the lowest
    static let costas = [[0, 1, 3, 2, 1, 0, 2, 3], [2, 3, 1, 0, 3, 2, 0, 1]]
    /// (symbol, tone) of the 40 known symbols out of 160.
    static let sync: [(Int, Int)] = (0..<5).flatMap { w in (0..<8).map { (38 * w + $0, costas[w % 2][$0]) } }
    static let data: [Int] = (0..<160).filter { $0 % 38 > 7 }
    static let long = Fst4Code(101, longTable), short = Fst4Code(74, shortTable)

    let k: Int, info: Int, ldpc: Ldpc
    private let parity: [Word]                  // for each message bit, the checks to invert
    private let rows: [Word]                    // generator for the ordered search: part of the CRC already acts as code

    private init(_ k: Int, _ hex: String) {
        self.k = k; info = k - 24
        let m = 240 - k, h = Array(hex.utf8).map { Int($0) - ($0 < 58 ? 48 : 55) }
        var checks = [[Int]](repeating: [], count: m)
        for i in 0..<720 { checks[h[2 * i] * 16 + h[2 * i + 1] - 1].append(i / 3) }
        ldpc = Ldpc(checks, bits: 240, good: { b in b[0..<k].contains(1) && Fst4Code.crc(b[0..<k]) == 0 })
        // the generator is derived from the checks: they are solved for the parity bits
        var a = checks.map { c in c.reduce(into: Word()) { $0[$1 / 64] |= 1 << UInt64($1 % 64) } }
        for i in 0..<m {
            let b = k + i, p = (i..<m).first { Fst4Code.bit(a[$0], b) }!
            a.swapAt(i, p); let r = a[i]
            for j in 0..<m where j != i && Fst4Code.bit(a[j], b) { a[j] ^= r }
        }
        var par = [Word](repeating: Word(), count: k)
        for i in 0..<m { for j in 0..<k where Fst4Code.bit(a[i], j) { par[j][(k + i) / 64] |= 1 << UInt64((k + i) % 64) } }
        parity = par
        let free = k == 74 ? 16 : 14            // CRC bits left to expose the errors
        rows = (0..<info + free).map { i in
            var b = [UInt8](repeating: 0, count: k); b[i] = 1
            if i < k - 24 { let c = Fst4Code.crc(b[...]); for q in free..<24 { b[k - 24 + q] = UInt8(c >> (23 - q) & 1) } }
            return b.indices.reduce(into: Word()) { if b[$1] == 1 { $0 ^= par[$1]; $0[$1 / 64] |= 1 << UInt64($1 % 64) } }
        }
    }
    @inline(__always) private static func bit(_ w: Word, _ i: Int) -> Bool { w[i >> 6] >> UInt64(i & 63) & 1 == 1 }

    /// Remainder of the division by 0x100065B: zero if the trailing CRC is correct, the CRC itself if there are trailing zeros.
    static func crc(_ b: ArraySlice<UInt8>) -> Int {
        var r = 0; for x in b { r = r << 1 | Int(x); if r >> 24 == 1 { r ^= 0x100065B } }; return r
    }
    /// 240 bits from the content (77 bits already scrambled, or 50).
    func encode(_ m: [UInt8]) -> [UInt8] {
        let c = Self.crc((m + [UInt8](repeating: 0, count: 24))[...]), b = m + (0..<24).map { UInt8(c >> (23 - $0) & 1) }
        let w = b.indices.reduce(into: Word()) { if b[$1] == 1 { $0 ^= parity[$1] } }
        return b + (k..<240).map { Self.bit(w, $0) ? 1 : 0 }
    }
    static func tones(_ c: [UInt8]) -> [Int] {
        var t = [Int](repeating: 0, count: 160)
        for (i, v) in sync { t[i] = v }
        for (j, i) in data.enumerated() { t[i] = FtCode.gray4[Int(c[2 * j] * 2 + c[2 * j + 1])] }
        return t
    }

    /// Ordered search: the clearest bits are taken as good and up to three second thoughts are tried. Only the nearest word counts, and only if the CRC matches.
    func search(_ llr: [Float]) -> [UInt8]? {
        let order = (0..<240).sorted { abs(llr[$0]) > abs(llr[$1]) }, n = rows.count
        var g = rows, rank = 0, hard = Word(), pivot = [Int]()
        for i in 0..<240 where llr[i] > 0 { hard[i / 64] |= 1 << UInt64(i % 64) }
        for c in order {
            guard let p = (rank..<n).first(where: { Self.bit(g[$0], c) }) else { continue }
            g.swapAt(rank, p); let r = g[rank]
            for j in 0..<n where j != rank && Self.bit(g[j], c) { g[j] ^= r }
            pivot.append(c); rank += 1; if rank == n { break }
        }
        guard rank == n else { return nil }
        let cost = pivot.map { abs(llr[$0]) }
        let e = (0..<n).reduce(hard) { Self.bit(hard, pivot[$1]) ? $0 ^ g[$1] : $0 }      // where the starting word contradicts what was received
        var tab = [Float](repeating: 0, count: 30 * 256)
        for b in 0..<30 { for v in 1..<256 { let q = v.trailingZeroBitCount; tab[b * 256 + v] = tab[b * 256 + (v & (v - 1))] + abs(llr[8 * b + q]) } }
        var best: (Float, Word) = (.infinity, e)
        tab.withUnsafeBufferPointer { t in g.withUnsafeBufferPointer { g in
            @inline(__always) func dist(_ w: Word) -> Float {
                var d: Float = 0, o = 0
                for q in 0..<4 { var x = w[q]; for _ in 0..<(q == 3 ? 6 : 8) { d += t[o + Int(x & 255)]; x >>= 8; o += 256 }; if d >= best.0 { return d } }
                return d
            }
            @inline(__always) func look(_ w: Word) { let d = dist(w); if d < best.0 { best = (d, w) } }
            look(e)
            for a in stride(from: n - 1, through: 0, by: -1) {
                let x = e ^ g[a]; look(x)
                for b in stride(from: a - 1, through: 0, by: -1) {
                    // the base bits are in order of confidence: from here on, changing one's mind costs more than the best already found
                    if cost[a] + cost[b] >= best.0 { break }
                    let y = x ^ g[b]; look(y)
                    for c in stride(from: b - 1, through: 0, by: -1) { if cost[a] + cost[b] + cost[c] >= best.0 { break }; look(y ^ g[c]) }
                }
            }
        } }
        let w = best.1 ^ hard, out = (0..<240).map { Self.bit(w, $0) ? UInt8(1) : 0 }
        return ldpc.good(out) ? out : nil
    }

    private static let shortTable =
        "5465900A0E8A5794A601324302354A035371045A79053F80067C8A08166C0B1C9F0C128E0D18910F8395102C5D11292F13258114215E15649A17478D19595F1A69991B243A1D3BA61E347E1F3D4D2054" +
        "6F22619B26627F274C8F28375C2A939E2B52942D316D2E4656304E8B336568363F6038517D3975A43C4B6B273E84406E76184192425086445B72457BA24858984F638255707C63679D6A738574788C77" +
        "A1A5407A89225987888AA35D909F2382963E97A46899A0016AA6028498030B690412A005355B066D8D076F71083688093D5C0A28650C1E920D25520E1D5F012F8302088B033A82046073057781063C94" +
        "075FA302233809434F0A4B7A0B11790C89910D24980E0F9B0F868F106A7D0B6A9D12637613325E147E9E152987161847172A88166DA119272E1A2D371B4D521C49A61D454C1E6C961F5B920E20932123" +
        "6B22676F085E7A0D469720258E03265719335C283948156C99171A8E2B2C301E2B3E072D9A102E9501354B212CA031569D13509F33748A345C62060C2F365365183766383F78113952269AA23B4A9735" +
        "90A43D55753E425A3071914041801B1D413A3F86094A53446D71293D45243C9B2A4090285A821C6E87143B70466E7C364C69044D6F4E688F42435B50515832658447617848839E54858D055563315985" +
        "57848C225868596993064C66121FA334608C5D66A54F68A551647E5F7998617B99256272085B9B6472A0021A1C5D74964467A64E757D566B7F043B88092561071E4B509499498AA40A276727929C3081" +
        "880511337095A10B187E01464E0E71760A778D0D21691339590C1938101236547CA21429860F2D5273767B808B957F9C9F158D9817829C03A0A4165A6E233D6D1F579E2A3C6A898C9D1B727C203E7D22" +
        "2680287B8B1D42562434A12B3F852E496C2C87922F737F314A743A667A3755843241964391A235474D45588E44485D09405F5C5E6F515377628FA3494F6023818363649707709F75899C78939A6B79A5"
    private static let longTable =
        "396486386388010C0F021748038589045D7D05448B06263707284E081E5409117A0A225F0B248A0D5A840E3275103953121679133C5914626B15253D181A4B1958731B317F1C4A771D6F721F5B812060" +
        "681E2182234187292A572C6C832D5E652D2E612F66863040681333741434433568710C36673A42583E507C3F464749727B4C55804D6A6D2E4F7E3D516E525C7856697042647617338801283502495103" +
        "3F82044488053C4E06488307737C085978090F2C0A165D0B31640D37500E4C5F10366F11296E12458B1518741927471A455A1B65851C407E1D5E671F3839205B66212381222F80245675254A4B264F6A" +
        "2A527B2B4D6330465C326D763470773A3E6C3B548639417A436171537F8755797D578489606269496B8A015359022946032383046F80051D6306191F07136001276E02077503316D04516005646C0633" +
        "7C0214840850890938430A3F660B10650C737A0D20800E0F820E46630B3345115969125363132C4F146A850A157B16173D10163C18267219252A1A2B341B44471C418B1D3E451E5C7E1F4E7B0D2C4E21" +
        "287807227704234D0C243419628805188501505B21606122295B2025751A487D13414B2D83882E37462F303206305E034A4F27327E17767F152471354D861E3637112E87095C663955573A7D8A3B4C5D" +
        "3C426B2F848A1D55832B496C404B811C26353D6A7A3847721B39783E438236687608447348566F494A5E3169712A5679283B6D23585F1F6B703A4057444F680105790F525D1258745254770747670450" +
        "5E3F5154424C89537C815A7074596F860615780310190C1C832D5F6E115D7C61797F62678708638A29658B0D18690E356B0A40620B234E5A6467094865124A5C0F495702587114375513436E1A1B5F16" +
        "32721D31512034531E254D278087178082244C7E21848B225976263A7F1F367D28464B296D742B3C3F2C54562A2F3E2D525A2B2E5B30707A3366853B3D6C4175893842603B456827457761737B6A6F81"
}

/// FST4 and FST4W: 160 four-tone symbols, durations from 15 to 300 seconds. The start of the slot is unknown: synchronisation is searched at every instant.
final class Fst4Decoder {
    /// One slot: nominal duration, samples per symbol at 8 kHz, stretch of band searched.
    struct Turn { let secs: Int, sym: Double, lo: Double, hi: Double, wspr: Bool, plain: Bool }
    static let turns = [Turn(secs: 15, sym: 480, lo: 200, hi: 3200, wspr: false, plain: true), Turn(secs: 30, sym: 1120, lo: 200, hi: 3200, wspr: false, plain: true),
                        Turn(secs: 60, sym: 2592, lo: 200, hi: 3200, wspr: false, plain: true), Turn(secs: 120, sym: 8200 / 1.5, lo: 200, hi: 3200, wspr: true, plain: true),
                        Turn(secs: 300, sym: 14336, lo: 1000, hi: 2000, wspr: true, plain: true)]
    /// Occupied width (Hz), for the recogniser; nil if it is not one of these modes.
    static func width(_ mode: String) -> Double? {
        guard mode.hasPrefix("FST4"), let n = mode.split(separator: "-").last.flatMap({ Int($0) }), let t = turns.first(where: { $0.secs == n }) else { return nil }
        return 4 * FS / t.sym
    }

    /// Correlator for one slot: each spectrum row is added at once to all the starts it may belong to, so it need not be stored.
    private final class Search {
        static let div = 4, span = 159 * div + 1
        let t: Turn, cols: Int, spec: Spec, space: Double
        private var acc: [Float], row = 0, idx: [Int]
        var tried: [(f: Double, at: Double)] = []
        init(_ t: Turn) {
            self.t = t; space = FS / t.sym; spec = Spec.fitting(Int(t.sym), pad: 2); cols = Int((t.hi - t.lo) / (space / 2)) - 6
            acc = [Float](repeating: 0, count: Self.span * cols)
            let hz = spec.hz, step = space / 2; idx = (0..<cols + 6).map { Int(((t.lo + Double($0) * step) / hz).rounded()) }
        }
        /// Places (start in absolute samples, tone 0) where synchronisation emerges, strongest first.
        func run(_ buf: [Float], _ base: Int) -> [(at: Double, f: Double, score: Float)] {
            var out: [(at: Double, f: Double, score: Float)] = []; let len = Int(t.sym), n = vDSP_Length(cols), need = Fst4Decoder.weak * 40
            while true {
                let at = Int(Double(row) * t.sym / Double(Self.div)) - base
                guard at + len <= buf.count else { break }
                guard at >= 0 else { row += 1; continue }
                let p = buf.withUnsafeBufferPointer { spec.power($0.baseAddress! + at, len) }, v = idx.map { p[$0] }
                var s = [Float](repeating: 1e-20, count: cols), w = [[Float]](repeating: s, count: 4)
                v.withUnsafeBufferPointer { v in
                    for k in 0..<4 { vDSP_vadd(s, 1, v.baseAddress! + 2 * k, 1, &s, 1, n) }
                    for k in 0..<4 { vDSP_vdiv(s, 1, v.baseAddress! + 2 * k, 1, &w[k], 1, n) }
                }
                acc.withUnsafeMutableBufferPointer { a in
                    for (k, tone) in Fst4Code.sync { let s = row - k * Self.div; if s >= 0 { let q = a.baseAddress! + (s % Self.span) * cols; vDSP_vadd(q, 1, w[tone], 1, q, 1, n) } }
                    let first = row - Self.span + 1
                    if first >= 0 {
                        let q = a.baseAddress! + (first % Self.span) * cols
                        for c in 0..<cols where q[c] > need { out.append((Double(first) * t.sym / Double(Self.div), t.lo + Double(c) * space / 2, q[c] / 40)) }
                        vDSP_vclr(q, 1, n)
                    }
                }
                row += 1
            }
            var best: [(at: Double, f: Double, score: Float)] = []
            for c in out.sorted(by: { $0.score > $1.score }) where !best.contains(where: { abs($0.f - c.f) < 0.8 * space && abs($0.at - c.at) < 0.6 * t.sym }) { best.append(c); if best.count >= 40 { break } }
            return best
        }
    }

    nonisolated(unsafe) static var weak: Float = 0.37
    private var buf: [Float] = [], base = 0
    private let searches: [Search], text = FtText(), keep: Int
    private var told: [(String, String, Double)] = [], nextID: Int

    init(_ secs: [Int] = turns.map(\.secs)) {
        let t = Self.turns.filter { secs.contains($0.secs) }
        nextID = 7_000_001 + 100_000 * (Self.turns.firstIndex { $0.secs == secs.first } ?? 0); searches = t.map(Search.init); keep = Int(162 * t.map(\.sym).max()! + 3 * FS); buf.reserveCapacity(keep + 40000)
    }

    func push(_ x: [Float]) -> [Reading] {
        buf += x
        if buf.count > keep { base += buf.count - keep; buf.removeFirst(buf.count - keep) }
        var rms: Float = 0; vDSP_rmsqv(x, 1, &rms, vDSP_Length(x.count))
        var out: [Reading] = []
        for s in searches {
            let places = s.run(buf, base)
            guard rms > 1e-6 else { continue }
            var tries = 0
            for p in places {
                // around a message just read the synchronisation repeats
                if s.tried.contains(where: { abs($0.f - p.f) < 3.5 * s.space && abs($0.at - p.at) < 6 * s.t.sym }) { continue }
                tries += 1; if tries > 10 { break }
                guard let r = attempt(s, p.at, p.f) else { continue }
                s.tried.append((p.f, p.at))
                if told.contains(where: { $0.0 == r.mode && $0.1 == r.text && abs($0.2 - r.start) < 0.5 * Double(s.t.secs) }) { continue }
                told.append((r.mode, r.text, r.start)); out.append(r)
            }
            s.tried.removeAll { Double(base + buf.count) - $0.at > 400 * FS }
        }
        told.removeAll { Double(base) / FS - $0.2 > 60 }
        return out
    }

    private func attempt(_ s: Search, _ at: Double, _ f0: Double) -> Reading? {
        // baseband at about 32 samples per symbol, tone 2 at zero; one symbol of margin on each side
        let sym = s.t.sym, step = Int(sym / 32), rate = FS / Double(step), T = sym / Double(step), len = Int(T), w = 3 * step
        let a = Int(at - sym) - base - w / 2, n = Int(162 * sym) + w + step
        var x = [Float](repeating: 0, count: n)
        let i0 = max(0, -a), i1 = min(n, buf.count - a); guard i0 < i1 else { return nil }
        for i in i0..<i1 { x[i] = buf[a + i] }
        let z = baseband(x, f0 + 2 * s.space, hann(w).map { $0 * 2 / Float(w) }, step: step), origin = Int(T.rounded())
        guard z.count >= origin + Int(160 * T) else { return nil }
        // the phase of each tone is measured from the start of the message: this way the symbols add up with each other
        let total = Int(160 * T) + 1, starts = (0..<160).map { Int((Double($0) * T).rounded()) }
        let refs: [[C]] = (0..<4).map { t in (0..<total).map { i in let p = -2 * Double.pi * Double(t - 2) * Double(i) / T; return C(re: Float(cos(p)), im: Float(sin(p))) } }
        func shifted(_ df: Double) -> [C] {
            var r = C(re: 1, im: 0); let p = -2 * Double.pi * df / rate, d = C(re: Float(cos(p)), im: Float(sin(p)))
            return z.indices.map { i in
                if i & 255 == 0 { let q = p * Double(i); r = C(re: Float(cos(q)), im: Float(sin(q))) }
                let v = z[i] * r; r = r * d; return v
            }
        }
        func dot(_ y: UnsafeBufferPointer<C>, _ d: Int, _ k: Int, _ t: Int) -> C {
            let i = starts[k], j = origin + d + i; guard j >= 0, j + len <= y.count, i + len <= total else { return C() }
            return refs[t].withUnsafeBufferPointer { r in
                var re: Float = 0, im: Float = 0
                for q in 0..<len { let v = y[j + q], u = r[i + q]; re += v.re * u.re - v.im * u.im; im += v.re * u.im + v.im * u.re }
                return C(re: re, im: im)
            }
        }
        func strength(_ y: [C], _ d: Int) -> Float {
            y.withUnsafeBufferPointer { y in
                var e: Float = 0
                for w in 0..<5 { var c = C(); for q in 0..<8 { c = c + dot(y, d, 38 * w + q, Fst4Code.costas[w % 2][q]) }; e += c.mag2 }
                return e
            }
        }
        var best: (e: Float, d: Int, f: Double) = (0, 0, 0)
        for q in -4...4 { let f = Double(q) * 0.08 * s.space, y = shifted(f); for d in stride(from: -8, through: 8, by: 2) { let e = strength(y, d); if e > best.e { best = (e, d, f) } } }
        let c = best
        for q in [-0.04, 0, 0.04] { let f = c.f + q * s.space, y = shifted(f); for d in c.d - 1...c.d + 1 { let e = strength(y, d); if e > best.e { best = (e, d, f) } } }
        let y = shifted(best.f)
        let cs: [[C]] = y.withUnsafeBufferPointer { y in (0..<160).map { k in (0..<4).map { dot(y, best.d, k, $0) } } }
        // how much the known words, summed in phase, exceed the tones that must be silent there
        var quiet: Float = 1e-20, right = 0
        for (k, t) in Fst4Code.sync { let m = cs[k].map(\.mag2); for q in 0..<4 where q != t { quiet += m[q] / 120 }; if m[t] >= m.max()! { right += 1 } }
        let force = best.e / 40 / quiet
        if Tune.on { Tune.note(String(format: "prova %d s %.1f Hz forza %.2f giusti %d", s.t.secs, f0 + best.f, force, right)) }
        guard force > 7, right >= 16 else { return nil }
        let all = Self.metrics(cs)
        // the deep search always finds something: it counts only on clear synchronisation (real ones from 10.9 and 20 up, a false one at 8.1 and 16)
        for deep in force > 9.5 && right >= 18 ? [false, true] : [false] { for m in all { for wspr in [true, false] where wspr ? s.t.wspr : s.t.plain {
            let code = wspr ? Fst4Code.short : Fst4Code.long; var soft = m, bits: [UInt8]?
            if !deep { bits = code.ldpc.decode(m) } else {
                bits = code.search(m)
                if bits == nil { _ = code.ldpc.decode(m, rounds: 2) { soft = zip(soft, $0).map(+) }; bits = code.search(soft) }
            }
            guard let b = bits else { continue }
            let tn = Fst4Code.tones(b); var sg: Float = 0, no: Float = 1e-20, agree: Float = 0, sum: Float = 1e-20, wrong = 0
            for k in 0..<160 { for q in 0..<4 { if q == tn[k] { sg += cs[k][q].mag2 } else { no += cs[k][q].mag2 / 3 } } }
            for i in 0..<240 { sum += abs(m[i]); agree += b[i] == 1 ? m[i] : -m[i]; if (all[0][i] > 0) != (b[i] == 1) { wrong += 1 } }
            let snr = Int((10 * log10(max(Double(sg / no) - 1, 0.01)) - 10 * log10(2500 / s.space)).rounded()), start = (at + Double(best.d * step)) / FS, f = f0 + best.f
            if Tune.on { Tune.note(String(format: "FST4%@-%d forza %.1f giusti %d %@ fit %.2f errori %d snr %d", wspr ? "W" : "", s.t.secs, force, right, deep ? "a fondo" : "diretto", agree / sum, wrong, snr)) }
            defer { nextID += 1 }
            if wspr {
                guard let l = text.beacon(Array(b[0..<50])) else { continue }
                var r = Reading(id: nextID, mode: "FST4W-\(s.t.secs)", start: start, freq: f, snr: snr, text: l.text, from: l.call, to: nil, grid: l.grid)
                r.power = l.dbm; return r
            }
            guard let l = text.read((0..<77).map { b[$0] ^ FtCode.mask4[$0] }, sure: !deep) else { continue }
            return Reading(id: nextID, mode: "FST4-\(s.t.secs)", start: start, freq: f, snr: snr, text: l.text, from: l.from, to: l.to, grid: l.grid)
        } } }
        return nil
    }

    /// Likelihoods of the 240 bits, summing 1, 2, 4 and 8 symbols in phase.
    static func metrics(_ cs: [[C]]) -> [[Float]] {
        let known = Dictionary(uniqueKeysWithValues: Fst4Code.sync)
        // tones in bit order; where the symbol is known the four hypotheses are the same
        let v: [[C]] = (0..<160).map { k in FtCode.gray4.map { cs[k][known[k] ?? $0] } }
        func sums(_ a: Int, _ n: Int) -> [C] { (a..<a + n).reduce([C()]) { s, k in s.flatMap { c in v[k].map { c + $0 } } } }
        func bits(_ m: [Float]) -> [Float] {        // powers of 4^n hypotheses → difference between the best with 1 and the best with 0
            let nb = m.count.trailingZeroBitCount; var one = [Float](repeating: 0, count: nb), nul = one
            for i in m.indices { for b in 0..<nb { if i >> (nb - 1 - b) & 1 == 1 { one[b] = max(one[b], m[i]) } else { nul[b] = max(nul[b], m[i]) } } }
            return (0..<nb).map { one[$0].squareRoot() - nul[$0].squareRoot() }
        }
        return [1, 2, 4, 8].map { g in
            var l: [Float] = []; l.reserveCapacity(320)
            for a in stride(from: 0, to: 160, by: g) {
                if g < 8 { l += bits(sums(a, g).map(\.mag2)); continue }
                // 65536 hypotheses: the best of each row and each column is enough
                let p = sums(a, 4), q = sums(a + 4, 4); var row = [Float](repeating: 0, count: 256), col = [SIMD16<Float>](repeating: .zero, count: 16)
                let qr = (0..<16).map { i in SIMD16<Float>((0..<16).map { q[16 * i + $0].re }) }, qi = (0..<16).map { i in SIMD16<Float>((0..<16).map { q[16 * i + $0].im }) }
                for i in 0..<256 {
                    var top = SIMD16<Float>.zero
                    for j in 0..<16 { let re = qr[j] + p[i].re, im = qi[j] + p[i].im, m = re * re + im * im; top.replace(with: m, where: m .> top); col[j].replace(with: m, where: m .> col[j]) }
                    row[i] = top.max()
                }
                l += bits(row) + bits((0..<256).map { col[$0 / 16][$0 % 16] })
            }
            let d = Fst4Code.data.flatMap { [l[2 * $0], l[2 * $0 + 1]] }
            let s = 2.83 / max((d.reduce(Float(0)) { $0 + $1 * $1 } / 240).squareRoot(), 1e-20)
            return d.map { $0 * s }
        }
    }
}

/// Slotted modes recognised only by reading them: occupied width, for the recogniser.
enum SlowWidth {
    static func has(_ mode: String) -> Bool { mode.hasPrefix("FST4") || mode.hasPrefix("Q65-") || mode == "JT4" }
    static func of(_ r: Reading) -> Double? { r.mode == "JT4" ? Jt4Decoder.width(r.detail) : Q65Decoder.width(r.mode, r.detail) ?? Fst4Decoder.width(r.mode) }
}
