import SwiftUI
import ModeCore
import AppCore

/// Colours readable on both light and dark.
extension Color {
    private static func pair(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
    static let good = pair(NSColor(srgbRed: 0.05, green: 0.45, blue: 0.16, alpha: 1), NSColor(srgbRed: 0.35, green: 0.85, blue: 0.45, alpha: 1))
    static let warn = pair(NSColor(srgbRed: 0.66, green: 0.33, blue: 0, alpha: 1), NSColor(srgbRed: 1, green: 0.67, blue: 0.25, alpha: 1))
}
extension Certainty {
    var color: Color { [Color.secondary, .warn, .good][rawValue] }
    var onDark: Color { [Color(white: 0.65), .orange, .green][rawValue] }      // on the waterfall, dark in every theme
    var icon: String { ["questionmark.circle", "circle.lefthalf.filled", "checkmark.circle.fill"][rawValue] }
}
