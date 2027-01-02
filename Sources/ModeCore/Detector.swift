import Foundation
import CSystem
import Vectors
import CWCore

/// A signal tracked over time.
public struct Signal: Identifiable, Sendable {
    public var id: Int
    public var hit: Hit
    public var first: Double, last: Double      // seconds of audio
    public var seen = 1                         // consecutive analyses in which it appeared
    public private(set) var log = ""            // text of all the windows, joined: it changes only through the three functions below
    public var hell: HellImage?                 // drawn text, Feld Hell only
    public private(set) var qso = Qso()         // data read from the text
    private var plain = false                   // text in which nobody is looked for
    var rivals: [String: Int] = [:]             // discarded modes seen here, with how many times
    public var others: [Double] = []            // other stations of the same mode (FT8, …)
    public var count: Int { max(1, others.count) }
    public private(set) var whole = ""          // `log` without the last word, as long as that may still be arriving
    private var grown = 0.0                     // when the text last changed
    /// Text that is not amateur traffic: it is shown as it is and never goes through `Qso`, not even later, or its callsigns would end up in the list.
    mutating func show(_ t: String) { log = t; plain = true; qso = Qso(); whole = "" }
    mutating func replace(_ t: String) { if t != log { log = t; grown = last }; parse() }
    mutating func read(_ t: String) { if !t.isEmpty { let n = Qso.stitch(log, t, hole: Streamed.reports(hit.mode)); if n != log { log = n; grown = last } }; parse() }
    /// Who transmits is taken from whole words only. The last word is whole when something follows it, or when the signal goes on without letters for longer than a window.
    private mutating func parse() {
        guard !log.isEmpty, !plain else { return }
        // a mode with its own reader: idle says nothing, and between two windows with nothing in common there is a hole
        if Streamed.reports(hit.mode) { qso = Qso.parse(String(log.suffix(260))); whole = String(log.suffix(260)); qso.from = Streamed.sender(whole); return }
        let w = last - grown > ModeDetector.window ? log : Streamed.closed(log)
        qso = Qso.parse(String(log.suffix(260))); if w != log { qso.from = Qso.parse(String(w.suffix(260))).from }
        whole = w
    }
}

public final class ModeDetector {
    /// Window and rate of the analyses (s).
    public static let window = 10.0, period = 2.5
    public private(set) var signals: [Signal] = []
    public var onNew: ((Signal) -> Void)?
    public var onMessage: ((HfdlMessage) -> Void)?      // HFDL content, one frame at a time
    public var onText: (([FtMessage]) -> Void)?         // FT8 and FT4 messages
    public var onVoice: (([Float]) -> Void)?            // decoded digital voice, at 8 kHz
    public var onRead: ((Reading) -> Void)?             // WSPR, JS8, DSC, JT65, JT9: same id = row to replace
    public var onImage: ((RadioImage) -> Void)?         // SSTV and weather fax: same id = same image, more rows
    public private(set) var forced: ForcedReader?       // hand-picked band
    /// Voice from the hand-picked band, at 8 kHz. `digital`: FreeDV, already decoded.
    public var onBandVoice: ((_ voice: [Float], _ digital: Bool) -> Void)?
    public var onForced: ((ForcedReader.State) -> Void)?
    private let sstv = SstvDecoder(), fax = FaxDecoder()
    private var cw: [CwReader] = []
    private var stanag: StanagReader?, stanagTries: [Int: (n: Int, at: Double)] = [:]
    private var live: [LiveText] = [], liveCount = 0, ended: [(Double, Double, Int)] = []
    private let early = WsprEarly()
    private let wspr = WsprDecoder(), jt65 = JtDecoder("JT65"), jt9 = JtDecoder("JT9"), js8 = Js8.modes.map { FtDecoder($0) }, js8Text = Js8()
    private let clocks = TimeCodes(), efr = EfrDecoder(), ndb = NdbDecoder(), msk = MskDecoder()
    private let ale = AleDecoder(), fst4 = Fst4Decoder.turns.map { Fst4Decoder([$0.secs]) }, jt4 = Jt4Decoder(), q65 = Q65Decoder.turns.map { Q65Decoder($0) }      // they look for synchronisation by themselves
    private let mil = MilReader(), mil110c = Mil110CReader(), pactor3 = Pactor3Reader(), arq = ArqReaders()
    private let packet = PacketDecoder(), selcal = SelcalDecoder(), chu = ChuDecoder(), acars = AcarsDecoder(), dscVhf = DscVhf(), trunk = Mpt1327(), meteor = Msk144(), ardop = Ardop(), ticks = TickFinder()
    private let selcall = SelcallHf(), ibp = IbpReader()
    private var dscSeen = (-99.0, 0.0), dscTold: [(String, Double)] = [], dscCount = 0, dscSnr = 0.0      // written by one job at a time
    private let ft: [FtDecoder] = { let t = FtText(), u = FtText(); return [FtDecoder("FT8", text: t), FtDecoder("FT4", text: u)] }()
    private var told: [HfdlFrame] = []
    public var air = HfdlLog()
    /// The radio is in narrow FM: there are no radars there, and what repeats every 60 ms is a DMR repeater.
    public var fm = false
    public private(set) var time = 0.0
    public static let specLow = 200.0, specHigh = 3300.0

    /// Width of what the radio lets through (Hz), 0 if still unknown.
    public private(set) var passband = 0.0

    private var resampler: Resampler
    private var ring: [Float] = [], fresh: [Float] = [], since = 0, nextID = 1
    private let searches = SyncMode.all.map(SyncSearch.init)
    private let spec = Spec(Psd.n), rsidSpec = Spec(4096)
    private var history: [[Float]] = []
    private var rsidTail: [Float] = []
    private var pendingHits: [(Hit, Double, Int)] = []

    /// HFDL messages in a whole recording.
    /// Voice recogniser measurements on a stretch, for the tests.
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
    /// Digital voice, pagers, ships and balloons: they need the raw signal, or audio at 44 kHz or more straight from an FM discriminator.
    private let channel = ChannelReader(); private var raw = false, stretch: Stretch?
    public init(sampleRate: Double) { resampler = Resampler(inRate: sampleRate); if sampleRate >= 44000 { stretch = Stretch(from: sampleRate) } }
    /// Read elsewhere on the whole band (aircraft, sensors): listed with the rest.
    public func note(_ c: [DigitalCall]) { c.forEach(channel.note) }
    /// Picture of a weather satellite: its clock is brought to the one of the listening.
    public func note(_ m: RadioImage) { var m = m; let t = skies[m.id] ?? time; skies[m.id] = t; m.start = t; onImage?(m) }
    private var skies: [Int: Double] = [:]
    /// Raw signal at 48 kHz of the same channel whose audio goes to `process`.
    public func processRaw(_ i: [Float], _ q: [Float]) { raw = true; channel.push(i, q); speak() }
    private func speak() { let v = channel.takeVoice(); if !v.isEmpty { onVoice?(v) } }

    public func process(_ x: [Float]) {
        if !raw, stretch != nil { channel.push(audio: stretch!.push(x)); speak() }
        x.withUnsafeBufferPointer { resampler.process($0) { self.fresh.append($0) } }
        while fresh.count >= 1000 { let c = Array(fresh[..<1000]); fresh.removeFirst(1000); block(c) }
    }

    /// Last seconds of received audio (8 kHz), just as it arrived.
    public func recent(seconds: Double) -> [Float] {
        let need = Int((seconds * FS / 1000).rounded(.up))
        return history.suffix(need).flatMap { $0 }
    }

    /// Reads a hand-picked band, from now on and also in the last minute already gone. `mode` nil: it is searched in there.
    /// With the same `id` the new text takes the place of the old one.
    public func force(id: Int, mode: String?, lo: Double, hi: Double) {
        forced = ForcedReader(id: id, mode: mode, lo: max(100, min(lo, hi)), hi: min(3700, max(lo, hi)), audio: recent(seconds: ForcedReader.past(mode)).dropLast(since), now: Int((time * FS).rounded()) - since)          // the rest arrives with the next analysis
        readForced([])
    }
    public func unforce() { forced = nil }
    private func readForced(_ new: [Float]) {
        guard let f = forced else { return }
        let (r, g) = f.push(new); if let r { onRead?(r) }; for i in g { onImage?(i) }; let v = f.takeVoice(); if !v.isEmpty { onBandVoice?(v, f.digital) }; onForced?(f.state)
    }

    private func block(_ c: [Float]) {
        history.append(c); if history.count > 1200 { history.removeFirst(200) }     // from 125 to 150 s
        ring += c; time += Double(c.count) / FS; since += c.count
        let cap = Int(Self.window * FS)
        if ring.count > cap { ring.removeFirst(ring.count - cap) }
        if since >= Int(Self.period * FS) { let n = since; since = 0; let x = Array(ring.suffix(n)); analyze(x); readForced(x) }
    }

    private func analyze(_ new: [Float]) {
        // digital silence: nothing to look for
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
        // slow modes read the untouched audio: their tones last long enough to look like carriers to remove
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
        var coming: [(f: Double, score: Float)] = []; if !silent { jobs.append { coming = self.early.push(new) } }
        jobs.append { for (n, f, q) in Rsid.find(tail, self.rsidSpec) { add([Hit(mode: n, lo: f - 90, hi: f + 90, certainty: .verified, score: q + 1, detail: "identificativo RSID ricevuto")]) } }
        var vis: (String, Int)?, pics: [Hit] = [], images: [RadioImage] = []
        jobs.append {
            let t = Array(x.suffix(Int(5 * FS)))
            if let (v, k) = Picture.vis(t) { vis = (v, Int((self.time * FS).rounded()) - t.count + k); add([Hit(mode: "SSTV " + v, lo: 1200, hi: 2300, certainty: .verified, score: 2, detail: "codice VIS ricevuto")]) }
        }
        var found: [HfdlFrame] = []       // written by a single job
        var read = [[FtMessage]](repeating: [], count: ft.count)
        for i in ft.indices { jobs.append { let m = self.ft[i].push(new); lock.lock(); read[i] = m; lock.unlock() } }
        var frames: [Js8Frame] = [], calls: [Dsc.Call] = []
        for d in js8 { jobs.append { let f = d.frames(new); lock.lock(); frames += f; lock.unlock() } }
        jobs.append {
            let r = self.ale.push(new, now: self.time); guard !r.isEmpty else { return }
            var h = Hit(mode: "ALE 2G", lo: r[0].freq - 1000, hi: r[0].freq + 1000, certainty: .verified, score: 2, detail: "indirizzi letti"); h.snr = psd.snr(h.lo, h.hi)
            add([h]); lock.lock(); reads += r; lock.unlock()
        }
        // below 500 kHz: slow carriers, read on the untouched audio and with minutes of memory
        if !silent { jobs.append { let r = self.clocks.push(raw, now: self.time) { self.recent(seconds: $0) }; add(r.hits); lock.lock(); reads += r.reads; lock.unlock() } }
        if !silent { let whole = ring; jobs.append { let r = self.efr.push(whole, raw, now: self.time); add(r.hits); lock.lock(); reads += r.reads; lock.unlock() }
            jobs.append { let r = self.msk.push(whole, raw, now: self.time); add(r.hits); lock.lock(); reads += r.reads; lock.unlock() } }
        if !silent { jobs.append { let r = self.ndb.push(raw, now: self.time) { self.recent(seconds: $0) }; add(r.hits); lock.lock(); reads += r.reads; lock.unlock() } }
        for d in fst4.map({ $0.push }) + q65.map({ $0.push }) + [jt4.push] { jobs.append { let r = d(new); lock.lock(); reads += r; lock.unlock() } }
        for m in [self.mil.push, self.mil110c.push, self.pactor3.push, self.arq.push] { jobs.append { let r = m(new, self.time); add(r.hits.map { var h = $0; h.snr = psd.snr(h.lo, h.hi); return h }); lock.lock(); reads += r.reads; lock.unlock() } }
        // Packet, SELCAL and CHU: whoever reads also gives the name, with certainty
        let named = { (r: [Reading], w: (Reading) -> (String, Double, Double, String)) in
            for m in r { let (n, lo, hi, d) = w(m); var h = Hit(mode: n, lo: lo, hi: hi, certainty: .verified, score: 2, detail: d); h.snr = psd.snr(lo, hi); add([h]) }
            lock.lock(); reads += r; lock.unlock()
        }
        jobs.append { named(self.packet.push(new, now: self.time)) { r in let w = r.mode == "Packet 300" ? 250.0 : 700; return (r.mode, r.freq - w, r.freq + w, "CRC corretto") } }
        jobs.append { named(self.dscVhf.push(new, now: self.time)) { r in ("DSC", 1200, 2200, "chiamata selettiva navale") } }
        jobs.append { named(self.acars.push(new, now: self.time)) { r in ("ACARS", 1200, 2400, "messaggio di un aereo, controllo degli errori corretto") } }
        jobs.append { named(self.trunk.push(new, now: self.time)) { r in ("MPT1327", 1000, 2000, "rete radio, controllo degli errori corretto") } }
        jobs.append { named(self.ardop.push(new, now: self.time)) { r in (Ardop.mode, r.freq - 100, r.freq + 100, "chiamate lette, controllo degli errori corretto") } }
        jobs.append { named(self.meteor.push(new, now: self.time)) { r in ("MSK144", r.freq - 1000, r.freq + 1000, "messaggi letti, CRC corretto") } }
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
                // the call may end one window after the recognition
                guard self.time - self.dscSeen.0 < 6 else { return }
                let y = self.recent(seconds: 14), from = self.time - Double(y.count) / FS
                calls = Dsc.read(y, near: self.dscSeen.1).map { var c = $0; c.start += from; return c }
            }
            jobs.append { add(Mfsk.find(x, psd)) }
            jobs.append {
                let h = Picture.find(x, psd); add(h); pics = h
            }
            jobs.append {
                // a radar at 50 pulses per second has the same spacing as the drawn letters
                let r = self.fm ? Odd.radar(x, psd).compactMap(Odd.dmr) : Odd.radar(x, psd); add(r.isEmpty ? Hell.find(x, psd) : r)
            }
            let whole = ring
            jobs.append { add(Odd.broadcast(whole, raw) + Odd.beacons(whole, raw)) }        // the carrier is needed: the untouched audio is examined
            jobs.append { add(Strani.buzzer(whole, raw) + Strani.slot(self.recent(seconds: 40), raw) + Strani.oneTone(whole, raw)) }
            jobs.append { add(Serial.find(x, psd)) }
            jobs.append { add(Nomi.find(x, psd).map { var h = $0; if h.mode == "DRM" { h.reference = Nomi.reference(raw) }; return h }) }      // the pilots are on the untouched audio
            jobs.append { add(Multi.find(x, psd) { self.recent(seconds: $0) }) }      // MT63, PSK with error correction, Throb
            jobs.append {
                var h = Hfdl.find(x, psd)
                // the windows overlap: the same frame goes by several times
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
        DispatchQueue.concurrentPerform(iterations: jobs.count) { i in let t = sys_thread_ns(); jobs[i](); Prof.add(i < self.searches.count ? "sync " + self.searches[i].m.name : "job \(i - self.searches.count)", t) }

        // the end of a WSPR message can also pass for a JT9 one
        reads.removeAll { r in ["JT9", "JT65"].contains(r.mode) && signals.contains { s in s.hit.mode == "WSPR" && time - s.last < 130 && s.others.contains { abs($0 - r.freq) < 15 } } }
        if onRead != nil {
            let l = NSLock(), n = live.count
            DispatchQueue.concurrentPerform(iterations: n) { i in if let r = self.live[i].push(new) { l.lock(); reads.append(r); l.unlock() } }
            for h in hits where h.certainty >= .probable && live.count < 5 && !live.contains(where: { $0.band.0 < h.hi && $0.band.1 > h.lo }) {
                let walsh = h.mode.hasPrefix("Olivia") || h.mode.hasPrefix("Contestia"), multi = Multi.handles(h.mode), dv = FreeDvReader.handles(h.mode), sitor = SitorBReader.handles(h.mode)
                guard multi || dv || sitor || (walsh ? h.certainty == .verified && !h.text.isEmpty : ToneReader.plan(h.mode) != nil) else { continue }
                let audio = recent(seconds: walsh || multi || sitor ? 150 : dv ? 20 : 60), now = Int((time * FS).rounded()), id = 4_000_001 + liveCount
                let fresh = ended.filter { $0.0 < h.hi && $0.1 > h.lo }.map { min(audio.count, max(0, now - $0.2)) }.min().map { Array(audio.suffix($0)) } ?? audio
                let o: LiveText?
                if dv { o = FreeDvReader(h, id: id, audio: fresh, now: now) } else if sitor { o = SitorBReader(h, id: id, audio: fresh, now: now) } else if multi { o = Multi.reader(h, id: id, audio: fresh, now: now) } else if walsh { o = OliviaReader(h, id: id, audio: audio, now: now) } else { o = ToneReader.open(h, id: id, audio: fresh, now: now) }
                guard let o else { continue }
                live.append(o); liveCount += 1; if let r = o.push([]) { reads.append(r) }
            }
            // the reader knows the exact name better than the recogniser
            for i in hits.indices { if let o = live.first(where: { $0.mode != hits[i].mode && ToneReader.plan(hits[i].mode) != nil && $0.band.0 < hits[i].hi && $0.band.1 > hits[i].lo }) { hits[i].mode = o.mode; hits[i].certainty = .verified; hits[i].detail = "testo letto" } else if live.contains(where: { $0.mode == hits[i].mode }), ToneReader.plan(hits[i].mode) != nil { hits[i].certainty = .verified; hits[i].detail = "testo letto" } }
            Multi.settle(&hits, live)
            for i in hits.indices { if live.contains(where: { ($0 as? SitorBReader)?.synced == true && $0.mode == hits[i].mode && $0.band.0 < hits[i].hi && $0.band.1 > hits[i].lo }) { hits[i].certainty = .verified; hits[i].detail = "testo letto" } }
            let dv = live.compactMap { $0 as? FreeDvReader }
            for i in hits.indices { if dv.contains(where: { $0.synced && $0.mode == hits[i].mode }) { hits[i].certainty = .verified; hits[i].detail = "voce decodificata" } }
            if let onVoice, let r = dv.first(where: { $0.synced }) ?? dv.first { let v = r.takeVoice(); if !v.isEmpty, forced?.digital != true { onVoice(v) } }
            // the slow tones of DominoEX, THOR and Throb fool JT9 and JT65, which have no error check
            let slow = live.compactMap { $0 as? ToneReader }.map { ($0.band.0, $0.band.1, $0.end) } + ended + live.filter { Throb.plan($0.mode) != nil }.map { ($0.band.0, $0.band.1, Int.max) }
            reads.removeAll { r in ["JT9", "JT65"].contains(r.mode) && slow.contains { $0.0 < r.freq + 20 && $0.1 > r.freq - 20 && Double($0.2) / FS > r.start + 8 } }
            ended += live.filter { $0.over && (Multi.handles($0.mode) || $0 is FreeDvReader || $0 is SitorBReader) }.map { ($0.band.0, $0.band.1, Int((time * FS).rounded())) }
            ended += live.compactMap { r in (r as? ToneReader).flatMap { $0.over ? ($0.band.0, $0.band.1, $0.end) : nil } }; if ended.count > 20 { ended.removeFirst(ended.count - 20) }
            live.removeAll { $0.over }
        }
        if onImage != nil {
            let at = Int((time * FS).rounded())
            images = sstv.push(new, now: at, history: { self.recent(seconds: 150) }, period: pics.first { $0.mode.hasPrefix("SSTV ") }.map { String($0.mode.dropFirst(5)) }, header: vis)
            images += fax.push(new, now: at, history: { self.recent(seconds: 150) }, lpm: pics.first { $0.mode == "Meteofax" }.flatMap { Int($0.detail.prefix { $0.isNumber }) })
        }
        let vhf = channel.take(now: time); reads += vhf.reads
        // FT8 and JS8 have partly identical synchronisation: at the same place and time the highest score wins
        let flat = slots.flatMap { s in s.1.map { (s.0, $0) } }
        do {
            for (i, f) in flat {
                let m = searches[i].m
                // with weak synchronisation, real JT65 and JT9 declare themselves when their message is read; a WSPR or repeated tones look similar
                if m.name == "JT65" || m.name == "JT9", f.score < m.threshold + 0.06 { continue }
                if flat.contains(where: { $0.0 != i && searches[$0.0].m.sym == m.sym && abs($0.1.f - f.f) < m.width && $0.1.score > f.score }) { continue }
                var h = Hit(mode: m.name, lo: f.f - m.spacing / 2, hi: f.f + m.width - m.spacing / 2, certainty: f.score < m.threshold + 0.06 ? .probable : .verified, score: Double(f.score) + 0.5, detail: f.score < m.threshold + 0.06 ? "sincronismo debole" : "sincronismo riscontrato")
                if m.name == "JT65" { h.lo = f.f + 3 * m.spacing; h.hi = h.lo + 178 }
                h.snr = psd.snr(h.lo, h.hi); slotHit(h)
            }
        }
        for c in coming {
            var h = Hit(mode: "WSPR", lo: c.f - 3, hi: c.f + 3, certainty: .probable, score: Double(c.score) + 0.3, detail: "messaggio in arrivo, si legge quando finisce: dura quasi due minuti"); h.snr = psd.snr(h.lo, h.hi)
            // next to messages already read it adds the station without changing what is known
            slotHit(h)
        }
        // a decoded message is the best proof of the mode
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
        // HF Selcall has the same characters as DSC and IBP beacons are CW: once the content is read, the generic name is withdrawn
        for (generic, h) in [("DSC", selcall.heard), ("CW", ibp.heard)] where time - h.at < 30 {
            hits.removeAll { $0.mode == generic && abs($0.center - h.freq) < 40 }
            signals.removeAll { $0.hit.mode == generic && abs($0.hit.center - h.freq) < 40 && time - $0.first < 60 }
        }
        // once the WWV code is read, the generic "time signal" on the same ticks adds nothing
        if let w = hits.first(where: { $0.mode.hasPrefix("WWV") && $0.mode != "WWVB" }) ?? signals.first(where: { $0.hit.mode.hasPrefix("WWV") && $0.hit.mode != "WWVB" && time - $0.last < 60 })?.hit {
            func same(_ h: Hit) -> Bool { h.mode == "Segnale orario" && (h.overlaps(w) || abs(h.center - w.center - 1000) < 80 || abs(h.center - w.center - 1200) < 80) }
            hits.removeAll(where: same); signals.removeAll { same($0.hit) }
        }
        if let o = hits.first(where: { $0.mode == "FSK a metà" }) { hits.removeAll { $0.mode == "Feld Hell" && abs($0.center - o.center) < 400 } }      // it is the spill-over of the same tone
        // several WSPR stations side by side look like one wide unknown signal
        if signals.contains(where: { $0.hit.mode == "WSPR" && time - $0.last < 130 }) {
            blurred = time; signals.removeAll { $0.hit.certainty == .described && $0.hit.lo > 1340 && $0.hit.hi < 1660 }
        }
        let rivals = hits.filter { $0.certainty >= .probable }
        hits = resolve(hits.filter { h in psd.passes(h.center) || psd.passes(h.lo) || psd.passes(h.hi) })
        if enough {
            // CW: narrow lines not explained by anything else
            for f in narrow(psd) where !explained(f, hits) && !(time - ibp.heard.at < 30 && abs(f - ibp.heard.freq) < 40) { let t = sys_thread_ns(); if let h = Morse.test(x, f, psd) { hits.append(h) }; Prof.add("cw", t) }
            hits += carriers.map { var h = Hit(mode: "Portante fissa", lo: $0 - 8, hi: $0 + 8, certainty: .described, score: 0); h.snr = raw.snr($0 - 8, $0 + 8); return h }
            if !hits.contains(where: { $0.certainty > .described }), psd.passWidth > 1000, !signals.contains(where: { Self.slotted($0.hit.mode) && time - $0.last < 35 }), Voice.present(x) {
                var h = Hit(mode: "Voce", lo: 300, hi: 2700, certainty: .described, score: 0, detail: "parlato in SSB o AM"); h.snr = psd.snr(300, 2700); hits.append(h)
            }
            hits += unknown(psd, hits, x).filter { !(blurred == time && $0.lo > 1340 && $0.hi < 1660) }
        }
        // when a digital channel is being read, what the recogniser makes of its noise means nothing
        if !vhf.modes.isEmpty { hits = vhf.modes.sorted().map { var h = Hit(mode: $0, lo: 300, hi: 3000, certainty: ["Sensore", "TPMS"].contains($0) ? .probable : .verified, score: 3, detail: ["Sensore", "TPMS"].contains($0) ? "letto dal segnale con rtl_433" : ["LoRa", "LoRaWAN", "LoRa APRS", "Meshtastic", "ADS-B"].contains($0) ? "letto dal segnale, controllo degli errori corretto" : "letto dal segnale FM, controllo degli errori corretto"); h.snr = psd.snr(300, 3000); return h } }
        if enough { keep(psd, hits) }
        for h in hits { track(h) }
        tidy()
        for i in signals.indices where time - signals[i].last < 1 && !Self.slotted(signals[i].hit.mode) {
            for r in rivals where r.overlaps(signals[i].hit) { signals[i].rival(r) }
            signals[i].rivals = signals[i].rivals.filter { $0.key != ForcedReader.offer(signals[i].hit.mode) }
        }
        readCw(new); readStanag(new)
        if signals.contains(where: { $0.hit.mode == MilReader.mode && time - $0.last < 1 }) { mil.late(recent(seconds: 40), now: time) }      // preamble already gone
        for m in read where !m.isEmpty { onText?(m) }
        for r in reads.sorted(by: { $0.start < $1.start }) { onRead?(r) }
        for i in images { onImage?(i) }
        for f in found { if let m = air.read(f.bytes, start: f.start, rate: f.rate) { onMessage?(m) } }
        // it is redrawn from the audio memory: this way what arrived before the recognition is there too
        for i in signals.indices where signals[i].hit.mode == "Feld Hell" && time - signals[i].last < 10 {
            let s = signals[i]
            if let g = HellImage.draw(recent(seconds: min(120, time - s.first + 25)), end: time, f: s.hit.center) { signals[i].hell = g }
        }
        signals.removeAll { time - $0.last > ($0.hit.certainty == .described ? 30 : 900) }
    }

    /// Content of STANAG 4285 and 4529. It does not go through `Qso`: it is not amateur traffic and must not end up among the callsigns.
    private func readStanag(_ new: [Float]) {
        if let r = stanag {
            r.push(new)
            if r.over || !signals.contains(where: { $0.id == r.id && time - $0.last < 60 }) { stanag = nil }
        }
        if stanag == nil, let s = signals.first(where: { StanagReader.modes.contains($0.hit.mode) && time - $0.last < 1 }) {
            let t = stanagTries[s.id] ?? (0, -100)
            if time - t.at > 9 {
                stanag = StanagReader(id: s.id, audio: recent(seconds: 40), slow: s.hit.mode == StanagReader.modes[1]); stanagTries[s.id] = (t.n + 1, time)
            }
        }
        for i in signals.indices where StanagReader.modes.contains(signals[i].hit.mode) {
            if let r = stanag, r.id == signals[i].id { signals[i].hit.detail = r.detail; if !r.text.isEmpty { signals[i].show(r.text) } }
            else if (stanagTries[signals[i].id]?.n ?? 0) >= 2 { signals[i].hit.detail = "trama riconosciuta, ma il sincronismo non si riconosce" }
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

    /// Among overlapping hypotheses the most certain one stays.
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

    /// Areas described without a name: neither carriers nor voice, which may lie under or over other signals.
    private static func vague(_ h: Hit) -> Bool { h.certainty == .described && h.mode != "Portante fissa" && h.mode != "Voce" }
    /// The place of a signal, and what goes on beyond it: an SSTV picture outside its tones, the ticks of a time station, 5 ms long and so 400 Hz wide, and Packet 300, short and placed only roughly when it fades.
    private static func spread(_ h: Hit) -> (lo: Double, hi: Double) { let m = h.mode.hasPrefix("SSTV") || h.mode == "Packet 300" ? 100.0 : h.mode == "Segnale orario" || h.mode.hasPrefix("WWV") ? 150 : 0; return (h.lo - m, h.hi + m) }
    /// Where the signals with a name are: those of this window and those on the list that are still active though not recognised again, every station of the slotted modes.
    private func named(_ hits: [Hit]) -> [(lo: Double, hi: Double)] {
        var o = hits.filter { $0.certainty > .described }.map(Self.spread)
        for s in signals where s.hit.certainty > .described && Self.isActive(s, at: time) { if Self.slotted(s.hit.mode) { let w = s.hit.hi - s.hit.lo; o += s.others.map { ($0, $0 + w) } } else { o.append(Self.spread(s.hit)) } }
        return o
    }
    /// An area without a name never lies over a signal that has one, nor over another such area: what was shown before the name was found is withdrawn.
    private func tidy() {
        let known = named([]); func over(_ h: Hit, _ lo: Double, _ hi: Double) -> Bool { let w = min(h.hi, hi) - max(h.lo, lo); return w > 20 || w > 0.3 * min(h.hi - h.lo, hi - lo) }
        signals.removeAll { s in Self.vague(s.hit) && time - s.last < 12 && known.contains { over(s.hit, $0.lo, $0.hi) } }
        let areas = signals.filter { Self.vague($0.hit) && Self.isActive($0, at: time) }
        signals.removeAll { s in Self.vague(s.hit) && time - s.last < 12 && areas.contains { $0.id != s.id && over(s.hit, $0.hit.lo, $0.hit.hi) && ($0.last, $0.id) > (s.last, s.id) } }
    }

    /// Stretches of the spectrum well above the noise, joined over short gaps; not across what is `taken`.
    private func risen(_ p: Psd, _ taken: [Bool] = []) -> [(a: Int, b: Int)] {
        var out: [(a: Int, b: Int)] = [], a = -1, gap = 0; let hi = p.bin(3250)
        func close(_ b: Int) { if a >= 0 { out.append((a, b)) }; a = -1 }
        for k in p.bin(250)..<hi {
            let s = (p.p[k - 1] + p.p[k] + p.p[k + 1]) / 3
            if !taken.isEmpty, taken[k] { close(k - gap); gap = 0 }
            else if p.pass[k], s > 3.2 * p.floor[k] { if a < 0 { a = k }; gap = 0 }
            else if a >= 0 { gap += 1; if gap > 12 { close(k - gap) } }
        }
        close(hi); return out
    }
    /// A signal with a name that this window did not recognise (fading, a pause between words) goes on being active as long as something still comes out of the noise in its place.
    private func keep(_ p: Psd, _ hits: [Hit]) {
        for (a, b) in risen(p) where b > a {
            let h = Hit(mode: "", lo: Double(a - 1) * p.hz, hi: Double(b + 1) * p.hz, certainty: .described, score: 0)
            if hits.contains(where: { $0.certainty > .described && $0.overlaps(h) }) { continue }
            for i in signals.indices where signals[i].hit.certainty > .described && !Self.slotted(signals[i].hit.mode) && time - signals[i].last < 12 && signals[i].hit.overlaps(h) { signals[i].last = time }
        }
    }

    /// What emerges from the noise and nobody recognised: it is described and nothing more. The signals with a name are first taken out of the spectrum, with a little beside them.
    private func unknown(_ p: Psd, _ hits: [Hit], _ x: [Float]) -> [Hit] {
        var out: [Hit] = []
        var taken = [Bool](repeating: false, count: p.p.count)
        let bands = named(hits)
        for (f0, f1) in bands { let m = max(12, 0.1 * (f1 - f0)); for k in taken.indices where Double(k) * p.hz > f0 - m && Double(k) * p.hz < f1 + m { taken[k] = true } }
        /// Beside a signal with a name (as near as two pieces of one area may be) its own edges remain: narrow pieces, or skirts that fall going away from it. Another signal does not.
        func skirt(_ from: Int, _ to: Int) -> Bool {
            let left = (max(0, from - 12)..<from).contains { taken[$0] }, right = (to..<min(taken.count, to + 12)).contains { taken[$0] }; guard left || right else { return false }
            guard Double(to - from) * p.hz > 45 else { return true }
            let mid = (from + to) / 2, l = p.p[from..<mid].reduce(0, +) / Float(mid - from), r = p.p[mid..<to].reduce(0, +) / Float(to - mid)
            return left && r < 0.5 * l || right && l < 0.5 * r
        }
        /// The side lobes of a keyed signal are the same on both sides of it and far below it: a piece that has its like at the same distance on the other side is one of them.
        func mirrored(_ from: Int, _ to: Int) -> Bool {
            func mean(_ a: Int, _ b: Int) -> Float { var s: Float = 0; for k in a..<b { s += max(0, p.p[k] - p.floor[k]) }; return s / Float(b - a) }
            let own = mean(from, to)
            /// The place of a signal is known within some hertz: the best of a few shifts.
            func best(_ a: Int, _ b: Int) -> Float { (-3...3).map { d in a + d > 0 && b + d < p.p.count ? mean(a + d, b + d) : 0 }.max()! }
            return bands.contains { f0, f1 in
                let a = p.bin(f0), b = max(a + 1, p.bin(f1)), m = Int(max(40, f1 - f0) / p.hz); guard from < b + m, to > a - m, own < 0.1 * mean(a, b) else { return false }
                let lo = a + b - to, hi = a + b - from; guard lo > 0, hi < p.p.count else { return false }
                // another signal with a name is on the other side: nothing proves that this is a lobe (a second name for the same signal is not another one)
                if bands.contains(where: { g0, g1 in let m = max(12, 0.1 * (g1 - g0)); return (g1 < f0 || g0 > f1) && p.bin(g0 - m) < hi && p.bin(g1 + m) > lo }) { return false }
                // the radio's filter hides the other side: nothing proves that it is another signal, unless it is further away and too wide for a lobe
                if !p.pass[lo] || !p.pass[hi] || Double(lo) * p.hz < 300 { let near = Double(to - from) * p.hz < 45 ? m : Int(max(40, 0.15 * (f1 - f0)) / p.hz); return from < b + near && to > a - near }
                // the far half by itself too: near the signal there is always something on the other side
                let mid = (from + to) / 2, far = from + to > a + b ? (mid, to) : (from, max(from + 1, mid))
                return best(lo, hi) > 0.15 * own && best(a + b - far.1, a + b - far.0) > 0.15 * mean(far.0, far.1)
            }
        }
        /// Where the radio's filter hides the other side of a named signal, its edges may reach an unknown one without a gap: they fall going away from it, by 3 dB at least, while the other signal rises 6 dB over all of them. The piece is then cut where, beyond the lowest point between the two, it rises over the edges, and the far part is looked at again.
        func peel(_ a: Int, _ b: Int) -> (Int, Int)? {
            func s(_ k: Int) -> Float { (p.p[k - 1] + p.p[k] + p.p[k + 1]) / 3 }
            let mid = Double(a + b) / 2 * p.hz
            guard let near = bands.min(by: { abs(($0.lo + $0.hi) / 2 - mid) < abs(($1.lo + $1.hi) / 2 - mid) }) else { return nil }
            let right = mid > (near.lo + near.hi) / 2, k = right ? Array(a..<b) : Array((a..<b).reversed())
            // a piece that ends against another signal with a name holds its edges: what rises there is that signal, not an unknown one
            guard !(right ? (b..<min(taken.count, b + 12)) : (max(0, a - 12)..<a)).contains(where: { taken[$0] }) else { return nil }
            guard let top = k.indices.max(by: { s(k[$0]) < s(k[$1]) }), top > 1, let low = (1..<top).min(by: { s(k[$0]) < s(k[$1]) }) else { return nil }
            // only where the radio's filter hides the other side of the strongest part: elsewhere `mirrored` has something to compare with
            let m = p.bin(near.lo) + p.bin(near.hi) - k[top]; guard m <= 0 || m >= p.p.count || !p.pass[m] || Double(m) * p.hz < 300 else { return nil }
            let edge = k[0..<low].map(s).max()!; guard edge * 4 < s(k[top]), s(k[low]) * 2 < edge, let from = (low..<top).first(where: { s(k[$0]) > edge }) else { return nil }
            return right ? (k[from], b) : (a, k[from] + 1)
        }
        func describe(_ a: Int, _ b: Int) {
            var a = a, b = b
            var cut = false      // what rose over the edges is no skirt falling away
            while !cut && skirt(a, b) || mirrored(a, b) { guard let (c, d) = peel(a, b) else { return }; a = c; b = d; cut = true }
            let f0 = Double(a) * p.hz, f1 = Double(b) * p.hz
            guard f1 - f0 >= p.hz else { return }
            var h = Hit(mode: "", lo: f0 - p.hz, hi: f1 + p.hz, certainty: .described, score: 0)
            if hits.contains(where: { $0.overlaps(h) }) || explained(h.center, []) { return }
            h.snr = p.snr(f0, f1)
            let bw = f1 - f0
            // narrow CW filter: the noise filling the passband is not a signal
            if p.passWidth < 700, bw > 0.35 * p.passWidth { return }
            let L = Int(FS / max(40, min(bw, 400)))
            let e = baseband(x, h.center, [Float](repeating: 1 / Float(L), count: L), step: 80).map { $0.mag }
            let m = e.mean, cv = Double((e.map { ($0 - m) * ($0 - m) }.mean).squareRoot() / max(m, 1e-12))
            if bw < 14 { h.mode = cv < 0.35 ? "Portante fissa" : "Tono intermittente" }
            else {
                h.mode = bw > 350 && cv > 0.62 ? "Voce o altro non digitale" : "Segnale sconosciuto"
                h.detail = "larghezza circa \(Int((bw / 10).rounded()) * 10) Hz"
                if let (c, g) = Odd.wandering(p, f0, f1) {
                    h.mode = "Disturbo"; h.lo = c - 2 * g; h.hi = c + 2 * g
                    h.detail = "striscia di rumore instabile, probabile alimentatore o inverter vicino al ricevitore: nessun contenuto"
                }
            }
            out.append(h)
        }
        for (a, b) in risen(p, taken) { describe(a, b) }
        return Array(out.sorted { $0.snr > $1.snr }.prefix(4))
    }

    /// Many stations of the same slotted mode, active now.
    private func crowds() -> [Signal] { signals.filter { Self.slotted($0.hit.mode) && $0.others.count >= Self.crowd && time - $0.last < 20 } }
    private var blurred = -1.0
    private static let crowd = 8, clear = 0.55
    private func covers(_ a: Signal, _ h: Hit) -> Bool { h.hi > a.others.first! && h.lo < a.others.last! + a.hit.hi - a.hit.lo }
    private func underCrowd(_ h: Hit) -> Bool { crowds().contains { covers($0, h) } }
    /// When a crowd is discovered, the weak names that came out under it shortly before are withdrawn.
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
            let best = h.certainty > o.certainty ? h : o        // the certainty reached is not lost
            signals[i].hit.certainty = best.certainty; signals[i].hit.detail = h.score == 2 ? h.detail : best.detail
        } else {
            var s = Signal(id: nextID, hit: h, first: time, last: time); s.others = [h.lo]
            nextID += 1; signals.append(s); onNew?(s)
        }
    }

    private var doubts: [(mode: String, f: Double, at: Double)] = []
    private func track(_ h: Hit) {
        let now = time
        // voice takes the whole band: its pieces are not separate signals
        if h.mode == "Voce" { signals.removeAll { $0.hit.certainty == .described && $0.hit.mode != "Voce" && $0.hit.mode != "Portante fissa" } }
        else if h.certainty == .described, h.mode != "Portante fissa", signals.contains(where: { $0.hit.mode == "Voce" && now - $0.last < 12 }) { return }
        // the dots of drawn letters look like CW: near a Feld Hell that CW which has just come out is withdrawn
        if h.mode == "Feld Hell" { signals.removeAll { $0.hit.mode == "CW" && abs($0.hit.center - h.center) < 200 && now - $0.first < 20 } }
        if h.mode == "CW", signals.contains(where: { $0.hit.mode == "Feld Hell" && now - $0.last < 12 && abs($0.hit.center - h.center) < 200 }) { return }
        // these are imitated by chance in a single window: before naming them we wait for the next one to confirm
        if h.certainty == .probable, h.mode == "Slot machine" || h.mode == "MFSK8" || h.mode.hasPrefix("SSTV") || h.mode == "Feld Hell" && h.snr < 3, !signals.contains(where: { $0.hit.mode == h.mode && now - $0.last < 60 && $0.hit.overlaps(h) }) {
            doubts.removeAll { now - $0.at > 6 }
            guard doubts.contains(where: { $0.mode == h.mode && abs($0.f - h.center) < 40 && $0.at < now }) else { doubts.append((h.mode, h.center, now)); return }
        }
        let near = signals.indices.filter { now - signals[$0].last < 12 && !Self.slotted(signals[$0].hit.mode) && signals[$0].hit.overlaps(h) }
        // after a pause (between one over and the next) the same mode in the same place is the same signal
        let back = h.certainty == .verified ? signals.indices.first { signals[$0].hit.mode == h.mode && signals[$0].hit.certainty == .verified && now - signals[$0].last < 90 && abs(signals[$0].hit.center - h.center) < 15 } : nil
        if let i = near.first(where: { signals[$0].hit.mode == h.mode }) ?? back ?? near.max(by: { signals[$0].hit.certainty < signals[$1].hit.certainty }) {
            let o = signals[i].hit
            if o.mode == h.mode {
                signals[i].hit = h; if h.text.isEmpty { signals[i].hit.text = o.text }
                if h.reference == nil { signals[i].hit.reference = o.reference }      // a window where the pilots are too weak takes nothing away
                if o.certainty > h.certainty { signals[i].hit.certainty = o.certainty; signals[i].hit.detail = o.detail }
                signals[i].last = now; signals[i].seen += 1; signals[i].read(h.text)
                return
            }
            // a certain name is not ousted by a vaguer one while the signal continues
            if o.certainty > h.certainty { signals[i].last = now; return }
            if h.certainty == .described { signals[i].hit = h; signals[i].last = now; signals[i].seen += 1; return }
        }
        // verified: at once. The others must repeat in two analyses in a row
        pendingHits.removeAll { now - $0.1 > Self.period * 1.6 }
        // under a crowd of FT8 and similar, coincidences are frequent: four are needed
        let times = (pendingHits.filter { $0.0.mode == h.mode && $0.0.overlaps(h) && $0.1 < now }.map(\.2).max() ?? 0) + 1
        if times < (underCrowd(h) ? 4 : h.certainty < .verified || h.mode == "CW" ? 2 : 1) { pendingHits.append((h, now, times)); return }
        let before = h.certainty > .described ? signals.filter { $0.hit.certainty < h.certainty && $0.hit.overlaps(h) && now - $0.last < 12 && !Self.slotted($0.hit.mode) } : []
        if h.certainty > .described { signals.removeAll { ($0.hit.certainty < h.certainty || ($0.hit.mode == "CW" && h.mode != "CW" && h.certainty == .verified)) && $0.hit.overlaps(h) && now - $0.last < 12 && !Self.slotted($0.hit.mode) } }
        var s = Signal(id: nextID, hit: h, first: now, last: now); s.read(h.text)
        for o in before { s.rivals.merge(o.rivals, uniquingKeysWith: +); s.rival(o.hit) }
        nextID += 1; signals.append(s); onNew?(s)
    }
    public static func isActive(_ s: Signal, at t: Double) -> Bool { t - s.last < (s.hit.mode == "WSPR" ? 125 : slotted(s.hit.mode) ? 20 : 6) }
}

/// Computing time per part (only for the test bench).
enum Prof {
    nonisolated(unsafe) static var on = false
    nonisolated(unsafe) static var t: [String: Double] = [:]
    static let l = NSLock()
    static func add(_ k: String, _ t0: UInt64) { guard on else { return }; let d = Double(sys_thread_ns() - t0) / 1e9; l.lock(); t[k, default: 0] += d; l.unlock() }
}
