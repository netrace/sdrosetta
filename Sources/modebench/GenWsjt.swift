import Foundation
@testable import ModeCore

/// Segnali di prova di FST4, FST4W e degli altri modi lenti della stessa famiglia.
enum Wsjt {
    static let ranges = ["FST4-15": (-25, -17), "FST4-30": (-28, -20), "FST4-60": (-31, -23), "FST4-120": (-35, -27), "FST4-300": (-39, -31), "FST4W-120": (-36, -28), "FST4W-300": (-40, -32),
                         "JT4A": (-29, -21), "Q65-15A": (-26, -18), "Q65-30A": (-28, -20), "Q65-60A": (-31, -23), "Q65-120A": (-34, -26)]
    static func bits(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> (n - 1 - $0) & 1) } }
    static func square(_ g: String) -> Int { let c = Array(g.utf8).map(Int.init); return ((c[0] - 65) * 18 + c[1] - 65) * 100 + (c[2] - 48) * 10 + c[3] - 48 }
    /// Nominativo, locatore e potenza di FST4W (primo tipo).
    static func beacon(_ c: String, _ g: String, _ dbm: Int) -> [UInt8] {
        Array(FtText.pack("CQ \(c) \(g)")![29..<57]) + bits(square(g), 15) + bits(Int((0.3 * Double(dbm)).rounded()), 5) + [0, 0]
    }
    static func plain(_ t: String) -> [UInt8] { let b = FtText.pack(t)!; return (0..<77).map { b[$0] ^ FtCode.mask4[$0] } }
    static func sample(_ mode: String, _ r: inout RNG) -> (x: [Float], text: String, f: Double)? {
        if mode.hasPrefix("FST4"), let secs = mode.split(separator: "-").last.flatMap({ Int($0) }), let t = Fst4Decoder.turns.first(where: { $0.secs == secs }) {
            let c = callPool[r.i(8)], g = gridPool[r.i(6)], f = 1400 + 200 * r.u(); let code: [UInt8], text: String
            if mode.hasPrefix("FST4W") { let p = [0, 3, 7, 10, 23, 30, 37, 40][r.i(8)]; text = "\(c) \(g) \(p)"; code = Fst4Code.short.encode(beacon(c, g, p)) }
            else { text = ["CQ \(c) \(g)", "\(callPool[r.i(8)]) \(c) -\(10 + r.i(20))", "\(callPool[r.i(8)]) \(c) RR73"][r.i(3)]; code = Fst4Code.long.encode(plain(text)) }
            return (wave(Fst4Code.tones(code), t.sym, f), text, f)
        }
        if mode.hasPrefix("JT4") {
            let a = callPool[r.i(8)], b = callPool[r.i(8)], t = ["CQ \(a) \(gridPool[r.i(6)])", "\(b) \(a) -\(10 + r.i(20))", "\(b) \(a) R-\(10 + r.i(20))", "\(b) \(a) 73"][r.i(4)], w = Jt4Decoder.wide[mode.count > 3 ? Int(mode.last!.asciiValue!) - 65 : 0], f = 500 + 1000 * r.u()
            return (tones(Jt4Decoder.tones(JtText.pack(t), flip: t.contains("-")), 1 / 4.375, 4.375 * Double(w), f), t, f)
        }
        if mode.hasPrefix("Q65-"), let turn = Q65Decoder.turns.first(where: { mode.dropFirst(4).hasPrefix("\($0.secs)") }) {      // Q65-60B
            let c = callPool[r.i(8)], t = ["CQ \(c) \(gridPool[r.i(6)])", "\(callPool[r.i(8)]) \(c) -\(10 + r.i(20))"][r.i(2)], m = Double(1 << (Int(mode.last!.asciiValue!) - 65)), f = 400 + 400 * r.u()
            return (tones(Q65Code.tones(Q65Code.encode(Q65Code.symbols(FtText.pack(t)!))), turn.sym / fs, m * fs / turn.sym, f), t, f)
        }
        return nil
    }
    /// Come `FtDecoder.wave`, ma con simboli che non durano un numero intero di campioni.
    static func wave(_ tn: [Int], _ sym: Double, _ f: Double) -> [Float] {
        let c = Double.pi * (2 / log(2.0)).squareRoot() * 2, n = Int(Double(tn.count) * sym); var ph = 0.0
        return (0..<n).map { i in
            let u = (Double(i) + 0.5) / sym, k = Int(u); var t = 0.0
            for j in max(0, k - 1)...min(tn.count - 1, k + 1) { let d = u - Double(j) - 0.5; t += Double(tn[j]) * 0.5 * (erf(c * (d + 0.5)) - erf(c * (d - 0.5))) }
            ph += 2 * .pi * (f / fs + t / sym); return Float(sin(ph))
        }
    }
    static func reader(_ mode: String) -> (([Float]) -> [Reading])? {
        if mode.hasPrefix("FST4") { let d = Fst4Decoder(mode.split(separator: "-").last.flatMap { Int($0) }.map { [$0] } ?? Fst4Decoder.turns.map(\.secs)); return { d.push($0) } }
        if mode.hasPrefix("Q65") { let d = Q65Decoder.turns.filter { mode == "Q65" || mode.dropFirst(4).hasPrefix("\($0.secs)") }.map { Q65Decoder($0) }; return { x in d.flatMap { $0.push(x) } } }
        if mode.hasPrefix("JT4") { let d = Jt4Decoder(); return { d.push($0) } }
        return nil
    }
    /// Toni a confronto con quelli del codificatore di riferimento (genfst4 e simili, WSJT-X 2.7).
    static func check() {
        for (m, t, s) in vectors {
            let want = s.contains(" ") ? s.split(separator: " ").map { Int($0)! } : s.map { Int(String($0))! }; var made = "-", read = "-"
            switch m {
            case "F": made = Fst4Code.tones(Fst4Code.long.encode(plain(t))) == want ? "ok" : "DIVERSO"
            case "W": let w = t.split(separator: " ").map(String.init); if w.count == 3 { made = Fst4Code.tones(Fst4Code.short.encode(beacon(w[0], w[1], Int(w[2])!))) == want ? "ok" : "DIVERSO" }
            case "J": made = Jt4Decoder.tones(JtText.pack(t), flip: t.contains("-")) == want ? "ok" : "DIVERSO"
            case "Q": made = Q65Code.tones(Q65Code.encode(Q65Code.symbols(FtText.pack(t)!))) == want ? "ok" : "DIVERSO"
            default: break
            }
            if "FW".contains(m) {
                let code = Fst4Code.data.flatMap { i -> [Float] in let g = FtCode.gray4.firstIndex(of: want[i])!; return [g & 2 > 0 ? 4 : -4, g & 1 > 0 ? 4 : -4] }
                let d = (m == "W" ? Fst4Code.short : .long), a = d.ldpc.decode(code), b = d.search(code)
                if a == nil || a != b { read = "RICERCA DIVERSA" } else if let a { read = (m == "W" ? text.beacon(Array(a[0..<50]))?.text : text.read((0..<77).map { a[$0] ^ FtCode.mask4[$0] }, sure: true)?.text) ?? "illeggibile" }
            }
            print(m, t, "| codifica", made, "| lettura", read)
        }
    }
    nonisolated(unsafe) private static let text = FtText()
    static let vectors: [(String, String, String)] = [
        ("F", "CQ K1JT FN20", "0132102310331123303131102221121333112123103201223333031110230022232132233312013210233220110231100200130210121322302310320122221101203210323231223033210101321023"),
        ("F", "K1ABC W9XYZ R-12", "0132102310022302133323102101200233111323103201330112230020212120203323013332013210232113313131223211031102010101312310320113020210313012110211221311122201321023"),
        ("F", "IK4MRT G4XYZ 73", "0132102320001321011330102230003020212023103201330132030200111233332303002001013210233003001120323220211330201232132310320133223221031133301121012102112101321023"),
        ("W", "K1ABC FN42 33", "0132102300313221230211110020203301302123103201023221202011201333110020111321013210230223212312101133033221030333312310320101230013010112103132030110312101321023"),
        ("W", "PJ4/K1ABC 37", "0132102300313221230211300110001123032023103201133221030033210020321213011133013210231111212123321013130200102021232310320130130012001111232113131000012301321023"),
        ("W", "K1ABC/4 27", "0132102300313221230211321310101012131223103201223011233210312112122133122323013210232200222331100332001330100203302310320112012310213211102030020323011201321023"),
        ("W", "K1ABC/P 27", "0132102300313221230211321311311012032223103201331211232323220111120030032000013210230303232002200110300101022202222310320110113313033210102100220322003301321023"),
        ("W", "<PJ4/K1ABC> FK52UD", "0132102311133230303032223221221330103223103201012220102003300121130220323310013210231010131013212201221220222001112310320112132221002201013131122010110101321023"),
        ("J", "CQ K1JT FN20", "20011002332110012300020003302000200220010330112121331103022102122111310003012203313033221220110321012301333101032330323031320101323131000213213202113011121112212201323322102233111102112020132001213231332101"),
        ("J", "G4XYZ IK4MRT R-12", "33100133221223323013131330033111313133321023021010200230333211013220201130323332000122310331201032323230020030103023030300031012232222311120100131222300032021303332030231011122002233201313003310120302021230"),
        ("J", "G4XYZ IK4MRT -12", "33120131221023323011131330013111313131321021001210220030333213033222201130323132000320310333221232323030020030103021030300011212232022311120100331222100032221303330030031031122002033221313003310100102021030"),
        ("Q", "CQ K1JT FN20", "0 1 1 1 1 9 5 56 0 61 56 0 0 9 0 41 21 3 26 26 26 0 0 18 15 0 0 22 30 57 53 55 0 55 0 11 11 0 8 62 60 44 48 48 8 0 62 58 58 0 24 22 40 54 0 54 54 34 34 0 38 0 54 52 5 0 52 45 0 38 33 33 43 0 43 0 8 62 37 18 39 59 59 10 0"),
        ("Q", "K1ABC W9XYZ -12", "0 3 28 56 36 21 7 6 0 10 56 0 0 2 0 63 42 51 53 34 3 0 0 23 10 0 0 54 53 23 35 34 0 19 0 28 22 0 44 18 2 28 64 42 24 0 1 7 8 0 63 13 51 33 0 18 11 36 21 0 54 0 5 2 5 0 10 42 0 62 7 49 1 0 3 0 44 2 64 45 28 56 3 36 0")
    ]
}
