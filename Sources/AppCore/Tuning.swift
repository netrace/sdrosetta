import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Observing
import ModeCore

/// Choices of the KiwiSDR popup.
package final class KiwiModel: ObservableObject {
    @Published package var tune: KiwiTune { didSet { if tune != oldValue { store(); schedule(oldValue) } } }
    @Published package var freqText = ""
    @Published package var search: String { didSet { UserDefaults.standard.set(search, forKey: "kiwiSearch") } }
    @Published package var open = false
    @Published package var step = 1.0
    @Published package private(set) var servers: [KiwiServer] = []
    @Published package private(set) var loading = false
    @Published package private(set) var listError: String?
    @Published package private(set) var now: String?                // free slots asked of the chosen receiver
    @Published package private(set) var closed = false              // the chosen receiver does not accept programs, or is full
    @Published package var kind: KiwiTune.Kind { didSet { if kind != oldValue { listError = nil; load() } } }      // list on show
    @Published package private(set) var web: [WebServer] = []
    @Published package var band: OpenBand?                          // what the connected OpenWebRX is receiving
    @Published package private(set) var sticks: [StickSource.Attached] = []       // RTL-SDR sticks plugged in now
    package var fresh = false                                       // receiver just chosen: it may start on its own frequency
    package var changed: ((KiwiTune, KiwiTune) -> Void)?, pickBand: ((String) -> Void)?
    private var pending: DispatchWorkItem?, sent: KiwiTune

    package init() {
        let d = UserDefaults.standard
        var t = d.data(forKey: "kiwi").flatMap { try? JSONDecoder().decode(KiwiTune.self, from: $0) } ?? KiwiTune()
        if !t.limits.contains(t.kHz) { t.kHz = 14074 }
        tune = t; sent = t; kind = t.kind; search = d.string(forKey: "kiwiSearch") ?? ""
        t = settle(t.kHz, t); tune = t; sent = t          // saved before version 2.9, when 518 was taken literally
        showFreq()
    }
    private func store() { UserDefaults.standard.set(try? JSONEncoder().encode(tune), forKey: "kiwi") }
    /// Quick changes (tuning steps) are grouped.
    private func schedule(_ old: KiwiTune) {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in guard let self else { return }; let o = sent; sent = tune; changed?(tune, o) }
        pending = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
    }
    package func showFreq() { freqText = KiwiTune.show(tune.kHz) }
    package func commitFreq() { if let v = KiwiTune.parse(freqText, limits: tune.limits, band: band.map { $0.lo...max($0.lo, $0.hi) }), v != tune.kHz { tune = settle(v, tune) }; showFreq() }
    /// 518 is where NAVTEX is, not what to set on the radio: the receiver goes 1 kHz below. The steps do not pass through here, so any frequency can still be reached.
    private func settle(_ kHz: Double, _ old: KiwiTune) -> KiwiTune {
        var t = old; t.kHz = kHz; centred = nil
        if t.mode != .cw, t.mode != .fm, let f = KnownFrequency.centred(kHz) { t.kHz = f.dial; t.mode = .usb; t.lo = min(t.lo, 300); t.hi = max(t.hi, 2700); centred = f }
        return t
    }
    /// Shown under the field while the receiver is where this put it.
    @Published package private(set) var centred: KnownFrequency?
    package func move(_ d: Double) { commitFreq(); tune.kHz = min(tune.limits.upperBound, max(tune.limits.lowerBound, ((tune.kHz + d) * 100).rounded() / 100)); showFreq() }
    package func apply(_ kHz: Double, _ mode: KiwiMode) { var t = tune; t.kHz = kHz; t.mode = mode; t.lo = 200; t.hi = 3200; tune = t; showFreq() }

    /// Tuning already done by the receiver.
    package func follow(_ t: KiwiTune) { pending?.cancel(); sent = t; tune = t; pending?.cancel(); showFreq() }
    /// OpenWebRX or WebSDR, the nearest first if the user's locator is known.
    package var foundWeb: [(server: WebServer, km: Int?)] {
        let w = search.lowercased().split(separator: " "), g = Prefs.shared.goodGrid
        return web.filter { s in guard s.kind == kind else { return false }; let t = "\(s.name) \(s.url)".lowercased(); return w.allSatisfy { t.contains($0) } }
            .map { s in (s, g.flatMap { s.km(from: $0) }) }.sorted { ($0.1 ?? 0, WebServer.tidy($0.0.name).lowercased()) < ($1.1 ?? 0, WebServer.tidy($1.0.name).lowercased()) }
    }
    package var found: [KiwiServer] {
        let w = search.lowercased().split(separator: " ")
        return servers.filter { s in let t = "\(s.place) \(s.name) \(s.antenna) \(s.url)".lowercased(); return w.allSatisfy { t.contains($0) } }
            .sorted { ($0.free > 0 ? 1 : 0, $0.snr) > ($1.free > 0 ? 1 : 0, $1.snr) }
    }
    /// An address typed by hand in the search box.
    package var typed: String? {
        if kind == .stick { let w = search.trimmingCharacters(in: .whitespaces); return w.contains(".") || w.contains(":") ? w : nil }
        guard search.contains("."), !search.contains(" "), search.contains(":") || search.contains("/") || (kind == .kiwi ? found.isEmpty : foundWeb.isEmpty) else { return nil }
        var t = KiwiTune(); t.kind = kind; t.url = search; return t.base?.absoluteString
    }
    package func choose(_ url: String, _ name: String) { 
        guard url != tune.url || kind != tune.kind else { return }
        var t = tune; t.kind = kind; t.url = url; t.name = name; if !t.limits.contains(t.kHz) { t.kHz = 14074; t.mode = .usb }
        band = nil; fresh = true; tune = t; showFreq(); check()
    }

    private var watch: AnyObject?
    /// Keeps the list of the sticks up to date as they are plugged in and removed.
    package func watchSticks() { watch = Machine.host.watchUsb { [weak self] in self?.findSticks() } }
    private func findSticks() { DispatchQueue.global().async { let l = StickSource.attached(); DispatchQueue.main.async { if l != self.sticks { self.sticks = l } } } }
    /// The stick in use, if it is one of those plugged in.
    package var stick: StickSource.Attached? { tune.kind != .stick ? nil : tune.url == "usb" ? sticks.first : sticks.first { $0.url == tune.url } }
    package func choose(_ s: StickSource.Attached) { kind = .stick; if tune.kind != .stick || (tune.url != s.url && stick != s) { choose(s.url, s.name) } }
    /// The choices made so far are what the listening about to start will use: no second start.
    package func absorb() { pending?.cancel(); sent = tune }

    package func load(force: Bool = false) {
        check()
        if kind == .stick { findSticks(); return }
        guard !loading, force || (kind == .kiwi ? servers.isEmpty : web.isEmpty) else { return }
        if kind != .kiwi { loadWeb(); return }
        loading = true; listError = nil
        URLSession.shared.dataTask(with: URLRequest(url: KiwiServer.listURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)) { d, _, e in
            let l = d.map(KiwiServer.parse) ?? []
            DispatchQueue.main.async {
                self.loading = false
                if l.isEmpty { self.listError = tr(.listFailed, e?.localizedDescription ?? tr(.badAnswer)) } else { self.servers = l }
                if self.kind != .kiwi, self.kind != .stick { self.load() }
            }
        }.resume()
    }
    private func loadWeb() {
        loading = true; listError = nil
        URLSession.shared.dataTask(with: URLRequest(url: WebServer.listURL, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 25)) { d, _, e in
            let l = d.map(WebServer.parse) ?? []
            DispatchQueue.main.async {
                self.loading = false
                if l.isEmpty { self.listError = tr(.listFailed, e?.localizedDescription ?? tr(.badAnswer)) } else { self.web = l }
                if self.kind == .kiwi { self.load() }
            }
        }.resume()
    }
    package func check() {
        now = nil; closed = false
        guard tune.kind == .kiwi, let b = tune.base else { return }
        let u = tune.url
        URLSession.shared.dataTask(with: URLRequest(url: b.appendingPathComponent("status"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)) { d, _, _ in
            let s = d.flatMap(KiwiServer.status)
            DispatchQueue.main.async {
                guard u == self.tune.url else { return }
                guard let s else { self.now = tr(.nowSilent); return }
                if s.users >= s.max, s.apps != 0 { self.now = tr(.nowFull); self.closed = true; return }
                if s.apps == 0 { self.now = tr(.browserOnly); self.closed = true; return }
                self.now = tr(.nowFree, s.max - s.users, s.max) + (s.apps.map { $0 < s.max ? " " + tr(.maxApps, $0) : "" } ?? "")
            }
        }.resume()
    }
}
