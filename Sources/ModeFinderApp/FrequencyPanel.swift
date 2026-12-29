import SwiftUI
import ModeCore

/// One service or station with all its frequencies.
struct KnownRow: Identifiable {
    let id: String, group: KnownFrequency.Group, title: String, place: String, mode: KiwiMode
    /// Everything that can be searched, in lower case.
    let text: String
    var list: [KnownFrequency]
}
/// Search and group chosen in the known frequencies window.
final class KnownModel: ObservableObject {
    @Published var search = "" { didSet { refresh() } }
    @Published var group: KnownFrequency.Group? { didSet { refresh() } }
    /// Hides whoever, according to the schedules, is not transmitting at this hour.
    @Published var nowOnly = false { didSet { refresh() } }
    /// Rows opened to show all their frequencies.
    @Published var open = Set<String>()
    @Published private(set) var shown: [(KnownFrequency.Group, [KnownRow])] = []
    /// Frequencies whose schedule says "off the air now".
    private(set) var silent = Set<String>()
    private var rows: [KnownRow] = [], lang: Lang?

    /// Ours first, in the order of the table; then the published ones, by name.
    private func build() {
        guard lang != Lang.now else { return }
        lang = Lang.now
        var at: [String: Int] = [:], own: [KnownRow] = [], other: [KnownRow] = []
        for f in KnownFrequency.all {
            let mine = f.country.isEmpty && f.group != .broadcast && f.group != .odd
            let key = "\(f.group.rawValue)|\(f.country)|\(f.name)|\(f.mode.rawValue)"
            if let i = at[key] { if mine { own[i].list.append(f) } else { other[i].list.append(f) }; continue }
            let place = f.country.isEmpty ? "" : Lang.now.locale.localizedString(forRegionCode: f.country) ?? f.country
            let name = mine ? core(f.name) : f.name
            let title = name.isEmpty ? place : name, second = name.isEmpty ? "" : place
            let text = "\(title) \(second) \(f.name) \(core(f.group.rawValue)) \(f.mode.rawValue)".lowercased()
            let r = KnownRow(id: key, group: f.group, title: title, place: second, mode: f.mode, text: text, list: [f])
            if mine { at[key] = own.count; own.append(r) } else { at[key] = other.count; other.append(r) }
        }
        other.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        rows = own + other
        for i in rows.indices { rows[i].list.sort { $0.kHz < $1.kHz } }
    }
    /// Every word must be in the name, country, group or mode of the row, or belong to the single frequency: its label, or how its number begins.
    func refresh() {
        build()
        let now = Date(), words = search.lowercased().replacingOccurrences(of: ",", with: ".").split(separator: " ").map(String.init)
        silent = Set(KnownFrequency.all.filter { $0.onAir(now) == false }.map(\.id))
        var found: [KnownFrequency.Group: [KnownRow]] = [:]
        for var r in rows where group == nil || group == r.group {
            let left = words.filter { !r.text.contains($0) }
            if !left.isEmpty || nowOnly {
                r.list = r.list.filter { f in
                    if nowOnly && silent.contains(f.id) { return false }
                    return left.allSatisfy { knownNumber(f.kHz).hasPrefix($0) || knownNumber(f.dial).hasPrefix($0) || label(f).lowercased().contains($0) }
                }
            }
            if !r.list.isEmpty { found[r.group, default: []].append(r) }
        }
        shown = KnownFrequency.Group.allCases.compactMap { g in found[g].map { (g, $0) } }
    }
}
/// Ours are translated; identifiers and names of the aeronautical beacons are not.
private func label(_ f: KnownFrequency) -> String { f.country.isEmpty ? core(f.label) : f.label }
/// 7074, 7047.5: always with the dot, to compare it with what is typed.
private func knownNumber(_ k: Double) -> String { k == k.rounded() ? String(Int(k)) : "\(k)" }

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
                if !f.label.isEmpty { Text(label(f)).font(.caption).opacity(0.75) }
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
