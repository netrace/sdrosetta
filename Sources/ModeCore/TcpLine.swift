import Foundation
import CSystem

/// A network connection read by a thread of its own; what arrives goes to `queue`.
final class TcpLine: @unchecked Sendable {
    private let host: String, port: UInt16, queue: DispatchQueue, lock = NSLock(); private var line: Int = -1, over = false
    init(_ h: String, _ p: UInt16, queue q: DispatchQueue) { host = h; port = p; queue = q }
    /// `lost`: true if it had been connected.
    func start(ready: @escaping () -> Void, data: @escaping ([UInt8]) -> Void, lost: @escaping (Bool) -> Void) {
        let t = Thread { [self] in
            let f = sys_tcp(host, String(port), 6000); guard f != -1 else { queue.async { lost(false) }; return }
            lock.lock(); let late = over; if !late { line = f }; lock.unlock()
            if !late { queue.async(execute: ready) }
            var b = [UInt8](repeating: 0, count: 65536)
            while !late {
                lock.lock(); let end = over; lock.unlock(); if end { break }
                let n = Int(sys_read(f, &b, Int32(b.count), 200)); if n < 0 { queue.async { lost(true) }; break }
                if n > 0 { let d = Array(b[..<n]); queue.async { data(d) } }
            }
            // the same thread closes it: nobody is reading any more
            lock.lock(); line = -1; lock.unlock(); sys_close(f)
        }
        t.name = "rete"; t.start()
    }
    func send(_ b: [UInt8]) { lock.lock(); defer { lock.unlock() }; if line != -1 { _ = sys_write(line, b, Int32(b.count)) } }
    func cancel() { lock.lock(); over = true; lock.unlock() }
}
