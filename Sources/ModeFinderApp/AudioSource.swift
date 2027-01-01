import AVFoundation
import AppCore

/// Capture from any audio input (radio USB card, line-in, Loopback…).
final class AudioSource: NSObject, SoundIn, AVCaptureAudioDataOutputSampleBufferDelegate {
    let queue: DispatchQueue
    var channel = ChannelChoice.mix                  // used only on `queue`
    var onSamples: (([Float], Double) -> Void)?      // called on `queue`
    private var session: AVCaptureSession?

    var onChange: (() -> Void)?, onFault: ((String?) -> Void)?
    // The inputs and the system's choice are asked on `lister`: a stuck sound system makes each request wait 30 s,
    // and the window must open anyway (#23). The first answer is awaited a little, so that on a normal Mac nothing changes.
    private let lister = DispatchQueue(label: "sound inputs", qos: .userInitiated)
    private let lock = NSLock(), first = DispatchSemaphore(value: 0)
    private var known: [SoundInput] = [], system: String?, arrived = false, slow = false, gaveUp = false, pending = false    // under `lock`
    private var waited = false                                                                              // main thread
    init(queue: DispatchQueue) {
        self.queue = queue; super.init()
        for n in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.look() }
        }
        NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: nil, queue: .main) { [weak self] n in
            self?.onFault?((n.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription)
        }
        look()
    }
    /// Asks the list again; `onChange` when it is different, or when it arrives after the window stopped waiting for it.
    private func look() {
        lock.lock(); let already = pending; pending = true; lock.unlock()
        guard !already else { return }
        lister.async { [weak self] in
            guard let self else { return }
            lock.lock(); pending = false; lock.unlock()
            let t = Date(), l = Self.devices().map { SoundInput(id: $0.uniqueID, name: $0.localizedName) }
            let u = Stuck.hold("usual input") ? AVCaptureDevice.default(for: .audio)?.uniqueID : nil
            lock.lock(); let was = arrived, late = gaveUp, changed = l != known || u != system; known = l; system = u; arrived = true; gaveUp = false
            slow = -t.timeIntervalSinceNow > 5; lock.unlock()                 // an answer that took this long came from a stuck sound system
            if !was { first.signal() }
            if late || was && changed { DispatchQueue.main.async { self.onChange?() } }
        }
    }
    /// The first answer, waited for at most 3 s; then the window goes on without it and says why.
    private func ready() {
        guard !waited else { return }
        waited = true
        guard first.wait(timeout: .now() + 3) == .timedOut else { return }
        lock.lock(); let none = !arrived; if none { gaveUp = true }; lock.unlock()
        if none { DispatchQueue.main.async { self.onFault?(tr(.soundStuck)) } }
    }
    private var stuck: Bool { lock.lock(); defer { lock.unlock() }; return !arrived || slow }
    var usual: String? { ready(); lock.lock(); defer { lock.unlock() }; return system }
    var allowed: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    /// When the sound system is not answering, that is said after `f`, which would only ask to choose an input.
    func ask(_ f: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { f(ok); if self.stuck { self.onFault?(tr(.soundStuck)) } } }
    }
    func inputs() -> [SoundInput] { ready(); look(); lock.lock(); defer { lock.unlock() }; return known }

    private static func devices() -> [AVCaptureDevice] {
        guard Stuck.hold("inputs") else { return [] }
        var kinds: [AVCaptureDevice.DeviceType] = [.builtInMicrophone, .externalUnknown]      // the names before macOS 14
        if #available(macOS 14, *) { kinds = [.microphone, .external] }
        return AVCaptureDevice.DiscoverySession(deviceTypes: kinds, mediaType: .audio, position: .unspecified).devices
            .filter { !$0.localizedName.hasPrefix("CADefaultDeviceAggregate") }     // service device created by macOS for the app itself
    }

    func start(_ id: String) throws -> Bool {
        stop()
        guard Stuck.hold("capture") else { return false }
        guard let device = AVCaptureDevice(uniqueID: id) else { return false }
        let s = AVCaptureSession(), input = try AVCaptureDeviceInput(device: device), out = AVCaptureAudioDataOutput()
        guard s.canAddInput(input), s.canAddOutput(out) else {
            throw NSError(domain: "CWDecoder", code: 1, userInfo: [NSLocalizedDescriptionKey: "Ingresso audio non utilizzabile"])
        }
        s.addInput(input); s.addOutput(out)
        out.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32,
                             AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
        out.setSampleBufferDelegate(self, queue: queue)
        session = s
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
        return true
    }

    func stop() {
        guard let s = session else { return }
        session = nil
        s.outputs.compactMap { $0 as? AVCaptureAudioDataOutput }.forEach { $0.setSampleBufferDelegate(nil, queue: nil) }
        DispatchQueue.global(qos: .userInitiated).async { s.stopRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let fd = CMSampleBufferGetFormatDescription(sb),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fd)?.pointee,
              asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0, asbd.mBitsPerChannel == 32,
              let bb = CMSampleBufferGetDataBuffer(sb) else { return }
        let ch = max(1, Int(asbd.mChannelsPerFrame)), bytes = CMBlockBufferGetDataLength(bb)
        var raw = [Float](repeating: 0, count: bytes / 4)
        guard CMBlockBufferCopyDataBytes(bb, atOffset: 0, dataLength: raw.count * 4, destination: &raw) == noErr else { return }
        onSamples?(channel.mono(raw, channels: ch), asbd.mSampleRate)
    }
}
