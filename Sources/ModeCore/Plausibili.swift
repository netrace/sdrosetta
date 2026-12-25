import Foundation

/// Un modo che potrebbe spiegare un segnale e che si può imporre a mano.
public struct Likely: Identifiable, Equatable, Sendable {
    public var mode: String
    /// Vero: i riconoscitori l'hanno trovato davvero in quel posto. Falso: ha solo la larghezza giusta.
    public var heard: Bool
    public var id: String { mode }
    public init(mode: String, heard: Bool) { self.mode = mode; self.heard = heard }
}

public enum Plausibili {
    /// Spazio che il segnale occupa sulla cascata, più stretto della banda che conviene dare al lettore.
    static func span(_ m: String) -> Double {
        if m == "CW" { return 30 }; if m == "Feld Hell" { return 245 }
        if m.hasPrefix("PSK"), let r = Double(m.dropFirst(3)) { return r }
        if m.hasPrefix("RTTY"), let b = Double(m.dropFirst(5)) { return 170 + b }
        return ForcedReader.width(m)
    }
    private static let all: [(group: String, name: String, span: Double)] = ForcedReader.modes.flatMap { g in g.names.map { (g.group, $0, span($0)) } }

    /// I modi da proporre: prima quelli sentiti dai riconoscitori, poi quelli larghi uguale, con la stessa famiglia davanti.
    public static func list(mode: String?, width w: Double, heard: [String], limit: Int = 6) -> [Likely] {
        let now = mode.flatMap(ForcedReader.offer)
        var out = heard.filter { $0 != now }.map { Likely(mode: $0, heard: true) }
        let family = now.flatMap { n in all.first { $0.name == n }?.group }
        // un nome già dato conta più della larghezza misurata, che il fruscio allarga e l'evanescenza stringe
        let want = now.map(span) ?? max(20, w)
        let near = all.filter { a in a.name != now && !heard.contains(a.name) }.map { a in (a, abs(log(a.span / want))) }.filter { $0.1 < ($0.0.group == family ? 0.75 : 0.3) }
        out += near.sorted { a, b in (a.0.group == family ? 0 : 1, a.1) < (b.0.group == family ? 0 : 1, b.1) }.map { Likely(mode: $0.0.name, heard: false) }
        return Array(out.prefix(limit))
    }
    /// Banda da dare al lettore: quella del segnale, o quanto serve al modo se è più largo.
    public static func band(_ h: Hit, _ mode: String) -> (lo: Double, hi: Double) {
        let w = max((h.hi - h.lo) * 1.12, span(mode) * 1.12, 20), c = h.center; return (c - w / 2, c + w / 2)
    }
}

extension Signal {
    /// Altri modi plausibili per questo segnale, i più probabili per primi.
    public var likely: [Likely] {
        // messaggi con controllo d'errore, voce e portanti non hanno nulla da correggere
        if ModeDetector.slotted(hit.mode) || ["Voce", "Portante fissa", "Radar", "HFDL"].contains(where: hit.mode.hasPrefix) { return [] }
        return Plausibili.list(mode: hit.mode, width: hit.hi - hit.lo, heard: rivals.sorted { $0.value > $1.value }.map(\.key))
    }
    /// Un altro riconoscitore ha visto qui un altro modo: non ha vinto, ma se ne tiene conto.
    mutating func rival(_ h: Hit) {
        guard h.certainty >= .probable, h.mode != hit.mode, let n = ForcedReader.offer(h.mode), n != ForcedReader.offer(hit.mode) else { return }
        rivals[n, default: 0] += h.certainty == .verified ? 3 : 1
    }
}
