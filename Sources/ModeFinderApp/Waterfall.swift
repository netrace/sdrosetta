import SwiftUI

/// Cascata: tempo dall'alto verso il basso, frequenza in orizzontale.
final class Waterfall: ObservableObject {
    static let rows = 160
    @Published private(set) var image: CGImage?
    private var px: [UInt32] = [], width = 0
    private var floorDB: Float = -60

    func add(_ new: [([Float], Float)]) {
        guard let w = new.first?.0.count else { return }
        if w != width { width = w; px = Array(repeating: 0xFF10_0808, count: w * Self.rows) }
        for (r, med) in new {
            floorDB += (floorDB - med).magnitude > 20 ? med - floorDB : 0.05 * (med - floorDB)
            let line = r.map { Self.color(($0 - floorDB - 3) / 32) }
            px.removeLast(w); px.insert(contentsOf: line, at: 0)
        }
        let data = px.withUnsafeBytes { Data($0) } as CFData
        image = CGDataProvider(data: data).flatMap {
            CGImage(width: w, height: Self.rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }
    private static func color(_ v: Float) -> UInt32 {
        let x = max(0, min(1, v))
        let r = min(1, max(0, 2.2 * x - 0.8)), g = min(1, max(0.03, 1.5 * x - 0.15)), b = min(1, 0.08 + (x < 0.5 ? 1.2 * x : 1.2 - 1.2 * x))
        return UInt32(r * 255) | UInt32(g * 255) << 8 | UInt32(b * 255) << 16 | 0xFF00_0000
    }
}
