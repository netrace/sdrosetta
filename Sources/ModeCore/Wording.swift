import Foundation

/// Distingue il testo scritto da qualcuno da quello che un decodificatore tira fuori dal rumore.
/// Ogni lettera porta un punteggio: quanto è più probabile dopo la precedente in un testo che fra bit a caso.
/// Poi si dividono i tratti di testo dai tratti di spazzatura; cambiare idea costa, quindi un errore isolato non spezza il testo.
struct Wording {
    /// Da dove viene la lettera: serve a sapere quanto spesso il caso la produce.
    enum Alphabet { case mfsk, domino }
    struct Glyph { var c: Int, d: Float }                        // c: codice; 256 e oltre alfabeto secondario; -1 codice inesistente
    private var tail: [Glyph] = [], fixed = "", inText = false, last = -2, same = 0
    private let chance: [Float]
    static let turn: Float = 8                                   // prezzo per passare da spazzatura a testo e viceversa

    init(_ a: Alphabet) { chance = a == .mfsk ? Self.mfsk : Self.domino }

    // MARK: probabilità
    // il caso: bit alla pari per MFSK, sedici gruppi alla pari per DominoEX
    private static let mfsk: [Float] = ((0..<512).map { c in
        let v = c < 256 ? Varicode.mfsk[c] : (288..<288 + Varicode.thor.count).contains(c) ? Varicode.thor[c - 288] : 0
        return v == 0 ? 0 : pow(2, -Float(Int.bitWidth - v.leadingZeroBitCount)) }).map { max(1e-7, $0) }
    private static let domino: [Float] = Varicode.domino.map { v in v & 0x88 == 0x88 ? 1 / 4096.0 : v & 0x80 != 0 ? 1 / 256.0 : 1 / 16.0 }
    /// minuscole, maiuscole, cifre, spazi, segni, altro
    private static func kind(_ c: Int) -> Int { c >= 97 && c <= 122 ? 0 : c >= 65 && c <= 90 ? 1 : c >= 48 && c <= 57 ? 2 : c == 32 || c == 10 || c == 13 ? 3 : c > 32 && c < 127 ? 4 : 5 }
    private static let next: [[Float]] = [[0.80, 0.01, 0.01, 0.14, 0.035, 0.005], [0.10, 0.55, 0.14, 0.17, 0.035, 0.005], [0.03, 0.22, 0.35, 0.32, 0.075, 0.005],
                                          [0.36, 0.32, 0.15, 0.09, 0.075, 0.005], [0.15, 0.15, 0.15, 0.45, 0.095, 0.005], [0.30, 0.20, 0.10, 0.20, 0.10, 0.10]]
    private static let share: [Float] = {
        var p = [Float](repeating: 1 / 130.0, count: 256)
        let f: [Float] = [8.5, 1.4, 3.4, 4.3, 12, 1.8, 1.9, 4, 7.5, 0.4, 1.4, 4.2, 2.6, 7, 8.2, 2.2, 0.6, 6.3, 6, 8, 2.7, 1.2, 1.7, 0.5, 1.5, 0.6]
        for i in 0..<26 { p[97 + i] = f[i] / 100; p[65 + i] = (f[i] + 2) / 152 }
        for i in 48..<58 { p[i] = 0.1 }
        for i in 33..<127 where kind(i) == 4 { p[i] = 0.01 }
        for (c, v) in [(".", 0.25), (",", 0.15), ("?", 0.08), ("!", 0.05), ("/", 0.08), ("-", 0.08), ("'", 0.06), (":", 0.05), ("=", 0.04), ("(", 0.02), (")", 0.02), ("*", 0.02)] as [(Character, Float)] { p[Int(c.asciiValue!)] = v }
        p[32] = 0.84; p[10] = 0.08; p[13] = 0.08
        return p
    }()
    /// Punteggio di `c` dopo `b`, in logaritmi naturali.
    func score(_ c: Int, after b: Int, same: Int = 0) -> Float {
        if c < 0 { return -4 }
        if c == 0 || c == 2 || c == 4 || c == 256 { return 0.5 }                                      // riposo, inizio e fine trasmissione
        if c > 255 { return log((b > 255 ? 0.5 : 0.004) / 95 / chance[c]) }
        if c == b, same > 1 { return -1.5 }                                                           // file di segni uguali: riposo, o un disturbo regolare
        let k = b < 0 || b > 255 ? 3 : Self.kind(b)
        return max(-7, log((b > 255 ? 0.05 : 1) * Self.next[k][Self.kind(c)] * Self.share[c] / chance[c]))
    }
    /// Quanto è probabile una lettera in un testo, senza guardare che cosa la precede (per la lettura a percorsi di DominoEX).
    static let prior: [Float] = (0..<512).map { c in
        if c == 0 || c == 256 { return log(0.01) }
        if c > 255 { return log(0.01 / 95) }
        let w: [Float] = [0.40, 0.23, 0.12, 0.19, 0.05, 0.01]
        return log(w[kind(c)] * share[c])
    }

    // MARK: testo
    /// `bonus`: quanto il segnale stesso assicura che la lettera è buona.
    mutating func add(_ c: Int, bonus: Float = 0) { tail.append(Glyph(c: c, d: score(c, after: last, same: same) + bonus)); same = c == last ? same + 1 : 1; if c >= 0 { last = c }; if tail.count > 500 { freeze() } }
    /// Una trasmissione nuova: ciò che segue deve dimostrare da capo di essere testo.
    mutating func pause() { freeze(all: true); inText = false; last = -2 }
    private func paths() -> [Bool] {
        var a: Float = inText ? 0 : -Self.turn, b: Float = inText ? -Self.turn : 0, back: [(Bool, Bool)] = []          // a testo, b spazzatura
        for (i, g) in tail.enumerated() {
            // dopo il segno di fine trasmissione si ricomincia da capo
            if i > 1, tail[i - 1].c == 13, tail[i - 2].c == 4 { b = max(a, b); a = b - Self.turn; back.append((b - Self.turn > a, true)); a += g.d; continue }
            let stayA = a >= b - Self.turn, stayB = b >= a - Self.turn
            back.append((stayA, !stayB)); (a, b) = ((stayA ? a : b - Self.turn) + g.d, stayB ? b : a - Self.turn)
        }
        var s = a > b, o = [Bool](repeating: false, count: tail.count)
        for i in tail.indices.reversed() { o[i] = s; s = s ? back[i].0 : back[i].1 }
        return o
    }
    private func write(_ g: ArraySlice<Glyph>, _ ok: ArraySlice<Bool>, _ t: inout String) {
        for i in g.indices { if ok[i] { if g[i].c >= 0, g[i].c < 256 { t += Streamed.clean(g[i].c) } } else if i > g.startIndex ? ok[i - 1] : inText { if !t.isEmpty, !t.hasSuffix("… ") { t += " … " } } }
    }
    private mutating func freeze(all: Bool = false) {
        guard !tail.isEmpty else { return }
        let ok = paths(), n = all ? tail.count : tail.count - 200; write(tail[..<n], ok[..<n], &fixed); inText = ok[n - 1]; tail.removeFirst(n)
    }
    /// Testo buono fin qui.
    var text: String {
        var t = fixed; write(tail[...], paths()[...], &t)
        while t.hasSuffix(" … ") { t.removeLast(3) }
        return t
    }
    /// L'ultima cosa sentita è testo?
    var good: Bool { tail.isEmpty ? inText : paths().last! }
    /// Punteggio del miglior tratto di testo.
    static func weigh(_ c: [(Int, Float)], _ a: Alphabet) -> Float {
        let w = Wording(a); var b = -2, same = 0, run: Float = 0, top: Float = 0
        for (x, bonus) in c { run = max(0, run + w.score(x, after: b, same: same) + bonus); same = x == b ? same + 1 : 1; if x >= 0 { b = x }; top = max(top, run) }
        return top
    }
}
