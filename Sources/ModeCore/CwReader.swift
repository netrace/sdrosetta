import Foundation
import CWCore

/// Continuous text of an already recognised CW. The 10 s windows serve to find it; to read it the decoder
/// must listen without interruption, or at each window it loses speed and level and slow CW comes out in pieces.
final class CwReader {
    let id: Int
    private let d = CWDecoder(sampleRate: FS)
    private var done = ""
    /// `audio`: what has already gone by, up to this moment.
    init(id: Int, tone: Double, audio: [Float], trust: Bool = false) {
        self.id = id; d.trust = trust; d.lockedTone = tone
        d.onText = { [unowned self] in done = String((done + $0).suffix(1200)) }
        push(audio)
    }
    func push(_ x: [Float]) { for i in stride(from: 0, to: x.count, by: 800) { d.process(Array(x[i..<min(x.count, i + 800)])) } }
    /// Including the final part, still provisional.
    var text: String { (done + d.status.tentative).replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression) }
}
