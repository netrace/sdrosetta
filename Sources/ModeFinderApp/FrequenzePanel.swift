import SwiftUI
import ModeCore

/// Ricerca e gruppo scelti nella finestra delle frequenze note.
final class KnownModel: ObservableObject {
    @Published var search = ""
    @Published var group: KnownFrequency.Group?
    /// Le parole si cercano nel nome, nel gruppo e nel modo; un numero anche come inizio della frequenza.
    var shown: [(KnownFrequency.Group, [KnownFrequency])] {
        let w = search.lowercased().replacingOccurrences(of: ",", with: ".").split(separator: " ").map(String.init)
        return KnownFrequency.Group.allCases.compactMap { g in
            guard group == nil || group == g else { return nil }
            let l = KnownFrequency.all.filter { f in
                guard f.group == g else { return false }
                let t = "\(f.name) \(core(f.name)) \(core(g.rawValue)) \(f.mode.rawValue)".lowercased().replacingOccurrences(of: ",", with: " ")
                return w.allSatisfy { t.contains($0) || "\(f.kHz)".hasPrefix($0) || "\(f.dial)".hasPrefix($0) }
            }
            return l.isEmpty ? nil : (g, l.sorted { $0.kHz < $1.kHz })
        }
    }
}

struct KnownWindow: View {
    static let id = "frequencies"
    @ObservedObject var known: KnownModel
    @ObservedObject var model: Model
    @ObservedObject var kiwi: KiwiModel
    var body: some View {
        let l = known.shown
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(tr(.knownSearch), text: $known.search).textFieldStyle(.roundedBorder)
                Picker(tr(.knownGroup), selection: $known.group) {
                    Text(tr(.knownAll)).tag(KnownFrequency.Group?.none)
                    Divider()
                    ForEach(KnownFrequency.Group.allCases) { Text(core($0.rawValue)).tag(KnownFrequency.Group?.some($0)) }
                }.labelsHidden().frame(width: 150)
            }
            if l.isEmpty { Empty(icon: "magnifyingglass", title: tr(.knownNone), text: tr(.knownNoneText)) }
            else {
                List { ForEach(l, id: \.0) { g, f in Section(core(g.rawValue)) { ForEach(f) { row($0) } } } }.listStyle(.inset)
            }
            Text(tr(.knownNote)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).frame(minWidth: 420, minHeight: 360)
    }
    private func row(_ f: KnownFrequency) -> some View {
        let on = model.onKiwi && kiwi.tune.kHz == f.dial && kiwi.tune.mode == f.mode
        return Button { model.go(f) } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.accentColor : .secondary)
                Text(num(f.kHz, f.kHz == f.kHz.rounded() ? 0 : f.kHz * 10 == (f.kHz * 10).rounded() ? 1 : 2)).monospacedDigit().frame(width: 64, alignment: .trailing)
                Text(core(f.name)).lineLimit(1)
                Spacer(minLength: 8)
                Text(f.mode.rawValue).font(.caption).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help(tr(.knownTune, num(f.dial, 2), f.mode.rawValue)).accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// Apre la finestra: dal riquadro di sintonia e dal menu Radio.
struct KnownButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button(tr(.knownOpen)) { openWindow(id: KnownWindow.id) } }
}
