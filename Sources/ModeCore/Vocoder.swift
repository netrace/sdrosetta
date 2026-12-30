import Foundation
import CSystem

/// One stretch of digital voice as it arrives from the air: 20 ms, or 40 for the M17 ones.
struct VoiceFrame {
    enum Kind { case half, star, full, fusion, bare, m17, m17Slow }       // AMBE+2, AMBE of D-STAR, IMBE of P25, IMBE of C4FM, AMBE+2 already without its codes, codec2 3200 and 1600
    var kind: Kind, bits: [UInt8], errors = 0
}

/// Voice codecs: mbelib for DMR, D-STAR, C4FM, NXDN and P25, codec2 for M17. Both are separate libraries: without them only the voice is missing.
final class Vocoder {
    private typealias P = UnsafeMutableRawPointer
    private typealias Run = @convention(c) (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>, P, P, P, P, P, P, Int32) -> Void
    private typealias Bare = @convention(c) (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>, P, P, P, P, P, Int32) -> Void
    private struct Mbe { let start: @convention(c) (P, P, P) -> Void, half: Run, star: Run, full: Run, bare: Bare }
    private static let mbe: Mbe? = {
        guard let p = Helper.path(Helper.library("mbe"), framework: true), let h = sys_library(p) else { return nil }
        func f<T>(_ n: String, _ t: T.Type) -> T? { sys_symbol(h, "mbe_" + n).map { unsafeBitCast($0, to: t) } }
        guard let a = f("initMbeParms", (@convention(c) (P, P, P) -> Void).self), let b = f("processAmbe3600x2450Framef", Run.self), let c = f("processAmbe3600x2400Framef", Run.self),
              let d = f("processImbe7200x4400Framef", Run.self), let e = f("processAmbe2450Dataf", Bare.self) else { return nil }
        return Mbe(start: a, half: b, star: c, full: d, bare: e)
    }()
    private struct C2 { let open: @convention(c) (Int32) -> P?, close: @convention(c) (P) -> Void, run: @convention(c) (P, UnsafeMutablePointer<Int16>, UnsafePointer<UInt8>) -> Void }
    private static let c2: C2? = {
        guard let a = Codec2.f("codec2_create", (@convention(c) (Int32) -> P?).self), let b = Codec2.f("codec2_destroy", (@convention(c) (P) -> Void).self),
              let c = Codec2.f("codec2_decode", (@convention(c) (P, UnsafeMutablePointer<Int16>, UnsafePointer<UInt8>) -> Void).self) else { return nil }
        return C2(open: a, close: b, run: c)
    }()
    private static let lock = NSLock()                      // mbelib corrects errors in static variables
    static var ready: Bool { mbe != nil && c2 != nil }
    static let half: [Int] = [23, 5, 34, 51, 22, 4, 33, 50, 21, 3, 32, 49, 20, 2, 31, 48, 19, 1, 30, 85, 18, 0, 29, 84, 17, 46, 28, 83, 16, 45, 27, 82, 15, 44, 26, 81, 14, 43, 25, 80, 13, 42, 24, 79, 12, 41, 58, 78, 11, 40, 57, 77, 10, 39, 56, 76, 9, 38, 55, 75, 8, 37, 54, 74, 7, 36, 53, 73, 6, 35, 52, 72]
    static let star: [Int] = [10, 22, 83, 57, 34, 46, 11, 23, 32, 44, 9, 21, 82, 56, 33, 45, 80, 54, 31, 43, 8, 20, 81, 55, 6, 18, 79, 53, 30, 42, 7, 19, 28, 40, 5, 17, 78, 52, 29, 41, 76, 50, 27, 39, 4, 16, 77, 51, 2, 14, 75, 49, 26, 38, 3, 15, 24, 36, 1, 13, 74, 48, 25, 37, 72, 84, 58, 35, 0, 12, 73, 85]
    static let full: [Int] = [22, 44, 66, 88, 102, 116, 43, 21, 87, 65, 115, 101, 20, 42, 64, 86, 100, 152, 41, 19, 85, 63, 151, 99, 18, 40, 62, 84, 98, 150, 39, 17, 83, 61, 149, 97, 16, 38, 60, 82, 96, 148, 37, 15, 81, 59, 147, 95, 14, 36, 58, 80, 94, 146, 35, 13, 79, 57, 145, 93, 12, 34, 56, 78, 92, 144, 33, 11, 77, 55, 143, 129, 10, 32, 54, 76, 128, 142, 31, 9, 75, 53, 141, 127, 8, 30, 52, 74, 126, 140, 29, 7, 73, 51, 139, 125, 6, 28, 50, 72, 124, 138, 27, 5, 71, 49, 167, 123, 4, 26, 48, 70, 122, 166, 25, 3, 69, 47, 165, 121, 2, 24, 46, 106, 120, 164, 23, 1, 105, 91, 163, 119, 0, 68, 90, 104, 118, 162, 67, 45, 103, 89, 161, 117]
    static let fusion: [Int] = [22, 44, 66, 88, 102, 116, 43, 21, 87, 65, 115, 101, 20, 42, 64, 86, 100, 152, 41, 19, 85, 63, 151, 99, 18, 40, 62, 84, 98, 150, 39, 17, 83, 61, 149, 97, 16, 38, 60, 82, 96, 148, 37, 15, 81, 59, 147, 95, 14, 36, 58, 80, 94, 146, 35, 13, 79, 57, 145, 93, 12, 34, 56, 78, 92, 144, 33, 11, 77, 55, 143, 129, 10, 32, 54, 76, 128, 142, 31, 9, 75, 53, 141, 127, 8, 30, 52, 74, 126, 140, 29, 7, 73, 51, 139, 125, 6, 28, 50, 72, 124, 138, 27, 5, 71, 49, 167, 123, 4, 26, 48, 70, 122, 166, 25, 3, 69, 47, 165, 121, 2, 24, 46, 106, 120, 164, 23, 1, 105, 91, 163, 119, 0, 68, 90, 104, 118, 162, 67, 45, 103, 89, 161, 117]
    private let state = P.allocate(byteCount: 3 * 2048, alignment: 16), text = P.allocate(byteCount: 512, alignment: 16)
    private var fast: P?, slow: P?, peak: Float = 0
    private(set) var data: [UInt8] = []                     // bits of the last frame after correction, for the bench
    init() { state.initializeMemory(as: UInt8.self, repeating: 0, count: 3 * 2048); Self.mbe?.start(state, state + 2048, state + 4096) }
    deinit { state.deallocate(); text.deallocate(); for p in [fast, slow] { if let p { Self.c2?.close(p) } } }

    /// Audio at 8 kHz and errors found by the codes.
    func decode(_ f: VoiceFrame) -> ([Float], Int) {
        if f.kind == .m17 || f.kind == .m17Slow {
            guard let c = Self.c2 else { return ([], 0) }
            Codec2.lock.lock(); defer { Codec2.lock.unlock() }
            let long = f.kind == .m17Slow
            if long, slow == nil { slow = c.open(2) }; if !long, fast == nil { fast = c.open(0) }
            guard let h = long ? slow : fast else { return ([], 0) }
            var out = [Int16](repeating: 0, count: 320); c.run(h, &out, Bits.bytes(f.bits))
            return (level(out.prefix(long ? 320 : 160).map { Float($0) / 7 }), 0)
        }
        guard let m = Self.mbe else { return ([], 0) }
        Self.lock.lock(); defer { Self.lock.unlock() }
        var out = [Float](repeating: 0, count: 160), a: Int32 = 0, b = Int32(f.errors), d = [UInt8](repeating: 0, count: 96); let s = state
        if f.kind == .bare { d = f.bits; m.bare(&out, &a, &b, text, &d, s, s + 2048, s + 4096, 3); data = d; return (level(out), f.errors) }
        let map = f.kind == .half ? Self.half : f.kind == .star ? Self.star : f.kind == .full ? Self.full : Self.fusion
        var c = [UInt8](repeating: 0, count: 200); for (i, p) in map.enumerated() { c[p] = f.bits[i] }
        (f.kind == .half ? m.half : f.kind == .star ? m.star : m.full)(&out, &a, &b, text, &c, &d, s, s + 2048, s + 4096, 3)
        data = Array(d.prefix(f.kind == .half || f.kind == .star ? 49 : 88)); return (level(out), Int(b))
    }
    /// Radios transmit at very different levels: the gain follows the loudest of the last second.
    private func level(_ x: [Float]) -> [Float] {
        let top = x.reduce(0) { max($0, abs($1)) }; guard top.isFinite else { return [Float](repeating: 0, count: x.count) }
        peak = max(top, peak * 0.98, 400); let g = 0.6 / peak; return x.map { $0 * g }
    }
}

/// Follows one conversation at a time: on a DMR repeater two go on together.
final class VoiceLine {
    /// For the bench: every frame with its corrected bits and errors.
    var trace: ((VoiceFrame, [UInt8], Int) -> Void)?
    private var coders: [String: Vocoder] = [:], now: String?, silent = 0, out: [Float] = []
    /// Groups of frames that arrive together; one full of errors is not voice (noise gives almost three each).
    func take(_ f: [VoiceFrame], _ from: String) {
        guard !f.isEmpty, now == nil || now == from || silent > 48000 else { return }
        if now != from { coders = [:] }; now = from; silent = 0
        let c = coders[from] ?? Vocoder(); coders[from] = c; var bad = 0, x: [Float] = []
        for v in f { let (a, e) = c.decode(v); x += a; bad += e; trace?(v, c.data, e) }
        if Double(bad) < 2 * Double(f.count) { out += x }
    }
    func pass(_ n: Int) { silent += n; if silent > 96000 { now = nil; coders = [:] } }
    func collect() -> [Float] { defer { out = [] }; return out }
}
