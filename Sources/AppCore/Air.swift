import Foundation
import Observing
import ModeCore

/// A printed frame, numbered like NAVTEX bulletins.
package struct AirEntry: Identifiable {
    package let id: Int, stamp: String, kHz: Double?, msg: HfdlMessage
    package var top: String { "ZCZC \(String(format: "%03d", id))  \(stamp)" + (kHz.map { String(format: "  %.0f KHZ", $0) } ?? "") + "  \(msg.rate) BPS" }
    package var text: String { "\(top)\n\(msg.text)\nNNNN" }
}

/// Aircraft log. It stays when the frequency changes: only CLR empties it.
package final class AirBook: ObservableObject {
    package enum Page: String, CaseIterable { case traffic = "TRAFFIC", ground = "GND FREQ" }
    @Published package private(set) var log: [AirEntry] = []
    @Published package private(set) var fleet: [HfdlFlight] = []
    @Published package private(set) var ground: [HfdlStation] = []
    @Published package var page = Page.traffic
    @Published package var only: Int?            // shows only this aircraft's messages
    @Published package var problem: String?
    private var serial = 0

    package func add(_ m: HfdlMessage, stamp: String, kHz: Double?, fleet f: [HfdlFlight], ground g: [HfdlStation]) {
        serial += 1; log.append(AirEntry(id: serial, stamp: stamp, kHz: kHz, msg: m)); if log.count > 2000 { log.removeFirst(200) }
        fleet = f.sorted { $0.last > $1.last }; ground = g.sorted { $0.last > $1.last }
        if let o = only, !f.contains(where: { $0.id == o }) { only = nil }
    }
    package func clear() { log = []; fleet = []; ground = []; only = nil; serial = 0 }
    package var shown: [AirEntry] {
        guard let f = fleet.first(where: { $0.id == only }) else { return log }
        let k = [f.icao, f.reg, f.flight, f.code].compactMap { $0 }
        return log.filter { e in k.contains { e.msg.text.contains($0) } }
    }
    package var text: String { shown.map(\.text).joined(separator: "\n\n") }
    package func save() {
        guard let u = Machine.host.save(.text, name: "HFDL LOG.txt", note: nil) else { return }
        do { try (text + "\n").write(to: u, atomically: true, encoding: .utf8); problem = nil } catch { problem = error.localizedDescription.uppercased() }
    }
}
