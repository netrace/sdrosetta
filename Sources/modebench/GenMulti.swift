import Foundation
@testable import ModeCore

// MARK: signals

/// MT63: 64 idle or nearly idle symbols at head and tail, as real programs do. `f` is the centre.
func mt63(_ w: Int, long: Bool, _ f: Double, _ text: String) -> [Float] {
    let (T, N, df) = Mt63.plan(w), L = long ? 64 : 32, dl = Mt63.delays[L]!, win = Mt63.shape(N)
    let codes = [Int](repeating: 0, count: L) + text.utf8.flatMap { $0 > 127 ? [127, Int($0) & 127] : [Int($0)] } + [Int](repeating: 0, count: L)
    // bit 1: the phase continues; bit 0: it inverts
    let bits = codes.map { c in (0..<64).map { i in ((c & 63 & ~i).nonzeroBitCount + c >> 6) & 1 == 1 } }
    var o = [Float](repeating: 0, count: (codes.count + 1) * T + N), g = RNG(s: UInt64(f * 100))
    for i in 0..<64 {
        let a = 2 * Double.pi * (f + (Double(i) - 31.5) * df) / fs, p0 = Double(i * i) * 0.7; var s: Float = 1
        for m in codes.indices {
            if !(m >= dl[i] ? bits[m - dl[i]][i] : g.i(2) == 0) { s = -s }
            let at = m * T + (i & 1) * T / 2
            for k in 0..<N { o[at + k] += s * win[k] * Float(cos(a * Double(at + k) + p0)) }
        }
    }
    return o
}
func pskR(_ mode: String, _ f: Double, _ text: String) -> [Float] {
    let (R, depth): (Double, Int) = ["PSK63F": (62.5, 0), "PSK125R": (125, 40), "PSK250R": (250, 80), "PSK500R": (500, 160)][mode]!
    var b: [Int] = (0..<Int(R)).map { ($0 + 1) % 2 }
    for c in [UInt8(0)] + Array(text.utf8) { b += String(Varicode.mfsk[Int(c)], radix: 2).map { $0 == "1" ? 1 : 0 } }
    b += [Int](repeating: 1, count: Int(R))
    var r = 0; let g = b.map { x -> (Int, Int) in r = (r << 1 | x) & 127; return ((r & 0x6d).nonzeroBitCount & 1, (r & 0x4f).nonzeroBitCount & 1) }
    let s = g.indices.flatMap { [$0 >= depth ? g[$0 - depth].0 : 0, g[$0].1] }, T = fs / R
    var ph = [Float](repeating: 1, count: 1); for x in s { ph.append(x == 1 ? ph.last! : -ph.last!) }
    return (0..<Int(Double(s.count) * T)).map { k in
        let x = Double(k) / T, a = Int(x), w = Float(0.5 - 0.5 * cos(.pi * (x - Double(a))))
        return (ph[a] * (1 - w) + ph[a + 1] * w) * Float(cos(2 * .pi * f / fs * Double(k)))
    }
}
func throbWave(_ mode: String, _ f: Double, _ text: String) -> [Float] {
    let p = Throb.plan(mode)!, inv = Dictionary(uniqueKeysWithValues: (p.x ? Throb.pairsX : Throb.pairs).map { ($0.value, $0.key) })
    let up = Dictionary(uniqueKeysWithValues: Throb.shifted.map { ($0.value, $0.key) }); var q: [Int] = [], idle = true
    func rest(_ space: Bool) { q.append(p.x ? inv[space != idle ? "␀" : " "]! : inv[space ? " " : "␀"]!); if p.x { idle.toggle() } }
    for _ in 0..<4 { rest(false) }
    for c in text.uppercased() {
        if !p.x, let k = up[String(c)] { q += [inv["⇧"]!, k] } else if c != " ", let k = inv[c] { q.append(k) } else { rest(true) }
    }
    rest(false); let w = Throb.pulse(p, p.T)
    return q.flatMap { k -> [Float] in
        let a = [k >> 4, k & 15].map { 2 * Double.pi * (f + (Double($0 - 1) - Double(p.n - 1) / 2) * p.gap) / fs }
        return (0..<p.T).map { w[$0] * Float(sin(a[0] * Double($0)) + sin(a[1] * Double($0))) }
    }
}
/// Signal of `mode` lasting about `dur` seconds, with the text sent.
func multi(_ mode: String, _ f: Double, _ dur: Double, _ r: inout RNG) -> (x: [Float], text: String) {
    let rate: Double = mode.hasPrefix("MT63") ? Double(mode.dropFirst(5).prefix { $0.isNumber })! / 100 : mode.hasPrefix("PSK") ? PskR.plan(mode)!.R / 16 : fs / Double(Throb.plan(mode)!.T)
    let s = Array(String(repeating: quotes, count: 12)), i = r.i(60), t = String(s[i..<i + max(20, Int(dur * rate))])
    if mode.hasPrefix("MT63") { return (mt63(Int(mode.dropFirst(5).prefix { $0.isNumber })!, long: mode.hasSuffix("L"), f, t), t) }
    return (mode.hasPrefix("PSK") ? pskR(mode, f, t) : throbWave(mode, f, t), t)
}

// MARK: measurements

func hear(_ x: [Float]) -> (reads: [Reading], names: [Signal]) {
    let d = ModeDetector(sampleRate: fs); var got: [Int: Reading] = [:], sig: [Int: Signal] = [:]
    d.onRead = { got[$0.id] = $0 }
    for k in stride(from: 0, to: x.count, by: 4000) { d.process(Array(x[k..<min(x.count, k + 4000)])); for s in d.signals where s.hit.certainty > .described { sig[s.id] = s } }
    return (got.values.sorted { $0.id < $1.id }, sig.values.sorted { $0.id < $1.id })
}
/// Characters of `t` found in pieces of at least 6 identical to the original.
func matched(_ t: String, _ whole: String) -> Int {
    let t = Array(t); var ok = 0, k = 0
    while k < t.count { var n = 0; while k + n < t.count, whole.contains(String(t[k...k + n])) { n += 1 }; if n >= 6 { ok += n }; k += max(1, n) }
    return ok
}
/// `--sens MULTI [--only MODE] [--prove N] [--rumore] [-v]`: correct text over that sent, and wrong letters over those written.
func multiBench() {
    let only = opt("--only"), n = opt("--prove").flatMap(Int.init) ?? 4, talk = args.contains("-v"), l = NSLock()
    if args.contains("--rumore") { multiNoise(n); return }
    let mt = [0, -4, -6, -8, -10], ps = [6, 2, 0, -2, -4]
    let all: [(String, [Int])] = [("MT63-500S", [-4, -7, -9, -11, -13]), ("MT63-500L", [-4, -7, -9, -11, -13]), ("MT63-1000S", mt), ("MT63-1000L", mt), ("MT63-2000S", [3, -1, -3, -5, -7]), ("MT63-2000L", [3, -1, -3, -5, -7]),
        ("PSK63F", [0, -6, -8, -10, -12]), ("PSK125R", [0, -4, -6, -8, -10]), ("PSK250R", [3, -1, -3, -5, -7]), ("PSK500R", ps),
        ("Throb 1", [-6, -14, -17, -20, -23]), ("Throb 2", [-6, -11, -14, -17, -20]), ("Throb 4", [0, -8, -11, -14, -17]), ("ThrobX 1", [-6, -14, -17, -20, -23]), ("ThrobX 2", [-6, -11, -14, -17, -20]), ("ThrobX 4", [0, -8, -11, -14, -17])]
    let kinds = all.filter { only == nil || $0.0.contains(only!) }
    struct Sum { var ok = 0, sent = 0, wrote = 0, named = 0, other: [String: Int] = [:] }
    var out = [Sum](repeating: Sum(), count: kinds.count * 10)
    DispatchQueue.concurrentPerform(iterations: out.count * n) { q in
        let i = q / n, (m, dbs) = kinds[i / 10], db = dbs[i % 5], fade = i % 10 >= 5; var r = RNG(s: UInt64(q * 31 + 9))
        let half = m.hasPrefix("MT63") ? Double(m.dropFirst(5).prefix { $0.isNumber })! / 2 : 100, f = half > 900 ? 1450 + 100 * r.u() : 420 + half + (2160 - 2 * half) * r.u()
        let s = multi(m, f, m.hasSuffix(" 1") ? 60 : 40, &r), x = channel(s.x, pre: 2 + 2 * r.u(), total: Double(s.x.count) / fs + 15, Chan(snr: Double(db), fade: fade, filter: nil), &r), g = hear(x)
        let mine = g.reads.filter { $0.mode == m }.map(\.text).joined(), ok = matched(mine.replacingOccurrences(of: " … ", with: ""), m.hasPrefix("Throb") ? s.text.replacingOccurrences(of: "  ", with: m.hasPrefix("ThrobX") ? " " : "  ") : s.text)
        l.lock(); defer { l.unlock() }
        out[i].ok += ok; out[i].sent += s.text.count; out[i].wrote += mine.count; out[i].named += g.names.contains { $0.hit.mode.hasPrefix(m.hasPrefix("MT63") ? String(m.dropLast()) : m) } ? 1 : 0
        for o in g.reads where o.mode != m { out[i].other["testo " + o.mode, default: 0] += 1 }
        for o in g.names where !o.hit.mode.hasPrefix(m.hasPrefix("MT63") ? String(m.dropLast()) : m) { out[i].other[o.hit.mode, default: 0] += 1 }
        if talk { print(m, db, fade ? "fading" : "", Int(f), "|", mine.replacingOccurrences(of: "\n", with: "¶"), "|", g.names.map { $0.hit.mode + "@\(Int($0.hit.center))" }.joined(separator: ", ")) }
    }
    for (k, v) in kinds.enumerated() { for fade in 0...1 {
        let s = Array(out[(k * 10 + fade * 5)..<(k * 10 + fade * 5 + 5)]); var o: [String: Int] = [:]; for a in s { o.merge(a.other) { $0 + $1 } }
        print(v.0.padding(toLength: 11, withPad: " ", startingAt: 0), fade == 1 ? "fading" : "      ", zip(v.1, s).map { String(format: "%+3d dB: %3d%% (sbagliati %d, nome %d/%d)", $0, 100 * $1.ok / max(1, $1.sent), $1.wrote - $1.ok, $1.named, n) }.joined(separator: "  "), o.isEmpty ? "" : "ALTRI \(o.map { "\($0.key)×\($0.value)" }.sorted().joined(separator: ", "))")
    } }
}
/// Noise, fake voice and other modes: no text and none of our names.
func multiNoise(_ n: Int) {
    let l = NSLock(); var bad = 0, secs = 0.0
    let kinds: [(String, (inout RNG) -> [Float])] = [("rumore", { _ in [] }), ("Olivia", { r in olivia(1500, 32, 1000, 90, contestia: false, &r) }), ("PSK125", { r in psk(1200, 125, 90, mode: 0, &r) }), ("PSK63 riposo", { r in psk(1200, 62.5, 90, mode: 1, &r) }), ("PSK250", { r in psk(1200, 250, 90, mode: 0, &r) }), ("QPSK125", { r in psk(1200, 125, 90, mode: 2, &r) }),
        ("RTTY", { r in rtty(1500, 45.45, 170, 90, inv: false, &r) }), ("PSK31", { r in psk(900, 31.25, 90, mode: 0, &r) }), ("CW", { r in cw(800, 20, 90, &r) }), ("Feld Hell", { r in hell(1300, 90, &r) }), ("SSTV", { r in sstv(428.22, 9, 90, vis: nil, &r) }), ("STANAG", { r in serial(256, { $0 < 80 || ($0 - 80) % 48 >= 32 }, 90, &r) }), ("MIL110A", { r in serial(160, { $0 % 40 >= 20 }, 90, &r) }),
        ("due toni a caso", { r in fsk((0..<900).map { _ in (900 + 8 * Double(r.i(9)), 0.1) }) }), ("fax", { r in fax(90, &r) }), ("ALE", { r in ale(90, &r) })]
    DispatchQueue.concurrentPerform(iterations: kinds.count * n) { q in
        let (name, make) = kinds[q / n]; var r = RNG(s: UInt64(q * 77 + 5))
        let x = channel(make(&r), pre: 0, total: 100, Chan(snr: [20, 6, 0, -4][q % 4], fade: q % 3 == 1, filter: q % 2 == 0 ? (300, 2700) : nil), &r), g = hear(x)
        l.lock(); defer { l.unlock() }; secs += 100
        for o in g.reads where Multi.handles(o.mode) || o.mode.hasPrefix("MT63") { bad += 1; print("INVENTATO su", name, "|", o.mode, o.text) }
        for o in g.names where Multi.handles(o.hit.mode) { bad += 1; print("NOME FALSO su", name, "|", show(o)) }
    }
    print("inventati \(bad) in \(Int(secs)) s")
}
/// Inside the Throb recogniser and its thresholds, to understand where it gets lost.
func multiProbe(_ m: String, _ db: Double) {
    var r = RNG(s: 3); let s = multi(m, 1371.3, 40, &r), x = channel(s.x, pre: 2, total: Double(s.x.count) / fs + 4, Chan(snr: db, fade: false, filter: nil), &r)
    if m.hasPrefix("MT63") {
        let w = Int(m.dropFirst(5).prefix { $0.isNumber })!
        for k in stride(from: 40_000, through: x.count, by: 20_000) { let y = Array(x[max(0, k - 80_000)..<k]); print(k, Mt63.search(y, w).map { "prima \($0.f0) q \($0.q)" } ?? "-", "vera", 1371.3 - 31.5 * Mt63.plan(w).df) }
        return
    }
    let y = Array(x.prefix(240_000)), psd = Psd(Array(y.suffix(80_000)), Spec(Psd.n))
    for f in [1371.3, 1368, 1360, 1380] { print(f, Throb.plan(m).flatMap { Throb.test(y, f, $0) } as Any) }
    print(Multi.find(Array(y.suffix(80_000)), psd) { _ in y })
}
/// Quality of the code on pure noise, in pieces as in the reader, and of the MT63 letters.
func multiFloor() {
    var r = RNG(s: 1), c = ConvStream(), f: [Float] = []
    for _ in 0..<4000 { let v = c.push((0..<120).map { _ in Float(r.g() * r.g()) }); if !v.bits.isEmpty { f.append(v.fit) } }
    let w = (0..<20000).map { _ in Mt63.letter((0..<64).map { _ in let v = r.g(); return Float(v) }).fit }
    for (n, v) in [("codice", f), ("MT63", w)] { let s = v.sorted(); print(n, "media", v.mean, "99%", s[s.count * 99 / 100], "massimo", s.last!) }
}
