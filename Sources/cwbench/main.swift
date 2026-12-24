import Foundation
import AVFoundation
import CWCore
import Accelerate

// Generatore casuale riproducibile
struct RNG { var s: UInt64
    mutating func u() -> Double { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Double(s >> 11) / 9007199254740992 }
    mutating func g() -> Double { (-2 * log(max(u(), 1e-300))).squareRoot() * cos(2 * .pi * u()) }
}
let code = Dictionary(uniqueKeysWithValues: Morse.table.map { ($0.0, $0.1) })

struct Scenario {
    var name: String, wpm = 20.0, snr = 10.0, jitter = 0.0, tone = 650.0
    var qsb = 0.0, qsbHz = 0.2, qrn = 0.0, crash = false, carrier = 0.0, qrm = 0.0, qrmHz = 120.0
    var drift = 0.0, agc = false, wpm2: Double? = nil, filter = false, dahRatio = 3.0, lock = false
    var band: (Double, Double)? = nil      // filtro ripido della radio (Hz)
}
let sr = 48000.0
let args = CommandLine.arguments
let trace = args.contains("--trace")

func key(_ text: String, _ sc: Scenario, _ rng: inout RNG, lead: Double) -> [Double] {
    // sequenza di (acceso, durata)
    var env = [Double](repeating: 0, count: Int(lead * sr))
    let chars = Array(text)
    for (ci, c) in chars.enumerated() {
        let w = (sc.wpm2 != nil && ci >= chars.count / 2) ? sc.wpm2! : sc.wpm
        let u = 1.2 / w
        func add(_ on: Bool, _ d: Double) {
            let n = Int(d * max(0.4, 1 + sc.jitter * rng.g()) * sr)
            env += [Double](repeating: on ? 1 : 0, count: n)
        }
        if c == " " { add(false, 4 * u); continue }
        for (k, e) in code[String(c)]!.enumerated() {
            if k > 0 { add(false, u) }
            add(true, e == "-" ? sc.dahRatio * u : u)
        }
        add(false, 3 * u)
    }
    env += [Double](repeating: 0, count: Int(1.5 * sr))
    // fronti da 5 ms
    let r = Int(0.005 * sr); var acc = 0.0; var out = env
    for i in env.indices { acc += env[i] - (i >= r ? env[i - r] : 0); out[i] = acc / Double(r) }
    return out
}

func synth(_ text: String, _ sc: Scenario, seed: UInt64) -> [Float] {
    var rng = RNG(s: seed &* 0x9E3779B97F4A7C15 | 1)
    for _ in 0..<10 { _ = rng.u() }
    let env = key(text, sc, &rng, lead: 1.0)
    let sigma = 0.05                                  // rumore bianco su 24 kHz
    let n2500 = sigma * sigma * 2500 / (sr / 2)
    let A = (2 * n2500 * pow(10, sc.snr / 10)).squareRoot()
    var qrmEnv: [Double] = []
    if sc.qrm > 0 {
        var s2 = sc; s2.wpm = 27; s2.wpm2 = nil
        while qrmEnv.count < env.count { qrmEnv += key("TEST DE K1ABC K1ABC UR 599 05", s2, &rng, lead: 0.2) }
    }
    var out = [Float](repeating: 0, count: env.count)
    var ph = 0.0, ph2 = 0.0, crashLeft = 0, crashAmp = 0.0, imp = 0.0, gain = 1.0
    let ph0 = rng.u() * 6.28
    // filtro radio: due biquad passa-banda in cascata
    let f0 = 650.0, Q = 1.6, w0 = 2 * Double.pi * f0 / sr, al = sin(w0) / (2 * Q)
    var z = [Double](repeating: 0, count: 8)
    func bp(_ x: Double, _ o: Int) -> Double {
        let y = (al * x - al * z[o + 1] + 2 * cos(w0) * z[o + 2] - (1 - al) * z[o + 3]) / (1 + al)
        z[o + 1] = z[o]; z[o] = x; z[o + 3] = z[o + 2]; z[o + 2] = y
        return y
    }
    for i in out.indices {
        let t = Double(i) / sr
        ph += 2 * .pi * (sc.tone + sc.drift * t) / sr
        var a = A
        if sc.qsb > 0 { a *= pow(10, -sc.qsb / 20 * (0.5 - 0.5 * cos(2 * .pi * sc.qsbHz * t + ph0))) }
        var x = a * env[i] * sin(ph) + sigma * rng.g()
        if sc.carrier > 0 { x += A * sc.carrier * sin(2 * .pi * 1050 * t) }
        if sc.qrm > 0 { ph2 += 2 * .pi * (sc.tone + sc.qrmHz) / sr; x += A * sc.qrm * qrmEnv[i] * sin(ph2) }
        if sc.qrn > 0 {
            if rng.u() < sc.qrn / sr { imp = 40 * sigma * (0.5 + rng.u()) }
            if imp > sigma * 0.1 { x += imp * rng.g(); imp *= 0.985 }
        }
        if sc.crash {
            if crashLeft == 0, rng.u() < 0.4 / sr { crashLeft = Int((0.05 + 0.2 * rng.u()) * sr); crashAmp = sigma * (3 + 6 * rng.u()) }
            if crashLeft > 0 { crashLeft -= 1; x += crashAmp * rng.g() }
        }
        if sc.band != nil { out[i] = Float(x); continue }
        if sc.filter { x = bp(bp(x, 0), 4) }
        if sc.agc {
            let e = abs(x) * gain
            gain *= e > 0.2 ? 1 - 0.002 * min(5, e / 0.2) : 1 + 0.6 / sr * 8
            gain = min(gain, 8); x *= gain
        }
        out[i] = Float(x)
    }
    if let (lo, hi) = sc.band {
        // FIR ripido (bordi ~60 Hz, ~-75 dB fuori banda) + fruscio della scheda audio
        let n = 4801, c = n / 2
        let h = (0..<n).map { k -> Float in
            let t = Double(k - c), w = 0.42 - 0.5 * cos(2 * .pi * Double(k) / Double(n - 1)) + 0.08 * cos(4 * .pi * Double(k) / Double(n - 1))
            let v = t == 0 ? 2 * (hi - lo) / sr : (sin(2 * .pi * hi * t / sr) - sin(2 * .pi * lo * t / sr)) / (.pi * t)
            return Float(v * w)
        }
        let padded = [Float](repeating: 0, count: c) + out + [Float](repeating: 0, count: c)
        vDSP_conv(padded, 1, h, 1, &out, 1, vDSP_Length(out.count), vDSP_Length(n))
        for i in out.indices { out[i] += Float(sigma * 1e-3 * rng.g()) }
    }
    return out
}

func cer(_ ref: String, _ hyp: String) -> Double {
    let a = Array(ref.filter { $0 != "\n" }), b = Array(hyp.replacingOccurrences(of: "\n", with: "").trimmingCharacters(in: .whitespaces))
    var d = Array(0...b.count)
    for i in 0..<a.count {
        var p = d[0]; d[0] = i + 1
        for j in 0..<b.count { let c = min(d[j + 1] + 1, d[j] + 1, p + (a[i] == b[j] ? 0 : 1)); p = d[j + 1]; d[j + 1] = c }
    }
    return Double(d[b.count]) / Double(a.count)
}

func decode(_ x: [Float], _ rate: Double, windows: [Double] = [36], lock: Double? = nil) -> (String, CWDecoder.Status) {
    let d = CWDecoder(sampleRate: rate, windows: windows); var s = ""
    if let f = lock { d.lockedTone = f }
    if let i = args.firstIndex(of: "--squelch") { d.squelch = Double(args[i + 1])! }
    var fed = 0
    d.onText = { s += $0; if trace { print(String(format: "%6.1fs %5.0f Hz  ", Double(fed) / rate, d.status.tone ?? 0) + $0.replacingOccurrences(of: "\n", with: "⏎")) } }
    var i = 0
    while i < x.count { let e = min(i + 1024, x.count); fed = e; d.process(Array(x[i..<e])); i = e }
    let st = d.status
    d.finish(sampleRate: rate)
    return (s, st)
}

if args.count > 1, !args[1].hasPrefix("-") {
    // decodifica un file audio
    let f = try AVAudioFile(forReading: URL(fileURLWithPath: args[1]))
    guard f.length > 0 else { print("File audio vuoto"); exit(1) }
    let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
    try f.read(into: b)
    let x = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
    let (s, st) = decode(x, f.processingFormat.sampleRate)
    print(s); print(String(format: "[%.0f Hz, %.0f WPM]", st.tone ?? 0, st.wpm))
    exit(0)
}
let texts = [
    "CQ CQ CQ DE IK0ABC IK0ABC PSE K",
    "R R TNX FER CALL UR RST 579 579 = NAME IS MARIO QTH ROMA = HW? K",
    "THE WX HERE IS SUNNY TEMP 25C = RIG IS 100W ANT DIPOLE UP 12M",
]
func say(_ s: String) { print(s); fflush(stdout) }
if args.contains("--wav") {
    let x = synth(texts.joined(separator: " "), Scenario(name: "wav", wpm: 22, snr: 6, jitter: 0.08, qsb: 8, qrn: 3), seed: 7)
    let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sr, channels: 1, interleaved: false)!
    try autoreleasepool {
    let f = try AVAudioFile(forWriting: URL(fileURLWithPath: args.last!), settings: fmt.settings)
    let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(x.count))!
    b.frameLength = AVAudioFrameCount(x.count)
    for i in x.indices { b.floatChannelData![0][i] = x[i] }
    try f.write(from: b)
    }
    exit(0)
}
if args.contains("--long") {
    // sessione lunga: stazioni diverse per tono/velocità, separate da silenzi, in un solo decodificatore
    let d = CWDecoder(sampleRate: sr); var got = ""; d.onText = { got += $0 }
    var errs: [Double] = []; let t0 = Date(); var secs = 0.0, worst = 0.0
    for k in 0..<24 {
        let sc = Scenario(name: "", wpm: [18, 28, 12, 22][k % 4], snr: 4, jitter: 0.06, tone: [600, 820, 500, 700][k % 4], qrn: 1)
        let x = synth(texts[k % 3], sc, seed: UInt64(500 + k)) + synth("E", Scenario(name: "", snr: -80), seed: UInt64(900 + k)) + synth("E E E", Scenario(name: "", snr: -80), seed: UInt64(950 + k))
        got = ""; var i = 0
        while i < x.count { let e = min(i + 1024, x.count), a = Date(); d.process(Array(x[i..<e])); worst = max(worst, Date().timeIntervalSince(a)); i = e }
        secs += Double(x.count) / sr; errs.append(cer(texts[k % 3], got))
        if errs.last! > 0.05 { say("  #\(k): \(got.replacingOccurrences(of: "\n", with: "⏎"))") }
    }
    say(String(format: "lunga: %.0f s, errore medio %.1f%%, CPU %.1f%%, blocco peggiore %.0f ms", secs, errs.reduce(0, +) / 24 * 100, Date().timeIntervalSince(t0) / secs * 100, worst * 1000))
    exit(0)
}
var scenarios: [Scenario] = [
    .init(name: "pulito 8 WPM", wpm: 8), .init(name: "pulito 13", wpm: 13), .init(name: "pulito 20"),
    .init(name: "pulito 30", wpm: 30), .init(name: "pulito 45", wpm: 45),
    .init(name: "fortissimo 25", wpm: 25, snr: 40),
    .init(name: "rumore 0 dB", snr: 0), .init(name: "rumore -4 dB", snr: -4), .init(name: "rumore -7 dB", snr: -7), .init(name: "rumore -9 dB", snr: -9),
    .init(name: "rumore -8 dB 12 WPM", wpm: 12, snr: -8), .init(name: "rumore -2 dB 35 WPM", wpm: 35, snr: -2),
    .init(name: "mano irregolare 12%", snr: 6, jitter: 0.12), .init(name: "mano irregolare 20%", snr: 6, jitter: 0.2),
    .init(name: "linee lunghe (bug) 3.8", snr: 6, jitter: 0.08, dahRatio: 3.8),
    .init(name: "QSB 15 dB lento", snr: 6, qsb: 15), .init(name: "QSB 15 dB rapido", snr: 8, qsb: 15, qsbHz: 0.8),
    .init(name: "QRN impulsi 10/s", snr: 0, qrn: 10), .init(name: "QRN impulsi 30/s", snr: 0, qrn: 30), .init(name: "scariche", snr: 0, crash: true),
    .init(name: "portante AM 5x", snr: 3, carrier: 5), 
    .init(name: "QRM +120 Hz, tono fisso", snr: 6, qrm: 0.7, lock: true), .init(name: "QRM +70 Hz, tono fisso", snr: 6, qrm: 0.7, qrmHz: 70, lock: true),
    .init(name: "filtro 250-650, +6 dB", snr: 6, tone: 480, band: (250, 650)), .init(name: "filtro 250-650, -3 dB", snr: -3, tone: 480, band: (250, 650)),
    .init(name: "filtro 250-650, bordo", snr: 3, tone: 600, band: (250, 650)), .init(name: "filtro 500 Hz, QSB+QRN", snr: 4, jitter: 0.08, tone: 700, qsb: 10, qrn: 5, band: (450, 950)),
    .init(name: "filtro 150 Hz + AGC", wpm: 14, snr: 3, tone: 508, agc: true, band: (420, 580)), .init(name: "filtro 150 Hz forte", wpm: 20, snr: 15, tone: 500, agc: true, band: (420, 580)),
    .init(name: "filtro 150 Hz debole", wpm: 19, snr: -4, tone: 490, band: (420, 580)),
    .init(name: "filtro 250 Hz", snr: 0, tone: 600, band: (475, 725)), .init(name: "SSB 300-2700", snr: 0, tone: 900, band: (300, 2700)),
    .init(name: "deriva 1 Hz/s", snr: 3, drift: 1), .init(name: "AGC + filtro CW", snr: 5, agc: true, filter: true),
    .init(name: "cambio 15→28 WPM", wpm: 15, snr: 5, wpm2: 28), .init(name: "cambio 30→14 WPM", wpm: 30, snr: 5, wpm2: 14),
    .init(name: "tutto insieme", wpm: 19, snr: 5, jitter: 0.1, qsb: 10, qrn: 5, crash: true, carrier: 2, drift: 0.3, agc: true),
]
let all = Scenario(name: "tutto", wpm: 19, snr: 5, jitter: 0.1, qsb: 10, qrn: 5, crash: true, carrier: 2, drift: 0.3, agc: true)
func without(_ n: String, _ f: (inout Scenario) -> Void) -> Scenario { var s = all; s.name = "tutto - " + n; f(&s); return s }
let ablation = [all, without("agc") { $0.agc = false }, without("crash") { $0.crash = false }, without("qrn") { $0.qrn = 0 },
    without("qsb") { $0.qsb = 0 }, without("jitter") { $0.jitter = 0 }, without("carrier") { $0.carrier = 0 }]
if let i = args.firstIndex(of: "--only") { scenarios = scenarios.filter { $0.name.contains(args[i + 1]) } }
if args.contains("--ablation") { scenarios = ablation }
let sets: [(String, [Double])] = args.contains("--banks") ? [("28", [28]), ("36", [36]), ("44", [44]), ("36+60", [36, 60])] : [("", [36])]
let verbose = args.contains("-v")
let seeds = args.contains("--full") ? 9 : 3
let t0 = Date()
let workers = trace ? 1 : max(1, ProcessInfo.processInfo.activeProcessorCount - 2)

/// Esegue i lavori in parallelo lasciando due core liberi; i risultati restano in ordine.
func parallel<R>(_ n: Int, _ f: @escaping (Int) -> R) -> [R] {
    var out = [R?](repeating: nil, count: n); let lock = NSLock()
    let q = OperationQueue(); q.maxConcurrentOperationCount = workers
    for i in 0..<n { q.addOperation { let r = f(i); lock.lock(); out[i] = r; lock.unlock() } }
    q.waitUntilAllOperationsAreFinished()
    return out.map { $0! }
}
struct Result { var err: Double; var text: String; var st: CWDecoder.Status; var secs: Double }
let nw = sets.count
let res = parallel(scenarios.count * seeds) { j -> [Result] in
    let sc = scenarios[j / seeds], k = j % seeds
    let x = synth(texts[k % 3], sc, seed: UInt64(k + 11))
    return sets.map { set in
        let (s, st) = decode(x, sr, windows: set.1, lock: sc.lock ? sc.tone : nil)
        return Result(err: cer(texts[k % 3], s), text: s, st: st, secs: Double(x.count) / sr)
    }
}
var tot = [Double](repeating: 0, count: nw)
for (i, sc) in scenarios.enumerated() {
    var line = sc.name.padding(toLength: 26, withPad: " ", startingAt: 0), detail = ""
    for (w, set) in sets.enumerated() {
        let r = (0..<seeds).map { res[i * seeds + $0][w] }
        let e = r.map(\.err).reduce(0, +) / Double(seeds)
        tot[w] += e
        line += String(format: " %@ %5.1f%%", set.0, e * 100)
        if w == nw - 1 { line += String(format: "   %.0f Hz %.0f WPM SNR %.0f", r[0].st.tone ?? 0, r[0].st.wpm, r[0].st.snr) }
        if verbose { for y in r { detail += "\n      " + y.text.replacingOccurrences(of: "\n", with: "⏎") } }
    }
    say(line + detail)
}
say("Errore medio " + tot.map { String(format: "%.2f%%", $0 / Double(scenarios.count) * 100) }.joined(separator: "  "))
// falsi positivi: nessun segnale CW
let noise = [("solo rumore", Scenario(name: "", snr: -80)), ("rumore, filtro 250-650", Scenario(name: "", snr: -80, band: (250, 650))), ("rumore, filtro 150", Scenario(name: "", snr: -80, band: (420, 580))), ("rumore+QRN+scariche", Scenario(name: "", snr: -80, qrn: 10, crash: true))]
let ghosts = parallel(16) { j -> String in
    decode(synth(texts[1], noise[j / 4].1, seed: UInt64(100 + j)), sr).0
}
for k in 0..<4 {
    let s = ghosts[k * 4..<k * 4 + 4].joined(separator: "|")
    say("\(noise[k].0) (4 x ~40 s): \(s.filter { $0 != " " && $0 != "|" }.count) caratteri fantasma  «\(s)»")
}
say(String(format: "tempo %.0f s con %d processi, %.0f s di audio", Date().timeIntervalSince(t0), workers, res.map { $0[0].secs }.reduce(0, +)))
