import SwiftUI
import Combine
import ModeCore
import SpotCore

/// Connects listening to the reporting engine. Everything is off until the user turns it on.
final class SpotLink: ObservableObject {
    @Published private(set) var status = SpotStatus()
    private let sender: SpotSender
    private var watch: AnyCancellable?

    init() {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        // only the real app talks to the sites: test copies talk to this Mac
        let real = Bundle.main.bundleIdentifier == "local.modefinder"
        let env = real ? SpotEnvironment.live : SpotEnvironment(host: "127.0.0.1", port: 14739, wsprnet: URL(string: "http://127.0.0.1:14740/post/")!, test: true)
        sender = SpotSender(environment: env, software: "SDRosetta \(v)")
        sender.onStatus = { [weak self] s in DispatchQueue.main.async { self?.status = s } }
        configure()
        // wait until the user has finished typing
        watch = Prefs.shared.objectWillChange.debounce(for: .seconds(2), scheduler: DispatchQueue.main).sink { [weak self] _ in self?.configure() }
    }
    private func configure() {
        let p = Prefs.shared
        sender.configure(SpotSettings(pskReporter: p.spotOn && p.spotPsk, wsprnet: p.spotOn && p.spotWspr, call: p.goodCall ?? "", grid: p.goodGrid ?? "", antenna: p.antenna))
    }

    /// `times`: identical readings, for modes without a CRC. `tune`: tuning; without it, the frequency is unknown and nothing is sent.
    func hear(_ r: FtRow, tune: KiwiTune?, remote: Bool, times: Int) {
        guard Prefs.shared.spotOn, r.checked, let c = r.from, let tune, let k = tune.radio(r.freq) else { return }
        let hz = Int((k * 1000).rounded()), o: Spot.Origin = remote ? .remote : .own, coded = r.text.contains("<\(c)>")
        if r.mode == "WSPR" {
            // without a CRC a false reading is possible: wait for a second identical one
            // a start far from the slot means a wrong clock, and therefore a wrong time
            guard let snr = r.snr, let p = r.power, abs(r.dt) < 5 else { return }
            sender.hear(WsprSpot(call: c, grid: r.grid, dBm: p, hz: hz, dialHz: Int((tune.kHz * 1000).rounded()), snr: snr, dt: r.dt, drift: 0, time: r.at, reliable: times >= 2 && !coded, origin: o))
        } else if r.mode == "FT8" || r.mode == "FT4" {
            if let s = Spot.ft(mode: r.mode, text: r.text, from: c, grid: r.grid, hz: hz, snr: r.snr ?? 0, time: r.at, origin: o) { sender.hear(s) }
        } else {
            // FST4W is a beacon and goes to WSPRnet in another format: for now it is not sent
            let crc = ["JS8", "FST4", "Q65"].first { r.mode == $0 || r.mode.hasPrefix($0 + "-") || r.mode.hasPrefix($0 + " ") }
            guard crc != nil || ["JT65", "JT9", "JT4"].contains(r.mode) else { return }
            sender.hear(Spot(call: c, grid: r.grid, hz: hz, mode: crc ?? r.mode, snr: r.snr, time: r.at, proof: coded ? .hashed : crc != nil ? .crc : .repeated(times), origin: o))
        }
    }
    /// CW, RTTY and PSK: callsign repeated in the text of the same signal.
    func hear(_ call: String, mode: String, kHz: Double?, snr: Double, at: Date, times: Int, remote: Bool) {
        guard Prefs.shared.spotOn, let kHz, mode == "CW" || mode == "RTTY" || mode.hasPrefix("PSK") else { return }
        sender.hear(Spot(call: call, hz: Int((kHz * 1000).rounded()), mode: mode, snr: snr.isFinite ? Int(snr.rounded()) : nil, time: at, proof: .repeated(times), origin: remote ? .remote : .own))
    }
}

/// What the reporting is doing, in the Settings tab.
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
