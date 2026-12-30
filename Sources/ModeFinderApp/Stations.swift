import SwiftUI
import ModeCore
import AppCore
import SpotCore

/// Callsign column. Arrows to scroll, space bar for the tick, Delete to remove.
struct StationPanel: View {
    @ObservedObject var book: StationBook
    @ObservedObject var prefs: Prefs
    private static let utc: DateFormatter = { let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "dd/MM HH:mm'z'"; return f }()
    private static let hour: DateFormatter = { let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm'z'"; return f }()
    private var current: Station? { book.list.first { $0.id == book.picked } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(tr(.stations)).font(.headline).accessibilityAddTraits(.isHeader)
                    Text(verbatim: "\(book.list.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button(tr(.exportShort)) { book.export() }.controlSize(.small).disabled(!book.list.contains(where: \.logged)).help(tr(.exportHelp))
                    Button { book.asking = true } label: { Image(systemName: "trash") }.controlSize(.small).buttonStyle(.borderless).help(tr(.emptyStations)).accessibilityLabel(tr(.emptyStations)).disabled(book.list.isEmpty)
                }
                if book.list.count > 8 { TextField(tr(.search), text: $book.find).textFieldStyle(.roundedBorder).controlSize(.small) }
                if let p = book.problem { Text(p).font(.caption).foregroundStyle(Color.warn) }
            }.padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 6)
            if book.list.isEmpty {
                Empty(icon: "person.wave.2", title: tr(.noStations), text: tr(.noStationsText))
            } else {
                List(selection: $book.picked) { ForEach(book.shown) { row($0) } }
                    .listStyle(.inset).clearList()
                    .pressed(.space) { guard let s = current else { return false }; book.setLogged(s, !s.logged); return true }
                    .onDeleteCommand { book.removing = current }
                    .accessibilityLabel(tr(.stations))
            }
        }
        .alert(tr(.fixCall), isPresented: Binding(get: { book.editing != nil }, set: { if !$0 { book.editing = nil } })) {
            TextField(tr(.callsign), text: $book.text)
            Button(tr(.save)) { if let s = book.editing { book.rename(s, book.text) }; book.editing = nil }
            Button(tr(.cancel), role: .cancel) { book.editing = nil }
        }
        .confirmationDialog(tr(.removeAsk, book.removing?.call ?? ""), isPresented: Binding(get: { book.removing != nil }, set: { if !$0 { book.removing = nil } })) {
            Button(tr(.remove), role: .destructive) { if let s = book.removing { book.remove(s) }; book.removing = nil }
            Button(tr(.cancel), role: .cancel) { book.removing = nil }
        }
        .confirmationDialog(tr(.emptyStationsAsk), isPresented: $book.asking) {
            Button(tr(.empty), role: .destructive) { book.clear() }
            Button(tr(.cancel), role: .cancel) {}
        } message: { Text(tr(.emptyStationsText)) }
    }
    private func details(_ s: Station) -> String {
        let far = prefs.goodGrid.flatMap { g in s.grid.flatMap { Locator.km(g, $0) } }.map { "\($0) km" }
        return [SpokenCalls.country(s.call).map(core), far].compactMap { $0 }.joined(separator: " · ")
    }
    private func row(_ s: Station) -> some View {
        let place = details(s), how: String = [s.submode ?? s.mode, s.kHz.map { num($0, 1) + " kHz" }, (Date().timeIntervalSince(s.last) < 43200 ? Self.hour : Self.utc).string(from: s.last), s.grid].compactMap { $0 }.joined(separator: " · ")
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle(tr(.workedWith, s.call), isOn: Binding(get: { s.logged }, set: { book.setLogged(s, $0) })).labelsHidden().help(tr(.tickHelp))
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(s.call).font(.system(.body, design: .monospaced).bold()).fixedSize()
                    if !place.isEmpty { Text(place).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    if !s.sure { Text(tr(.toCheck)).font(.caption).foregroundStyle(Color.warn).fixedSize().help(tr(.toCheckHelp)) }
                    Spacer(minLength: 0)
                    Text(verbatim: "\(s.times)×").font(.caption.monospacedDigit()).foregroundStyle(.secondary).help(tr(.timesHelp))
                }
                Text(how).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2).help([place, how].filter { !$0.isEmpty }.joined(separator: "\n"))
        .contextMenu {
            Button(tr(.copyCall)) { copy(s.call) }
            Button(tr(.fix)) { book.text = s.call; book.editing = s }
            Divider()
            Button(tr(.removeStation), role: .destructive) { book.removing = s }
        }
    }
}
