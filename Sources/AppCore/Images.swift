import Foundation
import Observing
import ModeCore

/// An SSTV or fax image, even half done. The engine sends it again with the same `id` and more rows.
package struct ImageEntry: Identifiable, Equatable {
    package var id: Int, mode: String, when: String, kHz: Double?
    package var width: Int, height: Int, rows: Int, color: Bool, pixels: [UInt8], done: Bool
    package static func == (a: ImageEntry, b: ImageEntry) -> Bool { a.id == b.id && a.rows == b.rows && a.done == b.done && a.height == b.height }
}
package final class ImageBook: ObservableObject {
    @Published package private(set) var list: [ImageEntry] = []
    @Published package var picked: Int?          // nil = the last one
    @Published package var problem: String?
    package private(set) var total = 0
    package func put(_ p: ImageEntry) {
        if let i = list.firstIndex(where: { $0.id == p.id }) { list[i] = p } else { list.append(p); total += 1; if list.count > 40 { list.removeFirst() } }
    }
    package func clear() { list = []; picked = nil; total = 0 }
    package var current: ImageEntry? { list.first { $0.id == picked } ?? list.last }
    package func save(_ p: ImageEntry) {
        guard let u = Machine.host.save(.png, name: "\(p.mode) \(p.when.replacingOccurrences(of: ":", with: "")).png", note: nil), let d = Machine.host.png(p) else { return }
        do {
            try d.write(to: u); problem = nil
        } catch { problem = error.localizedDescription }
    }
}
