import SwiftUI
import UniformTypeIdentifiers
import ModeCore

/// The user's radio connected by CAT: its frequency and mode go to `DialModel`, and what the user picks in the bar goes to the radio.
final class CatModel: ObservableObject {
    @Published var on: Bool { didSet { if on != oldValue { UserDefaults.standard.set(on, forKey: "catOn"); restart() } } }
    @Published var setup: RigSetup { didSet { if setup != oldValue { if let d = try? JSONEncoder().encode(setup) { UserDefaults.standard.set(d, forKey: "cat") }; later() } } }
    @Published private(set) var state = RigLink.State.off
    @Published private(set) var reading: RigReading?
    @Published private(set) var ports: [String] = []
    @Published private(set) var models: [RigModel] = []
    @Published var fault: String?
    var heard: ((RigReading?) -> Void)?
    private let link = RigLink(); private var wait: DispatchWorkItem?, calm: DispatchWorkItem?
    var live: Bool { state == .on && reading != nil }
    var model: RigModel? { models.first { $0.id == setup.model } }
    var ready: Bool { guard let m = model else { return false }; if case .net = m.family { return !setup.host.isEmpty }; return !setup.port.isEmpty }
    /// OmniRig files added by the user, and those that come with the app.
    static let folder = Model.clipFolder.deletingLastPathComponent().appendingPathComponent("OmniRig")

    init() {
        let d = UserDefaults.standard
        on = d.bool(forKey: "catOn"); setup = d.data(forKey: "cat").flatMap { try? JSONDecoder().decode(RigSetup.self, from: $0) } ?? RigSetup()
        refresh()
        link.onState = { [weak self] s in DispatchQueue.main.async { self?.moved(s) } }
        link.onReading = { [weak self] r in DispatchQueue.main.async { self?.read(r) } }
    }
    func refresh() {
        func files(_ u: URL?) -> [URL] { (u.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []).filter { $0.pathExtension.lowercased() == "ini" } }
        let mine = files(Self.folder), names = Set(mine.map(\.lastPathComponent)), all = mine + files(Bundle.main.resourceURL?.appendingPathComponent("OmniRig")).filter { !names.contains($0.lastPathComponent) }
        models = RigModel.built + all.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }.map { RigModel(name: $0.deletingPathExtension().lastPathComponent, family: .file($0), baud: 9600) }
        let p = RigLink.ports(); if p != ports { ports = p }
    }
    func start() { if on { restart() } }
    private func later() { wait?.cancel(); let w = DispatchWorkItem { [weak self] in self?.restart() }; wait = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w) }
    private func restart() { wait?.cancel(); calm?.cancel(); reading = nil; heard?(nil); if on, ready, let m = model { link.start(m, setup) } else { link.stop() } }
    private func moved(_ s: RigLink.State) {
        guard s != state else { return }; state = s
        // a frequency that can no longer be checked would spoil log and reports
        if case .failed = s, reading != nil { reading = nil; calm?.cancel(); heard?(nil) }
    }
    private func read(_ r: RigReading) {
        guard on else { return }; reading = r
        // while the dial is turning nothing is thrown away: only when it stops
        calm?.cancel(); let w = DispatchWorkItem { [weak self] in self?.heard?(r) }; calm = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
    func tune(_ kHz: Double?, _ m: KiwiMode?) { link.tune(hz: kHz.map { Int(($0 * 1000).rounded()) }, mode: m) }
    /// Copies the chosen files into the app's folder.
    func add() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.allowedContentTypes = [UTType(filenameExtension: "ini") ?? .data]; p.message = tr(.catPick)
        guard p.runModal() == .OK else { return }; take(p.urls)
    }
    func take(_ l: [URL]) {
        fault = nil; try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        for u in l {
            do { _ = try OmniRigFile(u); let to = Self.folder.appendingPathComponent(u.lastPathComponent); if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: to) }; try FileManager.default.copyItem(at: u, to: to) }
            catch { fault = u.lastPathComponent + ": " + core("\(error)") }
        }
        refresh(); if fault == nil, let f = l.first { setup.model = "file:" + f.deletingPathExtension().lastPathComponent }
    }
    var word: String {
        switch state { case .off: tr(.catOff); case .looking: tr(.connecting); case .on: reading.map { KiwiTune.show(Double($0.hz) / 1000) + " kHz " + $0.name } ?? tr(.connecting); case .failed(let w): core(w) }
    }
}

struct CatSettings: View {
    @ObservedObject var cat: CatModel
    var body: some View {
        Form {
            Section {
                Toggle(tr(.catOn), isOn: $cat.on)
                Picker(tr(.catModel), selection: $cat.setup.model) {
                    Text(tr(.choose)).tag("")
                    ForEach(["Icom", "Yaesu", "Kenwood", "Elecraft", "Hamlib", "OmniRig"], id: \.self) { k in
                        let l = cat.models.filter { $0.maker == k }
                        if !l.isEmpty { Section(k == "OmniRig" ? tr(.catFiles) : k) { ForEach(l) { Text(core($0.name)).tag($0.id) } } }
                    }
                }
                LabeledContent(tr(.catOther)) { Button(tr(.catAdd)) { cat.add() } }
                if let f = cat.fault { Label(f, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.warn) }
            } footer: { note(tr(.catNote)) }
            if let m = cat.model {
                Section {
                    if case .net = m.family { TextField(tr(.catHost), text: $cat.setup.host, prompt: Text(verbatim: "127.0.0.1:4532")) }
                    else {
                        Picker(tr(.catPort), selection: $cat.setup.port) {
                            Text(tr(.choose)).tag("")
                            if !cat.setup.port.isEmpty, !cat.ports.contains(cat.setup.port) { Text(cat.setup.port.replacingOccurrences(of: "cu.", with: "")).tag(cat.setup.port) }
                            ForEach(cat.ports, id: \.self) { Text($0.replacingOccurrences(of: "cu.", with: "")).tag($0) }
                        }
                        Picker(tr(.catSpeed), selection: $cat.setup.baud) { Text(tr(.catUsual, m.baud)).tag(0); ForEach([1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200], id: \.self) { Text(verbatim: "\($0)").tag($0) } }
                        if let a = m.address { Picker(tr(.catCiv), selection: $cat.setup.address) { Text(tr(.catFactory, String(format: "%02X", a))).tag(0); ForEach(1..<0xE0, id: \.self) { Text(verbatim: String(format: "%02X", $0)).tag($0) } } }
                        Picker(tr(.catStops), selection: $cat.setup.twoStops) { Text(verbatim: "1").tag(false); Text(verbatim: "2").tag(true) }
                        Toggle(tr(.catLines), isOn: $cat.setup.lines)
                    }
                    if cat.on { LabeledContent(tr(.catState)) { CatLight(cat: cat, words: true) } }
                } footer: { if case .net = m.family { note(tr(.catNet)) } else { note(tr(.catLinesNote)) } }
            }
        }.formStyle(.grouped).fixedSize(horizontal: false, vertical: true)
            .onAppear { cat.refresh() }
            .onChange(of: cat.setup.model) { cat.setup.twoStops = cat.model?.twoStops ?? false; cat.setup.address = 0; cat.setup.baud = 0 }
            .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in cat.refresh() }
    }
    private func note(_ s: String) -> some View { Text(s).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
}
/// State of the connection: never by colour alone.
struct CatLight: View {
    @ObservedObject var cat: CatModel; var words = false
    var body: some View {
        let bad = if case .failed = cat.state { true } else { false }
        HStack(spacing: 5) {
            Image(systemName: cat.live ? "checkmark.circle.fill" : bad ? "exclamationmark.triangle.fill" : "circle.dotted").foregroundStyle(cat.live ? Color.good : bad ? Color.warn : .secondary)
            if words { Text(cat.word).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true) } else { Text(verbatim: "CAT") }
        }.help(cat.word).accessibilityElement(children: .ignore).accessibilityLabel("CAT: " + cat.word)
    }
}
