import SwiftUI
import ModeCore

/// Frequency of the radio connected to the sound card: the Mac cannot read it, the user types it.
/// Valid until the app closes: an old frequency would spoil the log and the reports.
final class DialModel: ObservableObject {
    @Published var text = ""
    @Published var bad = false
    @Published var mode: KiwiMode { didSet { UserDefaults.standard.set(mode.rawValue, forKey: "dialMode"); if mode != oldValue, !following { if let send { send(nil, mode) } else if tune != nil { commit() } } } }
    @Published private(set) var tune: KiwiTune?
    var changed: ((KiwiTune?) -> Void)?
    static let modes: [KiwiMode] = [.usb, .lsb, .cw], all = KiwiMode.allCases
    /// Step of the − and + buttons, with a radio connected by CAT.
    @Published var step: Double = UserDefaults.standard.object(forKey: "dialStep") as? Double ?? 1 { didSet { UserDefaults.standard.set(step, forKey: "dialStep") } }
    /// Set while a radio is connected by CAT: choices go to it, and come back once it has made them.
    var send: ((Double?, KiwiMode?) -> Void)?
    private var following = false, goal: Double?
    static let presets: [(String, [Double])] = [("FT8", [3573, 7074, 10136, 14074, 18100, 21074, 24915, 28074, 50313, 144174]), ("FT4", [3575, 7047.5, 10140, 14080, 21140, 28180]), ("WSPR", [3568.6, 7038.6, 10138.7, 14095.6, 21094.6, 28124.6]), ("JS8", [3578, 7078, 10130, 14078, 21078, 28078])]
    init() { mode = Self.all.first { $0.rawValue == UserDefaults.standard.string(forKey: "dialMode") } ?? .usb }

    /// 7074, 14.074,50, 14,074 or 144.174: below 100, and where 2 metres and 70 cm fall, they are MHz.
    static func parse(_ s: String) -> Double? {
        var t = s.lowercased().replacingOccurrences(of: "khz", with: "").filter { !$0.isWhitespace }
        let mhz = t.hasSuffix("mhz"); if mhz { t = String(t.dropLast(3)) }
        if t.contains(","), t.contains(".") { t = t.replacingOccurrences(of: ".", with: "") }
        guard var v = Double(t.replacingOccurrences(of: ",", with: ".")) else { return nil }
        if mhz || v < 100 || (144...148).contains(v) || (430...450).contains(v) { v *= 1000 }
        return (100...3_000_000).contains(v) ? (v * 1000).rounded() / 1000 : nil
    }
    func commit() {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { bad = false; set(nil); return }
        guard let k = Self.parse(text) else { bad = true; return }
        bad = false; if let send { goal = k; send(k, nil); return }
        var t = KiwiTune(); t.kHz = k; t.mode = mode; set(t)
    }
    func pick(_ k: Double, _ m: KiwiMode = .usb) {
        if let send { goal = k; text = Self.show(k); send(k, m); return }
        text = num(k, k == k.rounded() ? 0 : 1); if mode != m { tune = nil; mode = m }; commit()
    }
    static func show(_ k: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "it_IT"), k) }
    func move(_ d: Double) { guard send != nil, let k = goal ?? tune?.kHz else { return }; goal = max(100, k + d); text = Self.show(goal!); send?(goal, nil) }
    /// What the radio says. A mode without a known sideband (DIG, RTTY…) keeps the user's pick, except RTTY: there the display is not the carrier.
    func follow(_ r: RigReading?) {
        goal = nil; bad = false; following = true; defer { following = false }
        guard let r else { text = ""; set(nil); return }
        let k = Double(r.hz) / 1000; text = Self.show(k); if let m = r.mode { mode = m }
        guard r.mode != nil || !r.name.hasPrefix("RTTY") else { set(nil); return }
        var t = KiwiTune(); t.kHz = k; t.mode = mode; set(t)
    }
    private func set(_ t: KiwiTune?) { guard t != tune else { return }; tune = t; changed?(t) }
}
