import Foundation

/// Datagrams for PSKReporter: reduced IPFIX, as in https://pskreporter.info/pskdev.html
public enum PskPacket {
    /// Fields of each spot, in the order of the specification. Without SNR, with 4 frequency bytes, they are the published templates;
    /// with SNR the iMD is missing, which we do not measure (WSJT-X does the same: making up a zero would be false).
    public struct Layout: Sendable, Hashable {
        public var id: UInt16, snr: Bool, grid: Bool, wide: Bool      // `wide`: 5-byte frequency, needed above 4.29 GHz
        public init(id: UInt16, snr: Bool, grid: Bool, wide: Bool) { self.id = id; self.snr = snr; self.grid = grid; self.wide = wide }
        static let plain = Layout(id: 0x9993, snr: false, grid: true, wide: true), full = Layout(id: 0x9994, snr: true, grid: true, wide: true)
    }
    public struct Receiver: Sendable, Equatable {
        public var call: String, grid: String, software: String, antenna: String
        public init(call: String, grid: String, software: String, antenna: String) { self.call = call; self.grid = grid; self.software = software; self.antenna = antenna }
    }
    static let receiverID: UInt16 = 0x9992, limit = 952       // cautious limit so as not to split the datagram, the same as WSJT-X

    static func be(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * (n - 1 - $0))) } }
    /// One-byte length and UTF-8 text, cut without splitting a letter.
    static func text(_ s: String, _ most: Int) -> [UInt8] {
        var t = s; while t.utf8.count > most { t.removeLast() }
        return [UInt8(t.utf8.count)] + Array(t.utf8)
    }
    /// Block: code, total length, data, zeros up to a multiple of four.
    static func block(_ id: UInt16, _ body: [UInt8]) -> [UInt8] {
        let pad = (4 - body.count % 4) % 4
        return be(Int(id), 2) + be(4 + body.count + pad, 2) + body + [UInt8](repeating: 0, count: pad)
    }
    private static func field(_ n: Int, _ size: Int = 0xFFFF) -> [UInt8] { be(0x8000 | n, 2) + be(size, 2) + be(30351, 4) }

    static func describeReceiver(antenna: Bool) -> [UInt8] {
        block(3, be(Int(receiverID), 2) + be(antenna ? 4 : 3, 2) + be(1, 2) + field(2) + field(4) + field(8) + (antenna ? field(9) : []))
    }
    static func describe(_ l: Layout) -> [UInt8] {
        let a: [UInt8] = field(1) + field(5, l.wide ? 5 : 4), b: [UInt8] = (l.snr ? field(6, 1) : []) + field(10) + field(11, 1)
        let c: [UInt8] = (l.grid ? field(3) : []) + be(150, 2) + be(4, 2)
        return block(2, be(Int(l.id), 2) + be(5 + (l.snr ? 1 : 0) + (l.grid ? 1 : 0), 2) + a + b + c)
    }
    static func receiver(_ r: Receiver) -> [UInt8] {
        let ant: [UInt8] = r.antenna.isEmpty ? [] : text(r.antenna, 128)
        return block(receiverID, text(r.call, 32) + text(r.grid, 16) + text(r.software, 80) + ant)
    }
    static func record(_ s: Spot, _ l: Layout, test: Bool) -> [UInt8] {
        let a: [UInt8] = text(s.call, 32) + be(s.hz, l.wide ? 5 : 4), snr: [UInt8] = l.snr ? [UInt8(bitPattern: Int8(clamping: s.snr ?? 0))] : []
        let b: [UInt8] = text(s.mode, 16) + [test ? 0x81 : 1], g: [UInt8] = l.grid ? text(s.grid ?? "", 16) : []
        return a + snr + b + g + be(Int(s.time.timeIntervalSince1970), 4)
    }
    /// Complete datagram. `groups`: spots divided by format.
    public static func datagram(_ r: Receiver, _ groups: [(Layout, [Spot])], describing: [Layout], time: Date, sequence: UInt32, id: UInt32, test: Bool = false) -> Data {
        var body: [UInt8] = describing.isEmpty ? [] : describeReceiver(antenna: !r.antenna.isEmpty)
        for l in describing { body += describe(l) }
        body += receiver(r)
        for (l, spots) in groups where !spots.isEmpty { body += block(l.id, spots.flatMap { record($0, l, test: test) }) }
        let head: [UInt8] = be(10, 2) + be(16 + body.count, 2) + be(Int(time.timeIntervalSince1970), 4) + be(Int(sequence), 4) + be(Int(id), 4)
        return Data(head + body)
    }
    /// As above with the app's formats: with and without SNR.
    static func datagram(_ r: Receiver, _ spots: [Spot], describe: Bool, time: Date, sequence: UInt32, id: UInt32, test: Bool) -> Data {
        datagram(r, [(.plain, spots.filter { $0.snr == nil }), (.full, spots.filter { $0.snr != nil })], describing: describe ? [.plain, .full] : [], time: time, sequence: sequence, id: id, test: test)
    }
}
