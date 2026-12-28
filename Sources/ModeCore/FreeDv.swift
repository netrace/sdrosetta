import Foundation

/// The codec2 library (LGPL), opened as a separate file: if it is missing, FreeDV is only identified. See `Libraries/`.
enum Codec2 {
    typealias P = UnsafeMutableRawPointer
    typealias TextRx = @convention(c) (P?, CChar) -> Void
    typealias CallRx = @convention(c) (P?, UnsafePointer<CChar>?, Int32, P?) -> Void
    struct Api {
        let open: @convention(c) (Int32) -> P?, close: @convention(c) (P) -> Void
        let nin: @convention(c) (P) -> Int32, maxIn: @convention(c) (P) -> Int32, maxOut: @convention(c) (P) -> Int32
        /// complex samples: real and imaginary interleaved
        let rx: @convention(c) (P, UnsafeMutablePointer<Int16>, UnsafeMutablePointer<Float>) -> Int32
        let status: @convention(c) (P) -> Int32, stats: @convention(c) (P, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Float>) -> Void
        let onText: @convention(c) (P, TextRx?, P?, P?) -> Void
        let callNew: @convention(c) () -> P?, callFree: @convention(c) (P) -> Void, callReset: @convention(c) (P) -> Void
        let onCall: @convention(c) (P, P, CallRx, P?) -> Void
    }
    static let handle: P? = {
        let here = Bundle.main.privateFrameworksPath.map { $0 + "/libcodec2.dylib" }
        // the test bench takes it from where `Libraries/codec2.sh` puts it
        let dev = Bundle.main.bundlePath.hasSuffix(".app") ? nil : (CommandLine.arguments[0] as NSString).deletingLastPathComponent + "/../libcodec2.dylib"
        let dev2 = dev.map { ($0 as NSString).deletingLastPathComponent + "/../libcodec2.dylib" }
        for p in [here, dev, dev2, dev == nil ? nil : FileManager.default.currentDirectoryPath + "/.build/libcodec2.dylib"] { if let p, FileManager.default.fileExists(atPath: p), let h = dlopen(p, RTLD_NOW | RTLD_LOCAL) { return h } }
        return nil
    }()
    static func f<T>(_ n: String, _ t: T.Type) -> T? { handle.flatMap { dlsym($0, n) }.map { unsafeBitCast($0, to: t) } }
    static let api: Api? = {
        guard let a = f("freedv_open", (@convention(c) (Int32) -> P?).self), let b = f("freedv_close", (@convention(c) (P) -> Void).self),
              let c = f("freedv_nin", (@convention(c) (P) -> Int32).self), let d = f("freedv_get_n_max_modem_samples", (@convention(c) (P) -> Int32).self),
              let e = f("freedv_get_n_max_speech_samples", (@convention(c) (P) -> Int32).self),
              let g = f("freedv_comprx", (@convention(c) (P, UnsafeMutablePointer<Int16>, UnsafeMutablePointer<Float>) -> Int32).self),
              let h = f("freedv_get_rx_status", (@convention(c) (P) -> Int32).self),
              let i = f("freedv_get_modem_stats", (@convention(c) (P, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Float>) -> Void).self),
              let j = f("freedv_set_callback_txt", (@convention(c) (P, TextRx?, P?, P?) -> Void).self),
              let k = f("reliable_text_create", (@convention(c) () -> P?).self), let l = f("reliable_text_destroy", (@convention(c) (P) -> Void).self),
              let m = f("reliable_text_reset", (@convention(c) (P) -> Void).self), let n = f("reliable_text_use_with_freedv", (@convention(c) (P, P, CallRx, P?) -> Void).self) else { return nil }
        return Api(open: a, close: b, nin: c, maxIn: d, maxOut: e, rx: g, status: h, stats: i, onText: j, callNew: k, callFree: l, callReset: m, onCall: n)
    }()
    static let lock = NSLock()              // opening fills shared tables
}

/// FreeDV digital voice: gives the voice audio and the callsign that the radio sends along with it.
final class FreeDvReader: LiveText {
    static let codes: [String: Int32] = ["FreeDV 1600": 0, "FreeDV 700D": 7, "FreeDV 700E": 13]
    static func handles(_ m: String) -> Bool { codes[m] != nil && Codec2.api != nil }
    private final class Inbox { var calls: [String] = [], text = "" }

    let mode: String; private(set) var over = false
    let band: (Double, Double)
    /// Voice output since the last call to `takeVoice`, at 8 kHz.
    private var voice: [Float] = []
    private(set) var synced = false
    private let api: Codec2.Api, dv: Codec2.P, call: Codec2.P?, inbox = Inbox(), id: Int, center: Double, first: Double
    private var raw: [Float], iq: [Float] = [], n = 0, level: Float = 0, idle = 0, good = 0, calls: [String] = [], snr: Float = 0, sent = "", clipped: [Int16], block: [Float]
    private static let hilbert: [Float] = (0..<127).map { i in
        let k = i - 63; return k % 2 == 0 ? 0 : Float(2 / (.pi * Double(k)) * (0.54 + 0.46 * cos(.pi * Double(k) / 63)))
    }

    init?(_ h: Hit, id: Int, audio: [Float], now: Int) {
        guard let c = Self.codes[h.mode], let a = Codec2.api else { return nil }
        Codec2.lock.lock(); defer { Codec2.lock.unlock() }
        guard let d = a.open(c) else { return nil }
        api = a; dv = d; mode = h.mode; band = (h.lo, h.hi); center = h.center; self.id = id; first = Double(now - audio.count) / FS
        raw = [Float](repeating: 0, count: 126) + audio
        clipped = [Int16](repeating: 0, count: Int(a.maxOut(d)) + 16); block = [Float](repeating: 0, count: 2 * Int(a.maxIn(d)) + 16)
        let me = Unmanaged.passUnretained(inbox).toOpaque()
        if c == 0 {
            call = nil; a.onText(d, { p, ch in if let p { Unmanaged<Inbox>.fromOpaque(p).takeUnretainedValue().text += Streamed.clean(Int(UInt8(bitPattern: ch))) } }, nil, me)
        } else {
            call = a.callNew()
            if let call { a.onCall(call, d, { _, s, _, p in if let p, let s { Unmanaged<Inbox>.fromOpaque(p).takeUnretainedValue().calls.append(String(cString: s)) } }, me) }
        }
    }
    deinit { Codec2.lock.lock(); if let call { api.callFree(call) }; api.close(dv); Codec2.lock.unlock() }

    func takeVoice() -> [Float] { defer { voice = [] }; return voice }

    func push(_ x: [Float]) -> Reading? {
        raw += x; let ready = raw.count - 126; guard ready > 0 else { return nil }
        // analytic signal moved to 1500 Hz, the centre codec2 expects
        let w = 2 * Double.pi * (1500 - center) / FS
        for i in 0..<ready {
            var q: Float = 0; for k in stride(from: 0, to: 127, by: 2) { q += Self.hilbert[k] * raw[i + 126 - k] }
            let re = raw[i + 63]; level += (abs(re) - level) * (n < 4000 ? 0.002 : 0.0002)
            let g = 3000 / max(level, 1e-6), t = (w * Double(n)).truncatingRemainder(dividingBy: 2 * .pi), c = Float(cos(t)), s = Float(sin(t))
            iq.append(g * (re * c - q * s)); iq.append(g * (re * s + q * c)); n += 1
        }
        raw.removeFirst(ready)
        var at = 0
        while true {
            let need = Int(api.nin(dv)); guard need >= 0, 2 * need + 16 <= block.count + 16, at + 2 * need <= iq.count else { break }
            for i in 0..<2 * need { block[i] = iq[at + i] }
            at += 2 * need
            let out = Int(api.rx(dv, &clipped, &block)); var sync: Int32 = 0, s: Float = 0; api.stats(dv, &sync, &s)
            // once a callsign is read the library keeps storing symbols past its buffer until it is reset: at once, not after the whole backlog
            if !inbox.calls.isEmpty { for c in inbox.calls where calls.last != c { calls.append(c) }; inbox.calls = []; if let call { api.callReset(call) } }
            if sync != 0 {
                idle = 0; good += need; snr = s; synced = true
                // when not locked codec2 repeats the radio audio: that is not voice
                if good > need { voice += clipped.prefix(min(out, clipped.count)).map { Float($0) / 32768 } }
            } else {
                if synced, let call { api.callReset(call) }
                synced = false; idle += need
            }
        }
        iq.removeFirst(at)
        over = idle > Int(20 * FS)
        let said = call == nil ? inbox.text.trimmingCharacters(in: .whitespacesAndNewlines) : calls.joined(separator: " · ")
        guard good > Int(FS), !said.isEmpty, said != sent || over else { return nil }
        // 700D and 700E: callsign with a correcting code and CRC. 1600: letters with no check
        let from = call == nil ? Streamed.sender(said, twice: true) : calls.last.flatMap { SpokenCalls.valid($0) ? $0 : nil }
        guard call != nil || from != nil else { return nil }      // better nothing than random letters
        sent = said
        return Reading(id: id, mode: mode, start: first, freq: center, snr: Int(snr.rounded()), text: said, from: from, detail: "voce digitale", checked: call != nil, done: over)
    }
}
