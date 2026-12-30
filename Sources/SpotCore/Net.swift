import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct NetProblem: Error { var text: String }

/// UDP with the same source port for the whole session, as PSKReporter asks. The socket is not tied to a network: it survives Wi-Fi changes.
final class Udp {
    private var fd: Int32 = -1
    deinit { if fd >= 0 { close(fd) } }

    func address(_ host: String, _ port: Int) throws -> sockaddr_in {
        var hint = addrinfo(), list: UnsafeMutablePointer<addrinfo>?
        hint.ai_family = AF_INET; hint.ai_socktype = SOCK_DGRAM
        let e = getaddrinfo(host, String(port), &hint, &list)
        defer { if let list { freeaddrinfo(list) } }
        guard e == 0, let a = list?.pointee.ai_addr else { throw NetProblem(text: "Non trovo \(host): \(String(cString: gai_strerror(e)))") }
        return a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
    }
    func send(_ d: Data, to a: sockaddr_in) throws {
        if fd < 0 { fd = socket(AF_INET, SOCK_DGRAM, 0) }
        guard fd >= 0 else { throw NetProblem(text: String(cString: strerror(errno))) }
        var a = a
        let n = d.withUnsafeBytes { b in withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, b.baseAddress, b.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } } }
        guard n == d.count else { throw NetProblem(text: "Invio non riuscito: \(String(cString: strerror(errno)))") }
    }
}

enum Http {
    /// Request that waits: call it only from the sending queue.
    static func post(_ url: URL, _ form: String, agent: String) throws -> String {
        var r = URLRequest(url: url, timeoutInterval: 20); r.httpMethod = "POST"; r.httpBody = Data(form.utf8)
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type"); r.setValue(agent, forHTTPHeaderField: "User-Agent")
        final class Box: @unchecked Sendable { var result: Result<String, NetProblem> = .failure(NetProblem(text: "Nessuna risposta")) }
        let box = Box(), done = DispatchSemaphore(value: 0), session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        session.dataTask(with: r) { d, a, e in
            let code = (a as? HTTPURLResponse)?.statusCode ?? 0
            if let e { box.result = .failure(NetProblem(text: e.localizedDescription)) }
            else if code != 200 { box.result = .failure(NetProblem(text: "WSPRnet risponde con errore \(code)")) }
            else { box.result = .success(String(decoding: d ?? Data(), as: UTF8.self)) }
            done.signal()
        }.resume()
        done.wait(); return try box.result.get()
    }
}
