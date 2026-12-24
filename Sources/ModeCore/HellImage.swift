import Foundation

/// Testo Feld Hell disegnato: ogni colonna dura 2/35 s. Le righe sono stampate due volte, come sui terminali veri:
/// se gli orologi non sono allineati una delle due copie resta comunque intera.
public struct HellImage: Equatable, Sendable {
    public var width: Int, height: Int
    public var pixels: [UInt8]          // per righe, 0 = nero
    static let rows = 28, column = 2 / 35.0, rate = 500.0

    /// x: audio a 8 kHz che finisce all'istante end (s); le colonne sono ancorate al tempo assoluto, così l'immagine non salta.
    static func draw(_ x: [Float], end: Double, f: Double) -> HellImage? {
        let L = 40, begin = end - Double(x.count) / FS
        let e = baseband(x, f, hann(L), step: Int(FS / rate)).map { $0.mag }
        let c0 = Int((begin / column).rounded(.up)), c1 = Int(((begin + Double(e.count) / rate) / column).rounded(.down))
        guard c1 - c0 > 20 else { return nil }
        // livelli: fondo su tutto il tratto, picco locale per seguire il fading
        let s = e.sorted(), floor = s[s.count * 3 / 10], top = s[s.count * 98 / 100], hop = 125
        guard top > floor * 1.5 else { return nil }
        let peaks = stride(from: 0, to: e.count, by: hop).map { k -> Float in
            let w = e[max(0, k - 500)..<min(e.count, k + 500 + hop)].sorted()
            return max(w[w.count * 95 / 100], floor + 0.35 * (top - floor))
        }
        var cols: [[Float]] = (c0..<c1).map { c in
            (0..<rows).map { y in
                let p = ((Double(c) + (Double(y) + 0.5) / Double(rows)) * column - begin) * rate - Double(L) / 2 / (FS / rate)
                let i = min(e.count - 1, max(0, Int(p.rounded())))
                return min(1, max(0, (e[i] - floor) / (peaks[i / hop] - floor)))
            }
        }
        // via il vuoto prima e dopo
        let ink = cols.map { $0.filter { $0 > 0.6 }.count >= 3 }
        guard let a = ink.firstIndex(of: true), let b = ink.lastIndex(of: true), b - a > 10 else { return nil }
        cols = Array(cols[max(0, a - 3)...min(cols.count - 1, b + 3)])
        var o = HellImage(width: cols.count, height: 2 * rows, pixels: [UInt8](repeating: 255, count: cols.count * 2 * rows))
        for (c, v) in cols.enumerated() { for y in 0..<rows {      // si trasmette dal basso verso l'alto
            let g = UInt8(255 - 255 * v[y])
            o.pixels[(rows - 1 - y) * o.width + c] = g; if c + 1 < o.width { o.pixels[(2 * rows - 1 - y) * o.width + c + 1] = g }     // sotto la prima copia continua la colonna precedente
        } }
        return o
    }
}
