import Foundation
import CWCore

/// Testo continuo di un CW già riconosciuto. Le finestre di 10 s servono a trovarlo; per leggerlo il decodificatore
/// deve ascoltare di seguito, o a ogni finestra perde velocità e livello e un CW lento esce a pezzi.
final class CwReader {
    let id: Int
    private let d = CWDecoder(sampleRate: FS)
    private var done = ""
    /// `audio`: ciò che è già passato, fino a questo istante.
    init(id: Int, tone: Double, audio: [Float], trust: Bool = false) {
        self.id = id; d.trust = trust; d.lockedTone = tone
        d.onText = { [unowned self] in done = String((done + $0).suffix(1200)) }
        push(audio)
    }
    func push(_ x: [Float]) { for i in stride(from: 0, to: x.count, by: 800) { d.process(Array(x[i..<min(x.count, i + 800)])) } }
    /// Compresa la parte finale, ancora provvisoria.
    var text: String { (done + d.status.tentative).replacingOccurrences(of: " {2,}", with: " ", options: .regularExpression) }
}
