import SwiftUI
import ModeCore

/// Un radioamatore sentito su una banda in un certo modo.
struct Station: Identifiable, Codable, Equatable {
    var id = UUID()
    var call: String, mode: String, submode: String?
    var kHz: Double?, first: Date, last: Date, times: Int
    var logged = false                // l'utente dice di averci fatto collegamento
    var checked: Bool?, grid: String? // facoltativi: gli elenchi salvati prima non li hanno. `checked`: ricevuto con CRC
    var sure: Bool { times >= 2 || checked == true }
}

/// Elenco dei nominativi: resta su disco finché non lo si svuota.
final class StationBook: ObservableObject {
    @Published private(set) var list: [Station] = []
    @Published var problem: String?
    @Published var editing: Station?     // stato delle finestrelle
    @Published var text = ""
    @Published var asking = false
    private let file: URL
    init(folder: URL) {
        file = folder.appendingPathComponent("Nominativi.json")
        if let d = try? Data(contentsOf: file) {
            if let l = try? JSONDecoder().decode([Station].self, from: d) { list = l }
            else { try? FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("Nominativi illeggibili \(Int(Date().timeIntervalSince1970)).json")) }
        }
    }
    /// `times`: quante volte in questo pezzo; con `total` è invece il conto complessivo del segnale.
    func hear(_ call: String, mode: String, submode: String? = nil, kHz: Double?, at t: Date, times: Int, total: Bool = false, checked: Bool? = nil, grid: String? = nil, store: Bool = true) {
        if let i = list.firstIndex(where: { $0.call == call && $0.mode == mode && Self.band($0.kHz) == Self.band(kHz) && t.timeIntervalSince($0.last) < 3600 }) {
            var s = list[i]; s.last = max(s.last, t); s.times = total ? max(s.times, times) : s.times + times; s.kHz = kHz ?? s.kHz; s.checked = checked ?? s.checked; s.grid = grid ?? s.grid
            if s != list[i] { let grew = s.times != list[i].times; list[i] = s; if grew, store { save() } }
        } else { list.append(Station(call: call, mode: mode, submode: submode, kHz: kHz, first: t, last: t, times: times, checked: checked, grid: grid)); if store { save() } }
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
        } catch { problem = "Non riesco a salvare i nominativi: \(error.localizedDescription)" }
    }

    static func band(_ kHz: Double?) -> String? {
        guard let k = kHz else { return nil }
        for (a, b, n) in [(1800.0, 2000.0, "160m"), (3500, 4000, "80m"), (5250, 5450, "60m"), (7000, 7300, "40m"), (10100, 10150, "30m"), (14000, 14350, "20m"), (18068, 18168, "17m"), (21000, 21450, "15m"), (24890, 24990, "12m"), (28000, 29700, "10m")] where k >= a && k <= b { return n }
        return nil
    }
    /// Formato ADIF, letto da tutti i programmi di log.
    func adif() -> String {
        let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.timeZone = TimeZone(identifier: "UTC")
        func f(_ n: String, _ v: String?) -> String { v.map { "<\(n):\($0.utf8.count)>\($0) " } ?? "" }
        func t(_ x: Date, _ p: String) -> String { d.dateFormat = p; return d.string(from: x) }
        return "Mode Finder\n<ADIF_VER:5>3.1.4 <PROGRAMID:11>Mode Finder <EOH>\n" + list.filter(\.logged).map { s in
            f("CALL", s.call) + f("QSO_DATE", t(s.first, "yyyyMMdd")) + f("TIME_ON", t(s.first, "HHmmss")) + f("QSO_DATE_OFF", t(s.last, "yyyyMMdd")) + f("TIME_OFF", t(s.last, "HHmmss"))
                + f("BAND", Self.band(s.kHz)) + f("FREQ", s.kHz.map { String(format: "%.5f", $0 / 1000) }) + f("MODE", s.mode) + f("SUBMODE", s.submode) + f("GRIDSQUARE", s.grid) + "<EOR>\n"
        }.joined()
    }
    func export() {
        let p = NSSavePanel(); p.nameFieldStringValue = "Log.adi"; p.message = "Solo i nominativi con la spunta"
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try adif().write(to: u, atomically: true, encoding: .utf8); problem = nil } catch { problem = error.localizedDescription }
    }
}

struct StationPanel: View {
    @ObservedObject var book: StationBook
    private static let utc: DateFormatter = { let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "dd/MM HH:mm'z'"; return f }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Nominativi sentiti", systemImage: "person.wave.2").font(.headline)
                Spacer()
                Button("Esporta log…") { book.export() }.disabled(!book.list.contains(where: \.logged)).help("File ADIF con i nominativi che hai spuntato")
                Button { book.asking = true } label: { Image(systemName: "trash") }.help("Svuota l'elenco").accessibilityLabel("Svuota l'elenco dei nominativi").disabled(book.list.isEmpty)
            }
            if let p = book.problem { Text(p).font(.caption).foregroundStyle(.orange) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(book.list.sorted { $0.last > $1.last }) { s in
                        HStack(spacing: 8) {
                            Toggle("Collegato con \(s.call)", isOn: Binding(get: { s.logged }, set: { book.setLogged(s, $0) })).labelsHidden().help("Spunta se ci hai fatto collegamento: va nel log")
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(spacing: 5) {
                                    Text(s.call).font(.system(.body, design: .monospaced).bold()).textSelection(.enabled)
                                    if !s.sure { Text("da verificare").font(.caption2).foregroundStyle(.orange).help("Sentito una volta sola: il trascrittore può aver sbagliato una lettera") }
                                }
                                Text([SpokenCalls.country(s.call), s.grid, s.submode ?? s.mode, s.kHz.map { String(format: "%.1f kHz", $0) }, Self.utc.string(from: s.first)].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Text("\(s.times)×").font(.caption.monospacedDigit()).foregroundStyle(.secondary).help("Quante volte è stato sentito")
                        }.contextMenu {
                            Button("Correggi…") { book.text = s.call; book.editing = s }
                            Button("Togli dall'elenco", role: .destructive) { book.remove(s) }
                        }
                    }
                }
            }
        }
        .alert("Correggi il nominativo", isPresented: Binding(get: { book.editing != nil }, set: { if !$0 { book.editing = nil } })) {
            TextField("Nominativo", text: $book.text)
            Button("Salva") { if let s = book.editing { book.rename(s, book.text) }; book.editing = nil }
            Button("Annulla", role: .cancel) { book.editing = nil }
        }
        .confirmationDialog("Svuotare l'elenco dei nominativi?", isPresented: $book.asking) {
            Button("Svuota", role: .destructive) { book.clear() }
            Button("Annulla", role: .cancel) {}
        } message: { Text("Anche quelli spuntati per il log. Non si può annullare.") }
    }
}
