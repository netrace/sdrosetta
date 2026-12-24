import SwiftUI
import AVFoundation
import CWCore

final class Model: ObservableObject {
    struct Device: Identifiable, Hashable { var id: String; var name: String }

    @Published var devices: [Device] = []
    @Published var deviceID: String { didSet { save(deviceID, "device"); if listening, deviceID != oldValue { listen() } } }
    @Published var channel: ChannelChoice { didSet { save(channel.rawValue, "channel"); let c = channel; queue.async { self.source.channel = c } } }
    @Published var sensitivity: Double { didSet { save(sensitivity, "sensitivity"); applySettings() } }
    @Published var blanker: Bool { didSet { save(blanker, "blanker"); applySettings() } }
    @Published var fontSize: Double { didSet { save(fontSize, "fontSize") } }
    @Published var locked: Double? { didSet { let f = locked; queue.async { self.lock = f; self.decoder?.lockedTone = f } } }
    @Published private(set) var listening = false
    @Published private(set) var fileName: String?
    @Published private(set) var text = ""
    @Published private(set) var status = CWDecoder.Status()
    @Published private(set) var levelDB = -120.0
    @Published var message: String?
    let waterfall = Waterfall()

    // tutto ciò che segue vive su `queue`
    private let queue = DispatchQueue(label: "cw.decoder", qos: .userInteractive)
    private let source: AudioSource
    private var decoder: CWDecoder?, rate = 0.0, lock: Double?
    private var squelch = 7.0, nb = true
    private var newText = "", rows: [([Float], Float)] = [], peak: Float = 0
    private var generation = 0

    private var timer: Timer?, activity: NSObjectProtocol?

    init() {
        let d = UserDefaults.standard
        deviceID = d.string(forKey: "device") ?? AVCaptureDevice.default(for: .audio)?.uniqueID ?? ""
        channel = ChannelChoice(rawValue: d.string(forKey: "channel") ?? "") ?? .mix
        sensitivity = d.object(forKey: "sensitivity") as? Double ?? 0.5
        blanker = d.object(forKey: "blanker") as? Bool ?? true
        fontSize = d.object(forKey: "fontSize") as? Double ?? 22
        source = AudioSource(queue: queue)
        source.channel = channel
        source.onSamples = { [weak self] x, r in self?.feed(x, r) }
        applySettings(); refreshDevices()
        for n in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.devicesChanged() }
        }
        NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: nil, queue: .main) { [weak self] n in
            self?.message = (n.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription ?? "Errore audio"
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 15, repeats: true) { [weak self] _ in self?.refresh() }
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--file"), i + 1 < a.count { play(URL(fileURLWithPath: a[i + 1])) }
        else if d.string(forKey: "device") != nil, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized { listen() }
    }

    private func save(_ v: Any, _ k: String) { UserDefaults.standard.set(v, forKey: k) }
    private func applySettings() {
        // 0 = molto prudente, 1 = molto sensibile
        let sq = 14 - 14 * sensitivity, b = blanker
        queue.async { self.squelch = sq; self.nb = b; self.decoder?.squelch = sq; self.decoder?.blankerEnabled = b }
    }

    // MARK: ingressi

    func refreshDevices() { devices = AudioSource.devices().map { Device(id: $0.uniqueID, name: $0.localizedName) } }
    private func devicesChanged() {
        let had = devices.contains { $0.id == deviceID }
        refreshDevices()
        let has = devices.contains { $0.id == deviceID }
        guard listening, had != has else { return }
        if has { message = nil; listen() } else { message = "Ingresso scollegato: riprendo appena torna disponibile" }
    }

    func toggle() { listening || fileName != nil ? stop() : listen() }

    func listen() {
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { ok ? self.begin() : self.denied() } }
    }
    private func denied() {
        listening = false
        message = "Accesso all'audio negato: abilita CW Decoder in Impostazioni di Sistema › Privacy e sicurezza › Microfono"
    }
    private func begin() {
        cancelFile()
        guard let dev = AVCaptureDevice(uniqueID: deviceID) else { message = "Scegli un ingresso audio"; return }
        save(deviceID, "device")
        resetDecoder()
        do { try source.start(dev); listening = true; message = nil } catch { listening = false; message = error.localizedDescription }
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Decodifica CW in corso")
        }
    }
    func stop() {
        source.stop(); cancelFile(); listening = false; levelDB = -120
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
    }

    // MARK: file (in tempo reale, come se arrivasse dalla radio)

    func openFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.audio]
        if p.runModal() == .OK, let u = p.url { play(u) }
    }
    private func cancelFile() { fileName = nil; queue.async { self.generation += 1 } }
    func play(_ url: URL) {
        stop()
        do {
            let f = try AVAudioFile(forReading: url), r = f.processingFormat.sampleRate
            fileName = url.lastPathComponent; message = nil
            resetDecoder()
            queue.async {
                let g = self.generation, n = AVAudioFrameCount(r / 20), t0 = DispatchTime.now()
                func chunk(_ k: Int) {
                    guard g == self.generation else { return }
                    guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n),
                          (try? f.read(into: b, frameCount: n)) != nil, b.frameLength > 0, let c = b.floatChannelData else {
                        self.decoder?.finish(sampleRate: r)
                        DispatchQueue.main.async { self.fileName = nil }
                        return
                    }
                    let ch = Int(f.processingFormat.channelCount), m = Int(b.frameLength)
                    var x = [Float](repeating: 0, count: m * ch)
                    for i in 0..<m { for j in 0..<ch { x[i * ch + j] = c[j][i] } }
                    self.feed(AudioSource.mono(x, channels: ch, pick: self.source.channel), r)
                    self.queue.asyncAfter(deadline: t0 + .milliseconds(50 * (k + 1))) { chunk(k + 1) }
                }
                chunk(0)
            }
        } catch { message = "Non riesco a leggere il file: \(error.localizedDescription)" }
    }

    // MARK: decodifica (su `queue`)

    private func resetDecoder() { queue.async { self.decoder = nil } }

    private func feed(_ x: [Float], _ r: Double) {
        if decoder == nil || r != rate {
            rate = r
            let d = CWDecoder(sampleRate: r)
            d.squelch = squelch; d.blankerEnabled = nb; d.lockedTone = lock
            d.onText = { [unowned self] in newText += $0 }
            d.onSpectrum = { [unowned self] in rows.append(($0, $1)) }
            if !newText.isEmpty { newText += "\n" }
            decoder = d
        }
        for v in x { peak = max(peak, abs(v)) }
        decoder!.process(x)
    }

    private func refresh() {
        guard listening || fileName != nil else { return }
        queue.async {
            let t = self.newText, r = self.rows, p = self.peak, s = self.decoder?.status ?? .init()
            self.newText = ""; self.rows = []; self.peak = 0
            DispatchQueue.main.async {
                if !t.isEmpty {
                    self.text += t
                    if self.text.count > 40_000 { self.text = String(self.text.suffix(30_000)) }
                }
                self.status = s
                self.levelDB = max(20 * log10(Double(p) + 1e-6), self.levelDB - 2)
                self.waterfall.add(r)
            }
        }
    }

    func relock() { locked = nil; queue.async { self.decoder?.reset() } }

    // MARK: testo

    func clear() { text = "" }
    func copy() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
    func export() {
        let p = NSSavePanel(); p.allowedContentTypes = [.plainText]; p.nameFieldStringValue = "CW.txt"
        if p.runModal() == .OK, let u = p.url {
            do { try text.write(to: u, atomically: true, encoding: .utf8) } catch { message = error.localizedDescription }
        }
    }
}

/// Cascata: tempo dall'alto verso il basso, frequenza in orizzontale.
final class Waterfall: ObservableObject {
    static let rows = 160
    @Published private(set) var image: CGImage?
    private var px: [UInt32] = [], width = 0
    private var floorDB: Float = -60

    func add(_ new: [([Float], Float)]) {
        guard let w = new.first?.0.count else { return }
        if w != width { width = w; px = Array(repeating: 0xFF10_0808, count: w * Self.rows) }
        for (r, med) in new {
            floorDB += (floorDB - med).magnitude > 20 ? med - floorDB : 0.05 * (med - floorDB)
            let line = r.map { Self.color(($0 - floorDB - 3) / 32) }
            px.removeLast(w); px.insert(contentsOf: line, at: 0)
        }
        let data = px.withUnsafeBytes { Data($0) } as CFData
        image = CGDataProvider(data: data).flatMap {
            CGImage(width: w, height: Self.rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                    provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }
    private static func color(_ v: Float) -> UInt32 {
        let x = max(0, min(1, v))
        let r = min(1, max(0, 2.2 * x - 0.8)), g = min(1, max(0.03, 1.5 * x - 0.15)), b = min(1, 0.08 + (x < 0.5 ? 1.2 * x : 1.2 - 1.2 * x))
        return UInt32(r * 255) | UInt32(g * 255) << 8 | UInt32(b * 255) << 16 | 0xFF00_0000
    }
}
