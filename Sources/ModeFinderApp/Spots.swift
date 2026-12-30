import SwiftUI
import Combine
import ModeCore
import AppCore
import SpotCore

/// What the reporting is doing, in the Settings tab.
struct SpotState: View {
    @ObservedObject var link: SpotLink
    @ObservedObject var dial: DialModel
    @ObservedObject var model: Model
    var body: some View {
        if link.status.pskReporter.active || link.status.wsprnet.active {
            Section(tr(.spotState)) {
                if model.onKiwi { Label(tr(.spotKiwi), systemImage: "info.circle") }
                else if dial.tune == nil { Label(tr(.spotNoDial), systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.warn) }
                if link.status.pskReporter.active { site("PSK Reporter", link.status.pskReporter) }
                if link.status.wsprnet.active { site("WSPRnet", link.status.wsprnet) }
            }
        }
    }
    private func site(_ n: String, _ s: SpotStatus.Site) -> some View {
        Line(n) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(tr(.spotCount, s.sent, s.waiting)).monospacedDigit()
                if let p = s.problem { Text(core(p)).font(.callout).foregroundStyle(Color.warn) }
            }
        }
    }
}
