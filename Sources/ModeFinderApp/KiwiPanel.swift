import SwiftUI
import AVFoundation
import ModeCore

/// Plays the KiwiSDR audio through the speakers.
final class Monitor {
    private let engine = AVAudioEngine(), node = AVAudioPlayerNode()
    private var format: AVAudioFormat?, queued = 0
    private(set) var played = 0                              // samples that came out, for the tests
    private let lock = NSLock()
    var volume: Float = 0.5 { didSet { engine.mainMixerNode.outputVolume = volume } }
    /// `spare`: seconds of reserve before starting; `most`: maximum delay before skipping a piece.
    func play(_ x: [Float], _ rate: Double, spare: Double = 0.25, most: Double = 1) {
        if format?.sampleRate != rate || !engine.isRunning {
            stop()
            guard let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
            if node.engine == nil { engine.attach(node) }
            engine.connect(node, to: engine.mainMixerNode, format: f); engine.mainMixerNode.outputVolume = volume
            guard (try? engine.start()) != nil else { return }
            format = f
        }
        lock.lock(); let q = queued; lock.unlock()
        if q > Int(rate * most) { return }                                  // too much delay: skip a little piece
        guard let b = AVAudioPCMBuffer(pcmFormat: format!, frameCapacity: AVAudioFrameCount(x.count)) else { return }
        b.frameLength = AVAudioFrameCount(x.count); b.floatChannelData![0].update(from: x, count: x.count)
        lock.lock(); queued += x.count; lock.unlock()
        node.scheduleBuffer(b) { [weak self] in guard let self else { return }; lock.lock(); queued -= x.count; played += x.count; lock.unlock() }
        if !node.isPlaying, q + x.count > Int(rate * spare) { node.play() }     // a quarter of a second of reserve against stuttering
    }
    func start() { lock.lock(); let q = queued; lock.unlock(); if q > 0, format != nil, engine.isRunning, !node.isPlaying { node.play() } }
    func stop() { node.stop(); engine.stop(); format = nil; lock.lock(); queued = 0; lock.unlock() }
}

/// Choices of the KiwiSDR popup.
final class KiwiModel: ObservableObject {
    @Published var tune: KiwiTune { didSet { if tune != oldValue { store(); schedule(oldValue) } } }
    @Published var freqText = ""
    @Published var search: String { didSet { UserDefaults.standard.set(search, forKey: "kiwiSearch") } }
    @Published var open = false
    @Published var step = 1.0
    @Published private(set) var servers: [KiwiServer] = []
    @Published private(set) var loading = false
    @Published private(set) var listError: String?
    @Published private(set) var now: String?                // free slots asked of the chosen receiver
    @Published private(set) var closed = false              // the chosen receiver does not accept programs, or is full
    @Published var kind: KiwiTune.Kind { didSet { if kind != oldValue { listError = nil; load() } } }      // list on show
    @Published private(set) var web: [WebServer] = []
    @Published var band: OpenBand?                          // what the connected OpenWebRX is receiving
    @Published private(set) var sticks: [String] = []       // RTL-SDR sticks plugged in now
    var fresh = false                                       // receiver just chosen: it may start on its own frequency
    var changed: ((KiwiTune, KiwiTune) -> Void)?, pickBand: ((String) -> Void)?
    private var pending: DispatchWorkItem?, sent: KiwiTune

    init() {
        let d = UserDefaults.standard
        var t = d.data(forKey: "kiwi").flatMap { try? JSONDecoder().decode(KiwiTune.self, from: $0) } ?? KiwiTune()
        if !t.limits.contains(t.kHz) { t.kHz = 14074 }
        tune = t; sent = t; kind = t.kind; search = d.string(forKey: "kiwiSearch") ?? ""
        t = settle(t.kHz, t); tune = t; sent = t          // saved before version 2.9, when 518 was taken literally
        showFreq()
    }
    private func store() { UserDefaults.standard.set(try? JSONEncoder().encode(tune), forKey: "kiwi") }
    /// Quick changes (tuning steps) are grouped.
    private func schedule(_ old: KiwiTune) {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in guard let self else { return }; let o = sent; sent = tune; changed?(tune, o) }
        pending = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }
    func showFreq() { freqText = KiwiTune.show(tune.kHz) }
    func commitFreq() { if let v = KiwiTune.parse(freqText, limits: tune.limits, band: band.map { $0.lo...max($0.lo, $0.hi) }), v != tune.kHz { tune = settle(v, tune) }; showFreq() }
    /// 518 is where NAVTEX is, not what to set on the radio: the receiver goes 1 kHz below. The steps do not pass through here, so any frequency can still be reached.
    private func settle(_ kHz: Double, _ old: KiwiTune) -> KiwiTune {
        var t = old; t.kHz = kHz; centred = nil
        if t.mode != .cw, t.mode != .fm, let f = KnownFrequency.centred(kHz) { t.kHz = f.dial; t.mode = .usb; t.lo = min(t.lo, 300); t.hi = max(t.hi, 2700); centred = f }
        return t
    }
    /// Shown under the field while the receiver is where this put it.
    @Published private(set) var centred: KnownFrequency?
    func move(_ d: Double) { commitFreq(); tune.kHz = min(tune.limits.upperBound, max(tune.limits.lowerBound, ((tune.kHz + d) * 100).rounded() / 100)); showFreq() }
    func apply(_ kHz: Double, _ mode: KiwiMode) { var t = tune; t.kHz = kHz; t.mode = mode; t.lo = 200; t.hi = 3200; tune = t; showFreq() }

    /// Tuning already done by the receiver.
    func follow(_ t: KiwiTune) { pending?.cancel(); sent = t; tune = t; pending?.cancel(); showFreq() }
    /// OpenWebRX or WebSDR, the nearest first if the user's locator is known.
    var foundWeb: [(server: WebServer, km: Int?)] {
        let w = search.lowercased().split(separator: " "), g = Prefs.shared.goodGrid
        return web.filter { s in guard s.kind == kind else { return false }; let t = "\(s.name) \(s.url)".lowercased(); return w.allSatisfy { t.contains($0) } }
            .map { s in (s, g.flatMap { s.km(from: $0) }) }.sorted { ($0.1 ?? 0, $0.0.name) < ($1.1 ?? 0, $1.0.name) }
    }
    var found: [KiwiServer] {
        let w = search.lowercased().split(separator: " ")
        return servers.filter { s in let t = "\(s.place) \(s.name) \(s.antenna) \(s.url)".lowercased(); return w.allSatisfy { t.contains($0) } }
            .sorted { ($0.free > 0 ? 1 : 0, $0.snr) > ($1.free > 0 ? 1 : 0, $1.snr) }
    }
    /// An address typed by hand in the search box.
    var typed: String? {
        if kind == .stick { let w = search.trimmingCharacters(in: .whitespaces); return w.contains(".") || w.contains(":") ? w : nil }
        guard search.contains("."), !search.contains(" "), search.contains(":") || search.contains("/") || (kind == .kiwi ? found.isEmpty : foundWeb.isEmpty) else { return nil }
        var t = KiwiTune(); t.kind = kind; t.url = search; return t.base?.absoluteString
    }
    func choose(_ url: String, _ name: String) { 
        guard url != tune.url || kind != tune.kind else { return }
        var t = tune; t.kind = kind; t.url = url; t.name = name; if !t.limits.contains(t.kHz) { t.kHz = 14074; t.mode = .usb }
        band = nil; fresh = true; tune = t; showFreq(); check()
    }

    func load(force: Bool = false) {
        check()
        if kind == .stick { DispatchQueue.global().async { let l = StickSource.attached(); DispatchQueue.main.async { self.sticks = l } }; return }
        guard !loading, force || (kind == .kiwi ? servers.isEmpty : web.isEmpty) else { return }
        if kind != .kiwi { loadWeb(); return }
        loading = true; listError = nil
        URLSession.shared.dataTask(with: URLRequest(url: KiwiServer.listURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)) { d, _, e in
            let l = d.map(KiwiServer.parse) ?? []
            DispatchQueue.main.async {
                self.loading = false
                if l.isEmpty { self.listError = tr(.listFailed, e?.localizedDescription ?? tr(.badAnswer)) } else { self.servers = l }
                if self.kind != .kiwi, self.kind != .stick { self.load() }
            }
        }.resume()
    }
    private func loadWeb() {
        loading = true; listError = nil
        URLSession.shared.dataTask(with: URLRequest(url: WebServer.listURL, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 25)) { d, _, e in
            let l = d.map(WebServer.parse) ?? []
            DispatchQueue.main.async {
                self.loading = false
                if l.isEmpty { self.listError = tr(.listFailed, e?.localizedDescription ?? tr(.badAnswer)) } else { self.web = l }
                if self.kind == .kiwi { self.load() }
            }
        }.resume()
    }
    func check() {
        now = nil; closed = false
        guard tune.kind == .kiwi, let b = tune.base else { return }
        let u = tune.url
        URLSession.shared.dataTask(with: URLRequest(url: b.appendingPathComponent("status"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)) { d, _, _ in
            let s = d.flatMap(KiwiServer.status)
            DispatchQueue.main.async {
                guard u == self.tune.url else { return }
                guard let s else { self.now = tr(.nowSilent); return }
                if s.users >= s.max, s.apps != 0 { self.now = tr(.nowFull); self.closed = true; return }
                if s.apps == 0 { self.now = tr(.browserOnly); self.closed = true; return }
                self.now = tr(.nowFree, s.max - s.users, s.max) + (s.apps.map { $0 < s.max ? " " + tr(.maxApps, $0) : "" } ?? "")
            }
        }.resume()
    }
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
        .padding(16).frame(width: 580, height: 640)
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
                    ForEach(kiwi.tune.kind == .kiwi ? [0.01, 0.1, 0.5, 1, 5, 10] : [0.01, 0.1, 0.5, 1, 5, 10, 12.5, 25], id: \.self) { Text($0 < 1 ? "\(Int($0 * 1000)) Hz" : "\($0.formatted()) kHz").tag($0) }
                }.labelsHidden().frame(width: 90).help(tr(.stepHelp))
                Spacer(minLength: 0)
                KnownButton()
            }
            if let f = kiwi.centred, f.dial == kiwi.tune.kHz { Text(tr(.centred, KiwiTune.show(f.kHz), core(f.name), KiwiTune.show(f.dial))).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Picker(tr(.mode), selection: $kiwi.tune.mode) { ForEach(KiwiMode.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            HStack(spacing: 8) {
                Text(tr(.filter))
                if kiwi.tune.kind == .web { Text(tr(.webFilter)).foregroundStyle(.secondary) }
                else if kiwi.tune.mode == .cw { Text(tr(.cwFilter)).foregroundStyle(.secondary) }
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
            if kiwi.tune.kind == .open { bands }
            if kiwi.tune.kind == .stick { stickSetup }
        }
    }
    private var stickSetup: some View {
        HStack(spacing: 8) {
            Text(tr(.gain))
            Picker(tr(.gain), selection: $kiwi.tune.gain) { Text(tr(.gainAuto)).tag(Double?.none); ForEach([0.9, 7.7, 14.4, 19.7, 25.4, 29.7, 33.8, 38.6, 42.1, 49.6], id: \.self) { Text(verbatim: "\(num($0, 1)) dB").tag(Double?.some($0)) } }.labelsHidden().frame(width: 110).help(tr(.gainHelp))
            Stepper(value: $kiwi.tune.ppm, in: -200...200) { Text(tr(.crystal, kiwi.tune.ppm)).monospacedDigit() }.help(tr(.crystalHelp))
            Spacer()
        }
    }
    private var stickList: some View {
        VStack(alignment: .leading, spacing: 8) {
            if kiwi.sticks.isEmpty { Text(tr(.noStick)).foregroundStyle(.secondary) }
            ForEach(Array(kiwi.sticks.prefix(1).enumerated()), id: \.offset) { _, n in
                Button { kiwi.choose("usb", n) } label: { Label(n, systemImage: kiwi.tune.kind == .stick && kiwi.tune.url == "usb" ? "checkmark.circle.fill" : "circle") }.buttonStyle(.plain)
            }
            Divider()
            HStack {
                TextField(tr(.tcpAddress), text: $kiwi.search, prompt: Text(verbatim: "192.168.1.20:1234")).textFieldStyle(.roundedBorder).onSubmit { if let u = kiwi.typed { kiwi.choose(u, u) } }
                Button(tr(.dialUse)) { if let u = kiwi.typed { kiwi.choose(u, u) } }.disabled(kiwi.typed == nil)
            }
            Text(tr(.stickNote)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }
    /// Bands prepared by the owner of an OpenWebRX.
    @ViewBuilder private var bands: some View {
        if let b = kiwi.band {
            HStack(spacing: 8) {
                Text(tr(.band))
                Picker(tr(.band), selection: Binding(get: { b.active }, set: { kiwi.pickBand?($0) })) {
                    ForEach(b.profiles) { p in Text(p.hi > 0 ? "\(p.name) · \(Self.mhz(p.lo))–\(Self.mhz(p.hi)) MHz" : p.name).tag(p.id) }
                }.labelsHidden()
                Text("\(Self.mhz(b.lo))–\(Self.mhz(b.hi)) MHz").monospacedDigit().foregroundStyle(b.holds(kiwi.tune.kHz) ? Color.secondary : Color.warn).fixedSize()
            }
            if !b.holds(kiwi.tune.kHz), let p = b.profiles.first(where: { $0.holds(kiwi.tune.kHz) }) { Button(tr(.bandSwitch, p.name)) { kiwi.pickBand?(p.id) } }
            Text(b.clients > 1 ? tr(.bandShared, b.clients - 1) : tr(.bandAlone)).font(.caption).foregroundStyle(b.clients > 1 ? Color.warn : Color.secondary).fixedSize(horizontal: false, vertical: true)
        } else { Text(tr(.bandLater)).font(.caption).foregroundStyle(.secondary) }
    }
    private static func mhz(_ k: Double) -> String { (k / 1000).formatted(.number.precision(.fractionLength(0...3)).grouping(.never)) }

    private var receivers: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(tr(.receiver), selection: $kiwi.kind) { ForEach(KiwiTune.Kind.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden()
            HStack {
                Text(tr(.receiver)).bold()
                Text(kiwi.tune.url.isEmpty ? tr(.noneChosen) : kiwi.tune.name).lineLimit(1)
                if let n = kiwi.now, !kiwi.closed { Text("· \(n)").foregroundStyle(.secondary).fixedSize() }
                Spacer()
            }
            if let n = kiwi.now, kiwi.closed { Label(n.prefix(1).uppercased() + n.dropFirst(), systemImage: "exclamationmark.triangle").foregroundStyle(Color.warn).fixedSize(horizontal: false, vertical: true) }
            if kiwi.kind == .stick { HStack { Spacer(); Button { kiwi.load(force: true) } label: { Image(systemName: "arrow.clockwise") }.help(tr(.refreshList)).accessibilityLabel(tr(.refreshList)) }; stickList } else {
            HStack {
                TextField(tr(.searchReceiver), text: $kiwi.search).textFieldStyle(.roundedBorder)
                    .onSubmit { if let u = kiwi.typed { kiwi.choose(u, URL(string: u)?.host ?? u) } }
                Button { kiwi.load(force: true) } label: { Image(systemName: "arrow.clockwise") }.disabled(kiwi.loading).help(tr(.refreshList)).accessibilityLabel(tr(.refreshList))
            }
            if let u = kiwi.typed { Button(tr(.useAddress, u)) { kiwi.choose(u, URL(string: u)?.host ?? u) } }
            if let e = kiwi.listError { Text(e).font(.caption).foregroundStyle(Color.warn) }
            if kiwi.loading { HStack { ProgressView().controlSize(.small); Text(tr(.loadingList)) }.frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if kiwi.kind != .kiwi { webList }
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

    private var webList: some View {
        let l = kiwi.foundWeb
        return VStack(alignment: .leading, spacing: 8) {
            List(l, id: \.server.id) { r in
                Button { kiwi.choose(r.server.url, r.server.name) } label: {
                    let on = r.server.url == kiwi.tune.url && r.server.kind == kiwi.tune.kind
                    HStack(alignment: .top) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.accentColor : .secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.server.name).lineLimit(1)
                            Text(URL(string: r.server.url)?.host ?? r.server.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if let k = r.km { Text(verbatim: "\(k) km").monospacedDigit().foregroundStyle(.secondary).fixedSize() }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(r.server.name)
            }.listStyle(.inset)
            Text((l.count == 1 ? tr(.oneReceiver) : tr(.manyReceivers, l.count)) + " " + tr(kiwi.kind == .open ? .openNote : .webNote)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
