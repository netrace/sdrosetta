import AVFoundation
import NaturalLanguage
import Speech

/// Un pezzo di parlato trascritto. `sure` è la fiducia del modello, parola per parola.
public struct SpokenLine: Identifiable, Sendable {
    public struct Word: Sendable { public let text: String, sure: Double }
    public let id: Int, start: Double, language: String, words: [Word]
    public let calls: [String: Int]      // nominativi sentiti e quante volte, da tutte le versioni
    public var text: String { words.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Trascrive la voce con i modelli di macOS già presenti sul Mac: l'audio non esce da qui.
/// `add` e `reset` vanno chiamati sempre dalla stessa coda; `onLine` arriva da un'altra.
public final class SpeechWriter {
    public static let languages = [("it_IT", "Italiano"), ("en_GB", "Inglese"), ("fr_FR", "Francese"), ("es_ES", "Spagnolo"), ("de_DE", "Tedesco")]
    public var onLine: ((SpokenLine) -> Void)?
    /// Vuoto = spento. Con più lingue si sceglie da soli, pezzo per pezzo.
    public var locales: [String] = [] { didSet { if locales.isEmpty { buf = []; talking = false } } }
    private var buf: [Float] = [], base = 0, rate = 0.0          // `base` = posizione assoluta di buf[0]
    private var talking = false, id = 0, generation = 0, lastTask: Task<Void, Never>?
    private let lock = NSLock()
    private var liveGeneration = 0

    public init() {}
    public static var supported: Bool { if #available(macOS 26, *) { return SpeechTranscriber.isAvailable } else { return false } }
    /// Lingue già scaricate da macOS, le sole che si usano.
    public static func installed() async -> [String] {
        guard #available(macOS 26, *), SpeechTranscriber.isAvailable else { return [] }
        let have = Set(await SpeechTranscriber.installedLocales.map { $0.identifier })
        return languages.map(\.0).filter { have.contains($0) }
    }

    public func reset() {
        buf = []; base = 0; talking = false; generation += 1
        lock.lock(); liveGeneration = generation; lock.unlock()
    }
    /// `voice`: in questo momento il rilevatore sente parlare.
    public func add(_ x: [Float], _ r: Double, voice: Bool) {
        guard !locales.isEmpty else { return }
        if r != rate { reset(); rate = r }
        buf += x
        if voice {
            talking = true
            if buf.count >= Int(20 * r) { cut(at: pause()) }
        } else if talking { finish() }
        else if buf.count > Int(19 * r) { drop(buf.count - Int(18 * r)) }   // il riconoscimento arriva dopo 10-15 secondi: si tiene l'inizio
    }
    public func finish() { if talking { talking = false; cut(at: buf.count) } }
    /// Attende le trascrizioni in corso (per i test).
    public func wait() async { await lastTask?.value }

    private func drop(_ n: Int) { buf.removeFirst(n); base += n }
    /// Il punto più silenzioso nella seconda metà: così non si spezzano le parole.
    private func pause() -> Int {
        let f = Int(rate / 50), n = buf.count / f, e = (0..<n).map { k in buf[k * f..<(k + 1) * f].reduce(Float(0)) { $0 + $1 * $1 } }
        var best = (Float.infinity, n)
        for k in n / 2..<n - 15 { let s = e[k..<k + 15].reduce(0, +); if s < best.0 { best = (s, k + 7) } }
        return best.1 * f
    }
    private func cut(at n: Int) {
        var x = Array(buf[0..<n]); let start = Double(base) / rate, r = rate, langs = locales, g = generation; drop(n)
        guard Double(x.count) > 1.5 * r, #available(macOS 26, *) else { return }
        let top = x.reduce(Float(0)) { max($0, abs($1)) }
        guard top > 0 else { return }
        for i in x.indices { x[i] *= 0.7 / top }
        id += 1
        let n = id, before = lastTask
        lastTask = Task.detached(priority: .utility) { [weak self] in
            await before?.value
            guard let self, let (l, w, c) = await Self.best(x, r, langs) else { return }
            self.lock.lock(); let ok = self.liveGeneration == g; self.lock.unlock()
            if ok { self.onLine?(SpokenLine(id: n, start: start, language: l, words: w, calls: c)) }
        }
    }

    @available(macOS 26, *)
    private static func best(_ x: [Float], _ r: Double, _ langs: [String]) async -> (String, [SpokenLine.Word], [String: Int])? {
        var all: [(String, [SpokenLine.Word])] = []
        for l in langs { if let w = try? await run(x, r, l) { all.append((l, w)) } }
        guard !all.isEmpty else { return nil }
        var pick = all[0]
        if all.count > 1 {
            // le fiducie di modelli diversi non si confrontano; la lingua si riconosce dalle parole di tutte le versioni insieme
            let rec = NLLanguageRecognizer()
            rec.languageConstraints = all.map { NLLanguage(String($0.0.prefix(2))) }
            rec.processString(all.map { $0.1.map(\.text).joined() }.joined(separator: " "))
            if let d = rec.dominantLanguage, let a = all.first(where: { $0.0.hasPrefix(d.rawValue) }) { pick = a }
        }
        let w = pick.1
        // su rumore e segnali il modello inventa con fiducia quasi nulla
        let c = w.filter { $0.text != " " }.map(\.sure)
        guard !c.isEmpty, c.reduce(0, +) / Double(c.count) > 0.15 else { return nil }
        // una lingua che non c'è esce come sillabe a caso, spesso in altri alfabeti
        let letters = w.map(\.text).joined().unicodeScalars.filter { $0.properties.isAlphabetic }, latin = letters.filter { $0.value < 0x250 }.count
        if ["it", "en", "fr", "de", "es", "pt"].contains(where: { pick.0.hasPrefix($0) }), latin < 4 || latin * 10 < letters.count * 9 { return nil }
        // un nominativo dettato a volte riesce meglio in una lingua che nell'altra: si guardano tutte
        var calls: [String: Int] = [:]
        for v in all { for (k, n) in Dictionary(SpokenCalls.find(v.1.map(\.text).joined()).map { ($0, 1) }, uniquingKeysWith: +) { calls[k] = max(calls[k] ?? 0, n) } }
        calls = calls.filter { c in !calls.keys.contains { $0 != c.key && $0.hasPrefix(c.key) } }
        return (pick.0, pick.1, calls)
    }

    @available(macOS 26, *)
    private static func run(_ x: [Float], _ r: Double, _ lang: String) async throws -> [SpokenLine.Word] {
        let t = SpeechTranscriber(locale: Locale(identifier: lang), transcriptionOptions: [], reportingOptions: [], attributeOptions: [.transcriptionConfidence])
        guard let to = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [t]),
              let from = AVAudioFormat(standardFormatWithSampleRate: r, channels: 1), let conv = AVAudioConverter(from: from, to: to),
              let a = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: AVAudioFrameCount(x.count)),
              let b = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(x.count) * to.sampleRate / r) + 4096) else { return [] }
        a.frameLength = AVAudioFrameCount(x.count); x.withUnsafeBufferPointer { a.floatChannelData![0].update(from: $0.baseAddress!, count: x.count) }
        var given = false, err: NSError?
        conv.convert(to: b, error: &err) { _, s in if given { s.pointee = .endOfStream; return nil }; given = true; s.pointee = .haveData; return a }
        if let err { throw err }
        let an = SpeechAnalyzer(modules: [t])
        let read = Task { () -> [SpokenLine.Word] in
            var w: [SpokenLine.Word] = []
            for try await v in t.results {
                for run in v.text.runs { w.append(.init(text: String(v.text[run.range].characters), sure: run.transcriptionConfidence ?? 0)) }
                w.append(.init(text: " ", sure: 1))
            }
            return w
        }
        let (stream, go) = AsyncStream<AnalyzerInput>.makeStream(); go.yield(AnalyzerInput(buffer: b)); go.finish()
        if let e = try await an.analyzeSequence(stream) { try await an.finalizeAndFinish(through: e) } else { await an.cancelAndFinishNow() }
        return try await read.value.filter { $0.text != " " || $0.sure == 1 }
    }
}
