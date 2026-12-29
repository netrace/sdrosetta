import Foundation

/// EDACS trunked networks, control channel at 9600 bit/s: which site it is and where its control channel sits.
/// The calls are not read: their numbers depend on the variant of the network, which the signal does not declare.
final class Edacs {
    let out = DigitalVoice.Out(); private let finder: SyncFinder, shape = Fir([Float](repeating: 0.2, count: 5)); private var good = 0, last = -1, told: DigitalCall?
    static let word = Array("313131313131313131313111333133133131313131313131").map { $0 == "1" ? Float(1) : -1 }
    init() { finder = SyncFinder(sps: 5, words: [.init(name: "EDACS", levels: Self.word, limit: 0.8, before: 0, after: 290)]) }
    func push(_ hz: [Float]) { finder.push(shape.push(hz)) { self.frame($0) } }
    static func check(_ d: Int) -> Int { var r = 0; for i in stride(from: 27, through: 0, by: -1) { let f = d >> i & 1 ^ r >> 11 & 1; r = r << 1 & 0xFFF; if f == 1 { r ^= 0x539 } }; return r }
    /// Three copies, the middle one turned over.
    private func message(_ h: SyncFinder.Hit, _ at: Int, _ sign: Float) -> Int? {
        var v = 0; for k in 0..<40 { v = v << 1 | ((finder.level(h, at + k) - finder.level(h, at + 40 + k) + finder.level(h, at + 80 + k)) * sign > 0 ? 1 : 0) }
        return v != 0 && Self.check(v >> 12) == v & 0xFFF ? v >> 12 : nil
    }
    private func frame(_ h: SyncFinder.Hit) {
        for s in [Float(1), -1] {
            guard let a = message(h, 48, s), let b = message(h, 168, s) else { continue }
            good += 1; if good > 1 { out.beat?("EDACS") }
            for m in [a, b] where m >> 19 == 0b111111010 {
                let site = m & 31, lcn = m >> 12 & 31; guard site == last else { last = site; continue }      // twice the same
                let c = DigitalCall(mode: "EDACS", key: "edacs", text: "Sito \(site) · canale di controllo \(lcn)", detail: "dati della rete"); if c != told { told = c; out.emit?(c) }
            }
            return
        }
    }
}
