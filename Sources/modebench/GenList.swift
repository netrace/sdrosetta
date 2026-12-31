import Foundation
@testable import ModeCore

/// Signals for scripts/log.sh: `--list-signals OUT.wav`. Strong, with invented callsigns that stay valid without their last letters; in PACTOR each is cut by the end of a packet and is the last word.
/// STANAG 4285, whose text names a station that must not be listed; then a PACTOR-1 link, whose end is heard (OH1TST), a PACTOR-1 broadcast with only idle after
/// the callsign (OH2TST: it must not be listed, a fade looks the same), and PACTOR-3 with a new line after it (OH3TST).
func listSignals(_ out: String) {
    var r = RNG(s: 5), y = [Float](repeating: 0, count: 65 * 8000), at = 0
    func put(_ x: [Float], _ from: Int) { let g = 0.2 / max(1e-9, (x.reduce(0) { $0 + $1 * $1 } / Float(x.count)).squareRoot()); for i in x.indices where from + i < y.count { y[from + i] += g * x[i] } }
    func five(_ t: String) -> [UInt8] {
        var o: [UInt8] = [], figures = false
        func send(_ v: Int) { o.append(0); for j in 0..<5 { o.append(UInt8(v >> j & 1)) }; o.append(1) }
        for c in t {
            if c.isNumber != figures, c != " ", c != "|" { figures.toggle(); send(figures ? 27 : 31) }
            if c == "|" { o += [UInt8](repeating: 1, count: 20); continue }      // idle: from here the reader finds where the characters begin
            send((figures ? Fsk.figs : Fsk.ltrs).firstIndex(of: c)!)
        }
        return o
    }
    // first and from the first instant: noise before it would count as wrong characters and hide the text
    let army = Array(StanagProbe.make(five(String(repeating: "CQ DE OH4TST OH4TST THE QUICK BROWN FOX |", count: 40)), plan: 3, fc: 1735).prefix(30 * 8000)); put(army, at); at += army.count + 8000
    let link = pactorWave("CQ CQ CQ DE OH1TST", to: "IK0TST", baud: 100, huff: false, fec: false, fc: 1000) + pactorPieces(["\u{4}", "\u{4}"], huff: false, fc: 1000), cast = pactorWave("CQ CQ CQ DE OH2TST", to: "", baud: 100, huff: false, fec: true, fc: 2000)
    put(link, at); put(cast, at); at += max(link.count, cast.count) + 8000
    let three = GenPactor3.make("HI DE OH3TST\r\u{1E}\u{1E}", level: 0, long: false, packets: 3).x; put(three, at); at += three.count + 8000
    y = Array(y.prefix(at + 7 * 8000)); for i in y.indices { y[i] += 0.01 * Float(r.g()) }
    try! WavFile.save(y, rate: fs, to: URL(fileURLWithPath: out))
}
