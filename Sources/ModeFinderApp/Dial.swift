import SwiftUI
import ModeCore

/// Frequenza della radio collegata alla scheda audio: il Mac non può leggerla, la scrive l'utente.
/// Vale fino alla chiusura dell'app: una frequenza vecchia farebbe sbagliare log e segnalazioni.
final class DialModel: ObservableObject {
    @Published var open = false
    @Published var text = ""
    @Published var bad = false
    @Published var mode: KiwiMode { didSet { UserDefaults.standard.set(mode.rawValue, forKey: "dialMode"); if mode != oldValue, tune != nil { commit() } } }
    @Published private(set) var tune: KiwiTune?
    var changed: ((KiwiTune?) -> Void)?
    static let modes: [KiwiMode] = [.usb, .lsb, .cw]
    static let presets: [(String, [Double])] = [("FT8", [3573, 7074, 10136, 14074, 18100, 21074, 24915, 28074, 50313, 144174]), ("FT4", [3575, 7047.5, 10140, 14080, 21140, 28180]), ("WSPR", [3568.6, 7038.6, 10138.7, 14095.6, 21094.6, 28124.6]), ("JS8", [3578, 7078, 10130, 14078, 21078, 28078])]
    init() { mode = Self.modes.first { $0.rawValue == UserDefaults.standard.string(forKey: "dialMode") } ?? .usb }

    /// 7074, 14.074,50, 14,074 o 144.174: sotto 100, e dove cadono i 2 metri e i 70 cm, sono MHz.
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
        bad = false; var t = KiwiTune(); t.kHz = k; t.mode = mode; set(t)
    }
    func pick(_ k: Double) { text = num(k, k == k.rounded() ? 0 : 1); if mode != .usb { tune = nil; mode = .usb }; commit(); open = false }
    private func set(_ t: KiwiTune?) { guard t != tune else { return }; tune = t; changed?(t) }
}

struct DialPanel: View {
    @ObservedObject var dial: DialModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tr(.dialTitle)).font(.headline)
            HStack {
                TextField(tr(.frequency), text: $dial.text, prompt: Text(verbatim: "14074")).textFieldStyle(.roundedBorder).frame(width: 110).onSubmit { dial.commit(); if !dial.bad { dial.open = false } }
                Text(verbatim: "kHz").foregroundStyle(.secondary)
                Picker(tr(.mode), selection: $dial.mode) { ForEach(DialModel.modes, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden()
            }
            if dial.bad { Text(tr(.dialBad)).font(.callout).foregroundStyle(Color.warn) }
            HStack {
                ForEach(DialModel.presets, id: \.0) { n, l in
                    Menu(n) { ForEach(l, id: \.self) { k in Button(num(k, 1) + " kHz") { dial.pick(k) } } }.fixedSize()
                }
            }
            Text(tr(.dialNote)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack { Spacer(); Button(tr(.dialUse)) { dial.commit(); if !dial.bad { dial.open = false } }.keyboardShortcut(.defaultAction) }
        }.padding(16).frame(width: 340)
    }
}
