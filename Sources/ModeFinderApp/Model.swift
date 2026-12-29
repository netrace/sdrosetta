import SwiftUI
import Combine
import AVFoundation
import ModeCore

/// Levels: they change twelve times a second, so they stand alone and do not redraw the rest.
final class Meter: ObservableObject {
    @Published var level = -120.0
    @Published var smeter = -127.0
}

final class Model: ObservableObject {
    struct Device: Identifiable, Hashable { var id: String; var name: String }

    @Published var devices: [Device] = []
    @Published var deviceID: String { didSet {
        guard deviceID != oldValue else { return }
        if !settling { save(deviceID, "device"); wanted = deviceID; awaited = false }
        if onKiwi, !kiwiReady { if listening { stop() }; DispatchQueue.main.async { self.kiwi.open = true } } else if listening { listen() }
    } }
    static let kiwiID = "kiwisdr"
    private var wanted: String?              // input chosen by the user: it may be missing now and come back
    private var settling = false             // `deviceID` is changing by itself: the user's choice stays saved
    private var awaited = false              // at launch the wanted input was missing: listening starts when it appears
    var onKiwi: Bool { deviceID == Self.kiwiID }
    let kiwi = KiwiModel()
    @Published private(set) var tuned: KiwiTune?          // tuning in use: that of the KiwiSDR, or of the radio if the user typed it
    @Published private(set) var linked = false
    @Published var monitorOn: Bool { didSet { save(monitorOn, "monitor"); let v = monitorOn; intake.async { self.monitoring = v; if !v { self.monitor.stop() } } } }
    /// The same for the sound card and for files. Apart, because there the sound is often already in the room.
    @Published var playOn: Bool { didSet { save(playOn, "playInput"); let v = playOn; intake.async { self.playing = v; if !v { self.monitor.stop() } } } }
    /// The switch for what is being listened to now.
    var soundOn: Bool { get { onKiwi && fileName == nil ? monitorOn : playOn } set { if onKiwi && fileName == nil { monitorOn = newValue } else { playOn = newValue } } }
    /// Stretch of band sent to the speakers; nil: everything.
    struct Ear: Equatable { var lo: Double, hi: Double, kind = BandLens.Kind.plain }
    @Published private(set) var ear: Ear?
    private var chosen: (id: Int, spot: Double?)?, bandFirst = false, earAll = false      // the last thing touched is what is heard
    /// FreeDV voice from the speakers. Off by default: with the sound card it could feed back into the input.
    @Published var digitalOn: Bool { didSet { save(digitalOn, "digitalVoice"); let v = digitalOn; intake.async { self.digital = v; if !v { self.voice.stop(); self.voiceUntil = .distantPast } } } }
    @Published var volume: Double { didSet { save(volume, "volume"); let v = Float(volume); intake.async { self.monitor.volume = v; self.voice.volume = v } } }
    @Published var channel: ChannelChoice { didSet { save(channel.rawValue, "channel"); let c = channel; intake.async { self.source.channel = c } } }
    @Published var showUnknown: Bool { didSet { save(showUnknown, "showUnknown") } }
    @Published var saveClips: Bool { didSet { save(saveClips, "saveClips"); let v = saveClips; queue.async { self.clipsOn = v } } }
    @Published var renaming: Signal?
    @Published var newName = ""
    @Published private(set) var clipInfo = ""
    @Published private(set) var clipProblem: String?
    @Published private(set) var names: [Int: String] = [:]      // names given by the user to the listed signals
    @Published private(set) var listening = false
    @Published private(set) var fileName: String?
    @Published private(set) var signals: [Signal] = []
    @Published private(set) var time = 0.0
    @Published private(set) var passband = 0.0
    @Published var message: String?
    private(set) var spokenTotal = 0
    @Published private(set) var spoken: [Spoken] = []            // voice transcription
    @Published private(set) var speechLanguages: [String] = []   // languages already on the Mac
    @Published var speech: String { didSet { save(speech, "speech"); setSpeech() } }   // "auto", "off" or a language
    struct Spoken: Identifiable { var id: Int; var when: String; var line: SpokenLine; var text: String }
    let book = StationBook(folder: Model.clipFolder.deletingLastPathComponent())
    let air = AirBook()
    let ft = FtBook(), dial = DialModel(), cat = CatModel(), spots = SpotLink()
    private var counted: Set<Int> = []       // readings already counted in the callsign list
    let texts = TextBook(), images = ImageBook(), meter = Meter()
    let waterfall = Waterfall(), band = BandModel()

    // Two queues. `intake` receives the audio and does only short work: monitoring, level, waterfall.
    // `queue` recognises and decodes: an analysis can last a second and must stop neither the sound nor the drawing.
    private let intake = DispatchQueue(label: "mode.finder.audio", qos: .userInteractive)
    private let queue = DispatchQueue(label: "mode.finder", qos: .userInitiated)
    /// Work for `queue`, in order with the audio already arrived.
    private func later(_ f: @escaping () -> Void) { intake.async { self.queue.async(execute: f) } }
    // on `intake`
    private var fall: SpectrumFeed?, rows: [([Float], Float)] = [], peak: Float = 0, generation = 0, measured = 0.0
    private let recorder = Recorder()
    // on `queue`
    private var heardAt = Date()               // when the audio under examination arrived
    private let source: AudioSource
    private let radios: [KiwiTune.Kind: NetRadio], open: OpenWebSource, monitor = Monitor()
    private var monitoring = false, playing = false, aimed: Ear?, lens: BandLens?       // on `intake`
    private let bandWriter = SpeechWriter(); private var bandFed = 0, bandShift = 0.0    // voice of the hand-picked band
    var voicePlayed: Double { Double(voice.played) / 8000 }
    private let voice = Monitor(), digitalWriter = SpeechWriter()     // digital voice: listening and transcription
    private var digital = false, voiceUntil = Date.distantPast, spokenNow: [Float]? = nil, fed = 0, quiet = 0.0, digitalShift = 0.0
    private var fm = false
    private var filter = 0.0                     // width chosen on the KiwiSDR; 0 = not known
    private var kiwiReady: Bool { kiwi.tune.base != nil }
    private var detector: ModeDetector?, rate = 0.0
    private var clipsOn = true, live = false
    private let writer = SpeechWriter()
    private var began = Date(), spokenID = 0
    private var signalMark: [String] = []
    private var hfdl = HfdlLog()             // carries over from one listening session to the next
    @Published var recording: Date?          // since when recording has been on
    @Published var recorded: URL?            // last successful recording
    static let recordFolder = clipFolder.deletingLastPathComponent().appendingPathComponent("Registrazioni")
    private let clips = ClipStore(folder: Model.clipFolder)
    static let clipFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent((Bundle.main.bundleIdentifier == "local.modefinder" ? "Mode Finder" : "Mode Finder Prova/" + (Bundle.main.bundleIdentifier ?? "senza nome")) + "/Spezzoni")
    private var waiting = false              // only on the main thread
    private var timer: Timer?, activity: NSObjectProtocol?, watch: AnyCancellable?, bandWatch: AnyCancellable?

    init() {
        let d = UserDefaults.standard
        wanted = d.string(forKey: "device"); deviceID = wanted ?? AVCaptureDevice.default(for: .audio)?.uniqueID ?? ""
        channel = ChannelChoice(rawValue: d.string(forKey: "channel") ?? "") ?? .mix
        showUnknown = d.object(forKey: "showUnknown") as? Bool ?? true
        saveClips = d.object(forKey: "saveClips") as? Bool ?? true
        monitorOn = d.bool(forKey: "monitor"); playOn = d.bool(forKey: "playInput"); volume = d.object(forKey: "volume") as? Double ?? 0.5
        speech = d.string(forKey: "speech") ?? "auto"
        source = AudioSource(queue: intake); let o = OpenWebSource(queue: intake), page = PageRadio(queue: intake), stick = StickSource(queue: intake); open = o; radios = [.kiwi: KiwiSource(queue: intake), .open: o, .web: page, .stick: stick]
        digitalOn = d.bool(forKey: "digitalVoice")
        monitoring = monitorOn; playing = playOn; digital = digitalOn; monitor.volume = Float(volume); voice.volume = Float(volume)
        clipsOn = saveClips
        watch = Prefs.shared.$clipsMax.sink { [weak self] v in self?.queue.async { self?.clips.maxBytes = v * 1_000_000 } }
        source.channel = channel
        source.onSamples = { [weak self] x, r in self?.arrived(x, r); self?.sound(x, r, kiwi: false) }
        for (k, r) in radios {
            r.onSamples = { [weak self] x, r in
                guard let self else { return }
                self.arrived(x, r); self.sound(x, r, kiwi: true)
            }
            r.onState = { [weak self] s in DispatchQueue.main.async { if self?.kiwi.tune.kind == k { self?.radioState(s) } } }
        }
        open.onBand = { [weak self] b in DispatchQueue.main.async { self?.kiwi.band = b } }
        // tuning decided by the receiver or on its page: only what is written changes, the radio is already there
        open.onTune = { [weak self] t in DispatchQueue.main.async { self?.follow(t) } }
        page.onTune = { [weak self] t in self?.follow(t) }
        page.onClosed = { [weak self] in self?.stop() }
        o.onRaw = { [weak self] i, q in guard let self else { return }; self.queue.async { self.detector?.processRaw(i, q) } }
        stick.onRaw = o.onRaw; stick.onCalls = { [weak self] c in guard let self else { return }; self.queue.async { self.detector?.note(c) } }; o.onCalls = stick.onCalls
        stick.onImage = { [weak self] m in guard let self else { return }; self.queue.async { self.detector?.note(m) } }
        kiwi.pickBand = { [weak self] id in self?.intake.async { self?.open.choose(id) } }
        // from the reconstructed voice the text is taken but not the callsigns: the good one arrives in writing, with its own check
        digitalWriter.onLine = { [weak self] l in
            guard let self else { return }
            self.queue.async { let t = self.stamp(l.start + self.digitalShift); DispatchQueue.main.async { self.note(t, l, l.text) } }
        }
        // the band was imposed by hand: what is said there is shown, never logged
        bandWriter.most = 10
        bandWriter.onLine = { [weak self] l in
            guard let self else { return }
            self.queue.async { let t = self.stamp(l.start + self.bandShift); DispatchQueue.main.async { self.band.said(l.text); if !self.hearingVoice { self.note(t, l, l.text) } } }
        }
        writer.onLine = { [weak self] l in
            guard let self else { return }
            self.queue.async {
                let at = self.began.addingTimeInterval(l.start), live = self.live, t = self.stamp(l.start)
                DispatchQueue.main.async {
                    self.note(t, l, l.text)
                    guard live else { return }      // from a file the true time is not known
                    let m = self.tuned?.mode
                    for (c, n) in l.calls { self.book.hear(c, mode: m == .am ? "AM" : m == .fm ? "FM" : "SSB", submode: m == .lsb ? "LSB" : m == .usb ? "USB" : nil, kHz: self.tuned?.kHz, at: at, times: n) }
                }
            }
        }
        Task { [weak self] in let l = await SpeechWriter.installed(); await MainActor.run { self?.speechLanguages = l; self?.setSpeech() } }
        queue.async { let c = self.clipText; DispatchQueue.main.async { self.clipInfo = c } }
        band.start = { [weak self] id, m, lo, hi in self?.queue.async { self?.bandWriter.finish(); self?.detector?.force(id: id, mode: m, lo: lo, hi: hi) } }
        band.stop = { [weak self] in self?.queue.async { self?.bandWriter.finish(); self?.detector?.unforce() } }
        bandWatch = band.$band.combineLatest(band.$mode).sink { [weak self] b, m in self?.bandMoved(b, m) }
        kiwi.watchSticks()
        kiwi.changed = { [weak self] t, old in self?.retune(t, old) }
        dial.changed = { [weak self] t in
            guard let self, self.listening, !self.onKiwi else { return }
            // what was read before belonged to another frequency
            if self.tuned != nil { self.reset() }
            self.tuned = t
        }
        cat.heard = { [weak self] r in
            guard let self else { return }
            dial.send = r == nil ? nil : { [weak self] k, m in self?.cat.tune(k, m) }
            dial.follow(r)
        }
        cat.start()
        refreshDevices(); settle()
        for n in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.devicesChanged() }
        }
        NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: nil, queue: .main) { [weak self] n in
            self?.message = (n.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription ?? tr(.audioError)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 12, repeats: true) { [weak self] _ in self?.refresh() }
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--file"), i + 1 < a.count { play(URL(fileURLWithPath: a[i + 1])) }
        else if !onKiwi, wanted != nil, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
            if deviceID == wanted { listen() } else { awaited = true }      // e.g. Loopback, which starts after us: no listening to another input unasked
        }
    }
    private static let utc: DateFormatter = { let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm:ss'z'"; return f }()
    private static let dtg: DateFormatter = { let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "ddHHmm'Z' MMM yy"; return f }()
    func clearAir() { air.clear(); queue.async { self.hfdl = HfdlLog(); self.hfdl.base = self.began.timeIntervalSinceReferenceDate; self.detector?.air = self.hfdl } }
    private func stamp(_ s: Double) -> String { Self.stamp(s, live, began) }
    private static func stamp(_ s: Double, _ live: Bool, _ began: Date) -> String { live ? Self.utc.string(from: began.addingTimeInterval(s)) : String(format: "%d:%02d", Int(max(0, s)) / 60, Int(max(0, s)) % 60) }
    private func note(_ when: String, _ line: SpokenLine, _ text: String) {
        spokenID += 1; spokenTotal += 1; spoken.append(Spoken(id: spokenID, when: when, line: line, text: text)); if spoken.count > 500 { spoken.removeFirst() }
    }
    /// Callsigns read in modes with text, such as CW: whoever transmits counts.
    private func collect(_ s: [Signal], _ now: Double) {
        guard listening else { return }
        for g in s where g.hit.certainty > .described {
            guard let c = g.qso.from else { continue }
            let n = g.log.uppercased().split { !$0.isLetter && !$0.isNumber && $0 != "/" }.filter { $0 == c }.count
            guard n > 0 else { continue }
            let m = g.hit.mode, psk = m.hasPrefix("PSK")
            book.hear(c, mode: psk ? "PSK" : m.hasPrefix("RTTY") ? "RTTY" : m, submode: psk ? m : nil, kHz: tuned?.radio(g.hit.center), at: Date(), times: n, total: true)
            if g.hit.certainty == .verified { spots.hear(c, mode: m.hasPrefix("RTTY") ? "RTTY" : m, kHz: tuned?.radio(g.hit.center), snr: g.hit.snr, at: Date().addingTimeInterval(g.last - now), times: n, remote: onKiwi) }
        }
    }
    private func setSpeech() {
        let auto = speechLanguages.filter { $0 == "it_IT" || $0 == "en_GB" }
        let l = speech == "off" ? [] : speech != "auto" && speechLanguages.contains(speech) ? [speech] : auto
        band.mute = l.isEmpty
        queue.async { self.writer.locales = l; self.bandWriter.locales = l; self.digitalWriter.locales = l }
    }
    var hearingVoice: Bool { signals.contains { $0.hit.mode == "Voce" && isActive($0) } }
    var spokenText: String { spoken.map { "\($0.when) \($0.text)" }.joined(separator: "\n") }
    private func save(_ v: Any, _ k: String) { UserDefaults.standard.set(v, forKey: k) }

    var active: Bool { listening || fileName != nil }
    var visible: [Signal] {
        signals.filter { showUnknown || $0.hit.certainty > .described }
            .sorted { (isActive($0) ? 1 : 0, $0.hit.certainty.rawValue, $0.last, -$0.hit.lo) > (isActive($1) ? 1 : 0, $1.hit.certainty.rawValue, $1.last, -$1.hit.lo) }
    }
    func isActive(_ s: Signal) -> Bool { active && ModeDetector.isActive(s, at: time) }

    func refreshDevices() { devices = AudioSource.devices().map { Device(id: $0.uniqueID, name: $0.localizedName) } }
    /// Always leaves an input selected: the wanted one if present, otherwise the system's, otherwise the first.
    private func settle() {
        guard !onKiwi, !listening else { return }
        let id = [wanted, deviceID, AVCaptureDevice.default(for: .audio)?.uniqueID].compactMap { $0 }.first { w in devices.contains { $0.id == w } } ?? devices.first?.id ?? ""
        if id != deviceID { settling = true; deviceID = id; settling = false }
    }
    private func devicesChanged() {
        let had = devices.contains { $0.id == deviceID }
        refreshDevices()
        let has = devices.contains { $0.id == deviceID }
        if !listening {
            settle()
            if awaited, fileName == nil, !onKiwi, deviceID == wanted { awaited = false; listen() }
            return
        }
        guard !onKiwi, had != has else { return }
        if has { message = nil; listen() } else { message = tr(.inputLost) }
    }

    func toggle() { active ? stop() : listen() }
    func listen() {
        awaited = false
        if onKiwi { beginKiwi(); return }
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { ok ? self.begin() : self.denied() } }
    }
    private func denied() {
        listening = false
        message = tr(.audioDenied)
    }
    private func beginKiwi() {
        cancelFile(); source.stop()
        guard kiwiReady else { kiwi.open = true; message = tr(.pickKiwi); return }
        kiwi.commitFreq(); reset(); message = nil; listening = true; linked = false
        let t = kiwi.tune; tuned = t
        later { self.live = true; self.clips.source = Self.origin(t); self.filter = Self.width(t); self.fm = t.mode == .fm; self.detector?.fm = self.fm }; startRadio(t, adopt: kiwi.fresh); kiwi.fresh = false
        keepAwake()
    }
    private static func width(_ t: KiwiTune) -> Double { t.kind == .web ? 0 : t.mode == .cw ? 800 : t.mode == .usb || t.mode == .lsb ? t.hi - t.lo : 0 }
    /// Only the chosen kind of receiver stays connected.
    private func startRadio(_ t: KiwiTune, adopt: Bool) {
        kiwi.band = nil
        intake.async {
            for (k, r) in self.radios where k != t.kind { r.stop() }
            if t.kind == .open { self.open.start(t, adopt: adopt) } else { self.radios[t.kind]?.start(t) }
        }
    }
    private func follow(_ t: KiwiTune) {
        guard listening, onKiwi, t.url == kiwi.tune.url else { return }
        kiwi.follow(t); tuned = t; reset(); later { self.clips.source = Self.origin(t); self.filter = Self.width(t); self.fm = t.mode == .fm; self.detector?.fm = self.fm }
    }
    private static func origin(_ t: KiwiTune) -> String { "\(t.kind.rawValue) \(t.name), \(t.label)" }
    private func retune(_ t: KiwiTune, _ old: KiwiTune) {
        guard listening, onKiwi else { return }
        if t.base == nil { return }
        tuned = t
        // another frequency, other signals; a different filter instead does not change what is being received
        if t.url != old.url || t.kHz != old.kHz || t.mode != old.mode { reset() }
        later { self.clips.source = Self.origin(t); self.filter = Self.width(t); self.fm = t.mode == .fm; self.detector?.fm = self.fm }; 
        if t.url != old.url || t.kind != old.kind { linked = false; startRadio(t, adopt: kiwi.fresh); kiwi.fresh = false } else { intake.async { self.radios[t.kind]?.retune(t) } }
    }
    private func radioState(_ s: KiwiSource.State) {
        guard onKiwi else { return }
        linked = s == .on
        switch s {
        case .on: message = nil
        case .waiting(let m): message = m; if kiwi.tune.kind == .open, kiwi.band != nil { kiwi.open = true }
        case .failed(let m): stop(); message = m
        default: break
        }
    }
    private func keepAwake() {
        if activity == nil { activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: tr(.listening)) }
    }
    private func begin() {
        cancelFile(); tuned = dial.tune; later { self.live = true; self.clips.source = nil; self.filter = 0; self.fm = false }; intake.async { self.stopRadio() }
        guard let dev = AVCaptureDevice(uniqueID: deviceID) else { message = tr(.pickInput); return }
        if wanted == nil { wanted = deviceID; save(deviceID, "device") }
        reset()
        do { try source.start(dev); listening = true; message = nil } catch { listening = false; message = error.localizedDescription }
        keepAwake()
    }
    private func stopRadio() { for r in radios.values { r.stop() }; monitor.stop(); voice.stop() }
    func stop() {
        endRecording()
        source.stop(); intake.async { self.stopRadio() }; later { self.writer.finish(); self.digitalWriter.finish(); self.bandWriter.finish() }; linked = false; cancelFile(); listening = false; meter.level = -120; settle()
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
    }
    func reset() { endRecording(); band.forget(); intake.async { self.recorder.forget() }; signals = []; signalMark = []; names = [:]; spoken = []; spokenTotal = 0; ft.clear(); counted = []; texts.clear(); images.clear(); intake.async { self.fall = nil; self.measured = 0 }; later { self.detector = nil; self.writer.reset(); self.digitalWriter.reset(); self.fed = 0; self.bandWriter.reset(); self.bandFed = 0; self.spokenNow = nil; self.clips.newSession() } }

    /// Name given by hand: it stays in the clip's sheet.
    func rename(_ s: Signal, _ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        queue.async {
            let ok = self.clips.label(s, self.detector, n)
            DispatchQueue.main.async {
                if ok { self.names[s.id] = n; self.message = nil }
                else { self.message = tr(.noClipForName) }
            }
        }
    }
    /// Tuned to a WSPR frequency: the messages take minutes to arrive and it must be said, or it looks broken.
    var onWspr: Bool { tuned.map { t in t.mode == .usb && KnownFrequency.wspr.contains { abs($0.dial - t.kHz) < 0.15 } } ?? false }
    /// The NAVTEX stations take turns: between one and the next the silence is normal.
    var onNavtex: Bool { tuned.map { t in t.mode == .usb && KnownFrequency.navtex.contains { abs($0.dial - t.kHz) < 0.3 } } ?? false }
    /// Opens the KiwiSDR panel in the main window, switching to that input.
    func showKiwi() {
        if !onKiwi { deviceID = Self.kiwiID }
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { self.kiwi.open = true }
    }
    /// A stick picked among the inputs.
    func use(_ s: StickSource.Attached) { kiwi.choose(s); if !onKiwi { kiwi.absorb(); deviceID = Self.kiwiID } }
    /// Takes the KiwiSDR to a known frequency and starts listening; if there is no receiver, asks for one.
    /// One step up or down on whatever is being tuned.
    func step(_ n: Double) { if onKiwi { kiwi.move(n * kiwi.step) } else { dial.move(n * dial.step) } }
    func go(_ f: KnownFrequency) {
        if !onKiwi, cat.live { dial.pick(f.dial, f.mode); return }      // the user's own radio
        kiwi.apply(f.dial, f.mode)
        if !onKiwi { if listening { stop() }; deviceID = Self.kiwiID }
        if !kiwiReady { showKiwi() } else if !listening { listen() }
    }
    func ago(_ s: Signal) -> String { let t = max(0, time - s.last); return t < 60 ? tr(.secondsAgo, Int(t)) : tr(.minutesAgo, Int(t / 60)) }
    func openClips() {
        try? FileManager.default.createDirectory(at: Self.clipFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.clipFolder)
    }

    func record() {
        if recording != nil { endRecording(); return }
        guard active else { return }
        recording = Date(); recorded = nil; intake.async { self.recorder.start() }
    }
    /// Saves what is being recorded, with the sheet of where and what.
    private func endRecording() {
        guard recording != nil else { return }
        recording = nil
        let list = signals.map { s in String(format: "%@ @%.0f Hz (%@) %@", core(s.hit.mode), s.hit.center, s.hit.certainty.label, core(s.hit.detail)) + (names[s.id].map { " = " + $0 } ?? "") }
        let from = fileName ?? (onKiwi ? tuned.map(Self.origin) : devices.first { $0.id == deviceID }?.name) ?? "?"
        let sheet = Recorder.Sheet(source: from, radioKHz: tuned?.kHz, radioMode: onKiwi ? tuned?.mode.rawValue : nil, signals: list)
        intake.async {
            do { let u = try self.recorder.finish(Self.recordFolder, sheet); DispatchQueue.main.async { self.recorded = u } }
            catch { let m = error.localizedDescription; DispatchQueue.main.async { self.message = m } }
        }
    }
    func showRecordings() {
        if let u = recorded, FileManager.default.fileExists(atPath: u.path) { NSWorkspace.shared.activateFileViewerSelecting([u]); return }
        try? FileManager.default.createDirectory(at: Self.recordFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.recordFolder)
    }

    func openFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.audio]
        if p.runModal() == .OK, let u = p.url { play(u) }
    }
    private func cancelFile() { fileName = nil; intake.async { self.generation += 1 } }
    /// Only in test copies: `--fake-radio 14074` treats the file as audio from the user's own radio, to test logging and reporting.
    private static let fakeRadio: KiwiTune? = {
        let a = CommandLine.arguments
        guard Bundle.main.bundleIdentifier != "local.modefinder", let i = a.firstIndex(of: "--fake-radio"), i + 1 < a.count, let k = Double(a[i + 1]) else { return nil }
        var t = KiwiTune(); t.kHz = k; return t
    }()
    /// Reads the file in real time, as if it came from the radio.
    func play(_ url: URL) {
        stop()
        do {
            let f = try AVAudioFile(forReading: url), r = f.processingFormat.sampleRate
            fileName = url.lastPathComponent; message = nil; tuned = Self.fakeRadio; reset(); later { self.live = Self.fakeRadio != nil; self.filter = 0; self.fm = false }
            intake.async {
                let g = self.generation, n = AVAudioFrameCount(r / 20), t0 = DispatchTime.now()
                func chunk(_ k: Int) {
                    guard g == self.generation else { return }
                    guard let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: n),
                          (try? f.read(into: b, frameCount: n)) != nil, b.frameLength > 0, let c = b.floatChannelData else {
                        self.queue.async { self.writer.finish(); self.digitalWriter.finish(); self.bandWriter.finish(); DispatchQueue.main.async { if self.fileName == url.lastPathComponent { self.fileName = nil } } }; return
                    }
                    let ch = Int(f.processingFormat.channelCount), m = Int(b.frameLength)
                    var x = [Float](repeating: 0, count: m * ch)
                    for i in 0..<m { for j in 0..<ch { x[i * ch + j] = c[j][i] } }
                    let y = AudioSource.mono(x, channels: ch, pick: self.source.channel); self.arrived(y, r); self.sound(y, r, kiwi: false)
                    self.intake.asyncAfter(deadline: t0 + .milliseconds(50 * (k + 1))) { chunk(k + 1) }
                }
                chunk(0)
            }
        } catch { message = tr(.fileUnreadable, error.localizedDescription) }
    }

    // MARK: what is heard
    /// The user looks at a signal (`spot`: that one station among many), or at none.
    func choose(_ id: Int?, spot: Double? = nil) { chosen = id.map { ($0, spot) }; bandFirst = id == nil && band.band != nil; earAll = false; aim() }
    var watched: Int? { chosen?.id }
    /// The station at `f` is the one chosen, or no single one was.
    func hears(_ f: Double) -> Bool { chosen?.spot.map { abs($0 - f) < 20 } ?? true }
    private var bandMode: String?, bandAt: BandModel.Band?
    private func bandMoved(_ b: BandModel.Band?, _ m: String?) { bandAt = b; bandMode = m; bandFirst = b != nil; if b != nil { earAll = false }; aim() }
    /// Back to the whole audio, until something else is touched.
    func hearAll() { earAll = true; aim() }
    private func aim() {
        var e: Ear?
        if earAll { e = nil }
        else if bandFirst, let b = bandAt { e = Ear(lo: b.lo, hi: b.hi, kind: ForcedReader.voice(bandMode) ?? .plain) }
        else if let c = chosen, let s = signals.first(where: { $0.id == c.id }) {
            let w = s.hit.hi - s.hit.lo, all = s.others.isEmpty ? [s.hit.lo] : s.others
            let lo = c.spot ?? all.min()!, hi = (c.spot ?? all.max()!) + w, m = max(25, 0.06 * w)
            e = Ear(lo: max(20, lo - m), hi: hi + m, kind: s.hit.mode == "Radio AM" ? .am : .plain)
            // the recogniser refines the edges all the time: small steps must not be heard
            if let o = ear, o.kind == e!.kind, abs(o.lo - e!.lo) < 20, abs(o.hi - e!.hi) < 20 { e = o }
        }
        guard e != ear else { return }
        ear = e; intake.async { self.aimed = e }
    }
    /// To the speakers, on `intake`.
    private func sound(_ x: [Float], _ r: Double, kiwi: Bool) {
        guard kiwi ? monitoring : playing, voiceUntil < Date() else { return }
        guard let a = aimed, a.hi < r / 2 else { lens = nil; monitor.play(x, r); return }
        if lens == nil || lens!.lo != a.lo || lens!.hi != a.hi || lens!.kind != a.kind || lens!.rate != r { lens = BandLens(lo: a.lo, hi: a.hi, rate: r, kind: a.kind, level: true) }
        monitor.play(lens!.push(x), r)
    }

    /// Audio just arrived, on `intake`.
    private func arrived(_ x: [Float], _ r: Double) {
        if fall?.rate != r { fall = SpectrumFeed(sampleRate: r); fall!.onRow = { [unowned self] in rows.append(($0, $1)) } }
        for v in x { peak = max(peak, abs(v)) }
        fall!.passband = measured; fall!.process(x)
        let t = Date()
        queue.async { self.heardAt = t; self.feed(x, r) }
        if !recorder.push(x, r) { DispatchQueue.main.async { self.endRecording() } }
    }
    private func feed(_ x: [Float], _ r: Double) {
        if detector == nil || r != rate {
            rate = r
            let d = ModeDetector(sampleRate: r)
            d.air = hfdl; d.fm = fm
            d.onMessage = { [weak self] m in
                guard let self else { return }
                let t = self.live ? Self.dtg.string(from: self.began.addingTimeInterval(m.start)).uppercased() : "FILE +" + self.stamp(m.start), f = self.hfdl.fleet, g = self.hfdl.ground
                DispatchQueue.main.async { self.air.add(m, stamp: t, kHz: self.tuned?.kHz, fleet: f, ground: g) }
            }
            d.onText = { [weak self] m in
                guard let self else { return }
                let live = self.live, now = self.heardAt, pos = self.detector?.time ?? 0
                let rows = m.map { x -> FtRow in
                    // the KiwiSDR arrives one or two seconds late: the start of the nearest slot counts
                    let slot = x.mode == "FT4" ? 7.5 : 15.0, at = now.addingTimeInterval(x.start - pos), s = ((at.timeIntervalSince1970 - 1.5) / slot).rounded() * slot
                    return FtRow(when: live ? String(Self.utc.string(from: Date(timeIntervalSince1970: s)).dropLast()) : self.stamp(x.start), at: Date(timeIntervalSince1970: s), msg: x)
                }
                DispatchQueue.main.async {
                    self.ft.add(rows)
                    guard live else { return }
                    let remote = self.onKiwi, tune = self.tuned
                    for r in rows { self.spots.hear(r, tune: tune, remote: remote, times: 1) }
                    for r in rows { if let c = r.from { self.book.hear(c, mode: r.mode == "FT4" ? "MFSK" : "FT8", submode: r.mode == "FT4" ? "FT4" : nil, kHz: tune?.radio(r.freq), at: r.at, times: 1, checked: true, grid: r.grid, store: false) } }
                    self.book.save()
                }
            }
            d.onVoice = { [weak self] v in
                guard let self else { return }
                self.spokenNow = (self.spokenNow ?? []) + v
                guard self.live else { return }
                self.intake.async {
                    guard self.digital || self.monitoring || self.playing else { return }          // the raw signal is only a buzz: the voice takes its place
                    self.monitor.stop(); self.voiceUntil = Date().addingTimeInterval(6); self.voice.play(Array(v.suffix(24000)), 8000, spare: 2, most: 25)
                    self.intake.asyncAfter(deadline: .now() + 2.5) { self.voice.start() }         // short calls do not fill the reserve
                }
            }
            d.onBandVoice = { [weak self] v, digital in
                guard let self else { return }
                self.bandWriter.add(v, 8000, voice: true); self.bandFed += v.count; self.bandShift = (self.detector?.time ?? 0) - Double(self.bandFed) / 8000
                // FreeDV as it arrives is only noise: the rebuilt voice takes its place
                guard digital else { return }
                self.intake.async {
                    guard self.digital || self.monitoring || self.playing else { return }
                    self.monitor.stop(); self.voiceUntil = Date().addingTimeInterval(6); self.voice.play(Array(v.suffix(24000)), 8000, spare: 2, most: 25)
                }
            }
            d.onRead = { [weak self] m in self?.took(m) }
            d.onImage = { [weak self] m in
                guard let self else { return }
                let t = self.stamp(m.start)
                DispatchQueue.main.async { if m.id > 5_000_000 { self.band.seen() }; self.images.put(Picture(id: m.id, mode: m.mode, when: t, kHz: self.tuned?.kHz, width: m.width, height: m.height, rows: m.rows, color: m.color, pixels: m.pixels, done: m.done)) }
            }
            d.onForced = { [weak self] s in DispatchQueue.main.async { self?.band.heard(s) } }
            detector = d
        }
        let d = detector!
        if d.time == 0 { began = heardAt; hfdl.base = began.timeIntervalSinceReferenceDate }
        d.process(x)
        writer.add(x, r, voice: d.signals.contains { $0.hit.mode == "Voce" && ModeDetector.isActive($0, at: d.time) })
        // digital voice arrives in pieces: `digitalShift` brings the start of each sentence back to the true time
        if let v = spokenNow {
            if !v.isEmpty { digitalWriter.add(v, 8000, voice: true); fed += v.count; digitalShift = d.time - Double(fed) / 8000; quiet = 0; spokenNow = [] }
            else { quiet += Double(x.count) / r; if quiet > 4 { digitalWriter.finish(); spokenNow = nil; quiet = 0 } }
        }
        if clipsOn, live { clips.consider(detector!) }
    }

    /// WSPR, JS8, JT65, JT9, DSC among the messages; Olivia among the texts. Runs on `queue`.
    /// Slot duration and transmission start of the modes with seconds in their name (FST4-60, Q65-30).
    private static func turn(_ m: String) -> (Double, Double) {
        guard m.hasPrefix("FST4") || m.hasPrefix("Q65"), let n = m.split(separator: "-").last.flatMap({ Double($0) }) else { return (0, 0) }
        return (n, n > 30 ? 1 : 0.5)
    }
    private func took(_ m: Reading) {
        let live = self.live, at = heardAt.addingTimeInterval(m.start - (detector?.time ?? 0))
        let first = stamp(m.start)
        // hand-picked band: shown and nothing more. With nothing checking it, no callsign list and no reporting
        if m.forced {
            DispatchQueue.main.async { self.band.heard(m.text); self.texts.put(m, kHz: self.heard(m), first: first) }
            return
        }
        if TextBook.streamed(m.mode) {
            DispatchQueue.main.async {
                self.texts.put(m, kHz: self.heard(m), first: first)
                if live, m.checked, let c = m.from, self.counted.insert(m.id).inserted { self.book.hear(c, mode: Streamed.adif(m.mode), kHz: self.heard(m), at: at, times: 1) }
            }
            return
        }
        // slot duration and instant at which transmission starts
        let (slot, lead): (Double, Double) = m.mode == "WSPR" ? (120, 1) : m.mode.hasPrefix("JT") ? (60, 1) : Self.turn(m.mode)
        var t = at
        if slot > 0 { t = Date(timeIntervalSince1970: ((at.timeIntervalSince1970 - lead) / slot).rounded() * slot) }
        var r = FtRow(key: m.id, when: live ? String(Self.utc.string(from: t).dropLast()) : first, at: t, mode: m.mode, snr: m.snr, freq: m.freq, text: m.text, from: m.from, grid: m.grid, checked: m.checked)
        r.power = m.power; r.dt = slot > 0 ? at.timeIntervalSince(t) - lead : 0
        let row = r
        DispatchQueue.main.async {
            self.ft.add([row])
            // ships, military and services have their own addresses: only what is an amateur callsign goes into the log
            guard live, !["DSC", "SELCAL", "Selcall HF", "IBP"].contains(m.mode), m.checked, let c = m.from.flatMap({ SpokenCalls.amateur($0) }), self.counted.insert(m.id).inserted else { return }
            // ADIF: JS8, FST4, FST4W and Q65 are submodes of MFSK, and ALE is 8 tones; Packet is PKT
            let dv = ["DMR": "DMR", "C4FM": "C4FM", "D-STAR": "DSTAR", "M17": "M17"][m.mode]
            let sub = dv ?? ["JS8", "FST4W", "FST4", "Q65", "ALE 2G"].first { m.mode.hasPrefix($0) }, mode = dv != nil ? "DIGITALVOICE" : sub != nil ? "MFSK" : m.mode.hasPrefix("Packet") ? "PKT" : m.mode
            let crc = m.checked && (dv != nil || sub != nil && sub != "ALE 2G" || ["PKT", "MSK144", "ARDOP"].contains(mode))
            self.book.hear(c, mode: mode, submode: sub, kHz: self.heard(m), at: t, times: 1, checked: crc ? true : nil, grid: m.grid)
            let n = self.book.times(c, mode: mode, kHz: self.heard(m))
            self.spots.hear(row, tune: self.tuned, remote: self.onKiwi, times: n)
        }
    }

    /// In FM the frequency is that of the channel, in SSB it depends on the tone.
    private func heard(_ m: Reading) -> Double? { m.freq == 0 && tuned?.mode == .fm ? tuned?.kHz : tuned?.radio(m.freq) }
    private var clipText: String { clips.count == 0 ? "" : "\(clips.count) · \(clips.bytes < 1_000_000 ? "<1" : "\(clips.bytes / 1_000_000)") MB" }     // on `queue`
    private func refresh() {
        guard active else { return }
        intake.async {
            let r = self.rows, p = self.peak, m = self.tuned.flatMap { self.radios[$0.kind]?.smeter } ?? -127; self.rows = []; self.peak = 0
            DispatchQueue.main.async {
                if self.meter.smeter != m { self.meter.smeter = m }
                self.meter.level = max(20 * log10(Double(p) + 1e-6), self.meter.level - 2)
                self.waterfall.add(r)
            }
        }
        // while an analysis is in progress no other requests are queued
        guard !waiting else { return }
        waiting = true
        queue.async {
            let s = self.detector?.signals ?? [], t = self.detector?.time ?? 0, w = self.detector?.passband ?? 0, live = self.live, began = self.began, wide = w > 0 ? w : self.filter
            self.intake.async { self.measured = wide }
            let ci = self.clipText, cp = self.clips.problem
            DispatchQueue.main.async {
                self.waiting = false
                if self.clipInfo != ci { self.clipInfo = ci }; if self.clipProblem != cp { self.clipProblem = cp }
                if s.contains(where: { $0.qso.from != nil }) { self.collect(s, t) }
                // only what changes is published: this way lists and boxes are not redrawn all the time
                let mark = s.map { "\($0.id) \($0.last) \($0.seen) \($0.log.count) \($0.count) \($0.hit.mode)" }
                if mark != self.signalMark { self.signalMark = mark; self.signals = s; self.texts.update(s, kHz: { self.tuned?.radio($0) }, stamp: { Self.stamp($0, live, began) }) }
                if floor(t) != self.time { self.time = floor(t) }
                if self.passband != w { self.passband = w }
                self.aim()
            }
        }
    }

    func export() {
        let p = NSSavePanel(); p.allowedContentTypes = [.plainText]; p.nameFieldStringValue = tr(.signals) + ".txt"
        guard p.runModal() == .OK, let u = p.url else { return }
        let t = visible.map { s in
            String(format: "%@\t%@%.0f Hz\t%@\t%@", core(s.hit.mode), tuned?.radio(s.hit.center).map { String(format: "%.2f kHz\t", $0) } ?? "", s.hit.center, s.hit.certainty.label, (core(s.hit.detail) + " " + s.log).replacingOccurrences(of: "\n", with: " "))
        }.joined(separator: "\n") + (spoken.isEmpty ? "" : "\n\n" + tr(.exportVoice) + "\n" + spokenText)
            + (ft.rows.isEmpty ? "" : "\n\n" + tr(.messages) + "\n" + ft.text)
            + (air.log.isEmpty ? "" : "\n\nHFDL LOG\n" + air.log.map(\.text).joined(separator: "\n\n"))
        do { try t.write(to: u, atomically: true, encoding: .utf8) } catch { message = error.localizedDescription }
    }
}

extension Certainty {
    var label: String { [tr(.sureNo), tr(.sureMaybe), tr(.sureYes)][rawValue] }
    var color: Color { [Color.secondary, .warn, .good][rawValue] }
    var onDark: Color { [Color(white: 0.65), .orange, .green][rawValue] }      // on the waterfall, dark in every theme
    var icon: String { ["questionmark.circle", "circle.lefthalf.filled", "checkmark.circle.fill"][rawValue] }
}
