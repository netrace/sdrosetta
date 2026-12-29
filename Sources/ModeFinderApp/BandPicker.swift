import SwiftUI
import ModeCore

/// Hand-picked band on the waterfall and mode to impose on it.
final class BandModel: ObservableObject {
    struct Band: Equatable { var lo: Double, hi: Double; var width: Double { hi - lo } }
    @Published var band: Band?
    @Published var mode: String?                    // nil: find it yourself
    @Published private(set) var on = false
    @Published private(set) var state = ForcedReader.State.searching
    @Published private(set) var text = ""
    @Published private(set) var picture = false
    @Published var mute = false                     // no language to transcribe a voice with
    private(set) var id = 5_000_001
    /// Starts or stops the reader in the engine.
    var start: ((Int, String?, Double, Double) -> Void)?, stop: (() -> Void)?
    static let least = 20.0, limits = ModeDetector.specLow...ModeDetector.specHigh

    func clip(_ b: Band) -> Band {
        let w = min(max(b.width, Self.least), Self.limits.upperBound - Self.limits.lowerBound), lo = min(max(b.lo, Self.limits.lowerBound), Self.limits.upperBound - w)
        return Band(lo: lo.rounded(), hi: (lo + w).rounded())
    }
    /// A new band is a new job: the text of the previous one stays among the texts.
    func pick(_ b: Band, mode m: String?) { halt(); band = clip(b); mode = m }
    func pick(_ s: Signal) { let h = s.hit, m = max(8, 0.06 * (h.hi - h.lo)); pick(Band(lo: h.lo - m, hi: h.hi + m), mode: ForcedReader.offer(h.mode)) }
    /// A click on a plausible mode: the signal's band, that mode, and reading starts at once.
    func attempt(_ s: Signal, _ m: String) { let b = Plausibili.band(s.hit, m); pick(Band(lo: b.lo, hi: b.hi), mode: m); go() }
    /// The plausible modes for what is in the band; if there is no recognised signal there, the width decides.
    func likely(_ signals: [Signal]) -> [Likely] {
        guard let b = band else { return [] }
        func shared(_ s: Signal) -> Double { max(0, min(b.hi, s.hit.hi) - max(b.lo, s.hit.lo)) / max(b.width, s.hit.hi - s.hit.lo) }
        guard let s = signals.filter({ shared($0) > 0.3 }).max(by: { shared($0) < shared($1) }) else { return Plausibili.list(mode: nil, width: b.width, heard: []) }
        let own = ForcedReader.offer(s.hit.mode).map { [Likely(mode: $0, heard: true)] } ?? []
        return own + s.likely
    }
    func go() { guard let b = band else { return }; if !on { id += 1 }; on = true; text = ""; picture = false; state = .searching; start?(id, mode, b.lo, b.hi) }
    func halt() { if on { on = false; stop?() }; text = ""; picture = false }
    func close() { halt(); band = nil }
    /// After correcting the edges or the mode while reading, it restarts from the same audio.
    func changed() { if on { go() } }
    func heard(_ s: ForcedReader.State) { if on, s != state { state = s } }
    func heard(_ t: String) { if on, t != text { text = t } }
    /// A stretch of voice transcribed from the band.
    func said(_ t: String) { if on, voiced { text += (text.isEmpty ? "" : " ") + t } }
    /// The band is being read as voice, by choice or because one was found there.
    var voiced: Bool { if ForcedReader.voice(mode) != nil { return true }; if mode == nil, case .reading(let m) = state { return ForcedReader.voice(m) != nil }; return false }
    func seen() { if on, !picture { picture = true } }
    /// Listening has started over: the band stays drawn, the reading does not.
    func forget() { on = false; text = ""; picture = false }
}

/// The box on the waterfall: drag it whole or by its edges. Dragging elsewhere draws a new one.
struct BandLayer: View {
    @ObservedObject var pick: BandModel
    var signals: [Signal]
    var size: CGSize
    /// One click: the signal there and the exact spot, or nothing.
    var chosen: (Signal?, Double?) -> Void
    /// Radio frequency (kHz) of an audio frequency, when the dial is known.
    var air: (Double) -> Double?
    @StateObject private var pointer = Pointer()
    private final class Pointer: ObservableObject { @Published var x: Double? = BandLayer.sample }
    static var sample: Double?          // for the pictures of the test copies
    private func under(_ q: Double) -> (Signal, Double)? {
        let all = signals.flatMap { s in (s.others.isEmpty ? [s.hit.lo] : s.others).map { (s, $0) } }
        return all.filter { s, f in q > f - 15 && q < f + s.hit.hi - s.hit.lo + 15 }.min { $0.0.hit.hi - $0.0.hit.lo < $1.0.hit.hi - $1.0.hit.lo }
    }
    private enum Part { case new, lo, hi, body }
    private final class Drag { var part = Part.new, from = BandModel.Band(lo: 0, hi: 0), at = 0.0, live = false }
    @StateObject private var hold = Holder()
    private final class Holder: ObservableObject { let d = Drag() }
    private var span: Double { BandModel.limits.upperBound - BandModel.limits.lowerBound }
    private func x(_ f: Double) -> Double { (f - BandModel.limits.lowerBound) / span * size.width }
    private func f(_ x: Double) -> Double { BandModel.limits.lowerBound + x / max(1, size.width) * span }

    private func part(_ px: Double) -> Part {
        guard let b = pick.band else { return .new }
        let a = x(b.lo), z = x(b.hi), reach = 7.0
        // on a very narrow band the edges are grabbed from outside, so a centre to move is left
        if abs(px - a) <= reach, px < (a + z) / 2 { return .lo }; if abs(px - z) <= reach { return .hi }
        return px > a && px < z ? .body : .new
    }
    private var gesture: some Gesture {
        DragGesture(minimumDistance: 3).onChanged { g in
            let d = hold.d, now = f(g.location.x)
            if !d.live {
                d.live = true; d.part = part(g.startLocation.x); d.at = f(g.startLocation.x); d.from = pick.band ?? BandModel.Band(lo: d.at, hi: d.at)
                if d.part == .new { pick.pick(BandModel.Band(lo: min(d.at, now), hi: max(d.at, now)), mode: nil) }
            }
            let move = now - d.at
            switch d.part {
            case .new: pick.band = pick.clip(BandModel.Band(lo: min(d.at, now), hi: max(d.at, now)))
            case .lo: pick.band = pick.clip(BandModel.Band(lo: min(d.from.lo + move, d.from.hi - BandModel.least), hi: d.from.hi))
            case .hi: pick.band = pick.clip(BandModel.Band(lo: d.from.lo, hi: max(d.from.hi + move, d.from.lo + BandModel.least)))
            case .body: pick.band = pick.clip(BandModel.Band(lo: d.from.lo + move, hi: d.from.hi + move))
            }
        }.onEnded { _ in hold.d.live = false; pick.changed() }
    }
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle()).gesture(gesture)
                .onContinuousHover { p in
                    if case .active(let q) = p { pointer.x = q.x; switch part(q.x) { case .lo, .hi: NSCursor.resizeLeftRight.set(); case .body: NSCursor.openHand.set(); case .new: NSCursor.crosshair.set() } } else { pointer.x = nil; NSCursor.arrow.set() }
                }
                // double click on a signal: the band starts from the one found by the program
                .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { t in
                    if let s = under(f(t.location.x)) { pick.pick(s.0) }
                })
                // one click chooses what to look at and to hear
                .simultaneousGesture(SpatialTapGesture().onEnded { t in
                    if part(t.location.x) != .lo, part(t.location.x) != .hi { let s = under(f(t.location.x)); chosen(s?.0, s?.1) }
                })
            if let b = pick.band {
                let a = x(b.lo), w = max(2, x(b.hi) - a)
                Rectangle().fill(.black.opacity(0.45)).frame(width: max(0, a)).allowsHitTesting(false)
                Rectangle().fill(.black.opacity(0.45)).frame(width: max(0, size.width - a - w)).offset(x: a + w).allowsHitTesting(false)
                Rectangle().stroke(.white, style: StrokeStyle(lineWidth: 1.5)).frame(width: w).offset(x: a).allowsHitTesting(false)
                ForEach([a, a + w], id: \.self) { e in
                    Capsule().fill(.white).frame(width: 5, height: min(34, size.height / 3)).position(x: e, y: size.height / 2).allowsHitTesting(false)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            // what is under the pointer
            if let p = pointer.x ?? Self.sample, p >= 0, p <= size.width {
                let hz = f(p), t = [num(hz) + " Hz", air(hz).map { num($0, 2) + " kHz" }].compactMap { $0 }.joined(separator: " · "), w = Double(t.count) * 6.6 + 12
                ZStack(alignment: .topLeading) {
                    Rectangle().fill(.white.opacity(0.45)).frame(width: 1).offset(x: p)
                    Text(t).font(.caption.monospacedDigit().weight(.medium)).foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 2).background(Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4)).fixedSize()
                        .offset(x: p + 8 + w > size.width ? p - 8 - w : p + 8, y: max(0, size.height - 42))
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .accessibilityElement().accessibilityLabel(tr(.bandLabel)).accessibilityValue(pick.band.map { "\(num($0.lo))–\(num($0.hi)) Hz" } ?? tr(.bandNone))
        .accessibilityAdjustableAction { d in guard let b = pick.band else { return }; let s = d == .increment ? 25.0 : -25; pick.band = pick.clip(BandModel.Band(lo: b.lo + s, hi: b.hi + s)); pick.changed() }
    }
}

/// Below the waterfall: limits, mode, start and what is being read.
struct BandBar: View {
    @ObservedObject var pick: BandModel
    var active: Bool
    var signals: [Signal]
    var open: () -> Void          // where the whole text or image can be seen
    private var note: String {
        guard pick.on else { return active ? tr(.bandHint) : tr(.bandIdle) }
        if pick.picture { return tr(.bandPicture) }
        if pick.voiced { return pick.mute ? tr(.speechOff) : pick.text.isEmpty ? tr(.bandVoice) : "" }
        switch pick.state {
        case .searching: return pick.mode == nil ? tr(.bandLooking) : tr(.bandTrying, core(pick.mode!))
        case .reading(let m): return pick.text.isEmpty ? tr(.bandNoText, core(m)) : pick.mode == nil ? tr(.bandFound, core(m)) : ""
        case .noReader(let m): return tr(.bandNoReader, core(m))
        }
    }
    private func edge(_ v: WritableKeyPath<BandModel.Band, Double>, _ name: String) -> some View {
        TextField(name, value: Binding(get: { pick.band?[keyPath: v] ?? 0 }, set: { n in
            guard var b = pick.band, n != b[keyPath: v] else { return }; b[keyPath: v] = n; if b.hi < b.lo { (b.lo, b.hi) = (b.hi, b.lo) }; pick.band = pick.clip(b); pick.changed()
        }), format: .number.grouping(.never).precision(.fractionLength(0)))
        .textFieldStyle(.roundedBorder).frame(width: 58).multilineTextAlignment(.trailing).monospacedDigit().accessibilityLabel(name)
    }
    var body: some View {
        if let b = pick.band {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    edge(\.lo, tr(.bandFrom)); Text(verbatim: "–"); edge(\.hi, tr(.bandTo)); Text(verbatim: "Hz (\(num(b.width)))").foregroundStyle(.secondary).monospacedDigit().fixedSize()
                    ModeMenu(pick: pick, likely: pick.likely(signals))
                    if pick.on { Button(tr(.bandStop), systemImage: "stop.fill") { pick.halt() } }
                    else { Button(tr(.bandStart), systemImage: "play.fill") { pick.go() }.disabled(!active).keyboardShortcut(.return, modifiers: .command) }
                    Text(note).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).help(note)
                    Spacer(minLength: 0)
                    if pick.on, !pick.text.isEmpty || pick.picture { Button(tr(.bandOpen)) { open() }.buttonStyle(.link).fixedSize() }
                    Button { pick.close() } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).help(tr(.bandClose)).accessibilityLabel(tr(.bandClose)).keyboardShortcut(.cancelAction)
                }
                if pick.on, !pick.text.isEmpty, ForcedReader.rows(pick.mode) {
                    Text(pick.text.split(separator: "\n").suffix(4).joined(separator: "\n")).font(.system(.body, design: .monospaced)).lineLimit(4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                } else if pick.on, !pick.text.isEmpty {
                    Text(String(pick.text.suffix(400)).replacingOccurrences(of: "\n", with: " ")).font(.system(.body, design: .monospaced)).lineLimit(2).truncationMode(.head).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.controlSize(.small).padding(.horizontal, 12).padding(.vertical, 7).background(Color(nsColor: .windowBackgroundColor))
        }
    }
}

/// Every mode that can be imposed: the plausible ones at hand, the others one step further, by family.
struct ModeMenu: View {
    @ObservedObject var pick: BandModel
    var likely: [Likely]
    private func on(_ m: String?) -> Binding<Bool> { Binding(get: { pick.mode == m }, set: { _ in if pick.mode != m { pick.mode = m; pick.changed() } }) }
    var body: some View {
        Menu {
            Toggle(tr(.bandAuto), isOn: on(nil))
            if !likely.isEmpty { Section(tr(.likelyGroup)) { ForEach(likely) { m in Toggle(isOn: on(m.mode)) { Label(core(m.mode), systemImage: m.heard ? "star.fill" : "star") } } } }
            Divider()
            ForEach(ForcedReader.modes, id: \.group) { g in Menu(core(g.group)) { ForEach(g.names, id: \.self) { n in Toggle(core(n), isOn: on(n)) } } }
        } label: { Text(pick.mode.map(core) ?? tr(.bandAuto)) }
        .frame(maxWidth: 210).fixedSize(horizontal: true, vertical: false).help(tr(.bandMode)).accessibilityLabel(tr(.bandMode)).accessibilityValue(pick.mode.map(core) ?? tr(.bandAuto))
    }
}

/// The plausible modes of a signal, to try with one click. Filled star: a recogniser found it there; empty star: the width is right.
struct LikelyChips: View {
    @ObservedObject var pick: BandModel
    var signal: Signal, active: Bool, titled = true
    var body: some View {
        let l = signal.likely
        if !l.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                if titled { Text(tr(.likelyTitle)).foregroundStyle(.secondary) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 210), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(l) { m in
                        let on = pick.on && pick.mode == m.mode
                        Button { on ? pick.halt() : pick.attempt(signal, m.mode) } label: {
                            Label(core(m.mode), systemImage: on ? "stop.fill" : m.heard ? "star.fill" : "star").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.bordered).tint(on ? .accentColor : nil).disabled(!active).help(m.heard ? tr(.likelyHeard) : tr(.likelyWidth))
                            .accessibilityHint(m.heard ? tr(.likelyHeard) : tr(.likelyWidth))
                    }
                }.controlSize(.small)
                Text(tr(.likelyNote)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: 560, alignment: .leading)
        }
    }
}
/// The same choices in the right-click menu.
struct LikelyMenu: View {
    var pick: BandModel, signal: Signal, active: Bool
    var body: some View {
        let l = signal.likely
        if !l.isEmpty { Menu(tr(.likelyMenu)) { ForEach(l) { m in Button { pick.attempt(signal, m.mode) } label: { Label(core(m.mode), systemImage: m.heard ? "star.fill" : "star") } } }.disabled(!active) }
    }
}
