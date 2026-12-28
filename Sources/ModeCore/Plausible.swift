import Foundation

/// A mode that could explain a signal and that can be imposed by hand.
public struct Likely: Identifiable, Equatable, Sendable {
    public var mode: String
    /// True: the recognisers really found it in that place. False: only the width is right.
    public var heard: Bool
    public var id: String { mode }
    public init(mode: String, heard: Bool) { self.mode = mode; self.heard = heard }
}

public enum Plausibili {
    /// Space the signal occupies on the waterfall, narrower than the band worth giving to the reader.
    static func span(_ m: String) -> Double {
        if m == "CW" { return 30 }; if m == "Feld Hell" { return 245 }
        if m.hasPrefix("PSK") || m.hasPrefix("QPSK"), let r = Double(m.drop { !$0.isNumber }) { return r }
        if m.hasPrefix("RTTY"), let b = Double(m.dropFirst(5)) { return 170 + b }
        return ForcedReader.width(m)
    }
    private static let all: [(group: String, name: String, span: Double)] = ForcedReader.streams.flatMap { g in g.names.map { (g.group, $0, span($0)) } }

    /// The modes to propose: first those heard by the recognisers, then those of equal width, with the same family in front.
    public static func list(mode: String?, width w: Double, heard: [String], limit: Int = 6) -> [Likely] {
        let now = mode.flatMap(ForcedReader.offer)
        var out = heard.filter { $0 != now }.map { Likely(mode: $0, heard: true) }
        let family = now.flatMap { n in all.first { $0.name == n }?.group }
        // a name already given counts more than the measured width, which noise widens and fading narrows
        let want = now.map(span) ?? max(20, w)
        let near = all.filter { a in a.name != now && !heard.contains(a.name) }.map { a in (a, abs(log(a.span / want))) }.filter { $0.1 < ($0.0.group == family ? 0.75 : 0.3) }
        out += near.sorted { a, b in (a.0.group == family ? 0 : 1, a.1) < (b.0.group == family ? 0 : 1, b.1) }.map { Likely(mode: $0.0.name, heard: false) }
        return Array(out.prefix(limit))
    }
    /// Band to give to the reader: that of the signal, or as much as the mode needs if it is wider.
    public static func band(_ h: Hit, _ mode: String) -> (lo: Double, hi: Double) {
        let w = max((h.hi - h.lo) * 1.12, span(mode) * 1.12, 20), c = h.center; return (c - w / 2, c + w / 2)
    }
}

extension Signal {
    /// Other plausible modes for this signal, most likely first.
    public var likely: [Likely] {
        // messages with error checking, voice and carriers have nothing to correct
        if ModeDetector.slotted(hit.mode) || ["Voce", "Portante fissa", "Radar", "DMR", "HFDL"].contains(where: hit.mode.hasPrefix) { return [] }
        return Plausibili.list(mode: hit.mode, width: hit.hi - hit.lo, heard: rivals.sorted { $0.value > $1.value }.map(\.key))
    }
    /// Another recogniser saw another mode here: it did not win, but it is taken into account.
    mutating func rival(_ h: Hit) {
        guard h.certainty >= .probable, h.mode != hit.mode, let n = ForcedReader.offer(h.mode), n != ForcedReader.offer(hit.mode) else { return }
        rivals[n, default: 0] += h.certainty == .verified ? 3 : 1
    }
}
