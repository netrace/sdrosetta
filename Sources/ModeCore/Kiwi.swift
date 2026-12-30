import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum KiwiMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case usb = "USB", lsb = "LSB", cw = "CW", am = "AM", fm = "NBFM"
    public var id: String { rawValue }
}

/// Where and how to listen.
public struct KiwiTune: Codable, Equatable, Sendable {
    /// The program running on the receiver. KiwiSDR stops at 32 MHz, the others do not.
    public enum Kind: String, CaseIterable, Codable, Sendable, Identifiable { case kiwi = "KiwiSDR", open = "OpenWebRX", web = "WebSDR", stick = "RTL-SDR"; public var id: String { rawValue } }
    /// Missing in choices saved before version 2.7.
    private var sort: Kind?
    public var kind: Kind { get { sort ?? .kiwi } set { sort = newValue == .kiwi ? nil : newValue } }
    public var base: URL? { kind == .kiwi ? KiwiSource.base(url) : kind == .stick ? (url.isEmpty ? nil : URL(string: StickSource.plugged(url) ? "usb:" : "tcp://" + url.replacingOccurrences(of: "rtl_tcp://", with: ""))) : OpenWebSource.base(url) }
    public var limits: ClosedRange<Double> { kind == .kiwi ? 10...32000 : kind == .stick ? 500...1_766_000 : 5...12_000_000 }
    /// Sticks only: gain in dB (nil: automatic) and error of the crystal in parts per million.
    public var gain: Double?, error: Int?
    public var ppm: Int { get { error ?? 0 } set { error = newValue == 0 ? nil : newValue } }
    public var url = "", name = "", kHz = 14074.0, mode = KiwiMode.usb, lo = 200.0, hi = 3200.0
    public init() {}
    /// Tone produced in CW by a signal exactly on the chosen frequency.
    public static let cwTone = 700.0
    public var label: String { Self.show(kHz) + " kHz " + mode.rawValue }
    public static func show(_ k: Double) -> String {
String(format: "%.2f", locale: Locale(identifier: "it_IT"), k)
    }
    /// Accepts 14074, 14074,5, 14.074,50 and also MHz written as 14,074.
    /// `band`: what the receiver covers, in kHz; 145,5 is then read as the 145500 that falls inside.
    public static func parse(_ s: String, limits: ClosedRange<Double> = 10...32000, band: ClosedRange<Double>? = nil) -> Double? {
        var t = s.lowercased().replacingOccurrences(of: "khz", with: "").replacingOccurrences(of: " ", with: "")
        let mhz = t.hasSuffix("mhz"); if mhz { t = String(t.dropLast(3)) }
        if t.contains(","), t.contains(".") { t = t.replacingOccurrences(of: ".", with: "") }
        t = t.replacingOccurrences(of: ",", with: ".")
        guard var v = Double(t) else { return nil }
        if mhz || v <= 32 { v *= 1000 } else if let band, !band.contains(v), band.contains(v * 1000) { v *= 1000 }
        return limits.contains(v) ? (v * 1000).rounded() / 1000 : nil
    }
    /// Radio frequency (kHz) of a signal that sits at f Hz in the audio.
    public func radio(_ f: Double) -> Double? {
        switch mode { case .usb: return kHz + f / 1000; case .lsb: return kHz - f / 1000; case .cw: return kHz + (f - Self.cwTone) / 1000; default: return nil }
    }
    /// On WWV and WWVH date and time are on a 100 Hz tone, which the usual filter would cut.
    var onWwv: Bool { mode == .usb && [2500.0, 5000, 10000, 15000, 20000, 25000].contains { abs($0 - kHz) < 0.02 } }
    var command: String {
        let (m, a, b, f): (String, Double, Double, Double) = switch mode {
        case .usb: ("usb", onWwv ? min(lo, 50) : lo, hi, kHz)
        case .lsb: ("lsb", -hi, -lo, kHz)
        case .cw: ("usb", Self.cwTone - 400, Self.cwTone + 400, kHz - Self.cwTone / 1000)
        case .am: ("am", -hi, hi, kHz)
        case .fm: ("nbfm", -6000, 6000, kHz)
        }
        return String(format: "SET mod=%@ low_cut=%.0f high_cut=%.0f freq=%.3f", locale: Locale(identifier: "en_US_POSIX"), m, a, b, f)
    }
}

/// Receives the audio of a KiwiSDR with the same protocol as its web page. One connection at a time.
public final class KiwiSource {
    public enum State: Equatable, Sendable { case off, connecting, on, waiting(String), failed(String) }
    public var onSamples: (([Float], Double) -> Void)?       // called on `queue`
    public var onState: ((State) -> Void)?
    public private(set) var smeter = -127.0                  // dBm
    private let queue: DispatchQueue, session: URLSession
    private var task: URLSessionWebSocketTask?, gen = 0, tune = KiwiTune()
    private var rate = 12000.0, ready = false, skip = 0.0, tries = 0, heard = false, timer: DispatchSourceTimer?, lastData = DispatchTime.now()
    private var state = State.off { didSet { if state != oldValue { onState?(state) } } }

    public init(queue: DispatchQueue) {
        self.queue = queue
        let q = OperationQueue(); q.underlyingQueue = queue; q.maxConcurrentOperationCount = 1
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 15
        session = URLSession(configuration: c, delegate: nil, delegateQueue: q)
    }

    // to be called on `queue`
    public func start(_ t: KiwiTune) { stop(); tune = t; tries = 0; heard = false; ask() }
    public func stop() { close(); state = .off }
    /// Changes frequency, mode or filter without reconnecting.
    public func retune(_ t: KiwiTune) {
        if t.url != tune.url { if state != .off { start(t) }; return }
        tune = t
        if ready { send(t.command); skip = 0.6 }
    }

    /// Web page address → audio stream address.
    public static func base(_ s: String) -> URL? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.contains("://") { t = "http://" + t }
        guard var c = URLComponents(string: t), let h = c.host, !h.isEmpty, h.contains("."), ["http", "https"].contains(c.scheme ?? "") else { return nil }
        c.path = ""; c.query = nil; c.fragment = nil; c.user = nil; c.password = nil
        return c.url
    }
    private func close() {
        gen += 1; timer?.cancel(); timer = nil; ready = false
        task?.cancel(with: .goingAway, reason: nil); task = nil
    }
    /// Before connecting, the receiver is asked whether it accepts programs: those that want only browsers often do not answer at all, and one would be left waiting.
    private func ask() {
        guard let b = Self.base(tune.url) else { connect(); return }
        state = .connecting; let g = gen
        session.dataTask(with: URLRequest(url: b.appendingPathComponent("status"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)) { [weak self] d, _, _ in
            guard let self, g == gen else { return }
            if let s = d.flatMap(KiwiServer.status), s.apps == 0 { return fail("Questo KiwiSDR accetta solo il browser, non i programmi: è una scelta del gestore. Scegline un altro") }
            connect()
        }.resume()
    }
    private func connect() {
        guard let b = Self.base(tune.url), var c = URLComponents(url: b, resolvingAgainstBaseURL: false) else { state = .failed("Indirizzo del KiwiSDR non valido"); return }
        c.scheme = c.scheme == "https" ? "wss" : "ws"; c.path = "/\(Int(Date().timeIntervalSince1970 * 1000))/SND"
        state = .connecting; lastData = .now()
        let t = session.webSocketTask(with: c.url!); t.maximumMessageSize = 4 << 20
        task = t; t.resume()
        send("SET auth t=kiwi p=")
        receive(t, gen)
        let k = DispatchSource.makeTimerSource(queue: queue); k.schedule(deadline: .now() + 2, repeating: 2)
        k.setEventHandler { [weak self] in
            guard let self else { return }
            if ready { send("SET keepalive") }
            if DispatchTime.now().uptimeNanoseconds - lastData.uptimeNanoseconds > 12_000_000_000 { drop("non risponde") }
        }
        k.resume(); timer = k
    }
    private func send(_ s: String) { task?.send(.string(s)) { _ in } }
    private func receive(_ t: URLSessionWebSocketTask, _ g: Int) {
        t.receive { [weak self] r in
            guard let self, g == self.gen else { return }
            switch r {
            case .success(let m):
                switch m {
                case .data(let d): self.message([UInt8](d))
                case .string(let s): self.message([UInt8](s.utf8))
                @unknown default: break
                }
                if g == self.gen { self.receive(t, g) }
            case .failure(let e): self.drop(e.localizedDescription)
            }
        }
    }
    /// Dropped line: it is retried a few times, less and less often.
    private func drop(_ why: String) {
        close(); tries += 1
        guard tries <= 5 else { state = .failed("KiwiSDR non raggiungibile: \(why)"); return }
        let s = [3, 6, 12, 25, 50][tries - 1], g = gen
        state = .waiting("KiwiSDR: collegamento caduto (\(why)). Riprovo fra \(s) s")
        queue.asyncAfter(deadline: .now() + .seconds(s)) { [weak self] in if let self, self.gen == g { self.connect() } }
    }
    private func fail(_ m: String) { close(); state = .failed(m) }

    private func message(_ d: [UInt8]) {
        guard d.count > 3 else { return }
        lastData = .now()
        if d[0] == 0x4D, d[1] == 0x53, d[2] == 0x47 { params(String(decoding: d[4...], as: UTF8.self)) }          // MSG
        else if d[0] == 0x53, d[1] == 0x4E, d[2] == 0x44, d.count > 10, ready { audio(d) }                         // SND
    }
    private func params(_ s: String) {
        for p in s.split(separator: " ") {
            let k = p.split(separator: "=", maxSplits: 1).map(String.init), v = k.count > 1 ? k[1] : ""
            switch k[0] {
            // closed while receiving: the owner limits programs other than the browser. It is their choice: we do not insist
            case "too_busy" where state == .on: return fail("Il gestore di questo KiwiSDR accetta pochi programmi esterni insieme\(Int(v).map { " (massimo \($0))" } ?? ""): scegline un altro")
            // if we were already listening, the slot may still be our previous one: retry
            case "too_busy" where heard: return drop("al rientro i posti sono occupati")
            case "too_busy": return fail("Questo KiwiSDR ha tutti i posti occupati: scegline un altro o riprova più tardi")
            case "badp" where v != "0": return fail(v == "1" ? "Questo KiwiSDR chiede una password" : "Questo KiwiSDR rifiuta il collegamento: forse ne hai già uno aperto")
            case "down": return fail("Questo KiwiSDR è spento per manutenzione")
            case "ip_limit": return fail("Hai raggiunto il limite di tempo giornaliero di questo KiwiSDR")
            case "inactivity_timeout": return fail("Il KiwiSDR ha chiuso il collegamento per limite di tempo: premi Ascolta per riprendere")
            case "redirect":
                guard let u = v.removingPercentEncoding, Self.base(u) != nil else { return fail("Questo KiwiSDR rimanda a un altro indirizzo non valido") }
                tries += 1; guard tries < 4 else { return fail("Questo KiwiSDR rimanda di continuo ad altri indirizzi") }
                let keep = tune; close(); tune.url = u; connect(); tune = keep; return
            case "audio_rate": if let r = Int(v) { send("SET AR OK in=\(r) out=48000") }
            case "sample_rate":
                rate = Double(v).flatMap { $0 > 4000 && $0 < 100_000 ? $0 : nil } ?? 12000
                for c in ["SET squelch=0 max=0", "SET genattn=0", "SET gen=0 mix=-1", tune.command,
                          "SET agc=1 hang=0 thresh=-100 slope=6 decay=1000 manGain=50", "SET compression=0", "SET ident_user=SDRosetta", "SET keepalive"] { send(c) }
                ready = true; skip = 0.8
            default: break
            }
        }
    }
    private func audio(_ d: [UInt8]) {
        let flags = d[3]
        guard flags & 0x18 == 0 else { return }                   // compressed or stereo: it only arrives before the commands take effect
        smeter = Double(Int(d[8]) << 8 | Int(d[9])) / 10 - 127
        let little = flags & 0x80 != 0, n = (d.count - 10) / 2
        var x = [Float](repeating: 0, count: n)
        for i in 0..<n { let a = UInt16(d[10 + 2 * i]), b = UInt16(d[11 + 2 * i]); x[i] = Float(Int16(bitPattern: little ? b << 8 | a : a << 8 | b)) / 32768 }
        state = .on; tries = 0; heard = true
        if skip > 0 { skip -= Double(n) / rate; return }           // filter and AGC settling after tuning
        onSamples?(x, rate)
    }
}

/// Public list of receivers.
public struct KiwiServer: Identifiable, Equatable, Sendable {
    public var url: String, name: String, place: String, antenna: String, users: Int, max: Int, snr: Int, limits: Bool, lat: Double?, lon: Double?
    public var id: String { url }
    /// Distance from a locator, km, if the receiver says where it is.
    public func km(from grid: String) -> Int? { lat.flatMap { a in lon.flatMap { WebServer.km(grid, a, $0) } } }
    public var free: Int { Swift.max(0, max - users) }

    public static let listURL = URL(string: "http://rx.linkfanel.net/kiwisdr_com.js")!
    /// The file is a JavaScript fragment: the list is taken and the trailing commas removed.
    public static func parse(_ d: Data) -> [KiwiServer] {
        var s = String(decoding: d, as: UTF8.self)
        guard let a = s.firstIndex(of: "["), let b = s.lastIndex(of: "]"), a < b else { return [] }
        s = String(s[a...b]).replacingOccurrences(of: ",\\s*([\\]}])", with: "$1", options: .regularExpression)
        guard let l = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        return l.compactMap { k in
            let t = { (n: String) in (k[n] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            guard let u = KiwiSource.base(t("url"))?.absoluteString, t("offline") != "yes", seen.insert(u).inserted else { return nil }
            let at = t("gps").split(whereSeparator: { "(), ".contains($0) }).compactMap { Double($0) }
            return KiwiServer(url: u, name: t("name"), place: t("loc"), antenna: t("antenna"), users: Int(t("users")) ?? 0, max: Int(t("users_max")) ?? 0,
                              snr: Int(t("snr").split(separator: ",").last ?? "") ?? 0, limits: t("sdr_hw").contains("Limits"), lat: at.count == 2 ? at[0] : nil, lon: at.count == 2 ? at[1] : nil)
        }
    }
    /// Current status asked of the receiver itself.
    /// `apps`: how many programs other than the browser the owner accepts at once (nil = not declared).
    public static func status(_ d: Data) -> (users: Int, max: Int, apps: Int?)? {
        var v: [String: String] = [:]
        for l in String(decoding: d, as: UTF8.self).split(whereSeparator: \.isNewline) { let p = l.split(separator: "=", maxSplits: 1); if p.count == 2 { v[String(p[0])] = String(p[1]) } }
        guard let u = v["users"].flatMap({ Int($0) }), let m = v["users_max"].flatMap({ Int($0) }) else { return nil }
        return (u, m, v["ext_api"].flatMap { Int($0) })
    }
}
