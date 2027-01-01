import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif
@testable import ModeCore

#if os(Windows)
setvbuf(stdout, nil, _IONBF, 0)      // there a size of zero closes the program, and lines are not a unit
#else
setvbuf(stdout, nil, _IOLBF, 0)
#endif
let args = CommandLine.arguments
// Each bench takes up to 1.5 GB: thirteen at once froze and restarted a 16 GB Mac (25/12/2026).
// At most three run at a time, across the whole Mac and at low priority; the others wait their turn.
#if canImport(Darwin)
setpriority(PRIO_PROCESS, 0, 10)
var turn: Int32 = -1
while turn < 0 {
    for k in 0..<3 where turn < 0 {
        let f = open("/tmp/sdrosetta-banco-\(getuid())-\(k).lock", O_CREAT | O_RDWR, 0o600)
        if f < 0 { continue }
        if flock(f, LOCK_EX | LOCK_NB) == 0 { turn = f } else { close(f) }      // it is released by itself when the process ends
    }
    if turn < 0 { usleep(200_000) }
}
#endif
func opt(_ k: String) -> String? { args.firstIndex(of: k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
func load(_ p: String) -> ([Float], Double)? {
    #if canImport(AVFoundation)
    guard let f = try? AVAudioFile(forReading: URL(fileURLWithPath: p)), let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil, let c = b.floatChannelData else { return nil }
    let ch = Int(f.processingFormat.channelCount)
    return ((0..<Int(b.frameLength)).map { i in (0..<ch).reduce(Float(0)) { $0 + c[$1][i] } / Float(ch) }, f.processingFormat.sampleRate)
    #else
    guard let f = try? WavFile(URL(fileURLWithPath: p)), let x = f.next(f.count) else { return nil }
    return ((0..<x.count / f.channels).map { i in (0..<f.channels).reduce(Float(0)) { $0 + x[i * f.channels + $1] } / Float(f.channels) }, f.rate)
    #endif
}
func run(_ x: [Float], _ rate: Double, live: Bool = false) -> [Signal] {
    var all: [Int: Signal] = [:]
    let d = ModeDetector(sampleRate: rate)
    if args.contains("--texts") { d.onRead = { if $0.done || $0.text.count > 5 { print("TESTO", $0.mode, $0.checked ? "" : "(incerto)", $0.text.suffix(60).replacingOccurrences(of: "\n", with: "¶")) } } }   // the readers too, to see invented texts
    if live { d.onNew = { print(String(format: "%6.1fs  ", $0.first), show($0)) } }
    for i in stride(from: 0, to: x.count, by: 4000) { d.process(Array(x[i..<min(x.count, i + 4000)])); for s in d.signals { all[s.id] = s } }
    return all.values.sorted { $0.first < $1.first }
}
func show(_ s: Signal) -> String {
    let h = s.hit
    return (args.contains("--plausible") ? "{" + s.likely.map { $0.mode + ($0.heard ? "*" : "") }.joined(separator: ", ") + "} " : "") + "[\(["descr", "prob", "CERTO"][h.certainty.rawValue])] \(h.mode) @\(Int(h.center)) Hz " + String(format: "q=%.2f snr=%.0f x%d ", h.score, h.snr, s.count) + h.detail + (h.text.isEmpty ? "" : " «" + h.text.replacingOccurrences(of: "\n", with: "¶").suffix(70) + "»")
}
if args.contains("--transcribe") {   // voice → text, as in the app: --transcribe file… [--languages it_IT,en_GB]
    let langs = (opt("--languages") ?? "it_IT,en_GB").split(separator: ",").map(String.init)
    for p in args.dropFirst() where p.hasSuffix(".wav") {
        guard let (x, r) = load(p) else { print("non leggo", p); continue }
        print("==", (p as NSString).lastPathComponent)
        let d = ModeDetector(sampleRate: r), w = SpeechWriter(); w.locales = langs
        w.onLine = { l in print(String(format: "%5.1f s  %@  ", l.start, String(l.language.prefix(2))) + l.text + (l.calls.isEmpty ? "" : "   ▶︎ " + l.calls.map { "\($0.key)×\($0.value)" }.sorted().joined(separator: " "))) }
        for i in stride(from: 0, to: x.count, by: Int(r / 20)) {
            let c = Array(x[i..<min(x.count, i + Int(r / 20))]); d.process(c)
            w.add(c, r, voice: d.signals.contains { $0.hit.mode == "Voce" && ModeDetector.isActive($0, at: d.time) })
        }
        w.finish()
        let s = DispatchSemaphore(value: 0); Task { await w.wait(); s.signal() }; s.wait()
    }
    exit(0)
}
readBench()                      // --content and --sens, in Read.swift
if args.contains("--speech") {
    for p in args.dropFirst() where p.hasSuffix(".wav") {
        guard let (x, r) = load(p) else { continue }
        print((p as NSString).pathComponents.suffix(2).joined(separator: "/"), ModeDetector.voice(x, r).map { String(format: "%.2f/%d/%.2f/%.2f", $0.share, $0.runs, $0.glide, $0.spread) }.prefix(9).joined(separator: " "))
    }
    exit(0)
}
if args.contains("--ft") {        // FT8 and FT4 messages in the recordings
    for p in args.dropFirst() where p.hasSuffix(".wav") {
        guard let (x, r) = load(p) else { continue }
        print("==", (p as NSString).lastPathComponent)
        for m in ModeDetector.ft(x, r) { print(String(format: "%6.1f s %@ %+3d dB %4.0f Hz  ", m.start, m.mode, m.snr, m.freq) + m.text) }
    }
    exit(0)
}
if args.contains("--ftsens") {    // how many synthetic messages are read at each SNR (in 2.5 kHz)
    let calls = ["IK4MRT", "G4XYZ", "DL1HBC", "W3LPL", "EA5KLM", "I1DON", "9A2AB", "K1ABC"], ends = ["JN54", "-12", "R+03", "RR73", "73", "IO91"]
    var jobs: [(Bool, Int, Int)] = []; for f in [false, true] { for s in stride(from: -24, through: -10, by: 2) { for k in 0..<30 { jobs.append((f, s, k)) } } }
    var ok: [String: Int] = [:], bad = 0; let l = NSLock()
    DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
        let (ft4, snr, k) = jobs[i]; var r = RNG(s: UInt64(k * 977 + (ft4 ? 5 : 0) + (snr + 40) * 100003))
        let t = "\(k % 3 == 0 ? "CQ" : calls[r.i(8)]) \(calls[r.i(8)]) \(k % 3 == 0 ? "JN54" : ends[r.i(6)])", b = FtText.pack(t)!
        let c = FtCode.encode(ft4 ? (0..<77).map { b[$0] ^ FtCode.mask4[$0] } : b), sym = ft4 ? 384 : 1280, f = 400 + 2200 * r.u()
        let w = FtDecoder.wave(FtCode.tones(c, ft4: ft4), sym: sym, f: f, space: fs / Double(sym), bt: ft4 ? 1 : 2).cos
        var x = (0..<w.count + 48000).map { _ in Float(r.g()) }; let a = Float((2 * pow(10, Double(snr) / 10) * 2500 / 4000).squareRoot()), at = 4000 + r.i(12000)
        for j in w.indices { x[at + j] += a * w[j] }
        let g = ModeDetector.ft(x, fs)
        l.lock(); if g.contains(where: { $0.text == t }) { ok["\(ft4 ? "FT4" : "FT8") \(snr)", default: 0] += 1 }; for m in g where m.text != t { bad += 1; print("SBAGLIATO", m.text, "atteso", t) }; l.unlock()
    }
    for f in ["FT8", "FT4"] { print(f, stride(from: -24, through: -10, by: 2).map { "\($0) dB: \((ok["\(f) \($0)"] ?? 0) * 100 / 30)%" }.joined(separator: "  ")) }
    print("sbagliati", bad); exit(0)
}
if args.contains("--hfdl") {
    for p in args.dropFirst() where p.hasSuffix(".wav") {
        guard let (x, r) = load(p) else { continue }
        print("==", (p as NSString).lastPathComponent)
        let (log, fleet) = ModeDetector.hfdl(x, r)
        for m in log { print(String(format: "%6.2f s  %4d BPS  ", m.start, m.rate) + m.text) }
        for f in fleet { print("ACFT", f.flight ?? "-", f.code ?? "-", f.reg ?? "-", f.icao ?? "-", f.company ?? "-", f.country ?? "-", f.position ?? "-", f.count) }
    }
    exit(0)
}
if args.contains("--callsigns") {
    let c: [(String, [String])] = [
        ("CQ 20 m qui a India Zulo 2 Alfa bravo Charlie India Zulo 2 Alfa bravo Charlie in chiamata generale", ["IZ2ABC", "IZ2ABC"]),
        ("Italia Cassa 4 Milano Roma Torino, buonasera Giovanni il tuo rapporto è 59 qui Italia uno Domodossola Otranto Napoli ti ricevo 59 + 10", ["IK4MRT", "I1DON"]),
        ("this is go for x-ray Yankee Zulu, go for x-ray Yankee Zulu, cooling CQ 20 m and standing by.", ["G4XYZ", "G4XYZ"]),
        ("Belta Lima, one hotel, bravo, Charlie portable. This is Whiskey Free, Lima, Pata, Lima. Good evening. Your signal is 57.", ["DL1HBC/P", "W3LPL"]),
        ("My name is peter golf for x-ray Yankee Zulu back to you.", ["G4XYZ"]),
        ("CQ CQ from IZ2ABC and IK2AB", ["IZ2ABC", "IK2AB"]), ("Italia Kilo due Alfa Bravo Italia Kilo due Alfa Bravo", ["IK2AB", "IK2AB"]),
        ("a Roma ci sono 21 gradi, a Milano 2 ore di coda per Torino", []), ("Visibility 9 kilometres. Tango, Bravo Hotel, at 1755 wind 320 degrees, 13 knots", []),
        ("I have one hotel for you in London, two in Lima and three in Quebec", []), ("ti ricevo cinque nove più dieci, qui a Bologna due gradi", []), ("Romeo e Mario sono a Napoli", [])]
    for (t, w) in c { let v = SpokenCalls.find(t); print(v == w ? "ok " : "NO ", v, v == w ? "" : "atteso \(w)", "|", t.prefix(60)) }
    exit(0)
}
if args.contains("--parse") {   // parsing of the frequency typed by hand
    let c: [(String, Double?)] = [("14074", 14074), ("14074,5", 14074.5), ("14.074,50", 14074.5), ("14.074", 14074), ("14,074", 14074), ("7.171", 7171), ("518", 518), ("10099,3", 10099.3), ("10.099,3 kHz", 10099.3),
        ("14.0956 MHz", 14095.6), ("3.573", 3573), ("28.074,00", 28074), ("14.095,6", 14095.6), ("1.840", 1840), ("", nil), ("abc", nil), ("99999", nil), ("5", nil), ("489,0", 489), ("10.147,30", 10147.3)]
    for (s, w) in c { let v = KiwiTune.parse(s); print(v == w ? "ok " : "NO ", "\"\(s)\" →", v ?? -1, v.map(KiwiTune.show) ?? "") }
    for k in [14074, 518, 10099.3, 3573.05] { let v = KiwiTune.parse(KiwiTune.show(k)); print(v == k ? "ok " : "NO ", k, KiwiTune.show(k), v ?? -1) }
    exit(0)
}
if let h = opt("--kiwi") {   // live test: --kiwi host:port --khz 14074 [--mode LSB] [--sec 30] [--khz2 7074]
    if h == "elenco" {
        let l = KiwiServer.parse(try! Data(contentsOf: KiwiServer.listURL)); print(l.count, "ricevitori")
        for s in l.filter({ $0.place.lowercased().contains((opt("--find") ?? "Italy").lowercased()) }).sorted(by: { $0.snr > $1.snr }) { print(s.free, "/", s.max, s.snr, s.place, "|", s.antenna.prefix(40), "|", s.url) }
        exit(0)
    }
    let q = DispatchQueue(label: "kiwi"), k = KiwiSource(queue: q); var t = KiwiTune()
    t.url = h; t.kHz = Double(opt("--khz") ?? "14074")!; t.mode = KiwiMode(rawValue: opt("--mode") ?? "USB")!
    let t0 = Date(); var d: ModeDetector?, n = 0, blocks = 0
    k.onState = { print(String(format: "%5.1f s", Date().timeIntervalSince(t0)), $0) }
    k.onSamples = { x, r in if d == nil { d = ModeDetector(sampleRate: r); print("audio a", r, "Hz dopo", String(format: "%.1f s", Date().timeIntervalSince(t0))) }; n += x.count; blocks += 1; d!.process(x) }
    func report() { q.sync { print(t.label, "|", n, "campioni,", blocks, "blocchi, S", k.smeter); d?.signals.forEach { print("  ", show($0), t.radio($0.hit.center).map { String(format: "%.2f kHz", $0) } ?? "") } } }
    let sec = Double(opt("--sec") ?? "30")!
    q.async { k.start(t) }; Thread.sleep(forTimeInterval: sec); report()
    if let f = opt("--khz2") { t.kHz = Double(f)!; q.async { d = nil; n = 0; k.retune(t) }; Thread.sleep(forTimeInterval: sec); report() }
    q.sync { k.stop() }; Thread.sleep(forTimeInterval: 0.5); exit(0)
}
if let n = opt("--iqnoise").flatMap(Double.init) { iqNoise(n); exit(0) }      // false alarms of the readers of raw signals, in seconds of noise
if args.contains("--voices") { GenVhf.voices(); exit(0) }      // pieces of digital voice, bit by bit
if let n = opt("--airnoise").flatMap(Double.init) { GenAir.noise(n); exit(0) }      // false alarms and computing time of MPT1327, MSK144, ARDOP, UAT
if let f = opt("--uat") { GenAir.frames(f); exit(0) }      // frames written by dump978, put back on the air
if let k = args.firstIndex(of: "--airfile"), k + 2 < args.count { GenAir.file(args[k + 1], args[k + 2]); exit(0) }      // rds|uat OUT.cu8, for --rtltcp
if args.contains("--air") { GenAir.bench(Int(opt("--tries") ?? "12")!); exit(0) }      // UAT, ARDOP, Inmarsat-C, EDACS
if args.contains("--trunk") { GenTrunk.bench(Int(opt("--tries") ?? "12")!); exit(0) }      // FLEX, fast packet, dPMR, TETRA, MPT1327, RDS
if args.contains("--vhf") { GenVhf.bench(Int(opt("--tries") ?? "12")!); exit(0) }      // digital voice, pagers and balloons from generated raw signals
#if canImport(Network)
if let p = opt("--rtltcp").flatMap(UInt16.init) { FakeStick.serve(p) }      // a stick on the network that is not there, to try the app
#endif
if args.contains("--lrpt") { GenLrpt.run(args.dropFirst().filter { $0.hasSuffix(".wav") }); exit(0) }      // weather satellites
#if canImport(Darwin)
if args.contains("--rig") { exit(RigBench.run(opt("--rig")) ? 0 : 1) }
#endif
#if canImport(Darwin)
if let k = opt("--fakerig") { RigBench.stay(k, Double(opt("--seconds") ?? "") ?? 60); exit(0) }
#endif
if let o = opt("--cu8"), let f = opt("--sky") { try! Data(GenLrpt.stick(f)).write(to: URL(fileURLWithPath: o)); exit(0) }      // for scripts/fakestick.c
if let k = opt("--wide") { GenWide.run(k, args.dropFirst().filter { $0.hasSuffix(".cu8") || $0.hasSuffix(".bin") }); exit(0) }      // aircraft and sensors from recordings of a stick
if args.contains("--iq") { iqFiles(); exit(0) }      // --iq FILE…: raw 48 kHz signal from OpenWebRX (.s16… or .adpcm…)
if let h = opt("--openweb") {   // live test: --openweb URL [--khz 144800 --mode NBFM] [--sec 30] [--band NAME]; without --khz the receiver's own frequency
    let q = DispatchQueue(label: "open"), k = OpenWebSource(queue: q); var t = KiwiTune(), d: ModeDetector?, all: [Float] = [], last = OpenBand(); let t0 = Date()
    t.kind = .open; t.url = h; if let f = opt("--khz").flatMap(Double.init) { t.kHz = f; t.mode = KiwiMode(rawValue: opt("--mode") ?? "USB")! }
    k.onState = { print(String(format: "%5.1f s", Date().timeIntervalSince(t0)), $0) }
    k.onBand = { b in last = b; print("band", b.lo, b.hi, "start", b.start, b.mode.rawValue, "active", b.active, "clients", b.clients, "|", b.profiles.map { "\($0.name) \(Int($0.lo))-\(Int($0.hi))" }.prefix(6)) }
    k.onTune = { print("adopted", $0.label); t = $0 }
    k.onSamples = { x, r in if d == nil { d = ModeDetector(sampleRate: r); d!.fm = t.mode == .fm; print("audio at", r, "Hz") }; all += x; d!.process(x) }
    k.onRaw = { i, q in if d == nil { d = ModeDetector(sampleRate: 48000); d!.fm = true; d!.onRead = { print(String(format: "%5.1f s", Date().timeIntervalSince(t0)), $0.mode, $0.done ? "■" : "▶", $0.from ?? "-", "|", $0.text) }; print("raw signal at 48000 Hz") }; d!.processRaw(i, q) }
    let sec = Double(opt("--sec") ?? "30")!
    func report() { q.sync { let e = (all.map { $0 * $0 }.reduce(0, +) / Float(max(1, all.count))).squareRoot(); print(t.label, "| seconds", Double(all.count) / 12000, "rms", e, "S", k.smeter); d?.signals.forEach { print("  ", show($0)) } } }
    q.async { k.start(t, adopt: opt("--khz") == nil) }; Thread.sleep(forTimeInterval: sec); report()
    // changes the band only if nobody else is listening, or if that radio has just one
    if let n = opt("--band") { q.sync { if let p = last.profiles.first(where: { $0.name.contains(n) }), last.clients <= 1 || last.profiles.filter({ $0.id.split(separator: "|")[0] == p.id.split(separator: "|")[0] }).count == 1 { print("switching to", p.name); all = []; d = nil; k.choose(p.id) } else { print("not switched: clients", last.clients) } }; Thread.sleep(forTimeInterval: sec); report() }
    q.sync { k.stop() }; Thread.sleep(forTimeInterval: 0.5); exit(0)
}
if args.contains("--weblist") {
    let l = WebServer.parse(try! Data(contentsOf: WebServer.listURL)); for k in KiwiTune.Kind.allCases { print(k.rawValue, l.filter { $0.kind == k }.count) }
    for s in l.sorted(by: { $0.km(from: "JN45")! < $1.km(from: "JN45")! }).prefix(12) { print(s.km(from: "JN45")!, "km", s.kind.rawValue, s.name.prefix(60), s.url) }
    for (a, b, w) in [("145,5", 144000.0...146000.0, 145500.0), ("145500", 144000...146000, 145500), ("145.500,00", 144000...146000, 145500), ("433.92 MHz", 432000...435000, 433920), ("7074", 7000...7200, 7074)] { print(KiwiTune.parse(a, limits: 5...12e6, band: b) == w ? "ok " : "NO ", a) }
    exit(0)
}
if let out = opt("--hell"), let src = opt("--from"), let (x, r) = load(src) {   // Feld Hell image in PGM format
    let d = ModeDetector(sampleRate: r), t0 = Date()
    for i in stride(from: 0, to: x.count, by: 400) { d.process(Array(x[i..<min(x.count, i + 400)])) }
    for s in d.signals { if let g = s.hell { try! (Data("P5 \(g.width) \(g.height) 255\n".utf8) + Data(g.pixels)).write(to: URL(fileURLWithPath: out)); print(show(s), g.width, "colonne,", Date().timeIntervalSince(t0), "s") } }
    exit(0)
}
if args.contains("--p3") {
    if args.dropFirst(2).isEmpty { GenPactor3.bench() }
    for p in args.dropFirst(2) where !p.hasPrefix("--") {
        guard let (a, r) = load(p) else { continue }; let y = to8k(a, r) + [Float](repeating: 0, count: 40000), d = Pactor3Reader(); var t = "", k = "", worst = 0.0; let t0 = Date()
        for i in stride(from: 0, to: y.count, by: 20000) { let t1 = Date(), c = Array(y[i..<min(y.count, i + 20000)]), o = d.push(c, now: Double(i + c.count) / 8000); worst = max(worst, Date().timeIntervalSince(t1)); if let h = o.hits.last { k = h.detail; print(String(format: "%6.1f s ", Double(i) / 8000), Int((h.lo + h.hi) / 2), k) }; if let q = o.reads.last { t = q.text } }
        print("==", (p as NSString).lastPathComponent, "|", k, String(format: "| %.1f s su %.0f, peggiore %.2f\n", Date().timeIntervalSince(t0), Double(y.count) / 8000, worst), t)
    }
    exit(0)
}
if args.contains("--110c") {
    let files = args.dropFirst(2).filter { !$0.hasPrefix("--") }; if files.isEmpty { Gen110C.bench() }
    for p in files { guard let (x, r) = load(p) else { continue }; let y = to8k(x, r)
        let t0 = Date(), o = Gen110C.read([Float](repeating: 0, count: 3000) + y + [Float](repeating: 0, count: 20000)); print("==", (p as NSString).lastPathComponent, "|", o.detail, "|", o.text.prefix(600), String(format: "| %.1f s su %.1f", Date().timeIntervalSince(t0), Double(y.count) / 8000)) }
    exit(0)
}
if args.contains("--stanagsens") { StanagProbe.bench(); exit(0) }
if let f = opt("--stanag"), let (x, r) = load(f) { StanagProbe.run(x, r, slow: args.contains("--4529")); exit(0) }
if let dir = opt("--clips"), let src = opt("--from"), let (x, r) = load(src) {
    let dest = URL(fileURLWithPath: dir), st = ClipStore(folder: dest); st.every = 20
    let d = ModeDetector(sampleRate: r)
    for i in stride(from: 0, to: x.count, by: 400) { d.process(Array(x[i..<min(x.count, i + 400)])); st.consider(d) }
    print("spezzoni \(st.count), \(st.bytes) byte, problema: \(st.problem ?? "nessuno")")
    for s in d.signals { let q = s.qso; print(s.hit.mode, "| da", q.from ?? "-", "a", q.to ?? "-", "nome", q.name ?? "-", "qth", q.qth ?? "-", "rst", q.rst ?? "-", "\n   ", s.log.replacingOccurrences(of: "\n", with: "¶")) }
    // user's name, then space limit: the named ones must stay
    if let s = d.signals.first(where: { $0.hit.mode.hasPrefix("PSK") }) { print("etichetta:", st.label(s, d, "PROVA NOME")) }
    st.maxBytes = 700_000; st.newSession()
    for i in stride(from: 0, to: min(x.count, Int(25 * r)), by: 400) { d.process(Array(x[i..<min(x.count, i + 400)])); st.consider(d) }
    let left = (try! FileManager.default.contentsOfDirectory(at: dest, includingPropertiesForKeys: nil)).filter { $0.pathExtension == "wav" }
    print("con tetto 700 kB: \(st.count) spezzoni, \(st.bytes) byte; con nome utente: \(left.compactMap { st.info($0)?.label })")
    exit(0)
}
if args.count > 1, !args[1].hasPrefix("-") {
    guard let (x, r) = load(args[1]) else { print("file illeggibile"); exit(1) }
    Prof.on = args.contains("--prof")
    let s = run(x, r, live: true); print("— fine —"); s.forEach { print(show($0)) }
    if Prof.on { for (k, v) in Prof.t.sorted(by: { $0.value > $1.value }).prefix(12) { print(String(format: "%6.1f s  ", v) + k) } }
    exit(0)
}

#if canImport(CoreGraphics)
if let dir = opt("--showcase") { Showcase.run(dir); exit(0) }      // sample signals for the pictures in the README
#endif
if let out = opt("--list-signals") { listSignals(out); exit(0) }      // for scripts/log.sh
if args.contains("--areas"), !args.contains("--alone") { areasBench(); exit(0) }      // areas of unknown signals over the others
if args.contains("--holes") { holesBench(); exit(0) }      // callsigns with holes, idle and lost packets: for scripts/log.sh
if let out = opt("--scene") {   // several stations together, to try the app
    var r = RNG(s: 7); let D = 60.0, n = Int(D * fs); var mix = [Float](repeating: 0, count: n)
    func put(_ x: [Float], _ a: Float, _ at: Double) { for i in x.indices where i + Int(at * fs) < n { mix[i + Int(at * fs)] += a * x[i] } }
    put(rtty(600, 45.45, 170, D, inv: false, &r), 1, 0); put(psk(950, 31.25, D, mode: 0, &r), 0.7, 0); put(cw(1200, 22, D, &r), 0.8, 0)
    put(olivia(1550, 8, 250, D, contestia: false, &r), 0.8, 0)
    let ft8 = SyncMode.all[0]
    for t in [0.5, 15.5, 30.5, 45.5] { for f in [1850.0, 2010, 2130, 2400] { put(slot(ft8, f, &r), 0.3, t) } }
    let x = channel(mix, pre: 0, total: D, Chan(snr: 12), &r)
    try! WavFile.save(x, rate: fs, to: URL(fileURLWithPath: out))
    exit(0)
}

struct Case { var name: String, want: [String], len: Double, make: (inout RNG) -> [Float] }
func F(_ r: inout RNG, _ bw: Double) -> Double { let a = 400 + bw / 2, b = 2600 - bw / 2; return a + (b - a) * r.u() }
var cases: [Case] = []
for (b, s) in [(45.45, 170.0), (50, 450), (75, 170), (50, 170)] { for inv in [false, true] where !(inv && s == 450) {
    cases.append(Case(name: "RTTY \(Int(b))/\(Int(s))\(inv ? " inv" : "")", want: ["RTTY \(Int(b))"], len: 25) { r in rtty(F(&r, s + 80), b, s, 24, inv: inv, &r) }) } }
cases.append(Case(name: "NAVTEX", want: ["SITOR-B"], len: 25) { r in navtex(F(&r, 280), 24, &r) })
cases.append(Case(name: "DSC", want: ["DSC"], len: 14) { r in dsc(F(&r, 280), &r) })
cases.append(Case(name: "Packet 300", want: ["Packet 300"], len: 12) { r in packet(F(&r, 500), &r) })
for R in [31.25, 62.5, 125, 250.0] { cases.append(Case(name: "PSK\(R == 62.5 ? 63 : Int(R))", want: ["PSK\(R == 62.5 ? 63 : Int(R))"], len: 25) { r in psk(F(&r, 2 * R), R, 24, mode: 0, &r) }) }
cases.append(Case(name: "PSK31 riposo", want: ["PSK31"], len: 25) { r in psk(F(&r, 62), 31.25, 24, mode: 1, &r) })
for R in [31.25, 62.5, 125.0] { cases.append(Case(name: "QPSK\(R == 62.5 ? 63 : Int(R))", want: ["QPSK\(R == 62.5 ? 63 : Int(R))"], len: 25) { r in psk(F(&r, 2 * R), R, 24, mode: 2, &r) }) }
for m in SyncMode.all { cases.append(Case(name: m.name, want: [m.name], len: Double(m.nsym) * m.sym + 7) { r in slot(m, F(&r, 200) - 80, &r) }) }
for (n, bw) in [(4, 250.0), (8, 250), (8, 500), (16, 500), (16, 1000), (32, 1000), (4, 500)] { for c in [false, true] {
    let k = "\(c ? "Contestia" : "Olivia") \(n)/\(Int(bw))"
    cases.append(Case(name: k, want: [k], len: 30) { r in olivia(F(&r, bw), n, bw, 29, contestia: c, &r) }) } }
func randomTones(_ n: Int, _ b: Double, _ r: inout RNG) -> [Float] {
    let f = F(&r, Double(n) * b), f0: Double = f - Double(n) * b / 2
    var s: [Int] = []; for _ in 0..<Int(24 * b) { s.append(r.i(n)) }
    return tones(s, 1 / b, b, f0)
}
func domino(_ b: Double, _ sp: Double, _ r: inout RNG) -> [Float] {
    let f = F(&r, 18 * sp), f0: Double = f - 9 * sp
    var t = 0, s: [Int] = []; for _ in 0..<Int(24 * b) { t = (t + 2 + r.i(16)) % 18; s.append(t) }
    return tones(s, 1 / b, sp, f0)
}
let mf: [(String, Int, Double)] = [("MFSK16", 16, 15.625), ("MFSK32", 16, 31.25), ("MFSK8", 32, 7.8125)]
for (k, n, b) in mf { cases.append(Case(name: k, want: [k], len: 25) { r in randomTones(n, b, &r) }) }
let dom: [(String, Double, Double)] = [("4", 3.90625, 7.8125), ("5", 11025 / 2048.0, 11025 / 1024.0), ("8", 7.8125, 15.625), ("11", 11025 / 1024.0, 11025 / 1024.0), ("16", 15.625, 15.625), ("22", 11025 / 512.0, 11025 / 512.0)]
for (k, b, sp) in dom {
    cases.append(Case(name: "DominoEX \(k)", want: ["DominoEX / THOR \(k)"], len: 25) { r in domino(b, sp, &r) })
}
let syncMs: [String: Double] = ["Martin M1": 4.862, "Martin M2": 4.862, "PD50": 20, "PD90": 20, "PD120": 20, "PD160": 20, "PD180": 20, "PD240": 20, "PD290": 20]
for (n, p) in Picture.sstv { cases.append(Case(name: "SSTV \(n)", want: ["SSTV \(n)"], len: 25) { r in sstv(p, syncMs[n] ?? 9, 24, vis: nil, &r) }) }
cases.append(Case(name: "SSTV VIS (6 s)", want: ["SSTV Scottie S1"], len: 9) { r in sstv(428.22, 9, 5, vis: 60, &r) })
cases.append(Case(name: "Meteofax", want: ["Meteofax"], len: 25) { r in fax(24, &r) })
cases.append(Case(name: "Feld Hell", want: ["Feld Hell"], len: 25) { r in hell(F(&r, 350), 24, &r) })
for w in [12.0, 20, 30] { cases.append(Case(name: "CW \(Int(w)) WPM", want: ["CW"], len: 25) { r in cw(F(&r, 100), w, 24, &r) }) }
cases.append(Case(name: "ALE 2G", want: ["ALE 2G"], len: 20) { r in ale(18, &r) })
cases.append(Case(name: "STANAG 4285", want: ["STANAG 4285"], len: 20) { r in serial(256, { $0 < 80 || ($0 - 80) % 48 >= 32 }, 18, &r) })
cases.append(Case(name: "HFDL", want: ["HFDL"], len: 24) { r in       // 2.2 s bursts: tone, then 30 data symbols and 15 known ones
    let T = (0..<15).map { _ in r.i(2) == 1 ? 1.0 : -1.0 }; var y = [Float]()
    for _ in 0..<5 {
        y += (0..<2000).map { k in Float(sin(2 * Double.pi * 1440 / fs * Double(k))) }
        let sym = (0..<(45 * 72)).map { k -> Double in k % 45 >= 30 ? T[k % 45 - 30] : r.i(2) == 1 ? 1 : -1 }
        var z = 0.0, z2 = 0.0
        y += (0..<Int(Double(sym.count) * fs / 1800)).map { k in
            z += (sym[min(sym.count - 1, Int(Double(k) * 1800 / fs))] - z) * 0.6; z2 += (z - z2) * 0.6
            return Float(1.3 * z2 * sin(2 * Double.pi * 1440 / fs * Double(k)))
        }
        y += [Float](repeating: 0, count: 16000 + 400 * r.i(20))
    }
    return y
})
cases.append(Case(name: "MIL-188-110A", want: ["MIL-188-110A"], len: 20) { r in serial(160, { $0 % 40 >= 20 }, 18, &r) })
cases.append(Case(name: "RSID+Olivia 8/500", want: ["Olivia 8/500"], len: 8) { r in let f = F(&r, 500); return tones(Rsid.encode(72), Rsid.sym, Rsid.spacing, f - 7 * Rsid.spacing) + olivia(f, 8, 500, 4, contestia: false, &r) })
cases.append(Case(name: "RSID (MT63-1000L)", want: ["MT63-1000L"], len: 8) { r in tones(Rsid.encode(12), Rsid.sym, Rsid.spacing, F(&r, 300) - 7 * Rsid.spacing) })

cases += utilityCases()
if let dir = opt("--export") { Research.export(dir, cases); exit(0) }      // signals in quantity for the trial of #32
if args.contains("--areas") { aloneBench(cases); exit(0) }      // each mode alone: no unknown area beside it

// traps: no mode name must appear
var traps: [Case] = utilityTraps()
func trap(_ n: String, _ l: Double, _ f: @escaping (inout RNG) -> [Float]) { traps.append(Case(name: n, want: [], len: l, make: f)) }
trap("solo rumore", 300) { _ in [] }
trap("portanti", 60) { r in
    let w = (0..<3).map { _ in 2 * Double.pi * F(&r, 10) / fs }
    return (0..<480000).map { k -> Float in let t = Double(k); return Float(sin(w[0] * t) + sin(w[1] * t) + sin(w[2] * t)) }
}
trap("impulsi 10/s", 60) { r in (0..<480000).map { $0 % 800 < 24 ? Float(r.g()) : 0 } }
trap("raffiche di rumore", 60) { r in     // 200 Hz wide packets that come and go, as at 10102 kHz
    var y = [Float](repeating: 0, count: 480000), k = 0
    while k < 480000 {
        let on = Int(1600 + 8000 * r.u()), f = 3090.0, gap = Int(2400 + 16000 * r.u())
        var a = 0.0, b = 0.0
        for i in k..<min(480000, k + on) { a += (r.g() - a) * 0.08; b += (r.g() - b) * 0.08; let t = 2 * Double.pi * f / fs * Double(i); y[i] = Float(6 * (a * cos(t) - b * sin(t))) }
        k += on + gap
    }
    return y
}
trap("radar 40 impulsi/s", 60) { r in let f0 = 600 + 800 * r.u(), sw = 1500 * r.u(); return (0..<480000).map { k -> Float in let j = k % 200; guard j < 44 else { return 0 }; let t = Double(j) / fs; return Float(4 * sin(2 * Double.pi * (f0 * t + sw * t * t / 0.011))) } }
trap("telescrivente a riposo", 60) { r in let f0 = 500 + 1500 * r.u(); var ph = 0.0; return (0..<480000).map { k -> Float in ph += 2 * Double.pi * (f0 + ((k / 160) % 2 == 0 ? 85 : -85)) / fs; return Float(2 * sin(ph)) } }
trap("ronzio 100 Hz", 60) { r in (0..<480000).map { k -> Float in let e = pow(abs(sin(2 * Double.pi * 50 / fs * Double(k))), 40); return Float(e * r.g()) } }
trap("toni casuali", 60) { r in fsk((0..<500).map { _ -> (Double, Double) in (400 + 2000 * r.u(), 0.03 + 0.2 * r.u()) }) }
trap("FSK casuale 110 baud", 60) { r in bitsFsk((0..<6600).map { _ in r.i(2) == 1 }, 110, 1300, 300) }
for p in args.indices where args[p] == "--voice" && p + 1 < args.count {
    if let (x, _) = load(args[p + 1]) { traps.append(Case(name: "voce " + (args[p + 1] as NSString).lastPathComponent, want: [], len: Double(x.count) / fs + 1) { _ in x }) }
}

// crowded band: many stations of the same mode, with different strengths and delays, as at 14.074
for m in SyncMode.all where ["FT8", "FT4", "JS8 normale", "JS8 veloce", "JS8 turbo"].contains(m.name) {
    let T = Double(m.nsym) * m.sym, slotLen = m.name == "FT4" ? 7.5 : m.sym >= 0.16 ? 15.0 : m.sym >= 0.1 ? 10 : 6
    traps.append(Case(name: "folla " + m.name, want: [m.name], len: 46) { r in
        var x = [Float](repeating: 0, count: Int(45 * fs)), t = 0.3
        while t + T + 1 < 45 {
            for _ in 0..<30 {
                let a = Float(pow(10, -1.2 * r.u())), y = slot(m, 350 + (2300 - m.width) * r.u(), &r), at = Int((t + 0.8 * r.u()) * fs)
                for i in y.indices where at + i < x.count { x[at + i] += a * y[i] }
            }
            t += slotLen
        }
        return x
    })
}
let seedBase = Int(opt("--base") ?? "0")!
let seeds = Int(opt("--seeds") ?? "3")!, only = opt("--only"), verbose = args.contains("-v")
var conds: [(String, Chan)] = [("pulito", Chan(snr: 20)), ("0 dB", Chan(snr: 0)), ("fading 10dB", Chan(snr: 10, fade: true)), ("impulsi 10dB", Chan(snr: 10, impulses: 3)), ("portante 10dB", Chan(snr: 10, carrier: true))]
if let s = opt("--snr") { conds = s.split(separator: ",").map { ("\($0) dB", Chan(snr: Double($0)!)) } }
if args.contains("--traps") { cases = [] }
if !args.contains("--traps") && !args.contains("--all") { traps = [] }
if let o = only { cases = cases.filter { $0.name.contains(o) }; traps = traps.filter { $0.name.contains(o) } }
// --part 2/6: one case in six, for several computers sharing the work
if let p = opt("--part")?.split(separator: "/").compactMap({ Int($0) }), p.count == 2, p[1] > 0 {
    cases = cases.enumerated().filter { $0.offset % p[1] == p[0] - 1 }.map(\.element); traps = traps.enumerated().filter { $0.offset % p[1] == p[0] - 1 }.map(\.element)
}

func hash(_ s: String) -> UInt64 { s.utf8.reduce(14695981039346656037) { ($0 ^ UInt64($1)) &* 1099511628211 } }
let lock = NSLock()
struct Job { var c: Int, k: Int, s: Int, trap: Bool }
var jobs: [Job] = []
for c in cases.indices { for k in conds.indices { for s in 0..<seeds { jobs.append(Job(c: c, k: k, s: s, trap: false)) } } }
let trapConds = [Chan(snr: 20), Chan(snr: 3)]
for c in traps.indices { for k in 0..<2 { for s in 0..<seeds { jobs.append(Job(c: c, k: k, s: s, trap: true)) } } }
var good: [Int: Int] = [:], named: [Int: Int] = [:], wrong: [String: [String: Int]] = [:], first: [Double] = [], notes: [String] = [], audio = 0.0
Prof.on = args.contains("--prof")
let t0 = Date()
DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
    let j = jobs[i], c = j.trap ? traps[j.c] : cases[j.c]
    var r = RNG(s: hash(c.name) &+ UInt64(j.k * 1000 + j.s + seedBase))
    let ch = j.trap ? trapConds[j.k] : conds[j.k].1, pre = j.trap ? 0 : 0.3 + 2 * r.u()
    let x = channel(c.make(&r), pre: pre, total: c.len + (j.trap ? 0 : 2.5), ch, &r)
    let sig = run(x, fs)
    lock.lock(); defer { lock.unlock() }
    audio += Double(x.count) / fs
    let names = sig.filter { $0.hit.certainty > .described }
    let ok = names.contains { c.want.contains(where: $0.hit.mode.hasPrefix) }
    if ok { good[j.c * 100 + j.k, default: 0] += 1; first.append(names.first { c.want.contains(where: $0.hit.mode.hasPrefix) }!.first) }
    for n in names where !c.want.contains(where: n.hit.mode.hasPrefix) && !(j.trap && c.name.hasPrefix("radar") && n.hit.mode == "Radar") { wrong[c.name, default: [:]]["\(n.hit.mode)\(n.hit.certainty == .verified ? "!" : "")", default: 0] += 1 ; if args.contains("--false") { print("FALSO \(c.name) | condizione \(j.k) seme \(j.s + seedBase) | \(show(n))"); fflush(stdout) } }
    if verbose { notes.append("\(c.name) | \(j.trap ? "trappola \(j.k)" : conds[j.k].0) #\(j.s) \(ok ? "ok" : "--")\n" + sig.map { "      " + show($0) }.joined(separator: "\n")) }
}
notes.sorted().forEach { print($0) }
func pad(_ s: String, _ n: Int) -> String { s.padding(toLength: n, withPad: " ", startingAt: 0) }
if !cases.isEmpty {
    print(pad("MODO", 22) + conds.map { pad($0.0, 15) }.joined() + "NOMI SBAGLIATI")
    var tot = [Int](repeating: 0, count: conds.count)
    for c in cases.indices {
        let v = conds.indices.map { good[c * 100 + $0] ?? 0 }; for k in v.indices { tot[k] += v[k] }
        print(pad(cases[c].name, 22) + v.map { pad($0 == seeds ? "✓" : "\($0)/\(seeds)", 15) }.joined() + (wrong[cases[c].name].map { $0.map { "\($0.key)×\($0.value)" }.sorted().joined(separator: ", ") } ?? ""))
    }
    print(pad("TOTALE", 22) + tot.map { pad(String(format: "%.1f%%", 100 * Double($0) / Double(cases.count * seeds)), 15) }.joined())
    print(String(format: "nome dopo %.1f s (mediana, incluso il silenzio iniziale)", first.sorted()[first.count / 2]))
}
for t in traps { print("trappola " + pad(t.name, 24) + (wrong[t.name].map { "FALSI: " + $0.map { "\($0.key)×\($0.value)" }.sorted().joined(separator: ", ") } ?? "nessun falso")) }
print(String(format: "%.0f s di audio in %.1f s", audio, Date().timeIntervalSince(t0)))
if Prof.on { for (k, v) in Prof.t.sorted(by: { $0.value > $1.value }) { print(pad(k, 20) + String(format: "%.1f s", v)) } }
