import SwiftUI
import Combine
import ModeCore
import SpotCore

/// Collega l'ascolto al motore di invio. Tutto spento finché l'utente non lo accende.
final class SpotLink: ObservableObject {
    @Published private(set) var status = SpotStatus()
    private let sender: SpotSender
    private var watch: AnyCancellable?

    init() {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        // solo l'app vera parla con i siti: le copie di prova parlano con questo Mac
        let real = Bundle.main.bundleIdentifier == "local.modefinder"
        let env = real ? SpotEnvironment.live : SpotEnvironment(host: "127.0.0.1", port: 14739, wsprnet: URL(string: "http://127.0.0.1:14740/post/")!, test: true)
        sender = SpotSender(environment: env, software: "SDRosetta \(v)")
        sender.onStatus = { [weak self] s in DispatchQueue.main.async { self?.status = s } }
        configure()
        // si aspetta che l'utente abbia finito di scrivere
        watch = Prefs.shared.objectWillChange.debounce(for: .seconds(2), scheduler: DispatchQueue.main).sink { [weak self] _ in self?.configure() }
    }
    private func configure() {
        let p = Prefs.shared
        sender.configure(SpotSettings(pskReporter: p.spotOn && p.spotPsk, wsprnet: p.spotOn && p.spotWspr, call: p.goodCall ?? "", grid: p.goodGrid ?? "", antenna: p.antenna))
    }

    /// `times`: letture uguali, per i modi senza CRC. `tune`: sintonia; senza, la frequenza non si sa e non si invia.
    func hear(_ r: FtRow, tune: KiwiTune?, remote: Bool, times: Int) {
        guard Prefs.shared.spotOn, r.checked, let c = r.from, let tune, let k = tune.radio(r.freq) else { return }
        let hz = Int((k * 1000).rounded()), o: Spot.Origin = remote ? .remote : .own, coded = r.text.contains("<\(c)>")
        if r.mode == "WSPR" {
            // senza CRC una lettura falsa è possibile: si aspetta la seconda uguale
            // un inizio lontano dal turno vuol dire orologio sbagliato, e quindi ora sbagliata
            guard let snr = r.snr, let p = r.power, abs(r.dt) < 5 else { return }
            sender.hear(WsprSpot(call: c, grid: r.grid, dBm: p, hz: hz, dialHz: Int((tune.kHz * 1000).rounded()), snr: snr, dt: r.dt, drift: 0, time: r.at, reliable: times >= 2 && !coded, origin: o))
        } else if r.mode == "FT8" || r.mode == "FT4" {
            if let s = Spot.ft(mode: r.mode, text: r.text, from: c, grid: r.grid, hz: hz, snr: r.snr ?? 0, time: r.at, origin: o) { sender.hear(s) }
        } else {
            // FST4W è un radiofaro e a WSPRnet va in un altro formato: per ora non si invia
            let crc = ["JS8", "FST4", "Q65"].first { r.mode == $0 || r.mode.hasPrefix($0 + "-") || r.mode.hasPrefix($0 + " ") }
            guard crc != nil || ["JT65", "JT9", "JT4"].contains(r.mode) else { return }
            sender.hear(Spot(call: c, grid: r.grid, hz: hz, mode: crc ?? r.mode, snr: r.snr, time: r.at, proof: coded ? .hashed : crc != nil ? .crc : .repeated(times), origin: o))
        }
    }
    /// CW, RTTY e PSK: nominativo ripetuto nel testo dello stesso segnale.
    func hear(_ call: String, mode: String, kHz: Double?, snr: Double, at: Date, times: Int, remote: Bool) {
        guard Prefs.shared.spotOn, let kHz, mode == "CW" || mode == "RTTY" || mode.hasPrefix("PSK") else { return }
        sender.hear(Spot(call: call, hz: Int((kHz * 1000).rounded()), mode: mode, snr: snr.isFinite ? Int(snr.rounded()) : nil, time: at, proof: .repeated(times), origin: remote ? .remote : .own))
    }
}

/// Che cosa sta facendo l'invio, nella scheda delle Impostazioni.
struct SpotState: View {
    @ObservedObject var link: SpotLink
    @ObservedObject var dial: DialModel
    @ObservedObject var model: Model
    var body: some View {
        if link.status.pskReporter.active || link.status.wsprnet.active {
            Section(tr(.spotState)) {
                if model.onKiwi { Label(tr(.spotKiwi), systemImage: "info.circle") }
                else if dial.tune == nil { Label(tr(.spotNoDial), systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.warn) }
                if link.status.pskReporter.active { site("PSK Reporter", link.status.pskReporter) }
                if link.status.wsprnet.active { site("WSPRnet", link.status.wsprnet) }
            }
        }
    }
    private func site(_ n: String, _ s: SpotStatus.Site) -> some View {
        LabeledContent(n) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(tr(.spotCount, s.sent, s.waiting)).monospacedDigit()
                if let p = s.problem { Text(core(p)).font(.callout).foregroundStyle(Color.warn) }
            }
        }
    }
}
