import Foundation
@testable import ModeCore
import CWCore

func to8k(_ x: [Float], _ rate: Double) -> [Float] { let q = Resampler(inRate: rate); var y: [Float] = []; x.withUnsafeBufferPointer { q.process($0) { y.append($0) } }; return y }

/// Simboli in ottavi di giro (negativo = niente segnale) → audio a 8 kHz, impulso a coseno rialzato in frequenza troncato.
func pskWave(_ s: [Int], fc: Double, baud: Double = 2400) -> [Float] {
    let T = fs / baud
    return (0..<Int(Double(s.count) * T)).map { n in
        let u = Double(n) / T; var re = 0.0, im = 0.0
        for j in max(0, Int(u) - 7)...min(s.count - 1, Int(u) + 7) where s[j] >= 0 {
            let t = u - Double(j), w = (abs(t) < 1e-9 ? 1 : sin(.pi * t) / (.pi * t)) * (0.5 + 0.5 * cos(.pi * t / 8)), a = Double(s[j]) * .pi / 4
            re += w * cos(a); im += w * sin(a)
        }
        let a = 2 * Double.pi * fc * Double(n) / fs; return Float(0.2 * (re * cos(a) - im * sin(a)))
    }
}
/// Caratteri asincroni 8N1, o ottetti di seguito.
func asyncBits(_ t: String, start: Bool) -> [UInt8] { t.utf8.flatMap { c in (start ? [UInt8(0)] : []) + (0..<8).map { c >> $0 & 1 } + (start ? [1] : []) } }
func milWave(_ data: [UInt8], _ p: Mil110.Plan, fc: Double) -> [Float] {
    var s: [Int] = []; for k in stride(from: p.long ? 23 : 2, through: 0, by: -1) { s += Mil110.segment(p, k) }
    let eom = (0..<32).map { UInt8(0x4B65A5B2 >> (31 - $0) & 1) }; var reg = 0, c: [UInt8] = []
    for b in data + eom + [UInt8](repeating: 0, count: 144) { reg = (reg << 1 | Int(b)) & 127; for _ in 0..<p.rep { c.append(UInt8((reg & 0x6d).nonzeroBitCount & 1)); c.append(UInt8((reg & 0x4f).nonzeroBitCount & 1)) } }
    let o = Mil110.order(p); var g = 0
    while c.count % p.size != 0 { c.append(0) }
    for b in stride(from: 0, to: c.count, by: p.size) {
        let u = o.map { c[b + $0] }; var i = 0
        for q in 0..<p.block {
            if p.rate == 75 { let k = [0, 1, 3, 2][Int(u[q / 32 * 2]) * 2 + Int(u[q / 32 * 2 + 1])]; s.append((Mil110.walsh[q / 32 == p.block / 32 - 1 ? k + 4 : k][q & 7] + Mil110.scramble[g % 160]) & 7) }
            else if let k = Mil110.known(p, g) { s.append(k) }
            else { var v = 0; for _ in 0..<p.bits { v = v << 1 | Int(u[i]); i += 1 }; s.append((Mil110.map[p.bits][v] + Mil110.scramble[g % 160]) & 7) }
            g += 1
        }
    }
    return pskWave(s, fc: fc)
}
/// Canale: rumore; eco fermo di 1,5 ms a -6 dB; fading Rayleigh su due percorsi (quello di `channel`).
func modemChannel(_ s: [Float], _ db: Double, _ kind: Int, _ r: inout RNG) -> [Float] {
    let y = kind == 1 ? s.indices.map { s[$0] + ($0 >= 12 ? 0.5 * s[$0 - 12] : 0) } : s
    return channel(y, pre: 0.5 + r.u(), total: Double(s.count) / fs + 8, Chan(snr: db, fade: kind == 2, filter: nil), &r)
}
/// Quota dei caratteri di `want` che stanno in pezzi uguali di almeno 6, nell'ordine.
func share(_ got: String, _ want: String) -> Double {
    let g = Array(got), w = Array(want); var i = 0, ok = 0, from = 0
    while i + 6 <= g.count {
        var hit = -1; for j in from..<max(from, w.count - 5) where w[j..<j + 6] == g[i..<i + 6] { hit = j; break }
        if hit < 0 { i += 1; continue }
        var n = 0; while i + n < g.count, hit + n < w.count, g[i + n] == w[hit + n] { n += 1 }; ok += n; i += n; from = hit + n
    }
    return Double(ok) / Double(max(1, w.count))
}
/// FSK continua: ogni tratto è (tono alto?, durata in ms); nullo = silenzio.
func fskWave(_ b: [(Bool?, Double)], fc: Double, shift: Double) -> [Float] {
    var x: [Float] = [], ph = 0.0, end = 0.0
    for (v, ms) in b { end += ms * 8; while Double(x.count) < end { ph += 2 * .pi * (fc + (v == true ? shift / 2 : -shift / 2)) / 8000; x.append(v == nil ? 0 : Float(0.2 * sin(ph))) } }
    return x
}
func pactorBits(_ d: [UInt8], _ ms: Double, _ inv: Bool) -> [(Bool?, Double)] { d.flatMap { c in (0..<8).map { ((c >> UInt8($0) & 1 == 1) != inv, ms) } } }
/// Pacchetto PACTOR-1 (senza testata): testo in Huffman o ASCII, stato, CRC. Restituisce quanti caratteri ci sono entrati.
func pactorPacket(_ t: ArraySlice<UInt8>, _ n: Int, _ count: Int, huff: Bool) -> (d: [UInt8], used: Int) {
    var d: [UInt8], used = 0
    if huff {
        d = [UInt8](repeating: 0, count: n); var at = 0
        func put(_ c: Int) -> Bool { let h = PactorReader.huffman[c]; guard at + h.len <= n * 8 else { return false }; for j in 0..<h.len where h.code >> j & 1 == 1 { d[(at + j) >> 3] |= 1 << UInt8((at + j) & 7) }; at += h.len; return true }
        for c in t { if !put(Int(c)) { break }; used += 1 }
        while put(0x1E) {}
        let h = PactorReader.huffman[0x1E]; for j in 0..<h.len where at + j < n * 8 && h.code >> j & 1 == 1 { d[(at + j) >> 3] |= 1 << UInt8((at + j) & 7) }      // riposo troncato, come fa hf
    } else { d = Array(t.prefix(n)); used = d.count; while d.count < n { d.append(0x1E) } }
    d.append(UInt8(count & 3) | (huff ? 4 : 0)); let c = Fsk.crc(d[...]); return (d + [UInt8(c & 255), UInt8(c >> 8)], used)
}
/// Collegamento: tre chiamate, poi il testo; un pacchetto su sei ripetuto. `fec` = trasmissione circolare, ogni pacchetto due volte.
func pactorWave(_ text: String, to: String, baud: Int, huff: Bool, fec: Bool, fc: Double) -> [Float] {
    var b: [(Bool?, Double)] = [], inv = false, t = Array(text.utf8)[...], n = 0
    if !fec { let c = Array(to.utf8) + [UInt8](repeating: 15, count: 8 - to.count); for _ in 0..<3 { b += pactorBits([0x55] + c, 10, inv) + pactorBits(Array(c.prefix(6)), 5, inv) + [(nil, 290)]; inv.toggle() } }
    while !t.isEmpty {
        n += 1; let p = pactorPacket(t, baud == 100 ? 8 : 20, n, huff: huff); t = t.dropFirst(p.used)
        for _ in 0..<(fec || n % 6 == 0 ? 2 : 1) { b += pactorBits([0x55] + p.d, 1000 / Double(baud), inv); if !fec { b.append((nil, 290)) }; inv.toggle() }
    }
    return fskWave(b, fc: fc, shift: 200)
}
/// SITOR-A: chiamata, poi blocchi di tre caratteri; un blocco su otto ripetuto.
func sitorWave(_ text: String, call: String, inv: Bool, fc: Double) -> [Float] {
    let code = { (c: Character) in Fsk.ccir.first { $0.value == c }!.key }, fig = { (c: Character) in Fsk.ccirF.first { $0.value == c }?.key }
    var s: [Int] = [0x5A], figs = false
    for c in text { if let k = Fsk.ccir.first(where: { $0.value == c && (c == " " || c.isLetter) })?.key { if figs, c != " " { s.append(0x5A); figs = false }; s.append(k) } else if let k = fig(c) { if !figs { s.append(0x36); figs = true }; s.append(k) } }
    while s.count % 3 != 0 { s.append(0x33) }
    let q = call.map(code); var g: [[Int]] = []; for _ in 0..<4 { g += [[q[0], 0x66, q[1]], [q[2], q[3], 0x66]] }
    for i in stride(from: 0, to: s.count, by: 3) { g.append(Array(s[i..<i + 3])); if i % 24 == 21 { g.append(g.last!) } }
    return fskWave(g.flatMap { w in w.flatMap { k in (0..<7).map { ((k >> $0 & 1 == 1) != inv, 10.0) } } + [(nil, 240)] }, fc: fc, shift: 170)
}
let modemText = "THE QUICK BROWN FOX JUMPS OVER THE LAZY DOG 1234567890 DE NAVY "
func modemSens(_ names: [String], _ dbs: [Double], _ n: Int, _ make: @escaping (Int, inout RNG) -> (x: [Float], text: String), _ read: @escaping ([Float]) -> [Reading]) {
    var res: [String: [Double]] = [:]; let l = NSLock(), jobs = names.count * 3 * dbs.count * n
    DispatchQueue.concurrentPerform(iterations: jobs) { q in
        let k = q % n, d = q / n % dbs.count, ch = q / n / dbs.count % 3, m = q / n / dbs.count / 3; var r = RNG(s: UInt64(q * 7919 + 3))
        let s = make(m, &r), got = read(modemChannel(s.x, dbs[d], ch, &r)); var last: [Int: String] = [:]; for g in got { last[g.id] = g.text }
        let t = last.sorted { $0.key < $1.key }.map(\.value).joined(), v = share(t, s.text), wrong = Double(t.count) - v * Double(s.text.count); _ = k
        l.lock(); res["\(m) \(ch) \(d)", default: [0, 0]][0] += v / Double(n); res["\(m) \(ch) \(d)"]![1] += wrong / Double(n); l.unlock()
    }
    print("quota del testo letta (caratteri sbagliati in media)")
    for m in names.indices { for ch in 0..<3 { print(names[m].padding(toLength: 16, withPad: " ", startingAt: 0), ["rumore", "eco   ", "fading"][ch], dbs.indices.map { let v = res["\(m) \(ch) \($0)"]!; return String(format: "%4.0f dB %3.0f%%(%.0f)", dbs[$0], v[0] * 100, v[1]) }.joined(separator: " ")) } }
}

/// Banco dei modem: `--mil FILE…` legge WAV o PCM a 48 kHz con il solo lettore MIL-110.
func modemBench() {
    if args.contains("--nomi") { nomiBench(); exit(0) }
    let n = opt("--prove").flatMap(Int.init) ?? 6
    if opt("--sens") == "MIL-188-110A" {
        let ps = Mil110.plans.filter { $0.size > 0 && (opt("--vel") == nil || "\($0.rate)" == opt("--vel")) }
        modemSens(ps.map { "\($0.rate) \($0.long ? "lungo" : "corto")" }, (opt("--db") ?? "20,10,6,3,0,-3,-6").split(separator: ",").compactMap { Double($0) }, n, { i, r in
            let t = String(String(repeating: modemText, count: 40).prefix(ps[i].rate * 12 / 10)), late = args.contains("--tardi")
            let w = milWave(asyncBits(t, start: true), ps[i], fc: 1800 + 80 * (r.u() - 0.5)); return (late ? Array(w.dropFirst(w.count / 4)) : w, t)
        }) { x in
            let d = MilReader(); var o: [Reading] = [], t = 0.0
            for i in stride(from: 0, to: x.count, by: 20000) { let c = Array(x[i..<min(x.count, i + 20000)]); t += Double(c.count) / fs; o += d.push(c, now: t).reads; if args.contains("--tardi"), i > 60_000 { _ = d.late(Array(x[max(0, i - 300_000)..<min(x.count, i + 20000)]), now: t) } }
            return o
        }
        exit(0)
    }
    if opt("--sens") == "PACTOR-1" || opt("--sens") == "SITOR-A" {
        let pac = opt("--sens") == "PACTOR-1", d = (opt("--db") ?? "20,10,6,3,0,-3,-6").split(separator: ",").compactMap { Double($0) }
        let names = pac ? ["100 Huffman", "200 Huffman", "100 ASCII", "200 ASCII", "100 FEC"] : ["SITOR-A", "SITOR-A rovesc."]
        modemSens(names, d, n, { i, r in
            let t = String(String(repeating: "1IK0ABC\rTHE QUICK BROWN FOX jumps over the lazy dog 1234567890 de IK0ABC ", count: 8).prefix(pac ? [150, 300, 100, 260, 100][i] : 150)), f = 600 + 2000 * r.u()
            if !pac { let u = String(t.dropFirst(9).uppercased()); return (sitorWave(u, call: "QXYZ", inv: i == 1, fc: f), u) }
            return (pactorWave(t, to: "DL1ABC", baud: i % 2 == 1 ? 200 : 100, huff: i < 2 || i == 4, fec: i == 4, fc: f), t.replacingOccurrences(of: "\r", with: ""))
        }) { x in
            let q = ArqReaders(); var o: [Reading] = [], t = 0.0
            for i in stride(from: 0, to: x.count, by: 20000) { let c = Array(x[i..<min(x.count, i + 20000)]); t += Double(c.count) / fs; o += q.push(c, now: t).reads.filter { $0.detail != "chiamata" } }
            return o
        }
        exit(0)
    }
    if args.contains("--arqrumore") {        // ore di rumore: nessuna lettura
        let q = ArqReaders(); var r = RNG(s: 77), t = 0.0, k = 0; let t0 = Date(), h = Double(opt("--ore") ?? "1")!
        while t < h * 3600 { t += 2.5; let o = q.push((0..<20000).map { _ in Float(r.g()) }, now: t); for x in o.reads { print(line(x)); k += 1 }; for x in o.hits { print(t, x.mode, x.detail) } }
        print(String(format: "%d letture in %.1f ore di rumore, %.3f s ogni 2,5 s", k, h, Date().timeIntervalSince(t0) / (h * 1440))); exit(0)
    }
    if args.contains("--pacchetti") {        // esadecimale per il confronto con un lettore indipendente
        for huff in [true, false] { for n in [8, 20] { var t = Array("Prova 73 de IK0ABC, MIXED case; 12:34 (OK) <test> [x]\r\n".utf8)[...], k = 0; while !t.isEmpty { let p = pactorPacket(t, n, k, huff: huff); k += 1; print(p.d.map { String(format: "%02x", $0) }.joined(), String(decoding: t.prefix(p.used), as: UTF8.self).debugDescription); t = t.dropFirst(p.used) } } }
        exit(0)
    }
    if args.contains("--mil") {
        for p in args.dropFirst(2) {
            var x: [Float]
            if p.hasSuffix(".pcm") { let d = try! Data(contentsOf: URL(fileURLWithPath: p)); x = to8k(d.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } }, 48000) }
            else { guard let (y, r) = load(p) else { continue }; x = to8k(y, r) }
            print("==", (p as NSString).lastPathComponent, x.count); x = [Float](repeating: 0, count: 3000) + x + [Float](repeating: 0, count: 60000)
            let d = MilReader(); var last = "", t = 0.0; let t0 = Date()
            for i in stride(from: 0, to: x.count, by: 20000) {
                let c = Array(x[i..<min(x.count, i + 20000)]); t += Double(c.count) / fs; let o = d.push(c, now: t)
                for h in o.hits where h.detail != last { last = h.detail; print(String(format: "%6.1f s %.1f Hz ", t, h.center), h.detail) }
                for r in o.reads { print(line(r)) }
            }
            print(String(format: "%.2f s di calcolo per %.0f s", Date().timeIntervalSince(t0), t))
        }
        exit(0)
    }
}

// MARK: segnali solo da nominare (`--nomi`)
/// OFDM con prefisso ciclico: `every` = un simbolo pilota uguale ogni tanti (0 = nessuno).
func ofdmWave(_ nc: Int, _ gap: Double, _ tu: Double, _ tg: Double, every: Int, bits: Int, fc: Double, _ sec: Double, _ r: inout RNG) -> [Float] {
    let n = Int(sec * 1000 / (tu + tg)), pil = (0..<nc).map { _ in Double(r.i(2)) * .pi }; var x = [Float](repeating: 0, count: Int(sec * fs))
    for s in 0..<n {
        let p = every > 0 && s % every == 0 ? pil : (0..<nc).map { _ in Double(r.i(1 << bits)) * 2 * .pi / Double(1 << bits) }, t0 = Double(s) * (tu + tg) / 1000
        for i in Int((t0 * fs).rounded(.up))..<min(x.count, Int(((t0 + (tu + tg) / 1000) * fs).rounded(.up))) {
            let t = Double(i) / fs - t0 - tg / 1000; var v = 0.0
            for k in 0..<nc { v += cos(2 * .pi * ((Double(k) - Double(nc - 1) / 2) * gap) * t + p[k] + 2 * .pi * fc * Double(i) / fs) }
            x[i] = Float(v * 0.2 / Double(nc).squareRoot())
        }
    }
    return x
}
/// Portanti DPSK indipendenti a impulso a coseno rialzato; `on` = quota di ogni ciclo di 1,25 s in cui si trasmette.
func combWave(_ f: [Double], baud: Double, bits: Int, on: Double, _ sec: Double, _ r: inout RNG) -> [Float] {
    var x = [Float](repeating: 0, count: Int(sec * fs)); let T = fs / baud
    for c in f {
        var a = 0.0; let ph = (0..<Int(sec * baud) + 2).map { _ -> Double in a += Double(r.i(1 << bits)) * 2 * .pi / Double(1 << bits); return a }
        for i in x.indices where (Double(i) / fs).truncatingRemainder(dividingBy: 1.25) < 1.25 * on {
            let u = Double(i) / T, k = Int(u), g = u - Double(k), w = 0.5 + 0.5 * cos(.pi * g), b = 2 * .pi * c * Double(i) / fs
            x[i] += Float((w * cos(b + ph[k]) + (1 - w) * cos(b + ph[k + 1])) * 0.2 / Double(f.count).squareRoot())
        }
    }
    return x
}
func nomiBench() {
    let n = opt("--prove").flatMap(Int.init) ?? 4, dbs = (opt("--db") ?? "20,10,5,0").split(separator: ",").compactMap { Double($0) }
    typealias G = (String, (Double, inout RNG) -> [Float])
    let g: [G] = [
        ("FreeDV 700D", { ofdmWave(19, 1000 / 18, 18, 2, every: 8, bits: 2, fc: $0, 20, &$1) }), ("FreeDV 700E", { ofdmWave(21, 1000 / 14, 14, 6, every: 4, bits: 2, fc: $0, 20, &$1) }),
        ("FreeDV 2020", { ofdmWave(33, 1000 / 20.5, 20.5, 2, every: 8, bits: 2, fc: $0, 20, &$1) }),
        ("STANAG 4539", { f, r in let q = [0, 0, 0, 0, 0, 2, 4, 6, 0, 4, 0, 4, 0, 6, 4, 2]; var s: [Int] = []; for _ in 0..<170 { s += (0..<256).map { _ in r.i(8) }; let v = r.i(2) * 4; s += (0..<31).map { (q[$0 % 16] + v) & 7 } }; return pskWave(s, fc: f) }),
        ("STANAG 4529", { f, r in var s: [Int] = []; for _ in 0..<95 { s += (0..<256).map { m in m < 80 ? (Stanag.sync[m] < 0 ? 4 : 0) : Stanag.isKnown(m) ? Stanag.scramble[m - 80] : (Stanag.scramble[m - 80] + 2 * r.i(4)) & 7 } }; return pskWave(s, fc: f, baud: 1200) }),
        ("CIS-45", { ofdmWave(45, 62.5, 16, 9, every: 0, bits: 1, fc: $0, 20, &$1) }), ("CIS-60", { ofdmWave(60, 44.444, 22.5, 5.625, every: 0, bits: 3, fc: $0, 20, &$1) }), ("CIS-93", { ofdmWave(93, 31.25, 32, 13, every: 0, bits: 2, fc: $0, 20, &$1) }),
        ("CIS-12", { ofdmWave(12, 200, 5, 1000 / 120 - 5, every: 0, bits: 2, fc: $0, 20, &$1) }),
        ("FreeDV 1600", { f, r in combWave((0..<17).map { f + Double($0 - 8) * 75 }, baud: 50, bits: 2, on: 1, 20, &r) }),
        ("PACTOR-3", { f, r in combWave((0..<14).map { f + (Double($0) - 6.5) * 120 }, baud: 100, bits: 1, on: 0.77, 20, &r) }), ("PACTOR-2", { f, r in combWave([f - 100, f + 100], baud: 100, bits: 2, on: 0.77, 20, &r) })]
    let l = NSLock(); var res: [String: (Int, Int)] = [:]
    DispatchQueue.concurrentPerform(iterations: g.count * 3 * dbs.count * n) { q in
        let k = q % n, d = q / n % dbs.count, ch = q / n / dbs.count % 3, m = q / n / dbs.count / 3; var r = RNG(s: UInt64(q * 31 + 5)); _ = k
        let x = modemChannel(g[m].1(1650 + 60 * (r.u() - 0.5), &r), dbs[d], ch, &r), y = Array(x[24000..<104000]), h = Nomi.find(y, Psd(y, Spec(Psd.n)))
        l.lock(); res["\(m) \(ch) \(d)", default: (0, 0)].0 += h.contains { $0.mode.hasPrefix(g[m].0) } ? 1 : 0; res["\(m) \(ch) \(d)"]!.1 += h.contains { !$0.mode.hasPrefix(g[m].0) } ? 1 : 0; l.unlock()
    }
    print("finestre riconosciute su \(n) (nomi sbagliati)")
    for m in g.indices { for ch in 0..<3 { print(g[m].0.padding(toLength: 14, withPad: " ", startingAt: 0), ["rumore", "eco   ", "fading"][ch], dbs.indices.map { let v = res["\(m) \(ch) \($0)"]!; return String(format: "%3.0f dB %d(%d)", dbs[$0], v.0, v.1) }.joined(separator: "  ")) } }
}
