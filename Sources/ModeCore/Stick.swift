import Foundation
import CSystem
import Vectors

/// From the fast stream of a stick (8 bit pairs) to one channel, usually at 48 kHz. The channel sits a quarter of the rate above the tuned centre, away from the spike in the middle.
struct Tuner {
    let factor: Int; private let taps: [Float]; private var i: [Float] = [], q: [Float] = [], turn = 0
    init(rate: Double, to: Double = 48000, half: Double = 20000) { factor = Int((rate / to).rounded()); taps = Fir.low(half, rate: rate, taps: factor * 8 + 1) }
    mutating func push(_ d: [UInt8]) -> ([Float], [Float]) {
        let n = d.count / 2, a = i.count; i += [Float](repeating: 0, count: n); q += [Float](repeating: 0, count: n)
        d.withUnsafeBufferPointer { s in i.withUnsafeMutableBufferPointer { x in q.withUnsafeMutableBufferPointer { y in
            for k in 0..<n {
                let u = Float(s[2 * k]) - 127.4, v = Float(s[2 * k + 1]) - 127.4
                switch (turn + k) & 3 { case 0: x[a + k] = u; y[a + k] = v; case 1: x[a + k] = v; y[a + k] = -u; case 2: x[a + k] = -u; y[a + k] = -v; default: x[a + k] = -v; y[a + k] = u }
            }
        } } }
        turn = (turn + n) & 3
        let m = (i.count - taps.count) / factor + 1; guard i.count >= taps.count else { return ([], []) }
        var oi = [Float](repeating: 0, count: m), oq = oi
        vDSP_desamp(i, factor, taps, &oi, vDSP_Length(m), vDSP_Length(taps.count)); vDSP_desamp(q, factor, taps, &oq, vDSP_Length(m), vDSP_Length(taps.count))
        i.removeFirst(m * factor); q.removeFirst(m * factor); return (oi, oq)
    }
}

/// Audio of a channel at 48 kHz in the modes that are not FM.
final class RawEar {
    private let mode: KiwiMode, cos1: [Float], sin1: [Float], a: Fir, b: Fir; private var at = 0, level: Float = 0, dc: Float = 0
    init(_ t: KiwiTune) {
        mode = t.mode
        let (lo, hi) = t.mode == .cw ? (KiwiTune.cwTone - 400, KiwiTune.cwTone + 400) : t.mode == .am ? (-t.hi, t.hi) : t.mode == .lsb ? (-t.hi, -t.lo) : (t.lo, t.hi)
        let c = (lo + hi) / 2, f = Fir.low((hi - lo) / 2, rate: 48000, taps: 401); a = Fir(f); b = Fir(f)
        cos1 = (0..<48000).map { Float(cos(2 * .pi * c.rounded() * Double($0) / 48000)) }; sin1 = (0..<48000).map { Float(sin(2 * .pi * c.rounded() * Double($0) / 48000)) }
    }
    func push(_ i: [Float], _ q: [Float]) -> [Float] {
        let n = i.count; var x = i, y = q
        for k in 0..<n { let p = (at + k) % 48000; x[k] = i[k] * cos1[p] + q[k] * sin1[p]; y[k] = q[k] * cos1[p] - i[k] * sin1[p] }
        x = a.push(x); y = b.push(y)
        for k in 0..<n {
            let p = (at + k) % 48000; var v = mode == .am ? (x[k] * x[k] + y[k] * y[k]).squareRoot() : x[k] * cos1[p] - y[k] * sin1[p]
            if mode == .am { dc += (v - dc) * 0.0005; v -= dc }
            let m = abs(v); level += (m - level) * (m > level ? 0.01 : 0.00002); x[k] = max(-1, min(1, v / max(level, 1e-3) * 0.2))
        }
        at = (at + n) % 48000; return x
    }
}

/// What has to be done with the whole band around some frequencies.
public enum WideUse: Equatable, Sendable {
    case none, aircraft, sensors, weather, small, broadcast
    public static func of(_ kHz: Double) -> WideUse {
        switch kHz { case 87_500...108_000: .broadcast; case 977_000...979_000: .small; case 1_088_900...1_091_100: .aircraft; case 314_000...316_000, 433_050...434_790, 863_000...870_000, 902_000...928_000: .sensors; case 137_050...137_150, 137_850...137_950: .weather; default: .none }
    }
    public var rate: Double { self == .aircraft ? 2_400_000 : self == .small ? Uat.rate : 960_000 }
    /// UAT is as wide as the stick: it is tuned in the middle.
    var beside: Double { self == .small ? 0 : rate / 4 }
}

/// An RTL-SDR stick: plugged into the Mac, or on the network through the program `rtl_tcp`.
public final class StickSource: NetRadio {
    public var onSamples: (([Float], Double) -> Void)?, onState: ((KiwiSource.State) -> Void)?, onRaw: (([Float], [Float]) -> Void)?
    /// Aircraft and sensors, read from the whole band.
    public var onCalls: (([DigitalCall]) -> Void)?
    /// Pictures of the weather satellites, growing row after row.
    public var onImage: ((RadioImage) -> Void)?
    public private(set) var smeter = -127.0
    private let queue: DispatchQueue
    private var tune = KiwiTune(), use = WideUse.none, tuner = Tuner(rate: 960_000), ear = FmEar(), raw: RawEar?, gen = 0
    private var usb: UsbStick?, net: TcpLine?, head = false, timer: DispatchSourceTimer?, last = DispatchTime.now(), planes: ModeS?, sensors: SensorReader?, chirps: LoraReader?, sky: (Tuner, LrptReader)?, uat: Uat?, wide: (Tuner, Broadcast)?, first: [UInt8] = []
    private var state = KiwiSource.State.off { didSet { if state != oldValue { onState?(state) } } }
    public init(queue: DispatchQueue) { self.queue = queue }

    /// A stick plugged in now. `url`: "usb:" and its serial number, with "@2" after it for the second of two with the same number.
    public struct Attached: Equatable, Sendable, Identifiable { public let url: String, name: String; public var id: String { url } }
    public static func attached() -> [Attached] { UsbStick.list() }
    /// "usb" alone, as saved before version 3.1, is the first one.
    public static func plugged(_ url: String) -> Bool { url == "usb" || url.hasPrefix("usb:") }
    public func start(_ t: KiwiTune) {
        stop(); tune = t; state = .connecting; gen += 1; let g = gen
        let data = { [weak self] (d: [UInt8]) in guard let self, g == self.gen else { return }; self.got(d) }
        if Self.plugged(t.url) || t.url.isEmpty {
            // opening the stick takes up to a second: not on the audio queue
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else { return }
                let r = UsbStick.open(t.url, queue: queue, data: data) { [weak self] in guard let self, g == self.gen else { return }; self.stop(); self.state = .failed("La chiavetta non risponde più: staccala e riattaccala") }
                queue.async {
                    guard g == self.gen else { if case .success(let u) = r { u.close() }; return }
                    switch r { case .success(let u): self.usb = u; self.apply(); case .failure(let e): self.stop(); self.state = .failed(e.text) }
                }
            }
            return
        }
        let p = t.url.replacingOccurrences(of: "rtl_tcp://", with: "").split(separator: ":"); guard let h = p.first, let port = UInt16(p.count > 1 ? String(p[1]) : "1234") else { state = .failed("Indirizzo del ricevitore non valido"); return }
        let c = TcpLine(String(h), port, queue: queue); net = c; head = false; first = []
        c.start(ready: { [weak self] in if let self, g == gen { apply() } }, data: { [weak self] in if let self, g == gen { heard($0, data) } }, lost: { [weak self] once in
            guard let self, g == gen else { return }
            stop(); state = .failed(once ? "rtl_tcp ha chiuso il collegamento" : "rtl_tcp non raggiungibile a questo indirizzo")
        })
        let k = DispatchSource.makeTimerSource(queue: queue); k.schedule(deadline: .now() + 5, repeating: 5); last = .now()
        k.setEventHandler { [weak self] in guard let self else { return }; if DispatchTime.now().uptimeNanoseconds - last.uptimeNanoseconds > 8_000_000_000 { stop(); state = .failed("rtl_tcp non manda più dati") } }
        k.resume(); timer = k
    }
    private func heard(_ d: [UInt8], _ data: ([UInt8]) -> Void) {
        var b = first + d; first = []
        if !head {
            guard b.count >= 12 else { first = b; return }
            guard b.prefix(4) == Array("RTL0".utf8)[...] else { stop(); state = .failed("A questo indirizzo non risponde rtl_tcp"); return }
            head = true; b.removeFirst(12)
        }
        // whole pairs, not too small pieces
        guard b.count >= 16384 else { first = b; return }
        if b.count & 1 == 1 { first = [b.removeLast()] }
        data(b)
    }
    public func stop() {
        gen += 1; let u = usb; usb = nil; if let u { DispatchQueue.global().async { u.close() } }
        net?.cancel(); net = nil; timer?.cancel(); timer = nil; planes = nil; sensors?.close(); sensors = nil; chirps = nil; sky?.1.finish(); sky = nil; uat = nil; wide = nil; use = .none; smeter = -127; state = .off
    }
    public func retune(_ t: KiwiTune) { tune = t; if usb != nil || net != nil { apply() } }

    private func apply() {
        let u = WideUse.of(tune.kHz), rate = u.rate, hz = tune.kHz * 1000 - (tune.mode == .cw ? KiwiTune.cwTone : 0), centre = max(0, hz - u.beside)
        if u != use || state != .on {
            use = u; tuner = Tuner(rate: rate); planes = u == .aircraft ? ModeS() : nil; sensors?.close(); sensors = nil; chirps = nil; sky?.1.finish(); sky = nil
            if u == .sensors { sensors = SensorReader(rate: rate); let g = gen; sensors?.onCall = { [weak self] c in guard let self else { return }; queue.async { if g == self.gen { self.onCalls?([c]) } } } }
        }
        uat = u == .small ? uat ?? Uat() : nil
        // on the broadcasting band the sound needs a wider channel, and beside it there are the data
        wide = nil
        if u == .broadcast, tune.mode == .fm { let b = Broadcast(); b.out.emit = { [weak self] in self?.onCalls?([$0]) }; wide = (Tuner(rate: rate, to: 240_000, half: 105_000), b) }
        if u == .weather, sky == nil {
            let l = LrptReader(rate: 240_000); l.onImage = { [weak self] in self?.onImage?($0) }; l.onCall = { [weak self] in self?.onCalls?([$0]) }; sky = (Tuner(rate: rate, to: 240_000, half: 75000), l)
        }
        if u == .sensors { let l = LoraReader(rate: rate, kHz: tune.kHz), g = gen; l.onCall = { [weak self] c in guard let self else { return }; queue.async { if g == self.gen { self.onCalls?([c]) } } }; chirps = l }
        raw = tune.mode == .fm ? nil : RawEar(tune); ear = FmEar()
        usb?.set(rate: rate, centre: centre, gain: tune.gain, ppm: tune.ppm)
        if net != nil {
            command(2, UInt32(rate)); command(5, UInt32(bitPattern: Int32(tune.ppm))); command(9, centre < 24e6 ? 2 : 0); command(1, UInt32(centre))
            command(3, tune.gain == nil ? 0 : 1); if let g = tune.gain { command(4, UInt32(g * 10)) }
        }
    }
    private func command(_ c: UInt8, _ v: UInt32) { net?.send([c, UInt8(v >> 24), UInt8(v >> 16 & 255), UInt8(v >> 8 & 255), UInt8(v & 255)]) }
    private func got(_ d: [UInt8]) {
        last = .now(); state = .on
        if let c = planes?.push(d), !c.isEmpty { onCalls?(c) }
        if let c = uat?.push(d), !c.isEmpty { onCalls?(c) }
        sensors?.push(d, turned: true); chirps?.push(d, turned: true)
        if sky != nil { let (i, q) = sky!.0.push(d); if !i.isEmpty { sky!.1.push(i, q) } }
        let (i, q) = tuner.push(d); guard !i.isEmpty else { return }
        var p: Float = 0, r: Float = 0; vDSP_measqv(i, 1, &p, vDSP_Length(i.count)); vDSP_measqv(q, 1, &r, vDSP_Length(q.count))
        smeter = 10 * log10(Double(p + r) / 32768 + 1e-9)
        let x = i.map { $0 / 128 }, y = q.map { $0 / 128 }
        if wide != nil { let (a, b) = wide!.0.push(d); if !a.isEmpty { onSamples?(wide!.1.push(a, b), 48000) }; return }
        if let raw { onSamples?(raw.push(x, y), 48000) } else { onRaw?(x, y); onSamples?(ear.push(x, y), 48000) }
    }
}

/// The driver library, opened only when a stick is asked for.
final class UsbStick {
    struct Trouble: Error { let text: String }
    typealias P = OpaquePointer
    private static let lib: UnsafeMutableRawPointer? = Helper.path(Helper.library("rtlsdr"), framework: true).flatMap { sys_library($0) }
    private static func f<T>(_ n: String, _ t: T.Type) -> T? { lib.flatMap { sys_symbol($0, "rtlsdr_" + n) }.map { unsafeBitCast($0, to: t) } }
    private typealias Set1 = @convention(c) (P, Int32) -> Int32; private typealias SetU = @convention(c) (P, UInt32) -> Int32
    private typealias Got = @convention(c) (UnsafeMutablePointer<UInt8>?, UInt32, UnsafeMutableRawPointer?) -> Void
    private static let gate = NSLock(); private static var before: [StickSource.Attached] = []
    static func list() -> [StickSource.Attached] { gate.lock(); defer { gate.unlock() }; return look() }
    private static func look() -> [StickSource.Attached] {
        typealias Text = UnsafeMutablePointer<CChar>
        guard let n = f("get_device_count", (@convention(c) () -> UInt32).self), let name = f("get_device_name", (@convention(c) (UInt32) -> UnsafePointer<CChar>?).self) else { return [] }
        let strings = f("get_device_usb_strings", (@convention(c) (UInt32, Text, Text, Text) -> Int32).self), all = Int(n()); var out: [StickSource.Attached] = [], times: [String: Int] = [:]
        for k in 0..<all {
            var maker = [CChar](repeating: 0, count: 256), product = maker, serial = maker
            guard strings?(UInt32(k), &maker, &product, &serial) == 0 else {
                // one in use may refuse to answer: it is still the one seen before
                out.append(before.count == all ? before[k] : .init(url: "usb:?\(k)", name: name(UInt32(k)).map { String(cString: $0) } ?? "RTL-SDR")); continue
            }
            let s = String(cString: serial), t = [String(cString: maker), String(cString: product)].filter { !$0.isEmpty }.joined(separator: " "); times[s, default: 0] += 1; let same = times[s]!
            out.append(.init(url: "usb:" + s + (same > 1 ? "@\(same)" : ""), name: (t.isEmpty ? "RTL-SDR" : t) + (all > 1 ? " · " + s + (same > 1 ? " (\(same))" : "") : "")))
        }
        before = out; return out
    }
    private let dev: P, queue: DispatchQueue, data: ([UInt8]) -> Void, lost: () -> Void; private var closing = false, direct = false; private let done = DispatchSemaphore(value: 0)
    private init(_ d: P, _ q: DispatchQueue, _ g: @escaping ([UInt8]) -> Void, _ l: @escaping () -> Void) { dev = d; queue = q; data = g; lost = l }
    static func open(_ url: String, queue: DispatchQueue, data: @escaping ([UInt8]) -> Void, lost: @escaping () -> Void) -> Result<UsbStick, Trouble> {
        guard lib != nil, let o = f("open", (@convention(c) (UnsafeMutablePointer<P?>, UInt32) -> Int32).self) else { return .failure(Trouble(text: "Manca il componente per le chiavette RTL-SDR")) }
        gate.lock(); defer { gate.unlock() }; let all = look()
        guard !all.isEmpty else { return .failure(Trouble(text: "Nessuna chiavetta RTL-SDR collegata")) }
        guard let k = url == "usb" || url.isEmpty ? 0 : all.firstIndex(where: { $0.url == url }) else { return .failure(Trouble(text: "La chiavetta scelta non è collegata: scegline un'altra")) }
        var d: P?; guard o(&d, UInt32(k)) == 0, let d else { return .failure(Trouble(text: "La chiavetta è occupata da un altro programma")) }
        // the Blog V4 converts short waves by itself, the others receive them only straight into the converter
        let u = UsbStick(d, queue, data, lost)
        let model = f("check_dongle_model", (@convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, UnsafePointer<CChar>) -> Int32).self)
        u.direct = (model?(UnsafeMutableRawPointer(d), "RTLSDRBlog", "Blog V4") ?? 0) == 0
        return .success(u)
    }
    private var running = false
    func set(rate: Double, centre: Double, gain: Double?, ppm: Int) {
        let i = { (n: String, v: Int32) in _ = Self.f(n, Set1.self)?(self.dev, v) }, u = { (n: String, v: Double) in _ = Self.f(n, SetU.self)?(self.dev, UInt32(v)) }
        u("set_sample_rate", rate); if ppm != 0 { i("set_freq_correction", Int32(ppm)) }
        if direct { i("set_direct_sampling", centre < 24e6 ? 2 : 0) }
        i("set_tuner_gain_mode", gain == nil ? 0 : 1); if let gain { i("set_tuner_gain", Int32(gain * 10)) }
        u("set_center_freq", centre)
        guard !running else { return }; running = true
        _ = Self.f("reset_buffer", (@convention(c) (P) -> Int32).self)?(dev)
        let me = Unmanaged.passRetained(self)
        Thread { [self] in
            let cb: Got = { p, n, c in
                guard let p, let c, n > 1 else { return }
                let s = Unmanaged<UsbStick>.fromOpaque(c).takeUnretainedValue(), b = Array(UnsafeBufferPointer(start: p, count: Int(n) & ~1)); if !s.closing { s.queue.async { s.data(b) } }
            }
            _ = Self.f("read_async", (@convention(c) (P, Got, UnsafeMutableRawPointer?, UInt32, UInt32) -> Int32).self)?(dev, cb, me.toOpaque(), 12, 65536)
            done.signal(); if !closing { queue.async { self.lost() } }; me.release()
        }.start()
    }
    /// Waits for the reading to end: closing earlier would crash the driver.
    func close() {
        guard !closing else { return }; closing = true
        if running { _ = Self.f("cancel_async", (@convention(c) (P) -> Int32).self)?(dev); _ = done.wait(timeout: .now() + 3) }
        _ = Self.f("close", (@convention(c) (P) -> Int32).self)?(dev)
    }
}

/// Files shipped beside the app: in the bench they are in the build folder.
enum Helper {
    #if os(Windows)
    private static let end = ".exe"
    static func library(_ n: String) -> String { n + ".dll" }
    #elseif canImport(Darwin)
    private static let end = ""
    static func library(_ n: String) -> String { "lib" + n + ".dylib" }
    #else
    private static let end = ""
    static func library(_ n: String) -> String { "lib" + n + ".so" }
    #endif
    static func path(_ name: String, framework: Bool) -> String? {
        let n = framework ? name : name + end, app = Bundle.main.bundlePath.hasSuffix(".app"), root = (CommandLine.arguments[0] as NSString).deletingLastPathComponent
        let all = app ? [framework ? Bundle.main.privateFrameworksPath.map { $0 + "/" + n } : Bundle.main.bundlePath + "/Contents/Helpers/" + n] : [Bundle.main.bundlePath + "/" + n, root + "/../../" + n, root + "/../" + n, FileManager.default.currentDirectoryPath + "/.build/" + n]
        return all.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0) }
    }
}
