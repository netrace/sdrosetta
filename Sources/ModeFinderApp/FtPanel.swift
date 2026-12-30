import SwiftUI
import ModeCore
import AppCore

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
                Tail {
                    LazyVStack(alignment: .leading, spacing: 0) { ForEach(l) { row($0, many) } }.padding(.vertical, 4)
                }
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
            Text(r.said).fontWeight(r.cq || me ? .semibold : .regular).foregroundStyle(r.cq ? Color.good : r.checked ? .primary : .secondary).lineLimit(1).textSelection(.enabled)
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
