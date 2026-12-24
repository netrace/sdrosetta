import Foundation
import CWCore

/// Righe della cascata. Sta fuori dal riconoscitore: chi disegna non deve aspettare un'analisi che dura anche un secondo.
public final class SpectrumFeed {
    public let rate: Double
    public var passband = 0.0                    // larghezza misurata dal riconoscitore, o quella del filtro; 0 = ignota
    public var onRow: (([Float], Float) -> Void)?       // riga in dB e fondo
    private let resampler: Resampler, spec = Spec(2048), win = hann(1024)
    private var x: [Float] = []
    public init(sampleRate: Double) { rate = sampleRate; resampler = Resampler(inRate: sampleRate) }

    public func process(_ s: [Float]) {
        s.withUnsafeBufferPointer { resampler.process($0) { self.x.append($0) } }
        var at = 0
        while at + 1024 <= x.count {
            let p = x.withUnsafeBufferPointer { spec.power($0.baseAddress! + at, 1024, window: win) }
            let a = Int(ModeDetector.specLow / spec.hz), b = Int(ModeDetector.specHigh / spec.hz)
            let db = p[a...b].map { 10 * log10($0 + 1e-14) }
            // il fondo si legge dentro il passabanda: con un filtro stretto quasi tutta la riga è muta e il resto diventerebbe tutto giallo
            let open = passband > 0 ? min(1, passband / (ModeDetector.specHigh - ModeDetector.specLow)) : 1
            onRow?(db, db.pct(max(0.3, 1 - 0.7 * open))); at += 512
        }
        x.removeFirst(at)
    }
}
