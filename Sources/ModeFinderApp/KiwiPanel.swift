import SwiftUI
import ModeCore
import AppCore

struct KiwiPanel: View {
    @ObservedObject var kiwi: KiwiModel
    @ObservedObject var model: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            current
            tuning
            Divider()
            receivers
        }
        .padding(16).frame(width: 580, height: 560)
        .onAppear { kiwi.load() }
    }

    /// The receiver in use, how it is doing, and the button to listen.
    private var current: some View {
        let on = model.listening && model.onKiwi
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kiwi.tune.url.isEmpty ? tr(.chooseReceiver) : WebServer.tidy(kiwi.tune.name)).font(.headline).lineLimit(1).truncationMode(.tail)
                if let n = kiwi.now {
                    if kiwi.closed { Label(n.prefix(1).uppercased() + n.dropFirst(), systemImage: "exclamationmark.triangle").foregroundStyle(Color.warn).fixedSize(horizontal: false, vertical: true) }
                    else { Text(kiwi.tune.kind.rawValue + " · " + n).foregroundStyle(.secondary) }
                } else if !kiwi.tune.url.isEmpty { Text(kiwi.tune.kind.rawValue).foregroundStyle(.secondary) }
            }.font(.callout)
            Spacer(minLength: 0)
            Button { if on { model.stop() } else { model.listen(); kiwi.open = false } } label: { Label(on ? tr(.stop) : tr(.listen), systemImage: on ? "stop.fill" : "play.fill") }
                .buttonStyle(.borderedProminent).tint(on ? .red : .accentColor).disabled(kiwi.tune.url.isEmpty || !model.onKiwi).fixedSize()
        }
    }
    /// Sound and what belongs to the receiver: the tuning itself is in `TuneBar`.
    private var tuning: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Toggle(tr(.monitor), isOn: $model.monitorOn).help(tr(.monitorHelp))
                Slider(value: $model.volume, in: 0...1).frame(width: 120).disabled(!model.monitorOn).accessibilityLabel(tr(.volume))
                Spacer()
            }
            if kiwi.tune.kind == .open { bands }
            if kiwi.tune.kind == .stick { stickSetup }
        }
    }
    private var stickSetup: some View {
        HStack(spacing: 8) {
            GainPicker(kiwi: kiwi)
            Stepper(value: $kiwi.tune.ppm, in: -200...200) { Text(tr(.crystal, kiwi.tune.ppm)).monospacedDigit() }.help(tr(.crystalHelp))
            Spacer()
        }
    }
    private var stickList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if kiwi.sticks.isEmpty { Text(tr(.noStick)).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
                Button { kiwi.load(force: true) } label: { Image(systemName: "arrow.clockwise") }.help(tr(.refreshList)).accessibilityLabel(tr(.refreshList))
            }
            ForEach(kiwi.sticks) { s in
                Button { kiwi.choose(s) } label: { Label(s.name, systemImage: kiwi.stick == s ? "checkmark.circle.fill" : "circle") }.buttonStyle(.plain)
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
            if kiwi.kind == .stick { stickList } else {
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
                                Text([Prefs.shared.goodGrid.flatMap { s.km(from: $0) }.map { "\($0) km" }, "SNR \(s.snr)", s.limits ? tr(.timed) : nil].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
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
                            Text(WebServer.tidy(r.server.name)).lineLimit(1)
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
