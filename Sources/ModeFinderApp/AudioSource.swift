import AVFoundation

enum ChannelChoice: String, CaseIterable, Identifiable {
    case mix = "Mix", left = "Sinistro", right = "Destro"
    var id: String { rawValue }
}

/// Capture from any audio input (radio USB card, line-in, Loopback…).
final class AudioSource: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    let queue: DispatchQueue
    var channel = ChannelChoice.mix                  // used only on `queue`
    var onSamples: (([Float], Double) -> Void)?      // called on `queue`
    private var session: AVCaptureSession?

    init(queue: DispatchQueue) { self.queue = queue }

    static func devices() -> [AVCaptureDevice] {
        var kinds: [AVCaptureDevice.DeviceType] = [.builtInMicrophone, .externalUnknown]      // the names before macOS 14
        if #available(macOS 14, *) { kinds = [.microphone, .external] }
        return AVCaptureDevice.DiscoverySession(deviceTypes: kinds, mediaType: .audio, position: .unspecified).devices
            .filter { !$0.localizedName.hasPrefix("CADefaultDeviceAggregate") }     // service device created by macOS for the app itself
    }

    func start(_ device: AVCaptureDevice) throws {
        stop()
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
        onSamples?(AudioSource.mono(raw, channels: ch, pick: channel), asbd.mSampleRate)
    }

    static func mono(_ x: [Float], channels ch: Int, pick: ChannelChoice) -> [Float] {
        if ch == 1 { return x }
        let n = x.count / ch
        switch pick {
        case .left: return (0..<n).map { x[$0 * ch] }
        case .right: return (0..<n).map { x[$0 * ch + 1] }
        case .mix: return (0..<n).map { i in (0..<ch).reduce(Float(0)) { $0 + x[i * ch + $1] } / Float(ch) }
        }
    }
}
