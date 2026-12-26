import Foundation

/// Lingue dell'interfaccia. Per aggiungerne una: una voce qui, un file in `Lingue/` come `Inglese.swift`
/// e la riga in `text` e `core`. Se manca un testo il compilatore si ferma e dice quale.
enum Lang: String, CaseIterable, Identifiable {
    case it, en
    var id: String { rawValue }
    var name: String { switch self { case .it: "Italiano"; case .en: "English" } }
    var locale: Locale { switch self { case .it: Locale(identifier: "it_IT"); case .en: Locale(identifier: "en_GB") } }
    func text(_ k: T) -> String { switch self { case .it: italiano(k); case .en: inglese(k) } }
    /// Testi che arrivano già scritti in italiano dal motore (dettagli dei modi, errori, paesi).
    var core: CoreWords? { switch self { case .it: nil; case .en: ingleseMotore } }

    /// Quella in uso: la cambia solo `Prefs`.
    static var now = Lang.it
}

/// Il testo `k` nella lingua scelta; gli argomenti prendono il posto di %@, nell'ordine o con %1$@.
func tr(_ k: T, _ a: CVarArg...) -> String {
    let s = Lang.now.text(k)
    return a.isEmpty ? s : String(format: s, arguments: a.map { $0 as? String ?? "\($0)" })
}

/// Traduzione dei testi del motore: frasi intere, più quelle con parti variabili ($1, $2…).
struct CoreWords {
    let words: [String: String], patterns: [(NSRegularExpression, String)]
    init(_ w: [String: String], _ p: [(String, String)]) {
        words = w; patterns = p.map { (try! NSRegularExpression(pattern: "^" + $0.0 + "$"), $0.1) }
    }
    func read(_ s: String) -> String {
        if let w = words[s] { return w }
        for (r, out) in patterns {
            guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { continue }
            var o = out
            for i in 1..<max(1, m.numberOfRanges) { o = o.replacingOccurrences(of: "$\(i)", with: Range(m.range(at: i), in: s).map { read(String(s[$0])) } ?? "") }
            return o
        }
        return s        // meglio in italiano che niente
    }
}
private var known: [String: String] = [:], knownLang = Lang.it
/// Un testo del motore nella lingua scelta. Si usa solo dal filo dell'interfaccia.
func core(_ s: String) -> String {
    guard let c = Lang.now.core, !s.isEmpty else { return s }
    if knownLang != Lang.now || known.count > 500 { known = [:]; knownLang = Lang.now }
    if let k = known[s] { return k }
    let r = c.read(s); known[s] = r; return r
}
/// Un numero scritto come si usa nella lingua scelta.
func num(_ v: Double, _ digits: Int = 0) -> String { v.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(Lang.now.locale)) }

/// Tutti i testi dell'interfaccia. Le parole stanno in `Lingue/`, una riga per testo.
enum T: CaseIterable {
    // pagine e finestra
    case contents, messages, texts, voice, planes, images, signals, newItems, stations, showStations, hideStations, gripFall, gripSide
    case gripBook, fallLabel, showSignal
    // comandi
    case listen, stop, listenHelp, stopHelp, input, choose, kiwiInput, channel, channelMix, channelLeft, channelRight, smeterHelp, levelHelp
    case tooLoud, save, cancel, search, none, now, secondsAgo, minutesAgo, copyAll, copyText
    // menu
    case menuOpen, menuSave, menuAdif, menuClips, menuRecords, record, recordStop, recordHelp, recordDone, menuRadio, menuClear, menuTune, showUnknown
    // barra in basso
    case stopped, listening, connecting, readingFile, narrow, clipsKept, noClips, clipsOff, openClips
    // segnali
    case waitSignals, pressListen, nStations, sureNo, sureMaybe, sureYes, nameSignal, nameHelp, yourName, whichMode, whichModeHint
    case whichModeText, signalGone, signalGoneText, center, onAir, width, in25k, stationsHeard, lastHeard, seeMessages
    // messaggi
    case onlyCQ, fileTime, copyShown, copyMessage, copyThis, utc, message, uncertain, noMessages, noMessagesText
    // testi
    case textsNote, receiving, noTexts, noTextsText, qsoFrom, qsoTo, qsoName, qsoHelp, hellLabel, hellHelp, copyImage
    // voce
    case voiceNote, speechLanguage, speechAuto, speechNone, speechHelp, noSpeech, noSpeechText, speechOff, speechOffText, hearing, noVoice
    case noVoiceText
    // aerei
    case planesNote, clearPlanes
    // immagini
    case noImages, noImagesText, arriving, imageLabel, saveImage
    // nominativi
    case exportShort, exportHelp, onlyTicked, emptyStations, emptyStationsAsk, emptyStationsText, empty, noStations, noStationsText
    case fixCall, callsign, workedWith, tickHelp, toCheck, toCheckHelp, timesHelp, copyCall, fix, removeStation, removeAsk, remove, stationsNotSaved
    // KiwiSDR
    case chooseReceiver, tuneHelp, frequency, step, stepDown, stepUp, stepHelp, mode, filter, cwFilter, fmFilter, lowCut, highCut
    case monitor, monitorHelp, volume, receiver, noneChosen, searchReceiver, refreshList, useAddress, loadingList, freeOf, full, timed
    case oneReceiver, manyReceivers, receiversNote, listFailed, badAnswer, nowSilent, nowFull, browserOnly, nowFree, maxApps
    // frequenze note
    case known, knownOpen, knownSearch, knownGroup, knownAll, knownNote, knownNone, knownNoneText, knownTune, usually, usuallyHelp
    // messaggi di errore
    case audioError, inputLost, audioDenied, pickKiwi, pickInput, noClipForName, fileUnreadable, exportVoice
    // impostazioni
    case about, madeBy, freeSoftware, creditsButton, licenseButton
    case tabGeneral, tabStation, tabListen, tabClips, tabSpots, language, languageNote, look, lookAuto, lookLight, lookDark, locator
    case stationNote, rig, antenna, antennaHint, wellWritten, callEmpty, callPartial, callBad, gridEmpty, gridPartial, gridBad, gridGood
    case west, soundCard, saveClips, clipsMax, clipsNote, clipsNow, openFolder, spotOn, spotNote, spotMissing, spotNoSite, goStation, sites, pskNote
    case wsprNote, spotState, spotKiwi, spotNoDial, spotCount
    // banda scelta a mano
    case bandLabel, bandNone, bandHint, bandIdle, bandPicture, bandLooking, bandTrying, bandNoText, bandFound, bandNoReader, bandFrom
    case bandTo, bandMode, bandAuto, bandStart, bandStop, bandOpen, bandClose, bandFrom1, bandFromHelp
    case digitalVoice, digitalVoiceHelp
    case likelyTitle, likelyGroup, likelyMenu, likelyHeard, likelyWidth, likelyNote
    // frequenza della radio
    case dialTitle, dialEmpty, dialNote, dialBad, dialUse
}
