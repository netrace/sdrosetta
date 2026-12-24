import SwiftUI
import ModeCore

struct FtRow: Identifiable { let id = UUID(), when: String, at: Date, msg: FtMessage }

/// Messaggi FT8 e FT4 letti in questo ascolto.
final class FtBook: ObservableObject {
    @Published private(set) var rows: [FtRow] = []
    @Published var onlyCQ = false
    func add(_ r: [FtRow]) { rows += r; if rows.count > 3000 { rows.removeFirst(500) } }
    func clear() { rows = [] }
    var shown: [FtRow] { onlyCQ ? rows.filter(\.msg.cq) : rows }
    static func line(_ r: FtRow) -> String { "\(r.when)  \(String(format: "%+3d", r.msg.snr))  \(String(format: "%4.0f", r.msg.freq))  \(r.msg.text)" }
    var text: String { shown.map(Self.line).joined(separator: "\n") }
}

struct FtPanel: View {
    @ObservedObject var ft: FtBook
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Label("Messaggi \(ft.rows.last?.msg.mode ?? "")", systemImage: "text.alignleft").font(.headline)
                Text("ora UTC, dB, Hz").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Toggle("Solo CQ", isOn: $ft.onlyCQ)
                Button("Copia") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(ft.text, forType: .string) }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(ft.shown) { r in Text(FtBook.line(r)).font(.system(.callout, design: .monospaced)).foregroundStyle(r.msg.cq ? Color.green : .primary).lineLimit(1).textSelection(.enabled) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.defaultScrollAnchor(.bottom)
        }
    }
}
