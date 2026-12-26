import Foundation

/// MT63, PSK with error correction and Throb: search and readers, to keep the hook in `Detector` short.
enum Multi {
    static func handles(_ m: String) -> Bool { m.hasPrefix("MT63-") || PskR.plan(m) != nil || Throb.plan(m) != nil }
    /// `recent` gives the last seconds of audio: Throb is too slow for the usual window.
    static func find(_ x: [Float], _ psd: Psd, recent: (Double) -> [Float]) -> [Hit] {
        // a pulse radar also has 64 carriers in phase: the name is given only if the letters make sense
        var m = Mt63.find(x, psd)
        if let h = m.first {
            let audio = recent(30); m = []
            if let r = Mt63Reader(h, id: 0, audio: audio, now: audio.count) { m = [h]; m[0].mode = r.mode; m[0].certainty = .verified; m[0].detail = "testo letto" }
        }
        return m + (m.isEmpty ? PskR.find(x, psd) + Throb.find(recent(30), psd) : [])
    }
    static func reader(_ h: Hit, id: Int, audio: [Float], now: Int) -> LiveText? {
        if h.mode.hasPrefix("MT63-") { return Mt63Reader(h, id: id, audio: audio, now: now) }
        return PskR.plan(h.mode) != nil ? PskRReader(h, id: id, audio: audio, now: now) : ThrobReader(h, id: id, audio: audio, now: now)
    }
    /// The reader knows the exact name, and what another recogniser finds inside its band is a piece of the same signal.
    static func settle(_ hits: inout [Hit], _ live: [LiveText]) {
        for o in live where handles(o.mode) && !o.over {
            guard let i = hits.firstIndex(where: { handles($0.mode) && $0.mode.prefix(4) == o.mode.prefix(4) && $0.lo < o.band.1 && $0.hi > o.band.0 }) else { continue }
            hits[i].mode = o.mode; hits[i].certainty = .verified; hits[i].detail = "testo letto"; hits[i].score = 2; hits[i].lo = o.band.0; hits[i].hi = o.band.1
        }
    }
}
