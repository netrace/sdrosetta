import Foundation
import Observing
import ModeCore
import AppCore

// The app without its window, which is another program: Windows starts this one and talks to it through standard input and output (`Pipe`).
// What is to be shown goes out one section at a time and only when it changes; commands come in. It ends when the window closes the pipe.
// `--trial`: a folder of its own, and nothing is ever reported to the sites.

Machine.host = Far.shared
let far = Far.shared, m = Model(), known = KnownModel()
var watching: [AnyCancellable] = [], stale = Set<String>(), last: [String: Data] = [:], fall = -1, pictures: [Int: Int] = [:]

func opt(_ v: Any?) -> Any { v ?? NSNull() }
func fine(_ v: Double) -> Any { v.isFinite ? v : NSNull() }
let sections: [String: () -> Any] = [
    "labels": {
        var d: [String: String] = [:]; for k in T.allCases { d["\(k)"] = Lang.now.text(k) }
        return ["language": Lang.now.rawValue, "languages": Lang.allCases.map { ["id": $0.rawValue, "name": $0.name] }, "text": d] as [String: Any]
    },
    "state": {
        ["listening": m.listening, "active": m.active, "file": opt(m.fileName), "linked": m.linked, "network": m.onKiwi, "message": opt(m.message.map(core)), "input": m.deviceID,
         "inputs": m.devices.map { ["id": $0.id, "name": $0.name] }, "channel": m.channel.rawValue, "sound": m.soundOn, "digital": m.digitalOn, "volume": m.volume, "showUnknown": m.showUnknown,
         "passband": fine(m.passband), "lo": ModeDetector.specLow, "hi": ModeDetector.specHigh, "time": fine(m.time.rounded()), "tuned": opt(m.tuned.map { ["kHz": $0.kHz, "mode": $0.mode.rawValue, "label": $0.label] as [String: Any] }),
         "watched": opt(m.watched), "recording": m.recording != nil] as [String: Any]
    },
    "meter": { ["level": fine(m.meter.level.rounded()), "smeter": fine(m.meter.smeter.rounded())] },
    "tuning": {
        let k = m.kiwi, d = m.dial
        return ["network": ["kind": k.tune.kind.rawValue, "url": k.tune.url, "name": k.tune.name, "kHz": k.tune.kHz, "text": k.freqText, "mode": k.tune.mode.rawValue, "step": k.step, "now": opt(k.now), "closed": k.closed, "ready": k.tune.base != nil] as [String: Any],
                "radio": ["text": d.text, "bad": d.bad, "mode": d.mode.rawValue, "step": d.step, "cat": d.send != nil] as [String: Any], "modes": KiwiMode.allCases.map(\.rawValue)] as [String: Any]
    },
    "servers": {
        let k = m.kiwi
        let l: [[String: Any]] = k.kind == .kiwi ? k.found.prefix(300).map { ["url": $0.url, "name": $0.name, "place": $0.place, "free": $0.free, "max": $0.max, "snr": $0.snr] }
            : k.kind == .stick ? k.sticks.map { ["url": $0.url, "name": $0.name] } : k.foundWeb.prefix(300).map { ["url": $0.server.url, "name": $0.server.name, "km": opt($0.km)] }
        return ["kind": k.kind.rawValue, "search": k.search, "loading": k.loading, "error": opt(k.listError), "typed": opt(k.typed), "list": l] as [String: Any]
    },
    "signals": {
        m.visible.map { s -> [String: Any] in
            let h = s.hit, on = m.isActive(s)
            return ["id": s.id, "mode": core(h.mode), "name": opt(m.names[s.id]), "center": h.center, "lo": h.lo, "hi": h.hi, "sure": h.certainty.rawValue, "label": h.certainty.label, "detail": core(h.detail),
                    "text": String(s.log.suffix(400)), "snr": fine(h.snr.rounded()), "count": s.count, "on": on, "ago": on ? "" : m.ago(s), "kHz": opt(m.tuned?.radio(h.center))]
        }
    },
    "messages": {
        let me = Prefs.shared.goodCall
        return ["total": m.ft.total, "modes": m.ft.modes, "onlyCQ": m.ft.onlyCQ, "rows": m.ft.shown.suffix(500).map { ["id": $0.id.uuidString, "when": $0.when, "mode": core($0.mode), "snr": opt($0.snr), "hz": $0.freq, "text": $0.said, "from": opt($0.from), "cq": $0.cq, "me": $0.calls(me), "sure": $0.checked] as [String: Any] }] as [String: Any]
    },
    "texts": { m.texts.list.map { ["id": $0.id, "mode": core($0.mode), "hz": $0.hz, "kHz": opt($0.kHz), "first": $0.first, "text": String($0.text.suffix(20000)), "sure": $0.certain, "from": opt($0.qso.from), "to": opt($0.qso.to)] as [String: Any] } },
    "voice": { ["languages": m.speechLanguages.map { l in ["id": l, "name": core(SpeechWriter.languages.first { $0.0 == l }?.1 ?? l)] }, "speech": m.speech, "lines": m.spoken.suffix(300).map { ["id": $0.id, "when": $0.when, "text": $0.text] as [String: Any] }] as [String: Any] },
    "planes": { ["text": m.air.log.suffix(200).map(\.text), "fleet": m.air.fleet.count] as [String: Any] },
    "images": { m.images.list.map { ["id": $0.id, "mode": core($0.mode), "when": $0.when, "kHz": opt($0.kHz), "width": $0.width, "height": $0.height, "rows": $0.rows, "done": $0.done] as [String: Any] } },
    "stations": {
        let f = ISO8601DateFormatter()
        return ["total": m.book.list.count, "problem": opt(m.book.problem), "rows": m.book.shown.map { ["id": $0.id.uuidString, "call": $0.call, "mode": $0.submode ?? $0.mode, "kHz": opt($0.kHz), "band": opt(StationBook.band($0.kHz)), "last": f.string(from: $0.last), "times": $0.times, "sure": $0.sure, "logged": $0.logged, "grid": opt($0.grid)] as [String: Any] }] as [String: Any]
    },
    "band": {
        let b = m.band
        var s = "", found: Any = NSNull(); if case .reading(let r) = b.state { s = "reading"; found = core(r) } else { s = "searching" }
        return ["band": opt(b.band.map { ["lo": $0.lo, "hi": $0.hi] }), "mode": opt(b.mode), "on": b.on, "state": s, "found": found, "text": b.text, "likely": b.band == nil ? [] : b.likely(m.signals).prefix(8).map { ["mode": $0.mode, "name": core($0.mode), "heard": $0.heard] as [String: Any] }] as [String: Any]
    },
    "known": {
        var l: [[String: Any]] = [], n = 0
        for (g, rows) in known.shown { for r in rows { for f in r.list { n += 1; if l.count < 400 { l.append(["id": f.id, "group": core(g.rawValue), "title": r.title, "place": r.place, "label": knownLabel(f), "kHz": f.kHz, "mode": f.mode.rawValue, "silent": known.silent.contains(f.id)]) } } } }
        return ["total": n, "search": known.search, "group": opt(known.group?.rawValue), "nowOnly": known.nowOnly, "groups": KnownFrequency.Group.allCases.map { ["id": $0.rawValue, "name": core($0.rawValue)] }, "list": l] as [String: Any]
    },
    "cat": {
        let c = m.cat, s = c.setup
        var kind = "serial"; if case .net? = c.model?.family { kind = "net" }
        return ["on": c.on, "live": c.live, "word": c.word, "fault": opt(c.fault), "kind": kind, "ports": c.ports, "models": c.models.map { ["id": $0.id, "name": $0.name, "maker": $0.maker, "baud": $0.baud] as [String: Any] },
                "model": s.model, "port": s.port, "baud": s.baud, "twoStops": s.twoStops, "address": s.address, "factory": opt(c.model?.address), "lines": s.lines, "host": s.host] as [String: Any]
    },
    "setup": {
        let p = Prefs.shared
        return ["call": p.call, "grid": p.grid, "spotOn": p.spotOn, "spotPsk": p.spotPsk, "spotWspr": p.spotWspr, "language": p.language.rawValue, "look": p.look.rawValue, "saveClips": m.saveClips, "goodCall": p.goodCall != nil, "goodGrid": p.goodGrid != nil] as [String: Any]
    },
]
func watch(_ o: ObservableObjectPublisher, _ s: String...) { watching.append(o.sink { _ in if Thread.isMainThread { stale.formUnion(s) } else { DispatchQueue.main.async { stale.formUnion(s) } } }) }
watch(m.objectWillChange, "state", "signals", "voice", "setup", "band"); watch(m.meter.objectWillChange, "meter"); watch(m.kiwi.objectWillChange, "tuning", "servers", "state"); watch(m.dial.objectWillChange, "tuning", "state")
watch(m.ft.objectWillChange, "messages"); watch(m.texts.objectWillChange, "texts"); watch(m.air.objectWillChange, "planes"); watch(m.images.objectWillChange, "images"); watch(m.book.objectWillChange, "stations")
watch(m.band.objectWillChange, "band"); watch(known.objectWillChange, "known"); watch(m.cat.objectWillChange, "cat"); watch(Prefs.shared.objectWillChange, "setup")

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
    case "record": m.record()
    case "records": m.showRecordings()
    case "channel": if let v = ChannelChoice(rawValue: text) { m.channel = v }
    case "sound": m.soundOn = on
    case "digital": m.digitalOn = on
    case "volume": m.volume = value
    case "unknown": m.showUnknown = on
    case "clips": m.saveClips = on
    case "onlyCQ": m.ft.onlyCQ = on
    case "find": m.ft.find = text
    case "choose": m.choose(signal?.id)
    case "everything": m.hearAll()
    case "step": m.step(value)
    case "stepSize": if m.onKiwi { m.kiwi.step = value } else { m.dial.step = value }
    case "frequency":        // what the user wrote, for the source in use
        if m.onKiwi { m.kiwi.freqText = text; m.kiwi.commitFreq() } else { m.dial.text = text; m.dial.commit() }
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
    case "call": Prefs.shared.call = text
    case "grid": Prefs.shared.grid = text
    case "report": Prefs.shared.spotOn = on
    case "known": known.nowOnly = on; let g = (c["group"] as? String).flatMap { KnownFrequency.Group(rawValue: $0) }; if g != known.group { known.group = g }; if text != known.search { known.search = text }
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
