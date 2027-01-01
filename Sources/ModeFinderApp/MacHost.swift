import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import ModeCore
import AppCore

/// The Mac's side of `AppHost`: sound, dialogs, folders.
final class MacHost: AppHost {
    private var activity: NSObjectProtocol?
    func soundIn(_ q: DispatchQueue) -> SoundIn { AudioSource(queue: q) }
    func soundOut() -> SoundOut { Monitor() }
    func page(_ q: DispatchQueue) -> PageSource? { PageRadio(queue: q) }
    func read(_ u: URL) throws -> SoundFile { try MacFile(u) }
    private func types(_ k: FileKind) -> [UTType]? {
        switch k { case .text: [.plainText]; case .adif: nil; case .png: [.png]; case .sound: [.audio]; case .omnirig: [UTType(filenameExtension: "ini") ?? .data] }
    }
    func save(_ kind: FileKind, name: String, note: String?) -> URL? {
        let p = NSSavePanel(); if let t = types(kind) { p.allowedContentTypes = t }; p.nameFieldStringValue = name; if let note { p.message = note }
        return p.runModal() == .OK ? p.url : nil
    }
    func pick(_ kind: FileKind, many: Bool, note: String?) -> [URL] {
        let p = NSOpenPanel(); p.allowsMultipleSelection = many; if let t = types(kind) { p.allowedContentTypes = t }; if let note { p.message = note }
        return p.runModal() == .OK ? p.urls : []
    }
    func show(folder: URL) { NSWorkspace.shared.open(folder) }
    func show(file: URL) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    func raise() { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.makeKeyAndOrderFront(nil) }
    func stayAwake(_ why: String?) {
        if let why { if activity == nil { activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: why) } }
        else if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
    }
    func watchUsb(_ f: @escaping () -> Void) -> AnyObject? { UsbWatch(f) }
    func dress(_ l: Prefs.Look) { NSApp?.appearance = switch l { case .auto: nil; case .light: NSAppearance(named: .aqua); case .dark: NSAppearance(named: .darkAqua) } }
    func png(_ p: ImageEntry) -> Data? { p.image.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) } }
}
private final class MacFile: SoundFile {
    private let f: AVAudioFile
    init(_ u: URL) throws { f = try AVAudioFile(forReading: u) }
    var rate: Double { f.processingFormat.sampleRate }
    var channels: Int { Int(f.processingFormat.channelCount) }
    func next(_ frames: Int) -> [Float]? {
        guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(frames)), (try? f.read(into: b, frameCount: AVAudioFrameCount(frames))) != nil, b.frameLength > 0, let c = b.floatChannelData else { return nil }
        let ch = channels, m = Int(b.frameLength); var x = [Float](repeating: 0, count: m * ch)
        for i in 0..<m { for j in 0..<ch { x[i * ch + j] = c[j][i] } }
        return x
    }
}

/// `--stuck-sound` (test copies only): pretends a Mac whose sound system does not answer, as on GitHub's Intel Mac (#23):
/// every request to it waits 30 seconds and then fails. Each call that talks to the sound system passes through `hold` first,
/// which also says so when it is made on the main thread: there it would stop the window.
enum Stuck {
    static let on = CommandLine.arguments.contains("--stuck-sound") && !Machine.real
    /// False when the sound system "did not answer".
    @discardableResult static func hold(_ what: String) -> Bool {
        guard on else { return true }
        if Thread.isMainThread { print("SOUND ON THE MAIN THREAD:", what); fflush(stdout) }
        Thread.sleep(forTimeInterval: 30)
        return false
    }
}

/// Plays through the loudspeaker. Every call to the sound system is made on its own queue, and the loudspeaker is opened only
/// when something is played: a stuck sound system (each request waits 30 s) must hold neither the window nor the waterfall (#23).
final class Monitor: SoundOut {
    private let q = DispatchQueue(label: "loudspeaker", qos: .userInitiated)
    // on `q`
    private var engine: AVAudioEngine?, node: AVAudioPlayerNode?, format: AVAudioFormat?, level: Float = 0.5, failed = Date.distantPast
    private let lock = NSLock()
    private var queued = 0, waiting = 0, count = 0               // under `lock`
    var played: Int { lock.lock(); defer { lock.unlock() }; return count }     // samples that came out, for the tests
    /// Only stored: it reaches the loudspeaker when this is playing.
    var volume: Float = 0.5 { didSet { let v = volume; q.async { self.level = v; if self.format != nil { self.engine?.mainMixerNode.outputVolume = v } } } }
    /// `spare`: seconds of reserve before starting; `most`: maximum delay before skipping a piece.
    func play(_ x: [Float], _ rate: Double, spare: Double, most: Double) {
        lock.lock(); let full = waiting >= 40; if !full { waiting += 1 }; lock.unlock()
        guard !full else { return }                              // the sound system is not answering: those pieces are lost
        q.async { self.lock.lock(); self.waiting -= 1; self.lock.unlock(); self.put(x, rate, spare, most) }
    }
    private func put(_ x: [Float], _ rate: Double, _ spare: Double, _ most: Double) {
        if format?.sampleRate != rate || engine?.isRunning != true {
            guard -failed.timeIntervalSinceNow > 10 else { return }  // it did not answer a moment ago: do not wait for it again at every piece
            halt()
            guard let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return }
            let e = engine ?? AVAudioEngine(), n = node ?? AVAudioPlayerNode(); engine = e; node = n
            if n.engine == nil { e.attach(n) }
            e.connect(n, to: e.mainMixerNode, format: f); e.mainMixerNode.outputVolume = level
            guard Stuck.hold("loudspeaker"), (try? e.start()) != nil else { failed = Date(); return }
            format = f
        }
        guard let n = node, let f = format else { return }
        lock.lock(); let had = queued; lock.unlock()
        if had > Int(rate * most) { return }                                // too much delay: skip a little piece
        guard let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(x.count)) else { return }
        b.frameLength = AVAudioFrameCount(x.count); b.floatChannelData![0].update(from: x, count: x.count)
        lock.lock(); queued += x.count; lock.unlock()
        n.scheduleBuffer(b) { [weak self] in guard let self else { return }; lock.lock(); queued -= x.count; count += x.count; lock.unlock() }
        if !n.isPlaying, had + x.count > Int(rate * spare) { n.play() }     // a quarter of a second of reserve against stuttering
    }
    func start() {
        q.async { self.lock.lock(); let had = self.queued; self.lock.unlock(); if had > 0, self.format != nil, self.engine?.isRunning == true, self.node?.isPlaying == false { self.node?.play() } }
    }
    func stop() { q.async { self.halt() } }
    /// For the tests: the volume the loudspeaker has now, nil while it is closed.
    var applied: Float? { q.sync { format != nil ? engine?.mainMixerNode.outputVolume : nil } }
    private func halt() { node?.stop(); engine?.stop(); format = nil; lock.lock(); queued = 0; lock.unlock() }
}

extension ImageEntry {
    /// Rows not yet received stay out: what was not received is not drawn.
    var image: CGImage? {
        let n = color ? 3 : 1, h = min(rows, pixels.count / max(1, width * n))
        guard width > 0, h > 0, let p = CGDataProvider(data: Data(pixels[0..<(width * h * n)]) as CFData) else { return nil }
        return CGImage(width: width, height: h, bitsPerComponent: 8, bitsPerPixel: 8 * n, bytesPerRow: width * n, space: color ? CGColorSpace(name: CGColorSpace.sRGB)! : CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: 0), provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
extension Waterfall {
    private static var last: (of: ObjectIdentifier, frame: Int, image: CGImage?)?
    /// The drawing of the latest lines; made once for each new one.
    var image: CGImage? {
        if let l = Self.last, l.of == ObjectIdentifier(self), l.frame == frame { return l.image }
        let w = width; var i: CGImage?
        if w > 0 {
            let data = px.withUnsafeBytes { Data($0) } as CFData
            i = CGDataProvider(data: data).flatMap {
                CGImage(width: w, height: Self.rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                        provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            }
        }
        Self.last = (ObjectIdentifier(self), frame, i); return i
    }
}
