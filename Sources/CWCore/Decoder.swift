import Foundation

/// Facciata: riceve audio mono a qualsiasi frequenza e produce testo.
/// Non è thread-safe: usarla da una sola coda.
public final class CWDecoder {
    public struct Status {
        public var tone: Double?, wpm = 0.0, snr = 0.0, key = 0.0, quality = 0.0, tentative = ""
        public init() {}
    }
    public var onText: ((String) -> Void)?
    /// Spettro di potenza (dB) fra `spectrumLow` e `spectrumHigh`, circa 31 volte al secondo.
    public var onSpectrum: (([Float], Float) -> Void)?
    public static let spectrumLow = ToneFinder.loHz, spectrumHigh = ToneFinder.hiHz
    public private(set) var status = Status()

    /// Tono fissato dall'utente, oppure nil per la ricerca automatica.
    /// Il tono l'ha scelto l'utente: si legge anche se accanto c'è di peggio.
    public var trust = false
    public var lockedTone: Double? { didSet { if let f = lockedTone, f != oldValue { lock(f) } } }
    public var blankerEnabled = true { didSet { blanker.enabled = blankerEnabled } }
    /// Costo di partenza: alto = meno caratteri fantasma, basso = più sensibile.
    public var squelch = 7.0 { didSet { channels.forEach { $0.vit.startCost = squelch } } }

    /// Un CW decodificabile alza la media sul tono di almeno questo fattore rispetto al rumore.
    static let debug = ProcessInfo.processInfo.environment["CW_DEBUG"] != nil
    static let minRatio = 3.2
    private var present = true        // c'è davvero un segnale sul tono seguito?
    private let windows: [Double]
    private var resampler: Resampler
    private let blanker = Blanker()
    private let finder = ToneFinder()
    private var channels: [Channel] = []
    private var active = 1
    private var emittedStep = -1
    private var pending: [Float] = []
    private var hist: [Float] = []     // audio 8 kHz recente, per rileggere l'inizio della chiamata
    private var consumed = 0           // indice in hist già passato ai canali
    private var sinceFFT = 0, steps = 0
    private var tone: Double?
    private var rival: (hz: Double, count: Int)?
    private var lost = 0, speed = 0.0
    private var evidence: [Double] = [], endsWithSpace = true
    private var needBreak = false, anyText = false

    public init(sampleRate: Double, windows: [Double] = [36]) {
        self.windows = windows
        resampler = Resampler(inRate: sampleRate)
        active = min(1, windows.count - 1)
    }

    public func process(_ x: UnsafeBufferPointer<Float>) {
        resampler.process(x) { pending.append($0) }
        var o = 0
        while pending.count - o >= Blanker.block {
            let b = Array(pending[o..<o + Blanker.block]); o += Blanker.block
            if let y = blanker.push(b) { advance(y) }
        }
        pending.removeFirst(o)
    }
    public func process(_ x: [Float]) { x.withUnsafeBufferPointer { process($0) } }

    private func advance(_ y: [Float]) {
        hist += y
        if hist.count > 88_000 { hist.removeFirst(16_000); consumed = max(0, consumed - 16_000) }
        sinceFFT += y.count
        if sinceFFT >= ToneFinder.hop, hist.count >= ToneFinder.win {
            sinceFFT = 0
            finder.push(hist.suffix(ToneFinder.win))
            onSpectrum?(finder.lastFrame.map { 10 * log10($0 + 1e-14) }, finder.bandFloorDB)
            steps += 1
            if steps % 6 == 0 { track() }
        }
        guard tone != nil else { return }
        run()
    }

    private func run() {
        guard let f = tone else { return }
        hist.withUnsafeBufferPointer { h in
            let under = finder.noiseUnder(f)
            while consumed + 880 <= h.count {
                for c in channels { c.push(h.baseAddress! + consumed, tone: f, under: under, noise: finder.noise(at:)) }
                consumed += Blanker.block
                if channels[0].vit.t % 12 == 0 { collect() }
            }
        }
    }

    /// Aggancia il picco più vicino al punto scelto; se è il segnale già seguito il testo continua.
    private func lock(_ f: Double) {
        let near = finder.peaks().filter { abs($0.hz - f) < 30 && $0.z > 4 }.min { abs($0.hz - f) < abs($1.hz - f) }
        let target = near?.hz ?? f
        if let t = tone, abs(t - target) < 22, !channels.isEmpty { tone = target; status.tone = target; rival = nil }
        else { retune(target, replay: 4) }
    }

    private func track() {
        let pk = finder.peaks()
        if CWDecoder.debug { print("picchi", pk.prefix(3).map { String(format: "%.0f:%.1f", $0.hz, $0.ratio) }.joined(separator: " ")) }
        if let t = tone { present = trust || pk.contains { abs($0.hz - t) < 25 && $0.ratio > 2.2 } }
        if let l = lockedTone {
            // tono fisso: solo inseguimento fine intorno alla scelta dell'utente
            if let t = tone, let m = pk.filter({ $0.z > 4 && abs($0.hz - t) < 15 && abs($0.hz - l) < 45 }).min(by: { abs($0.hz - t) < abs($1.hz - t) }) {
                tone = t + max(-3, min(3, 0.25 * (m.hz - t))); status.tone = tone
            }
            return
        }
        guard let f = tone else {
            if let p = pk.first(where: { $0.z > 6.5 && $0.ratio > Self.minRatio }) { retune(p.hz, replay: 8) }
            return
        }
        let mine = pk.first { abs($0.hz - f) < 22 }
        if let m = mine, m.z > 4 {
            tone = f + max(-3, min(3, 0.25 * (m.hz - f)))   // AFC lento
            lost = 0
        } else { lost += 1 }
        status.tone = tone
        let weak = (mine?.ratio ?? 0) < Self.minRatio
        // cambia segnale solo se un altro è nettamente migliore e lo resta
        if let p = pk.first(where: { abs($0.hz - f) >= 22 }), p.z > 7, p.ratio > Self.minRatio,
           (lost > 10 && channels[active].quality < 1.0) || (p.z > 5 * max(mine?.z ?? 0, 1) && p.strength > 5 * (mine?.strength ?? 0))
            || (weak && p.ratio > 2 * (mine?.ratio ?? 1.6)) {
            if let r = rival, abs(r.hz - p.hz) < 20 { rival = (p.hz, r.count + 1) } else { rival = (p.hz, 1) }
            if rival!.count > (weak ? 5 : 10) { retune(p.hz, replay: 4) }
        } else { rival = nil }
    }

    private func retune(_ f: Double, replay seconds: Double) {
        flushTentative()
        tone = f; status.tone = f; rival = nil; lost = 0; present = true; evidence = []; endsWithSpace = true; speed = 0
        channels = windows.map { Channel(windowMs: $0) }
        channels.forEach { $0.vit.startCost = squelch }
        active = min(1, windows.count - 1); emittedStep = -1
        consumed = max(0, hist.count - Int(seconds * 8000))
        needBreak = anyText
    }

    /// Riparte da zero (nuovo ingresso, pulsante "riaggancia").
    public func reset() {
        channels = []; tone = nil; status = Status(); finder.reset(); hist = []; consumed = 0
        emittedStep = -1; rival = nil; needBreak = anyText
        if let f = lockedTone { retune(f, replay: 0) }
    }

    private func flushTentative() {
        if !status.tentative.isEmpty, !channels.isEmpty { send(status.tentative) }
        status.tentative = ""
    }
    private func send(_ s: String) {
        if needBreak { onText?("\n"); needBreak = false }
        anyText = true; onText?(s)
    }

    /// Scarta il fruscio "travestito" da lettera: evidenza troppo bassa in assoluto o rispetto
    /// ai caratteri appena ricevuti (pause in cui l'AGC rialza il rumore).
    private func credible(_ d: MorseViterbi.Decoded) -> Bool {
        let typical = evidence.isEmpty ? 0 : evidence.sorted()[evidence.count / 2]
        return d.evidence > max(squelch * 2 / 7, 0.13 * typical)
    }

    private func collect() {
        // sceglie il filtro che spiega meglio il segnale, con isteresi
        let q = channels.map { $0.quality }
        if let b = q.indices.max(by: { q[$0] < q[$1] }), b != active, q[b] > q[active] * 1.12 + 0.5 { active = b }
        for (k, c) in channels.enumerated() {
            let r = c.vit.poll()
            guard k == active else { continue }
            for d in r.final where d.endStep > emittedStep + 3 {
                if Self.debug { print(String(format: "car %@ %.1f a2 %.1f", d.text, d.evidence, c.snr)) }
                if present, credible(d), !c.inCarrier(d.endStep) {
                    speed = speed == 0 || abs(log(d.wpm / speed)) > 0.35 ? d.wpm : speed + 0.25 * (d.wpm - speed)
                    evidence.append(d.evidence); if evidence.count > 9 { evidence.removeFirst() }
                    send(d.text + (d.space ? " " : "")); endsWithSpace = d.space
                } else if !endsWithSpace { send(" "); endsWithSpace = true }
                emittedStep = d.endStep
            }
            status.tentative = present ? r.tentative.filter { credible($0) && !c.inCarrier($0.endStep) }.map { $0.text + ($0.space ? " " : "") }.joined() : ""
            status.wpm = speed; status.snr = c.snr; status.key = c.level; status.quality = q[k]
        }
    }

    /// Per i file: spinge silenzio e consegna ciò che resta.
    public func finish(sampleRate: Double) {
        process([Float](repeating: 0, count: Int(sampleRate * 3)))
        flushTentative()
    }
}
