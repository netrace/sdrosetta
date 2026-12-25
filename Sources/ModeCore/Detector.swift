import Foundation
import Accelerate
import CWCore

/// Un segnale seguito nel tempo.
public struct Signal: Identifiable, Sendable {
    public var id: Int
    public var hit: Hit
    public var first: Double, last: Double      // secondi di audio
    public var seen = 1                         // analisi consecutive in cui è comparso
    public var log = ""                         // testo di tutte le finestre, unito
    public var hell: HellImage?                 // testo disegnato, solo Feld Hell
    public var qso = Qso()                      // dati letti dal testo
    var rivals: [String: Int] = [:]             // modi scartati visti qui, con quante volte
    public var others: [Double] = []            // altre stazioni dello stesso modo (FT8, …)
    public var count: Int { max(1, others.count) }
    mutating func replace(_ t: String) { log = t; qso = Qso.parse(String(log.suffix(260))) }
    mutating func read(_ t: String) {
        guard !t.isEmpty else { return }
        log = Qso.stitch(log, t); qso = Qso.parse(String(log.suffix(260)))
    }
}

public final class ModeDetector {
    /// Finestra e cadenza delle analisi (s).
    public static let window = 10.0, period = 2.5
    public private(set) var signals: [Signal] = []
    public var onNew: ((Signal) -> Void)?
    public var onMessage: ((HfdlMessage) -> Void)?      // contenuto HFDL, una trama alla volta
    public var onText: (([FtMessage]) -> Void)?         // messaggi FT8 e FT4
    public var onVoice: (([Float]) -> Void)?            // voce digitale decodificata (FreeDV), a 8 kHz
    public var onRead: ((Reading) -> Void)?             // WSPR, JS8, DSC, JT65, JT9: stesso id = riga da sostituire
    public var onImage: ((RadioImage) -> Void)?         // SSTV e meteofax: stesso id = stessa immagine, più righe
    public private(set) var forced: ForcedReader?       // banda scelta a mano
    public var onForced: ((ForcedReader.State) -> Void)?
    private let sstv = SstvDecoder(), fax = FaxDecoder()
    private var cw: [CwReader] = []
    private var stanag: StanagReader?, stanagTries: [Int: (n: Int, at: Double)] = [:]
    private var live: [LiveText] = [], liveCount = 0, ended: [(Double, Double, Int)] = []
    private let wspr = WsprDecoder(), jt65 = JtDecoder("JT65"), jt9 = JtDecoder("JT9"), js8 = Js8.modes.map { FtDecoder($0) }, js8Text = Js8()
    private let clocks = TimeCodes(), efr = EfrDecoder(), ndb = NdbDecoder(), msk = MskDecoder()
    private let ale = AleDecoder(), fst4 = Fst4Decoder.turns.map { Fst4Decoder([$0.secs]) }, jt4 = Jt4Decoder(), q65 = Q65Decoder.turns.map { Q65Decoder($0) }      // cercano da soli il sincronismo
    private let mil = MilReader(), arq = ArqReaders()
    private let packet = PacketDecoder(), selcal = SelcalDecoder(), chu = ChuDecoder(), ticks = TickFinder()
    private let selcall = SelcallHf(), ibp = IbpReader()
    private var dscSeen = (-99.0, 0.0), dscTold: [(String, Double)] = [], dscCount = 0, dscSnr = 0.0      // scritti da un solo lavoro alla volta
    private let ft: [FtDecoder] = { let t = FtText(), u = FtText(); return [FtDecoder("FT8", text: t), FtDecoder("FT4", text: u)] }()
    private var told: [HfdlFrame] = []
    public var air = HfdlLog()
    public private(set) var time = 0.0
    public static let specLow = 200.0, specHigh = 3300.0

    /// Larghezza di ciò che la radio lascia passare (Hz), 0 se ancora ignota.
    public private(set) var passband = 0.0

    private var resampler: Resampler
    private var ring: [Float] = [], fresh: [Float] = [], since = 0, nextID = 1
    private let searches = SyncMode.all.map(SyncSearch.init)
    private let spec = Spec(Psd.n), rsidSpec = Spec(4096)
    private var history: [[Float]] = []
    private var rsidTail: [Float] = []
    private var pendingHits: [(Hit, Double, Int)] = []

    /// Messaggi HFDL in una registrazione intera.
    /// Misure del riconoscitore di voce su un tratto, per le prove.
    public static func voice(_ x: [Float], _ rate: Double) -> [(share: Double, runs: Int, glide: Double, spread: Double)] {
        let r = Resampler(inRate: rate); var y: [Float] = []
        x.withUnsafeBufferPointer { r.process($0) { y.append($0) } }
        let n = min(y.count, Int(10 * FS)); guard n > Int(5 * FS) else { return [] }
        return stride(from: 0, through: y.count - n, by: Int(5 * FS)).map { Voice.measure(Array(y[$0..<$0 + n])) }
    }
    public static func ft(_ x: [Float], _ rate: Double) -> [FtMessage] {
        let r = Resampler(inRate: rate), t = FtText(), d = [FtDecoder("FT8", text: t), FtDecoder("FT4", text: t)]; var y: [Float] = []
        x.withUnsafeBufferPointer { r.process($0) { y.append($0) } }
        y += [Float](repeating: 0, count: Int(period * FS))
        return stride(from: 0, to: y.count, by: Int(period * FS)).flatMap { i in d.flatMap { $0.push(Array(y[i..<min(y.count, i + Int(period * FS))])) } }
    }
    public static func hfdl(_ x: [Float], _ rate: Double) -> ([HfdlMessage], [HfdlFlight]) {
        let r = Resampler(inRate: rate), log = HfdlLog(); var y: [Float] = []
        x.withUnsafeBufferPointer { r.process($0) { y.append($0) } }
        return (HfdlDecoder.decode(y).compactMap { log.read($0.bytes, start: $0.start, rate: $0.rate) }, log.fleet)
    }
    public init(sampleRate: Double) { resampler = Resampler(inRate: sampleRate) }

    public func process(_ x: [Float]) {
        x.withUnsafeBufferPointer { resampler.process($0) { self.fresh.append($0) } }
        while fresh.count >= 1000 { let c = Array(fresh[..<1000]); fresh.removeFirst(1000); block(c) }
    }

    /// Ultimi secondi di audio ricevuto (8 kHz), così com'è arrivato.
    public func recent(seconds: Double) -> [Float] {
        let need = Int((seconds * FS / 1000).rounded(.up))
        return history.suffix(need).flatMap { $0 }
    }

    /// Legge una banda scelta a mano, da subito e anche nell'ultimo minuto già passato. `mode` nullo: si cerca lì dentro.
    /// Con lo stesso `id` il testo nuovo prende il posto del vecchio.
    public func force(id: Int, mode: String?, lo: Double, hi: Double) {
        forced = ForcedReader(id: id, mode: mode, lo: max(100, min(lo, hi)), hi: min(3700, max(lo, hi)), audio: recent(seconds: mode?.hasPrefix("SSTV") == true || mode?.hasPrefix("Meteofax") == true ? 150 : 60).dropLast(since), now: Int((time * FS).rounded()) - since)          // il resto arriva con la prossima analisi
        readForced([])
    }
    public func unforce() { forced = nil }
    private func readForced(_ new: [Float]) {
        guard let f = forced else { return }
        let (r, g) = f.push(new); if let r { onRead?(r) }; for i in g { onImage?(i) }; onForced?(f.state)
    }

    private func block(_ c: [Float]) {
        history.append(c); if history.count > 1200 { history.removeFirst(200) }     // da 125 a 150 s
        ring += c; time += Double(c.count) / FS; since += c.count
        let cap = Int(Self.window * FS)
        if ring.count > cap { ring.removeFirst(ring.count - cap) }
        if since >= Int(Self.period * FS) { let n = since; since = 0; let x = Array(ring.suffix(n)); analyze(x); readForced(x) }
    }

    private func analyze(_ new: [Float]) {
        // silenzio digitale: niente da cercare
        var rms: Float = 0; vDSP_rmsqv(new, 1, &rms, vDSP_Length(new.count))
        let silent = rms < 1e-6
        let raw = Psd(ring, spec), n0 = ring.count
        let (x, carriers) = silent ? (ring, []) : notch(ring, raw)
        let psd = carriers.isEmpty ? raw : Psd(x, spec)
        if !silent, ring.count >= Int(5 * FS) { passband = raw.passWidth }
        let clean = Array(x[(n0 - new.count)...])
        var hits: [Hit] = []
        let lock = NSLock()
        let add = { (h: [Hit]) in lock.lock(); hits += h; lock.unlock() }
        var slots: [(Int, [SyncSearch.Found])] = []
        rsidTail = Array((rsidTail + clean).suffix(new.count + Int(1.5 * FS)))
        let tail = rsidTail, enough = x.count >= Int(6 * FS) && !silent
        var reads: [Reading] = []
        // i modi lenti leggono l'audio intatto: i loro toni durano abbastanza da sembrare portanti da togliere
        var jobs: [() -> Void] = searches.indices.map { i in {
            var f: [SyncSearch.Found], r: [Reading] = []
            switch self.searches[i].m.name {
            case "WSPR": (f, r) = self.wspr.push(new)
            case "JT65": (f, r) = self.jt65.push(new)
            case "JT9": (f, r) = self.jt9.push(new)
            default: f = self.searches[i].push(clean)
            }
            lock.lock(); slots.append((i, f)); reads += r; lock.unlock()
        } }
        jobs.append { for (n, f, q) in Rsid.find(tail, self.rsidSpec) { add([Hit(mode: n, lo: f - 90, hi: f + 90, certainty: .verified, score: q + 1, detail: "identificativo RSID ricevuto")]) } }
        var vis: (String, Int)?, pics: [Hit] = [], images: [RadioImage] = []
        jobs.append {
            let t = Array(x.suffix(Int(5 * FS)))
            if let (v, k) = Picture.vis(t) { vis = (v, Int((self.time * FS).rounded()) - t.count + k); add([Hit(mode: "SSTV " + v, lo: 1200, hi: 2300, certainty: .verified, score: 2, detail: "codice VIS ricevuto")]) }
        }
        var found: [HfdlFrame] = []       // scritto da un solo lavoro
        var read = [[FtMessage]](repeating: [], count: ft.count)
        for i in ft.indices { jobs.append { let m = self.ft[i].push(new); lock.lock(); read[i] = m; lock.unlock() } }
        var frames: [Js8Frame] = [], calls: [Dsc.Call] = []
        for d in js8 { jobs.append { let f = d.frames(new); lock.lock(); frames += f; lock.unlock() } }
        jobs.append {
            let r = self.ale.push(new, now: self.time); guard !r.isEmpty else { return }
            var h = Hit(mode: "ALE 2G", lo: r[0].freq - 1000, hi: r[0].freq + 1000, certainty: .verified, score: 2, detail: "indirizzi letti"); h.snr = psd.snr(h.lo, h.hi)
            add([h]); lock.lock(); reads += r; lock.unlock()
        }
        // sotto i 500 kHz: portanti lente, che si leggono sull'audio intatto e con minuti di memoria
        if !silent { jobs.append { let r = self.clocks.push(raw, now: self.time) { self.recent(seconds: $0) }; add(r.hits); lock.lock(); reads += r.reads; lock.unlock() } }
        if !silent { let whole = ring; jobs.append { let r = self.efr.push(whole, raw, now: self.time); add(r.hits); lock.lock(); reads += r.reads; lock.unlock() }
            jobs.append { let r = self.msk.push(whole, raw, now: self.time); add(r.hits); lock.lock(); reads += r.reads; lock.unlock() } }
        if !silent { jobs.append { let r = self.ndb.push(raw, now: self.time) { self.recent(seconds: $0) }; add(r.hits); lock.lock(); reads += r.reads; lock.unlock() } }
        for d in fst4.map({ $0.push }) + q65.map({ $0.push }) + [jt4.push] { jobs.append { let r = d(new); lock.lock(); reads += r; lock.unlock() } }
        for m in [self.mil.push, self.arq.push] { jobs.append { let r = m(new, self.time); add(r.hits.map { var h = $0; h.snr = psd.snr(h.lo, h.hi); return h }); lock.lock(); reads += r.reads; lock.unlock() } }
        // Packet, SELCAL e CHU: chi legge dà anche il nome, certo
        let named = { (r: [Reading], w: (Reading) -> (String, Double, Double, String)) in
            for m in r { let (n, lo, hi, d) = w(m); var h = Hit(mode: n, lo: lo, hi: hi, certainty: .verified, score: 2, detail: d); h.snr = psd.snr(lo, hi); add([h]) }
            lock.lock(); reads += r; lock.unlock()
        }
        jobs.append { named(self.packet.push(new, now: self.time)) { r in let w = r.mode == "Packet 300" ? 250.0 : 700; return (r.mode, r.freq - w, r.freq + w, "CRC corretto") } }
        jobs.append { named(self.selcal.push(new, now: self.time)) { r in ("SELCAL", 300, 1600, "chiamata selettiva aeronautica") } }
        jobs.append { named(self.chu.push(new, now: self.time)) { r in ("Segnale orario", r.freq - 150, r.freq + 150, "CHU, codice orario letto") } }
        jobs.append { add(self.ticks.push(new)) }
        jobs.append {
            let r = self.selcall.push(new, now: self.time); guard let c = r.first else { return }
            var h = Hit(mode: "Selcall HF", lo: c.freq - 135, hi: c.freq + 135, certainty: c.checked ? .verified : .probable, score: 2, detail: "chiamata selettiva letta"); h.snr = Double(c.snr ?? 0)
            add([h]); lock.lock(); reads += r; lock.unlock()
        }
        jobs.append {
            let r = self.ibp.push(new, now: self.time); guard let c = r.last else { return }
            var h = Hit(mode: "IBP", lo: c.freq - 25, hi: c.freq + 25, certainty: .verified, score: 2, detail: "catena di radiofari, passo di dieci secondi riscontrato"); h.snr = Double(c.snr ?? 0)
            add([h]); lock.lock(); reads += r; lock.unlock()
        }
        if enough {
            jobs.append { add(Psk.find(x, psd)) }
            jobs.append {
                let h = Fsk.find(x, psd); add(h)
                if let d = h.first(where: { $0.mode == "DSC" }) { self.dscSeen = (self.time, d.center); self.dscSnr = d.snr }
                // la chiamata può finire una finestra dopo il riconoscimento
                guard self.time - self.dscSeen.0 < 6 else { return }
                let y = self.recent(seconds: 14), from = self.time - Double(y.count) / FS
                calls = Dsc.read(y, near: self.dscSeen.1).map { var c = $0; c.start += from; return c }
            }
            jobs.append { add(Mfsk.find(x, psd)) }
            jobs.append {
                let h = Picture.find(x, psd); add(h); pics = h
            }
            jobs.append {
                // un radar a 50 impulsi al secondo ha lo stesso passo delle lettere disegnate
                let r = Odd.radar(x, psd); add(r.isEmpty ? Hell.find(x, psd) : r)
            }
            let whole = ring
            jobs.append { add(Odd.broadcast(whole, raw) + Odd.beacons(whole, raw)) }        // la portante serve: si guarda l'audio intatto
            jobs.append { add(Strani.buzzer(whole, raw) + Strani.slot(self.recent(seconds: 40), raw) + Strani.oneTone(whole, raw)) }
            jobs.append { add(Serial.find(x, psd)) }
            jobs.append { add(Nomi.find(x, psd)) }
            jobs.append { add(Multi.find(x, psd) { self.recent(seconds: $0) }) }      // MT63, PSK con correzione, Throb
            jobs.append {
                var h = Hfdl.find(x, psd)
                // le finestre si accavallano: la stessa trama passa più volte
                let from = self.time - Double(self.ring.count) / FS
                for m in HfdlDecoder.decode(self.ring) {
                    let n = HfdlFrame(start: from + m.start, rate: m.rate, bytes: m.bytes)
                    if !self.told.contains(where: { $0.bytes == n.bytes && abs($0.start - n.start) < 0.3 }) { self.told.append(n); found.append(n) }
                    if h.isEmpty { h = [Hit(mode: "HFDL", lo: 300, hi: 2600, certainty: .verified, score: 1, detail: "")] }
                    h[0].detail = "dati degli aerei di linea, CRC corretto"; h[0].score = 1
                }
                self.told.removeAll { $0.start < self.time - 60 }
                add(h)
            }
        }
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in let t = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); jobs[i](); Prof.add(i < self.searches.count ? "sync " + self.searches[i].m.name : "job \(i - self.searches.count)", t) }

        if onRead != nil {
            let l = NSLock(), n = live.count
            DispatchQueue.concurrentPerform(iterations: n) { i in if let r = self.live[i].push(new) { l.lock(); reads.append(r); l.unlock() } }
            for h in hits where h.certainty >= .probable && live.count < 5 && !live.contains(where: { $0.band.0 < h.hi && $0.band.1 > h.lo }) {
                let walsh = h.mode.hasPrefix("Olivia") || h.mode.hasPrefix("Contestia"), multi = Multi.handles(h.mode), dv = FreeDvReader.handles(h.mode)
                guard multi || dv || (walsh ? h.certainty == .verified && !h.text.isEmpty : ToneReader.plan(h.mode) != nil) else { continue }
                let audio = recent(seconds: walsh || multi ? 150 : dv ? 20 : 60), now = Int((time * FS).rounded()), id = 4_000_001 + liveCount
                let fresh = ended.filter { $0.0 < h.hi && $0.1 > h.lo }.map { min(audio.count, max(0, now - $0.2)) }.min().map { Array(audio.suffix($0)) } ?? audio
                let o: LiveText?
                if dv { o = FreeDvReader(h, id: id, audio: fresh, now: now) } else if multi { o = Multi.reader(h, id: id, audio: fresh, now: now) } else if walsh { o = OliviaReader(h, id: id, audio: audio, now: now) } else { o = ToneReader.open(h, id: id, audio: fresh, now: now) }
                guard let o else { continue }
                live.append(o); liveCount += 1; if let r = o.push([]) { reads.append(r) }
            }
            // il lettore sa il nome esatto meglio del riconoscitore
            for i in hits.indices { if let o = live.first(where: { $0.mode != hits[i].mode && ToneReader.plan(hits[i].mode) != nil && $0.band.0 < hits[i].hi && $0.band.1 > hits[i].lo }) { hits[i].mode = o.mode; hits[i].certainty = .verified; hits[i].detail = "testo letto" } else if live.contains(where: { $0.mode == hits[i].mode }), ToneReader.plan(hits[i].mode) != nil { hits[i].certainty = .verified; hits[i].detail = "testo letto" } }
            Multi.settle(&hits, live)
            let dv = live.compactMap { $0 as? FreeDvReader }
            for i in hits.indices { if dv.contains(where: { $0.synced && $0.mode == hits[i].mode }) { hits[i].certainty = .verified; hits[i].detail = "voce decodificata" } }
            if let onVoice, let r = dv.first(where: { $0.synced }) ?? dv.first { let v = r.takeVoice(); if !v.isEmpty { onVoice(v) } }
            // i toni lenti di DominoEX, THOR e Throb ingannano JT9 e JT65, che non hanno un controllo d'errore
            let slow = live.compactMap { $0 as? ToneReader }.map { ($0.band.0, $0.band.1, $0.end) } + ended + live.filter { Throb.plan($0.mode) != nil }.map { ($0.band.0, $0.band.1, Int.max) }
            reads.removeAll { r in ["JT9", "JT65"].contains(r.mode) && slow.contains { $0.0 < r.freq + 20 && $0.1 > r.freq - 20 && Double($0.2) / FS > r.start + 8 } }
            ended += live.filter { $0.over && (Multi.handles($0.mode) || $0 is FreeDvReader) }.map { ($0.band.0, $0.band.1, Int((time * FS).rounded())) }
            ended += live.compactMap { r in (r as? ToneReader).flatMap { $0.over ? ($0.band.0, $0.band.1, $0.end) : nil } }; if ended.count > 20 { ended.removeFirst(ended.count - 20) }
            live.removeAll { $0.over }
        }
        if onImage != nil {
            let at = Int((time * FS).rounded())
            images = sstv.push(new, now: at, history: { self.recent(seconds: 150) }, period: pics.first { $0.mode.hasPrefix("SSTV ") }.map { String($0.mode.dropFirst(5)) }, header: vis)
            images += fax.push(new, now: at, history: { self.recent(seconds: 150) }, lpm: pics.first { $0.mode == "Meteofax" }.flatMap { Int($0.detail.prefix { $0.isNumber }) })
        }
        // FT8 e JS8 hanno sincronismi in parte uguali: a parità di posto e istante vale il punteggio più alto
        let flat = slots.flatMap { s in s.1.map { (s.0, $0) } }
        do {
            for (i, f) in flat {
                let m = searches[i].m
                // col sincronismo debole JT65 e JT9 veri si dichiarano da sé quando se ne legge il messaggio; un WSPR o dei toni ripetuti somigliano
                if m.name == "JT65" || m.name == "JT9", f.score < m.threshold + 0.06 { continue }
                if flat.contains(where: { $0.0 != i && searches[$0.0].m.sym == m.sym && abs($0.1.f - f.f) < m.width && $0.1.score > f.score }) { continue }
                var h = Hit(mode: m.name, lo: f.f - m.spacing / 2, hi: f.f + m.width - m.spacing / 2, certainty: f.score < m.threshold + 0.06 ? .probable : .verified, score: Double(f.score) + 0.5, detail: f.score < m.threshold + 0.06 ? "sincronismo debole" : "sincronismo riscontrato")
                if m.name == "JT65" { h.lo = f.f + 3 * m.spacing; h.hi = h.lo + 178 }
                h.snr = psd.snr(h.lo, h.hi); slotHit(h)
            }
        }
        // un messaggio letto è la prova migliore del modo
        for m in read.flatMap({ $0 }) {
            let w = m.mode == "FT4" ? 83.3 : 50
            var h = Hit(mode: m.mode, lo: m.freq - 3, hi: m.freq + w - 3, certainty: .verified, score: 2, detail: "messaggi letti, CRC corretto"); h.snr = Double(m.snr); slotHit(h)
        }
        for f in frames.sorted(by: { $0.start < $1.start }) { if let r = js8Text.add(f) { reads.append(r) } }
        for c in calls where !dscTold.contains(where: { $0.0 == c.text && abs($0.1 - c.start) < 1.5 }) {
            dscTold.append((c.text, c.start)); dscTold.removeAll { time - $0.1 > 60 }
            var r = Reading(id: 1_000_000 + dscCount, mode: "DSC", start: c.start, freq: c.freq, snr: dscSnr.isFinite ? Int(dscSnr.rounded()) : nil, text: c.text, from: c.from, to: c.to, grid: nil); r.detail = c.detail
            dscCount += 1; reads.append(r)
        }
        for r in reads {
            if let w = SlowWidth.of(r) { var h = Hit(mode: r.mode, lo: r.freq - 2, hi: r.freq + w, certainty: .verified, score: 2, detail: "messaggi letti"); h.snr = Double(r.snr ?? 0); slotHit(h); continue }
            guard let m = searches.first(where: { $0.m.name == r.mode })?.m else { continue }
            let c = r.mode.hasPrefix("JS8") ? r.freq + (m.width - m.spacing) / 2 : r.freq
            var h = Hit(mode: r.mode, lo: c - m.width / 2, hi: c + m.width / 2, certainty: .verified, score: 2, detail: "messaggi letti"); h.snr = Double(r.snr ?? 0); slotHit(h)
        }
        // il Selcall HF ha gli stessi caratteri del DSC e i radiofari IBP sono CW: letto il contenuto, il nome generico si ritira
        for (generic, h) in [("DSC", selcall.heard), ("CW", ibp.heard)] where time - h.at < 30 {
            hits.removeAll { $0.mode == generic && abs($0.center - h.freq) < 40 }
            signals.removeAll { $0.hit.mode == generic && abs($0.hit.center - h.freq) < 40 && time - $0.first < 60 }
        }
        // letto il codice di WWV, il generico «segnale orario» sugli stessi battiti non aggiunge niente
        if let w = hits.first(where: { $0.mode.hasPrefix("WWV") && $0.mode != "WWVB" }) ?? signals.first(where: { $0.hit.mode.hasPrefix("WWV") && $0.hit.mode != "WWVB" && time - $0.last < 60 })?.hit {
            func same(_ h: Hit) -> Bool { h.mode == "Segnale orario" && (h.overlaps(w) || abs(h.center - w.center - 1000) < 80 || abs(h.center - w.center - 1200) < 80) }
            hits.removeAll(where: same); signals.removeAll { same($0.hit) }
        }
        if let o = hits.first(where: { $0.mode == "FSK a metà" }) { hits.removeAll { $0.mode == "Feld Hell" && abs($0.center - o.center) < 400 } }      // è lo sbordo della stessa nota
        let rivals = hits.filter { $0.certainty >= .probable }
        hits = resolve(hits.filter { h in psd.passes(h.center) || psd.passes(h.lo) || psd.passes(h.hi) })
        if enough {
            // CW: righe strette non spiegate da altro
            for f in narrow(psd) where !explained(f, hits) && !(time - ibp.heard.at < 30 && abs(f - ibp.heard.freq) < 40) { let t = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID); if let h = Morse.test(x, f, psd) { hits.append(h) }; Prof.add("cw", t) }
            hits += carriers.map { var h = Hit(mode: "Portante fissa", lo: $0 - 8, hi: $0 + 8, certainty: .described, score: 0); h.snr = raw.snr($0 - 8, $0 + 8); return h }
            if !hits.contains(where: { $0.certainty > .described }), psd.passWidth > 1000, !signals.contains(where: { Self.slotted($0.hit.mode) && time - $0.last < 35 }), Voice.present(x) {
                var h = Hit(mode: "Voce", lo: 300, hi: 2700, certainty: .described, score: 0, detail: "parlato in SSB o AM"); h.snr = psd.snr(300, 2700); hits.append(h)
            }
            hits += unknown(psd, hits, x)
        }
        for h in hits { track(h) }
        for i in signals.indices where time - signals[i].last < 1 && !Self.slotted(signals[i].hit.mode) {
            for r in rivals where r.overlaps(signals[i].hit) { signals[i].rival(r) }
            signals[i].rivals = signals[i].rivals.filter { $0.key != ForcedReader.offer(signals[i].hit.mode) }
        }
        readCw(new); readStanag(new)
        if signals.contains(where: { $0.hit.mode == MilReader.mode && time - $0.last < 1 }) { mil.late(recent(seconds: 40), now: time) }      // preambolo già passato
        for m in read where !m.isEmpty { onText?(m) }
        for r in reads.sorted(by: { $0.start < $1.start }) { onRead?(r) }
        for i in images { onImage?(i) }
        for f in found { if let m = air.read(f.bytes, start: f.start, rate: f.rate) { onMessage?(m) } }
        // si ridisegna dalla memoria audio: così c'è anche ciò che è arrivato prima del riconoscimento
        for i in signals.indices where signals[i].hit.mode == "Feld Hell" && time - signals[i].last < 10 {
            let s = signals[i]
            if let g = HellImage.draw(recent(seconds: min(120, time - s.first + 25)), end: time, f: s.hit.center) { signals[i].hell = g }
        }
        signals.removeAll { time - $0.last > ($0.hit.certainty == .described ? 30 : 900) }
    }

    /// Contenuto dello STANAG 4285. Non passa da `Qso`: non è traffico di radioamatori e non deve finire fra i nominativi.
    private func readStanag(_ new: [Float]) {
        if let r = stanag {
            r.push(new)
            if r.over || !signals.contains(where: { $0.id == r.id && time - $0.last < 60 }) { stanag = nil }
        }
        if stanag == nil, let s = signals.first(where: { $0.hit.mode == "STANAG 4285" && time - $0.last < 1 }) {
            let t = stanagTries[s.id] ?? (0, -100)
            if time - t.at > 9 {
                stanag = StanagReader(id: s.id, audio: recent(seconds: 40)); stanagTries[s.id] = (t.n + 1, time)
            }
        }
        for i in signals.indices where signals[i].hit.mode == "STANAG 4285" {
            if let r = stanag, r.id == signals[i].id { signals[i].hit.detail = r.detail; if !r.text.isEmpty { signals[i].log = r.text } }
            else if (stanagTries[signals[i].id]?.n ?? 0) >= 2 { signals[i].hit.detail = "trama da 106,7 ms, ma il sincronismo non si riconosce" }
        }
    }
    private func readCw(_ new: [Float]) {
        cw.removeAll { c in !signals.contains { $0.id == c.id && $0.hit.mode == "CW" && time - $0.last < 90 } }
        DispatchQueue.concurrentPerform(iterations: cw.count) { self.cw[$0].push(new) }
        for s in signals where s.hit.mode == "CW" && s.hit.certainty == .verified && time - s.last < 1 && cw.count < 5 && !cw.contains(where: { $0.id == s.id }) {
            cw.append(CwReader(id: s.id, tone: s.hit.center, audio: recent(seconds: 40)))
        }
        for c in cw { if let i = signals.firstIndex(where: { $0.id == c.id }), !c.text.isEmpty { signals[i].replace(c.text) } }
    }

    /// Fra ipotesi sovrapposte resta la più certa.
    private func resolve(_ h: [Hit]) -> [Hit] {
        var out: [Hit] = []
        for c in h.sorted(by: { ($0.certainty, $0.score) > ($1.certainty, $1.score) }) where !out.contains(where: { $0.overlaps(c) }) { out.append(c) }
        return out
    }
    private func explained(_ f: Double, _ hits: [Hit]) -> Bool {
        hits.contains { f > $0.lo - 15 && f < $0.hi + 15 } ||
        signals.contains { s in time - s.last < 20 && Self.slotted(s.hit.mode) && s.others.contains { abs($0 - f) < (s.hit.hi - s.hit.lo) * 0.8 } }
    }
    static func slotted(_ m: String) -> Bool { SlowWidth.has(m) || SyncMode.all.contains { $0.name == m } }

    private func narrow(_ p: Psd) -> [Double] {
        var c: [(Double, Float)] = []
        for k in p.bin(250)..<p.bin(3200) {
            let v = p.p[k]
            guard p.pass[k], v >= p.p[k - 1], v >= p.p[k + 1], v > 4 * p.floor[k] else { continue }
            let f = Double(k) * p.hz
            if Double(v) > 3 * max(p.avg(f - 90, f - 45), p.avg(f + 45, f + 90)) { c.append((f, v / p.floor[k])) }
        }
        return c.sorted { $0.1 > $1.1 }.prefix(3).map { $0.0 }
    }

    /// Ciò che emerge dal rumore e nessuno ha riconosciuto: si descrive e basta.
    private func unknown(_ p: Psd, _ hits: [Hit], _ x: [Float]) -> [Hit] {
        var out: [Hit] = [], a = -1, gap = 0
        let lo = p.bin(250), hi = p.bin(3250)
        func close(_ b: Int) {
            defer { a = -1 }
            guard a >= 0 else { return }
            let f0 = Double(a) * p.hz, f1 = Double(b) * p.hz
            guard f1 - f0 >= p.hz else { return }
            var h = Hit(mode: "", lo: f0 - p.hz, hi: f1 + p.hz, certainty: .described, score: 0)
            if hits.contains(where: { $0.overlaps(h) }) || explained(h.center, []) { return }
            h.snr = p.snr(f0, f1)
            let bw = f1 - f0
            // filtro CW stretto: il fruscio che riempie il passabanda non è un segnale
            if p.passWidth < 700, bw > 0.35 * p.passWidth { return }
            let L = Int(FS / max(40, min(bw, 400)))
            let e = baseband(x, h.center, [Float](repeating: 1 / Float(L), count: L), step: 80).map { $0.mag }
            let m = e.mean, cv = Double((e.map { ($0 - m) * ($0 - m) }.mean).squareRoot() / max(m, 1e-12))
            if bw < 14 { h.mode = cv < 0.35 ? "Portante fissa" : "Tono intermittente" }
            else {
                h.mode = bw > 350 && cv > 0.62 ? "Voce o altro non digitale" : "Segnale sconosciuto"
                h.detail = "larghezza circa \(Int((bw / 10).rounded()) * 10) Hz"
            }
            out.append(h)
        }
        for k in lo..<hi {
            let s = (p.p[k - 1] + p.p[k] + p.p[k + 1]) / 3
            if p.pass[k], s > 3.2 * p.floor[k] { if a < 0 { a = k }; gap = 0 }
            else if a >= 0 { gap += 1; if gap > 12 { close(k - gap) } }
        }
        close(hi)
        return Array(out.sorted { $0.snr > $1.snr }.prefix(4))
    }

    /// Tante stazioni dello stesso modo a slot, attive adesso.
    private func crowds() -> [Signal] { signals.filter { Self.slotted($0.hit.mode) && $0.others.count >= Self.crowd && time - $0.last < 20 } }
    private static let crowd = 8, clear = 0.55
    private func covers(_ a: Signal, _ h: Hit) -> Bool { h.hi > a.others.first! && h.lo < a.others.last! + a.hit.hi - a.hit.lo }
    private func underCrowd(_ h: Hit) -> Bool { crowds().contains { covers($0, h) } }
    /// Quando si scopre una folla, si ritirano i nomi deboli usciti lì sotto poco prima.
    private func settle(_ m: String) {
        guard let a = crowds().first(where: { $0.hit.mode == m }) else { return }
        signals.removeAll { b in
            guard b.id != a.id, b.first > a.first - 16, covers(a, b.hit) else { return false }
            return Self.slotted(b.hit.mode) ? b.others.count * 4 < a.others.count && b.hit.score < Self.clear + 0.5 : b.seen < 4
        }
    }

    private func slotHit(_ h: Hit) {
        if h.score < Self.clear + 0.5, crowds().contains(where: { $0.hit.mode != h.mode && covers($0, h) }) { return }
        defer { settle(h.mode) }
        signals.removeAll { $0.hit.certainty == .described && $0.hit.overlaps(h) }
        if let i = signals.firstIndex(where: { $0.hit.mode == h.mode && time - $0.last < (SlowWidth.has(h.mode) ? 700 : 100) }) {
            signals[i].last = time; signals[i].seen += 1
            if !signals[i].others.contains(where: { abs($0 - h.lo) < 10 }) { signals[i].others.append(h.lo) }
            signals[i].others.sort()
            let o = signals[i].hit
            if !(h.snr <= o.snr) { signals[i].hit = h }
            let best = h.certainty > o.certainty ? h : o        // la certezza raggiunta non si perde
            signals[i].hit.certainty = best.certainty; signals[i].hit.detail = h.score == 2 ? h.detail : best.detail
        } else {
            var s = Signal(id: nextID, hit: h, first: time, last: time); s.others = [h.lo]
            nextID += 1; signals.append(s); onNew?(s)
        }
    }

    private var doubts: [(mode: String, f: Double, at: Double)] = []
    private func track(_ h: Hit) {
        let now = time
        // la voce si prende tutta la banda: i suoi pezzi non sono segnali a sé
        if h.mode == "Voce" { signals.removeAll { $0.hit.certainty == .described && $0.hit.mode != "Voce" && $0.hit.mode != "Portante fissa" } }
        else if h.certainty == .described, h.mode != "Portante fissa", signals.contains(where: { $0.hit.mode == "Voce" && now - $0.last < 12 }) { return }
        // i puntini delle lettere disegnate sembrano CW: vicino a un Feld Hell quel CW appena uscito si ritira
        if h.mode == "Feld Hell" { signals.removeAll { $0.hit.mode == "CW" && abs($0.hit.center - h.center) < 200 && now - $0.first < 20 } }
        if h.mode == "CW", signals.contains(where: { $0.hit.mode == "Feld Hell" && now - $0.last < 12 && abs($0.hit.center - h.center) < 200 }) { return }
        // questi si imitano per caso in una finestra sola: prima di dirli si aspetta che la seguente li confermi
        if h.certainty == .probable, h.mode == "Slot machine" || h.mode == "MFSK8" || h.mode.hasPrefix("SSTV") || h.mode == "Feld Hell" && h.snr < 3, !signals.contains(where: { $0.hit.mode == h.mode && now - $0.last < 60 && $0.hit.overlaps(h) }) {
            doubts.removeAll { now - $0.at > 6 }
            guard doubts.contains(where: { $0.mode == h.mode && abs($0.f - h.center) < 40 && $0.at < now }) else { doubts.append((h.mode, h.center, now)); return }
        }
        let near = signals.indices.filter { now - signals[$0].last < 12 && !Self.slotted(signals[$0].hit.mode) && signals[$0].hit.overlaps(h) }
        // dopo una pausa (fra un cambio e l'altro) lo stesso modo nello stesso posto è lo stesso segnale
        let back = h.certainty == .verified ? signals.indices.first { signals[$0].hit.mode == h.mode && signals[$0].hit.certainty == .verified && now - signals[$0].last < 90 && abs(signals[$0].hit.center - h.center) < 15 } : nil
        if let i = near.first(where: { signals[$0].hit.mode == h.mode }) ?? back ?? near.max(by: { signals[$0].hit.certainty < signals[$1].hit.certainty }) {
            let o = signals[i].hit
            if o.mode == h.mode {
                signals[i].hit = h; if h.text.isEmpty { signals[i].hit.text = o.text }
                if o.certainty > h.certainty { signals[i].hit.certainty = o.certainty; signals[i].hit.detail = o.detail }
                signals[i].last = now; signals[i].seen += 1; signals[i].read(h.text)
                return
            }
            // un nome certo non viene scalzato da uno più vago mentre il segnale continua
            if o.certainty > h.certainty { signals[i].last = now; return }
            if h.certainty == .described { signals[i].hit = h; signals[i].last = now; signals[i].seen += 1; return }
        }
        // verificato: subito. Gli altri devono ripetersi in due analisi di fila
        pendingHits.removeAll { now - $0.1 > Self.period * 1.6 }
        // sotto una folla di FT8 e simili le coincidenze sono frequenti: ne servono quattro
        let times = (pendingHits.filter { $0.0.mode == h.mode && $0.0.overlaps(h) && $0.1 < now }.map(\.2).max() ?? 0) + 1
        if times < (underCrowd(h) ? 4 : h.certainty < .verified || h.mode == "CW" ? 2 : 1) { pendingHits.append((h, now, times)); return }
        let before = h.certainty > .described ? signals.filter { $0.hit.certainty < h.certainty && $0.hit.overlaps(h) && now - $0.last < 12 && !Self.slotted($0.hit.mode) } : []
        if h.certainty > .described { signals.removeAll { ($0.hit.certainty < h.certainty || ($0.hit.mode == "CW" && h.mode != "CW" && h.certainty == .verified)) && $0.hit.overlaps(h) && now - $0.last < 12 && !Self.slotted($0.hit.mode) } }
        var s = Signal(id: nextID, hit: h, first: now, last: now); s.read(h.text)
        for o in before { s.rivals.merge(o.rivals, uniquingKeysWith: +); s.rival(o.hit) }
        nextID += 1; signals.append(s); onNew?(s)
    }
    public static func isActive(_ s: Signal, at t: Double) -> Bool { t - s.last < (slotted(s.hit.mode) ? 20 : 6) }
}

/// Tempi di calcolo per parte (solo per il banco di prova).
enum Prof {
    nonisolated(unsafe) static var on = false
    nonisolated(unsafe) static var t: [String: Double] = [:]
    static let l = NSLock()
    static func add(_ k: String, _ t0: UInt64) { guard on else { return }; let d = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - t0) / 1e9; l.lock(); t[k, default: 0] += d; l.unlock() }
}
