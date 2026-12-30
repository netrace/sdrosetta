import Foundation
import Observing
import ModeCore

/// Setup choices. Each value is saved as soon as it changes, with the key written next to it.
package final class Prefs: ObservableObject {
    package static let shared = Prefs()
    package enum Look: String, CaseIterable, Identifiable { case auto, light, dark; package var id: String { rawValue } }
    private static let d = UserDefaults.standard
    private func put(_ v: Any, _ k: String) { Self.d.set(v, forKey: k) }

    // station: what the user typed stays, even half done; whoever uses it checks it
    @Published package var call: String { didSet { put(call, "stationCall") } }
    @Published package var grid: String { didSet { put(grid, "stationGrid") } }
    @Published package var rig: String { didSet { put(rig, "stationRig") } }
    @Published package var antenna: String { didSet { put(antenna, "stationAntenna") } }
    // callsign reporting: off by default
    @Published package var spotOn: Bool { didSet { put(spotOn, "spotOn") } }
    @Published package var spotPsk: Bool { didSet { put(spotPsk, "spotPskReporter") } }
    @Published package var spotWspr: Bool { didSet { put(spotWspr, "spotWsprnet") } }
    // appearance
    @Published package var language: Lang { didSet { put(language.rawValue, "language"); useLanguage() } }
    @Published package var look: Look { didSet { put(look.rawValue, "appearance"); useLook() } }
    @Published package var clipsMax: Int { didSet { put(clipsMax, "clipsMaxMB") } }
    // window layout
    @Published package var fallHeight: Double { didSet { put(fallHeight, "paneWaterfall") } }
    @Published package var sideWidth: Double { didSet { put(sideWidth, "paneSidebar") } }
    @Published package var bookWidth: Double { didSet { put(bookWidth, "paneStations") } }
    @Published package var showBook: Bool { didSet { put(showBook, "showStations") } }

    private init() {
        let d = Self.d
        func s(_ k: String) -> String { d.string(forKey: k) ?? "" }
        func n(_ k: String, _ v: Double) -> Double { d.object(forKey: k) as? Double ?? v }
        call = s("stationCall"); grid = s("stationGrid"); rig = s("stationRig"); antenna = s("stationAntenna")
        spotOn = d.bool(forKey: "spotOn"); spotPsk = d.bool(forKey: "spotPskReporter"); spotWspr = d.bool(forKey: "spotWsprnet")
        language = Lang(rawValue: s("language")) ?? .it; look = Look(rawValue: s("appearance")) ?? .auto
        clipsMax = d.object(forKey: "clipsMaxMB") as? Int ?? 500
        fallHeight = n("paneWaterfall", 200); sideWidth = n("paneSidebar", 210); bookWidth = n("paneStations", 270)
        showBook = d.object(forKey: "showStations") as? Bool ?? true
        useLanguage()
    }
    /// macOS menus and panels follow the language from the next launch.
    private func useLanguage() { Lang.now = language; put([language.rawValue], "AppleLanguages") }
    package func useLook() { Machine.host.dress(look) }

    package var callCheck: Check { Check.call(Check.tidyCall(call)) }
    package var gridCheck: Check { Check.grid(Check.tidyGrid(grid)) }
    /// Callsign and locator only if well formed.
    package var goodCall: String? { callCheck == .good ? Check.tidyCall(call) : nil }
    package var goodGrid: String? { gridCheck == .good ? Check.tidyGrid(grid) : nil }
}

/// Result of the check while typing: `partial` = fine so far, but not finished.
package enum Check: Equatable {
    case empty, partial, good, bad

    package static func call(_ s: String) -> Check {
        if s.isEmpty { return .empty }
        let p = s.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard s.count <= 16, p.count <= 3, p.allSatisfy({ fits($0, "^[A-Z0-9]{0,10}$") }) else { return .bad }
        if p.allSatisfy({ !$0.isEmpty }), p.contains(where: { fits($0, "^(3DA|[0-9]?[A-Z]{1,2}|[A-Z][0-9])[0-9]{1,4}[A-Z]{1,6}$") }) { return .good }
        // the beginning of a possible callsign: prefix, then the zone digit, then the letters
        return fits(p.last!, "^(3DA?|[0-9]?[A-Z]{0,2}|[A-Z][0-9])[0-9]{0,4}[A-Z]{0,6}$") ? .partial : .bad
    }
    package static func grid(_ s: String) -> Check {
        if s.isEmpty { return .empty }
        let ranges: [ClosedRange<Character>] = ["A"..."R", "A"..."R", "0"..."9", "0"..."9", "A"..."X", "A"..."X", "0"..."9", "0"..."9"]
        let c = Array(s.uppercased())
        guard c.count <= ranges.count, zip(c, ranges).allSatisfy({ $1.contains($0) }) else { return .bad }
        return c.count >= 4 && c.count % 2 == 0 ? .good : .partial
    }
    private static func fits(_ s: String, _ r: String) -> Bool { s.range(of: r, options: .regularExpression) != nil }
    package static func tidyCall(_ s: String) -> String { s.uppercased().filter { !$0.isWhitespace } }
    /// JN45ab: first two letters in capitals, second two in lower case.
    package static func tidyGrid(_ s: String) -> String {
        String(s.uppercased().filter { !$0.isWhitespace }.enumerated().map { i, c in i == 4 || i == 5 ? Character(c.lowercased()) : c })
    }
}

/// Distances between locators.
package enum Locator {
    /// Centre of the square: latitude and longitude in degrees.
    package static func center(_ g: String) -> (lat: Double, lon: Double)? {
        guard Check.grid(g) == .good else { return nil }
        let v = g.uppercased().unicodeScalars.map { Double($0.value) }, a = 65.0, z = 48.0
        var lon = (v[0] - a) * 20 + (v[2] - z) * 2 - 180, lat = (v[1] - a) * 10 + (v[3] - z) - 90
        if v.count >= 6 { lon += (v[4] - a) / 12 + 1 / 24; lat += (v[5] - a) / 24 + 1 / 48 } else { lon += 1; lat += 0.5 }
        return (lat, lon)
    }
    package static func km(_ a: String, _ b: String) -> Int? {
        guard let p = center(a), let q = center(b) else { return nil }
        let r = Double.pi / 180, u = sin((q.lat - p.lat) * r / 2), w = sin((q.lon - p.lon) * r / 2)
        let h = u * u + cos(p.lat * r) * cos(q.lat * r) * w * w
        return Int((2 * 6371 * asin(min(1, h.squareRoot()))).rounded())
    }
}
