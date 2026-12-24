import SwiftUI
import AVFoundation
import ModeCore

/// Fa sentire dalle casse l'audio del KiwiSDR.
final class Monitor {
    private let engine = AVAudioEngine(), node = AVAudioPlayerNode()
    private var format: AVAudioFormat?, queued = 0
    private let lock = NSLock()
    var volume: Float = 0.5 { didSet { engine.mainMixerNode.outputVolume = volume } }
    func play(_ x: [Float], _ rate: Double) {
        if format?.sampleRate != rate || !engine.isRunning {
            stop()
            guard let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
            if node.engine == nil { engine.attach(node) }
            engine.connect(node, to: engine.mainMixerNode, format: f); engine.mainMixerNode.outputVolume = volume
            guard (try? engine.start()) != nil else { return }
            format = f
        }
        lock.lock(); let q = queued; lock.unlock()
        if q > Int(rate) { return }                                  // troppo ritardo: si salta un pezzetto
        guard let b = AVAudioPCMBuffer(pcmFormat: format!, frameCapacity: AVAudioFrameCount(x.count)) else { return }
        b.frameLength = AVAudioFrameCount(x.count); b.floatChannelData![0].update(from: x, count: x.count)
        lock.lock(); queued += x.count; lock.unlock()
        node.scheduleBuffer(b) { [weak self] in guard let self else { return }; lock.lock(); queued -= x.count; lock.unlock() }
        if !node.isPlaying, q > Int(rate * 0.25) { node.play() }     // un quarto di secondo di scorta contro gli scatti
    }
    func stop() { node.stop(); engine.stop(); format = nil; lock.lock(); queued = 0; lock.unlock() }
}

/// Scelte del popup KiwiSDR.
final class KiwiModel: ObservableObject {
    @Published var tune: KiwiTune { didSet { if tune != oldValue { store(); schedule(oldValue) } } }
    @Published var freqText = ""
    @Published var search: String { didSet { UserDefaults.standard.set(search, forKey: "kiwiSearch") } }
    @Published var open = false
    @Published var step = 1.0
    @Published private(set) var servers: [KiwiServer] = []
    @Published private(set) var loading = false
    @Published private(set) var listError: String?
    @Published private(set) var now: String?                // posti liberi chiesti al ricevitore scelto
    var changed: ((KiwiTune, KiwiTune) -> Void)?
    private var pending: DispatchWorkItem?, sent: KiwiTune

    init() {
        let d = UserDefaults.standard
        var t = d.data(forKey: "kiwi").flatMap { try? JSONDecoder().decode(KiwiTune.self, from: $0) } ?? KiwiTune()
        if !(10...32000).contains(t.kHz) { t.kHz = 14074 }
        tune = t; sent = t; search = d.string(forKey: "kiwiSearch") ?? ""
        showFreq()
    }
    private func store() { UserDefaults.standard.set(try? JSONEncoder().encode(tune), forKey: "kiwi") }
    /// Le modifiche veloci (passi di sintonia) si raggruppano.
    private func schedule(_ old: KiwiTune) {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in guard let self else { return }; let o = sent; sent = tune; changed?(tune, o) }
        pending = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }
    func showFreq() { freqText = KiwiTune.show(tune.kHz) }
    func commitFreq() { if let v = KiwiTune.parse(freqText) { tune.kHz = v }; showFreq() }
    func move(_ d: Double) { commitFreq(); tune.kHz = min(32000, max(10, ((tune.kHz + d) * 100).rounded() / 100)); showFreq() }
    func apply(_ p: Preset) { var t = tune; t.kHz = p.kHz; t.mode = p.mode; t.lo = 200; t.hi = 3200; tune = t; showFreq() }

    var found: [KiwiServer] {
        let w = search.lowercased().split(separator: " ")
        return servers.filter { s in let t = "\(s.place) \(s.name) \(s.antenna) \(s.url)".lowercased(); return w.allSatisfy { t.contains($0) } }
            .sorted { ($0.free > 0 ? 1 : 0, $0.snr) > ($1.free > 0 ? 1 : 0, $1.snr) }
    }
    /// Un indirizzo scritto a mano nella casella di ricerca.
    var typed: String? {
        guard search.contains("."), !search.contains(" "), search.contains(":") || search.contains("/") || found.isEmpty else { return nil }
        return KiwiSource.base(search)?.absoluteString
    }
    func choose(_ url: String, _ name: String) { var t = tune; t.url = url; t.name = name; tune = t; check() }

    func load(force: Bool = false) {
        check()
        guard !loading, force || servers.isEmpty else { return }
        loading = true; listError = nil
        URLSession.shared.dataTask(with: URLRequest(url: KiwiServer.listURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)) { d, _, e in
            let l = d.map(KiwiServer.parse) ?? []
            DispatchQueue.main.async {
                self.loading = false
                if l.isEmpty { self.listError = tr(.listFailed, e?.localizedDescription ?? tr(.badAnswer)) } else { self.servers = l }
            }
        }.resume()
    }
    func check() {
        now = nil
        guard let b = KiwiSource.base(tune.url) else { return }
        let u = tune.url
        URLSession.shared.dataTask(with: URLRequest(url: b.appendingPathComponent("status"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)) { d, _, _ in
            let s = d.flatMap(KiwiServer.status)
            DispatchQueue.main.async {
                guard u == self.tune.url else { return }
                guard let s else { self.now = tr(.nowSilent); return }
                if s.users >= s.max { self.now = tr(.nowFull); return }
                if s.apps == 0 { self.now = tr(.browserOnly); return }
                self.now = tr(.nowFree, s.max - s.users, s.max) + (s.apps.map { $0 < s.max ? " " + tr(.maxApps, $0) : "" } ?? "")
            }
        }.resume()
    }

    struct Preset: Identifiable { var name: String, kHz: Double, mode = KiwiMode.usb; var id: String { "\(name) \(kHz)" } }
    static let presets: [(String, [Preset])] = [
        ("FT8", [1840, 3573, 7074, 10136, 14074, 18100, 21074, 24915, 28074].map { Preset(name: "FT8", kHz: $0) }),
        ("FT4", [3575, 7047.5, 10140, 14080, 18104, 21140, 28180].map { Preset(name: "FT4", kHz: $0) }),
        ("PSK31, Hell, Olivia", [3580, 7040, 10142, 14070, 21070, 28120].map { Preset(name: "PSK31", kHz: $0) }),
        ("RTTY", [3585, 7043, 14083, 21083, 28083].map { Preset(name: "RTTY", kHz: $0) }),
        ("JS8", [3578, 7078, 10130, 14078, 21078].map { Preset(name: "JS8", kHz: $0) }),
        ("WSPR", [3568.6, 7038.6, 10138.7, 14095.6, 21094.6].map { Preset(name: "WSPR", kHz: $0) }),
        ("SSTV", [Preset(name: "SSTV", kHz: 3730, mode: .lsb), Preset(name: "SSTV", kHz: 7171, mode: .lsb), Preset(name: "SSTV", kHz: 14230), Preset(name: "SSTV", kHz: 21340), Preset(name: "SSTV", kHz: 28680)]),
        ("Packet e PACTOR", [Preset(name: "APRS", kHz: 10147.3), Preset(name: "Packet", kHz: 14103.5), Preset(name: "PACTOR e VARA", kHz: 14109)]),
        ("Aeronautica", [("Shannon", 8942), ("Shannon", 6532), ("Shannon", 5547), ("Shannon", 11384), ("Reykjavik", 8977), ("Reykjavik", 5720), ("Canarie", 8948), ("Canarie", 6529), ("Bahrein", 8885), ("Bahrein", 10030), ("New York", 8912), ("New York", 6661)].map { Preset(name: "HFDL \($0.0)", kHz: $0.1) } + [Preset(name: "VOLMET, voce", kHz: 5450), Preset(name: "VOLMET, voce", kHz: 5505), Preset(name: "VOLMET, voce", kHz: 11253)]),
        ("Militari e tempo", [Preset(name: "STANAG 4285", kHz: 8123.6), Preset(name: "RWM, segnale orario", kHz: 4995), Preset(name: "RWM, segnale orario", kHz: 9995)]),
        ("Navali", [Preset(name: "NAVTEX", kHz: 517), Preset(name: "NAVTEX nazionale", kHz: 489), Preset(name: "DSC", kHz: 2186), Preset(name: "DSC", kHz: 8413), Preset(name: "SITOR", kHz: 12578)]),
        ("Meteo", [Preset(name: "RTTY DWD", kHz: 4581.5), Preset(name: "RTTY DWD", kHz: 10099.3), Preset(name: "RTTY DWD", kHz: 14465.8), Preset(name: "Fax DWD", kHz: 3853.1), Preset(name: "Fax DWD", kHz: 7878.1), Preset(name: "Fax DWD", kHz: 13880.6)]),
    ]
}

struct KiwiPanel: View {
    @ObservedObject var kiwi: KiwiModel
    @ObservedObject var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            tuning
            Divider()
            receivers
        }
        .padding(16).frame(width: 560, height: 560)
        .onAppear { kiwi.showFreq(); kiwi.load() }
        .onDisappear { kiwi.commitFreq() }
    }

    private var tuning: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(tr(.frequency)).fixedSize()
                Button { kiwi.move(-kiwi.step) } label: { Image(systemName: "minus") }.accessibilityLabel(tr(.stepDown))
                TextField("kHz", text: $kiwi.freqText).font(.title3.monospacedDigit()).multilineTextAlignment(.trailing).frame(width: 110).onSubmit { kiwi.commitFreq() }
                Button { kiwi.move(kiwi.step) } label: { Image(systemName: "plus") }.accessibilityLabel(tr(.stepUp))
                Text("kHz").foregroundStyle(.secondary)
                Picker(tr(.step), selection: $kiwi.step) {
                    ForEach([0.01, 0.1, 0.5, 1, 5, 10], id: \.self) { Text($0 < 1 ? "\(Int($0 * 1000)) Hz" : "\(Int($0)) kHz").tag($0) }
                }.labelsHidden().frame(width: 90).help(tr(.stepHelp))
                Spacer(minLength: 0)
                Menu(tr(.presets)) {
                    ForEach(KiwiModel.presets, id: \.0) { g in
                        Menu(core(g.0)) { ForEach(g.1) { p in Button("\(core(p.name)) \(p.kHz.formatted(.number.grouping(.never).locale(Lang.now.locale))) \(p.mode.rawValue)") { kiwi.apply(p) } } }
                    }
                }.frame(width: 100)
            }
            Picker(tr(.mode), selection: $kiwi.tune.mode) { ForEach(KiwiMode.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            HStack(spacing: 8) {
                Text(tr(.filter))
                if kiwi.tune.mode == .cw { Text(tr(.cwFilter)).foregroundStyle(.secondary) }
                else if kiwi.tune.mode == .fm { Text(tr(.fmFilter)).foregroundStyle(.secondary) }
                else {
                    Picker(tr(.lowCut), selection: $kiwi.tune.lo) { ForEach([100.0, 200, 300, 500, 800, 1000], id: \.self) { Text(verbatim: "\(Int($0)) Hz").tag($0) } }.labelsHidden().frame(width: 90)
                        .disabled(kiwi.tune.mode == .am)
                    Text("–")
                    Picker(tr(.highCut), selection: $kiwi.tune.hi) { ForEach([1200.0, 1800, 2400, 2700, 3000, 3200, 3400, 4500], id: \.self) { Text(verbatim: "\(Int($0)) Hz").tag($0) } }.labelsHidden().frame(width: 90)
                }
                Spacer()
                Toggle(tr(.monitor), isOn: $model.monitorOn).help(tr(.monitorHelp))
                Slider(value: $model.volume, in: 0...1).frame(width: 90).disabled(!model.monitorOn).accessibilityLabel(tr(.volume))
            }
        }
    }

    private var receivers: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr(.receiver)).bold()
                Text(kiwi.tune.url.isEmpty ? tr(.noneChosen) : kiwi.tune.name).lineLimit(1)
                if let n = kiwi.now { Text("· \(n)").foregroundStyle(.secondary).fixedSize() }
                Spacer()
            }
            HStack {
                TextField(tr(.searchReceiver), text: $kiwi.search).textFieldStyle(.roundedBorder)
                    .onSubmit { if let u = kiwi.typed { kiwi.choose(u, URL(string: u)?.host ?? u) } }
                Button { kiwi.load(force: true) } label: { Image(systemName: "arrow.clockwise") }.disabled(kiwi.loading).help(tr(.refreshList)).accessibilityLabel(tr(.refreshList))
            }
            if let u = kiwi.typed { Button(tr(.useAddress, u)) { kiwi.choose(u, URL(string: u)?.host ?? u) } }
            if let e = kiwi.listError { Text(e).font(.caption).foregroundStyle(Color.warn) }
            if kiwi.loading { HStack { ProgressView().controlSize(.small); Text(tr(.loadingList)) }.frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                List(kiwi.found) { s in
                    Button { kiwi.choose(s.url, s.place.isEmpty ? s.name : s.place) } label: {
                        HStack(alignment: .top) {
                            Image(systemName: s.url == kiwi.tune.url ? "checkmark.circle.fill" : "circle").foregroundStyle(s.url == kiwi.tune.url ? Color.accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.place.isEmpty ? s.name : s.place).lineLimit(1)
                                Text(s.antenna.isEmpty ? s.name : s.antenna).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(s.free > 0 ? tr(.freeOf, s.free, s.max) : tr(.full)).foregroundStyle(s.free > 0 ? Color.primary : Color.warn)
                                Text("SNR \(s.snr)\(s.limits ? " · " + tr(.timed) : "")").font(.caption).foregroundStyle(.secondary)
                            }.fixedSize()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(s.name)
                }.listStyle(.inset)
                Text((kiwi.found.count == 1 ? tr(.oneReceiver) : tr(.manyReceivers, kiwi.found.count)) + " " + tr(.receiversNote)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
