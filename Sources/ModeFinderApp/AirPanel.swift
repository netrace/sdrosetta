import SwiftUI
import ModeCore

/// A printed frame, numbered like NAVTEX bulletins.
struct AirEntry: Identifiable {
    let id: Int, stamp: String, kHz: Double?, msg: HfdlMessage
    var top: String { "ZCZC \(String(format: "%03d", id))  \(stamp)" + (kHz.map { String(format: "  %.0f KHZ", $0) } ?? "") + "  \(msg.rate) BPS" }
    var text: String { "\(top)\n\(msg.text)\nNNNN" }
}

/// Aircraft log. It stays when the frequency changes: only CLR empties it.
final class AirBook: ObservableObject {
    enum Page: String, CaseIterable { case traffic = "TRAFFIC", ground = "GND FREQ" }
    @Published private(set) var log: [AirEntry] = []
    @Published private(set) var fleet: [HfdlFlight] = []
    @Published private(set) var ground: [HfdlStation] = []
    @Published var page = Page.traffic
    @Published var only: Int?            // shows only this aircraft's messages
    @Published var problem: String?
    private var serial = 0

    func add(_ m: HfdlMessage, stamp: String, kHz: Double?, fleet f: [HfdlFlight], ground g: [HfdlStation]) {
        serial += 1; log.append(AirEntry(id: serial, stamp: stamp, kHz: kHz, msg: m)); if log.count > 2000 { log.removeFirst(200) }
        fleet = f.sorted { $0.last > $1.last }; ground = g.sorted { $0.last > $1.last }
        if let o = only, !f.contains(where: { $0.id == o }) { only = nil }
    }
    func clear() { log = []; fleet = []; ground = []; only = nil; serial = 0 }
    var shown: [AirEntry] {
        guard let f = fleet.first(where: { $0.id == only }) else { return log }
        let k = [f.icao, f.reg, f.flight, f.code].compactMap { $0 }
        return log.filter { e in k.contains { e.msg.text.contains($0) } }
    }
    var text: String { shown.map(\.text).joined(separator: "\n\n") }
    func save() {
        let p = NSSavePanel(); p.allowedContentTypes = [.plainText]; p.nameFieldStringValue = "HFDL LOG.txt"
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try (text + "\n").write(to: u, atomically: true, encoding: .utf8); problem = nil } catch { problem = error.localizedDescription.uppercased() }
    }
}

/// Cockpit display colours: white titles, cyan labels, green data, magenta position, amber warnings.
private enum Ink {
    static let back = Color(red: 0.02, green: 0.03, blue: 0.03), dim = Color(white: 0.58), white = Color(white: 0.95)
    static let cyan = Color(red: 0.35, green: 0.88, blue: 0.95), green = Color(red: 0.32, green: 0.93, blue: 0.42)
    static let magenta = Color(red: 0.98, green: 0.52, blue: 0.98), amber = Color(red: 1, green: 0.72, blue: 0.16)
}

struct AirPanel: View {
    @ObservedObject var air: AirBook
    var tuned: Double?, tune: ((Double) -> Void)?
    private static let font = Font.system(size: 11.5, design: .monospaced), bold = Font.system(size: 11.5, weight: .bold, design: .monospaced)
    private static let caution = ["LOGOFF", "LOGON DENIED", "MSG ", "NOTICE", "REPORT TOO", "LAST FREQ"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("HFDL DATALINK").font(Self.bold).foregroundStyle(Ink.white)
                Text("\(air.log.count) MSG  \(air.fleet.count) ACFT  \(air.ground.count) GND STN").foregroundStyle(Ink.dim)
                if let p = air.problem { Text(p).foregroundStyle(Ink.amber).lineLimit(1) }
                Spacer()
                if let f = air.fleet.first(where: { $0.id == air.only }) { key("ONLY \(f.name)  ×", Ink.amber) { air.only = nil }.help("Show all messages") }
                key("COPY") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(air.text, forType: .string) }
                key("SAVE") { air.save() }
            }.padding(.horizontal, 12).padding(.vertical, 6)
            Rectangle().fill(Ink.dim.opacity(0.5)).frame(height: 1)
            // side by side, or one above the other in a narrow window
            GeometryReader { g in
                let side = g.size.width >= 720, l = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                l {
                    printer.frame(maxWidth: .infinity, maxHeight: .infinity)
                    Rectangle().fill(Ink.dim.opacity(0.5)).frame(width: side ? 1 : nil, height: side ? nil : 1)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 14) { ForEach(AirBook.Page.allCases, id: \.self) { p in key(p.rawValue, air.page == p ? Ink.white : Ink.dim) { air.page = p } } }
                        if air.page == .traffic { traffic } else { stations }
                    }.padding(.leading, side ? 10 : 12).padding(.vertical, 6).frame(maxWidth: side ? 380 : .infinity, maxHeight: side ? .infinity : g.size.height * 0.42, alignment: .topLeading)
                }
            }
        }.font(Self.font).background(Ink.back).environment(\.colorScheme, .dark)
    }
    private func key(_ t: String, _ c: Color = Ink.cyan, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Text(t).font(Self.bold).foregroundStyle(c).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    @ViewBuilder private var printer: some View {
        if air.log.isEmpty {
            VStack(spacing: 4) {
                Text("NO TRAFFIC").font(Self.bold).foregroundStyle(Ink.amber)
                Text(tune == nil ? "TUNE THE RADIO TO AN HFDL FREQ, USB" : "SELECT A FREQ IN THE GND FREQ PAGE").foregroundStyle(Ink.dim)
                key("SHOW GND FREQ") { air.page = .ground }.padding(.top, 4)
            }.multilineTextAlignment(.center).padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else { paper }
    }
    private var paper: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(air.shown) { e in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.top).foregroundStyle(Ink.dim)
                        Text(e.msg.head).font(Self.bold).foregroundStyle(Ink.white)
                        ForEach(Array(e.msg.body.enumerated()), id: \.offset) { line($0.element) }
                        Text("NNNN").foregroundStyle(Ink.dim)
                    }.textSelection(.enabled)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 6)
        }.defaultScrollAnchor(.bottom)
    }
    /// The first word is the label, set apart from the data by two spaces.
    private func line(_ s: String) -> some View {
        let t = s.trimmingCharacters(in: .whitespaces), pad = String(s.prefix(while: { $0 == " " }))
        if Self.caution.contains(where: { t.hasPrefix($0) || t.contains("  " + $0) }) { return Text(s).foregroundColor(Ink.amber) }
        guard let r = t.range(of: "  ") else { return Text(s).foregroundColor(Ink.green) }
        return Text(pad + t[..<r.lowerBound]).foregroundColor(Ink.cyan) + Text(t[r.lowerBound...]).foregroundColor(t.hasPrefix("PSN") ? Ink.magenta : Ink.green)
    }

    private func cell(_ s: String, _ n: Int) -> String { s.count >= n ? String(s.prefix(n - 1)) + " " : s.padding(toLength: n, withPad: " ", startingAt: 0) }
    private func age(_ t: Double) -> String { let d = max(0, Int(Date().timeIntervalSinceReferenceDate - t)); return d < 60 ? "\(d)S" : d < 3600 ? "\(d / 60)M" : "\(d / 3600)H" }
    private var traffic: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(cell("FLIGHT", 9) + cell("REG", 9) + cell("PSN", 13) + cell("OPERATOR", 15) + "SEEN").foregroundStyle(Ink.cyan)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(air.fleet) { f in
                        Button { air.only = air.only == f.id ? nil : f.id } label: {
                            (Text(cell(f.flight ?? f.code ?? "-----", 9)).foregroundColor(f.count > 0 ? Ink.green : Ink.dim) + Text(cell(f.reg ?? f.icao ?? "-----", 9)).foregroundColor(Ink.white)
                                + Text(cell(f.position ?? "-----", 13)).foregroundColor(f.position == nil ? Ink.dim : Ink.magenta) + Text(cell(f.company ?? f.country ?? "-----", 15)).foregroundColor(Ink.green) + Text(age(f.last)).foregroundColor(Ink.dim))
                                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).background(air.only == f.id ? Color.white.opacity(0.16) : .clear).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(tip(f))
                    }
                }
            }
        }
    }
    private func tip(_ f: HfdlFlight) -> String {
        [f.icao.map { "ICAO \($0)" }, f.country, f.fix.map { "PSN AT " + HfdlStation.clock($0) }, f.count > 0 ? "\(f.count) DOWNLINK MSG" : "ONLY ADDRESSED BY GND STN", "CLICK TO SHOW ITS MESSAGES"].compactMap { $0 }.joined(separator: "\n")
    }
    /// The whole network: first the stations something is known about. A click on the frequency tunes the KiwiSDR.
    private var stations: some View {
        let known = Set(air.ground.map(\.id)), all = air.ground + HfdlStation.network.filter { !known.contains($0.id) }
        return VStack(alignment: .leading, spacing: 4) {
            (Text("ACTIVE").foregroundColor(Ink.green) + Text("  OTHER  ").foregroundColor(Ink.dim) + Text("×N RCVD BY ACFT").foregroundColor(Ink.magenta) + Text(tune == nil ? "" : "  CLICK TO TUNE").foregroundColor(Ink.cyan)).lineLimit(1)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 7) {
                    ForEach(all) { g in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(cell(g.name, 45) + (g.last > 0 ? age(g.last) : "")).foregroundStyle(g.last > 0 ? Ink.white : Ink.dim)
                            ForEach(Array(stride(from: 0, to: g.all.count, by: 5)), id: \.self) { r in
                                HStack(spacing: 0) { ForEach(g.all[r..<min(r + 5, g.all.count)], id: \.self) { frequency($0, g) } }
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private func frequency(_ k: Int, _ g: HfdlStation) -> some View {
        let n = g.received[k] ?? 0, here = tuned == Double(k)
        return Button { tune?(Double(k)) } label: {
            (Text(String(k)).foregroundColor(g.active.contains(k) ? Ink.green : Ink.dim).underline(here) + Text(n > 0 ? "×\(n)" : "").foregroundColor(Ink.magenta)).frame(width: 70, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(tune == nil).help(tune == nil ? "SELECT KIWISDR INPUT TO TUNE" : "TUNE \(k) KHZ USB")
    }
}
