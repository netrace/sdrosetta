import Foundation
import Observing
import ModeCore
import SpotCore

/// A radio amateur heard on a band in a certain mode.
package struct Station: Identifiable, Codable, Equatable {
    package var id = UUID()
    package var call: String, mode: String, submode: String?
    package var kHz: Double?, first: Date, last: Date, times: Int
    package var logged = false                // the user says they made contact with them
    package var checked: Bool?, grid: String? // optional: lists saved earlier do not have them. `checked`: received with CRC
    package var sure: Bool { times >= 2 || checked == true }
}

/// Callsign list: it stays on disk until it is emptied.
package final class StationBook: ObservableObject {
    @Published package private(set) var list: [Station] = []
    @Published package var problem: String?
    @Published package var editing: Station?     // state of the small windows
    @Published package var text = ""
    @Published package var asking = false
    @Published package var picked: UUID?         // row chosen with mouse or keyboard
    @Published package var find = ""
    @Published package var removing: Station?
    private let file: URL
    package init(folder: URL) {
        file = folder.appendingPathComponent("Nominativi.json")
        if let d = try? Data(contentsOf: file) {
            if let l = try? JSONDecoder().decode([Station].self, from: d) { list = l }
            else { try? FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("Nominativi illeggibili \(Int(Date().timeIntervalSince1970)).json")) }
        }
    }
    /// `times`: how many times in this piece; with `total` it is instead the overall count of the signal.
    package func hear(_ call: String, mode: String, submode: String? = nil, kHz: Double?, at t: Date, times: Int, total: Bool = false, checked: Bool? = nil, grid: String? = nil, store: Bool = true) {
        if let i = list.firstIndex(where: { $0.call == call && $0.mode == mode && $0.submode == submode && Self.band($0.kHz) == Self.band(kHz) && t.timeIntervalSince($0.last) < 3600 }) {
            var s = list[i]; s.last = max(s.last, t); s.times = total ? max(s.times, times) : s.times + times; s.kHz = kHz ?? s.kHz; s.checked = checked ?? s.checked; s.grid = grid ?? s.grid
            if s != list[i] { let grew = s.times != list[i].times; list[i] = s; if grew, store { save() } }
        } else { list.append(Station(call: call, mode: mode, submode: submode, kHz: kHz, first: t, last: t, times: times, checked: checked, grid: grid)); if store { save() } }
    }
    /// How many times it was heard in the last hour.
    package func times(_ call: String, mode: String, kHz: Double?) -> Int {
        list.last { $0.call == call && $0.mode == mode && Self.band($0.kHz) == Self.band(kHz) && -$0.last.timeIntervalSinceNow < 3600 }?.times ?? 0
    }
    package func setLogged(_ s: Station, _ v: Bool) { if let i = list.firstIndex(where: { $0.id == s.id }) { list[i].logged = v; save() } }
    package func rename(_ s: Station, _ call: String) {
        let c = call.uppercased().filter { !$0.isWhitespace }
        if !c.isEmpty, let i = list.firstIndex(where: { $0.id == s.id }) { list[i].call = c; list[i].times = max(2, list[i].times); save() }
    }
    package func remove(_ s: Station) { list.removeAll { $0.id == s.id }; save() }
    package func clear() { list = []; save() }
    package func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(list).write(to: file, options: .atomic); problem = nil
        } catch { problem = tr(.stationsNotSaved, error.localizedDescription) }
    }

    package static func band(_ kHz: Double?) -> String? {
        kHz.flatMap { Rules.band(Int(($0 * 1000).rounded())) }
    }
    /// Most recent at the top, filtered by the search box.
    package var shown: [Station] {
        let w = find.uppercased().split(separator: " ")
        return list.filter { s in let t = [s.call, s.submode ?? s.mode, s.grid, SpokenCalls.country(s.call).map(core)].compactMap { $0 }.joined(separator: " ").uppercased(); return w.allSatisfy { t.contains($0) } }
            .sorted { $0.last > $1.last }
    }
    /// ADIF format, read by all logging programs.
    package func adif() -> String {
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
    package func export() {
        guard let u = Machine.host.save(.adif, name: "Log.adi", note: tr(.onlyTicked)) else { return }
        do { try adif().write(to: u, atomically: true, encoding: .utf8); problem = nil } catch { problem = error.localizedDescription }
    }
}
