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
    func seen() { if on, !picture { picture = true } }
    /// Listening has started over: the band stays drawn, the reading does not.
    func forget() { on = false; text = ""; picture = false }
}

/// The box on the waterfall: drag it whole or by its edges. Dragging elsewhere draws a new one.
struct BandLayer: View {
    @ObservedObject var pick: BandModel
    var signals: [Signal]
    var size: CGSize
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
                    if case .active(let q) = p { switch part(q.x) { case .lo, .hi: NSCursor.resizeLeftRight.set(); case .body: NSCursor.openHand.set(); case .new: NSCursor.crosshair.set() } } else { NSCursor.arrow.set() }
                }
                // double click on a signal: the band starts from the one found by the program
                .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { t in
                    let q = f(t.location.x); if let s = signals.filter({ q > $0.hit.lo - 15 && q < $0.hit.hi + 15 }).min(by: { $0.hit.hi - $0.hit.lo < $1.hit.hi - $1.hit.lo }) { pick.pick(s) }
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
                    Picker(tr(.bandMode), selection: Binding(get: { pick.mode ?? "" }, set: { pick.mode = $0.isEmpty ? nil : $0; pick.changed() })) {
                        Text(tr(.bandAuto)).tag("")
                        let l = pick.likely(signals)
                        if !l.isEmpty { Section(tr(.likelyGroup)) { ForEach(l) { Label(core($0.mode), systemImage: $0.heard ? "star.fill" : "star").tag($0.mode) } } }
                        ForEach(ForcedReader.modes, id: \.group) { g in Section(core(g.group)) { ForEach(g.names.filter { n in !l.contains { $0.mode == n } }, id: \.self) { Text(core($0)).tag($0) } } }
                    }.labelsHidden().frame(maxWidth: 210)
                    if pick.on { Button(tr(.bandStop), systemImage: "stop.fill") { pick.halt() } }
                    else { Button(tr(.bandStart), systemImage: "play.fill") { pick.go() }.disabled(!active).keyboardShortcut(.return, modifiers: .command) }
                    Text(note).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).help(note)
                    Spacer(minLength: 0)
                    if pick.on, !pick.text.isEmpty || pick.picture { Button(tr(.bandOpen)) { open() }.buttonStyle(.link).fixedSize() }
                    Button { pick.close() } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).help(tr(.bandClose)).accessibilityLabel(tr(.bandClose)).keyboardShortcut(.cancelAction)
                }
                if pick.on, !pick.text.isEmpty {
                    Text(String(pick.text.suffix(400)).replacingOccurrences(of: "\n", with: " ")).font(.system(.body, design: .monospaced)).lineLimit(2).truncationMode(.head).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.controlSize(.small).padding(.horizontal, 12).padding(.vertical, 7).background(Color(nsColor: .windowBackgroundColor))
        }
    }
}

/// The plausible modes of a signal, to try with one click. Filled star: a recogniser found it there; empty star: the width is right.
struct LikelyChips: View {
    @ObservedObject var pick: BandModel
    var signal: Signal, active: Bool
    var body: some View {
        let l = signal.likely
        if !l.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(tr(.likelyTitle)).foregroundStyle(.secondary)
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
