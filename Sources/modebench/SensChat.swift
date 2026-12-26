import Foundation
import CWCore
@testable import ModeCore

let chatModes = ["MFSK8", "MFSK16", "MFSK31", "MFSK32", "MFSK64", "MFSK128"] + ["DominoEX ", "THOR "].flatMap { p in ["4", "5", "8", "11", "16", "22"].map { p + $0 } }

/// Letters in common, in order.
func common(_ a: [Character], _ b: [Character]) -> Int {
    var p = [Int](repeating: 0, count: b.count + 1)
    for x in a { var d = 0; for j in b.indices { let u = p[j + 1]; p[j + 1] = x == b[j] ? d + 1 : max(u, p[j]); d = u } }
    return p[b.count]
}
func chatRead(_ x: [Float]) -> [Reading] {
    let d = ModeDetector(sampleRate: fs); var got: [Int: Reading] = [:]; d.onRead = { got[$0.id] = $0 }
    for k in stride(from: 0, to: x.count, by: 4000) { d.process(Array(x[k..<min(x.count, k + 4000)])) }
    return got.values.sorted { $0.id < $1.id }
}
/// Special scenes: an image in the middle of the text, two stations answering each other.
func chatScenes() {
    var r = RNG(s: 5); let call = "CQ CQ de IK4MRT IK4MRT pse k, tutto bene qui a Bologna, ti mando una foto. ", card = testCard(96, 72)
    for m in ["MFSK16", "MFSK32", "MFSK64"] { for spp in [8, 4] {
        let w = ChatTx.rate(m), bw = Double(w.tones - 1) * w.spacing, f = 1400.0
        var px: [(Double, Double)] = []; let dt = Double(spp) / fs
        for y in 0..<72 { for c in 0..<3 { for x in 0..<96 { let v: Double = min(255, max(0, card[y * 96 + x][c])); px.append((f + bw * (v - 128) / 256, dt)) } } }
        let a = ChatTx.mfsk(m, call + "Pic:96x72C\(spp == 8 ? "" : "p4");", picture: true), b = ChatTx.mfsk(m, "Ecco la foto, come la vedi? G4XYZ de IK4MRT kn")
        let whole: [Float] = ChatTx.wave(m, a, center: f) + fsk(px) + ChatTx.wave(m, b, center: f)
        let x = channel(whole, pre: 2, total: 100, Chan(snr: 10), &r)
        print("immagine", m, spp); for g in chatRead(x) { print("    ", line(g)) }
    } }
    for (m, k) in [("MFSK16", "MFSK16"), ("THOR 16", "THOR 16"), ("DominoEX 11", "DominoEX 11"), ("DominoEX 16", "THOR 16"), ("MFSK32", "MFSK32")] {
        let a = ChatTx.wave(m, ChatTx.make(m, "G4XYZ de IK4MRT IK4MRT Buonasera, il tuo segnale 599 qui a Bologna. G4XYZ de IK4MRT kn"), center: 1400)
        let b = ChatTx.wave(k, ChatTx.make(k, "IK4MRT de G4XYZ G4XYZ Fine business Mario, RST 579 in London. IK4MRT de G4XYZ kn"), center: 1407)
        let x = channel(a + [Float](repeating: 0, count: 24000) + b, pre: 2, total: Double(a.count + b.count) / fs + 25, Chan(snr: 6), &r)
        print("due stazioni", m, k); for g in chatRead(x) { print("    ", line(g), "da", g.from ?? "-") }
    }
}
/// `--sens CHAT [--solo MODE] [--da --a --passo --prove --secondi]`: for each mode and SNR, share of text read correctly / share of wrong or invented letters,
/// without and with fading; then pure noise and real recordings, where nothing must come out.
func chatBench() {
    if let i = args.firstIndex(of: "--toni") { print(ChatTx.make(args[i + 1], args[i + 2], second: args.count > i + 3 ? args[i + 3] : "").map(String.init).joined(separator: " ")); return }
    if args.contains("--scene") { chatScenes(); return }
    let modes = chatModes.filter { opt("--solo") == nil || $0 == opt("--solo") || ($0.hasPrefix(opt("--solo")!) && opt("--solo")!.last!.isLetter) }, n = opt("--prove").flatMap(Int.init) ?? 4
    let dbs = Array(stride(from: opt("--da").flatMap(Int.init) ?? -15, through: opt("--a").flatMap(Int.init) ?? 9, by: opt("--passo").flatMap(Int.init) ?? 3)), sec = Double(opt("--secondi") ?? "45")!
    struct Sum { var ok = 0.0, bad = 0.0, call = 0, wrongCall = 0, name = 0 }
    var sums: [String: Sum] = [:]; let l = NSLock(), t0 = Date(), verbose = args.contains("-v")
    var jobs: [(String, Bool, Int, Int)] = []; for m in modes { for f in [false, true] { for d in dbs { for k in 0..<n { jobs.append((m, f, d, k)) } } } }
    DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
        let (m, fade, db, k) = jobs[i]; var r = RNG(s: UInt64(i * 7919 + 77))
        let me = callPool[r.i(8)], you = callPool[r.i(8)], q = ChatTx.rate(m), w = Double(q.tones) * q.spacing
        let words = "CQ CQ de \(me) \(me) \(me) pse k \(you) de \(me) = Ciao, grazie della chiamata! RST 599 599, name Mario, QTH Bologna loc JN54. Rig 100 W, antenna dipolo a 12 m. Quality 0123456789 (zebra/fox) HW? \(you) de \(me) kn\n"
        var t = ""; while Double(ChatTx.make(m, t + words).count) / q.baud < sec || t.isEmpty { t += words }
        if m.hasSuffix(" 4") || m.hasSuffix(" 5") || m == "MFSK8" { t = String(t.prefix(Int(sec * q.baud / 2.2))) }
        let f = 350 + w / 2 + (2650 - 350 - w) * r.u(), s = ChatTx.make(m, t, second: k % 2 == 1 ? "test 73" : ""), x0 = ChatTx.wave(m, s, center: f, reversed: k % 4 == 3)
        let x = channel(x0, pre: 0.5 + 3 * r.u(), total: Double(x0.count) / fs + 16, Chan(snr: Double(db), fade: fade, filter: (300, 2700)), &r)
        let got = chatRead(x), txt = got.map(\.text).joined(separator: " "), want = Array(t), c = common(Array(txt), want)
        l.lock(); defer { l.unlock() }
        var u = sums["\(m)|\(fade)|\(db)"] ?? Sum()
        u.ok += Double(c) / Double(want.count); u.bad += Double(txt.count - c) / Double(want.count)
        if got.last?.from == me { u.call += 1 } else if got.contains(where: { $0.from != nil && $0.from != me }) { u.wrongCall += 1 }
        if got.contains(where: { $0.mode == m }) { u.name += 1 }
        sums["\(m)|\(fade)|\(db)"] = u
        if verbose { print(m, fade ? "fading" : "", db, "dB #\(k) \(Int(f)) Hz", me); for g in got { print("    ", line(g), "da", g.from ?? "-") } }
    }
    print("testo giusto % / lettere sbagliate % (d: mittente letto su \(n), !: mittente falso, n: nome del modo mancato)")
    for fade in [false, true] {
        print(fade ? "CON FADING  " : "SENZA FADING", dbs.map { "\($0) dB".padding(toLength: 13, withPad: " ", startingAt: 0) }.joined())
        for m in modes { print(m.padding(toLength: 12, withPad: " ", startingAt: 0), dbs.map { d in
            let u = sums["\(m)|\(fade)|\(d)"]!; return ("\(Int((100 * u.ok / Double(n)).rounded()))/\(Int((100 * u.bad / Double(n)).rounded())) d\(u.call)" + (u.wrongCall > 0 ? "!\(u.wrongCall)" : "") + (u.name < n && u.ok > 0 ? "n\(n - u.name)" : "")).padding(toLength: 13, withPad: " ", startingAt: 0) }.joined()) }
    }
    if !args.contains("--niente-scene") { chatScenes() }
    if !args.contains("--niente-rumore") {
        // pure noise, 5 minutes at a time, and real recordings
        let dir = "registrazioni-vere", files = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".wav") }.sorted(); var fake = 0
        DispatchQueue.concurrentPerform(iterations: 36 + files.count) { i in
            var got: [Reading], name: String
            if i < 12 { var r = RNG(s: UInt64(i + 900)); name = "rumore \(i)"; got = chatRead(channel([], pre: 0, total: 300, Chan(snr: 0, impulses: i % 3 == 0 ? 2 : 0), &r)) }
            else if i < 36 {
                // signals that carry no text readable from here: random tones and other modes
                var r = RNG(s: UInt64(i + 900)), y: [Float]; let k = (i - 12) % 12, tones: [Int] = (0..<1000).map { _ in r.i(k == 0 ? 32 : 16) }
                switch k {
                case 0: y = modebench.tones(Array(tones.prefix(460)), 1 / 7.8125, 7.8125, 900)
                case 1: y = modebench.tones(tones, 1 / 15.625, 15.625, 900)
                case 2: y = modebench.tones(tones, 1 / 31.25, 31.25, 900)
                case 3, 4, 5: let q = Mfsk.speeds[k]; var t = 0; y = modebench.tones(tones.prefix(Int(60 * q.0)).map { t = (t + 2 + $0) % 18; return t }, 1 / q.0, q.1, 1000)
                case 6: y = olivia(1500, 16, 500, 60, contestia: false, &r)
                case 7: y = olivia(1500, 8, 250, 60, contestia: true, &r)
                case 8: y = rtty(1500, 45.45, 170, 60, inv: false, &r)
                case 9: y = psk(1500, 31.25, 60, mode: 0, &r)
                case 10: y = hell(1500, 60, &r)
                default: y = ale(60, &r)
                }
                name = "segnale \(k)"; got = chatRead(channel(y, pre: 1, total: 70, Chan(snr: i < 24 ? 15 : 0), &r))
            }
            else { name = files[i - 36]; guard let (x, rt) = load(dir + "/" + name) else { return }
                let q = Resampler(inRate: rt); var y: [Float] = []; x.withUnsafeBufferPointer { q.process($0) { y.append($0) } }; got = chatRead(y) }
            got = got.filter { $0.mode.hasPrefix("MFSK") || $0.mode.hasPrefix("THOR") || $0.mode.hasPrefix("Domino") }
            l.lock(); fake += got.count; for g in got { print("INVENTATO", name, line(g)) }; l.unlock()
        }
        print("60 minuti di rumore, 24 segnali d'altro genere e \(files.count) registrazioni vere: testi inventati \(fake)")
    }
    print(String(format: "(%.0f s)", Date().timeIntervalSince(t0)))
}
