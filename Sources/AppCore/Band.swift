import Foundation
import Observing
import ModeCore

/// Hand-picked band on the waterfall and mode to impose on it.
package final class BandModel: ObservableObject {
    package struct Band: Equatable { package var lo: Double, hi: Double; package var width: Double { hi - lo }; package init(lo: Double, hi: Double) { self.lo = lo; self.hi = hi } }
    @Published package var band: Band?
    @Published package var mode: String?                    // nil: find it yourself
    @Published package private(set) var on = false
    @Published package private(set) var state = ForcedReader.State.searching
    @Published package private(set) var text = ""
    @Published package private(set) var picture = false
    @Published package var mute = false                     // no language to transcribe a voice with
    package private(set) var id = 5_000_001
    /// Starts or stops the reader in the engine.
    package var start: ((Int, String?, Double, Double) -> Void)?, stop: (() -> Void)?
    package static let least = 20.0, limits = ModeDetector.specLow...ModeDetector.specHigh

    package func clip(_ b: Band) -> Band {
        let w = min(max(b.width, Self.least), Self.limits.upperBound - Self.limits.lowerBound), lo = min(max(b.lo, Self.limits.lowerBound), Self.limits.upperBound - w)
        return Band(lo: lo.rounded(), hi: (lo + w).rounded())
    }
    /// A new band is a new job: the text of the previous one stays among the texts.
    package func pick(_ b: Band, mode m: String?) { halt(); band = clip(b); mode = m }
    package func pick(_ s: Signal) { let h = s.hit, m = max(8, 0.06 * (h.hi - h.lo)); pick(Band(lo: h.lo - m, hi: h.hi + m), mode: ForcedReader.offer(h.mode)) }
    /// A click on a plausible mode: the signal's band, that mode, and reading starts at once.
    package func attempt(_ s: Signal, _ m: String) { let b = Plausibili.band(s.hit, m); pick(Band(lo: b.lo, hi: b.hi), mode: m); go() }
    /// The plausible modes for what is in the band; if there is no recognised signal there, the width decides.
    package func likely(_ signals: [Signal]) -> [Likely] {
        guard let b = band else { return [] }
        func shared(_ s: Signal) -> Double { max(0, min(b.hi, s.hit.hi) - max(b.lo, s.hit.lo)) / max(b.width, s.hit.hi - s.hit.lo) }
        guard let s = signals.filter({ shared($0) > 0.3 }).max(by: { shared($0) < shared($1) }) else { return Plausibili.list(mode: nil, width: b.width, heard: []) }
        let own = ForcedReader.offer(s.hit.mode).map { [Likely(mode: $0, heard: true)] } ?? []
        return own + s.likely
    }
    package func go() { guard let b = band else { return }; if !on { id += 1 }; on = true; text = ""; picture = false; state = .searching; start?(id, mode, b.lo, b.hi) }
    package func halt() { if on { on = false; stop?() }; text = ""; picture = false }
    package func close() { halt(); band = nil }
    /// After correcting the edges or the mode while reading, it restarts from the same audio.
    package func changed() { if on { go() } }
    package func heard(_ s: ForcedReader.State) { if on, s != state { state = s } }
    package func heard(_ t: String) { if on, t != text { text = t } }
    /// A stretch of voice transcribed from the band.
    package func said(_ t: String) { if on, voiced { text += (text.isEmpty ? "" : " ") + t } }
    /// The band is being read as voice, by choice or because one was found there.
    package var voiced: Bool { if ForcedReader.voice(mode) != nil { return true }; if mode == nil, case .reading(let m) = state { return ForcedReader.voice(m) != nil }; return false }
    package func seen() { if on, !picture { picture = true } }
    /// Listening has started over: the band stays drawn, the reading does not.
    package func forget() { on = false; text = ""; picture = false }
}
