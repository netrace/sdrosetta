import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A radio reached over the Internet. Everything is called on the queue given at creation.
public protocol NetRadio: AnyObject {
    var onSamples: (([Float], Double) -> Void)? { get set }
    var onState: ((KiwiSource.State) -> Void)? { get set }
    var smeter: Double { get }
    func start(_ t: KiwiTune)
    func stop()
    func retune(_ t: KiwiTune)
}
extension KiwiSource: NetRadio {}

/// What an OpenWebRX is receiving at this moment: the owner prepares some bands, one at a time is on.
public struct OpenBand: Equatable, Sendable {
    public struct Profile: Identifiable, Equatable, Sendable {
        public var id: String, name: String, lo = 0.0, hi = 0.0        // kHz; 0 = not declared
        public init(id: String, name: String, lo: Double = 0, hi: Double = 0) { self.id = id; self.name = name; self.lo = lo; self.hi = hi }
        public func holds(_ k: Double) -> Bool { k >= lo && k <= hi && hi > 0 }
    }
    public var lo = 0.0, hi = 0.0, start = 0.0, mode = KiwiMode.usb, active = "", profiles: [Profile] = [], clients = 0
    public init() {}
    public func holds(_ k: Double) -> Bool { k >= lo && k <= hi }
}

/// Receives the audio of an OpenWebRX (also the "+" version) with the messages of its web page.
/// The band on the air is shared with everybody connected: it is changed only when the user asks.
public final class OpenWebSource: NetRadio {
    public var onSamples: (([Float], Double) -> Void)?, onState: ((KiwiSource.State) -> Void)?
    public var onBand: ((OpenBand) -> Void)?
    /// In FM, when the receiver allows it: the raw signal at 48 kHz, before the audio made from it goes to `onSamples`.
    public var onRaw: (([Float], [Float]) -> Void)?
    /// Sensors heard through the 48 kHz channel, when the frequency is one of theirs.
    public var onCalls: (([DigitalCall]) -> Void)?
    private var sensors: SensorReader?, listened = 0.0
    private func sense(_ i: [Float], _ q: [Float]) {
        let yes = WideUse.of(tune.kHz) == .sensors
        if !yes || listened != tune.kHz { sensors?.close(); sensors = nil }; guard yes else { return }
        if listened != tune.kHz || sensors == nil {
            guard listened != tune.kHz else { return }; listened = tune.kHz; sensors = SensorReader(rate: 48000, wide: true); let k = tune.kHz
            sensors?.onCall = { [weak self] c in guard let self else { return }; queue.async { if self.listened == k { self.onCalls?([c]) } } }
        }
        sensors?.push(i, q)
    }
    /// The receiver's own starting frequency has been taken in place of the one asked for.
    public var onTune: ((KiwiTune) -> Void)?
    public private(set) var smeter = -127.0
    private static let rate = 12000.0
    private let queue: DispatchQueue, session: URLSession
    private var task: URLSessionWebSocketTask?, gen = 0, tune = KiwiTune(), band = OpenBand(), config: [String: Any] = [:], declared: [OpenBand.Profile] = []
    private var adopt = false, wish: String?, packed = true, codec = SyncAdpcm(), pair = SyncAdpcmPair(), gives = Set<String>(), ear = FmEar(), skip = 0.0, tries = 0, timer: DispatchSourceTimer?, lastData = DispatchTime.now(), lastSound = DispatchTime.now()
    private var state = KiwiSource.State.off { didSet { if state != oldValue { onState?(state) } } }

    public init(queue: DispatchQueue) {
        self.queue = queue
        let q = OperationQueue(); q.underlyingQueue = queue; q.maxConcurrentOperationCount = 1
        let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 15
        session = URLSession(configuration: c, delegate: nil, delegateQueue: q)
    }
    public func start(_ t: KiwiTune) { start(t, adopt: false) }
    /// `adopt`: receiver just chosen, start from its own frequency if ours is not in its band.
    public func start(_ t: KiwiTune, adopt a: Bool) { stop(); tune = t; tries = 0; adopt = a; wish = nil; declared = []; ask() }
    public func stop() { close(); sensors?.close(); sensors = nil; listened = 0; band = OpenBand(); state = .off }
    public func retune(_ t: KiwiTune) {
        if t.url != tune.url { if state != .off { start(t, adopt: true) }; return }
        tune = t; if band.hi > 0 { apply() }
    }
    /// Puts another band on the air, for everybody listening to that radio.
    public func choose(_ profile: String) {
        guard task != nil, profile != band.active else { return }
        adopt = !(band.profiles.first { $0.id == profile }?.holds(tune.kHz) ?? false); wish = profile
        send(["type": "selectprofile", "params": ["profile": profile]])
    }

    /// Page address: unlike the KiwiSDR it may sit in a folder of the site.
    public static func base(_ s: String) -> URL? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.contains("://") { t = "http://" + t }
        guard var c = URLComponents(string: t), let h = c.host, h.contains("."), ["http", "https"].contains(c.scheme ?? "") else { return nil }
        c.query = nil; c.fragment = nil; c.user = nil; c.password = nil
        if !c.path.hasSuffix("/") { c.path += "/" }
        return c.url
    }
    private func close() { gen += 1; timer?.cancel(); timer = nil; task?.cancel(with: .goingAway, reason: nil); task = nil; config = [:]; band.hi = 0; band.lo = 0 }
    /// The status page tells the frequencies of every band before connecting.
    private func ask() {
        guard let b = Self.base(tune.url) else { state = .failed("Indirizzo del ricevitore non valido"); return }
        state = .connecting; let g = gen
        session.dataTask(with: URLRequest(url: b.appendingPathComponent("status.json"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)) { [weak self] d, _, _ in
            guard let self, g == gen else { return }
            declared = d.map(Self.profiles) ?? []; connect(b)
        }.resume()
    }
    /// Bands declared by the status page, named as in the list sent once connected.
    public static func profiles(_ d: Data) -> [OpenBand.Profile] {
        guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let l = j["sdrs"] as? [[String: Any]] else { return [] }
        return l.flatMap { s in (s["profiles"] as? [[String: Any]] ?? []).compactMap { p in
            guard let n = p["name"] as? String, let c = (p["center_freq"] as? NSNumber)?.doubleValue, let r = (p["sample_rate"] as? NSNumber)?.doubleValue else { return nil }
            let full = "\(s["name"] as? String ?? "") \(n)"; return OpenBand.Profile(id: full, name: full, lo: (c - r / 2) / 1000, hi: (c + r / 2) / 1000)
        } }
    }
    private func connect(_ b: URL) {
        guard var c = URLComponents(url: b, resolvingAgainstBaseURL: false) else { return }
        c.scheme = c.scheme == "https" ? "wss" : "ws"; c.path += "ws/"
        state = .connecting; lastData = .now(); lastSound = .now(); codec = SyncAdpcm(); pair = SyncAdpcmPair()
        let t = session.webSocketTask(with: c.url!); t.maximumMessageSize = 8 << 20
        task = t; t.resume(); t.send(.string("SERVER DE CLIENT client=SDRosetta type=receiver")) { _ in }
        send(["type": "connectionproperties", "params": ["output_rate": Int(Self.rate), "hd_output_rate": 48000]])
        receive(t, gen)
        let k = DispatchSource.makeTimerSource(queue: queue); k.schedule(deadline: .now() + 2, repeating: 2)
        k.setEventHandler { [weak self] in
            guard let self else { return }
            let now = DispatchTime.now().uptimeNanoseconds
            if now - lastData.uptimeNanoseconds > 15_000_000_000 { drop("non risponde") }
            else if state == .on, now - lastSound.uptimeNanoseconds > 12_000_000_000 { drop("nessun audio") }
            else if state == .connecting, now - lastSound.uptimeNanoseconds > 25_000_000_000 { fail("Questo OpenWebRX risponde ma non manda audio: la radio può essere spenta o occupata") }
        }
        k.resume(); timer = k
    }
    private func send(_ o: [String: Any]) { if let d = try? JSONSerialization.data(withJSONObject: o) { task?.send(.string(String(decoding: d, as: UTF8.self))) { _ in } } }
    private func receive(_ t: URLSessionWebSocketTask, _ g: Int) {
        t.receive { [weak self] r in
            guard let self, g == gen else { return }
            switch r {
            case .success(let m):
                lastData = .now()
                switch m { case .data(let d): binary([UInt8](d)); case .string(let s): text(s); @unknown default: break }
                if g == gen { receive(t, g) }
            case .failure(let e): drop(e.localizedDescription)
            }
        }
    }
    private func drop(_ why: String) {
        close(); tries += 1
        guard tries <= 5, let b = Self.base(tune.url) else { state = .failed("OpenWebRX non raggiungibile: \(why)"); return }
        let s = [3, 6, 12, 25, 50][tries - 1], g = gen
        state = .waiting("OpenWebRX: collegamento caduto (\(why)). Riprovo fra \(s) s")
        queue.asyncAfter(deadline: .now() + .seconds(s)) { [weak self] in if let self, gen == g { connect(b) } }
    }
    private func fail(_ m: String) { close(); state = .failed(m) }

    private func text(_ s: String) {
        guard let j = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any], let t = j["type"] as? String else { return }      // the greeting is not JSON
        switch t {
        case "backoff": fail("Questo OpenWebRX non accetta altri ascoltatori adesso: scegline un altro o riprova più tardi")
        case "sdr_error": if state != .on { fail("La radio di questo OpenWebRX non funziona adesso: scegline un altro") }
        case "clients": if let n = (j["value"] as? NSNumber)?.intValue, n != band.clients { band.clients = n; if band.hi > 0 { onBand?(band) } }
        case "smeter": if let v = (j["value"] as? NSNumber)?.doubleValue, v > 0 { smeter = 10 * log10(v) }
        case "profiles":
            band.profiles = (j["value"] as? [[String: Any]] ?? []).compactMap { p in
                guard let id = p["id"] as? String, let n = p["name"] as? String else { return nil }
                let d = declared.first { $0.name == n }; return .init(id: id, name: n, lo: d?.lo ?? 0, hi: d?.hi ?? 0)
            }
            if band.hi > 0 { onBand?(band) }
        case "modes":
            gives = Set((j["value"] as? [[String: Any]] ?? []).compactMap { $0["modulation"] as? String })
            if band.holds(tune.kHz), tune.mode == .fm, gives.contains("iq") { apply() }
        case "config":
            guard let v = j["value"] as? [String: Any] else { return }
            config.merge(v) { $1 }
            if let c = v["audio_compression"] as? String { packed = c == "adpcm"; codec = SyncAdpcm(); pair = SyncAdpcmPair() }
            if ["center_freq", "samp_rate", "profile_id", "sdr_id"].contains(where: { v[$0] != nil }) { moved() }
        default: break
        }
    }
    /// First band, or one changed by us or by another listener.
    private func moved() {
        func n(_ k: String) -> Double? { (config[k] as? NSNumber)?.doubleValue }
        guard let c = n("center_freq"), let r = n("samp_rate"), r > 0 else { return }
        band.lo = (c - r / 2) / 1000; band.hi = (c + r / 2) / 1000; band.start = (c + (n("start_offset_freq") ?? 0)) / 1000
        band.mode = ["usb": .usb, "lsb": .lsb, "cw": .cw, "am": .am, "sam": .am, "nfm": .fm][config["start_mod"] as? String ?? ""] ?? (c > 30e6 ? .fm : c < 10e6 ? .lsb : .usb)
        if let s = config["sdr_id"] as? String, let p = config["profile_id"] as? String { band.active = s + "|" + p }
        if let i = band.profiles.firstIndex(where: { $0.id == band.active }) { band.profiles[i].lo = band.lo; band.profiles[i].hi = band.hi }
        onBand?(band)
        // the frequencies may arrive before the name of the band: our wish is fulfilled only when both match
        if let w = wish { if w == band.active { wish = nil } else { return } }
        if adopt {
            if !band.holds(tune.kHz) { tune.kHz = band.holds(band.start) ? band.start : (band.lo + band.hi) / 2; tune.mode = band.mode; tune.lo = 200; tune.hi = 3200; onTune?(tune) }
            adopt = false
        }
        apply()
    }
    /// What the server must demodulate. The offset is from the middle of the band.
    static func order(_ t: KiwiTune, centre: Double, raw: Bool = false) -> [String: Any] {
        let (m, a, b, f): (String, Double, Double, Double) = switch t.mode {
        case .usb: ("usb", t.lo, t.hi, t.kHz)
        case .lsb: ("lsb", -t.hi, -t.lo, t.kHz)
        case .cw: ("usb", KiwiTune.cwTone - 400, KiwiTune.cwTone + 400, t.kHz - KiwiTune.cwTone / 1000)
        case .am: ("am", -t.hi, t.hi, t.kHz)
        case .fm: raw ? ("iq", -24000, 24000, t.kHz) : ("nfm", -6000, 6000, t.kHz)
        }
        return ["mod": m, "low_cut": Int(a), "high_cut": Int(b), "offset_freq": Int(((f - centre) * 1000).rounded()), "squelch_level": -150, "secondary_mod": false]
    }
    private func apply() {
        guard band.holds(tune.kHz) else {
            state = .waiting("Il ricevitore ora copre \(KiwiTune.show(band.lo))–\(KiwiTune.show(band.hi)) kHz: la frequenza scelta è fuori. Scegli un'altra banda o un'altra frequenza"); return
        }
        send(["type": "connectionproperties", "params": ["output_rate": Int(Self.rate), "hd_output_rate": 48000]])
        send(["type": "dspcontrol", "params": Self.order(tune, centre: (band.lo + band.hi) / 2, raw: gives.contains("iq"))])
        send(["type": "dspcontrol", "action": "start"])
        skip = 0.6; lastSound = .now(); if state != .on { state = .connecting }
    }
    private func binary(_ d: [UInt8]) {
        if d.count > 8, d[0] == 6, tune.mode == .fm, band.holds(tune.kHz) {                       // raw signal: the FM is demodulated here
            var i: [Float], q: [Float]
            if packed { (i, q) = pair.decode(d[1...]) } else {
                let v = stride(from: 1, to: d.count - 1, by: 2).map { Float(Int16(bitPattern: UInt16(d[$0 + 1]) << 8 | UInt16(d[$0]))) / 32768 }
                i = stride(from: 0, to: v.count - 1, by: 2).map { v[$0] }; q = stride(from: 1, to: v.count, by: 2).map { v[$0] }
            }
            guard !i.isEmpty else { return }
            lastSound = .now(); state = .on; tries = 0
            if skip > 0 { skip -= Double(i.count) / 48000; return }
            sense(i, q); onRaw?(i, q); onSamples?(ear.push(i, q), 48000); return
        }
        guard d.count > 2, d[0] == 2, band.holds(tune.kHz) else { return }                       // 1 waterfall, 2 audio, 4 broadcast FM, 6 raw
        let x = packed ? codec.decode(d[1...]) : stride(from: 1, to: d.count - 1, by: 2).map { Float(Int16(bitPattern: UInt16(d[$0 + 1]) << 8 | UInt16(d[$0]))) / 32768 }
        guard !x.isEmpty else { return }
        lastSound = .now(); state = .on; tries = 0
        if skip > 0 { skip -= Double(x.count) / Self.rate; return }
        onSamples?(x, Self.rate)
    }
}

/// Narrow FM made audible: channel of ±7 kHz, then the usual fall of 6 dB per octave above 300 Hz.
public struct FmEar {
    private let fm = FmDiscriminator(rate: 48000, half: 7000), k = Float(1 - exp(-2 * Double.pi * 300 / 48000)); private var y: Float = 0, slow: Float = 0
    public init() {}
    public mutating func push(_ i: [Float], _ q: [Float]) -> [Float] {
        fm.push(i, q).map { v in
            slow += (v - slow) * 0.002; y += (v - slow - y) * k      // the transmitter's error in frequency is removed
            return max(-1, min(1, y / 2500))
        }
    }
}

/// IMA ADPCM as OpenWebRX sends it: every 1001 bytes the word SYNC and the state of the coder, so one can join at any time.
struct SyncAdpcm {
    private static let next = [-1, -1, -1, -1, 2, 4, 6, 8]
    private static let steps: [Int] = [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307,
        337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358,
        5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767]
    static let word = Array("SYNC".utf8), run = 1001
    private var seen = 0, head: [UInt8] = [], left = 0, index = 0, value = 0, step = 0
    mutating func decode(_ d: ArraySlice<UInt8>) -> [Float] {
        var out: [Float] = []; out.reserveCapacity(d.count * 2)
        for b in d {
            if left > 0 { out.append(nibble(Int(b & 15))); out.append(nibble(Int(b >> 4))); left -= 1; continue }
            if seen < 4 { seen = b == Self.word[seen] ? seen + 1 : b == Self.word[0] ? 1 : 0; head = []; continue }
            head.append(b)
            if head.count == 4 {
                index = min(88, max(0, Int(Int16(bitPattern: UInt16(head[1]) << 8 | UInt16(head[0]))))); value = Int(Int16(bitPattern: UInt16(head[3]) << 8 | UInt16(head[2])))
                step = Self.steps[index]; left = Self.run; seen = 0
            }
        }
        return out
    }
    mutating func byte(_ b: UInt8, _ out: inout [Float]) { out.append(nibble(Int(b & 15))); out.append(nibble(Int(b >> 4))) }
    mutating func load(_ h: ArraySlice<UInt8>) {
        let h = Array(h); index = min(88, max(0, Int(Int16(bitPattern: UInt16(h[1]) << 8 | UInt16(h[0]))))); value = Int(Int16(bitPattern: UInt16(h[3]) << 8 | UInt16(h[2]))); step = Self.steps[index]
    }
    private mutating func nibble(_ n: Int) -> Float {
        index = min(88, max(0, index + Self.next[n & 7]))
        var d = step >> 3
        if n & 1 != 0 { d += step >> 2 }; if n & 2 != 0 { d += step >> 1 }; if n & 4 != 0 { d += step }
        value = min(32767, max(-32768, n & 8 != 0 ? value - d : value + d)); step = Self.steps[index]
        return Float(value) / 32768
    }
}

/// The same coding with two channels: one byte each in turn, and the state of both coders after every SYNC.
struct SyncAdpcmPair {
    private var a = SyncAdpcm(), b = SyncAdpcm(), seen = 0, head: [UInt8] = [], left = 0, second = false
    mutating func decode(_ d: ArraySlice<UInt8>) -> (i: [Float], q: [Float]) {
        var i: [Float] = [], q: [Float] = []; i.reserveCapacity(d.count); q.reserveCapacity(d.count)
        for x in d {
            if left > 0 || second {
                if second { b.byte(x, &q); left -= 1 } else { a.byte(x, &i) }
                second.toggle(); continue
            }
            if seen < 4 { seen = x == SyncAdpcm.word[seen] ? seen + 1 : x == SyncAdpcm.word[0] ? 1 : 0; head = []; continue }
            head.append(x); if head.count == 8 { a.load(head[0..<4]); b.load(head[4..<8]); left = SyncAdpcm.run; seen = 0 }
        }
        return (i, q)
    }
}

/// OpenWebRX and WebSDR receivers in Receiverbook's public directory.
public struct WebServer: Identifiable, Equatable, Sendable {
    public var kind: KiwiTune.Kind, url: String, name: String, lat: Double, lon: Double
    public var id: String { url }
    public static let listURL = URL(string: "https://www.receiverbook.de/map")!
    /// The map page carries the whole list in a line of JavaScript.
    public static func parse(_ d: Data) -> [WebServer] {
        let s = String(decoding: d, as: UTF8.self)
        guard let a = s.range(of: "var receivers = "), let b = s.range(of: "];", range: a.upperBound..<s.endIndex),
              let l = (try? JSONSerialization.jsonObject(with: Data((String(s[a.upperBound..<b.lowerBound]) + "]").utf8))) as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        return l.flatMap { site -> [WebServer] in
            let c = ((site["location"] as? [String: Any])?["coordinates"] as? [NSNumber])?.map(\.doubleValue) ?? []
            return (site["receivers"] as? [[String: Any]] ?? []).compactMap { r in
                guard let k = (r["type"] as? String).flatMap(KiwiTune.Kind.init), k != .kiwi, let u = (r["url"] as? String).flatMap(OpenWebSource.base)?.absoluteString, seen.insert(u).inserted else { return nil }
                return WebServer(kind: k, url: u, name: (r["label"] as? String ?? u).trimmingCharacters(in: .whitespacesAndNewlines), lat: c.count > 1 ? c[1] : 0, lon: c.count > 1 ? c[0] : 0)
            }
        }
    }
    /// Distance from a locator, km.
    public func km(from grid: String) -> Int? { Self.km(grid, lat, lon) }
    /// Names begin with stars and dashes to climb the alphabetical lists: without them.
    public static func tidy(_ s: String) -> String {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " *-_=~|.<>•·#+")).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return t.isEmpty ? s : t
    }
    static func km(_ grid: String, _ lat: Double, _ lon: Double) -> Int? {
        let g = Array(grid.uppercased().utf8).map(Double.init); guard g.count >= 4 else { return nil }
        let lo = (g[0] - 65) * 20 + (g[2] - 48) * 2 + 1 - 180, la = (g[1] - 65) * 10 + (g[3] - 48) + 0.5 - 90, r = Double.pi / 180
        let c = sin(la * r) * sin(lat * r) + cos(la * r) * cos(lat * r) * cos((lon - lo) * r)
        return Int(6371 * acos(min(1, max(-1, c))))
    }
}
