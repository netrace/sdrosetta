import Foundation

/// MT63, PSK con correzione e Throb: ricerca e lettori, per tenere breve l'aggancio in `Detector`.
enum Multi {
    static func handles(_ m: String) -> Bool { m.hasPrefix("MT63-") || PskR.plan(m) != nil || Throb.plan(m) != nil }
    /// `recent` dà gli ultimi secondi di audio: il Throb è troppo lento per la finestra solita.
    static func find(_ x: [Float], _ psd: Psd, recent: (Double) -> [Float]) -> [Hit] {
        // 64 portanti in fase le ha anche un radar a impulsi: il nome si dà solo se tornano le lettere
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
    /// Il lettore sa il nome esatto, e ciò che trova un altro riconoscitore dentro la sua banda è un pezzo dello stesso segnale.
    static func settle(_ hits: inout [Hit], _ live: [LiveText]) {
        for o in live where handles(o.mode) && !o.over {
            guard let i = hits.firstIndex(where: { handles($0.mode) && $0.mode.prefix(4) == o.mode.prefix(4) && $0.lo < o.band.1 && $0.hi > o.band.0 }) else { continue }
            hits[i].mode = o.mode; hits[i].certainty = .verified; hits[i].detail = "testo letto"; hits[i].score = 2; hits[i].lo = o.band.0; hits[i].hi = o.band.1
        }
    }
}
