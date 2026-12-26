import Foundation

/// What the user chooses in the setup. Everything off at the start.
public struct SpotSettings: Codable, Equatable, Sendable {
    public var pskReporter = false, wsprnet = false
    public var call = "", grid = "", antenna = ""       // the antenna is optional and is shown on the map
    public init(pskReporter: Bool = false, wsprnet: Bool = false, call: String = "", grid: String = "", antenna: String = "") {
        self.pskReporter = pskReporter; self.wsprnet = wsprnet; self.call = call; self.grid = grid; self.antenna = antenna
    }
    /// What is missing in order to send; empty if everything is in place.
    public var problems: [String] {
        (Rules.validCall(call) ? [] : ["Nominativo mancante o non valido"]) + (Rules.grid(grid) == nil ? ["Locatore mancante o non valido"] : [])
    }
}

/// Servers and clocks. There is no default value, so as not to reach the real servers unintentionally.
public struct SpotEnvironment: Sendable {
    public var host: @Sendable () -> String, port: Int, wsprnet: URL, test: Bool
    public var uptime: @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime }     // for the intervals: it does not jump if the time is corrected
    public var date: @Sendable () -> Date = { Date() }
    public var random: @Sendable () -> Double = { Double.random(in: 0..<1) }
    /// `test`: marks the spots as a test (bit 0x80 of informationSource).
    public init(host: String, port: Int, wsprnet: URL, test: Bool) { self.host = { host }; self.port = port; self.wsprnet = wsprnet; self.test = test }
    public static let live = SpotEnvironment(host: "report.pskreporter.info", port: 4739, wsprnet: URL(string: "http://wsprnet.org/post/")!, test: false)
}

public struct SpotStatus: Equatable, Sendable {
    public struct Site: Equatable, Sendable {
        public var active = false               // on and with valid station data
        public var waiting = 0, sent = 0        // queued; handed to the network since it was turned on
        public var lastSent: Date?, problem: String?
        public init() {}
    }
    public var pskReporter = Site(), wsprnet = Site()
    public var missing: [String] = []           // `SpotSettings.problems`, only if a site is on
    public init() {}
}

/// Sending engine. It can be called from any thread; the network works on its own.
public final class SpotSender: @unchecked Sendable {
    /// At every change, from any thread.
    public var onStatus: (@Sendable (SpotStatus) -> Void)? { get { lock.withLock { told } } set { lock.withLock { told = newValue } } }

    private let env: SpotEnvironment, software: String, lock = NSLock(), work = DispatchQueue(label: "invio nominativi", qos: .utility), one = NSLock()
    private var told: (@Sendable (SpotStatus) -> Void)?
    private var settings = SpotSettings(), state = SpotStatus(), pskTurn = 0, wsprTurn = 0       // they change when the queue starts over
    private var psk: PskLine, wspr = WsprLine(), udp = Udp(), timer: DispatchSourceTimer?

    /// `software`: name and version of the app, visible in the sites' statistics. `automatic` false: the steps are given by whoever calls `step()` (test bench).
    public init(environment: SpotEnvironment, software: String, automatic: Bool = true) {
        env = environment; self.software = software; psk = PskLine(now: env.uptime(), random: env.random())
        guard automatic else { return }
        let t = DispatchSource.makeTimerSource(queue: work)
        t.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1)); t.setEventHandler { [weak self] in self?.step() }
        t.resume(); timer = t
    }
    deinit { timer?.cancel() }

    public var status: SpotStatus { lock.withLock { state } }

    /// To be called at launch and at every change of the setup. If the station changes, or it is turned off, what was queued is thrown away.
    public func configure(_ s: SpotSettings) {
        var n = s; n.call = Rules.tidy(s.call); n.grid = Rules.grid(s.grid) ?? s.grid; n.antenna = s.antenna.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.withLock {
            guard n != settings else { return }
            let station = n.call != settings.call || n.grid != settings.grid || n.antenna != settings.antenna, ok = n.problems.isEmpty
            let a = ok && n.pskReporter, b = ok && n.wsprnet
            settings = n
            if station || a != state.pskReporter.active { pskTurn += 1; psk = PskLine(now: env.uptime(), random: env.random()); udp = Udp(); state.pskReporter = .init(); state.pskReporter.active = a }
            if station || b != state.wsprnet.active { wsprTurn += 1; wspr = WsprLine(); state.wsprnet = .init(); state.wsprnet.active = b }
            state.missing = n.pskReporter || n.wsprnet ? n.problems : []
        }
        tell()
    }

    /// A received callsign. Returns nil if it entered the queue, otherwise the reason for the refusal.
    @discardableResult public func hear(_ s: Spot) -> Refusal? {
        let r: Refusal? = lock.withLock {
            guard state.pskReporter.active else { return .off }
            if let r = Rules.check(s, me: settings.call, now: env.date()) { return r }
            defer { state.pskReporter.waiting = psk.queue.count }
            return psk.add(s, now: env.uptime())
        }
        if r == nil { tell() }
        return r
    }
    @discardableResult public func hear(_ s: WsprSpot) -> Refusal? {
        let r: Refusal? = lock.withLock {
            guard state.wsprnet.active else { return .off }
            if let r = Rules.check(s, me: settings.call, now: env.date()) { return r }
            defer { state.wsprnet.waiting = wspr.queue.count }
            return wspr.add(s, now: env.uptime(), random: env.random())
        }
        if r == nil { tell() }
        return r
    }

    /// Sends what is due. Called by the internal timer.
    public func step() { one.withLock { stepPsk(); stepWspr() } }

    private func tell() { let (f, s) = lock.withLock { (told, state) }; f?(s) }

    private func stepPsk() {
        let (parcels, socket, g): ([PskLine.Parcel], Udp, Int) = lock.withLock {
            guard state.pskReporter.active else { return ([], udp, pskTurn) }
            let r = PskPacket.Receiver(call: settings.call, grid: settings.grid, software: software, antenna: settings.antenna)
            let p = psk.due(now: env.uptime(), date: env.date(), random: env.random(), receiver: r, test: env.test)
            state.pskReporter.waiting = psk.queue.count
            return (p, udp, pskTurn)
        }
        guard !parcels.isEmpty else { return }
        var problem: String?
        do {
            let a = try socket.address(env.host(), env.port)
            for p in parcels {
                // turned off or changed in the meantime: stop
                guard lock.withLock({ pskTurn == g }) else { return }
                try socket.send(p.data, to: a)
                lock.withLock { if pskTurn == g { psk.sent(p, now: env.uptime()); state.pskReporter.sent += p.items.count; state.pskReporter.lastSent = env.date() } }
            }
        } catch { problem = (error as? NetProblem)?.text ?? error.localizedDescription }
        lock.withLock {
            guard pskTurn == g else { return }
            psk.finished(ok: problem == nil, now: env.uptime(), random: env.random())
            state.pskReporter.waiting = psk.queue.count; state.pskReporter.problem = problem
        }
        tell()
    }

    private func stepWspr() {
        let (items, me, g): ([WsprLine.Item], SpotSettings, Int) = lock.withLock {
            guard state.wsprnet.active else { return ([], settings, wsprTurn) }
            let i = wspr.due(now: env.uptime(), date: env.date()); state.wsprnet.waiting = wspr.queue.count
            return (i, settings, wsprTurn)
        }
        guard !items.isEmpty else { return }
        var problem: String?, refused = 0
        for i in items {
            guard lock.withLock({ wsprTurn == g }) else { return }
            do {
                let a = try Http.post(env.wsprnet, WsprLine.form(i.spot, call: me.call, grid: me.grid, version: software), agent: software)
                // reply from the site: "1 out of 1 spot(s) added"; zero means duplicate or rejected, and we do not insist
                guard a.contains("spot(s) added") else { throw NetProblem(text: "Risposta inattesa da WSPRnet") }
                let added = a.range(of: #"\b0 (out of \d+ )?spot\(s\) added"#, options: .regularExpression) == nil
                if !added { refused += 1 }
                lock.withLock { if wsprTurn == g { wspr.sent(i); if added { state.wsprnet.sent += 1; state.wsprnet.lastSent = env.date() } } }
            } catch { problem = (error as? NetProblem)?.text ?? error.localizedDescription; break }
        }
        lock.withLock {
            guard wsprTurn == g else { return }
            wspr.finished(ok: problem == nil, now: env.uptime(), random: env.random())
            state.wsprnet.waiting = wspr.queue.count
            state.wsprnet.problem = problem ?? (refused > 0 ? "WSPRnet non ha accettato \(refused) avvistamenti" : nil)
        }
        tell()
    }
}
