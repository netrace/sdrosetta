import Foundation
import Observing
import ModeCore

/// The text of a signal: it stays even when the signal is no longer heard.
package struct TextEntry: Identifiable, Equatable {
    package var id: Int, mode: String, hz: Double, kHz: Double?, first: String, last: Double
    package var text: String, qso: Qso, hell: HellImage?, certain: Bool
}
package final class TextBook: ObservableObject {
    @Published package private(set) var list: [TextEntry] = []
    package func update(_ s: [Signal], kHz: (Double) -> Double?, stamp: (Double) -> String) {
        var l = list
        // Olivia has its own continuous reader: see `put`
        for g in s where (!g.log.isEmpty || g.hell != nil) && !Self.streamed(g.hit.mode) {
            if let i = l.firstIndex(where: { $0.id == g.id }) {
                l[i].text = g.log; l[i].qso = g.qso; l[i].hell = g.hell; l[i].last = g.last; l[i].mode = g.hit.mode
            } else { l.append(TextEntry(id: g.id, mode: g.hit.mode, hz: g.hit.center, kHz: kHz(g.hit.center), first: stamp(g.first), last: g.last, text: g.log, qso: g.qso, hell: g.hell, certain: g.hit.certainty == .verified)) }
        }
        if l.count > 200 { l.removeFirst(l.count - 200) }
        if l != list { list = l }
    }
    package static func streamed(_ mode: String) -> Bool { Streamed.has(mode) }
    /// A growing text: same `id`, more characters.
    package func put(_ r: Reading, kHz: Double?, first: String) {
        var q = Qso(); q.from = r.from; if r.forced { q = Qso.parse(String(r.text.suffix(260))) }
        if let i = list.firstIndex(where: { $0.id == r.id }) { list[i].mode = r.mode; list[i].hz = r.freq; list[i].text = r.text; list[i].qso = q }
        else { list.append(TextEntry(id: r.id, mode: r.mode, hz: r.freq, kHz: kHz, first: first, last: r.start, text: r.text, qso: q, hell: nil, certain: r.checked)) }
    }
    package func clear() { list = [] }
    package var text: String { list.map { "\($0.first)  \($0.mode)  \(num($0.hz)) Hz\n\($0.text)" }.joined(separator: "\n\n") }
}
