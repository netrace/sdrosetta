#if canImport(CoreGraphics)
import Foundation
import AVFoundation
import CoreGraphics
import CoreText
@testable import ModeCore

/// `--showcase FOLDER [voice.wav]`: sample signals for the pictures in the README. Everything is invented; the callsigns end in DEMO or TEST.
/// The signals are real modulation: the app decodes them like any other audio.
enum Showcase {
    static func long(_ to: String?, _ from: String, _ end: Int = 0) -> [UInt8] {      // FT8 type 4: a callsign written in full
        func bits(_ v: UInt64, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> UInt64(n - 1 - $0) & 1) } }
        let an = Array(" 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ/"), pad = String(repeating: " ", count: 11 - from.count) + from
        let c = pad.reduce(UInt64(0)) { $0 * 38 + UInt64(an.firstIndex(of: $1)!) }
        return bits(to.map { UInt64(FtText.hash($0) >> 10) } ?? 0, 12) + bits(c, 58) + [0] + bits(UInt64(end), 2) + [to == nil ? 1 : 0] + bits(4, 3)
    }
    static func ft8(_ p: [UInt8], _ f: Double) -> [Float] { FtDecoder.wave(FtCode.tones(FtCode.encode(p), ft4: false), sym: 1280, f: f, space: 6.25, bt: 2).cos }

    static func save(_ x: [Float], _ path: String) {
        let g = 0.5 / max(0.001, x.map(abs).max() ?? 1), b = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: fs, channels: 1)!, frameCapacity: AVAudioFrameCount(x.count))!
        b.frameLength = AVAudioFrameCount(x.count); for i in x.indices { b.floatChannelData![0][i] = x[i] * g }
        let f = try! AVAudioFile(forWriting: URL(fileURLWithPath: path), settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: fs, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
        try! f.write(from: b)
    }
    /// Test card: sunset, mountains and an antenna. Drawn here, so it belongs to nobody else.
    static func card() -> [UInt8] {
        let w = 320, h = 256; var p = [UInt8](repeating: 0, count: w * h * 4); let s = CGColorSpaceCreateDeviceRGB()
        let c = CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: s, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        func col(_ r: Double, _ g: Double, _ b: Double) -> CGColor { CGColor(colorSpace: s, components: [r, g, b, 1])! }
        c.drawLinearGradient(CGGradient(colorsSpace: s, colors: [col(1, 0.62, 0.25), col(0.93, 0.33, 0.42), col(0.16, 0.13, 0.42)] as CFArray, locations: [0, 0.45, 1])!, start: CGPoint(x: 0, y: 70), end: CGPoint(x: 0, y: 256), options: [.drawsBeforeStartLocation])
        c.setFillColor(col(1, 0.9, 0.55)); c.fillEllipse(in: CGRect(x: 196, y: 76, width: 58, height: 58))
        func hill(_ k: CGColor, _ q: [(Double, Double)]) { c.setFillColor(k); c.move(to: .zero); for (x, y) in q { c.addLine(to: CGPoint(x: x, y: y)) }; c.addLine(to: CGPoint(x: 320, y: 0)); c.fillPath() }
        hill(col(0.42, 0.2, 0.42), [(0, 92), (50, 118), (96, 88), (150, 122), (214, 84), (262, 112), (320, 80)])
        hill(col(0.12, 0.1, 0.24), [(0, 58), (70, 74), (140, 52), (230, 70), (320, 46)])
        c.setStrokeColor(col(0.05, 0.05, 0.12)); c.setLineWidth(3)
        for (a, b) in [((72.0, 60.0), (84.0, 196.0)), ((96, 60), (84, 196)), ((74, 90), (93, 112)), ((94, 90), (77, 112)), ((78, 122), (90, 142)), ((90, 122), (79, 142)), ((40, 196), (128, 196)), ((46, 184), (46, 208)), ((66, 186), (66, 206)), ((104, 187), (104, 205)), ((122, 188), (122, 204))] {
            c.move(to: CGPoint(x: a.0, y: a.1)); c.addLine(to: CGPoint(x: b.0, y: b.1)); c.strokePath() }
        func text(_ t: String, _ size: Double, _ x: Double, _ y: Double) {
            let a = [kCTFontAttributeName: CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size, nil), kCTForegroundColorAttributeName: col(1, 1, 1)] as CFDictionary
            c.textPosition = CGPoint(x: x, y: y); CTLineDraw(CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, t as CFString, a)!), c)
        }
        text("CQ SSTV", 30, 150, 214); text("DL0DEMO", 34, 18, 14); text("sample", 16, 250, 14)
        return p
    }
    static func martin() -> [Float] {
        let p = card(); var q: [(Double, Double)] = [(1500, 0.5), (1900, 0.3), (1200, 0.01), (1900, 0.3), (1200, 0.03)]
        for j in 0..<7 { q.append((44 >> j & 1 == 1 ? 1100 : 1300, 0.03)) }; q.append((1100, 0.03)); q.append((1200, 0.03))
        for y in 0..<256 { q.append((1200, 0.004862)); q.append((1500, 0.000572))
            for k in [1, 2, 0] { for x in 0..<320 { q.append((1500 + 800 * Double(p[(y * 320 + x) * 4 + k]) / 255, 0.0004576)) }; q.append((1500, 0.000572)) } }
        return fsk(q + [(1500, 1)])
    }
    static func run(_ dir: String) {
        var r = RNG(s: 11)
        func mix(_ d: Double, _ parts: [([Float], Double, Double)], noise: Double) -> [Float] {
            var x = (0..<Int(d * fs)).map { _ in Float(noise * r.g()) }
            for (y, a, at) in parts { let o = Int(at * fs); for i in y.indices where i + o < x.count { x[i + o] += Float(a) * y[i] } }
            return x
        }
        // FT8: two groups that take turns, as on the air
        let even: [(String?, String, Int, Double, Double)] = [(nil, "DL0DEMO", 0, 520, 1), (nil, "EA4DEMO", 0, 812, 0.5), (nil, "OH1TEST", 0, 1105, 0.22), ("SM5TEST", "F4DEMO", 3, 1390, 0.7), (nil, "JA1DEMO", 0, 1702, 0.12), ("PA0TEST", "G4TEST", 1, 1960, 0.4), (nil, "SP9DEMO", 0, 2235, 0.8), (nil, "VK2TEST", 0, 2610, 0.09)]
        let odd: [(String?, String, Int, Double, Double)] = [("DL0DEMO", "IK0TEST", 0, 655, 0.9), ("EA4DEMO", "OE3TEST", 0, 960, 0.35), ("F4DEMO", "SM5TEST", 2, 1250, 0.6), (nil, "K1DEMO", 0, 1548, 0.16), ("G4TEST", "PA0TEST", 2, 1835, 0.45), (nil, "LZ1DEMO", 0, 2098, 0.5), ("SP9DEMO", "HB9TEST", 0, 2390, 0.3), (nil, "PY2TEST", 0, 2760, 0.11)]
        var p: [([Float], Double, Double)] = []
        for k in 0..<4 { for (to, from, e, f, a) in k % 2 == 0 ? even : odd { p.append((ft8(long(to, from, e), f), a, 0.6 + 15 * Double(k) + 0.25 * r.u())) } }
        save(mix(61, p, noise: 0.35), dir + "/ft8.wav")
        // texts
        quotes = "CQ CQ CQ DE EA4DEMO EA4DEMO PSE K  DE EA4DEMO UR RST 599 599 NAME PAU QTH MADRID ANT DIPOLE WX SUNNY 73  "; let a = cw(700, 22, 58, &r)
        quotes = "CQ CQ CQ DE DL0DEMO DL0DEMO DL0DEMO PSE K  THANKS FOR THE CALL. YOUR RST IS 599. MY NAME IS ANNA, QTH BERLIN. RIG 50 WATTS, ANTENNA DIPOLE.  "; let b = psk(1150, 31.25, 58, mode: 0, &r)
        quotes = "RYRYRYRY THE QUICK BROWN FOX JUMPS OVER THE LAZY DOG DE F4DEMO F4DEMO  WEATHER REPORT SAMPLE: WIND WEST 12 KT, SEA SLIGHT, VISIBILITY GOOD.  "; let c = rtty(1750, 45.45, 170, 58, inv: false, &r)
        quotes = "CQ CQ CQ DE OH1TEST OH1TEST OH1TEST. HELLO FROM HELSINKI, THIS IS A SAMPLE TEXT SENT WITH OLIVIA.  "; let d = olivia(2400, 8, 250, 58, contestia: false, &r)
        save(mix(60, [(a, 0.8, 0.5), (b, 0.8, 0.5), (c, 0.9, 0.5), (d, 0.8, 0.5)], noise: 0.12), dir + "/testi.wav")
        save(mix(118, [(martin(), 1, 1)], noise: 0.05), dir + "/sstv.wav")
    }
}
#endif
