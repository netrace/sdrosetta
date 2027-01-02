import SwiftUI
import ModeCore
import AppCore

/// Only in test copies: `--photos FOLDER --span 1300,1450 [--as CW]` tries the band selector by itself.
/// The app sends mouse events to its own window and saves its drawing, without touching the screen or other programs.
enum Photos {
    /// When the process began, from the system.
    private static var launched: Date {
        var k = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &k, &size, nil, 0) == 0 else { return Date() }
        let t = k.kp_proc.p_un.__p_starttime; return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1e6)
    }
    private static func soundCheck() {
        let m = Machine.host.soundOut() as! Monitor, silence = [Float](repeating: 0, count: 800)
        func feed(_ n: Int, _ then: @escaping () -> Void) {
            var most = 0.0
            for i in 0..<n { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1 * Double(i)) { let t = Date(); m.play(silence, 8000); most = max(most, -t.timeIntervalSinceNow) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1 * Double(n) + 0.5) { print(String(format: "  longest play call %.1f ms", most * 1000)); then() }
        }
        func say(_ w: String) { print(w, "| volume at the loudspeaker:", m.applied.map { String(format: "%.2f", $0) } ?? "closed", "| samples played:", m.played); fflush(stdout) }
        m.volume = 0.3; say("volume 0.3 set before playing")
        feed(20) {
            say("after 2 s of silence"); m.volume = 0.6
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                say("volume 0.6 set while playing"); m.stop()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    say("stopped"); m.volume = 0.2
                    feed(20) { say("played again with volume 0.2"); m.stop(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) } }
                }
            }
        }
    }
    static func start(_ model: Model, _ desk: Desk) {
        let a = CommandLine.arguments
        func arg(_ n: String) -> String? { a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
        guard Bundle.main.bundleIdentifier != "local.modefinder", let dir = arg("--photos") else { return }
        let band = (arg("--span") ?? "1300,1450").split(separator: ",").compactMap { Double($0) }, mode = arg("--as")
        func window() -> NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true } }
        if a.contains("--stuck-sound") || a.contains("--sound-check") { print(String(format: "window open %.1f s after launch", -launched.timeIntervalSinceNow)); fflush(stdout) }
        // `--sound-check`: the loudspeaker by itself, with silence (#23): the volume reaches it only while it plays, and `play` never makes its caller wait
        if a.contains("--sound-check") { soundCheck(); return }
        func shot(_ n: String) {
            guard let v = window()?.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + n + ".png"))
            print(n, model.band.band.map { "\($0.lo)–\($0.hi)" } ?? "nessuna banda", model.band.on, model.band.state, model.band.text.suffix(90)); fflush(stdout)
        }
        func drag(_ f0: Double, _ f1: Double) {
            guard let w = window(), let v = w.contentView else { return }
            // the title bar covers the top of the view: press halfway down the waterfall
            let l = BandModel.limits, top = w.contentLayoutRect.maxY - TuneBar.height, y = top - min(max(Prefs.shared.fallHeight, 90), max(90, w.contentLayoutRect.height - 260 - TuneBar.height)) / 2, x = { (f: Double) in (f - l.lowerBound) / (l.upperBound - l.lowerBound) * v.bounds.width }
            // the test window is not active: events go to the view under the pointer, spaced like real ones
            let hit = v.hitTest(v.superview?.convert(NSPoint(x: x(f0), y: y), from: nil) ?? NSPoint(x: x(f0), y: y)); print("   sotto il puntatore:", hit.map { "\(type(of: $0))" } ?? "niente")
            func send(_ t: NSEvent.EventType, _ f: Double, _ after: Double) {
                DispatchQueue.main.asyncAfter(deadline: .now() + after) {
                    guard let e = NSEvent.mouseEvent(with: t, location: NSPoint(x: x(f), y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
                    switch t { case .leftMouseDown: hit?.mouseDown(with: e); case .leftMouseUp: hit?.mouseUp(with: e); default: hit?.mouseDragged(with: e) }
                }
            }
            send(.leftMouseDown, f0, 0); for k in 1...8 { send(.leftMouseDragged, f0 + (f1 - f0) * Double(k) / 8, 0.05 * Double(k)) }; send(.leftMouseUp, f1, 0.5)
        }
        // `--live`: listens to the input chosen in the preferences and records 5 s of it: the length of the file says whether the sound really arrives
        if a.contains("--live") {
            for t in [3.0, 8] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { print("listening", model.listening, model.message ?? ""); model.record(); fflush(stdout) } }
            return
        }
        // `--real-settings`: the settings window people open with ⌘,, not the copy drawn aside by `--tour` (#13): says how its tabs are made
        // and saves it twice, as the view draws itself and as the window server shows it (if the system allows)
        if a.contains("--real-settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                NSApp.sendAction(Selector((ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 13 ? "showSettingsWindow:" : "showPreferencesWindow:")), to: nil, from: nil)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
                for w in NSApp.windows where w.isVisible && w !== window() {
                    let items = w.toolbar?.items.map(\.label) ?? [], views = w.contentView?.superview.map(all) ?? []
                    print("window:", w.title, "| appearance:", w.effectiveAppearance.name.rawValue, "| toolbar items:", items.isEmpty ? "none" : items.joined(separator: ", "),
                          "| segmented controls:", views.filter { $0 is NSSegmentedControl }.count, "| tab views:", views.filter { $0 is NSTabView }.count)
                    if let v = w.contentView?.superview, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                        v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/real-settings-view.png"))
                    }
                    if let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(w.windowNumber), [.boundsIgnoreFraming]), cg.width > 1 {
                        try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/real-settings-screen.png")); print("screen picture saved")
                    } else { print("no screen picture: the system does not allow it") }
                }
                fflush(stdout); NSApp.terminate(nil)
            }
            return
        }
        // `--info`: About window and general settings; with `--listen` the listening settings and the window with its toolbar
        if a.contains("--info") {
            if a.contains("--listen") { desk.tab = .listen }
            func save(_ v: NSView?, _ n: String) { if let v, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + n + ".png")) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { About.show() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                for (i, w) in NSApp.windows.enumerated() where w.isVisible && w !== window() { save(w.contentView, "info-\(i)") }
                let h = NSHostingView(rootView: SettingsView(model: model, prefs: Prefs.shared, desk: desk, kiwi: model.kiwi)), w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 520), styleMask: [.titled], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false; w.contentView = h; w.orderBack(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { save(h, "impostazioni"); save(window()?.contentView?.superview, "finestra"); print("crediti:", Bundle.main.url(forResource: "Credits", withExtension: "txt") != nil, "licenza:", Bundle.main.url(forResource: "License", withExtension: "txt") != nil); fflush(stdout); NSApp.terminate(nil) }
            }
            return
        }
        // `--tour --when SECONDS [--file F] [--signal MODE] [--width N]`: every page, the hand-picked band, the settings one tab at a time, the panels. For looking the interface over.
        if a.contains("--tour") {
            var planned: [String] = []
            func save(_ v: NSView?, _ n: String) {
                guard let v, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { print("no photo", n); fflush(stdout); return }
                v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + n + ".png")); print("photo", n); fflush(stdout)
            }
            // each step begins when the one before has finished, then waits: a slow Mac makes the tour longer, never mixes its pictures (#13)
            var steps: [(wait: Double, run: () -> Void)] = []
            func then(_ wait: Double = 1.2, _ f: @escaping () -> Void) { steps.append((wait, f)) }
            func go(_ i: Int) { guard i < steps.count else { return }; steps[i].run(); DispatchQueue.main.asyncAfter(deadline: .now() + steps[i].wait) { go(i + 1) } }
            func whole(_ n: String) { planned.append(n); then { save(window()?.contentView?.superview, n) } }
            func input() { model.devices = [.init(id: "sample", name: "USB Audio CODEC")]; model.deviceID = "sample" }
            func aside<V: View>(_ n: String, _ size: NSSize, _ wait: Double = 0.7, _ v: @escaping () -> V) {
                var w: NSWindow?; planned.append(n)
                then(wait) {
                    let h = NSHostingView(rootView: v().background(Color(nsColor: .windowBackgroundColor))), o = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
                    o.isReleasedWhenClosed = false; o.contentView = h; o.orderBack(nil); w = o
                }
                then { save(w?.contentView, n); w?.orderOut(nil); w = nil }
            }
            input(); if let k = arg("--fake-radio") { model.dial.text = k; model.dial.commit() }
            if let w = arg("--width").flatMap(Double.init) { window()?.setContentSize(NSSize(width: w, height: 640)) }
            if arg("--file") != nil { for (i, m) in HfdlSample.traffic(now: Date().timeIntervalSinceReferenceDate).enumerated() { model.air.add(m.0, stamp: String(format: "1201%02dZ", i * 9), kHz: 8942, fleet: m.1, ground: m.2) } }
            for p in Page.allCases { then { input(); desk.sel = .page(p) }; whole("page-" + p.rawValue) }
            then { let l = model.visible; if let s = l.first(where: { $0.hit.mode.hasPrefix(arg("--signal") ?? "") }) ?? l.first { desk.sel = .signal(s.id) } }; whole("signal")
            then {      // several modes together, and the pointer on the waterfall
                for (i, r) in [("WSPR", "DL0DEMO JO62 23"), ("AIS", "MMSI 247000001 · SAMPLE VESSEL · 12.4 kn · 44.4000, 8.9000"), ("DMR", "CC 1 · TS 1 · 2220001 → TG 222"), ("LoRa APRS", "IK0TEST>APLRT1:!4126.00N/01212.00E> TEST")].enumerated() {
                    model.ft.add([FtRow(when: String(format: "21:58:%02d", i * 9), at: Date(), mode: r.0, snr: -12 + i, freq: 1500, text: r.1)])
                }
                BandLayer.sample = 610; desk.sel = .page(.messages)
            }; whole("mixed"); then { BandLayer.sample = nil }
            then(2.4) { desk.sel = .page(.texts); model.band.pick(.init(lo: 1300, hi: 1500), mode: nil); if model.active { model.band.go() } }; whole("band"); then { model.band.close() }
            for (n, k) in [("general", Desk.Tab.general), ("station", .station), ("rig", .rig), ("listen", .listen), ("clips", .clips), ("spots", .spots)] {
                then(2.7) { desk.tab = k }; aside("set-" + n, NSSize(width: 540, height: 560)) { SettingsView(model: model, prefs: Prefs.shared, desk: desk, kiwi: model.kiwi) }
            }
            for k in KiwiTune.Kind.allCases { then(3.7) { model.kiwi.kind = k }; aside("panel-" + k.rawValue, NSSize(width: 580, height: 560)) { KiwiPanel(kiwi: model.kiwi, model: model) } }
            aside("known", NSSize(width: 620, height: 640)) { KnownWindow(known: KnownModel(), model: model, kiwi: model.kiwi) }
            then { NSApp.terminate(nil) }
            print("tour: \(planned.count) photos"); fflush(stdout)
            DispatchQueue.main.asyncAfter(deadline: .now() + (Double(arg("--when") ?? "") ?? 3)) { go(0) }
            return
        }
        // `--showcase PAGE,PAGE… --when SECONDS`: README pictures, with invented data and the whole window at double resolution
        if let pages = arg("--showcase") {
            func whole(_ n: String) {
                guard let v = window()?.contentView?.superview, let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width) * 2, pixelsHigh: Int(v.bounds.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
                r.size = v.bounds.size; v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + n + ".png")); print("photo", n); fflush(stdout)
            }
            func input() { model.devices = [.init(id: "sample", name: "USB Audio CODEC")]; model.deviceID = "sample" }   // never the names of the real inputs
            input(); if let k = arg("--fake-radio") { model.dial.text = k; model.dial.commit() }
            for (i, m) in HfdlSample.traffic(now: Date().timeIntervalSinceReferenceDate).enumerated() where pages.contains("air") { model.air.add(m.0, stamp: String(format: "1201%02dZ", i * 9), kHz: 8942, fleet: m.1, ground: m.2) }
            var t = Double(arg("--when") ?? "") ?? 20
            for n in pages.split(separator: ",").map(String.init) {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                    input()
                    if let p = Page(rawValue: n) { desk.sel = .page(p) } else if let s = model.visible.first(where: { $0.hit.mode.hasPrefix(n) }) { desk.sel = .signal(s.id) }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + t + 1.5) { whole(n) }
                t += 2
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + t + 1) { NSApp.terminate(nil) }
            return
        }
        // `--cat MODEL --port PORT`: a radio imitated by `modebench --fakerig` read, tuned, then lost
        if let m = arg("--cat"), let p = arg("--port") {
            func whole(_ n: String) { if let v = window()?.contentView?.superview, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/cat-" + n + ".png")) } }
            func say(_ w: String) { print(w, model.cat.word, "| dial", model.dial.text, model.dial.tune.map { "\($0.kHz) \($0.mode.rawValue)" } ?? "none"); fflush(stdout) }
            func at(_ t: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
            at(1) { window()?.setContentSize(NSSize(width: 1280, height: 620)); model.devices = [.init(id: "sample", name: "USB Audio CODEC")]; model.deviceID = "sample" }; at(1.5) { whole("before") }
            at(2) { var s = RigSetup(); s.model = m; s.port = p; s.host = p; model.cat.setup = s; model.cat.on = true }
            at(5) { say("read"); whole("wide"); model.dial.pick(14095.6) }; at(7) { say("picked"); model.dial.mode = .cw }; at(9) { say("cw"); for _ in 0..<5 { model.step(1) } }; at(11) { say("five steps") }
            at(18) { say("after somebody turned the dial"); if let f = KnownFrequency.navtex.first { model.go(f); print("go", f.dial, f.mode.rawValue) }; window()?.setContentSize(NSSize(width: 820, height: 620)) }
            at(21) { say("known"); whole("narrow")
                desk.tab = .rig; let h = NSHostingView(rootView: SettingsView(model: model, prefs: Prefs.shared, desk: desk, kiwi: model.kiwi)), w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false; w.contentView = h; w.orderBack(nil)
                at(2) { if let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/cat-settings.png")) } } }
            at(38) { say("radio gone"); whole("lost"); NSApp.terminate(nil) }
            return
        }
        // `--bar`: the tuning bar with a sound card, a stick and a KiwiSDR, in a wide and in a narrow window, without connecting; then the wheel
        if a.contains("--bar") {
            func whole(_ n: String) { if let v = window()?.contentView?.superview, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/bar-" + n + ".png")) } }
            var t = 2.0; func then(_ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f); t += 1.5 }
            for w in [1280.0, 820] {
                then { window()?.setContentSize(NSSize(width: w, height: 620)); model.devices = [.init(id: "sample", name: "USB Audio CODEC")]; model.deviceID = "sample"; model.dial.pick(14074) }; then { whole("card-\(Int(w))") }
                then { if let s = model.kiwi.sticks.first { model.use(s) }; model.kiwi.apply(145500, .fm) }; then { whole("stick-\(Int(w))") }
                then { model.deviceID = Model.kiwiID; model.kiwi.kind = .kiwi; model.kiwi.choose("http://127.0.0.1:1", "Test"); model.kiwi.tune.mode = .usb; model.kiwi.freqText = "518"; model.kiwi.commitFreq(); model.kiwi.open = false }; then { whole("kiwi-\(Int(w))"); print("kiwi", model.kiwi.freqText, window()?.frame.width ?? 0) }
            }
            let ear = Wheel.Ear(); then {
                let k = model.kiwi.tune.kHz; ear.listen { model.kiwi.move(Double($0) * model.kiwi.step) }
                for d in [1, 1, -1] as [Int32] { if let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: d, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)) { NSApp.sendEvent(e) } }
                print("wheel", k, "→", model.kiwi.tune.kHz, model.kiwi.freqText); ear.stop(); fflush(stdout)
            }
            then { NSApp.terminate(nil) }
            return
        }
        // `--list "WORDS;WORDS"`: the known frequencies window with those searches (`now` = only who is on the air), and how long each takes
        if let list = arg("--list") {
            let known = KnownModel(), h = NSHostingView(rootView: KnownWindow(known: known, model: model, kiwi: model.kiwi)), w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 720), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.contentView = h; w.orderBack(nil)
            for (i, q) in list.split(separator: ";", omittingEmptySubsequences: false).map(String.init).enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2 + 2 * Double(i)) {
                    let t = Date(); known.nowOnly = q.contains("now"); known.search = q.replacingOccurrences(of: "now", with: "")
                    print("list-\(i) «\(q)»", known.shown.map { "\(core($0.0.rawValue)) \($0.1.count) rows \($0.1.reduce(0) { $0 + $1.list.count })" }.joined(separator: ", "), "|", Int(-t.timeIntervalSinceNow * 1000), "ms"); fflush(stdout)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/list-\(i).png")) } }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5 + 2 * Double(list.split(separator: ";", omittingEmptySubsequences: false).count)) { NSApp.terminate(nil) }
            return
        }
        // `--known KHZ --when SECONDS`: chooses that known frequency on the KiwiSDR already set and saves a picture every 40 s
        if let k = arg("--known").flatMap(Double.init), let f = KnownFrequency.all.first(where: { $0.kHz == k }) {
            model.monitorOn = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { model.go(f) }
            let end = Double(arg("--when") ?? "") ?? 280
            for t in stride(from: 20.0, through: end, by: 40) {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                    shot("known-\(Int(t))")
                    print("  ", Int(t), "s analysed", Int(model.time), "linked", model.linked, model.message ?? "", "|", model.visible.map { "\($0.hit.mode) @\(Int($0.hit.center)) \(core($0.hit.detail))" }.joined(separator: "; ")); fflush(stdout)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + end + 2) { NSApp.terminate(nil) }
            return
        }
        // `--net KIND --at URL [--khz N --mode M] [--when S]`: connects to that receiver, saves the window, the receiver panel and, for a WebSDR, its page
        if let k = arg("--net").flatMap(KiwiTune.Kind.init), let u = arg("--at") {
            model.monitorOn = false; model.volume = 0; if a.contains("--digital") { model.digitalOn = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                model.showKiwi(); model.kiwi.kind = k; if u == "plugged" { if let s = model.kiwi.sticks.last { print("sticks:", model.kiwi.sticks.map(\.name)); model.use(s) } } else { model.kiwi.choose(u, URL(string: u)?.host ?? u) }; model.kiwi.open = false
                if let f = arg("--khz").flatMap(Double.init) { model.kiwi.apply(f, arg("--mode").flatMap(KiwiMode.init) ?? .usb); model.kiwi.fresh = false }
                if let f = arg("--typed") { model.kiwi.freqText = f; model.kiwi.commitFreq(); model.kiwi.fresh = false }      // as if written in the field
                if a.contains("--texts") { desk.sel = .page(.texts) }; if a.contains("--pictures") { desk.sel = .page(.images) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { model.listen() }
            }
            let end = Double(arg("--when") ?? "") ?? 40
            for t in stride(from: 10.0, through: end, by: 10) {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                    shot("net-\(Int(t))"); print("  ", Int(t), "s linked", model.linked, a.contains("--digital") ? "voice \(model.voicePlayed) s “\(model.spokenText)”" : "", model.tuned?.label ?? "-", model.message ?? "", "|", model.visible.map { "\($0.hit.mode) @\(Int($0.hit.center)) \(core($0.hit.detail))" }.joined(separator: "; "), model.texts.list.map { "\n      " + $0.text.replacingOccurrences(of: "\n", with: "¶") }.joined()); fflush(stdout)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + end - 3) {
                let h = NSHostingView(rootView: KiwiPanel(kiwi: model.kiwi, model: model).background(Color(nsColor: .windowBackgroundColor))), w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false; w.contentView = h; w.orderBack(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if let r = h.bitmapImageRepForCachingDisplay(in: h.bounds) { h.cacheDisplay(in: h.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/net-panel.png")) }; _ = w }
            }
            if let j = arg("--then").flatMap(Double.init) { DispatchQueue.main.asyncAfter(deadline: .now() + end / 2) { model.kiwi.apply(j, model.kiwi.tune.mode) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + end + 1) { model.stop() }
            DispatchQueue.main.asyncAfter(deadline: .now() + end + 2) { NSApp.terminate(nil) }
            return
        }
        // `--ear HZ`: one click there with the sound on (volume zero), then the band `--span` read as `--as`: what is heard and what is read
        if let at = arg("--ear").flatMap(Double.init) {
            func tell(_ n: String) { shot(n); print("   ear:", model.ear.map { "\(Int($0.lo))–\(Int($0.hi)) \($0.kind)" } ?? "all", "page:", desk.sel, "voice lines:", model.spoken.count, "callsigns:", model.book.list.count); fflush(stdout) }
            model.volume = 0; model.playOn = true
            for (t, f) in [(18.0, { drag(at, at) }), (20, { tell("e1-click"); drag(3290, 3290) }), (22, { tell("e2-nothing"); drag(band[0], band[1]) }), (24, { model.band.mode = mode; model.band.go() }), (26, { tell("e3-band") }),
                           (48, { tell("e4-read"); drag(at, at) }), (50, { tell("e5-click"); model.hearAll() }), (51, { tell("e6-all"); NSApp.terminate(nil) })] as [(Double, () -> Void)] { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
            return
        }
        // `--digital`: with a FreeDV file, signal page and voice transcription
        if a.contains("--digital") {
            for (t, f) in [(20.0, { if let s = model.signals.first(where: { $0.hit.mode.hasPrefix("FreeDV") }) { desk.sel = .signal(s.id); print(s.hit.mode, s.hit.detail) } else { print("nessun FreeDV") } }), (22, { shot("9-freedv") }),
                           (40, { desk.sel = .page(.voice) }), (42, { shot("10-voce"); print("TRASCRITTO:", model.spokenText); print("NOMINATIVI:", model.spoken.count, model.book.list.map(\.call)); fflush(stdout); NSApp.terminate(nil) })] as [(Double, () -> Void)] { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
            return
        }
        // `--plausible`: opens the first signal, shows the proposed modes and tries one
        if a.contains("--plausible") {
            var got: Signal?
            for (t, f) in [(20.0, { got = model.visible.first { !$0.likely.isEmpty }; if let s = got { desk.sel = .signal(s.id); print(s.hit.mode, s.likely.map { $0.mode + ($0.heard ? "*" : "") }) } else { print("nessuno", model.visible.map(\.hit.mode)) } }),
                           (22, { shot("7-plausibili"); if let s = got { model.band.attempt(s, arg("--as") ?? s.likely[0].mode) } }), (31, { shot("8-tentativo"); NSApp.terminate(nil) })] as [(Double, () -> Void)] { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
            return
        }
        let steps: [(Double, () -> Void)] = [(14, { shot("1-prima"); drag(band[0], band[1]) }), (16, { shot("2-tracciata"); model.band.mode = mode; model.band.go() }), (24, { shot("3-lettura"); drag(band[1], band[1] + 60) }),
            (27, { shot("4-bordo"); drag((band[0] + band[1]) / 2, (band[0] + band[1]) / 2 - 80) }), (30, { shot("5-spostata"); if let s = model.visible.first { model.band.pick(s) } }), (32, { shot("6-dal-segnale"); NSApp.terminate(nil) })]
        for (t, f) in steps { DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: f) }
    }
}
