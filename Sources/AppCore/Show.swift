import Foundation
import ModeCore

// What every window says in the same way: one line for what is going on, one for what is written in a box, and where the content of a mode is to be found.

package enum Contents {
    /// Modes that give one message per row, on the Messages page.
    package static func asMessages(_ m: String) -> Bool {
        ["FT8", "FT4", "WSPR", "JT65", "JT9", "DSC", "ALE 2G", "SELCAL", "CHU", "Selcall HF", "IBP", "DMR", "C4FM", "D-STAR", "NXDN", "P25", "M17", "POCSAG", "AIS", "RS41", "M10", "M20", "DFM", "iMet", "VDL2", "LRPT", "FLEX", "dPMR", "TETRA", "EDACS", "MPT1327", "RDS", "UAT", "Inmarsat-C", "ARDOP", "MSK144", "ACARS", "ADS-B", "TPMS", "Sensore", "LoRa", "LoRaWAN", "LoRa APRS", "Meshtastic"].contains(m) || ["JS8", "FST4", "JT4", "Q65", "Packet"].contains { m.hasPrefix($0) }
    }
    /// The width shown for a signal: what it occupies in the audio, unless that says nothing of the signal.
    /// DRM is wider than what is heard and its width is written only in its fast access channel, not read yet (#39, #45): none is shown.
    package static func width(_ h: Hit) -> Double? { h.mode == "DRM" ? nil : max(1, h.hi - h.lo) }
    /// The centre of a signal in the audio, as shown and turned into a radio frequency: the centre of the channel when the signal gives it.
    /// DRM is heard only in part: without its reference frequency the middle of what is heard would be a false centre, and none is shown.
    package static func centre(_ h: Hit) -> Double? { h.reference ?? (h.mode == "DRM" ? nil : h.center) }
    /// The page where the content of a mode ends up, if it has one.
    package static func home(_ m: String) -> String? {
        if m == "HFDL" { return "air" }; if asMessages(m) { return "messages" }; if m.hasPrefix("FreeDV") || m.hasPrefix("Voce") { return "voice" }
        if m.hasPrefix("SSTV") || m.hasPrefix("Meteofax") || m == "LRPT" { return "images" }
        return Streamed.has(m) || ["CW", "RTTY", "PSK", "QPSK", "NAVTEX", "STANAG 4", "Feld Hell"].contains { m.hasPrefix($0) } ? "texts" : nil
    }
    /// Data read from a text: guesses, the original text is always shown too.
    package static func facts(_ q: Qso) -> [(String, String)] {
        let all: [(String, String?)] = [(tr(.qsoFrom), q.from), (tr(.qsoTo), q.to), (tr(.qsoName), q.name), ("QTH", q.qth), ("RST", q.rst)]
        return all.compactMap { k, v in v.map { (k, $0) } }
    }
}

package struct Status {
    package enum Kind: String { case fault, narrow, clips, file, listening, stopped; package var warning: Bool { self == .fault || self == .narrow || self == .clips } }
    package let text: String, kind: Kind
}

extension Model {
    /// One line at the bottom: problems and warnings, otherwise what is going on.
    package var status: Status {
        if let m = message { return Status(text: core(m), kind: .fault) }
        if active, passband > 0, passband < 1200, !(onKiwi && tuned?.mode == .cw) { return Status(text: tr(.narrow, Int(passband / 10) * 10), kind: .narrow) }
        if let p = clipProblem { return Status(text: core(p), kind: .clips) }
        if let f = fileName { return Status(text: tr(.readingFile, f), kind: .file) }
        if listening { return Status(text: onKiwi && !linked ? tr(.connecting) : tr(.listening), kind: .listening) }
        return Status(text: tr(.stopped), kind: .stopped)
    }
    /// In place of the signals, while there are none.
    package var signalHint: String { listening && onKiwi && !linked ? tr(.connecting) : active ? tr(.waitSignals) : tr(.pressListen) }
    /// What usually transmits here, if the receiver is near a known frequency.
    package func usually(_ h: Hit) -> String? {
        guard onKiwi, let t = tuned else { return nil }
        let l = KnownFrequency.near(Contents.centre(h).flatMap(t.radio) ?? t.kHz)
        return l.isEmpty ? nil : l.map { core($0.name) }.joined(separator: " · ")
    }
}

extension BandModel {
    package func note(active: Bool) -> String {
        guard on else { return active ? tr(.bandHint) : tr(.bandIdle) }
        if picture { return tr(.bandPicture) }
        if voiced { return mute ? tr(.speechOff) : text.isEmpty ? tr(.bandVoice) : "" }
        switch state {
        case .searching: return mode == nil ? tr(.bandLooking) : tr(.bandTrying, core(mode!))
        case .reading(let m): return text.isEmpty ? tr(.bandNoText, core(m)) : mode == nil ? tr(.bandFound, core(m)) : ""
        case .noReader(let m): return tr(.bandNoReader, core(m))
        }
    }
}

extension Prefs {
    package var callNote: String {
        switch callCheck {
        case .empty: return tr(.callEmpty)
        case .partial: return tr(.callPartial)
        case .bad: return tr(.callBad)
        case .good: return SpokenCalls.country(call).map(core) ?? tr(.wellWritten)
        }
    }
    package var gridNote: String {
        switch gridCheck {
        case .empty: return tr(.gridEmpty)
        case .partial: return tr(.gridPartial)
        case .bad: return tr(.gridBad)
        case .good: return Locator.center(grid).map { tr(.gridGood, num(abs($0.lat), 2) + "° " + ($0.lat < 0 ? "S" : "N"), num(abs($0.lon), 2) + "° " + ($0.lon < 0 ? tr(.west) : "E")) } ?? tr(.wellWritten)
        }
    }
}

extension Station {
    /// Country, and distance when both locators are known.
    package var place: String {
        let far = Prefs.shared.goodGrid.flatMap { g in grid.flatMap { Locator.km(g, $0) } }.map { "\($0) km" }
        return [SpokenCalls.country(call).map(core), far].compactMap { $0 }.joined(separator: " · ")
    }
    private static func clock(_ s: String) -> DateFormatter { let f = DateFormatter(); f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = s; return f }
    private static let day = clock("dd/MM HH:mm'z'")
    private static let hour = clock("HH:mm'z'")
    /// Mode, frequency, time and locator.
    package var how: String { [submode ?? mode, kHz.map { num($0, 1) + " kHz" }, (Date().timeIntervalSince(last) < 43200 ? Self.hour : Self.day).string(from: last), grid].compactMap { $0 }.joined(separator: " · ") }
}
