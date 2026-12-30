import Foundation
import ModeCore

// What this module asks of the computer it runs on. Everything else in here is the same on every system:
// no windows, no sound card, no dialogs. The Mac's answers are in ModeFinderApp/MacHost.swift.

package struct SoundInput: Identifiable, Hashable {
    package var id: String, name: String
    package init(id: String, name: String) { self.id = id; self.name = name }
}
package enum ChannelChoice: String, CaseIterable, Identifiable {
    case mix = "Mix", left = "Sinistro", right = "Destro"
    package var id: String { rawValue }
    /// One channel out of interleaved sound.
    package func mono(_ x: [Float], channels ch: Int) -> [Float] {
        if ch == 1 { return x }
        let n = x.count / ch
        switch self {
        case .left: return (0..<n).map { x[$0 * ch] }
        case .right: return (0..<n).map { x[$0 * ch + 1] }
        case .mix: return (0..<n).map { i in (0..<ch).reduce(Float(0)) { $0 + x[i * ch + $1] } / Float(ch) }
        }
    }
}
/// Capture from the sound inputs.
package protocol SoundIn: AnyObject {
    var channel: ChannelChoice { get set }                       // used only on the queue given at creation
    var onSamples: (([Float], Double) -> Void)? { get set }      // one channel and its rate, on that queue
    var onChange: (() -> Void)? { get set }                      // an input plugged in or removed, on the main thread
    var onFault: ((String?) -> Void)? { get set }                // capture broken off, on the main thread
    func inputs() -> [SoundInput]
    /// The one the system would use.
    var usual: String? { get }
    /// The user has already allowed listening; `ask` asks if needed and answers on the main thread.
    var allowed: Bool { get }
    func ask(_ f: @escaping (Bool) -> Void)
    /// False if that input is not there.
    func start(_ id: String) throws -> Bool
    func stop()
}
/// To the speakers, one channel.
package protocol SoundOut: AnyObject {
    var volume: Float { get set }
    /// Samples that came out, for the tests.
    var played: Int { get }
    /// `spare`: seconds of reserve before starting; `most`: maximum delay before skipping a piece.
    func play(_ x: [Float], _ rate: Double, spare: Double, most: Double)
    func start()
    func stop()
}
extension SoundOut { package func play(_ x: [Float], _ rate: Double) { play(x, rate, spare: 0.25, most: 1) } }
/// A sound file read a piece at a time.
package protocol SoundFile: AnyObject {
    var rate: Double { get }
    var channels: Int { get }
    /// Interleaved, nil at the end.
    func next(_ frames: Int) -> [Float]?
}
/// A receiver heard through its own page (WebSDR).
package protocol PageSource: NetRadio {
    var onTune: ((KiwiTune) -> Void)? { get set }
    var onClosed: (() -> Void)? { get set }
}
package enum FileKind { case text, adif, png, sound, omnirig }

package protocol AppHost: AnyObject {
    func soundIn(_ q: DispatchQueue) -> SoundIn
    func soundOut() -> SoundOut
    /// nil where a page cannot be shown.
    func page(_ q: DispatchQueue) -> PageSource?
    func read(_ u: URL) throws -> SoundFile
    /// Where to save, or nothing if the user gives up.
    func save(_ kind: FileKind, name: String, note: String?) -> URL?
    func pick(_ kind: FileKind, many: Bool, note: String?) -> [URL]
    func show(folder: URL)
    func show(file: URL)
    /// Brings the main window forward.
    func raise()
    /// While listening the computer must not fall asleep; nil: it may again.
    func stayAwake(_ why: String?)
    /// Calls `f` when something is plugged into USB or removed, and once at the start. It lasts as long as what is returned.
    func watchUsb(_ f: @escaping () -> Void) -> AnyObject?
    func dress(_ l: Prefs.Look)
    func png(_ p: ImageEntry) -> Data?
}
/// Set once by the program, before anything else.
package enum Machine {
    package static var host: AppHost!
    /// The real app, not a test copy: only this one talks to the reporting sites and uses the user's folder.
    #if canImport(Darwin)
    package static let real = Bundle.main.bundleIdentifier == "local.modefinder"
    #else
    package static let real = !CommandLine.arguments.contains("--trial")
    #endif
}
