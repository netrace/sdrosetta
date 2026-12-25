import Foundation

/// Un lettore che segue un segnale e ne accumula il testo.
protocol LiveText: AnyObject {
    var mode: String { get }
    var band: (Double, Double) { get }
    var over: Bool { get }
    func push(_ x: [Float]) -> Reading?
}
extension OliviaReader: LiveText {}

/// Modi il cui testo cresce in una sola voce, invece che un messaggio per riga.
public enum Streamed {
    static let families = ["Olivia", "Contestia", "MFSK", "THOR", "DominoEX", "MT63", "Throb", "PSK63R", "PSK125R", "PSK250R", "PSK500R", "PSK63F", "MIL-188-110A", "PACTOR", "SITOR-A", "FreeDV"]
    public static func has(_ m: String) -> Bool { families.contains { m.hasPrefix($0) } }
    /// Modo ADIF di una famiglia.
    public static func adif(_ m: String) -> String { m.hasPrefix("FreeDV") ? "DIGITALVOICE" : m.hasPrefix("Olivia") ? "OLIVIA" : m.hasPrefix("Contestia") ? "CONTESTI" : m.hasPrefix("DominoEX") ? "DOMINO" : m.hasPrefix("THOR") ? "THOR" : m.hasPrefix("MT63") ? "MT63" : m.hasPrefix("Throb") ? "THRB" : m.hasPrefix("PSK") ? "PSK" : m.hasPrefix("PACTOR") ? "PAC" : m.hasPrefix("SITOR") ? "TOR" : "MFSK" }
    /// Chi trasmette, dall'ultimo «DE nominativo».
    /// Con `twice` il nominativo deve comparire almeno due volte: senza correzione d'errore una lettera sbagliata ne fa un altro, valido ma falso.
    static func sender(_ t: String, twice: Bool = false) -> String? {
        let w = t.uppercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "/" }).map(String.init)
        return w.indices.dropFirst().last { i in w[i - 1] == "DE" && SpokenCalls.valid(w[i]) && (!twice || w.filter { $0 == w[i] }.count > 1) }.map { w[$0] }
    }
    static func clean(_ c: Int) -> String { c == 13 ? "" : c == 10 ? "\n" : c >= 32 && c < 127 || c > 160 && c < 256 ? String(UnicodeScalar(UInt32(c))!) : "" }
}

/// Codice convoluzionale (K=7) letto a pezzi: si ridecodifica un po' di passato e si tengono i bit lontani dalla fine.
struct ConvStream {
    private var s: [Float] = [], begun = false
    init() {}
    /// Nuovi bit certi e bontà del tratto; con `end` escono tutti.
    mutating func push(_ x: [Float], end: Bool = false) -> (bits: [UInt8], fit: Float) {
        s += x; let head = begun ? 80 : 0, tail = end ? 0 : 50
        guard s.count / 2 > max(head + tail + 40, end ? 0 : tail + 80) else { return ([], 1) }
        let n = s.count / 2, v = Stanag.viterbi(Array(s[..<(2 * n)])); guard !v.bits.isEmpty else { return ([], 1) }
        let out = Array(v.bits[head..<(n - tail)]); s.removeFirst(2 * max(0, n - tail - 80)); begun = true
        return (out, v.fit)
    }
}
/// Bit → lettere con l'alfabeto MFSK: un codice finisce quando dopo due zeri arriva un uno.
struct MfskText {
    private var reg = 1
    mutating func push(_ bits: [UInt8], secondary: Bool = false) -> (text: String, good: Int, bad: Int) {
        var t = "", good = 0, bad = 0
        for b in bits {
            reg = (reg << 1 | Int(b)) & 0xFFFFFF
            if reg & 7 == 1 {
                let c = Varicode.fromMfsk[reg >> 1]; reg = 1
                if let c { good += 1; if c < 256 { t += Streamed.clean(c) } } else { bad += 1 }
            }
        }
        return (t, good, bad)
    }
    mutating func reset() { reg = 1 }
}
