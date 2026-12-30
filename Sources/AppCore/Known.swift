import Foundation
import Observing
import ModeCore

/// One service or station with all its frequencies.
package struct KnownRow: Identifiable {
    package let id: String, group: KnownFrequency.Group, title: String, place: String, mode: KiwiMode
    /// Everything that can be searched, in lower case.
    package let text: String
    package var list: [KnownFrequency]
}
/// Search and group chosen in the known frequencies window.
package final class KnownModel: ObservableObject {
    package init() {}
    @Published package var search = "" { didSet { refresh() } }
    @Published package var group: KnownFrequency.Group? { didSet { refresh() } }
    /// Hides whoever, according to the schedules, is not transmitting at this hour.
    @Published package var nowOnly = false { didSet { refresh() } }
    /// Rows opened to show all their frequencies.
    @Published package var open = Set<String>()
    @Published package private(set) var shown: [(KnownFrequency.Group, [KnownRow])] = []
    /// Frequencies whose schedule says "off the air now".
    package private(set) var silent = Set<String>()
    private var rows: [KnownRow] = [], lang: Lang?

    /// Ours first, in the order of the table; then the published ones, by name.
    private func build() {
        guard lang != Lang.now else { return }
        lang = Lang.now
        var at: [String: Int] = [:], own: [KnownRow] = [], other: [KnownRow] = []
        for f in KnownFrequency.all {
            let mine = f.country.isEmpty && f.group != .broadcast && f.group != .odd
            let key = "\(f.group.rawValue)|\(f.country)|\(f.name)|\(f.mode.rawValue)"
            if let i = at[key] { if mine { own[i].list.append(f) } else { other[i].list.append(f) }; continue }
            let place = f.country.isEmpty ? "" : Lang.now.locale.localizedString(forRegionCode: f.country) ?? f.country
            let name = mine ? core(f.name) : f.name
            let title = name.isEmpty ? place : name, second = name.isEmpty ? "" : place
            let text = "\(title) \(second) \(f.name) \(core(f.group.rawValue)) \(f.mode.rawValue)".lowercased()
            let r = KnownRow(id: key, group: f.group, title: title, place: second, mode: f.mode, text: text, list: [f])
            if mine { at[key] = own.count; own.append(r) } else { at[key] = other.count; other.append(r) }
        }
        other.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        rows = own + other
        for i in rows.indices { rows[i].list.sort { $0.kHz < $1.kHz } }
    }
    /// Every word must be in the name, country, group or mode of the row, or belong to the single frequency: its label, or how its number begins.
    package func refresh() {
        build()
        let now = Date(), words = search.lowercased().replacingOccurrences(of: ",", with: ".").split(separator: " ").map(String.init)
        silent = Set(KnownFrequency.all.filter { $0.onAir(now) == false }.map(\.id))
        var found: [KnownFrequency.Group: [KnownRow]] = [:]
        for var r in rows where group == nil || group == r.group {
            let left = words.filter { !r.text.contains($0) }
            if !left.isEmpty || nowOnly {
                r.list = r.list.filter { f in
                    if nowOnly && silent.contains(f.id) { return false }
                    return left.allSatisfy { knownNumber(f.kHz).hasPrefix($0) || knownNumber(f.dial).hasPrefix($0) || knownLabel(f).lowercased().contains($0) }
                }
            }
            if !r.list.isEmpty { found[r.group, default: []].append(r) }
        }
        shown = KnownFrequency.Group.allCases.compactMap { g in found[g].map { (g, $0) } }
    }
}
/// Ours are translated; identifiers and names of the aeronautical beacons are not.
package func knownLabel(_ f: KnownFrequency) -> String { f.country.isEmpty ? core(f.label) : f.label }
/// 7074, 7047.5: always with the dot, to compare it with what is typed.
package func knownNumber(_ k: Double) -> String { k == k.rounded() ? String(Int(k)) : "\(k)" }
