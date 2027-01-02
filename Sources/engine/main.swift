import Foundation
import Observing
import ModeCore
import AppCore
import SpotCore

// The app without its window, which is another program: Windows starts this one and talks to it through standard input and output (`Pipe`).
// What is to be shown goes out one section at a time and only when it changes; commands come in. It ends when the window closes the pipe.
// `--trial`: a folder of its own, and nothing is ever reported to the sites.

Machine.host = Far.shared
let far = Far.shared, m = Model(), known = KnownModel()
var watching: [AnyCancellable] = [], stale = Set<String>(), last: [String: Data] = [:], fall = -1, pictures: [Int: Int] = [:]

func opt(_ v: Any?) -> Any { v ?? NSNull() }
func fine(_ v: Double) -> Any { v.isFinite ? v : NSNull() }
func facts(_ q: Qso) -> [[String]] { Contents.facts(q).map { [$0.0, $0.1] } }
func modes(_ l: [Likely]) -> [[String: Any]] { l.map { ["mode": $0.mode, "name": core($0.mode), "heard": $0.heard] } }
func hell(_ g: HellImage?) -> Any { g.map { ["width": $0.width, "height": $0.height, "pixels": Data($0.pixels).base64EncodedString()] as [String: Any] } ?? NSNull() }

func stateNow() -> Any {
    let s = m.status
    var d: [String: Any] = ["listening": m.listening, "active": m.active, "file": opt(m.fileName), "linked": m.linked, "network": m.onKiwi, "message": opt(m.message.map(core)), "input": m.deviceID]
    d["inputs"] = m.devices.map { ["id": $0.id, "name": $0.name] }
    d["sticks"] = m.kiwi.sticks.map { ["id": $0.url, "name": $0.name] }; d["stick"] = opt(m.onKiwi ? m.kiwi.stick?.url : nil)
    d["channel"] = m.channel.rawValue; d["sound"] = m.soundOn; d["monitor"] = m.monitorOn; d["play"] = m.playOn; d["digital"] = m.digitalOn; d["volume"] = m.volume; d["showUnknown"] = m.showUnknown
    d["lo"] = ModeDetector.specLow; d["hi"] = ModeDetector.specHigh
    d["tuned"] = opt(m.tuned.map { ["kHz": $0.kHz, "mode": $0.mode.rawValue, "label": $0.label, "kind": $0.kind.rawValue] as [String: Any] })
    d["watched"] = opt(m.watched); d["recording"] = opt(m.recording?.timeIntervalSince1970); d["recorded"] = m.recorded != nil
    d["status"] = s.text; d["kind"] = s.kind.rawValue; d["warning"] = s.kind.warning; d["hint"] = m.signalHint
    d["ear"] = opt(m.ear.map { ["lo": $0.lo, "hi": $0.hi] }); d["clips"] = m.clipInfo; d["saveClips"] = m.saveClips
    d["onWspr"] = m.active && m.onWspr; d["onNavtex"] = m.active && m.onNavtex; d["hearing"] = m.hearingVoice
    return d
}
func tuningNow() -> Any {
    let k = m.kiwi, d = m.dial, c = m.cat, t = k.tune
    var n: [String: Any] = ["kind": t.kind.rawValue, "url": t.url, "name": WebServer.tidy(t.name), "kHz": t.kHz, "text": k.freqText, "mode": t.mode.rawValue, "step": k.step, "now": opt(k.now), "closed": k.closed, "ready": t.base != nil]
    n["lo"] = t.lo; n["hi"] = t.hi; n["gain"] = opt(t.gain); n["ppm"] = t.ppm; n["least"] = t.limits.lowerBound; n["most"] = t.limits.upperBound
    n["steps"] = t.kind == .kiwi ? [0.01, 0.1, 0.5, 1, 5, 10] : [0.01, 0.1, 0.5, 1, 5, 10, 12.5, 25, 100]
    if let f = k.centred, f.dial == t.kHz { n["centred"] = [KiwiTune.show(f.kHz), core(f.name), KiwiTune.show(f.dial)] }
    if t.kind == .open, let b = k.band {
        n["band"] = ["lo": b.lo, "hi": b.hi, "active": b.active, "clients": b.clients, "holds": b.holds(t.kHz), "better": opt(b.holds(t.kHz) ? nil : b.profiles.first { $0.holds(t.kHz) }?.id),
                     "profiles": b.profiles.map { ["id": $0.id, "name": $0.name, "lo": $0.lo, "hi": $0.hi] as [String: Any] }] as [String: Any]
    }
    var r: [String: Any] = ["text": d.text, "bad": d.bad, "mode": d.mode.rawValue, "step": d.step, "cat": c.on, "live": c.live, "word": c.word, "kHz": opt(d.tune?.kHz)]
    if let x = c.reading, x.name != d.mode.rawValue, x.name != "FM" { r["name"] = x.name }
    r["steps"] = [0.01, 0.1, 0.5, 1, 5, 10, 12.5, 25, 100]
    return ["network": n, "radio": r, "modes": KiwiMode.allCases.map(\.rawValue), "few": DialModel.modes.map(\.rawValue), "presets": DialModel.presets.map { ["name": $0.0, "kHz": $0.1] as [String: Any] }] as [String: Any]
}
func serversNow() -> Any {
    let k = m.kiwi, me = Prefs.shared.goodGrid; var l: [[String: Any]] = [], n = 0
    switch k.kind {
    case .kiwi:
        n = k.found.count
        l = k.found.prefix(300).map { s in
            let far = me.flatMap { s.km(from: $0) }.map { "\($0) km" }
            return ["url": s.url, "name": s.place.isEmpty ? s.name : s.place, "under": s.antenna.isEmpty ? s.name : s.antenna, "right": s.free > 0 ? tr(.freeOf, s.free, s.max) : tr(.full), "full": s.free == 0,
                    "note": [far, "SNR \(s.snr)", s.limits ? tr(.timed) : nil].compactMap { $0 }.joined(separator: " · "), "on": k.tune.kind == .kiwi && s.url == k.tune.url] as [String: Any]
        }
    case .stick:
        n = k.sticks.count; l = k.sticks.map { ["url": $0.url, "name": $0.name, "under": "", "right": "", "full": false, "note": "", "on": k.stick == $0] as [String: Any] }
    default:
        n = k.foundWeb.count
        l = k.foundWeb.prefix(300).map { r in ["url": r.server.url, "name": WebServer.tidy(r.server.name), "under": URL(string: r.server.url)?.host ?? r.server.url, "right": r.km.map { "\($0) km" } ?? "", "full": false, "note": "", "on": r.server.url == k.tune.url && r.server.kind == k.tune.kind] as [String: Any] }
    }
    return ["kind": k.kind.rawValue, "search": k.search, "loading": k.loading, "error": opt(k.listError), "typed": opt(k.typed), "count": n, "list": l] as [String: Any]
}
func signalNow(_ s: Signal) -> [String: Any] {
    let h = s.hit, on = m.isActive(s)
    var d: [String: Any] = ["id": s.id, "mode": core(h.mode), "name": opt(m.names[s.id]), "center": h.center, "lo": h.lo, "hi": h.hi, "sure": h.certainty.rawValue, "label": h.certainty.label, "detail": core(h.detail)]
    d["text"] = String(s.log.suffix(4000)); d["snr"] = fine(h.snr.rounded()); d["width"] = opt(Contents.width(h)); d["count"] = s.count; d["others"] = s.others; d["on"] = on; d["ago"] = on ? "" : m.ago(s); d["kHz"] = opt(Contents.centre(h).flatMap { m.tuned?.radio($0) }); d["channel"] = opt(Contents.centre(h))
    d["carrier"] = h.mode.hasPrefix("Portante"); d["home"] = opt(Contents.home(h.mode)); d["usually"] = opt(m.usually(h)); d["likely"] = modes(s.likely); d["qso"] = facts(s.qso); d["hell"] = hell(s.hell)
    d["speaks"] = h.mode.hasPrefix("FreeDV") && h.detail == "voce decodificata" || ["DMR", "C4FM", "D-STAR", "NXDN", "P25", "M17", "dPMR"].contains(h.mode)
    // modes followed by a reader of their own keep their text among the texts
    if s.log.isEmpty, let e = m.texts.list.last(where: { $0.mode == h.mode && abs($0.hz - h.center) < max(100, h.hi - h.lo) }), !e.text.isEmpty { d["text"] = String(e.text.suffix(1500)); d["qso"] = facts(e.qso) }
    return d
}
func messagesNow() -> Any {
    let me = Prefs.shared.goodCall
    let rows = m.ft.shown.suffix(500).map { r -> [String: Any] in
        ["id": r.id.uuidString, "when": r.when, "mode": core(r.mode), "snr": opt(r.snr), "hz": r.freq, "text": r.said, "from": opt(r.from), "cq": r.cq, "me": r.calls(me), "sure": r.checked, "land": opt(r.from.flatMap(SpokenCalls.country).map(core))]
    }
    return ["total": m.ft.total, "modes": m.ft.modes, "onlyCQ": m.ft.onlyCQ, "clock": (m.ft.rows.last?.when.count ?? 0) >= 8, "rows": rows] as [String: Any]
}
func planesNow() -> Any {
    let a = m.air, heard = Set(a.ground.map(\.id)), all = a.ground + HfdlStation.network.filter { !heard.contains($0.id) }
    func age(_ t: Double) -> Any { t > 0 ? t + Date.timeIntervalBetween1970AndReferenceDate : NSNull() }
    let fleet = a.fleet.prefix(300).map { f -> [String: Any] in
        ["id": f.id, "name": f.name, "flight": opt(f.flight ?? f.code), "reg": opt(f.reg ?? f.icao), "icao": opt(f.icao), "place": opt(f.position), "company": opt(f.company ?? f.country), "country": opt(f.country), "fix": opt(f.fix.map(HfdlStation.clock)), "last": age(f.last), "count": f.count]
    }
    let ground = all.map { g -> [String: Any] in ["id": g.id, "name": g.name, "last": age(g.last), "kHz": g.all.map { k in ["k": k, "on": g.active.contains(k), "n": g.received[k] ?? 0] as [String: Any] }] }
    return ["total": a.log.last?.id ?? 0, "messages": a.log.count, "planes": a.fleet.count, "stations": a.ground.count, "only": opt(a.only), "problem": opt(a.problem),
            "log": a.shown.suffix(200).map { ["id": $0.id, "top": $0.top, "head": $0.msg.head, "body": $0.msg.body] as [String: Any] }, "fleet": fleet, "ground": ground] as [String: Any]
}
func bandNow() -> Any {
    let b = m.band
    var d: [String: Any] = ["band": opt(b.band.map { ["lo": $0.lo, "hi": $0.hi] }), "mode": opt(b.mode), "name": opt(b.mode.map(core)), "on": b.on, "note": b.note(active: m.active), "picture": b.picture, "voiced": b.voiced]
    d["text"] = !b.on || b.text.isEmpty ? "" : ForcedReader.rows(b.mode) ? b.text.split(separator: "\n").suffix(4).joined(separator: "\n") : String(b.text.suffix(400)).replacingOccurrences(of: "\n", with: " ")
    d["likely"] = b.band == nil ? [] : modes(b.likely(m.visible))
    return d
}
let few = 24
var shownWhole = Set<String>()
func knownNow() -> Any {
    var l: [[String: Any]] = [], n = 0
    for (g, rows) in known.shown {
        for r in rows {
            n += r.list.count; guard l.count < 600 else { continue }
            let all = shownWhole.contains(r.id) || r.list.count <= few + 4, part = all ? r.list : Array(r.list.prefix(few))
            l.append(["id": r.id, "group": core(g.rawValue), "title": r.title, "place": r.place, "mode": r.mode.rawValue, "more": r.list.count - part.count,
                      "list": part.map { ["id": $0.id, "kHz": $0.kHz, "dial": $0.dial, "mode": $0.mode.rawValue, "label": knownLabel($0), "silent": known.silent.contains($0.id)] as [String: Any] }])
        }
    }
    let end = KnownFrequency.scheduleEnd.addingTimeInterval(-43200), f = DateFormatter(); f.locale = Lang.now.locale; f.setLocalizedDateFormatFromTemplate("dMMMMyyyy")
    return ["total": n, "search": known.search, "group": opt(known.group?.rawValue), "nowOnly": known.nowOnly, "timed": Date() < KnownFrequency.scheduleEnd, "note": tr(.knownNote, f.string(from: end)),
            "groups": KnownFrequency.Group.allCases.map { ["id": $0.rawValue, "name": core($0.rawValue)] }, "list": l] as [String: Any]
}
func catNow() -> Any {
    let c = m.cat, s = c.setup
    var kind = c.model == nil ? "" : "serial"; if case .net? = c.model?.family { kind = "net" }
    var d: [String: Any] = ["on": c.on, "live": c.live, "word": c.word, "fault": opt(c.fault), "kind": kind, "ports": c.ports, "models": c.models.map { ["id": $0.id, "name": core($0.name), "maker": $0.maker, "baud": $0.baud] as [String: Any] }]
    if case .failed = c.state { d["failed"] = true } else { d["failed"] = false }
    d["model"] = s.model; d["port"] = s.port; d["baud"] = s.baud; d["twoStops"] = s.twoStops; d["address"] = s.address; d["factory"] = opt(c.model?.address); d["lines"] = s.lines; d["host"] = s.host
    return d
}
func setupNow() -> Any {
    let p = Prefs.shared, s = m.spots.status
    func site(_ x: SpotStatus.Site) -> [String: Any] { ["active": x.active, "text": tr(.spotCount, x.sent, x.waiting), "problem": opt(x.problem.map(core))] }
    func check(_ c: Check) -> String { switch c { case .empty: return "empty"; case .partial: return "partial"; case .bad: return "bad"; case .good: return "good" } }
    var d: [String: Any] = ["call": p.call, "grid": p.grid, "rig": p.rig, "antenna": p.antenna, "callNote": p.callNote, "gridNote": p.gridNote, "callCheck": check(p.callCheck), "gridCheck": check(p.gridCheck)]
    d["spotOn"] = p.spotOn; d["spotPsk"] = p.spotPsk; d["spotWspr"] = p.spotWspr; d["psk"] = site(s.pskReporter); d["wspr"] = site(s.wsprnet)
    d["dial"] = m.dial.tune != nil; d["language"] = p.language.rawValue; d["look"] = p.look.rawValue; d["saveClips"] = m.saveClips; d["clipsMax"] = p.clipsMax
    d["fall"] = p.fallHeight; d["side"] = p.sideWidth; d["book"] = p.bookWidth; d["showBook"] = p.showBook
    return d
}

let sections: [String: () -> Any] = [
    "labels": {
        var d: [String: String] = [:]; for k in T.allCases { d["\(k)"] = Lang.now.text(k) }
        // every mode that can be imposed on a band, by family
        let all = ForcedReader.modes.map { g in ["group": core(g.group), "names": g.names.map { [$0, core($0)] }] as [String: Any] }
        return ["language": Lang.now.rawValue, "languages": Lang.allCases.map { ["id": $0.rawValue, "name": $0.name] }, "text": d, "modes": all] as [String: Any]
    },
    "state": stateNow, "tuning": tuningNow, "servers": serversNow, "messages": messagesNow, "planes": planesNow, "band": bandNow, "known": knownNow, "cat": catNow, "setup": setupNow,
    "meter": { ["level": fine(m.meter.level.rounded()), "smeter": fine(m.meter.smeter.rounded())] },
    "signals": { m.visible.map(signalNow) },
    "texts": {
        m.texts.list.map { e -> [String: Any] in
            ["id": e.id, "mode": core(e.mode), "hz": e.hz, "kHz": opt(e.kHz), "first": e.first, "text": String(e.text.suffix(20000)), "sure": e.certain, "qso": facts(e.qso), "hell": hell(e.hell), "live": m.signals.contains { $0.id == e.id && m.isActive($0) }]
        }
    },
    "voice": {
        let lines = m.spoken.suffix(300).map { s in ["id": s.id, "when": s.when, "text": s.text, "words": s.line.words.map { [$0.text, $0.sure < 0.3 ? "?" : ""] }] as [String: Any] }
        return ["total": m.spokenTotal, "languages": m.speechLanguages.map { l in ["id": l, "name": core(SpeechWriter.languages.first { $0.0 == l }?.1 ?? l)] }, "speech": m.speech, "lines": lines] as [String: Any]
    },
    "images": { ["total": m.images.total, "list": m.images.list.map { ["id": $0.id, "mode": core($0.mode), "when": $0.when, "kHz": opt($0.kHz), "width": $0.width, "height": $0.height, "rows": $0.rows, "done": $0.done] as [String: Any] }] as [String: Any] },
    "stations": {
        let rows = m.book.shown.map { s in ["id": s.id.uuidString, "call": s.call, "place": s.place, "how": s.how, "times": s.times, "sure": s.sure, "logged": s.logged] as [String: Any] }
        return ["total": m.book.list.count, "ticked": m.book.list.contains(where: \.logged), "problem": opt(m.book.problem), "rows": rows] as [String: Any]
    },
]
func watch(_ o: ObservableObjectPublisher, _ s: String...) { watching.append(o.sink { _ in if Thread.isMainThread { stale.formUnion(s) } else { DispatchQueue.main.async { stale.formUnion(s) } } }) }
watch(m.objectWillChange, "state", "signals", "texts", "voice", "setup", "band", "tuning"); watch(m.meter.objectWillChange, "meter"); watch(m.kiwi.objectWillChange, "tuning", "servers", "state"); watch(m.dial.objectWillChange, "tuning", "state", "setup")
watch(m.ft.objectWillChange, "messages"); watch(m.texts.objectWillChange, "texts"); watch(m.air.objectWillChange, "planes"); watch(m.images.objectWillChange, "images"); watch(m.book.objectWillChange, "stations")
watch(m.band.objectWillChange, "band"); watch(known.objectWillChange, "known"); watch(m.cat.objectWillChange, "cat", "tuning"); watch(m.spots.objectWillChange, "setup"); watch(Prefs.shared.objectWillChange, "setup", "servers")

func flush() {
    let s = stale; stale = []
    for k in s.sorted() {
        guard let v = sections[k]?(), let d = try? JSONSerialization.data(withJSONObject: ["section": k, "data": v] as [String: Any], options: [.sortedKeys]), d != last[k] else { continue }
        last[k] = d; Pipe.send("J", [d])
    }
    if m.waterfall.frame != fall, m.waterfall.width > 0 { fall = m.waterfall.frame; Pipe.send("W", [Pipe.numbers([UInt32(m.waterfall.width), UInt32(Waterfall.rows)]), m.waterfall.px.withUnsafeBytes { Data($0) }]) }
    for p in m.images.list where pictures[p.id] != p.rows * 2 + (p.done ? 1 : 0) {
        pictures[p.id] = p.rows * 2 + (p.done ? 1 : 0); let k = p.color ? 3 : 1, n = p.width * p.height; var o = [UInt8](repeating: 255, count: n * 4)
        for i in 0..<min(n, p.pixels.count / k) { for c in 0..<3 { o[4 * i + c] = p.pixels[k == 3 ? 3 * i + c : i] } }
        Pipe.send("I", [Pipe.numbers([UInt32(truncatingIfNeeded: p.id), UInt32(p.width), UInt32(p.height), UInt32(p.rows)]), Data(o)])
    }
}
func everything() { last = [:]; fall = -1; pictures = [:]; stale = Set(sections.keys) }

func act(_ c: [String: Any]) {
    let text = c["text"] as? String ?? "", value = (c["value"] as? NSNumber)?.doubleValue ?? 0, on = c["on"] as? Bool ?? false, mode = (c["mode"] as? String).flatMap { KiwiMode(rawValue: $0) }
    let signal = (c["id"] as? NSNumber).flatMap { i in m.signals.first { $0.id == i.intValue } }, station = (c["id"] as? String).flatMap { i in m.book.list.first { $0.id.uuidString == i } }
    far.picked = (c["path"] as? String).map { URL(fileURLWithPath: $0) }
    switch c["do"] as? String {
    case "hello": everything()
    case "inputs":
        far.mic.list = (c["list"] as? [[String: String]] ?? []).compactMap { d in d["id"].map { SoundInput(id: $0, name: d["name"] ?? $0) } }; far.mic.usual = c["usual"] as? String
        far.mic.onChange?(); stale.insert("state")
    case "fault": far.mic.onFault?(text.isEmpty ? nil : text)
    case "input": m.deviceID = text
    case "listen": m.listen()
    case "stop": m.stop()
    case "clear": m.reset()
    case "open": m.openFile()
    case "export": m.export()
    case "adif": m.book.export()
    case "saveAir": m.air.save()
    case "airOnly": m.air.only = (c["id"] as? NSNumber)?.intValue
    case "airTune": if m.onKiwi { m.kiwi.apply(value, .usb); if !m.listening { m.listen() } }
    case "openClips": m.openClips()
    case "rename": if let s = signal { m.rename(s, text) }
    case "attempt": if let s = signal { m.band.attempt(s, text) }
    case "record": m.record()
    case "records": m.showRecordings()
    case "channel": if let v = ChannelChoice(rawValue: text) { m.channel = v }
    case "sound": m.soundOn = on
    case "monitor": m.monitorOn = on
    case "play": m.playOn = on
    case "digital": m.digitalOn = on
    case "volume": m.volume = value
    case "unknown": m.showUnknown = on
    case "clips": m.saveClips = on
    case "onlyCQ": m.ft.onlyCQ = on
    case "find": m.ft.find = text
    case "choose": m.choose(signal?.id, spot: (c["spot"] as? NSNumber)?.doubleValue)
    case "everything": m.hearAll()
    case "step": m.step(value)
    case "stepSize": if m.onKiwi { m.kiwi.step = value } else { m.dial.step = value }
    case "frequency":        // what the user wrote, for the source in use
        if m.onKiwi { m.kiwi.freqText = text; m.kiwi.commitFreq() } else { m.dial.text = text; m.dial.commit() }
    case "preset": m.dial.pick(value)
    case "low": m.kiwi.tune.lo = value
    case "high": m.kiwi.tune.hi = value
    case "gain": m.kiwi.tune.gain = c["value"] is NSNumber ? value : nil
    case "ppm": m.kiwi.tune.ppm = Int(value)
    case "profile": m.kiwi.pickBand?(text)
    case "stick": if let s = m.kiwi.sticks.first(where: { $0.url == text }) { m.use(s) }
    case "mode": if let mode { if m.onKiwi { m.kiwi.tune.mode = mode } else { m.dial.mode = mode } }
    case "servers": if let k = KiwiTune.Kind(rawValue: text) { m.kiwi.kind = k }; m.kiwi.load(force: on)
    case "search": m.kiwi.search = text
    case "server": m.kiwi.choose(text, c["name"] as? String ?? text); if !m.onKiwi { m.deviceID = Model.kiwiID }
    case "band":
        if let s = signal { m.band.pick(s) } else if let lo = (c["lo"] as? NSNumber)?.doubleValue, let hi = (c["hi"] as? NSNumber)?.doubleValue { m.band.pick(BandModel.Band(lo: lo, hi: hi), mode: c["name"] as? String) }
    case "bandMode": m.band.mode = text.isEmpty ? nil : text; m.band.changed()
    case "bandGo": m.band.go()
    case "bandStop": m.band.halt()
    case "bandClose": m.band.close()
    case "bandMove":       // the edges corrected: what is being read starts again
        if let lo = (c["lo"] as? NSNumber)?.doubleValue, let hi = (c["hi"] as? NSNumber)?.doubleValue { m.band.band = m.band.clip(BandModel.Band(lo: min(lo, hi), hi: max(lo, hi))); m.band.changed() }
    case "stationsFind": m.book.find = text
    case "stationFix": if let s = station { m.book.rename(s, text) }
    case "logged": if let s = station { m.book.setLogged(s, on) }
    case "forget": if let s = station { m.book.remove(s) }
    case "forgetAll": m.book.clear()
    case "speech":         // the languages the window can transcribe
        SpeechWriter.outside = FarVoice.ask; SpeechWriter.outsideLanguages = c["languages"] as? [String] ?? []; m.lookForSpeech()
    case "speechUse": m.speech = text
    case "spoken":
        let w = (c["words"] as? [[String: Any]] ?? []).compactMap { d in (d["text"] as? String).map { SpokenLine.Word(text: $0, sure: (d["sure"] as? NSNumber)?.doubleValue ?? 0) } }
        FarVoice.came((c["id"] as? NSNumber)?.intValue ?? 0, w.isEmpty ? nil : (c["language"] as? String ?? "", w))
    case "clearPlanes": m.clearAir()
    case "language": if let l = Lang(rawValue: text) { Prefs.shared.language = l; known.refresh(); everything() }
    case "look": if let l = Prefs.Look(rawValue: text) { Prefs.shared.look = l }
    case "call": Prefs.shared.call = Check.tidyCall(text)
    case "grid": Prefs.shared.grid = Check.tidyGrid(text)
    case "rig": Prefs.shared.rig = text
    case "antenna": Prefs.shared.antenna = text
    case "report": Prefs.shared.spotOn = on
    case "reportPsk": Prefs.shared.spotPsk = on
    case "reportWspr": Prefs.shared.spotWspr = on
    case "clipsMax": Prefs.shared.clipsMax = Int(value)
    case "layout":         // only what is named changes
        func n(_ k: String) -> Double? { (c[k] as? NSNumber)?.doubleValue }
        if let v = n("fall") { Prefs.shared.fallHeight = v }; if let v = n("side") { Prefs.shared.sideWidth = v }; if let v = n("book") { Prefs.shared.bookWidth = v }; if let v = c["showBook"] as? Bool { Prefs.shared.showBook = v }
    case "known": known.nowOnly = on; let g = (c["group"] as? String).flatMap { KnownFrequency.Group(rawValue: $0) }; if g != known.group { known.group = g }; if text != known.search { known.search = text }
    case "knownLook": known.refresh()
    case "knownMore": shownWhole.insert(text); stale.insert("known")
    case "knownGo": if let f = KnownFrequency.all.first(where: { $0.id == text }) { m.go(f) }
    case "catLook": m.cat.refresh()
    case "catOn": m.cat.on = on
    case "catAdd": m.cat.add()
    case "cat":        // only what is named changes
        var s = m.cat.setup; func n(_ k: String) -> Int? { (c[k] as? NSNumber)?.intValue }
        if let v = c["model"] as? String { s.model = v }; if let v = c["port"] as? String { s.port = v }; if let v = c["host"] as? String { s.host = v }
        if let v = n("baud") { s.baud = v }; if let v = n("address") { s.address = v }; if let v = c["twoStops"] as? Bool { s.twoStops = v }; if let v = c["lines"] as? Bool { s.lines = v }
        m.cat.setup = s
    default: tell("unknown", ["do": opt(c["do"])])
    }
}
Pipe.listen({ k, d in
    if k == "A" { far.mic.heard(d) }
    else if k == "J", let c = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { DispatchQueue.main.async { act(c) } }
}, end: { DispatchQueue.main.async { m.stop(); exit(0) } })
known.refresh(); everything()
let beat = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in flush() }
RunLoop.main.run()
