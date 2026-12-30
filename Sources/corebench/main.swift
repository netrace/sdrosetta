import Foundation
import ModeCore
import AppCore

// The app without its windows: corebench FILE.wav [--fake-radio kHz] [--language it|en] listens to a file in real time and writes the
// lists the interface would show. It proves that AppCore stands by itself, on a computer with no sound card too.
// With --check it writes instead whether texts and callsign list agree (exit code 1 if not), without naming anybody: see scripts/log.sh.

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
guard a.count > 1 else { print("corebench FILE.wav [--fake-radio kHz] [--language it|en] [--check]"); exit(1) }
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
/// Olivia and the like are left out: today they may enter twice, a known defect with its own ticket, "Olivia and similar: cut or doubled callsigns in the list".
/// What is wrong between the texts and the list: as from the radio every "From" is there once, to be checked if heard only once; from a plain file nobody is.
func faults() -> [String] {
    guard a.contains("--fake-radio") else { return m.book.list.isEmpty ? [] : ["\(m.book.list.count) callsigns from a file that is not the radio"] }
    var bad: [String] = [], seen = 0
    for t in m.texts.list where !TextBook.streamed(t.mode) {
        guard let c = t.qso.from else { continue }
        seen += 1
        let l = m.book.list.filter { $0.call == c && ($0.submode ?? $0.mode).uppercased() == t.mode.uppercased() && StationBook.band($0.kHz) == StationBook.band(t.kHz) }
        // the same station may have more than one text: the one that repeats it most counts
        let n = m.texts.list.filter { $0.mode == t.mode && $0.qso.from == c }.map { $0.text.uppercased().split { !$0.isLetter && !$0.isNumber && $0 != "/" }.filter { $0 == c }.count }.max() ?? 0
        if l.count != 1 { bad.append("\(t.mode) \(num(t.hz)) Hz: From is in the list \(l.count) times") }
        else if l[0].sure != (n > 1) { bad.append("\(t.mode) \(num(t.hz)) Hz: read \(n) times, but sure is \(l[0].sure)") }
    }
    if seen == 0 { bad.append("no text with From: nothing was tried") }
    let named = Set(m.texts.list.filter { !TextBook.streamed($0.mode) }.compactMap { t in t.qso.from.map { t.mode + " " + $0 } }).count
    let listed = m.book.list.filter { s in let k = s.submode ?? s.mode; return ["CW", "RTTY", "PSK"].contains { k.hasPrefix($0) } && !TextBook.streamed(k) }.count
    if listed > named { bad.append("\(listed) callsigns in the list, \(named) in the texts") }
    if m.book.list != atEnd { bad.append("the list still moved after the end") }
    return bad
}
var ended: Date?, atEnd: [Station] = []
Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
    if m.fileName != nil { ended = nil } else if ended == nil { ended = Date(); atEnd = m.book.list } else if -ended!.timeIntervalSinceNow > 2 {
        guard a.contains("--check") else { report(); m.book.clear(); exit(0) }
        let f = faults(); f.forEach { print($0) }; m.book.clear(); exit(f.isEmpty ? 0 : 1)
    }
}
RunLoop.main.run()
