import SwiftUI
import ModeCore

/// One message row, of any mode. `key`: if the engine sends the same message again, longer, the row is replaced.
struct FtRow: Identifiable {
    var id = UUID(), key: Int? = nil, when: String, at: Date, mode: String, snr: Int?, freq: Double, text: String
    var from: String?, grid: String?, checked = true
    var power: Int?, dt = 0.0            // WSPR only: declared power, early or late relative to the slot
    var cq: Bool { text.hasPrefix("CQ") || (mode.hasPrefix("JS8") && text.contains(": CQ")) }
    /// Modes in which the text is a sentence from the engine, to be translated.
    static let written: Set<String> = ["Selcall HF", "IBP", "DMR", "C4FM", "D-STAR", "NXDN", "P25", "M17", "POCSAG", "AIS", "RS41", "M10", "M20", "DFM", "iMet", "VDL2", "LRPT", "FLEX", "dPMR", "TETRA", "EDACS", "MPT1327", "RDS", "UAT", "Inmarsat-C", "ARDOP", "ADS-B", "TPMS", "Sensore", "LoRa", "LoRaWAN", "LoRa APRS", "Meshtastic"]
    /// Sentence of the engine: these modes join several pieces, each translated by itself.
    var said: String { !Self.written.contains(mode) ? text : ["Selcall HF", "IBP"].contains(mode) ? core(text) : text.components(separatedBy: " · ").map(core).joined(separator: " · ") }
    /// The text contains the user's callsign.
    func calls(_ me: String?) -> Bool { me.map { m in text.split(whereSeparator: { $0 == " " || $0 == "<" || $0 == ">" }).contains { $0 == m } } ?? false }
}
extension FtRow {
    init(when: String, at: Date, msg m: FtMessage) { self.init(when: when, at: at, mode: m.mode, snr: m.snr, freq: m.freq, text: m.text, from: m.from, grid: m.grid) }
}

/// Messages read in this listening session.
final class FtBook: ObservableObject {
    @Published private(set) var rows: [FtRow] = []
    @Published var onlyCQ = false
    @Published var find = ""
    private(set) var total = 0           // including those already removed from memory
    func add(_ r: [FtRow]) {
        for x in r {
            if let k = x.key, let i = rows.lastIndex(where: { $0.key == k && $0.mode == x.mode }) { let old = rows[i].id; rows[i] = x; rows[i].id = old }
            else { rows.append(x); total += 1 }
        }
        if rows.count > 3000 { rows.removeFirst(500) }
    }
    func clear() { rows = []; total = 0 }
    var shown: [FtRow] {
        let w = find.uppercased().split(separator: " ")
        return rows.filter { r in (!onlyCQ || r.cq) && w.allSatisfy { r.text.uppercased().contains($0) } }
    }
    var modes: String { var m: [String] = []; for r in rows.suffix(200) where !m.contains(r.mode) { m.append(r.mode) }; return m.map(core).sorted().joined(separator: ", ") }
    static func line(_ r: FtRow) -> String { "\(r.when)  \(r.snr.map { String(format: "%+3d", $0) } ?? "   ")  \(r.freq == 0 ? "    " : String(format: "%4.0f", r.freq))  \(r.text)" }
    var text: String { shown.map(Self.line).joined(separator: "\n") }
}

struct FtPanel: View {
    @ObservedObject var ft: FtBook
    @ObservedObject var prefs: Prefs
    var slow = false          // on a WSPR frequency
    var body: some View {
        VStack(spacing: 0) {
            Header(title: tr(.messages), note: ft.modes) {
                TextField(tr(.search), text: $ft.find).textFieldStyle(.roundedBorder).frame(minWidth: 70, maxWidth: 140)
                Toggle(tr(.onlyCQ), isOn: $ft.onlyCQ).fixedSize()
                Button { copy(ft.text) } label: { Image(systemName: "doc.on.doc") }.help(tr(.copyShown)).accessibilityLabel(tr(.copyShown)).disabled(ft.rows.isEmpty)
            }
            if ft.rows.isEmpty { Empty(icon: "list.bullet.rectangle", title: tr(slow ? .waitWspr : .noMessages), text: tr(slow ? .waitWsprText : .noMessagesText)) }
            else {
                let l = ft.shown, many = Set(l.suffix(400).map(\.mode)).count > 1
                HStack(spacing: 0) { cells((ft.rows.last?.when.count ?? 0) >= 8 ? tr(.utc) : tr(.fileTime), "dB", "Hz"); if many { Text(tr(.modeColumn)).frame(width: 84, alignment: .leading) }; Text(tr(.message)); Spacer(minLength: 0) }
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.bottom, 4).accessibilityHidden(true)
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) { ForEach(l) { row($0, many) } }.padding(.vertical, 4)
                }.defaultScrollAnchor(.bottom)
            }
        }
    }
    @ViewBuilder private func cells(_ a: String, _ b: String, _ c: String) -> some View {
        Text(a).frame(width: 72, alignment: .leading)
        Text(b).frame(width: 34, alignment: .trailing)
        Text(c).frame(width: 46, alignment: .trailing).padding(.trailing, 14)
    }
    private func row(_ r: FtRow, _ many: Bool) -> some View {
        let me = r.calls(prefs.goodCall), land = r.from.flatMap(SpokenCalls.country).map(core)
        return HStack(spacing: 0) {
            Group { cells(r.when, r.snr.map { String(format: "%+d", $0) } ?? "", r.freq == 0 ? "" : String(format: "%.0f", r.freq)) }.foregroundStyle(.secondary)
            if many { Text(core(r.mode)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).frame(width: 78, alignment: .leading).padding(.trailing, 6) }
            Text(r.said).foregroundStyle(r.cq ? Color.good : r.checked ? .primary : .secondary).fontWeight(r.cq || me ? .semibold : .regular).lineLimit(1).textSelection(.enabled)
            if !r.checked { Text(tr(.uncertain)).font(.caption).foregroundStyle(Color.warn).padding(.leading, 8) }
            Spacer(minLength: 8)
            if let l = land { Text(l).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .font(.system(.callout, design: .monospaced)).padding(.horizontal, 14).padding(.vertical, 1.5)
        .background(me ? Color.accentColor.opacity(0.22) : .clear)
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button(tr(.copyMessage)) { copy(FtBook.line(r)) }
            if let c = r.from { Button(tr(.copyThis, c)) { copy(c) } }
        }
    }
}
