import Foundation

/// Interface languages. To add one: an entry here, a file in `Languages/` like `English.swift`
/// and its line in `text` and `core`. If a text is missing the compiler stops and says which.
package enum Lang: String, CaseIterable, Identifiable {
    case it, en
    package var id: String { rawValue }
    package var name: String { switch self { case .it: "Italiano"; case .en: "English" } }
    package var locale: Locale { switch self { case .it: Locale(identifier: "it_IT"); case .en: Locale(identifier: "en_GB") } }
    package func text(_ k: T) -> String { switch self { case .it: italiano(k); case .en: inglese(k) } }
    /// Texts that arrive already written in Italian from the engine (mode details, errors, countries).
    package var core: CoreWords? { switch self { case .it: nil; case .en: ingleseMotore } }

    /// The one in use: only `Prefs` changes it.
    package static var now = Lang.it
}

/// Text `k` in the chosen language; the arguments take the place of %@, in order or with %1$@.
package func tr(_ k: T, _ a: CVarArg...) -> String {
    let s = Lang.now.text(k)
    return a.isEmpty ? s : String(format: s, arguments: a.map { $0 as? String ?? "\($0)" })
}

/// Translation of the engine's texts: whole sentences, plus those with variable parts ($1, $2…).
package struct CoreWords {
    package let words: [String: String], patterns: [(NSRegularExpression, String)]
    /// Pairs and not a dictionary: a text written twice by mistake would close the app (it happened in 3.0, in English only).
    package init(_ w: KeyValuePairs<String, String>, _ p: [(String, String)]) {
        words = Dictionary(w.map { ($0.key, $0.value) }, uniquingKeysWith: { a, _ in a }); patterns = p.map { (try! NSRegularExpression(pattern: "^" + $0.0 + "$"), $0.1) }
    }
    package func read(_ s: String) -> String {
        if let w = words[s] { return w }
        for (r, out) in patterns {
            guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { continue }
            var o = out
            for i in 1..<max(1, m.numberOfRanges) { o = o.replacingOccurrences(of: "$\(i)", with: Range(m.range(at: i), in: s).map { read(String(s[$0])) } ?? "") }
            return o
        }
        return s        // better in Italian than nothing
    }
}
private var known: [String: String] = [:], knownLang = Lang.it
/// A text from the engine in the chosen language. Used only from the interface thread.
package func core(_ s: String) -> String {
    guard let c = Lang.now.core, !s.isEmpty else { return s }
    if knownLang != Lang.now || known.count > 500 { known = [:]; knownLang = Lang.now }
    if let k = known[s] { return k }
    let r = c.read(s); known[s] = r; return r
}
/// A number written as is customary in the chosen language.
package func num(_ v: Double, _ digits: Int = 0) -> String { v.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(Lang.now.locale)) }

/// All the interface texts. The words are in `Languages/`, one line per text.
package enum T: CaseIterable {
    // pages and window
    case contents, messages, texts, voice, planes, images, signals, newItems, stations, showStations, hideStations, gripFall, gripSide
    case gripBook, fallLabel, showSignal
    // commands
    case listen, stop, listenHelp, stopHelp, input, choose, kiwiInput, kiwiShort, channel, channelMix, channelLeft, channelRight, smeterHelp, levelHelp
    case tooLoud, save, cancel, search, none, now, secondsAgo, minutesAgo, copyAll, copyText
    // menu
    case menuOpen, menuSave, menuAdif, menuClips, menuRecords, record, recordStop, recordHelp, recordDone, menuRadio, menuClear, menuTune, showUnknown
    // bottom bar
    case stopped, listening, connecting, readingFile, narrow, clipsKept, noClips, clipsOff, openClips
    // signals
    case waitSignals, pressListen, nStations, sureNo, sureMaybe, sureYes, nameSignal, nameHelp, yourName, whichMode, whichModeHint
    case whichModeText, signalGone, signalGoneText, center, onAir, width, in25k, stationsHeard, lastHeard, seeMessages
    // messages
    case onlyCQ, fileTime, copyShown, copyMessage, copyThis, utc, message, uncertain, noMessages, noMessagesText, waitWspr, waitWsprText
    // texts
    case centred, waitNavtex, waitNavtexText, textsNote, receiving, noTexts, noTextsText, qsoFrom, qsoTo, qsoName, qsoHelp, hellLabel, hellHelp, copyImage
    // voice
    case voiceNote, speechLanguage, speechAuto, speechNone, speechHelp, noSpeech, noSpeechText, noSpeechMac, speechOff, speechOffText, hearing, noVoice
    case noVoiceText
    // aircraft
    case planesNote, clearPlanes
    // images
    case noImages, noImagesText, arriving, imageLabel, saveImage
    // callsigns
    case exportShort, exportHelp, onlyTicked, emptyStations, emptyStationsAsk, emptyStationsText, empty, noStations, noStationsText
    case fixCall, callsign, workedWith, tickHelp, toCheck, toCheckHelp, timesHelp, copyCall, fix, removeStation, removeAsk, remove, stationsNotSaved
    // KiwiSDR
    case chooseReceiver, tuneHelp, frequency, step, stepDown, stepUp, stepHelp, mode, lowCut, highCut
    case monitor, monitorHelp, volume, receiver, noneChosen, searchReceiver, refreshList, useAddress, loadingList, freeOf, full, timed
    case oneReceiver, manyReceivers, receiversNote, listFailed, badAnswer, nowSilent, nowFull, browserOnly, nowFree, maxApps
    case band, bandSwitch, bandShared, bandAlone, bandLater, openNote, webNote
    case gain, gainAuto, gainHelp, crystal, crystalHelp, noStick, tcpAddress, stickNote, stickInput, freqHelp
    // known frequencies
    case known, knownOpen, knownSearch, knownGroup, knownAll, knownNote, knownNone, knownNoneText, knownTune, knownNow, knownNowHelp, knownMore, knownIrregular, knownSilent, knownFar, usually, usuallyHelp
    // error messages
    case audioError, soundStuck, inputLost, audioDenied, pickKiwi, pickInput, noClipForName, fileUnreadable, exportVoice
    // settings
    case about, madeBy, freeSoftware, creditsButton, licenseButton
    // updates
    case updLook, updAuto, updQuiet, updReady, updReadyHelp, updNote, updHave, updFound, updNews, updInstall, updInstallHelp, updRecording, updSkip
    case updLoading, updInstalling, updNone, updNoneText, updNoAnswer, updNoAnswerText, updNoLoad, updBad, updOldMac
    case tabGeneral, tabStation, tabListen, tabClips, tabSpots, language, languageNote, look, lookAuto, lookLight, lookDark, locator
    case stationNote, rig, antenna, antennaHint, wellWritten, callEmpty, callPartial, callBad, gridEmpty, gridPartial, gridBad, gridGood
    case west, soundCard, saveClips, clipsMax, clipsNote, clipsNow, openFolder, spotOn, spotNote, spotMissing, spotNoSite, goStation, sites, pskNote
    case wsprNote, spotState, spotKiwi, spotNoDial, spotCount
    // hand-picked band
    case bandLabel, bandNone, bandHint, bandIdle, bandPicture, bandLooking, bandTrying, bandNoText, bandFound, bandNoReader, bandFrom
    case bandTo, bandMode, bandAuto, bandStart, bandStop, bandOpen, bandClose, bandFrom1, bandFromHelp, bandVoice
    case earOnly, earAll, earPlay
    case digitalVoice, digitalVoiceHelp
    case likelyTitle, likelyGroup, likelyMenu, likelyHeard, likelyWidth, likelyNote
    // radio frequency
    case tabRig, catOn, catModel, catFiles, catOther, catAdd, catPick, catNote, catPort, catHost, catSpeed, catCiv, catStops, catLines, catLinesNote, catNet, catState, catOff, catConnect, catMode, catUsual, catFactory
    case dialTitle, dialNote, dialBad, dialUse, dialHint, presets
    // first steps and links between pages
    // Windows only
    case setup, speechGet, speechGetNote, speechGetting, speechGetFailed, stickDriver
    // first steps
    case startTitle, startRadio, startFile, seeTexts, seeVoice, seeImages, seePlanes, helpGuide, modeColumn, meterLabel
}
