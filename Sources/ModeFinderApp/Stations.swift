import SwiftUI
import ModeCore
import SpotCore

/// A radio amateur heard on a band in a certain mode.
struct Station: Identifiable, Codable, Equatable {
    var id = UUID()
    var call: String, mode: String, submode: String?
    var kHz: Double?, first: Date, last: Date, times: Int
    var logged = false                // the user says they made contact with them
    var checked: Bool?, grid: String? // optional: lists saved earlier do not have them. `checked`: received with CRC
    var sure: Bool { times >= 2 || checked == true }
}

/// Callsign list: it stays on disk until it is emptied.
final class StationBook: ObservableObject {
    @Published private(set) var list: [Station] = []
    @Published var problem: String?
    @Published var editing: Station?     // state of the small windows
    @Published var text = ""
    @Published var asking = false
    @Published var picked: UUID?         // row chosen with mouse or keyboard
    @Published var find = ""
    @Published var removing: Station?
    private let file: URL
    init(folder: URL) {
        file = folder.appendingPathComponent("Nominativi.json")
        if let d = try? Data(contentsOf: file) {
            if let l = try? JSONDecoder().decode([Station].self, from: d) { list = l }
            else { try? FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("Nominativi illeggibili \(Int(Date().timeIntervalSince1970)).json")) }
        }
    }
    /// `times`: how many times in this piece; with `total` it is instead the overall count of the signal.
    func hear(_ call: String, mode: String, submode: String? = nil, kHz: Double?, at t: Date, times: Int, total: Bool = false, checked: Bool? = nil, grid: String? = nil, store: Bool = true) {
        if let i = list.firstIndex(where: { $0.call == call && $0.mode == mode && $0.submode == submode && Self.band($0.kHz) == Self.band(kHz) && t.timeIntervalSince($0.last) < 3600 }) {
            var s = list[i]; s.last = max(s.last, t); s.times = total ? max(s.times, times) : s.times + times; s.kHz = kHz ?? s.kHz; s.checked = checked ?? s.checked; s.grid = grid ?? s.grid
            if s != list[i] { let grew = s.times != list[i].times; list[i] = s; if grew, store { save() } }
        } else { list.append(Station(call: call, mode: mode, submode: submode, kHz: kHz, first: t, last: t, times: times, checked: checked, grid: grid)); if store { save() } }
    }
    /// How many times it was heard in the last hour.
    func times(_ call: String, mode: String, kHz: Double?) -> Int {
        list.last { $0.call == call && $0.mode == mode && Self.band($0.kHz) == Self.band(kHz) && -$0.last.timeIntervalSinceNow < 3600 }?.times ?? 0
    }
    func setLogged(_ s: Station, _ v: Bool) { if let i = list.firstIndex(where: { $0.id == s.id }) { list[i].logged = v; save() } }
    func rename(_ s: Station, _ call: String) {
        let c = call.uppercased().filter { !$0.isWhitespace }
        if !c.isEmpty, let i = list.firstIndex(where: { $0.id == s.id }) { list[i].call = c; list[i].times = max(2, list[i].times); save() }
    }
    func remove(_ s: Station) { list.removeAll { $0.id == s.id }; save() }
    func clear() { list = []; save() }
    func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(list).write(to: file, options: .atomic); problem = nil
        } catch { problem = tr(.stationsNotSaved, error.localizedDescription) }
    }

    static func band(_ kHz: Double?) -> String? {
        kHz.flatMap { Rules.band(Int(($0 * 1000).rounded())) }
    }
    /// Most recent at the top, filtered by the search box.
    var shown: [Station] {
        let w = find.uppercased().split(separator: " ")
        return list.filter { s in let t = [s.call, s.submode ?? s.mode, s.grid, SpokenCalls.country(s.call).map(core)].compactMap { $0 }.joined(separator: " ").uppercased(); return w.allSatisfy { t.contains($0) } }
            .sorted { $0.last > $1.last }
    }
    /// ADIF format, read by all logging programs.
    func adif() -> String {
        let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.timeZone = TimeZone(identifier: "UTC")
        func f(_ n: String, _ v: String?) -> String { v.map { "<\(n):\($0.utf8.count)>\($0) " } ?? "" }
        func t(_ x: Date, _ p: String) -> String { d.dateFormat = p; return d.string(from: x) }
        // station data from the setup, only if well formed; ADIF wants plain letters
        let p = Prefs.shared
        func plain(_ s: String) -> String? { let a = s.folding(options: .diacriticInsensitive, locale: nil).filter { $0.isASCII && $0 != "<" }.trimmingCharacters(in: .whitespaces); return a.isEmpty ? nil : a }
        let mine = f("STATION_CALLSIGN", p.goodCall) + f("MY_GRIDSQUARE", p.goodGrid) + f("MY_RIG", plain(p.rig)) + f("MY_ANTENNA", plain(p.antenna))
        return "SDRosetta\n<ADIF_VER:5>3.1.4 <PROGRAMID:9>SDRosetta <EOH>\n" + list.filter(\.logged).map { s in
            f("CALL", s.call) + f("QSO_DATE", t(s.first, "yyyyMMdd")) + f("TIME_ON", t(s.first, "HHmmss")) + f("QSO_DATE_OFF", t(s.last, "yyyyMMdd")) + f("TIME_OFF", t(s.last, "HHmmss"))
                + f("BAND", Self.band(s.kHz)) + f("FREQ", s.kHz.map { String(format: "%.5f", $0 / 1000) }) + f("MODE", s.mode) + f("SUBMODE", s.submode) + f("GRIDSQUARE", s.grid) + mine + "<EOR>\n"
        }.joined()
    }
    func export() {
        let p = NSSavePanel(); p.nameFieldStringValue = "Log.adi"; p.message = tr(.onlyTicked)
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try adif().write(to: u, atomically: true, encoding: .utf8); problem = nil } catch { problem = error.localizedDescription }
    }
}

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
                    .listStyle(.inset).scrollContentBackground(.hidden)
                    .onKeyPress(.space) { guard let s = current else { return .ignored }; book.setLogged(s, !s.logged); return .handled }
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
