import SwiftUI
import ModeCore

/// Scelte del setup. Ogni valore si salva appena cambia, con la chiave scritta accanto.
final class Prefs: ObservableObject {
    static let shared = Prefs()
    enum Look: String, CaseIterable, Identifiable { case auto, light, dark; var id: String { rawValue } }
    private static let d = UserDefaults.standard
    private func put(_ v: Any, _ k: String) { Self.d.set(v, forKey: k) }

    // stazione: resta ciò che l'utente ha scritto, anche a metà; chi lo usa lo controlla
    @Published var call: String { didSet { put(call, "stationCall") } }
    @Published var grid: String { didSet { put(grid, "stationGrid") } }
    @Published var rig: String { didSet { put(rig, "stationRig") } }
    @Published var antenna: String { didSet { put(antenna, "stationAntenna") } }
    // invio dei nominativi: spento di partenza
    @Published var spotOn: Bool { didSet { put(spotOn, "spotOn") } }
    @Published var spotPsk: Bool { didSet { put(spotPsk, "spotPskReporter") } }
    @Published var spotWspr: Bool { didSet { put(spotWspr, "spotWsprnet") } }
    // aspetto
    @Published var language: Lang { didSet { put(language.rawValue, "language"); useLanguage() } }
    @Published var look: Look { didSet { put(look.rawValue, "appearance"); useLook() } }
    @Published var clipsMax: Int { didSet { put(clipsMax, "clipsMaxMB") } }
    // disposizione della finestra
    @Published var fallHeight: Double { didSet { put(fallHeight, "paneWaterfall") } }
    @Published var sideWidth: Double { didSet { put(sideWidth, "paneSidebar") } }
    @Published var bookWidth: Double { didSet { put(bookWidth, "paneStations") } }
    @Published var showBook: Bool { didSet { put(showBook, "showStations") } }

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
    /// I menu e i pannelli di macOS seguono la lingua dal prossimo avvio.
    private func useLanguage() { Lang.now = language; put([language.rawValue], "AppleLanguages") }
    func useLook() {
        NSApp?.appearance = switch look { case .auto: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) }
    }

    var callCheck: Check { Check.call(Check.tidyCall(call)) }
    var gridCheck: Check { Check.grid(Check.tidyGrid(grid)) }
    /// Nominativo e locatore solo se scritti bene.
    var goodCall: String? { callCheck == .good ? Check.tidyCall(call) : nil }
    var goodGrid: String? { gridCheck == .good ? Check.tidyGrid(grid) : nil }
}

/// Esito del controllo mentre si scrive: `partial` = fin qui va bene, ma non è finito.
enum Check: Equatable {
    case empty, partial, good, bad

    static func call(_ s: String) -> Check {
        if s.isEmpty { return .empty }
        let p = s.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard s.count <= 16, p.count <= 3, p.allSatisfy({ fits($0, "^[A-Z0-9]{0,10}$") }) else { return .bad }
        if p.allSatisfy({ !$0.isEmpty }), p.contains(where: { fits($0, "^(3DA|[0-9]?[A-Z]{1,2}|[A-Z][0-9])[0-9]{1,4}[A-Z]{1,6}$") }) { return .good }
        // l'inizio di un nominativo possibile: prefisso, poi la cifra di zona, poi le lettere
        return fits(p.last!, "^(3DA?|[0-9]?[A-Z]{0,2}|[A-Z][0-9])[0-9]{0,4}[A-Z]{0,6}$") ? .partial : .bad
    }
    static func grid(_ s: String) -> Check {
        if s.isEmpty { return .empty }
        let ranges: [ClosedRange<Character>] = ["A"..."R", "A"..."R", "0"..."9", "0"..."9", "A"..."X", "A"..."X", "0"..."9", "0"..."9"]
        let c = Array(s.uppercased())
        guard c.count <= ranges.count, zip(c, ranges).allSatisfy({ $1.contains($0) }) else { return .bad }
        return c.count >= 4 && c.count % 2 == 0 ? .good : .partial
    }
    private static func fits(_ s: String, _ r: String) -> Bool { s.range(of: r, options: .regularExpression) != nil }
    static func tidyCall(_ s: String) -> String { s.uppercased().filter { !$0.isWhitespace } }
    /// JN45ab: maiuscole le prime due lettere, minuscole le seconde.
    static func tidyGrid(_ s: String) -> String {
        String(s.uppercased().filter { !$0.isWhitespace }.enumerated().map { i, c in i == 4 || i == 5 ? Character(c.lowercased()) : c })
    }
}

/// Distanze fra locatori.
enum Locator {
    /// Centro del riquadro: latitudine e longitudine in gradi.
    static func center(_ g: String) -> (lat: Double, lon: Double)? {
        guard Check.grid(g) == .good else { return nil }
        let v = g.uppercased().unicodeScalars.map { Double($0.value) }, a = 65.0, z = 48.0
        var lon = (v[0] - a) * 20 + (v[2] - z) * 2 - 180, lat = (v[1] - a) * 10 + (v[3] - z) - 90
        if v.count >= 6 { lon += (v[4] - a) / 12 + 1 / 24; lat += (v[5] - a) / 24 + 1 / 48 } else { lon += 1; lat += 0.5 }
        return (lat, lon)
    }
    static func km(_ a: String, _ b: String) -> Int? {
        guard let p = center(a), let q = center(b) else { return nil }
        let r = Double.pi / 180, u = sin((q.lat - p.lat) * r / 2), w = sin((q.lon - p.lon) * r / 2)
        let h = u * u + cos(p.lat * r) * cos(q.lat * r) * w * w
        return Int((2 * 6371 * asin(min(1, h.squareRoot()))).rounded())
    }
}

/// Colori leggibili sia sul chiaro sia sullo scuro.
extension Color {
    private static func pair(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
    static let good = pair(NSColor(srgbRed: 0.05, green: 0.45, blue: 0.16, alpha: 1), NSColor(srgbRed: 0.35, green: 0.85, blue: 0.45, alpha: 1))
    static let warn = pair(NSColor(srgbRed: 0.66, green: 0.33, blue: 0, alpha: 1), NSColor(srgbRed: 1, green: 0.67, blue: 0.25, alpha: 1))
}
