import Foundation
import ModeCore
import AppCore

/// What the computer does for us is done by the window at the other end of the pipe.
final class Far: AppHost {
    static let shared = Far()
    let mic = Mic()
    /// The file the user has already picked in the window, for the command being carried out.
    var picked: URL?

    final class Mic: SoundIn {
        var channel = ChannelChoice.mix, onSamples: (([Float], Double) -> Void)?, onChange: (() -> Void)?, onFault: ((String?) -> Void)?
        var list: [SoundInput] = [], usual: String?, queue: DispatchQueue!
        private var on = false
        func inputs() -> [SoundInput] { list }
        var allowed: Bool { true }
        func ask(_ f: @escaping (Bool) -> Void) { f(true) }
        func start(_ id: String) -> Bool { guard list.contains(where: { $0.id == id }) else { return false }; on = true; tell("capture", ["id": id]); return true }
        func stop() { if on { on = false; tell("capture", ["id": NSNull()]) } }
        func heard(_ d: Data) {
            guard d.count > 8 else { return }
            let r = Double(Pipe.number(d, 0)), c = Pipe.number(d, 4), n = (d.count - 8) / 4
            let x = [Float](unsafeUninitializedCapacity: n) { b, k in k = n; d.dropFirst(8).withUnsafeBytes { s in for i in 0..<n { b[i] = s.loadUnaligned(fromByteOffset: 4 * i, as: Float.self) } } }
            queue.async { if r > 0, c > 0 { self.onSamples?(self.channel.mono(x, channels: c), r) } }
        }
    }
    final class Speaker: SoundOut {
        private static var count: UInt32 = 0
        private let id: UInt32
        init() { id = Self.count; Self.count += 1 }
        var volume: Float = 0.5, played = 0
        /// Who plays has its own reserve and drops what comes too late.
        func play(_ x: [Float], _ rate: Double, spare: Double, most: Double) {
            let v = volume; played += x.count
            Pipe.send("A", [Pipe.numbers([UInt32(rate), 1]), x.map { $0 * v }.withUnsafeBytes { Data($0) }])
        }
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
    func soundIn(_ q: DispatchQueue) -> SoundIn { mic.queue = q; return mic }
    func soundOut() -> SoundOut { Speaker() }
    func page(_ q: DispatchQueue) -> PageSource? { nil }
    func read(_ u: URL) throws -> SoundFile { try Wav(u) }
    func save(_ kind: FileKind, name: String, note: String?) -> URL? { defer { picked = nil }; return picked }
    func pick(_ kind: FileKind, many: Bool, note: String?) -> [URL] { defer { picked = nil }; return picked.map { [$0] } ?? [] }
    func show(folder: URL) { tell("show", ["path": folder.path]) }
    func show(file: URL) { tell("show", ["path": file.path, "file": true]) }
    func raise() { tell("raise", [:]) }
    func stayAwake(_ why: String?) { tell("awake", ["on": why != nil]) }
    /// Looked at every few seconds: asking the driver for its list costs nothing.
    func watchUsb(_ f: @escaping () -> Void) -> AnyObject? { f(); return Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { _ in f() } }
    func dress(_ l: Prefs.Look) { tell("look", ["look": l.rawValue]) }
    func png(_ p: ImageEntry) -> Data? { nil }
}

/// The transcription is done by the window, with a model of its own: here the pieces of voice leave and the words come back.
enum FarVoice {
    private static let lock = NSLock()
    private static var waiting: [Int: CheckedContinuation<(String, [SpokenLine.Word])?, Never>] = [:], next = 1
    static func ask(_ x: [Float], _ rate: Double, _ langs: [String]) async -> (String, [SpokenLine.Word])? {
        await withCheckedContinuation { c in
            lock.lock(); let id = next; next += 1; waiting[id] = c; lock.unlock()
            let l = Data(langs.joined(separator: ",").utf8)
            Pipe.send("S", [Pipe.numbers([UInt32(id), UInt32(rate), UInt32(l.count)]), l, x.withUnsafeBytes { Data($0) }])
        }
    }
    static func came(_ id: Int, _ r: (String, [SpokenLine.Word])?) { lock.lock(); let c = waiting.removeValue(forKey: id); lock.unlock(); c?.resume(returning: r) }
}

func tell(_ section: String, _ v: Any) {
    guard let d = try? JSONSerialization.data(withJSONObject: ["section": section, "data": v], options: [.sortedKeys]) else { return }
    Pipe.send("J", [d])
}
