import Foundation
import CSystem
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct NetProblem: Error { var text: String }

/// UDP with the same source port for the whole session, as PSKReporter asks. The socket is not tied to a network: it survives Wi-Fi changes.
final class Udp {
    private var fd = -1
    deinit { if fd != -1 { sys_close(fd) } }

    func address(_ host: String, _ port: Int) throws -> [UInt8] {
        var a = [UInt8](repeating: 0, count: 16)
        guard sys_address(host, String(port), &a) == 0 else { throw NetProblem(text: "Non trovo \(host)") }
        return a
    }
    func send(_ d: Data, to a: [UInt8]) throws {
        if fd == -1 { fd = sys_udp() }
        guard fd != -1, sys_udp_send(fd, a, [UInt8](d), Int32(d.count)) == 0 else { throw NetProblem(text: "Invio non riuscito") }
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
