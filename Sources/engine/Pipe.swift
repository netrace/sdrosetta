import Foundation
import CSystem

// The two pipes to the window. Every piece, both ways: length (4 bytes, little-endian, of what follows), kind (1 byte), content.
//   J  JSON: from the window a command, from here one section of what is to be shown
//   A  sound: rate and channels (4 bytes each), then 32 bit floats. From the window what the card hears, from here what to play
//   W  waterfall: width, height, then rows from the top, 4 bytes per pixel (R G B X)
//   I  image: id, width, height, rows ready, then 4 bytes per pixel (R G B X)
//   S  voice to be transcribed: id, rate, length of the languages, the languages (it_IT,en_GB), then 32 bit floats. The answer is the command "spoken"
enum Pipe {
    private static let q = DispatchQueue(label: "pipe")
    static func send(_ kind: Character, _ parts: [Data]) {
        q.async {
            let n = UInt32(1 + parts.reduce(0) { $0 + $1.count }); var d = numbers([n]); d.append(kind.asciiValue!); parts.forEach { d.append($0) }
            _ = d.withUnsafeBytes { fwrite($0.baseAddress, 1, $0.count, stdout) }; fflush(stdout)
        }
    }
    static func numbers(_ v: [UInt32]) -> Data { v.map(\.littleEndian).withUnsafeBytes { Data($0) } }
    static func number(_ d: Data, _ i: Int) -> Int { (0..<4).reduce(0) { $0 | Int(d[d.startIndex + i + $1]) << (8 * $1) } }
    private static func take(_ n: Int) -> Data? {
        var d = Data(count: n), got = 0
        while got < n { let k = d.withUnsafeMutableBytes { fread($0.baseAddress! + got, 1, n - got, stdin) }; if k <= 0 { return nil }; got += k }
        return d
    }
    /// Reads until the window closes the pipe.
    static func listen(_ f: @escaping (Character, Data) -> Void, end: @escaping () -> Void) {
        sys_plain_pipes(); sys_no_pipe_signal()
        let t = Thread {
            while let h = take(4) { let n = number(h, 0); guard n > 0, n < 1 << 26, let b = take(n) else { break }; f(Character(UnicodeScalar(b[0])), Data(b.dropFirst())) }
            end()
        }
        t.name = "pipe"; t.start()
    }
}
