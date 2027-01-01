import AVFoundation
import AppCore

/// Capture from any audio input (radio USB card, line-in, Loopback…).
final class AudioSource: NSObject, SoundIn, AVCaptureAudioDataOutputSampleBufferDelegate {
    let queue: DispatchQueue
    var channel = ChannelChoice.mix                  // used only on `queue`
    var onSamples: (([Float], Double) -> Void)?      // called on `queue`
    private var session: AVCaptureSession?

    var onChange: (() -> Void)?, onFault: ((String?) -> Void)?
    init(queue: DispatchQueue) {
        self.queue = queue; super.init()
        for n in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.onChange?() }
        }
        NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: nil, queue: .main) { [weak self] n in
            self?.onFault?((n.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription)
        }
    }
    var usual: String? { guard Stuck.hold("usual input") else { return nil }; return AVCaptureDevice.default(for: .audio)?.uniqueID }
    var allowed: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    func ask(_ f: @escaping (Bool) -> Void) { AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { f(ok) } } }
    func inputs() -> [SoundInput] { Self.devices().map { SoundInput(id: $0.uniqueID, name: $0.localizedName) } }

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
