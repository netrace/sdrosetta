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
/// What is wrong between the texts and the list: as from the radio every "From" is there once, to be checked if heard only once, and nobody is there whom
/// no text names, for example with a letter less; from a plain file nobody is.
func faults() -> [String] {
    guard a.contains("--fake-radio") else { return m.book.list.isEmpty ? [] : ["\(m.book.list.count) callsigns from a file that is not the radio"] }
    // Olivia and the like have their own reader: every station that says "DE" counts, and the list has the ADIF name of the mode. SITOR-B enters as the others do
    func own(_ mode: String) -> Bool { TextBook.streamed(mode) && !mode.hasPrefix("SITOR") }
    func listed(_ mode: String) -> String { own(mode) ? Streamed.adif(mode) : mode.hasPrefix("RTTY") ? "RTTY" : mode }
    // a hole in the reading of a mode with its own reader counts as a sign: a callsign that touches one, or that has one between itself and "DE", is not to be listed
    func words(_ t: TextEntry) -> [String] { t.text.uppercased().split { !$0.isLetter && !$0.isNumber && $0 != "/" && !(own(t.mode) && "·…".contains($0)) }.map(String.init) }
    func place(_ s: Station) -> String { "\(s.submode ?? s.mode) \(num(s.kHz ?? 0, 1)) kHz" }
    let texts = m.texts.list.filter { $0.qso.from != nil }; var bad: [String] = []
    for t in texts {
        let c = t.qso.from!, k = listed(t.mode), l = m.book.list.filter { $0.call == c && ($0.submode ?? $0.mode) == k && StationBook.band($0.kHz) == StationBook.band(t.kHz) }
        // the same station may have more than one text: the one that repeats it most counts, or all of them if each has its own reader
        let all = texts.filter { listed($0.mode) == k }.map { words($0).filter { $0 == c }.count }, n = own(t.mode) ? all.reduce(0, +) : all.max() ?? 0
        if l.count != 1 { bad.append("\(t.mode) \(num(t.hz)) Hz: From is in the list \(l.count) times") }
        else if l[0].sure != (n > 1) { bad.append("\(t.mode) \(num(t.hz)) Hz: read \(n) times, but sure is \(l[0].sure)") }
        else if own(t.mode), l[0].times != n { bad.append("\(t.mode) \(num(t.hz)) Hz: read \(n) times, but the list says \(l[0].times)") }
        guard own(t.mode) else { continue }
        let w = words(t), others = Set(w.indices.dropFirst().filter { w[$0 - 1] == "DE" && SpokenCalls.amateur(w[$0]) != nil }.map { w[$0] })
        let missing = others.filter { c in !m.book.list.contains { $0.call == c && ($0.submode ?? $0.mode) == k } }.count
        if missing > 0 { bad.append("\(t.mode) \(num(t.hz)) Hz: \(missing) stations of the text are not in the list") }
    }
    // the signals are known: the list must have these callsigns and no other, whatever the texts say
    if let i = a.firstIndex(of: "--expect"), i + 1 < a.count {
        let want = Set(a[i + 1].split(separator: ",").map(String.init)), got = Set(m.book.list.map(\.call))
        for c in want.subtracting(got).sorted() { bad.append("\(c) was sent and is not in the list") }
        for c in got.subtracting(want).sorted() { bad.append("\(c) is in the list and must not be") }
        // no text of a mode means that nothing was tried
        if let i = a.firstIndex(of: "--read"), i + 1 < a.count { for k in a[i + 1].split(separator: ",") where !m.texts.list.contains(where: { $0.mode.hasPrefix(k) && $0.text.contains("DE OH") }) { bad.append("\(k): no text to try") } }
    }
    if texts.isEmpty { bad.append("no text with From: nothing was tried") }
    for s in m.book.list where ["CW", "RTTY", "PSK"].contains(where: { s.mode.hasPrefix($0) }) || m.texts.list.contains(where: { TextBook.streamed($0.mode) && [$0.mode, listed($0.mode)].contains(s.mode) }) {
        let k = s.submode ?? s.mode
        if !m.texts.list.contains(where: { listed($0.mode) == k && words($0).contains(s.call) }) { bad.append("\(place(s)): a callsign that no text has, or under another name of the mode") }
    }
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
