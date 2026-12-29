import Foundation

/// Modes that find their own signals (slots, preambles, error checks), imposed on a hand-picked band.
/// The same decoders as in `Detector`, but fresh ones that see only that band: a strong neighbour no longer covers a weak signal.
final class SelfReader {
    static let groups: [(group: String, names: [String])] = [
        ("Segnali deboli", ["FT8", "FT4"] + Js8.modes + ["WSPR", "JT65", "JT9", "JT4"] + Fst4Decoder.turns.map { "FST4-\($0.secs)" } + Fst4Decoder.turns.filter(\.wspr).map { "FST4W-\($0.secs)" } + Q65Decoder.turns.map { "Q65-\($0.secs)" } + ["MSK144"]),
        ("Pacchetti e ARQ", ["Packet 300", "Packet 1200", PactorReader.mode, Pactor3Reader.mode, SitorAReader.mode, Ardop.mode]),
        ("Navi e aerei", ["DSC", "HFDL", "SELCAL"]),
        ("ALE e chiamate selettive", ["ALE 2G", "Selcall HF", "MPT1327"]),
        ("Segnali orari e radiofari", TimeStation.all.map(\.name) + ["CHU", "IBP", "NDB", "DGPS", "EFR"]),
    ]
    static func handles(_ m: String) -> Bool { m == MilReader.mode || m == Mil110C.mode || groups.contains { $0.names.contains(m) } }
    /// These need everything around them, or sit at fixed places: the band only says where to look.
    private static func whole(_ m: String) -> Bool { ["Packet 1200", "HFDL", "SELCAL", "ALE 2G", "NDB", "MPT1327", "MSK144", "DGPS", MilReader.mode, Mil110C.mode, Pactor3Reader.mode].contains(m) || TimeStation.all.contains { $0.name == m } }
    static func width(_ m: String) -> Double? {
        if let s = SyncMode.all.first(where: { $0.name == m }) { return m == "JT65" ? 178 : s.width }
        if let w = Fst4Decoder.width(m) ?? Q65Decoder.width(m, "A") { return w }
        return ["JT4": 20, "Packet 300": 500, "Packet 1200": 1400, "DSC": 270, "HFDL": 2400, "SELCAL": 1400, "ALE 2G": 2000, "MPT1327": 1200, "MSK144": 2000, Ardop.mode: 200, "Selcall HF": 270, MilReader.mode: 2400, Mil110C.mode: 2400, Pactor3Reader.mode: 2200, PactorReader.mode: 300, SitorAReader.mode: 270, "EFR": 540, "DGPS": 240, "CHU": 300, "IBP": 50, "NDB": 120][m] ?? (handles(m) ? 40 : nil)
    }

    private let step = Int(ModeDetector.period * FS), mode: String, lo: Double, hi: Double, read: ([Float], Double) -> [Reading]
    private var wait: [Float], at: Int, filter: Shifter?, rows: [(id: Int, text: String)] = []
    /// `audio` ends at the absolute sample `now`.
    init(_ m: String, lo: Double, hi: Double, audio: [Float], now: Int) {
        mode = m; self.lo = lo; self.hi = hi; wait = audio; at = now - audio.count; read = Self.reader(m, near: (lo + hi) / 2)
        filter = Self.whole(m) || hi - lo > 1800 ? nil : Shifter(lo - 60, hi + 60, 0)
    }
    /// The past is caught up a little at a time: the recognition of everything else waits for this.
    func push(_ x: [Float]) -> String {
        wait += x; let t0 = Date()
        while wait.count >= step, Date().timeIntervalSince(t0) < 0.8 {
            let c = Array(wait[..<step]); wait.removeFirst(step); at += step
            for r in read(filter.map { floor($0.push(c)) } ?? c, Double(at) / FS) where Self.whole(mode) || filter != nil || r.freq > lo - 80 && r.freq < hi + 80 { note(r) }
        }
        return rows.map(\.text).joined(separator: "\n")
    }
    private var seed: UInt32 = 1
    /// A little noise in place of the silence left by the filter: the decoders compare a signal with what surrounds it.
    private func floor(_ x: [Float]) -> [Float] {
        let a = 0.3 * (x.reduce(Float(0)) { $0 + $1 * $1 } / Float(max(1, x.count))).squareRoot()
        return x.map { seed = seed &* 1664525 &+ 1013904223; return $0 + a * (Float(seed >> 8) / 8388608 - 1) }
    }
    private func note(_ r: Reading) {
        guard !r.text.isEmpty else { return }
        let slots = Self.groups[0].names.contains(mode), t = slots ? String(format: "%@ dB %4.0f Hz  ", r.snr.map { String(format: "%+3d", $0) } ?? "  –", r.freq) + r.text : r.text
        if let i = rows.firstIndex(where: { $0.id == r.id }) { rows[i].text = t } else { rows.append((r.id, t)); if rows.count > 100 { rows.removeFirst() } }
    }

    private static func reader(_ m: String, near f: Double) -> ([Float], Double) -> [Reading] {
        func only(_ r: [Reading]) -> [Reading] { r.filter { $0.mode == m } }
        if m == "FT8" || m == "FT4" {
            let d = FtDecoder(m, text: FtText()); var n = 0
            return { x, _ in d.push(x).map { n += 1; return Reading(id: n, mode: m, start: $0.start, freq: $0.freq, snr: $0.snr, text: $0.text, from: $0.from, to: $0.to, grid: $0.grid) } }
        }
        if m.hasPrefix("JS8") { let d = FtDecoder(m), t = Js8(); return { x, _ in d.frames(x).compactMap { t.add($0) } } }
        if m.hasPrefix("FST4"), let s = m.split(separator: "-").last.flatMap({ Int($0) }) { let d = Fst4Decoder([s]); return { x, _ in only(d.push(x)) } }
        if m.hasPrefix("Q65"), let t = Q65Decoder.turns.first(where: { m == "Q65-\($0.secs)" }) { let d = Q65Decoder(t); return { x, _ in d.push(x) } }
        switch m {
        case "WSPR": let d = WsprDecoder(); return { x, _ in d.push(x).read }
        case "JT65", "JT9": let d = JtDecoder(m); return { x, _ in d.push(x).read }
        case "JT4": let d = Jt4Decoder(); return { x, _ in d.push(x) }
        case "Packet 300", "Packet 1200": let d = PacketDecoder(); return { x, t in only(d.push(x, now: t)) }
        case PactorReader.mode, SitorAReader.mode: let d = ArqReaders(); return { x, t in only(d.push(x, now: t).reads) }
        case Pactor3Reader.mode: let d = Pactor3Reader(); return { x, t in d.push(x, now: t).reads }
        case Mil110C.mode: let d = Mil110CReader(); return { x, t in d.push(x, now: t).reads }
        case "ALE 2G": let d = AleDecoder(); return { x, t in d.push(x, now: t) }
        case "SELCAL": let d = SelcalDecoder(); return { x, t in d.push(x, now: t) }
        case "Selcall HF": let d = SelcallHf(); return { x, t in d.push(x, now: t) }
        case "CHU": let d = ChuDecoder(); return { x, t in d.push(x, now: t) }
        case "MPT1327": let d = Mpt1327(); return { x, t in d.push(x, now: t) }
        case "MSK144": let d = Msk144(); return { x, t in d.push(x, now: t) }
        case Ardop.mode: let d = Ardop(); return { x, t in d.push(x, now: t) }
        case "IBP": let d = IbpReader(); return { x, t in d.push(x, now: t) }
        default: break
        }
        // the others look back further than the piece that has just arrived
        var past: [Float] = []; let spec = Spec(Psd.n)
        func keep(_ x: [Float]) { past += x; if past.count > Int(150 * FS) { past.removeFirst(past.count - Int(150 * FS)) } }
        func recent(_ s: Double) -> [Float] { Array(past.suffix(Int(s * FS))) }
        switch m {
        case MilReader.mode:
            // a transmission already under way is entered from its frame, when no preamble has been heard
            let d = MilReader(); return { x, t in keep(x); let r = d.push(x, now: t).reads; if d.now == nil, past.count > Int(12 * FS) { d.late(recent(40), now: t) }; return r }
        case "HFDL":
            let log = HfdlLog(); var told: [HfdlFrame] = [], n = 0
            return { x, t in
                keep(x); let y = recent(10), from = t - Double(y.count) / FS; told.removeAll { $0.start < t - 60 }
                return HfdlDecoder.decode(y).compactMap { f in
                    let g = HfdlFrame(start: from + f.start, rate: f.rate, bytes: f.bytes)
                    if told.contains(where: { $0.bytes == g.bytes && abs($0.start - g.start) < 0.3 }) { return nil }
                    told.append(g); guard let q = log.read(g.bytes, start: g.start, rate: g.rate) else { return nil }
                    n += 1; return Reading(id: n, mode: m, start: g.start, freq: 1440, snr: nil, text: q.text, from: nil, to: nil, grid: nil)
                }
            }
        case "DSC":
            var told: [(String, Double)] = [], n = 0
            return { x, t in
                keep(x); let y = recent(14), from = t - Double(y.count) / FS; guard y.count > Int(5 * FS) else { return [] }
                let c = ForcedReader.pair(Psd(recent(10), spec), f - 135, f + 135).0; told.removeAll { $0.1 < t - 60 }
                return Dsc.read(y, near: c).compactMap { c in
                    let s = from + c.start; if told.contains(where: { $0.0 == c.text && abs($0.1 - s) < 1.5 }) { return nil }
                    told.append((c.text, s)); n += 1; return Reading(id: n, mode: m, start: s, freq: c.freq, snr: nil, text: c.text, from: c.from, to: c.to, grid: nil)
                }
            }
        case "NDB": let d = NdbDecoder(); return { x, t in keep(x); return d.push(Psd(recent(10), spec), now: t, history: recent).reads }
        case "EFR", "DGPS":
            let e = EfrDecoder(), g = MskDecoder()
            return { x, t in keep(x); let y = recent(10), p = Psd(y, spec); return m == "EFR" ? e.push(y, p, now: t).reads : g.push(y, p, now: t).reads }
        default:
            // WWVH has the same code as WWV and is told apart by its ticks
            let d = TimeCodes(); return { x, t in keep(x); return d.push(Psd(recent(10), spec), now: t, history: recent).reads.filter { $0.mode == m || m == "WWV" && $0.mode == "WWVH" } }
        }
    }
}

/// QPSK: the code (K=5, polynomials 0x17 and 0x19) undone one symbol at a time, for a given rotation and sense of the phase.
struct QpskCode {
    private static let out: [UInt8] = (0..<32).map { UInt8(($0 & 0x17).nonzeroBitCount & 1 | (($0 & 0x19).nonzeroBitCount & 1) << 1) }
    let turn: Int, flip: Bool
    private var cost = [Float](repeating: 0, count: 16), path = [UInt64](repeating: 0, count: 16), n = 0, reg: UInt32 = 1, synced = false
    private(set) var fit: Float = 0, sense: Float = 0, text = ""
    init(_ t: Int, _ f: Bool) { turn = t; flip = f }
    /// `u`: phase difference, unit length. A zero is a reversal, as in PSK31.
    mutating func push(_ u: C) {
        let a = flip ? u.conj : u, v = [a, C(re: -a.im, im: a.re), C(re: -a.re, im: -a.im), C(re: a.im, im: -a.re)][turn]
        let s: [Float] = [-v.re, v.im * -1, v.re, v.im]          // 180°, 270°, 0°, 90°
        var c = [Float](repeating: 0, count: 16), p = [UInt64](repeating: 0, count: 16)
        for to in 0..<16 {
            let a = to >> 1, b = a | 8, x = cost[a] + s[Int(Self.out[a << 1 | to & 1])], y = cost[b] + s[Int(Self.out[b << 1 | to & 1])]
            c[to] = max(x, y); p[to] = (x >= y ? path[a] : path[b]) << 1 | UInt64(to & 1)
        }
        let top = c.max()!; fit = fit * 0.98 + top * 0.02; for i in 0..<16 { cost[i] = c[i] - top }; path = p; n += 1
        guard n > 40 else { return }
        let bit = path[c.firstIndex(of: top)!] >> 39 & 1; reg = reg << 1 | UInt32(bit)
        if reg & 3 == 0 {
            let w = reg >> 2; reg = 1
            if synced, w > 1 { let k = String(String(w, radix: 2).dropFirst().drop { $0 == "0" }); if !k.isEmpty { let c = Psk.vari[k]; sense += ((c == nil ? 0 : 1) - sense) * 0.03; text.append(c ?? "·") }; if text.count > 4000 { text = String(text.suffix(3000)) } }
            synced = true
        } else if reg > 1 << 20 { reg = 1; synced = false }
    }
}
