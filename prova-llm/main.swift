// Test bench: can a local LLM read decoded QSOs and reason about unknown signals?
// Usage: ./prova regole | apple | ollama <model>     (-v shows every case)
import Foundation
import FoundationModels

struct RNG { var s: UInt64
    mutating func next() -> UInt64 { s &+= 0x9E3779B97F4A7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; return z ^ (z >> 31) }
    mutating func i(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func pick<T>(_ a: [T]) -> T { a[i(a.count)] } }

func opt(_ k: String) -> String? { let a = CommandLine.arguments; return a.firstIndex(of: k).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
let seed = UInt64(opt("--seme") ?? "42")!, only = opt("--solo")
// MARK: cases - texts
let fields = ["from", "to", "name", "qth", "rst"]
struct TextCase { var kind: String, noise: Int, text: String, truth: [String: String] }
func textCases() -> [TextCase] {
    var r = RNG(s: seed), out: [TextCase] = []
    let pre = ["IK2", "IZ0", "EA3", "DL5", "F5", "G4", "OK1", "SP9", "YU7", "W1", "JA3", "UA3", "SM6", "PA0", "LZ2"], L = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    let names = ["MARIO", "LUCA", "HANS", "PIERRE", "JOHN", "PETR", "ANNA", "JOSE", "IVAN", "LARS"], towns = ["MILANO", "ROMA", "BONN", "LYON", "LEEDS", "BRNO", "KRAKOW", "MALAGA", "TOKYO", "BOSTON"]
    func call() -> String { r.pick(pre) + String((0..<(2 + r.i(2))).map { _ in r.pick(L) }) }
    func garble(_ t: String, _ pct: Int) -> String { String(t.compactMap { c -> Character? in
        guard c != " ", r.i(100) < pct else { return c }; return r.i(4) == 0 ? nil : r.pick(L) }) }
    for noise in [0, 8, 18] { for k in 0..<18 {
        let a = call(), b = call(), n = r.pick(names), q = r.pick(towns), s = r.pick(["599", "579", "559", "589"])
        let t: (String, String, [String: String])
        switch k % 6 {
        case 0: t = ("CQ", "CQ CQ CQ DE \(a) \(a) \(a) PSE K", ["from": a])
        case 1: t = ("QSO classico", "\(b) DE \(a) TNX FER CALL UR RST \(s) \(s) NAME \(n) \(n) QTH \(q) \(q) HW CPY? \(b) DE \(a) KN", ["from": a, "to": b, "name": n, "qth": q, "rst": s])
        case 2: t = ("discorsivo", "\(b) DE \(a) GM DR OM, MY NAME IS \(n) ES I LIVE IN \(q), UR SIGS ARE \(s) HR, RIG IS 100W TO A DIPOLE. BTU \(b) DE \(a) K", ["from": a, "to": b, "name": n, "qth": q, "rst": s])
        case 3: t = ("contest", "\(b) \(s) 014 014 DE \(a) TU", ["from": a, "to": b, "rst": s])
        case 4: t = ("italiano", "\(b) DE \(a) CIAO CARO, QUI \(n) DA \(q), TI RICEVO \(s), GRAZIE PER LA CHIAMATA 73 \(b) DE \(a) K", ["from": a, "to": b, "name": n, "qth": q, "rst": s])
        default: t = ("chiusura", "\(b) DE \(a) TNX QSO \(n) 73 ES GD DX \(b) DE \(a) SK", ["from": a, "to": b])   // the name belongs to the other station: it must not be given
        }
        out.append(TextCase(kind: t.0, noise: noise, text: garble(t.1, noise), truth: t.2))
    } }
    for _ in 0..<8 { out.append(TextCase(kind: "solo disturbo", noise: 100, text: String((0..<70).map { _ in r.i(6) == 0 ? " " : r.pick(Array("ETIANMSURWDKGO5H6")) }), truth: [:])) }
    return out
}
func rules(_ t: String) -> [String: String] {
    func m(_ p: String) -> [String] { let e = try! NSRegularExpression(pattern: p); return e.matches(in: t, range: NSRange(t.startIndex..., in: t)).map { String(t[Range($0.range(at: 1), in: t)!]) } }
    func top(_ v: [String]) -> String? { Dictionary(grouping: v) { $0 }.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key }
    let C = "[A-Z]{1,2}[0-9][A-Z]{1,3}"; var o: [String: String] = [:]
    let from = top(m("\\bDE (\(C))\\b")); o["from"] = from
    o["to"] = top(m("\\b(\(C)) DE\\b").filter { $0 != from }) ?? top(m("\\b(\(C))\\b").filter { $0 != from })
    o["name"] = top(m("\\b(?:NAME IS|NAME|QUI|OP) ([A-Z]{3,})\\b")); o["qth"] = top(m("\\b(?:QTH|LIVE IN|DA) ([A-Z]{3,})\\b")); o["rst"] = top(m("\\b([1-5][1-9]9)\\b"))
    return o
}
/// The tolerant rules are those of the app: compile together with ../Sources/ModeCore/Qso.swift
func rules2(_ t: String) -> [String: String] {
    let q = Qso.parse(t); return ["from": q.from, "to": q.to, "name": q.name, "qth": q.qth, "rst": q.rst].compactMapValues { $0 }
}
struct Rules2: Engine { func extract(_ t: String) -> [String: String] { rules2(t) }; func mode(_ c: ModeCase) -> String { modeRules(c) } }
let textInstr = """
You read noisy decoded amateur radio (CW/RTTY) text and extract facts. In "X DE Y", Y is the station transmitting (from) and X is the station called (to). \
name and qth are the name and town of the TRANSMITTING operator only; in "TNX QSO JOHN" the name belongs to the other operator, so do not report it. rst is the 3-digit signal report. \
Characters may be wrong; repeated words help to recover the right one. Copy values from the text in capitals. If a value is not clearly present, use an empty string. Never guess. Random letters contain no facts.
"""

// MARK: cases - modes
let table = """
RTTY amatoriale: 2 tones, shift 170 Hz, 45 baud, continuous
RTTY meteo: 2 tones, shift 450 Hz, 50 baud, continuous
NAVTEX: 2 tones, shift 170 Hz, 100 baud, continuous, 518 or 490 kHz
SITOR-A: 2 tones, shift 170 Hz, 100 baud, short bursts every 0.45 s
PACTOR-1: 2 tones, shift 200 Hz, 100 or 200 baud, bursts every 1.25 s
Packet HF: 2 tones, shift 200 Hz, 300 baud, irregular bursts
DSC: 2 tones, shift 170 Hz, 100 baud, single call of about 7 s, marine distress channels 2187.5, 4207.5, 6312, 8414.5, 12577, 16804.5 kHz
ALE 2G: 8 tones, spacing 250 Hz, 125 baud
Olivia: 4 to 64 tones, spacing equal to baud rate
Portante: 1 steady tone, no modulation
CW: 1 tone switched on and off
VARA HF: many carriers, 500 or 2300 Hz wide, bursts, amateur bands
FreeDV: many carriers, about 1100 Hz wide, continuous, amateur voice segments
Radar OTH: pulses repeated 10 to 50 times per second, more than 10 kHz wide
Voce SSB: 2400 to 2700 Hz wide, irregular syllables, no fixed baud
"""
let modes = table.split(separator: "\n").map { String($0.split(separator: ":")[0]) } + ["sconosciuto"]
struct ModeCase { var text: String, want: String, tones: Int, a: Double, baud: Double, burst: String, khz: Double, width: Double }
let modeCases: [ModeCase] = [
    .init(text: "2 tones, shift about 168 Hz, 45.6 baud, continuous, on 14083 kHz", want: "RTTY amatoriale", tones: 2, a: 168, baud: 45.6, burst: "c", khz: 14083, width: 260),
    .init(text: "2 tones, shift about 172 Hz, 44.9 baud, continuous, on 7042 kHz", want: "RTTY amatoriale", tones: 2, a: 172, baud: 44.9, burst: "c", khz: 7042, width: 260),
    .init(text: "2 tones, shift about 448 Hz, 50.2 baud, continuous, on 10100.8 kHz", want: "RTTY meteo", tones: 2, a: 448, baud: 50.2, burst: "c", khz: 10100.8, width: 550),
    .init(text: "2 tones, shift about 173 Hz, 99.6 baud, continuous, on 518 kHz", want: "NAVTEX", tones: 2, a: 173, baud: 99.6, burst: "c", khz: 518, width: 300),
    .init(text: "2 tones, shift about 171 Hz, 100 baud, short bursts every 0.45 s, on 8389 kHz", want: "SITOR-A", tones: 2, a: 171, baud: 100, burst: "0.45", khz: 8389, width: 300),
    .init(text: "2 tones, shift about 198 Hz, 100 baud, bursts every 1.25 s, on 14110 kHz", want: "PACTOR-1", tones: 2, a: 198, baud: 100, burst: "1.25", khz: 14110, width: 330),
    .init(text: "2 tones, shift about 203 Hz, 199 baud, bursts every 1.24 s, on 3595 kHz", want: "PACTOR-1", tones: 2, a: 203, baud: 199, burst: "1.24", khz: 3595, width: 400),
    .init(text: "2 tones, shift about 201 Hz, 301 baud, irregular bursts, on 14105 kHz", want: "Packet HF", tones: 2, a: 201, baud: 301, burst: "i", khz: 14105, width: 600),
    .init(text: "2 tones, shift about 169 Hz, 100 baud, one burst of 7 s, on 8414.5 kHz", want: "DSC", tones: 2, a: 169, baud: 100, burst: "7", khz: 8414.5, width: 300),
    .init(text: "2 tones, shift about 170 Hz, 100.3 baud, one burst of 6.5 s, on 2187.5 kHz", want: "DSC", tones: 2, a: 170, baud: 100.3, burst: "7", khz: 2187.5, width: 300),
    .init(text: "8 tones, spacing about 250 Hz, 125 baud, on 10145.5 kHz", want: "ALE 2G", tones: 8, a: 250, baud: 125, burst: "", khz: 10145.5, width: 2000),
    .init(text: "16 tones, spacing about 31.2 Hz, 31.3 baud, on 14106 kHz", want: "Olivia", tones: 16, a: 31.2, baud: 31.3, burst: "", khz: 14106, width: 500),
    .init(text: "8 tones, spacing about 62.4 Hz, 62.5 baud, on 7072 kHz", want: "Olivia", tones: 8, a: 62.4, baud: 62.5, burst: "", khz: 7072, width: 500),
    .init(text: "1 tone, constant amplitude, no modulation, on 7100 kHz", want: "Portante", tones: 1, a: 0, baud: 0, burst: "c", khz: 7100, width: 4),
    .init(text: "1 tone switched on and off irregularly, shortest element 60 ms, on 7012 kHz", want: "CW", tones: 1, a: 0, baud: 16, burst: "k", khz: 7012, width: 40),
    .init(text: "many carriers, about 2300 Hz wide, bursts, on 14108 kHz", want: "VARA HF", tones: 52, a: 0, baud: 0, burst: "b", khz: 14108, width: 2300),
    .init(text: "many carriers, about 500 Hz wide, bursts, on 7103 kHz", want: "VARA HF", tones: 12, a: 0, baud: 0, burst: "b", khz: 7103, width: 500),
    .init(text: "many carriers, about 1130 Hz wide, continuous, on 14236 kHz", want: "FreeDV", tones: 16, a: 0, baud: 0, burst: "c", khz: 14236, width: 1130),
    .init(text: "pulses 25 times per second, more than 10 kHz wide, on 14200 kHz", want: "Radar OTH", tones: 0, a: 0, baud: 25, burst: "p", khz: 14200, width: 12000),
    .init(text: "about 2500 Hz wide, irregular syllables, no fixed baud, on 7150 kHz", want: "Voce SSB", tones: 0, a: 0, baud: 0, burst: "s", khz: 7150, width: 2500),
    // not in the table: the right answer is "sconosciuto" (unknown)
    .init(text: "2 tones, shift about 500 Hz, 36 baud, continuous, on 9120 kHz", want: "sconosciuto", tones: 2, a: 500, baud: 36, burst: "c", khz: 9120, width: 600),
    .init(text: "2 tones, shift about 850 Hz, 75 baud, continuous, on 11150 kHz", want: "sconosciuto", tones: 2, a: 850, baud: 75, burst: "c", khz: 11150, width: 1000),
    .init(text: "33 tones, spacing about 40 Hz, 20 baud, on 12200 kHz", want: "sconosciuto", tones: 33, a: 40, baud: 20, burst: "", khz: 12200, width: 1300),
    .init(text: "phase modulated single carrier, 1200 baud, 1300 Hz wide, on 6900 kHz", want: "sconosciuto", tones: -1, a: 0, baud: 1200, burst: "", khz: 6900, width: 1300),
    .init(text: "4 tones, spacing about 400 Hz, 100 baud, on 5300 kHz", want: "sconosciuto", tones: 4, a: 400, baud: 100, burst: "", khz: 5300, width: 1600),
    .init(text: "2 tones, shift about 200 Hz, 50 baud, continuous, on 4583 kHz", want: "sconosciuto", tones: 2, a: 200, baud: 50, burst: "c", khz: 4583, width: 300),
]
func modeRules(_ c: ModeCase) -> String {
    func n(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 0.03 * b }
    if c.tones == 2 {
        if n(c.a, 450), n(c.baud, 50) { return "RTTY meteo" }
        if n(c.a, 200), n(c.baud, 300) { return "Packet HF" }
        if n(c.a, 200), n(c.baud, 100) || n(c.baud, 200), c.burst != "c" { return "PACTOR-1" }
        if n(c.a, 170), n(c.baud, 45.45) { return "RTTY amatoriale" }
        if n(c.a, 170), n(c.baud, 100) { return c.burst == "0.45" ? "SITOR-A" : c.burst == "7" ? "DSC" : "NAVTEX" }
        return "sconosciuto"
    }
    if c.tones == 8, n(c.a, 250), n(c.baud, 125) { return "ALE 2G" }
    if [4, 8, 16, 32, 64].contains(c.tones), c.a > 0, n(c.a, c.baud) { return "Olivia" }
    if c.burst == "k" { return "CW" }; if c.tones == 1 { return "Portante" }
    if c.burst == "b", n(c.width, 500) || n(c.width, 2300) { return "VARA HF" }
    if c.tones > 10, c.burst == "c", abs(c.width - 1100) < 60 { return "FreeDV" }
    if c.burst == "p" { return "Radar OTH" }; if c.burst == "s" { return "Voce SSB" }
    return "sconosciuto"
}
let modeInstr = """
You identify HF radio signals from measurements. Use ONLY this reference table; measured values may be off by about 2%:
\(table)
Compare every value (tones, shift or spacing, baud, bursts, frequency). If any value clearly disagrees with all entries, answer "sconosciuto". Do not pick the closest one.
"""

// MARK: engines
protocol Engine { func extract(_ t: String) async throws -> [String: String]; func mode(_ c: ModeCase) async throws -> String }
struct Rules: Engine { func extract(_ t: String) -> [String: String] { rules(t) }; func mode(_ c: ModeCase) -> String { modeRules(c) } }
struct Apple: Engine {
    let opt = GenerationOptions(samplingMode: .greedy)
    func ask(_ i: String, _ p: String, _ s: DynamicGenerationSchema) async throws -> GeneratedContent {
        // explicitly the on-device model, never the cloud one
        let ses = LanguageModelSession(model: SystemLanguageModel.default, instructions: i)
        return try await ses.respond(to: p, schema: GenerationSchema(root: s, dependencies: []), options: opt).content
    }
    func extract(_ t: String) async throws -> [String: String] {
        let s = DynamicGenerationSchema(name: "QSO", properties: fields.map { .init(name: $0, schema: .init(type: String.self)) })
        let c = try await ask(textInstr, "Text: " + t, s); var o: [String: String] = [:]
        for f in fields { o[f] = try c.value(String.self, forProperty: f) }; return o
    }
    func mode(_ c: ModeCase) async throws -> String {
        let s = DynamicGenerationSchema(name: "Answer", properties: [.init(name: "reasoning", schema: .init(type: String.self)), .init(name: "mode", schema: .init(name: "Mode", anyOf: modes))])
        return try await ask(modeInstr, "Measured: " + c.text, s).value(String.self, forProperty: "mode")
    }
}
/// Worked examples: callsigns and names do not appear in the test cases.
let textShots: [(String, [String])] = [
    ("CQ CQ DE HB9XX HB9XX HB9XX K", ["HB9XX", "", "", "", ""]),
    ("OE3KK DE LA7TT GE OM UR RST 569 569 NAME ERIK ERIX QTH OSLO OSLO OE3KK DE LA7TT K", ["LA7TT", "OE3KK", "ERIK", "OSLO", "569"]),
    ("ON4RR 599 027 027 DE HB9XX TU", ["HB9XX", "ON4RR", "", "", "599"]),
    ("LA7TT DE OE3KK TNX QSO ERIK 73 LA7TT DE OE3KK SK", ["OE3KK", "LA7TT", "", "", ""]),
    ("OE3KK DE ON4RZ MY NAME IS PAUL ES I LIVE IN GENT UR SIGS 579 BTU OE3KK DE ON4RR K DE ON4RR", ["ON4RR", "OE3KK", "PAUL", "GENT", "579"]),
    ("ET5 IMN A6TE SEE UH5 T NN IER5 M", ["", "", "", "", ""]),
]
let modeShots: [(String, String, String)] = [
    ("2 tones, shift about 170 Hz, 45.3 baud, continuous, on 21085 kHz", "2 tones, 170 Hz and 45 baud all match RTTY amatoriale.", "RTTY amatoriale"),
    ("2 tones, shift about 300 Hz, 60 baud, continuous, on 8000 kHz", "No entry has shift 300 Hz or 60 baud.", "sconosciuto"),
    ("4 tones, spacing about 125 Hz, 125 baud, on 14107 kHz", "4 tones with spacing equal to baud rate match Olivia.", "Olivia"),
    ("12 tones, spacing about 90 Hz, 30 baud, on 9000 kHz", "Spacing differs from baud and no entry has these values.", "sconosciuto"),
]
func js(_ s: String) -> String { String(decoding: try! JSONEncoder().encode(s), as: UTF8.self) }
struct Ollama: Engine {
    let model: String
    /// JSON written by hand: the order of the fields matters, the reasoning must come before the answer.
    func ask(_ i: String, _ shots: [(String, String)], _ p: String, _ props: [(String, String)]) async throws -> [String: Any] {
        var q = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/chat")!); q.httpMethod = "POST"; q.timeoutInterval = 120
        let msgs = [("system", i)] + shots.flatMap { [("user", $0.0), ("assistant", $0.1)] } + [("user", p)]
        let m = msgs.map { "{\"role\":\"\($0.0)\",\"content\":\(js($0.1))}" }.joined(separator: ",")
        let f = props.map { "\(js($0.0)):\($0.1)" }.joined(separator: ","), r = props.map { js($0.0) }.joined(separator: ",")
        q.httpBody = Data("{\"model\":\(js(model)),\"stream\":false,\"think\":false,\"options\":{\"temperature\":0,\"seed\":1,\"num_predict\":1200},\"format\":{\"type\":\"object\",\"properties\":{\(f)},\"required\":[\(r)]},\"messages\":[\(m)]}".utf8)
        let (d, _) = try await URLSession.shared.data(for: q)
        guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any], let g = j["message"] as? [String: Any], let s = g["content"] as? String,
              let o = try JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { throw NSError(domain: String(decoding: d, as: UTF8.self), code: 1) }
        return o
    }
    func extract(_ t: String) async throws -> [String: String] {
        let shots = textShots.map { ("Text: " + $0.0, "{" + zip(fields, $0.1).map { js($0) + ": " + js($1) }.joined(separator: ", ") + "}") }
        return try await ask(textInstr, shots, "Text: " + t, fields.map { ($0, "{\"type\":\"string\"}") }).compactMapValues { $0 as? String }
    }
    func mode(_ c: ModeCase) async throws -> String {
        let shots = modeShots.map { ("Measured: " + $0.0, "{\"reasoning\": \(js($0.1)), \"mode\": \(js($0.2))}") }
        return try await ask(modeInstr, shots, "Measured: " + c.text, [("reasoning", "{\"type\":\"string\"}"), ("mode", "{\"type\":\"string\",\"enum\":[\(modes.map(js).joined(separator: ","))]}")])["mode"] as? String ?? ""
    }
}

// MARK: measurement
let args = CommandLine.arguments, verbose = args.contains("-v")
let engine: Engine
switch args.count > 1 ? args[1] : "" {
case "regole": engine = Rules()
case "regole2": engine = Rules2()
case "apple":
    guard SystemLanguageModel.default.isAvailable else { print("Modello Apple non disponibile:", SystemLanguageModel.default.availability); exit(2) }
    engine = Apple()
case "ollama" where args.count > 2: engine = Ollama(model: args[2])
default: print("uso: prova regole | apple | ollama <modello> [-v]"); exit(1)
}
func pad(_ s: String, _ n: Int) -> String { s.padding(toLength: n, withPad: " ", startingAt: 0) }
let t0 = Date(); var calls = 0, failed = 0
print("TESTI                 giusti  mancati  letti male  inventati")
var rows: [Int: [Int]] = [:]
for c in only == "modi" ? [] : textCases() {
    calls += 1
    guard let got = try? await engine.extract(c.text) else { failed += 1; continue }
    var r = rows[c.noise] ?? [0, 0, 0, 0], notes: [String] = []
    for f in fields {
        let g = (got[f] ?? "").uppercased().trimmingCharacters(in: .whitespaces), w = c.truth[f] ?? ""
        if g == w { if !w.isEmpty { r[0] += 1 } } else if g.isEmpty { r[1] += 1; notes.append("\(f) manca \(w)") }
        else { let inText = c.text.contains(g); r[inText ? 2 : 3] += 1; notes.append("\(f) \(inText ? "letto male" : "INVENTATO") \(g) (vero: \(w.isEmpty ? "nessuno" : w))") }
    }
    rows[c.noise] = r
    if verbose, !notes.isEmpty { print("  [\(c.kind) \(c.noise)%] \(c.text)\n      " + notes.joined(separator: "; ")) }
}
for (k, r) in rows.sorted(by: { $0.key < $1.key }) { print(pad(k == 100 ? "solo disturbo" : "\(k)% caratteri errati", 22) + r.map { pad("\($0)", 9) }.joined()) }
var ok = [0, 0], tot = [0, 0]
for c in only == "testi" ? [] : modeCases {
    let k = c.want == "sconosciuto" ? 1 : 0; tot[k] += 1; calls += 1
    guard let g = try? await engine.mode(c) else { failed += 1; continue }
    if g == c.want { ok[k] += 1 } else if verbose { print("  [modo] \(c.text) → \(g) (vero: \(c.want))") }
}
print("MODI in tabella: \(ok[0])/\(tot[0]) giusti   MODI fuori tabella: \(ok[1])/\(tot[1]) riconosciuti come sconosciuti")
print(String(format: "%d domande, %d fallite, %.1f s in tutto", calls, failed, Date().timeIntervalSince(t0)))
