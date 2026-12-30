import SwiftUI
import ModeCore
import AppCore

/// Lines up its contents and wraps when the line is full.
@available(macOS 13, *) struct Flow: Layout {
    var gap: CGFloat = 5
    private func place(_ width: CGFloat, _ views: Subviews) -> (CGSize, [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0, wide: CGFloat = 0, at: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += tall + gap; tall = 0 }
            at.append(CGPoint(x: x, y: y)); x += s.width + gap; tall = max(tall, s.height); wide = max(wide, x - gap)
        }
        return (CGSize(width: wide, height: y + tall), at)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? 400, subviews).0 }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(b.width, subviews).1) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
}

struct KnownWindow: View {
    static let id = "frequencies"
    /// More than these are shown only on request: some rows have over a thousand.
    static let few = 24
    @ObservedObject var known: KnownModel
    @ObservedObject var model: Model
    @ObservedObject var kiwi: KiwiModel
    private let minute = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField(tr(.knownSearch), text: $known.search).textFieldStyle(.roundedBorder)
                Picker(tr(.knownGroup), selection: $known.group) {
                    Text(tr(.knownAll)).tag(KnownFrequency.Group?.none)
                    Divider()
                    ForEach(KnownFrequency.Group.allCases) { Text(core($0.rawValue)).tag(KnownFrequency.Group?.some($0)) }
                }.labelsHidden().frame(width: 190)
            }
            if Date() < KnownFrequency.scheduleEnd { Toggle(tr(.knownNow), isOn: $known.nowOnly).help(tr(.knownNowHelp)) }
            if known.shown.isEmpty { Empty(icon: "magnifyingglass", title: tr(.knownNone), text: tr(.knownNoneText)) }
            else {
                List { ForEach(known.shown, id: \.0) { g, l in Section(core(g.rawValue)) { ForEach(l) { row($0) } } } }.listStyle(.inset)
            }
            Text(tr(.knownNote, KnownFrequency.scheduleEnd.addingTimeInterval(-43200).formatted(.dateTime.day().month(.wide).year().locale(Lang.now.locale)))).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).frame(minWidth: 480, idealWidth: 620, minHeight: 400, idealHeight: 640)
        .onAppear { known.refresh() }
        .onReceive(minute) { _ in known.refresh() }
    }
    private func row(_ r: KnownRow) -> some View {
        let all = known.open.contains(r.id) || r.list.count <= Self.few + 4
        let l = all ? r.list : Array(r.list.prefix(Self.few))
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(r.title)
                if !r.place.isEmpty { Text(r.place).font(.caption).foregroundStyle(.secondary) }
                Spacer(minLength: 8)
                Text(r.mode.rawValue).font(.caption).foregroundStyle(.secondary)
            }
            Flowing {
                ForEach(l) { chip($0) }
                if !all { Button(tr(.knownMore, r.list.count - l.count)) { known.open.insert(r.id) }.buttonStyle(.link).font(.callout).padding(.vertical, 2) }
            }
        }.padding(.vertical, 3)
    }
    private func chip(_ f: KnownFrequency) -> some View {
        let mine = !model.onKiwi && model.cat.live, now = mine ? model.dial.tune : model.onKiwi ? kiwi.tune : nil, on = now?.kHz == f.dial && now?.mode == f.mode, silent = known.silent.contains(f.id), far = !mine && !kiwi.tune.limits.contains(f.dial)      // KiwiSDR stops at 32 MHz
        let tip = [tr(.knownTune, num(f.dial, 2), f.mode.rawValue), hours(f), silent ? tr(.knownSilent) : "", far ? tr(.knownFar) : ""].filter { !$0.isEmpty }.joined(separator: "\n")
        return Button { model.go(f) } label: {
            HStack(spacing: 4) {
                Text(num(f.kHz, f.kHz == f.kHz.rounded() ? 0 : f.kHz * 10 == (f.kHz * 10).rounded() ? 1 : 2)).monospacedDigit()
                if !f.label.isEmpty { Text(knownLabel(f)).font(.caption).opacity(0.75) }
            }
            .font(.callout).padding(.horizontal, 7).padding(.vertical, 2)
            .foregroundStyle(on ? Color.white : silent || far ? Color.secondary : Color.primary)
            .background(on ? Color.accentColor : Color.primary.opacity(silent ? 0.03 : 0.08), in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(far).help(tip).accessibilityHint(tip).accessibilityAddTraits(on ? .isSelected : [])
    }
    /// "06:00–07:00, 18:00–19:00 UTC", with the days when it is not every day.
    private func hours(_ f: KnownFrequency) -> String {
        guard !f.slots.isEmpty else { return "" }
        var cal = Calendar(identifier: .gregorian); cal.locale = Lang.now.locale
        let names = cal.shortWeekdaySymbols
        let l = f.slots.prefix(8).map { s -> String in
            let t = String(format: "%02d:%02d–%02d:%02d", s.from / 60, s.from % 60, s.to / 60, s.to % 60)
            if s.days == 127 { return t }
            return t + " " + (s.days == 0 ? tr(.knownIrregular) : (0..<7).filter { s.days & (1 << $0) != 0 }.map { names[($0 + 1) % 7] }.joined(separator: " "))
        }
        return l.joined(separator: ", ") + (f.slots.count > 8 ? "…" : "") + " UTC"
    }
}
/// Opens the window: from the tuning panel and the Radio menu.
struct KnownButton: View {
    /// macOS 12 and 13: the window is made by hand.
    static var show: (() -> Void)?
    var body: some View {
        if #available(macOS 14, *), !Old.pretend { Opener() } else { Button(tr(.knownOpen)) { Self.show?() } }
    }
    @available(macOS 13, *) private struct Opener: View {
        @Environment(\.openWindow) private var openWindow
        var body: some View { Button(tr(.knownOpen)) { openWindow(id: KnownWindow.id) } }
    }
}
