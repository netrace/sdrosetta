import Foundation

/// Packet at 9600 baud (G3RUH, also used by many amateur satellites): straight FSK, scrambled with x¹⁷ + x¹² + 1, then the same AX.25 frames as at 1200.
/// Five samples per bit and two estimates of the centre make ten readings side by side: a correct check decides.
final class Packet9600 {
    let out = DigitalVoice.Out()
    private struct Lane { var wire = 0, was = false, reg = 0, bits: [UInt8] = [], open = false }
    private let shape = Fir(Fir.low(5200, rate: 48000, taps: 15)), sps = 5, look = 500
    private var lanes = [Lane](repeating: Lane(), count: 10), wave = [Float](repeating: 0, count: 500), sums: [Double] = [], at = 0, told: [(bytes: [UInt8], at: Int)] = [], serial = 0
    func push(_ hz: [Float]) {
        wave += shape.push(hz); let n = wave.count - look; guard n > look else { return }
        // centre of the signal: the average of what comes and the average of what has been
        sums = [0]; sums.reserveCapacity(wave.count + 1); for v in wave { sums.append(sums.last! + Double(max(-9000, min(9000, v)))) }
        for i in look..<n {
            let p = (at + i) % sps, x = wave[i], next = Float((sums[i + look] - sums[i]) / Double(look)), before = Float((sums[i] - sums[i - look]) / Double(look))
            bit(p, x > next, at + i); bit(p + sps, x > before, at + i)
        }
        let done = n - look; wave.removeFirst(done); at += done
    }
    private func bit(_ k: Int, _ v: Bool, _ t: Int) {
        lanes[k].wire = lanes[k].wire << 1 | (v ? 1 : 0)
        let w = lanes[k].wire, plain = (w ^ w >> 12 ^ w >> 17) & 1 == 1, b: UInt8 = plain == lanes[k].was ? 1 : 0
        lanes[k].was = plain; lanes[k].reg = (lanes[k].reg << 1 | Int(b)) & 0xFF
        let r = lanes[k].reg
        if r == 0x7E { if lanes[k].open, lanes[k].bits.count >= 7 + 136 { frame(Array(lanes[k].bits.dropLast(7)), t) }; lanes[k].bits = []; lanes[k].open = true; return }
        if r & 0x7F == 0x7F { lanes[k].open = false; lanes[k].bits = [] }
        if lanes[k].open { if r & 0x3F == 0x3E { return }; lanes[k].bits.append(b); if lanes[k].bits.count > 9000 { lanes[k].open = false; lanes[k].bits = [] } }
    }
    private func frame(_ b: [UInt8], _ t: Int) {
        guard b.count % 8 == 0 else { return }
        let d = stride(from: 0, to: b.count, by: 8).map { i in (0..<8).reduce(UInt8(0)) { $0 | b[i + $1] << $1 } }
        guard d.count >= 17, Ax25.crc(d), let a = Ax25(d) else { return }
        told.removeAll { t - $0.at > 4800 }; guard !told.contains(where: { $0.bytes == d }) else { return }; told.append((d, t))
        out.beat?("Packet 9600"); serial += 1; let r = a.readable
        out.emit?(DigitalCall(mode: "Packet 9600", key: "g3ruh\(serial)", from: a.from, to: r.to, text: r.text, done: true, grid: r.grid))
    }
}
