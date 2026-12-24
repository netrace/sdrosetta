import Foundation
import SpotCore

// Banco di prova dell'invio: server finti su localhost e orologio simulato. Non esce mai dalla macchina.
var bad = 0, total = 0
func check(_ what: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") { total += 1; if !ok { bad += 1 }; print(ok ? "ok      " : "SBAGLIATO", what, ok ? "" : detail()) }
func same<T: Equatable>(_ what: String, _ a: T, _ b: T) { check(what, a == b, "\n   avuto  \(a)\n   atteso \(b)") }
func hex(_ d: Data) -> String { d.map { String(format: "%02X", $0) }.joined() }
func flat(_ s: String) -> String { s.filter { !$0.isWhitespace } }

final class Clock: @unchecked Sendable { var t = 0.0, host = "127.0.0.1", dice = 0.5; let zero = 1_800_000_000.0; var date: Date { Date(timeIntervalSince1970: zero + t) } }
func world(_ c: Clock, psk: Int, wspr: Int = 1) -> SpotEnvironment {
    var e = SpotEnvironment(host: "", port: psk, wsprnet: URL(string: "http://127.0.0.1:\(wspr)/post/")!, test: false)
    e.host = { c.host }; e.uptime = { c.t }; e.date = { c.date }; e.random = { c.dice }; return e
}
func setup(psk: Bool = true, wspr: Bool = false) -> SpotSettings { var s = SpotSettings(); s.pskReporter = psk; s.wsprnet = wspr; s.call = "n1dq"; s.grid = "fn42HN"; return s }
func heard(_ call: String, _ c: Clock, grid: String? = "JN45", hz: Int = 14_075_500, mode: String = "FT8", snr: Int? = -10, ago: Double = 0, proof: Spot.Proof = .crc, origin: Spot.Origin = .own) -> Spot {
    Spot(call: call, grid: grid, hz: hz, mode: mode, snr: snr, time: c.date.addingTimeInterval(-ago), proof: proof, origin: origin)
}
/// Fa scorrere il tempo a passi di 5 secondi e raccoglie i datagrammi con l'ora di arrivo.
func run(_ s: SpotSender, _ c: Clock, _ f: FakePsk, _ seconds: Double, each: ((Double) -> Void)? = nil) -> [(at: Double, data: Data)] {
    var out: [(Double, Data)] = []; let end = c.t + seconds
    while c.t < end {
        c.t += 5; each?(c.t); let before = s.status.pskReporter.sent; s.step()
        if s.status.pskReporter.sent != before { out += f.take(wait: 1).map { (c.t, $0) } }
    }
    return out + f.take().map { (c.t, $0) }
}

print("— pacchetti a confronto con la specifica")
do {
    let me = PskPacket.Receiver(call: "N1DQ", grid: "FN42hn", software: "Homebrew v5.6", antenna: ""), l = PskPacket.Layout(id: 0x9993, snr: false, grid: false, wide: false)
    func two(_ m: String) -> [Spot] { [("N1DQ", 14070567, 1200960084.0), ("KB1MBX", 14070987, 1200960104.0)].map { Spot(call: $0.0, hz: $0.1, mode: m, time: Date(timeIntervalSince1970: $0.2), proof: .repeated(3), origin: .own) } }
    let at = Date(timeIntervalSince1970: 1200960114)
    same("esempio completo", hex(PskPacket.datagram(me, [(l, two("PSK"))], describing: [l], time: at, sequence: 1, id: 0)), flat("""
        00 0A 00 AC 47 95 32 72 00 00 00 01 00 00 00 00
        00 03 00 24  99 92 00 03 00 01  80 02 FF FF 00 00 76 8F  80 04 FF FF 00 00 76 8F  80 08 FF FF 00 00 76 8F  00 00
        00 02 00 2C  99 93 00 05  80 01 FF FF 00 00 76 8F  80 05 00 04 00 00 76 8F  80 0A FF FF 00 00 76 8F  80 0B 00 01 00 00 76 8F  00 96 00 04
        99 92 00 20  04 4E 31 44 51  06 46 4E 34 32 68 6E  0D 48 6F 6D 65 62 72 65 77 20 76 35 2E 36  00 00
        99 93 00 2C  04 4E 31 44 51  00 D6 B3 27  03 50 53 4B  01  47 95 32 54  06 4B 42 31 4D 42 58  00 D6 B4 CB  03 50 53 4B  01  47 95 32 68  00 00
        """))
    same("esempio senza descrittori", hex(PskPacket.datagram(me, [(l, two("PSL"))], describing: [], time: at, sequence: 4, id: 0)), flat("""
        00 0A 00 5C 47 95 32 72 00 00 00 04 00 00 00 00
        99 92 00 20  04 4E 31 44 51  06 46 4E 34 32 68 6E  0D 48 6F 6D 65 62 72 65 77 20 76 35 2E 36  00 00
        99 93 00 2C  04 4E 31 44 51  00 D6 B3 27  03 50 53 4C  01  47 95 32 54  06 4B 42 31 4D 42 58  00 D6 B4 CB  03 50 53 4C  01  47 95 32 68  00 00
        """))
    // modelli pubblicati: ricevitore con antenna, avvistamento con locatore; il terzo è il modello con SNR senza la riga dell'iMD e con frequenza di 5 byte
    var ant = me; ant.antenna = "Dipolo"
    let g = PskPacket.Layout(id: 0x9993, snr: false, grid: true, wide: false), full = PskPacket.Layout(id: 0x9994, snr: true, grid: true, wide: true)
    let s = Spot(call: "DL1ABC", grid: "JO62", hz: 10_489_540_000, mode: "FT8", snr: -21, time: Date(timeIntervalSince1970: 1200960105), proof: .crc, origin: .own)
    same("antenna, locatore, SNR, oltre 4 GHz", hex(PskPacket.datagram(ant, [(full, [s])], describing: [g, full], time: at, sequence: 7, id: 0xA1B2C3D4)), flat("""
        00 0A 00 F4 47 95 32 72 00 00 00 07 A1 B2 C3 D4
        00 03 00 2C 99 92 00 04 00 01 80 02 FF FF 00 00 76 8F 80 04 FF FF 00 00 76 8F 80 08 FF FF 00 00 76 8F 80 09 FF FF 00 00 76 8F 00 00
        00 02 00 34 99 93 00 06 80 01 FF FF 00 00 76 8F 80 05 00 04 00 00 76 8F 80 0A FF FF 00 00 76 8F 80 0B 00 01 00 00 76 8F 80 03 FF FF 00 00 76 8F 00 96 00 04
        00 02 00 3C 99 94 00 07 80 01 FF FF 00 00 76 8F 80 05 00 05 00 00 76 8F 80 06 00 01 00 00 76 8F 80 0A FF FF 00 00 76 8F 80 0B 00 01 00 00 76 8F 80 03 FF FF 00 00 76 8F 00 96 00 04
        99 92 00 28 04 4E 31 44 51 06 46 4E 34 32 68 6E 0D 48 6F 6D 65 62 72 65 77 20 76 35 2E 36 06 44 69 70 6F 6C 6F 00 00 00
        99 94 00 20 06 44 4C 31 41 42 43 02 71 39 AD A0 EB 03 46 54 38 01 04 4A 4F 36 32 47 95 32 69 00
        """))
}

print("— onestà")
do {
    let c = Clock(), f = FakePsk(), s = SpotSender(environment: world(c, psk: f.port), software: "Banco 1", automatic: false)
    same("spento in partenza", s.hear(heard("DL1ABC", c)), .off)
    var x = setup(); x.call = ""; s.configure(x); same("senza nominativo", s.hear(heard("DL1ABC", c)), .off); check("dice che cosa manca", s.status.missing.count == 1)
    x = setup(); x.grid = "ZZ99"; s.configure(x); same("locatore sbagliato", s.hear(heard("DL1ABC", c)), .off)
    s.configure(setup(psk: false)); same("dati giusti ma interruttore spento", s.hear(heard("DL1ABC", c)), .off)
    s.configure(setup())
    let no: [(String, Spot, Refusal)] = [
        ("voce", heard("DL1ABC", c, proof: .voice), .voice), ("KiwiSDR", heard("DL1ABC", c, origin: .remote), .remote), ("FT8 da codice", heard("DL1ABC", c, proof: .hashed), .unsure),
        ("FT8 senza CRC", heard("DL1ABC", c, proof: .repeated(9)), .unsure), ("CW sentito due volte", heard("DL1ABC", c, mode: "CW", proof: .repeated(2)), .unsure), ("CW con CRC, assurdo", heard("DL1ABC", c, mode: "CW"), .unsure),
        ("fonia", heard("DL1ABC", c, mode: "SSB", proof: .repeated(9)), .unsure), ("WSPR nel posto sbagliato", heard("DL1ABC", c, mode: "WSPR", proof: .repeated(9)), .unsure),
        ("nominativo storto", heard("CQ", c), .call), ("proprio nominativo", heard("N1DQ/P", c), .own), ("frequenza ignota", heard("DL1ABC", c, hz: 1500), .frequency),
        ("fuori banda", heard("DL1ABC", c, hz: 9_000_000), .frequency), ("vecchio", heard("DL1ABC", c, ago: 4000), .time), ("futuro", heard("DL1ABC", c, ago: -90), .time)]
    for (n, p, r) in no { same("rifiuta: \(n)", s.hear(p), r) }
    check("nulla è partito", run(s, c, f, 900).isEmpty)
    same("CW sentito tre volte", s.hear(heard("DL1ABC", c, mode: "CW", proof: .repeated(3))), nil)
    func ft(_ text: String, _ from: String?) -> Spot.Proof? { Spot.ft(mode: "FT8", text: text, from: from, grid: nil, hz: 14_075_000, snr: 0, time: c.date, origin: .own)?.proof }
    check("FT8: nominativo per intero, da codice, ignoto", ft("CQ DL1ABC JO62", "DL1ABC") == .crc && ft("IK1ABC <DL1ABC/P> RR73", "DL1ABC/P") == .hashed && ft("CQ X", nil) == nil)
    let good = ["IK1ABC", "I0ABC", "3DA0RU", "E71A", "S51AB", "2E0ABC", "9A1AA", "4U1ITU", "TM100ABC", "F/IK1ABC", "IK1ABC/P", "II1ARI", "3B8XX", "K1A", "LZ1876SMB"], wrong = ["", "ABC", "12345", "TEST", "IK1", "RR73", "<...>", "IK1ABC/", "IK 1ABC", "599", "A/B/C/IK1ABC"]
    check("nominativi buoni", good.allSatisfy(Rules.validCall), "\(good.filter { !Rules.validCall($0) })"); check("nominativi cattivi", !wrong.contains(where: Rules.validCall), "\(wrong.filter(Rules.validCall))")
    same("locatori", ["jn45", "JN45AB", "jn45ab12", "JN4", "SS00", "JN45zz"].map(Rules.grid), ["JN45", "JN45ab", "JN45ab12", nil, nil, nil])
}

print("— raggruppamento, doppioni, intervalli: quattro ore simulate")
do {
    let c = Clock(), f = FakePsk(), s = SpotSender(environment: world(c, psk: f.port), software: "Banco 1", automatic: false), r = Reader(); s.configure(setup())
    // 12 stazioni a ogni turno di 15 secondi; una cambia banda ogni mezz'ora
    let got = run(s, c, f, 4 * 3600) { t in
        guard Int(t) % 15 == 0 else { return }
        for i in 0..<12 { s.hear(heard("DL\(i % 10)A\(i < 10 ? "A" : "B")", c)) }
        s.hear(heard("OK1XYZ", c, hz: Int(t) / 1800 % 2 == 0 ? 7_075_000 : 14_075_000))
    }
    let p = got.compactMap { try? r.read($0.data) }; same("tutti leggibili dal server", p.count, got.count)
    let gaps = zip(got.dropFirst(), got).map { $0.0.at - $0.1.at }
    check("mai due invii in meno di 5 minuti (\(got.count) datagrammi)", got.count >= 8 && gaps.allSatisfy { $0 >= 300 }, "\(gaps)")
    check("il primo non prima di 5 minuti", got.first.map { $0.at >= 300 } ?? false)
    var times: [String: [Int]] = [:]; for x in p { for y in x.spots { times["\(y[1]!) \(Int(y[5]!)! / 1_000_000)", default: []].append(Int(y[150]!)!) } }
    check("stessa banda: una volta all'ora", times.filter { $0.key.hasPrefix("DL") }.allSatisfy { v in v.value.count == 4 && zip(v.value.dropFirst(), v.value).allSatisfy { $0 - $1 >= 3600 } }, "\(times.mapValues(\.count))")
    let ok = p.flatMap(\.spots).filter { $0[1] == "OK1XYZ" }.map { Int($0[150]!)! }.sorted()
    check("cambio di banda: subito, ma non prima di 5 minuti", ok.count >= 7 && zip(ok.dropFirst(), ok).allSatisfy { $0 - $1 >= 300 }, "\(ok)")
    check("numero di serie = avvistamenti già mandati", { var n = 0; for x in p { if x.sequence != n { return false }; n += x.spots.count }; return n == s.status.pskReporter.sent }())
    var last = 0.0, right = true, later = 0
    for (i, x) in zip(got, p).enumerated() { let want = i < 3 || x.0.at - last >= 3600; if (x.1.described == 3) != want || ![0, 3].contains(x.1.described) { right = false }; if want { last = x.0.at; if i >= 3 { later += 1 } } }
    check("descrittori nei primi tre e poi ogni ora", right && later >= 1 && p.contains { $0.described == 0 }, "\(zip(got, p).map { ($0.0.at, $0.1.described) })")
    check("stessa porta e stesso identificativo", f.sources.count == 1 && Set(p.map(\.id)).count == 1)
    let one = p[0].spots.first { $0[1] == "DL0AA" }
    same("contenuto", one, [1: "DL0AA", 5: "14075500", 6: "-10", 10: "FT8", 11: "1", 3: "JN45", 150: one?[150] ?? ""]); same("ricevitore", p[0].receiver, [2: "N1DQ", 4: "FN42hn", 8: "Banco 1"])
}
do {
    let c = Clock(), f = FakePsk(), s = SpotSender(environment: world(c, psk: f.port), software: "Banco 1", automatic: false), r = Reader(); s.configure(setup())
    var n = 0; for a in 0..<10 { for b in "ABCDEFGHIJKLMNOPQRST" { if s.hear(heard("DL\(a)A\(b)", c, snr: b == "A" ? nil : 3)) == nil { n += 1 } } }
    s.hear(heard("SM5ABC", c, grid: nil)); s.hear(heard("SM5ABC", c, grid: "JO89"))
    let got = run(s, c, f, 400), p = got.compactMap { try? r.read($0.data) }, all = p.flatMap(\.spots)
    check("folla: \(got.count) datagrammi pieni insieme, nulla perso", n == 200 && all.count == 201 && Set(all.map { $0[1]! }).count == 201 && Set(got.map(\.at)).count == 1)
    check("nessun datagramma oltre 952 byte", p.allSatisfy { $0.bytes <= 952 } && p.dropLast().allSatisfy { $0.bytes > 880 }, "\(p.map(\.bytes))")
    check("SNR ignoto: campo assente, non zero", all.filter { $0[6] == nil }.count == 10)
    same("locatore arrivato dopo: aggiunto", all.first { $0[1] == "SM5ABC" }?[3], "JO89")
    s.hear(heard("F5ABC", c)); var x = setup(); x.grid = "JN45"; s.configure(x); check("cambio di stazione: la coda si butta", s.status.pskReporter.waiting == 0 && run(s, c, f, 700).isEmpty)
    s.hear(heard("F5ABC", c)); s.configure(setup(psk: false)); check("spento: non parte più nulla", run(s, c, f, 700).isEmpty)
}

print("— rete assente")
do {
    let c = Clock(), f = FakePsk(), s = SpotSender(environment: world(c, psk: f.port), software: "Banco 1", automatic: false), r = Reader(); s.configure(setup())
    c.host = "server.invalid"; s.hear(heard("DL1ABC", c)); let start = c.t
    var tries: [Double] = []; final class N: @unchecked Sendable { var n = 0 }; let seen = N(); s.onStatus = { if $0.pskReporter.problem != nil { seen.n += 1 } }
    _ = run(s, c, f, 3000) { _ in if seen.n > tries.count { tries.append(c.t - start) } }
    check("riprova con calma: dopo \(tries.map { Int($0) }) s", tries.count == 4 && zip(zip(tries.dropFirst(), tries), [300.0, 600, 1200]).allSatisfy { $0.0 - $0.1 >= $1 && $0.0 - $0.1 < $1 + 60 })
    check("lo dice e tiene la coda", s.status.pskReporter.problem != nil && s.status.pskReporter.waiting == 1, "\(s.status)")
    do {    // la porta 0 è rifiutata dal sistema, senza mandare nulla
        let c = Clock(), s = SpotSender(environment: world(c, psk: 0), software: "Banco 1", automatic: false); s.configure(setup())
        s.hear(heard("DL1ABC", c)); _ = run(s, c, f, 400); let x = s.status.pskReporter
        check("anche se fallisce il socket", x.waiting == 1 && x.sent == 0 && x.problem?.hasPrefix("Invio non riuscito") == true, "\(x)")
    }
    c.host = "127.0.0.1"; s.hear(heard("DL2ABC", c)); let got = run(s, c, f, 1900), p = got.compactMap { try? r.read($0.data) }
    check("torna la rete: arriva, con descrittori; i vecchi di un'ora si scartano", p.count == 1 && p[0].described == 3 && p[0].sequence == 0 && p[0].spots.contains { $0[1] == "DL2ABC" } && s.status.pskReporter.problem == nil, "\(p) \(s.status)")
}

print("— WSPRnet")
do {
    var w: FakeWspr? = FakeWspr(); let port = w!.port, c = Clock(), s = SpotSender(environment: world(c, psk: 1, wspr: port), software: "Banco 1", automatic: false); s.configure(setup(psk: false, wspr: true))
    func one(_ call: String, hz: Int = 14_097_090, reliable: Bool = true, origin: Spot.Origin = .own, ago: Double = 120) -> WsprSpot {
        WsprSpot(call: call, grid: "PK04", dBm: 37, hz: hz, dialHz: 14_095_600, snr: -21, dt: -0.3, drift: -1, time: Date(timeIntervalSince1970: 1_799_999_880 + c.t + 120 - ago), reliable: reliable, origin: origin)
    }
    func go(_ t: Double) { let e = c.t + t; while c.t < e { c.t += 5; s.step() } }
    same("rifiuta: lettura incerta", s.hear(one("DU1MGA", reliable: false)), .unsure); same("rifiuta: KiwiSDR", s.hear(one("DU1MGA", origin: .remote)), .remote); same("rifiuta: sintonia incoerente", s.hear(one("DU1MGA", hz: 14_100_000)), .frequency)
    same("PSKReporter resta spento", s.hear(heard("DL1ABC", c)), .off)
    same("accetta", s.hear(one("F/DU1MGA")), nil); same("doppione nello stesso turno", s.hear(one("F/DU1MGA")), .duplicate)
    go(60); let q = w!.take()
    same("una richiesta", q.count, 1)
    check("indirizzo e metodo", q.first?.hasPrefix("POST /post/ HTTP/1.1\r\n") ?? false)
    same("modulo", q.first?.components(separatedBy: "\r\n\r\n").last, "function=wspr&date=270115&time=0758&sig=-21&dt=-0.3&drift=-1&tqrg=14.097090&tcall=F%2FDU1MGA&tgrid=PK04&dbm=37&version=Banco%201&rcall=N1DQ&rgrid=FN42hn&rqrg=14.095600&mode=2")
    same("contato", s.status.wsprnet.sent, 1)
    w!.answer("0 out of 1 spot(s) added"); s.hear(one("DL1ABC")); go(200); check("scartato dal sito: lo dice, non insiste", w!.take().count == 1 && s.status.wsprnet.sent == 1 && s.status.wsprnet.waiting == 0 && s.status.wsprnet.problem != nil)
    w!.answer("errore", 503); s.hear(one("DL2ABC")); go(600); let n = w!.take().count; check("server guasto: \(n) tentativi in 10 minuti, resta in coda", (2...4).contains(n) && s.status.wsprnet.waiting == 1)
    w!.answer("1 out of 1 spot(s) added"); go(1000); check("server tornato", w!.take().count == 1 && s.status.wsprnet.waiting == 0 && s.status.wsprnet.problem == nil)
    w = nil
    let s2 = SpotSender(environment: world(c, psk: 1, wspr: 1), software: "Banco 1", automatic: false); s2.configure(setup(psk: false, wspr: true)); s2.hear(one("DL3ABC")); let e = c.t + 60; while c.t < e { c.t += 5; s2.step() }
    check("nessun server in ascolto: resta in coda", s2.status.wsprnet.waiting == 1 && s2.status.wsprnet.problem != nil)
}

print("— timer vero")
do {
    let c = Clock(), f = FakePsk(), s = SpotSender(environment: world(c, psk: f.port), software: "Banco 1"); s.configure(setup()); s.hear(heard("DL1ABC", c)); c.t = 400
    check("il motore parte da solo", f.take(wait: 9).count == 1)
}
print(bad == 0 ? "TUTTO GIUSTO: \(total) prove" : "SBAGLIATE \(bad) su \(total)"); exit(bad == 0 ? 0 : 1)
