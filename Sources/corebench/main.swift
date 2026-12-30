import Foundation
import ModeCore
import AppCore

// The app without its windows: corebench FILE.wav [--fake-radio kHz] [--language it|en] listens to a file in real time and writes the
// lists the interface would show. It proves that AppCore stands by itself, on a computer with no sound card too.

final class Bare: AppHost {
    final class Deaf: SoundIn {
        var channel = ChannelChoice.mix, onSamples: (([Float], Double) -> Void)?, onChange: (() -> Void)?, onFault: ((String?) -> Void)?
        func inputs() -> [SoundInput] { [] }
        var usual: String? { nil }
        var allowed: Bool { false }
        func ask(_ f: @escaping (Bool) -> Void) { f(false) }
        func start(_ id: String) -> Bool { false }
        func stop() {}
    }
    final class Mute: SoundOut {
        var volume: Float = 0, played = 0
        func play(_ x: [Float], _ rate: Double, spare: Double, most: Double) { played += x.count }
        func start() {}
        func stop() {}
    }
    /// 16 bit WAV.
    final class Wav: SoundFile {
        let rate: Double, channels: Int
        private var x: [Float] = [], at = 0
        init(_ u: URL) throws {
            let d = [UInt8](try Data(contentsOf: u))
            func n(_ i: Int, _ k: Int) -> Int { (0..<k).reduce(0) { $0 | Int(d[i + $1]) << (8 * $1) } }
            var i = 12, r = 0.0, c = 0
            while i + 8 <= d.count {
                let l = min(n(i + 4, 4), d.count - i - 8), k = String(decoding: d[i..<i + 4], as: UTF8.self)
                if k == "fmt ", l >= 16 { c = n(i + 10, 2); r = Double(n(i + 12, 4)); if n(i + 22, 2) != 16 { c = 0 } }
                if k == "data" { x = stride(from: i + 8, to: i + 7 + l, by: 2).map { Float(Int16(truncatingIfNeeded: n($0, 2))) / 32768 } }
                i += 8 + l + l % 2
            }
            guard c > 0, r > 0, !x.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            rate = r; channels = c
        }
        func next(_ frames: Int) -> [Float]? { let e = min(x.count, at + frames * channels); guard e > at else { return nil }; defer { at = e }; return Array(x[at..<e]) }
    }
    func soundIn(_ q: DispatchQueue) -> SoundIn { Deaf() }
    func soundOut() -> SoundOut { Mute() }
    func page(_ q: DispatchQueue) -> PageSource? { nil }
    func read(_ u: URL) throws -> SoundFile { try Wav(u) }
    func save(_ kind: FileKind, name: String, note: String?) -> URL? { nil }
    func pick(_ kind: FileKind, many: Bool, note: String?) -> [URL] { [] }
    func show(folder: URL) {}
    func show(file: URL) {}
    func raise() {}
    func stayAwake(_ why: String?) {}
    func watchUsb(_ f: @escaping () -> Void) -> AnyObject? { nil }
    func dress(_ l: Prefs.Look) {}
    func png(_ p: ImageEntry) -> Data? { nil }
}

let a = CommandLine.arguments
guard a.count > 1 else { print("corebench FILE.wav [--fake-radio kHz] [--language it|en]"); exit(1) }
Machine.host = Bare()
if let i = a.firstIndex(of: "--language"), i + 1 < a.count, let l = Lang(rawValue: a[i + 1]) { Prefs.shared.language = l }
let m = Model()
// the user's list is never touched: this program has a folder of its own, emptied here
m.book.clear(); m.play(URL(fileURLWithPath: a[1]))
if let e = m.message { print(e); exit(1) }
func report() {
    print("== \(tr(.signals))"); for s in m.visible { print("\(s.hit.certainty.label)  \(core(s.hit.mode))  \(num(s.hit.center)) Hz") }
    print("== \(tr(.messages)) \(m.ft.total)\n\(m.ft.text)\n== \(tr(.texts))\n\(m.texts.text)\n== \(tr(.images)) \(m.images.total)")
    print("== \(tr(.stations))"); for s in m.book.shown { print("\(s.call)  \(s.submode ?? s.mode)  \(s.kHz.map { num($0, 1) } ?? "-") kHz") }
    print("== waterfall \(m.waterfall.frame > 0 ? "\(m.waterfall.width) x \(Waterfall.rows)" : "-")")
}
var ended: Date?
Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
    if m.fileName != nil { ended = nil } else if ended == nil { ended = Date() } else if -ended!.timeIntervalSinceNow > 2 { report(); m.book.clear(); exit(0) }
}
RunLoop.main.run()
