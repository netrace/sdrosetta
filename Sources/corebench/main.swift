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
    final class Wav: SoundFile {
        private let f: WavFile
        init(_ u: URL) throws { f = try WavFile(u) }
        var rate: Double { f.rate }
        var channels: Int { f.channels }
        func next(_ frames: Int) -> [Float]? { f.next(frames) }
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
