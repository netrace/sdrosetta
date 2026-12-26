import Foundation

/// Fake servers, only on 127.0.0.1.
func local(_ port: Int) -> sockaddr_in {
    var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = in_port_t(port).bigEndian; a.sin_addr.s_addr = inet_addr("127.0.0.1"); return a
}
func open(_ kind: Int32, _ port: Int = 0) -> (fd: Int32, port: Int) {
    let fd = socket(AF_INET, kind, 0); var a = local(port), yes: Int32 = 1, n = socklen_t(MemoryLayout<sockaddr_in>.size)
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, 4)
    let ok = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, n) == 0 && getsockname(fd, $0, &n) == 0 } }
    precondition(ok, "non riesco ad aprire una porta locale"); return (fd, Int(in_port_t(bigEndian: a.sin_port)))
}

final class FakePsk {
    let fd: Int32, port: Int; private(set) var sources: Set<Int> = []
    init() { (fd, port) = open(SOCK_DGRAM) }
    /// Everything that has arrived; `wait` in seconds for the first one.
    func take(wait: Double = 0.02) -> [Data] {
        var out: [Data] = [], b = [UInt8](repeating: 0, count: 70000), ms = Int32(wait * 1000)
        while true {
            var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0); guard poll(&p, 1, ms) > 0 else { return out }
            var a = sockaddr_in(), l = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &b, b.count, 0, $0, &l) } }
            out.append(Data(b[0..<n])); sources.insert(Int(in_port_t(bigEndian: a.sin_port))); ms = 5
        }
    }
}

final class FakeWspr: @unchecked Sendable {
    let port: Int; private let fd: Int32, lock = NSLock(); private var got: [String] = [], reply = "1 out of 1 spot(s) added", code = 200
    init(port: Int = 0) {
        (fd, self.port) = open(SOCK_STREAM, port); listen(fd, 8)
        Thread.detachNewThread { [self] in
            while true {
                let c = accept(fd, nil, nil); if c < 0 { return }
                var d = Data(), b = [UInt8](repeating: 0, count: 8192)
                while true {
                    let n = read(c, &b, b.count); if n <= 0 { break }; d.append(contentsOf: b[0..<n])
                    let s = String(decoding: d, as: UTF8.self)
                    if let h = s.range(of: "\r\n\r\n"), let r = s.range(of: "content-length: ", options: .caseInsensitive), let k = Int(s[r.upperBound...].prefix { $0.isNumber }), s[h.upperBound...].utf8.count >= k { break }
                }
                let (t, k): (String, Int) = lock.withLock { got.append(String(decoding: d, as: UTF8.self)); return (reply, code) }
                let a = "HTTP/1.1 \(k) X\r\nContent-Length: \(t.utf8.count)\r\nConnection: close\r\n\r\n\(t)"
                _ = a.withCString { write(c, $0, strlen($0)) }; close(c)
            }
        }
    }
    func answer(_ t: String, _ k: Int = 200) { lock.withLock { reply = t; code = k } }
    func take() -> [String] { lock.withLock { defer { got = [] }; return got } }
}

/// IPFIX reader written from the specification, without using anything from SpotCore: it learns the formats from the descriptors, like the server.
final class Reader {
    struct Packet { var time: Int, sequence: Int, id: Int, described: Int, receiver: [Int: String], spots: [[Int: String]], bytes: Int }
    struct Bad: Error { var why: String }
    private var formats: [Int: [(Int, Int)]] = [:]
    func read(_ d: Data) throws -> Packet {
        let b = [UInt8](d); var p = 0
        func num(_ n: Int, _ end: Int) throws -> Int { guard p + n <= end else { throw Bad(why: "fuori dai limiti") }; defer { p += n }; return b[p..<p + n].reduce(0) { $0 << 8 | Int($1) } }
        guard try num(2, b.count) == 10, try num(2, b.count) == b.count else { throw Bad(why: "intestazione") }
        var out = Packet(time: try num(4, b.count), sequence: try num(4, b.count), id: try num(4, b.count), described: 0, receiver: [:], spots: [], bytes: b.count)
        while p < b.count {
            let start = p, set = try num(2, b.count), len = try num(2, b.count), end = start + len
            guard len >= 4, len % 4 == 0, end <= b.count else { throw Bad(why: "lunghezza del blocco \(set)") }
            if set == 2 || set == 3 {
                let id = try num(2, end), n = try num(2, end); if set == 3 { guard try num(2, end) == 1 else { throw Bad(why: "scope") } }
                var f: [(Int, Int)] = []
                for _ in 0..<n { let k = try num(2, end), size = try num(2, end); if k >= 0x8000 { guard try num(4, end) == 30351 else { throw Bad(why: "ente") } }; f.append((k & 0x7FFF, size)) }
                formats[id] = f; out.described += 1
            } else {
                guard let f = formats[set] else { throw Bad(why: "formato \(set) mai descritto") }
                while end - p >= 4 {
                    var r: [Int: String] = [:]
                    for (k, size) in f {
                        if size == 0xFFFF { let l = try num(1, end); guard p + l <= end else { throw Bad(why: "testo") }; r[k] = String(decoding: b[p..<p + l], as: UTF8.self); p += l }
                        else { let v = try num(size, end); r[k] = String(k == 6 ? Int(Int8(truncatingIfNeeded: v)) : v) }
                    }
                    if r[2] != nil { out.receiver = r } else { out.spots.append(r) }
                }
            }
            guard b[p..<end].allSatisfy({ $0 == 0 }), end - p < 4 else { throw Bad(why: "riempimento") }
            p = end
        }
        return out
    }
}
