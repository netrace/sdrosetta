import Foundation

/// DSC on VHF channel 70 (156.525 MHz, ITU-R M.493): the same calls as on short waves at 1200 baud, with tones at 1300 and 2100 Hz inside the FM audio.
final class DscVhf {
    private var stretch = Stretch(from: 2 * FS), turn = 0, keep: [Float] = [], base = 0, told: [(String, Double)] = [], id = 26_000_000
    private let fm = FmDiscriminator(rate: 24000, half: 1100), shape = Fir([Float](repeating: 1 / 16, count: 16))
    /// 8 kHz audio. A whole call lasts about half a second.
    func push(_ x: [Float], now: Double) -> [Reading] {
        let y = stretch.push(x); var i = y, q = y
        for k in y.indices { let a = 2 * Float.pi * 1700 * Float((turn + k) % 24000) / 24000; i[k] = y[k] * cos(a); q[k] = -y[k] * sin(a) }
        turn = (turn + y.count) % 24000
        let f = shape.push(fm.push(i, q)); var k = base & 1
        while k < f.count { keep.append(max(-1, min(1, f[k] / 400))); k += 2 }; base += f.count      // 12 kHz: ten samples per bit
        let end = now, calls = Dsc.scan(keep, 10), n = keep.count
        var out: [Reading] = []
        for c in calls.sorted(by: { $0.start < $1.start }) {
            let at = end - (Double(n) - c.start) / 12000
            guard !told.contains(where: { $0.0 == c.text && abs($0.1 - at) < 0.3 }) else { continue }
            told.append((c.text, at)); id += 1
            var r = Reading(id: id, mode: "DSC", start: at, freq: 1700, snr: nil, text: c.text, from: c.from, to: c.to, grid: nil); r.detail = c.detail; out.append(r)
        }
        told.removeAll { now - $0.1 > 20 }
        if keep.count > 9600 { keep.removeFirst(keep.count - 9600) }
        return out
    }
}
