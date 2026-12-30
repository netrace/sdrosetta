import Foundation
import Observing
import ModeCore

/// Waterfall: time from top to bottom, frequency horizontally.
package final class Waterfall: ObservableObject {
    package static let rows = 160
    /// Changes with every new line. `px`: rows from the top, one RGBX pixel per number, little-endian.
    @Published package private(set) var frame = 0
    package private(set) var px: [UInt32] = []
    package private(set) var width = 0
    private var floorDB: Float = -60

    package func add(_ new: [([Float], Float)]) {
        guard let w = new.first?.0.count else { return }
        if w != width { width = w; px = Array(repeating: 0xFF10_0808, count: w * Self.rows) }
        for (r, med) in new {
            floorDB += (floorDB - med).magnitude > 20 ? med - floorDB : 0.05 * (med - floorDB)
            let line = r.map { Self.color(($0 - floorDB - 3) / 32) }
            px.removeLast(w); px.insert(contentsOf: line, at: 0)
        }
        frame += 1
    }
    private static func color(_ v: Float) -> UInt32 {
        let x = max(0, min(1, v))
        let r = min(1, max(0, 2.2 * x - 0.8)), g = min(1, max(0.03, 1.5 * x - 0.15)), b = min(1, 0.08 + (x < 0.5 ? 1.2 * x : 1.2 - 1.2 * x))
        return UInt32(r * 255) | UInt32(g * 255) << 8 | UInt32(b * 255) << 16 | 0xFF00_0000
    }
}
