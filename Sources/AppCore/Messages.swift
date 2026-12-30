import Foundation
import Observing
import ModeCore

/// One message row, of any mode. `key`: if the engine sends the same message again, longer, the row is replaced.
package struct FtRow: Identifiable {
    package var id = UUID(), key: Int? = nil, when: String, at: Date, mode: String, snr: Int?, freq: Double, text: String
    package var from: String?, grid: String?, checked = true
    package var power: Int?, dt = 0.0            // WSPR only: declared power, early or late relative to the slot
    package var cq: Bool { text.hasPrefix("CQ") || (mode.hasPrefix("JS8") && text.contains(": CQ")) }
    package init(id: UUID = UUID(), key: Int? = nil, when: String, at: Date, mode: String, snr: Int?, freq: Double, text: String, from: String? = nil, grid: String? = nil, checked: Bool = true, power: Int? = nil, dt: Double = 0) {
        self.id = id; self.key = key; self.when = when; self.at = at; self.mode = mode; self.snr = snr; self.freq = freq; self.text = text
        self.from = from; self.grid = grid; self.checked = checked; self.power = power; self.dt = dt
    }
    /// Modes in which the text is a sentence from the engine, to be translated.
    package static let written: Set<String> = ["Selcall HF", "IBP", "DMR", "C4FM", "D-STAR", "NXDN", "P25", "M17", "POCSAG", "AIS", "RS41", "M10", "M20", "DFM", "iMet", "VDL2", "LRPT", "FLEX", "dPMR", "TETRA", "EDACS", "MPT1327", "RDS", "UAT", "Inmarsat-C", "ARDOP", "ADS-B", "TPMS", "Sensore", "LoRa", "LoRaWAN", "LoRa APRS", "Meshtastic"]
    /// Sentence of the engine: these modes join several pieces, each translated by itself.
    package var said: String { !Self.written.contains(mode) ? text : ["Selcall HF", "IBP"].contains(mode) ? core(text) : text.components(separatedBy: " · ").map(core).joined(separator: " · ") }
    /// The text contains the user's callsign.
    package func calls(_ me: String?) -> Bool { me.map { m in text.split(whereSeparator: { $0 == " " || $0 == "<" || $0 == ">" }).contains { $0 == m } } ?? false }
}
extension FtRow {
    package init(when: String, at: Date, msg m: FtMessage) { self.init(when: when, at: at, mode: m.mode, snr: m.snr, freq: m.freq, text: m.text, from: m.from, grid: m.grid) }
}

/// Messages read in this listening session.
package final class FtBook: ObservableObject {
    @Published package private(set) var rows: [FtRow] = []
    @Published package var onlyCQ = false
    @Published package var find = ""
    package private(set) var total = 0           // including those already removed from memory
    package func add(_ r: [FtRow]) {
        for x in r {
            if let k = x.key, let i = rows.lastIndex(where: { $0.key == k && $0.mode == x.mode }) { let old = rows[i].id; rows[i] = x; rows[i].id = old }
            else { rows.append(x); total += 1 }
        }
        if rows.count > 3000 { rows.removeFirst(500) }
    }
    package func clear() { rows = []; total = 0 }
    package var shown: [FtRow] {
        let w = find.uppercased().split(separator: " ")
        return rows.filter { r in (!onlyCQ || r.cq) && w.allSatisfy { r.text.uppercased().contains($0) } }
    }
    package var modes: String { var m: [String] = []; for r in rows.suffix(200) where !m.contains(r.mode) { m.append(r.mode) }; return m.map(core).sorted().joined(separator: ", ") }
    package static func line(_ r: FtRow) -> String { "\(r.when)  \(r.snr.map { String(format: "%+3d", $0) } ?? "   ")  \(r.freq == 0 ? "    " : String(format: "%4.0f", r.freq))  \(r.text)" }
    package var text: String { shown.map(Self.line).joined(separator: "\n") }
}
