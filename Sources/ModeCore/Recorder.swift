import Foundation

/// Recording requested by the user, at full quality. It always keeps the last seconds aside:
/// when the button is pressed the strange signal has usually already started. Always use it from the same queue.
public final class Recorder {
    public static let before = 30.0, longest = 300.0
    public struct Sheet: Codable {
        public var date: Date                   // time of the first sample
        public var seconds: Double, sampleRate: Double, before: Double      // seconds before the button was pressed
        public var source: String, radioKHz: Double?, radioMode: String?, signals: [String]
        public init(source: String, radioKHz: Double?, radioMode: String?, signals: [String]) {
            date = Date(); seconds = 0; sampleRate = 0; before = 0
            self.source = source; self.radioKHz = radioKHz; self.radioMode = radioMode; self.signals = signals
        }
    }
    private var x: [Float] = [], rate = 0.0, lead = 0, last = Date()
    public private(set) var on = false
    public init() {}

    /// False when the current recording has reached the maximum duration.
    public func push(_ s: [Float], _ r: Double) -> Bool {
        if r != rate { guard !on else { return false }; x = []; rate = r }
        x += s; last = Date()
        if on { return Double(x.count - lead) < Self.longest * r }
        // trimmed now and then, not at every block
        if Double(x.count) > (Self.before + 10) * r { x.removeFirst(x.count - Int(Self.before * r)) }
        return true
    }
    public func start() { x = Array(x.suffix(Int(Self.before * rate))); lead = x.count; on = true }
    /// Another frequency or another input: what went by no longer matters.
    public func forget() { x = []; on = false; lead = 0 }

    /// Closes and writes a 16-bit WAV and a JSON sheet with the same name.
    public func finish(_ folder: URL, _ sheet: Sheet) throws -> URL? {
        defer { on = false; lead = 0; x = Array(x.suffix(Int(Self.before * rate))) }
        guard on, !x.isEmpty else { return nil }
        var s = sheet; s.seconds = Double(x.count) / rate; s.sampleRate = rate; s.before = Double(lead) / rate; s.date = last.addingTimeInterval(-s.seconds)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMdd-HHmmss'Z'"
        let k = s.radioKHz.map { String(format: "-%.1fkHz", $0) } ?? ""
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let w = folder.appendingPathComponent("reg-\(f.string(from: s.date))\(k).wav")
        var d = Data(); func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }; func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + x.count * 2); d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(Int(rate)); u32(Int(rate) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(x.count * 2)
        x.map { Int16(max(-1, min(1, $0)) * 32767).littleEndian }.withUnsafeBytes { d.append(contentsOf: $0) }
        try d.write(to: w, options: .atomic)
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(s).write(to: w.deletingPathExtension().appendingPathExtension("json"), options: .atomic)
        return w
    }
}
