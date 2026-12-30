import SwiftUI
import IOKit
import IOKit.usb
import ModeCore
import AppCore

/// Tuning, always in sight above the waterfall: the receiver's own controls, or the frequency read on the user's radio when the sound comes from a card.
struct TuneBar: View {
    static let height = 40.0
    @ObservedObject var model: Model
    @ObservedObject var kiwi: KiwiModel
    @ObservedObject var dial: DialModel
    @ObservedObject var cat: CatModel
    let desk: Desk
    init(model: Model, desk: Desk) { self.model = model; kiwi = model.kiwi; dial = model.dial; cat = model.cat; self.desk = desk }
    var body: some View {
        // the first arrangement that fits the window
        fitting
            .padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading).frame(height: Self.height).background(.bar)
            .onReceive(kiwi.$tune) { _ in DispatchQueue.main.async { kiwi.showFreq() } }
    }
    @ViewBuilder private var fitting: some View {
        if #available(macOS 13, *), !Old.pretend { ViewThatFits(in: .horizontal) { row(wide: true, level: true); row(wide: true, level: false); row(wide: false, level: false) } }
        else {
            // macOS 12 does not choose by itself: widths measured on the longest language
            let all = model.onKiwi ? (kiwi.tune.kind == .stick ? 1190.0 : 1060) : cat.on ? 1180 : 870, some = model.onKiwi ? (kiwi.tune.kind == .stick ? 1090.0 : 960) : cat.on ? 900 : 780
            GeometryReader { g in row(wide: g.size.width >= some, level: g.size.width >= all).frame(width: g.size.width, height: g.size.height, alignment: .leading) }
        }
    }
    @ViewBuilder private func row(wide: Bool, level: Bool) -> some View {
        HStack(spacing: 8) { if model.onKiwi { receiver(wide: wide, level: level) } else if cat.on { radio(wide: wide, level: level) } else { card(wide: wide, level: level) } }
    }
    @ViewBuilder private func receiver(wide: Bool, level: Bool) -> some View {
        HStack(spacing: 4) {
            Button { kiwi.move(-kiwi.step) } label: { Image(systemName: "minus").frame(width: 12, height: 14) }.help(tr(.stepDown)).accessibilityLabel(tr(.stepDown))
            TextField(tr(.frequency), text: $kiwi.freqText).labelsHidden().textFieldStyle(.roundedBorder).font(.title3.monospacedDigit().weight(.medium)).multilineTextAlignment(.trailing).frame(width: 124)
                .onSubmit { kiwi.commitFreq() }
                .pressed(.up) { kiwi.move(kiwi.step); return true }.pressed(.down) { kiwi.move(-kiwi.step); return true }
                .modifier(Wheel { kiwi.move(Double($0) * kiwi.step) }).help(tr(.freqHelp))
            Button { kiwi.move(kiwi.step) } label: { Image(systemName: "plus").frame(width: 12, height: 14) }.help(tr(.stepUp)).accessibilityLabel(tr(.stepUp))
            Text(verbatim: "kHz").foregroundStyle(.secondary)
        }.fixedSize()
        StepPicker(kiwi: kiwi)
        if wide { Picker(tr(.mode), selection: $kiwi.tune.mode) { ForEach(KiwiMode.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize() }
        else { Picker(tr(.mode), selection: $kiwi.tune.mode) { ForEach(KiwiMode.allCases) { Text($0.rawValue).tag($0) } }.labelsHidden().fixedSize() }
        FilterPicker(kiwi: kiwi)
        if kiwi.tune.kind == .stick { GainPicker(kiwi: kiwi) }
        if level { Slider(value: $model.volume, in: 0...1).frame(width: 80).disabled(!model.monitorOn).help(tr(.volume)).accessibilityLabel(tr(.volume)) }
        if let f = kiwi.centred, f.dial == kiwi.tune.kHz { Image(systemName: "info.circle").foregroundStyle(.secondary).help(tr(.centred, KiwiTune.show(f.kHz), core(f.name), KiwiTune.show(f.dial))) }
        Spacer(minLength: 0)
        KnownButton().fixedSize()
    }
    @ViewBuilder private func card(wide: Bool, level: Bool) -> some View {
        if wide { Text(tr(.dialTitle)).foregroundStyle(.secondary).fixedSize() }
        TextField(tr(.dialTitle), text: $dial.text, prompt: Text(tr(.dialHint)).fontWeight(.regular)).labelsHidden().textFieldStyle(.roundedBorder).font(.title3.monospacedDigit().weight(.medium)).multilineTextAlignment(.trailing).frame(width: 124)
            .onSubmit { dial.commit() }.help(tr(.dialNote))
        Text(verbatim: "kHz").foregroundStyle(.secondary).fixedSize()
        Picker(tr(.mode), selection: $dial.mode) { ForEach(DialModel.modes, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
        if level { ForEach(DialModel.presets, id: \.0) { preset($0.0, $0.1) } } else { Menu(tr(.presets)) { ForEach(DialModel.presets, id: \.0) { preset($0.0, $0.1) } }.fixedSize() }
        if dial.bad { Text(tr(.dialBad)).foregroundStyle(Color.warn).lineLimit(1) }
        Spacer(minLength: 0)
        SettingsButton(before: { desk.tab = .rig }) { Text(tr(.catConnect)) }.help(tr(.catNote)).fixedSize()
    }
    private func preset(_ n: String, _ l: [Double]) -> some View { Menu(n) { ForEach(l, id: \.self) { k in Button(num(k, 1) + " kHz") { dial.pick(k) } } }.fixedSize() }
    /// The user's radio, connected by CAT.
    @ViewBuilder private func radio(wide: Bool, level: Bool) -> some View {
        SettingsButton(before: { desk.tab = .rig }) { CatLight(cat: cat) }.fixedSize()
        HStack(spacing: 4) {
            Button { dial.move(-dial.step) } label: { Image(systemName: "minus").frame(width: 12, height: 14) }.help(tr(.stepDown)).accessibilityLabel(tr(.stepDown))
            TextField(tr(.dialTitle), text: $dial.text, prompt: Text(verbatim: "–")).labelsHidden().textFieldStyle(.roundedBorder).font(.title3.monospacedDigit().weight(.medium)).multilineTextAlignment(.trailing).frame(width: 124)
                .onSubmit { dial.commit() }
                .pressed(.up) { dial.move(dial.step); return true }.pressed(.down) { dial.move(-dial.step); return true }
                .modifier(Wheel { dial.move(Double($0) * dial.step) }).help(tr(.freqHelp))
            Button { dial.move(dial.step) } label: { Image(systemName: "plus").frame(width: 12, height: 14) }.help(tr(.stepUp)).accessibilityLabel(tr(.stepUp))
            Text(verbatim: "kHz").foregroundStyle(.secondary)
        }.fixedSize().disabled(!cat.live)
        Picker(tr(.step), selection: $dial.step) { ForEach([0.01, 0.1, 0.5, 1, 5, 10, 12.5, 25, 100], id: \.self) { Text($0 < 1 ? "\(Int($0 * 1000)) Hz" : "\($0.formatted()) kHz").tag($0) } }.labelsHidden().frame(width: 92).help(tr(.stepHelp))
        if wide { Picker(tr(.mode), selection: $dial.mode) { ForEach(DialModel.all) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize().disabled(!cat.live) }
        else { Picker(tr(.mode), selection: $dial.mode) { ForEach(DialModel.all) { Text($0.rawValue).tag($0) } }.labelsHidden().fixedSize().disabled(!cat.live) }
        if let r = cat.reading, r.name != dial.mode.rawValue, r.name != "FM" { Text(r.name).font(.callout).foregroundStyle(.secondary).fixedSize().help(tr(.catMode)) }
        if level { ForEach(DialModel.presets, id: \.0) { preset($0.0, $0.1).disabled(!cat.live) } }
        else if !cat.live, cat.state != .off { Text(cat.word).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
        if dial.bad { Text(tr(.dialBad)).foregroundStyle(Color.warn).lineLimit(1) }
        Spacer(minLength: 0)
        KnownButton().fixedSize()
    }
}

struct StepPicker: View {
    @ObservedObject var kiwi: KiwiModel
    var body: some View {
        Picker(tr(.step), selection: $kiwi.step) {
            ForEach(kiwi.tune.kind == .kiwi ? [0.01, 0.1, 0.5, 1, 5, 10] : [0.01, 0.1, 0.5, 1, 5, 10, 12.5, 25, 100], id: \.self) { Text($0 < 1 ? "\(Int($0 * 1000)) Hz" : "\($0.formatted()) kHz").tag($0) }
        }.labelsHidden().frame(width: 92).help(tr(.stepHelp))
    }
}
struct FilterPicker: View {
    @ObservedObject var kiwi: KiwiModel
    var body: some View {
        if kiwi.tune.kind != .web, kiwi.tune.mode != .cw, kiwi.tune.mode != .fm {
            HStack(spacing: 4) {
                if kiwi.tune.mode != .am { Picker(tr(.lowCut), selection: $kiwi.tune.lo) { ForEach([100.0, 200, 300, 500, 800, 1000], id: \.self) { Text(verbatim: "\(Int($0))").tag($0) } }.labelsHidden().fixedSize().help(tr(.lowCut)); Text(verbatim: "–") }
                Picker(tr(.highCut), selection: $kiwi.tune.hi) { ForEach([1200.0, 1800, 2400, 2700, 3000, 3200, 3400, 4500], id: \.self) { Text(verbatim: "\(Int($0)) Hz").tag($0) } }.labelsHidden().fixedSize().help(tr(.highCut))
            }
        }
    }
}
struct GainPicker: View {
    @ObservedObject var kiwi: KiwiModel
    var body: some View {
        Picker(tr(.gain), selection: $kiwi.tune.gain) {
            Text(tr(.gain) + ": " + tr(.gainAuto)).tag(Double?.none)
            ForEach([0.9, 7.7, 14.4, 19.7, 25.4, 29.7, 33.8, 38.6, 42.1, 49.6], id: \.self) { Text(verbatim: "\(num($0, 1)) dB").tag(Double?.some($0)) }
        }.labelsHidden().fixedSize().help(tr(.gainHelp))
    }
}

/// Wheel of the mouse, or two fingers on the trackpad, while the pointer is over the view: whole steps, up or down.
struct Wheel: ViewModifier {
    var turn: (Int) -> Void
    @StateObject private var ear = Ear()
    final class Ear: ObservableObject {
        private var monitor: Any?, rest = 0.0
        func listen(_ turn: @escaping (Int) -> Void) {
            stop(); rest = 0
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                guard let self else { return e }
                rest += e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / 12 : e.scrollingDeltaY > 0 ? 1 : e.scrollingDeltaY < 0 ? -1 : 0
                let n = Int(rest); if n != 0 { rest -= Double(n); turn(max(-10, min(10, n))) }
                return nil
            }
        }
        func stop() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
        deinit { stop() }
    }
    func body(content: Content) -> some View { content.onHover { $0 ? ear.listen(turn) : ear.stop() }.onDisappear { ear.stop() } }
}

/// Tells when a USB device is plugged in or removed, so that the list of sticks is always the real one.
final class UsbWatch {
    private let port = IONotificationPortCreate(kIOMainPortDefault), told: () -> Void; private var lists: [io_iterator_t] = [0, 0], pending: DispatchWorkItem?
    init(_ t: @escaping () -> Void) {
        told = t; IONotificationPortSetDispatchQueue(port, .main); let me = Unmanaged.passUnretained(self).toOpaque()
        for (k, n) in [kIOFirstMatchNotification, kIOTerminatedNotification].enumerated() {
            IOServiceAddMatchingNotification(port, n, IOServiceMatching("IOUSBHostDevice"), { me, i in UsbWatch.drain(i); Unmanaged<UsbWatch>.fromOpaque(me!).takeUnretainedValue().soon() }, me, &lists[k])
            Self.drain(lists[k])      // empties the list: only then the notices start
        }
        soon()
    }
    private static func drain(_ i: io_iterator_t) { while case let o = IOIteratorNext(i), o != 0 { IOObjectRelease(o) } }
    /// A stick needs a moment before it answers.
    private func soon() { pending?.cancel(); let w = DispatchWorkItem { [weak self] in self?.told() }; pending = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: w) }
}
