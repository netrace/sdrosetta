import Foundation
import Observing
import ModeCore

/// The user's radio connected by CAT: its frequency and mode go to `DialModel`, and what the user picks in the bar goes to the radio.
package final class CatModel: ObservableObject {
    @Published package var on: Bool { didSet { if on != oldValue { UserDefaults.standard.set(on, forKey: "catOn"); restart() } } }
    @Published package var setup: RigSetup { didSet { if setup != oldValue { if let d = try? JSONEncoder().encode(setup) { UserDefaults.standard.set(d, forKey: "cat") }; later() } } }
    @Published package private(set) var state = RigLink.State.off
    @Published package private(set) var reading: RigReading?
    @Published package private(set) var ports: [String] = []
    @Published package private(set) var models: [RigModel] = []
    @Published package var fault: String?
    package var heard: ((RigReading?) -> Void)?
    private let link = RigLink(); private var wait: DispatchWorkItem?, calm: DispatchWorkItem?
    package var live: Bool { state == .on && reading != nil }
    package var model: RigModel? { models.first { $0.id == setup.model } }
    package var ready: Bool { guard let m = model else { return false }; if case .net = m.family { return !setup.host.isEmpty }; return !setup.port.isEmpty }
    /// OmniRig files added by the user, and those that come with the app.
    package static let folder = Model.clipFolder.deletingLastPathComponent().appendingPathComponent("OmniRig")

    package init() {
        let d = UserDefaults.standard
        on = d.bool(forKey: "catOn"); setup = d.data(forKey: "cat").flatMap { try? JSONDecoder().decode(RigSetup.self, from: $0) } ?? RigSetup()
        refresh()
        link.onState = { [weak self] s in DispatchQueue.main.async { self?.moved(s) } }
        link.onReading = { [weak self] r in DispatchQueue.main.async { self?.read(r) } }
    }
    package func refresh() {
        func files(_ u: URL?) -> [URL] { (u.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []).filter { $0.pathExtension.lowercased() == "ini" } }
        let mine = files(Self.folder), names = Set(mine.map(\.lastPathComponent)), all = mine + files(Bundle.main.resourceURL?.appendingPathComponent("OmniRig")).filter { !names.contains($0.lastPathComponent) }
        models = RigModel.built + all.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }.map { RigModel(name: $0.deletingPathExtension().lastPathComponent, family: .file($0), baud: 9600) }
        let p = RigLink.ports(); if p != ports { ports = p }
    }
    package func start() { if on { restart() } }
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
    package func tune(_ kHz: Double?, _ m: KiwiMode?) { link.tune(hz: kHz.map { Int(($0 * 1000).rounded()) }, mode: m) }
    /// Copies the chosen files into the app's folder.
    package func add() {
        let l = Machine.host.pick(.omnirig, many: true, note: tr(.catPick)); if !l.isEmpty { take(l) }
    }
    package func take(_ l: [URL]) {
        fault = nil; try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        for u in l {
            do { _ = try OmniRigFile(u); let to = Self.folder.appendingPathComponent(u.lastPathComponent); if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: to) }; try FileManager.default.copyItem(at: u, to: to) }
            catch { fault = u.lastPathComponent + ": " + core("\(error)") }
        }
        refresh(); if fault == nil, let f = l.first { setup.model = "file:" + f.deletingPathExtension().lastPathComponent }
    }
    package var word: String {
        switch state { case .off: tr(.catOff); case .looking: tr(.connecting); case .on: reading.map { KiwiTune.show(Double($0.hz) / 1000) + " kHz " + $0.name } ?? tr(.connecting); case .failed(let w): core(w) }
    }
}
