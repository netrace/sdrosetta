import SwiftUI
import ModeCore
import AppCore

/// What is shown in the centre of the window.
enum Page: String, CaseIterable, Identifiable {
    case messages, texts, voice, air, images
    var id: String { rawValue }
    var title: String { switch self { case .messages: tr(.messages); case .texts: tr(.texts); case .voice: tr(.voice); case .air: tr(.planes); case .images: tr(.images) } }
    var icon: String { switch self { case .messages: "list.bullet.rectangle"; case .texts: "text.alignleft"; case .voice: "text.bubble"; case .air: "airplane"; case .images: "photo" } }
}
/// Selection and news. Only the user changes the page: news is flagged with a dot.
final class Desk: ObservableObject {
    enum Sel: Hashable { case page(Page), signal(Int) }
    enum Tab: Hashable { case general, station, rig, listen, clips, spots }
    @Published var sel: Sel { didSet { if case .page(let p) = sel { UserDefaults.standard.set(p.rawValue, forKey: "page") } } }
    @Published var seen: [Page: Int] = [:]
    @Published var tab = Tab.general         // Settings tab
    init() { sel = .page(Page(rawValue: UserDefaults.standard.string(forKey: "page") ?? "") ?? .messages) }
    /// From a signal to the page seen before.
    func back() { sel = .page(Page(rawValue: UserDefaults.standard.string(forKey: "page") ?? "") ?? .messages) }
    var page: Page? { if case .page(let p) = sel { return p }; return nil }
}

struct MainView: View {
    @ObservedObject var model: Model
    @ObservedObject var kiwi: KiwiModel
    @ObservedObject var prefs: Prefs
    @ObservedObject var desk: Desk
    var body: some View {
        // on the aircraft log callsigns are not needed and the screen wants space
        let book = prefs.showBook && desk.page != .air
        GeometryReader { g in
            let side = min(max(prefs.sideWidth, 170), 320), right = min(max(prefs.bookWidth, 220), max(220, g.size.width - side - 380))
            VStack(spacing: 0) {
                UpdateBar(up: Updater.shared, model: model)
                TuneBar(model: model, desk: desk)
                SpectrumView(model: model, waterfall: model.waterfall, desk: desk).frame(height: min(max(prefs.fallHeight, 90), max(90, g.size.height - 260 - TuneBar.height)))
                BandBar(pick: model.band, active: model.active, signals: model.visible) { desk.sel = .page(model.band.picture ? .images : model.band.voiced ? .voice : .texts) }
                Grip(value: $prefs.fallHeight, range: 90...500, vertical: false, sign: 1, name: tr(.gripFall))
                HStack(spacing: 0) {
                    Sidebar(model: model, desk: desk, ft: model.ft, texts: model.texts, air: model.air, images: model.images).frame(width: side)
                    Grip(value: $prefs.sideWidth, range: 170...320, vertical: true, sign: 1, name: tr(.gripSide))
                    center.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: .textBackgroundColor)).clipped()
                    if book {
                        Grip(value: $prefs.bookWidth, range: 220...460, vertical: true, sign: -1, name: tr(.gripBook))
                        StationPanel(book: model.book, prefs: prefs).frame(width: right)
                    }
                }
                Divider()
                StatusBar(model: model)
            }
        }
        .frame(minWidth: 820, minHeight: 520)
        .changed(of: desk.sel) { if case .signal(let id) = desk.sel { if model.watched != id { model.choose(id) } } else if model.watched != nil { model.choose(nil) } }
        .toolbar { tools }
        .alert(tr(.whichMode), isPresented: Binding(get: { model.renaming != nil }, set: { if !$0 { model.renaming = nil } })) {
            TextField(tr(.whichModeHint), text: $model.newName)
            Button(tr(.save)) { if let s = model.renaming { model.rename(s, model.newName) }; model.renaming = nil }
            Button(tr(.cancel), role: .cancel) { model.renaming = nil }
        } message: { Text(tr(.whichModeText)) }
    }

    @ViewBuilder private var center: some View {
        switch desk.sel {
        case .page(.messages): FtPanel(ft: model.ft, prefs: prefs, slow: model.active && model.onWspr)
        case .page(.texts): TextsPage(texts: model.texts, model: model, slow: model.active && model.onNavtex)
        case .page(.voice): VoicePage(model: model)
        case .page(.air): AirPage(model: model, air: model.air)
        case .page(.images): ImagesPage(images: model.images)
        case .signal(let id): SignalPage(model: model, desk: desk, id: id)
        }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .navigation) { InputPicker(model: model).labelsHidden().frame(minWidth: 130, idealWidth: 200, maxWidth: 200).help(tr(.input)) }
        ToolbarItem(placement: .navigation) {
            if model.onKiwi {
                Button { kiwi.open.toggle() } label: {
                    Label(kiwi.tune.url.isEmpty ? tr(.chooseReceiver) : short(kiwi.tune.name), systemImage: "antenna.radiowaves.left.and.right").labelStyle(.titleAndIcon)
                }.help(tr(.tuneHelp)).popover(isPresented: $kiwi.open, arrowEdge: .bottom) { KiwiPanel(kiwi: kiwi, model: model) }
            }
        }
        ToolbarItem { Spacer() }
        ToolbarItem { MeterView(meter: model.meter, model: model) }
        ToolbarItem {
            Button { model.soundOn.toggle() } label: { Image(systemName: model.soundOn ? "speaker.wave.2.fill" : "speaker.slash") }
                .help(tr(.monitorHelp)).accessibilityLabel(tr(.monitor)).accessibilityValue(model.soundOn ? "1" : "0")
        }
        ToolbarItem {
            Button { model.record() } label: {
                if let t = model.recording { HStack(spacing: 4) { Image(systemName: "record.circle.fill").foregroundStyle(.red); Text(t, style: .timer).monospacedDigit().frame(minWidth: 34, alignment: .leading) } }
                else { Image(systemName: "record.circle") }
            }.help(model.recording == nil ? tr(.recordHelp) : tr(.recordStop)).accessibilityLabel(model.recording == nil ? tr(.record) : tr(.recordStop)).disabled(!model.active)
        }
        ToolbarItem {
            Button { prefs.showBook.toggle() } label: { Image(systemName: "sidebar.right") }.help(prefs.showBook ? tr(.hideStations) : tr(.showStations)).accessibilityLabel(prefs.showBook ? tr(.hideStations) : tr(.showStations)).disabled(desk.page == .air)
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.toggle() } label: { Label(model.active ? tr(.stop) : tr(.listen), systemImage: model.active ? "stop.fill" : "play.fill").labelStyle(.titleAndIcon) }
                .buttonStyle(.borderedProminent).tint(model.active ? .red : .accentColor).help(model.active ? tr(.stopHelp) : tr(.listenHelp))
        }
    }
    private func short(_ s: String) -> String { s.count > 28 ? s.prefix(27).trimmingCharacters(in: .whitespaces) + "…" : s }
}

/// Draggable divider; with VoiceOver it is adjusted up and down.
struct Grip: View {
    @Binding var value: Double
    var range: ClosedRange<Double>, vertical: Bool, sign: Double, name: String
    private func set(_ v: Double) { value = min(max(v, range.lowerBound), range.upperBound) }
    var body: some View {
        Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
            .overlay {
                Color.clear.frame(width: vertical ? 9 : nil, height: vertical ? nil : 9).contentShape(Rectangle())
                    .onHover { on in if on { (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() } }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { g in
                        if Grip.start == nil { Grip.start = value }
                        set(Grip.start! + sign * (vertical ? g.translation.width : g.translation.height))
                    }.onEnded { _ in Grip.start = nil })
            }
            .zIndex(1)
            .accessibilityElement().accessibilityLabel(name).accessibilityValue(num(value))
            .accessibilityAdjustableAction { d in set(value + (d == .increment ? 20 : -20)) }
    }
    private static var start: Double?        // value at the start of the drag: one is dragged at a time
}

/// Sound cards, the sticks plugged in, and the receivers over the Internet.
struct InputPicker: View {
    @ObservedObject var model: Model
    @ObservedObject var kiwi: KiwiModel
    init(model: Model) { self.model = model; kiwi = model.kiwi }
    private static let stick = "stick "
    private var chosen: Binding<String> {
        Binding(get: { model.onKiwi ? kiwi.stick.map { Self.stick + $0.url } ?? Model.kiwiID : model.deviceID }, set: { v in
            if v.hasPrefix(Self.stick) { if let s = kiwi.sticks.first(where: { Self.stick + $0.url == v }) { model.use(s) } }
            else if v == Model.kiwiID, model.onKiwi { if kiwi.kind == .stick { kiwi.kind = .kiwi }; kiwi.open = true }
            else { model.deviceID = v }
        })
    }
    var body: some View {
        Picker(tr(.input), selection: chosen) {
            if !model.onKiwi, !model.devices.contains(where: { $0.id == model.deviceID }) { Text(tr(.choose)).tag(model.deviceID) }
            ForEach(model.devices) { Text($0.name).tag($0.id) }
            Divider()
            ForEach(kiwi.sticks) { Text(tr(.stickInput, $0.name)).tag(Self.stick + $0.url) }
            Text(tr(.kiwiInput)).tag(Model.kiwiID)
        }
    }
}
extension ChannelChoice {
    var label: String { switch self { case .mix: tr(.channelMix); case .left: tr(.channelLeft); case .right: tr(.channelRight) } }
}
struct ChannelPicker: View {
    @ObservedObject var model: Model
    var body: some View { Picker(tr(.channel), selection: $model.channel) { ForEach(ChannelChoice.allCases) { Text($0.label).tag($0) } } }
}
struct MeterView: View {
    @ObservedObject var meter: Meter
    @ObservedObject var model: Model
    var body: some View {
        let hot = model.active && meter.level > -1
        HStack(spacing: 10) {
            if model.onKiwi, model.linked, model.tuned?.kind != .web { Text(num(meter.smeter) + (model.tuned?.kind == .stick ? " dBFS" : " dBm")).help(tr(.smeterHelp)) }
            VStack(alignment: .trailing, spacing: 3) {
                // -60 to 0 dB: a glance tells whether the radio's audio arrives
                let part = model.active ? min(1, max(0, (meter.level + 60) / 60)) : 0
                Capsule().fill(.quaternary).frame(width: 56, height: 5).overlay(alignment: .leading) { Capsule().fill(hot ? Color.red : meter.level < -45 ? Color.warn : Color.good).frame(width: 56 * part, height: 5) }.accessibilityHidden(true)
                Text(model.active ? num(meter.level) + " dB" : "– dB").font(.caption.monospacedDigit()).foregroundStyle(hot ? Color.red : .secondary)
            }.help(hot ? tr(.tooLoud) : tr(.levelHelp)).accessibilityElement(children: .combine).accessibilityLabel(tr(.meterLabel))
        }.font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize().padding(.horizontal, 8)
    }
}

struct Sidebar: View {
    @ObservedObject var model: Model
    @ObservedObject var desk: Desk
    @ObservedObject var ft: FtBook
    @ObservedObject var texts: TextBook
    @ObservedObject var air: AirBook
    @ObservedObject var images: ImageBook
    private func count(_ p: Page) -> Int { switch p { case .messages: ft.total; case .texts: texts.list.count; case .voice: model.spokenTotal; case .air: air.log.last?.id ?? 0; case .images: images.total } }

    var body: some View {
        List(selection: Binding(get: { Optional(desk.sel) }, set: { if let s = $0 { desk.sel = s } })) {
            Section(tr(.contents)) { ForEach(Page.allCases) { p in page(p).tag(Desk.Sel.page(p)) } }
            Section(tr(.signals)) {
                if model.visible.isEmpty { Text(hint).font(.callout).foregroundStyle(.secondary).lineLimit(8).fixedSize(horizontal: false, vertical: true) }
                ForEach(model.visible) { s in signal(s).tag(Desk.Sel.signal(s.id)) }
            }
        }
        .listStyle(.sidebar)
        .changed(of: desk.page.map(count)) { mark() }
        .changed(of: desk.sel, initial: true) { mark() }
    }
    private func mark() { if let p = desk.page, desk.seen[p] != count(p) { desk.seen[p] = count(p) } }
    private var hint: String {
        if model.listening, model.onKiwi, !model.linked { return tr(.connecting) }
        return model.active ? tr(.waitSignals) : tr(.pressListen)
    }
    private func page(_ p: Page) -> some View {
        let n = count(p), fresh = desk.page != p && n > 0 && n != desk.seen[p] ?? 0
        return HStack(spacing: 6) {
            Label(p.title, systemImage: p.icon)
            Spacer(minLength: 0)
            if fresh { Circle().fill(Color.accentColor).frame(width: 7, height: 7).accessibilityLabel(tr(.newItems)) }
            if n > 0 { Text(verbatim: "\(n)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
        }.accessibilityElement(children: .combine)
    }
    private func signal(_ s: Signal) -> some View {
        let h = s.hit, on = model.isActive(s)
        let what = s.count > 1 ? tr(.nStations, s.count) : num(h.center) + " Hz" + (h.snr.isFinite ? String(format: " · %+.0f dB", h.snr) : "")
        return HStack(spacing: 8) {
            Image(systemName: h.certainty.icon).foregroundStyle(h.certainty.color).accessibilityLabel(h.certainty.label)
            VStack(alignment: .leading, spacing: 0) {
                Text(model.names[s.id] ?? core(h.mode)).lineLimit(1)
                Text(on ? what : model.ago(s)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .opacity(on ? 1 : 0.6).help([h.certainty.label, core(h.detail)].filter { !$0.isEmpty }.joined(separator: " · "))
        .accessibilityElement(children: .combine)
        .contextMenu { LikelyMenu(pick: model.band, signal: s, active: model.active); Button(tr(.bandFrom1)) { model.band.pick(s) }; Button(tr(.nameSignal)) { model.newName = model.names[s.id] ?? ""; model.renaming = s } }
    }
}

/// The aircraft log has its own cockpit style: up here there is only the page title.
struct AirPage: View {
    @ObservedObject var model: Model
    @ObservedObject var air: AirBook
    var body: some View {
        VStack(spacing: 0) {
            Header(title: tr(.planes), note: tr(.planesNote)) { Button(tr(.clearPlanes)) { model.clearAir() }.disabled(air.log.isEmpty) }
            AirPanel(air: air, tuned: model.tuned?.kHz, tune: model.onKiwi ? { k in model.kiwi.apply(k, .usb); if !model.listening { model.listen() } } : nil)
        }
    }
}

struct SpectrumView: View {
    @ObservedObject var model: Model
    @ObservedObject var waterfall: Waterfall
    @ObservedObject var desk: Desk
    /// Labels laid out on several rows when the signals are close together.
    private func lanes(_ s: [Signal], _ x: (Double) -> Double) -> [(Signal, Int)] {
        var end = [Double](), out: [(Signal, Int)] = []
        for g in s.sorted(by: { $0.hit.lo < $1.hit.lo }) {
            let a = x(g.hit.lo), w = Double(core(g.hit.mode).count) * 7 + 14
            let k = end.firstIndex { $0 < a } ?? end.count
            if k == end.count { end.append(0) }
            end[k] = max(a + w, x(g.hit.hi)); out.append((g, k))
        }
        return out
    }
    var body: some View {
        GeometryReader { g in
            let lo = ModeDetector.specLow, hi = ModeDetector.specHigh, w = g.size.width
            let x = { (f: Double) in (f - lo) / (hi - lo) * w }
            let live = model.visible.filter { model.isActive($0) && !$0.hit.mode.hasPrefix("Portante") }
            ZStack(alignment: .topLeading) {
                Color(red: 0.03, green: 0.03, blue: 0.08)
                if let i = waterfall.image { Image(decorative: i, scale: 1).resizable() }
                // the scale on a dark strip, readable over any signal
                Rectangle().fill(.black.opacity(0.62)).frame(height: 18).offset(y: g.size.height - 18).allowsHitTesting(false)
                ForEach(Array(stride(from: 300, through: 3300, by: 100)), id: \.self) { f in
                    Rectangle().fill(.white.opacity(0.6)).frame(width: 1, height: f % 500 == 0 ? 5 : 3).offset(x: x(Double(f)), y: g.size.height - 18).allowsHitTesting(false)
                    if f % 500 == 0 { Text(verbatim: f == 500 ? "500 Hz" : "\(f)").font(.caption2.monospacedDigit()).foregroundStyle(.white).position(x: x(Double(f)), y: g.size.height - 7).accessibilityHidden(true) }
                }
                // below the labels, which must stay clickable
                BandLayer(pick: model.band, signals: live, size: g.size) { s, spot in
                    model.choose(s?.id, spot: spot)
                    if let s { desk.sel = .signal(s.id) } else if desk.page == nil { desk.back() }
                } air: { model.tuned?.radio($0) }
                ForEach(lanes(live, x), id: \.0.id) { s, k in
                    let c = s.hit.certainty.onDark, spots = s.others.isEmpty ? [s.hit.lo] : s.others, name = core(s.hit.mode), picked = desk.sel == .signal(s.id)
                    ForEach(spots, id: \.self) { f in
                        Rectangle().fill(c.opacity(picked && model.hears(f) ? 0.3 : 0.14)).overlay(Rectangle().stroke(c, lineWidth: 1))
                            .frame(width: max(3, x(f + s.hit.hi - s.hit.lo) - x(f)), height: max(0, g.size.height - 22)).offset(x: x(f)).allowsHitTesting(false)
                    }
                    Button { model.choose(s.id); desk.sel = .signal(s.id) } label: {
                        Text(name).font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Color.black.opacity(0.8)).overlay(Rectangle().fill(c).frame(height: 2), alignment: .top)
                    }.buttonStyle(.plain).fixedSize().help(tr(.showSignal)).contextMenu { LikelyMenu(pick: model.band, signal: s, active: model.active); Button(tr(.bandFrom1)) { model.band.pick(s) } }.offset(x: max(0, min(x(spots[0]), w - Double(name.count) * 7 - 14)), y: 4 + Double(k) * 21)
                }
                if !model.active, waterfall.image == nil, model.band.band == nil { StartView(model: model).frame(width: w, height: g.size.height - 18) }
            }
            .clipped()
        }
        .accessibilityElement(children: .contain).accessibilityLabel(tr(.fallLabel))
    }
}

/// Before the first listening: where to begin.
struct StartView: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(spacing: 10) {
            if !model.onKiwi { Text(tr(.startTitle)).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center).frame(maxWidth: 460) }
            HStack(spacing: 8) {
                Button { model.toggle() } label: { Label(tr(.listen), systemImage: "play.fill") }.buttonStyle(.borderedProminent)
                Button { model.showKiwi() } label: { Label(tr(.startRadio), systemImage: "antenna.radiowaves.left.and.right") }
                Button { model.openFile() } label: { Label(tr(.startFile), systemImage: "waveform") }
            }
        }.padding(8).environment(\.colorScheme, .dark)
    }
}

/// One line at the bottom: problems and warnings, otherwise what is going on.
struct StatusBar: View {
    @ObservedObject var model: Model
    private var note: (String, String, Bool) {
        if let m = model.message { return (core(m), "exclamationmark.triangle", true) }
        if model.active, model.passband > 0, model.passband < 1200, !(model.onKiwi && model.tuned?.mode == .cw) { return (tr(.narrow, Int(model.passband / 10) * 10), "line.3.horizontal.decrease.circle", true) }
        if let p = model.clipProblem { return (core(p), Old.icon("externaldrive.badge.exclamationmark", "externaldrive.badge.xmark"), true) }
        if let f = model.fileName { return (tr(.readingFile, f), "waveform", false) }
        if model.listening { return (model.onKiwi && !model.linked ? tr(.connecting) : tr(.listening), "ear", false) }
        return (tr(.stopped), "pause.circle", false)
    }
    var body: some View {
        let n = note
        HStack(spacing: 12) {
            Label(n.0, systemImage: n.1).foregroundStyle(n.2 ? Color.warn : .secondary).lineLimit(1).truncationMode(.tail).help(n.0)
            Spacer(minLength: 0)
            if let e = model.ear, model.active {
                let span = "\(num(e.lo))–\(num(e.hi)) Hz"
                if model.soundOn { Button { model.hearAll() } label: { Label(tr(.earOnly, span), systemImage: "speaker.wave.2.fill") }.buttonStyle(.link).fixedSize().help(tr(.earAll)) }
                else { Button { model.soundOn = true } label: { Label(tr(.earPlay, span), systemImage: "speaker.slash") }.buttonStyle(.link).fixedSize().help(tr(.monitorHelp)) }
            }
            if model.recorded != nil { Button { model.showRecordings() } label: { Label(tr(.recordDone), systemImage: "checkmark.circle") }.buttonStyle(.link).fixedSize() }
            Button { model.openClips() } label: { Text(model.saveClips ? (model.clipInfo.isEmpty ? tr(.noClips) : tr(.clipsKept, model.clipInfo)) : tr(.clipsOff)) }
                .buttonStyle(.plain).foregroundStyle(.secondary).help(tr(.openClips)).fixedSize()
        }.font(.callout).padding(.horizontal, 14).frame(height: 28)
    }
}
