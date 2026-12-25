import Foundation
@testable import ModeCore
import CWCore

/// Voce digitale: `--freedv VOCE.wav [--modo "FreeDV 700D"] [--db 20,5,0] [--uscita CARTELLA]`. Codec2 trasmette, il riconoscitore intero riceve.
func freeDvWave(_ mode: String, _ speech: [Float], call: String) -> [Float]? {
    typealias P = UnsafeMutableRawPointer
    guard let a = Codec2.api, let c = FreeDvReader.codes[mode], let d = a.open(c),
          let tx = Codec2.f("freedv_tx", (@convention(c) (P, UnsafeMutablePointer<Int16>, UnsafeMutablePointer<Int16>) -> Void).self),
          let ns = Codec2.f("freedv_get_n_speech_samples", (@convention(c) (P) -> Int32).self), let nm = Codec2.f("freedv_get_n_nom_modem_samples", (@convention(c) (P) -> Int32).self),
          let set = Codec2.f("reliable_text_set_string", (@convention(c) (P, UnsafePointer<CChar>, Int32) -> Void).self),
          let onTx = Codec2.f("freedv_set_callback_txt", (@convention(c) (P, P?, (@convention(c) (P?) -> CChar)?, P?) -> Void).self) else { return nil }
    defer { a.close(d) }
    final class Out { var t: [CChar] = [], i = 0 }
    let o = Out(); o.t = Array("CQ DE \(call) \(call) \r".utf8CString.dropLast()); let r = a.callNew()!
    if c == 0 { onTx(d, nil, { p in let o = Unmanaged<Out>.fromOpaque(p!).takeUnretainedValue(); o.i += 1; return o.t[(o.i - 1) % o.t.count] }, Unmanaged.passUnretained(o).toOpaque()) }
    else { a.onCall(r, d, { _, _, _, _ in }, nil); set(r, call, Int32(call.utf8.count)) }
    let n = Int(ns(d)), m = Int(nm(d)); var out: [Float] = [], mod = [Int16](repeating: 0, count: m + 64)
    for i in stride(from: 0, to: speech.count - n, by: n) { var s = speech[i..<i + n].map { Int16(max(-1, min(1, $0)) * 32000) }; tx(d, &mod, &s); out += mod.prefix(m).map { Float($0) / 32768 } }
    a.callFree(r); return out
}
func freeDvBench() {
    guard let p = opt("--freedv"), let (v, rate) = load(p) else { return }
    guard Codec2.api != nil else { print("manca libcodec2.dylib: Librerie/codec2.sh"); exit(1) }
    let q = Resampler(inRate: rate); var y: [Float] = []; v.withUnsafeBufferPointer { q.process($0) { y.append($0) } }
    while y.count < 45 * 8000 { y += y }; y = Array(y.prefix(45 * 8000))
    let modes = opt("--modo").map { [$0] } ?? FreeDvReader.codes.keys.sorted(), dbs = (opt("--db") ?? "20,10,5,2,0").split(separator: ",").compactMap { Double($0) }
    var jobs: [(String, Double)] = []; for m in modes { for d in dbs { jobs.append((m, d)) } }
    let l = NSLock(); var rows: [Int: String] = [:]
    Codec2.lock.lock(); let waves = Dictionary(uniqueKeysWithValues: modes.map { ($0, freeDvWave($0, y, call: "IK4MRT")!) }); Codec2.lock.unlock()
    DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
        let (m, db) = jobs[i]; var r = RNG(s: UInt64(i + 7)); let w = waves[m]!, shift = Double(r.i(400)) - 200
        // spostata di `shift` Hz come una sintonia a orecchio
        var z = w; let h = 63; for k in w.indices where k >= h && k + h < w.count { var im: Float = 0; for j in stride(from: 1, through: h, by: 2) { im += Float(2 / (.pi * Double(j)) * (0.54 + 0.46 * cos(.pi * Double(j) / 63))) * (w[k - j] - w[k + j]) }; let t = 2 * Double.pi * shift * Double(k) / 8000; z[k] = w[k] * Float(cos(t)) - im * Float(sin(t)) }
        let x = channel(z, pre: 3, total: Double(z.count) / 8000 + 6, Chan(snr: db, fade: args.contains("--fading"), filter: nil), &r)
        let peak = 0.5 / max(1e-6, x.map(abs).max()!)
        let d = ModeDetector(sampleRate: 8000); var voice: [Float] = [], texts: [Int: Reading] = [:], names = Set<String>(), at = -1.0
        d.onVoice = { if voice.isEmpty { at = d.time }; voice += $0 }; d.onRead = { texts[$0.id] = $0 }
        for k in stride(from: 0, to: x.count, by: 4000) { d.process(Array(x[k..<min(x.count, k + 4000)])); for s in d.signals where s.hit.certainty >= .probable { names.insert(s.hit.mode) } }
        if let o = opt("--uscita") { try? ClipStore.wav(x.map { $0 * peak }).write(to: URL(fileURLWithPath: "\(o)/radio-\(m.split(separator: " ").last!)_\(Int(db)).wav")); try? ClipStore.wav(voice).write(to: URL(fileURLWithPath: "\(o)/\(m.replacingOccurrences(of: " ", with: "-"))_\(Int(db)).wav")) }
        l.lock(); rows[i] = "\(m) \(Int(db)) dB, spostato di \(Int(shift)) Hz: nomi \(names.sorted()), voce \(voice.count / 8000) s dal secondo \(Int(at)), testi " + texts.values.map { "\($0.mode) «\($0.text.suffix(60))» da \($0.from ?? "-")" }.sorted().joined(separator: "; "); l.unlock()
    }
    for i in jobs.indices { print(rows[i]!) }; exit(0)
}
