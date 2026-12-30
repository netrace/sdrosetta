import Foundation

/// Sheet saved next to each clip.
public struct ClipInfo: Codable, Sendable {
    public struct Item: Codable, Sendable { public var mode: String, certainty: Int, lo: Double, hi: Double, snr: Double?, detail: String, text: String }
    public var date: Date, seconds: Double, sampleRate: Double
    public var main: Item                // the signal that triggered the save
    public var others: [Item]            // the others present at the same moment
    public var source: String?           // where it comes from: receiver, frequency and mode
    public var label: String?            // name given by the user: worth more than the automatic one
}

/// Archive of received clips (8 kHz 16-bit WAV + JSON sheet), with a space limit.
/// Always use it from the same queue.
public final class ClipStore {
    public let folder: URL
    public var maxBytes = 500_000_000, minFree = 2_000_000_000, every = 600.0
    public private(set) var bytes = 0, count = 0
    public private(set) var problem: String?
    public var source: String?
    private var lastSaved: [String: Double] = [:], bySignal: [Int: URL] = [:]
    private static let prefix = "clip-"

    public init(folder: URL) { self.folder = folder; recount() }

    /// New listening session: signal identifiers start over.
    public func newSession() { bySignal = [:]; lastSaved = [:] }

    private func files() -> [(wav: URL, size: Int)] {
        let f = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return f.filter { $0.pathExtension == "wav" && $0.lastPathComponent.hasPrefix(Self.prefix) }
            .map { ($0, (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }.sorted { $0.0.lastPathComponent < $1.0.lastPathComponent }
    }
    private func recount() { let f = files(); count = f.count; bytes = f.reduce(0) { $0 + $1.size } }
    private func sidecar(_ w: URL) -> URL { w.deletingPathExtension().appendingPathExtension("json") }
    public func info(_ w: URL) -> ClipInfo? { (try? Data(contentsOf: sidecar(w))).flatMap { try? Self.decoder.decode(ClipInfo.self, from: $0) } }
    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    /// Decides by itself what is worth keeping: one example per mode every ten minutes, unknown ones included.
    public func consider(_ d: ModeDetector) {
        for s in d.signals where d.time - s.last < 0.1 && bySignal[s.id] == nil {
            let slot = ModeDetector.slotted(s.hit.mode), known = s.hit.certainty > .described
            guard slot || s.seen >= (known ? 3 : 8),     // 20 s: before that a name may still arrive
                  !s.hit.mode.hasPrefix("Portante"), !s.hit.mode.hasPrefix("Tono"), !s.hit.mode.hasPrefix("Voce") else { continue }
            let key = known ? s.hit.mode : "\(s.hit.mode) \(Int(s.hit.center / 200))"
            if let t = lastSaved[key], d.time - t < every { continue }
            if save(s, d, label: nil) != nil { lastSaved[key] = d.time }
        }
    }

    /// Name given by the user. True if it was recorded.
    public func label(_ s: Signal, _ d: ModeDetector?, _ name: String) -> Bool {
        if let w = bySignal[s.id], FileManager.default.fileExists(atPath: w.path), var i = info(w) {
            i.label = name
            do { try Self.encoder.encode(i).write(to: sidecar(w), options: .atomic); return true } catch { problem = error.localizedDescription; return false }
        }
        guard let d, d.time - s.last < 20 else { return false }
        return save(s, d, label: name) != nil
    }

    private func item(_ s: Signal) -> ClipInfo.Item {
        .init(mode: s.hit.mode, certainty: s.hit.certainty.rawValue, lo: s.hit.lo, hi: s.hit.hi, snr: s.hit.snr.isFinite ? s.hit.snr : nil, detail: s.hit.detail, text: s.log)
    }
    private func save(_ s: Signal, _ d: ModeDetector, label: String?) -> URL? {
        let need = SyncMode.all.first { $0.name == s.hit.mode }.map { Double($0.nsym) * $0.sym + 5 } ?? 20
        let x = d.recent(seconds: max(20, need))
        guard x.count > 40_000 else { return nil }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let size = 44 + x.count * 2
            #if canImport(Darwin)
            let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
            #else
            let free = (try FileManager.default.attributesOfFileSystem(forPath: folder.path)[.systemFreeSize] as? NSNumber)?.int64Value
            #endif
            if let free, free < Int64(minFree) {
                problem = "Disco quasi pieno: non salvo altri spezzoni"; return nil
            }
            guard makeRoom(size) else { problem = "Archivio pieno di spezzoni con nome tuo: non salvo altro"; return nil }
            let now = Date(), f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss-SSS"
            let safe = s.hit.mode.map { $0.isLetter || $0.isNumber ? $0 : "_" }
            let w = folder.appendingPathComponent("\(Self.prefix)\(f.string(from: now))-\(String(safe))-\(s.id).wav")
            let info = ClipInfo(date: now, seconds: Double(x.count) / FS, sampleRate: FS, main: item(s),
                                others: d.signals.filter { $0.id != s.id && ModeDetector.isActive($0, at: d.time) }.map(item), source: source, label: label)
            try Self.encoder.encode(info).write(to: sidecar(w), options: .atomic)
            try Self.wav(x).write(to: w, options: .atomic)
            bySignal[s.id] = w; count += 1; bytes += size; problem = nil
            return w
        } catch { problem = "Non riesco a salvare lo spezzone: \(error.localizedDescription)"; return nil }
    }
    /// Makes room by removing the oldest. Those the user has named are never touched.
    private func makeRoom(_ size: Int) -> Bool {
        if bytes + size <= maxBytes { return true }
        recount()
        for f in files() where bytes + size > maxBytes {
            guard let i = info(f.wav), i.label == nil else { continue }
            guard (try? FileManager.default.removeItem(at: f.wav)) != nil else { continue }
            try? FileManager.default.removeItem(at: sidecar(f.wav)); bytes -= f.size; count -= 1
        }
        return bytes + size <= maxBytes
    }
    static func wav(_ x: [Float]) -> Data {
        var d = Data()
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + x.count * 2); d.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(Int(FS)); u32(Int(FS) * 2); u16(2); u16(16); d.append(contentsOf: Array("data".utf8)); u32(x.count * 2)
        x.map { Int16(max(-1, min(1, $0)) * 32767).littleEndian }.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}
