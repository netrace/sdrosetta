import Foundation

/// English.
package func inglese(_ k: T) -> String {
    switch k {
    // pages and window
    case .contents: "Contents"
    case .messages: "Messages"
    case .texts: "Texts"
    case .voice: "Voice"
    case .planes: "Aircraft"
    case .images: "Images"
    case .signals: "Signals"
    case .newItems: "new"
    case .stations: "Callsigns"
    case .showStations: "Show Callsigns"
    case .hideStations: "Hide Callsigns"
    case .bandLabel: "Hand-picked band"
    case .bandNone: "none"
    case .bandHint: "Drag the edges to adjust, then press Decode"
    case .bandIdle: "Start listening to decode this band"
    case .bandPicture: "Picture arriving"
    case .bandLooking: "Looking for a mode in this band…"
    case .bandTrying: "%@: no lock yet"
    case .bandNoText: "%@: no text yet"
    case .bandFound: "Recognised: %@"
    case .bandNoReader: "Looks like %@, which has no text to read"
    case .bandFrom: "From (Hz)"
    case .bandTo: "To (Hz)"
    case .bandMode: "Mode"
    case .bandAuto: "Find the mode"
    case .bandStart: "Decode"
    case .bandStop: "Stop"
    case .bandOpen: "Show all"
    case .bandClose: "Remove the band"
    case .digitalVoice: "Listen to digital voice"
    case .digitalVoiceHelp: "Plays the decoded voice (FreeDV, DMR, D-STAR, C4FM, NXDN, dPMR, P25, M17) through the Mac speakers, even if you are not listening to the radio. It lags a few seconds. Encrypted calls stay silent."
    case .likelyTitle: "It could also be"
    case .likelyGroup: "Plausible here"
    case .likelyMenu: "Try as"
    case .likelyHeard: "A detector found it right here: try reading it this way"
    case .likelyWidth: "It has the right width: try reading it this way"
    case .likelyNote: "One click tries to read the signal in that mode. Filled star: found here by the program; empty star: it only has the right width."
    case .bandVoice: "Listening to the voice: text arrives after about ten seconds"
    case .earOnly: "Playing only %@"
    case .earAll: "Back to the whole audio"
    case .earPlay: "Play %@"
    case .bandFrom1: "Adjust band and mode…"
    case .bandFromHelp: "Starts from the band the program found: you can move its edges and force the mode"
    case .gripFall: "Waterfall height"
    case .gripSide: "Sidebar width"
    case .gripBook: "Callsign column width"
    case .fallLabel: "Audio spectrum waterfall with the recognised signals"
    case .showSignal: "Show signal details"
    // commands
    case .listen: "Listen"
    case .stop: "Stop"
    case .listenHelp: "Start listening (⌘R)"
    case .stopHelp: "Stop listening (⌘R)"
    case .input: "Input"
    case .choose: "— choose —"
    case .kiwiInput: "Internet radio or RTL-SDR stick"
    case .kiwiShort: "Internet or stick"
    case .channel: "Channel"
    case .channelMix: "Mix"
    case .channelLeft: "Left"
    case .channelRight: "Right"
    case .smeterHelp: "Signal strength at the receiver's antenna"
    case .levelHelp: "Input level"
    case .tooLoud: "Level too high: turn down the audio coming from the radio"
    case .save: "Save"
    case .cancel: "Cancel"
    case .search: "Search"
    case .none: "none"
    case .now: "now"
    case .secondsAgo: "%@ s ago"
    case .minutesAgo: "%@ min ago"
    case .copyAll: "Copy all"
    case .copyText: "Copy text"
    // menu
    case .menuOpen: "Analyse Audio File…"
    case .menuSave: "Save List…"
    case .menuAdif: "Export ADIF Log…"
    case .menuRecords: "Open Recordings Folder"
    case .record: "Record"
    case .recordStop: "Stop and save the recording"
    case .recordHelp: "Record what you hear, including the last 30 seconds (5 minutes at most)"
    case .recordDone: "Recording saved"
    case .menuClips: "Open Clips Folder"
    case .menuRadio: "Radio"
    case .menuClear: "Clear Signals and Contents"
    case .menuTune: "Internet Receiver and Tuning…"
    case .showUnknown: "Show Unknown Signals Too"
    // bottom bar
    case .stopped: "Stopped"
    case .listening: "Listening"
    case .connecting: "Connecting to the receiver…"
    case .readingFile: "Reading %@"
    case .narrow: "The radio only passes about %@ Hz: open the filter to 2.4-3 kHz for digital modes"
    case .clipsKept: "Clips: %@"
    case .noClips: "No clips"
    case .clipsOff: "Clips off"
    case .openClips: "Open the clips folder"
    // signals
    case .waitSignals: "Listening: it takes 6-10 seconds to recognise a mode, longer for FT8 and WSPR"
    case .pressListen: "Choose the radio input and press Listen"
    case .nStations: "%@ stations"
    case .sureNo: "Measured only"
    case .sureMaybe: "Probable"
    case .sureYes: "Certain"
    case .nameSignal: "Name It…"
    case .nameHelp: "Give this signal its right name and keep the clip"
    case .yourName: "you call it: %@"
    case .whichMode: "Which mode is it?"
    case .whichModeHint: "for example VARA HF"
    case .whichModeText: "The audio clip stays on your Mac under the name you type."
    case .signalGone: "Signal no longer listed"
    case .signalGoneText: "It has not been heard for a while, or you changed what you are listening to."
    case .center: "Centre"
    case .onAir: "On air"
    case .width: "Width"
    case .in25k: "in 2.5 kHz"
    case .stationsHeard: "Stations"
    case .lastHeard: "Heard"
    case .seeMessages: "See Messages"
    // messages
    case .onlyCQ: "CQ only"
    case .copyShown: "Copy the messages shown"
    case .copyMessage: "Copy Message"
    case .copyThis: "Copy %@"
    case .fileTime: "Time"
    case .utc: "UTC time"
    case .message: "Message"
    case .uncertain: "uncertain"
    case .noMessages: "No messages"
    case .waitWspr: "Waiting for WSPR messages"
    case .waitWsprText: "Each message starts on an even minute and lasts almost two minutes: the text appears only at the end. If you started listening halfway, the next message is needed: up to four minutes."
    case .noMessagesText: "One line each: FT8, WSPR and the other timed modes, selective calls, DSC, data from ships, balloons and sensors, pagers, and who is talking on DMR, D-STAR and the like."
    // texts
    case .textsNote: "received from digital modes and CW"
    case .receiving: "receiving"
    case .noTexts: "No text"
    case .centred: "%@ kHz is the centre of the %@ signal: the receiver goes to %@ USB, so that it can be read."
    case .waitNavtex: "Waiting for NAVTEX"
    case .waitNavtexText: "The stations take turns, about 10 minutes each every 4 hours: there may be silence between one and the next, and distant ones are heard better at night. The text appears after about half a minute of signal."
    case .noTextsText: "Text from CW, RTTY, PSK, Olivia, NAVTEX, PACTOR, STANAG and the other modes that carry letters appears here."
    case .qsoFrom: "From"
    case .qsoTo: "To"
    case .qsoName: "Name"
    case .qsoHelp: "Read automatically from the text: it may contain errors"
    case .hellLabel: "Drawn Feld Hell text"
    case .hellHelp: "The lines are printed twice: read the whole one. Right-click to copy"
    case .copyImage: "Copy Image"
    // voice
    case .voiceNote: "automatic, uncertain words in grey"
    case .speechLanguage: "Voice transcription"
    case .speechAuto: "Italian or English"
    case .speechNone: "Do not transcribe"
    case .speechHelp: "Spoken language. Transcription happens on this Mac: the audio never leaves it."
    case .noSpeech: "Transcription not available"
    case .noSpeechMac: "This Mac does not offer transcription: it needs macOS 26 or later and a Mac that supports it, such as those with Apple silicon. Everything else works."
    case .noSpeechText: "macOS has no language ready for transcription: download one in System Settings › Keyboard › Dictation."
    case .speechOff: "Transcription off"
    case .speechOffText: "Choose a language above to turn it on."
    case .hearing: "Hearing speech…"
    case .noVoice: "No voice"
    case .noVoiceText: "When someone speaks the text arrives in pieces, every 10-20 seconds."
    // aircraft
    case .planesNote: "HFDL messages"
    case .clearPlanes: "Clear Log"
    // images
    case .noImages: "No images"
    case .noImagesText: "SSTV pictures, weather faxes and Meteor satellite images appear here, line by line as they arrive."
    case .arriving: "Receiving: %@ of %@ lines"
    case .imageLabel: "%@ image, %@"
    case .saveImage: "Save…"
    // callsigns
    case .exportShort: "Export…"
    case .exportHelp: "ADIF file with the callsigns you ticked"
    case .onlyTicked: "Ticked callsigns only"
    case .emptyStations: "Empty the callsign list"
    case .emptyStationsAsk: "Empty the callsign list?"
    case .emptyStationsText: "Including those ticked for the log. This cannot be undone."
    case .empty: "Empty"
    case .noStations: "No callsigns"
    case .noStationsText: "Callsigns heard are listed and kept here. Tick your contacts to export them to your log."
    case .fixCall: "Correct the callsign"
    case .callsign: "Callsign"
    case .workedWith: "Worked %@"
    case .tickHelp: "Tick it if you worked this station: it goes in the log"
    case .toCheck: "to be checked"
    case .toCheckHelp: "Heard only once: a letter may be wrong"
    case .timesHelp: "How many times it was heard"
    case .copyCall: "Copy Callsign"
    case .fix: "Correct…"
    case .removeStation: "Remove from List…"
    case .removeAsk: "Remove %@ from the list?"
    case .remove: "Remove"
    case .stationsNotSaved: "Cannot save the callsigns: %@"
    // KiwiSDR
    case .chooseReceiver: "Choose Receiver…"
    case .tuneHelp: "Choose the receiver (⌘K)"
    case .frequency: "Frequency"
    case .step: "Step"
    case .stepDown: "One Step Down"
    case .stepUp: "One Step Up"
    case .stepHelp: "Tuning step of the − and + buttons"
    case .mode: "Mode"
    case .lowCut: "Low cut"
    case .highCut: "High cut"
    case .monitor: "Play the Audio"
    case .monitorHelp: "Sends what you are receiving to the speakers. Pick a signal or a band on the waterfall to hear only that. With a microphone as input it can cause feedback."
    case .volume: "Volume"
    case .receiver: "Receiver"
    case .noneChosen: "none chosen"
    case .searchReceiver: "Search place or antenna (e.g. Italy), or type host:port"
    case .refreshList: "Refresh the list"
    case .useAddress: "Use the address %@"
    case .loadingList: "Downloading the receiver list…"
    case .freeOf: "%@ of %@ free"
    case .full: "full"
    case .timed: "time limit"
    case .oneReceiver: "1 receiver."
    case .manyReceivers: "%@ receivers."
    case .receiversNote: "They belong to other radio amateurs: you take up a slot only while listening."
    case .listFailed: "List not available: %@. You can type the address by hand."
    case .badAnswer: "invalid answer"
    case .nowSilent: "not answering now"
    case .nowFull: "full now"
    case .browserOnly: "this receiver accepts browsers only: choose another"
    case .nowFree: "%@ of %@ slots free now"
    case .maxApps: "(at most %@ for programs)"
    case .band: "Band"
    case .bandSwitch: "Switch to %@"
    case .bandShared: "Other listeners: %@. Changing band changes it for everybody using the same radio."
    case .bandAlone: "The band is shared by everybody listening to the same radio: right now you seem to be alone."
    case .bandLater: "This receiver's bands appear as soon as you press Listen."
    case .openNote: "Receiverbook's list. They usually reach VHF and UHF too; the bands are chosen by the owner."
    case .webNote: "Receiverbook's list. The receiver's original page opens and SDRosetta listens to its sound. Leave it open."
    case .stickInput: "%@ stick"
    case .freqHelp: "Type the frequency and press Return, or move it one step with the wheel or the ↑ and ↓ keys"
    case .gain: "Gain"
    case .gainAuto: "automatic"
    case .gainHelp: "If you see signals that do not exist, lower it"
    case .crystal: "Correction %@ ppm"
    case .crystalHelp: "Error of the stick's crystal: adjust it until a known station falls on its frequency"
    case .noStick: "No RTL-SDR stick plugged into this Mac"
    case .tcpAddress: "Or the address of an rtl_tcp on the network"
    case .stickNote: "A stick receives from about 24 to 1766 MHz; below that it depends on the model. On 1090 MHz it reads aircraft, around 433 and 868 MHz sensors, tyre pressure and LoRa. Only one program at a time can use it."
    // known frequencies
    case .known: "Known Frequencies"
    case .knownOpen: "Known Frequencies…"
    case .knownSearch: "Search name, mode or kHz"
    case .knownGroup: "Group"
    case .knownAll: "All groups"
    case .knownNote: "One click tunes the receiver to the right frequency and mode and starts listening. These are published frequencies, not guaranteed: some stations may have changed or closed. Rest the pointer on a frequency to see the hours, where known; they are valid until %@."
    case .knownNow: "Hide stations that are off the air now"
    case .knownNowHelp: "According to the published schedules. Stations without a schedule stay visible."
    case .knownMore: "%@ more…"
    case .knownIrregular: "(occasional)"
    case .knownFar: "Out of range of the chosen receiver: an OpenWebRX or a stick is needed"
    case .knownSilent: "Off the air now, according to the schedule"
    case .knownNone: "No frequencies"
    case .knownNoneText: "Try other words or choose all groups."
    case .knownTune: "Tune to %@ kHz %@"
    case .usually: "Usually here: %@"
    case .usuallyHelp: "A hint from the list of known frequencies, not an identification of the signal"
    // error messages
    case .audioError: "Audio error"
    case .soundStuck: "The Mac's sound system is not answering: no sound card and no loudspeaker for now"
    case .inputLost: "Input disconnected: listening resumes as soon as it is back"
    case .audioDenied: "Audio access denied: enable SDRosetta in System Settings › Privacy & Security › Microphone"
    case .pickKiwi: "Choose a receiver"
    case .pickInput: "Choose an audio input"
    case .noClipForName: "There is no clip of this signal and it is no longer heard: try again while it is on the air"
    case .fileUnreadable: "Cannot read the file: %@"
    case .exportVoice: "Voice (transcribed automatically, may contain errors)"
    // settings
    case .about: "About SDRosetta"
    case .madeBy: "by IU2VTP"
    case .freeSoftware: "Free software under the GNU GPL 3 or later, with no warranty. FreeDV and M17 voice uses codec2, © David Rowe and contributors, LGPL 2.1 licence. DMR, D-STAR, C4FM, NXDN and P25 voice uses mbelib, © 2010 mbelib Author, ISC licence; in some countries this method may be covered by patents."
    case .creditsButton: "Credits"
    case .licenseButton: "Licence"
    case .updLook: "Check for Updates…"
    case .updAuto: "Check for updates every day"
    case .updQuiet: "Install new versions automatically"
    case .updReady: "SDRosetta %@ is ready: it installs when you close the app"
    case .updReadyHelp: "Already downloaded and checked: installs it now and opens the app again"
    case .updNote: "The check only reads the latest version number from GitHub and sends nothing about you. A new version is downloaded by itself, except on metered connections, and installed when you close the app; if you turn this off, only when you ask for it. It is accepted only with the author's signature."
    case .updHave: "Installed version: %@"
    case .updFound: "SDRosetta %@ is available (you have %@)"
    case .updNews: "What's New"
    case .updInstall: "Update and Restart"
    case .updInstallHelp: "Downloads the new version, checks it, installs it and reopens the app"
    case .updRecording: "Stop the recording first"
    case .updSkip: "Not now: tell me about the next version"
    case .updLoading: "Downloading SDRosetta %@"
    case .updInstalling: "Checking and installing…"
    case .updNone: "You have the latest version"
    case .updNoneText: "SDRosetta %@ is the most recent."
    case .updNoAnswer: "Cannot check for updates"
    case .updNoAnswerText: "GitHub did not answer. Check the connection and try again."
    case .updNoLoad: "Download failed. The version you have was not touched."
    case .updBad: "The downloaded file is not valid and was not installed. The version you have was not touched."
    case .updOldMac: "The new version requires macOS %@ or later."
    case .tabGeneral: "General"
    case .tabStation: "Station"
    case .tabListen: "Listening"
    case .tabClips: "Clips"
    case .tabSpots: "Reporting"
    case .language: "Language"
    case .languageNote: "System menus and the open and save windows change language the next time you start the app. The aircraft log always uses aviation English."
    case .look: "Appearance"
    case .lookAuto: "Same as the Mac"
    case .lookLight: "Light"
    case .lookDark: "Dark"
    case .locator: "Locator"
    case .stationNote: "They go into the ADIF log. The locator is also used to show how far away stations are."
    case .rig: "Radio"
    case .antenna: "Antenna"
    case .antennaHint: "40 m dipole"
    case .wellWritten: "well formed"
    case .callEmpty: "Your amateur radio callsign"
    case .callPartial: "Keep typing: not a complete callsign yet"
    case .callBad: "Not shaped like a callsign: prefix, a digit, then letters"
    case .gridEmpty: "4 or 6 characters, for example JN45 or JN45ab"
    case .gridPartial: "Keep typing: 4, 6 or 8 characters are needed"
    case .gridBad: "Not a locator: two letters from A to R, two digits, then two letters from A to X"
    case .gridGood: "about %@, %@"
    case .west: "W"
    case .soundCard: "Radio audio"
    case .saveClips: "Save clips of the signals received"
    case .clipsMax: "Maximum space"
    case .clipsNote: "One example of at least 20 seconds for each mode, unknown ones included, at most every 10 minutes. At the limit the oldest are deleted, never those you named: if you lower the limit, the oldest clips above it are deleted."
    case .clipsNow: "Saved clips"
    case .openFolder: "Open Folder"
    case .spotOn: "Report the callsigns received"
    case .spotNote: "Publishes on the Internet what you receive, with your callsign and locator. Callsigns taken from voice and anything received through an Internet receiver (KiwiSDR, OpenWebRX, WebSDR) or a stick are never sent."
    case .spotMissing: "A valid callsign and locator are needed"
    case .spotNoSite: "Choose at least one site below"
    case .goStation: "Go to Station"
    case .sites: "Sites"
    case .pskNote: "FT8, FT4 and other digital modes, on the map at pskreporter.info"
    case .wsprNote: "WSPR signals only, on wsprnet.org"
    case .spotState: "Status"
    case .spotKiwi: "You are listening to an Internet receiver or a stick: what you receive here is not sent"
    case .spotNoDial: "Enter the radio's frequency in the main window: without it nothing is sent"
    case .spotCount: "%@ sent, %@ waiting"
    case .tabRig: "CAT"
    case .catOn: "Connect the radio"
    case .catModel: "Model"
    case .catFiles: "OmniRig files"
    case .catOther: "Other radios"
    case .catAdd: "Add an OmniRig file…"
    case .catPick: "Choose the OmniRig .ini files of your radio"
    case .catNote: "With CAT the app reads frequency and mode from the radio by itself, and tunes it. It never transmits. If your radio is not listed, add its OmniRig file: on connecting, some of these files also change a few settings of the radio."
    case .catHost: "Address"
    case .catPort: "Port"
    case .catSpeed: "Speed"
    case .catCiv: "CI-V address"
    case .catStops: "Stop bits"
    case .catLines: "Power the interface from DTR and RTS"
    case .catLinesNote: "The speed must match the one set in the radio. Turn DTR and RTS on only if the cable needs them: on some interfaces these lines key the transmitter."
    case .catNet: "rigctld is a program from Hamlib: it knows hundreds of radios and lets several programs share one."
    case .catState: "Status"
    case .catOff: "Not connected"
    case .catConnect: "Connect with CAT…"
    case .catMode: "Mode shown by the radio"
    case .catUsual: "Usual (%@)"
    case .catFactory: "Factory (%@)"
    case .dialTitle: "Radio frequency"
    case .dialNote: "Enter the frequency shown on your radio and update it whenever you change it: the log and the callsign reports need it. It is cleared when the app closes."
    case .dialBad: "Invalid frequency: for example 14074"
    case .dialUse: "Use"
    case .dialHint: "e.g. 14074"
    case .presets: "Frequencies"
    case .setup: "Settings"
    case .speechGet: "Download the transcription model (about 190 MB)"
    case .speechGetNote: "Voice is transcribed by Whisper on this computer: the sound never leaves it. The model is downloaded only once, from Hugging Face."
    case .speechGetting: "Downloading the model: %@ MB"
    case .speechGetFailed: "The model could not be downloaded: %@"
    case .stickDriver: "An RTL-SDR stick is seen here only with the WinUSB driver: it is installed once with the program Zadig (zadig.akeo.ie)."
    case .startTitle: "Connect the radio's audio and press Listen. No radio here? Use one over the Internet."
    case .startRadio: "Internet Radio…"
    case .startFile: "Open Audio File…"
    case .seeTexts: "See All Texts"
    case .seeVoice: "See the Voice Transcript"
    case .seeImages: "See Images"
    case .seePlanes: "See the Aircraft Log"
    case .helpGuide: "SDRosetta Guide on GitHub"
    case .modeColumn: "Mode"
    case .meterLabel: "Input level"
    }
}

/// Texts that the engine writes in Italian. Whoever adds one in ModeCore adds its line here: without it, it stays in Italian.
package let ingleseMotore = CoreWords([
    "Sensori e dati": "Sensors and data", "FT8, FT4 e simili, VHF e UHF": "FT8, FT4 and similar, VHF and UHF", "WSPR, VHF e UHF": "WSPR, VHF and UHF", "Chiamata in telegrafia, VHF e UHF": "Morse calling, VHF and UHF", "Chiamata in SSB, VHF e UHF": "SSB calling, VHF and UHF", "APRS in VHF": "APRS on VHF", "Europa": "Europe", "America": "America", "satelliti": "satellites", "Stazione spaziale (ISS)": "Space station (ISS)", "voce e SSTV": "voice and SSTV", "ripetitore": "repeater", "Voce digitale, chiamata": "Digital voice calling", "Cercapersone dei radioamatori (DAPNET)": "Amateur radio pagers (DAPNET)", "Ponti radioamatori, VHF": "Amateur repeaters, VHF", "Ponti radioamatori, UHF": "Amateur repeaters, UHF", "PMR446, canali 1-16": "PMR446, channels 1-16", "LPD433, canali 1-69": "LPD433, channels 1-69", "Emergenza aerea, voce": "Air emergency, voice", "civile": "civil", "militare": "military", "Ricerca e soccorso in VHF, voce": "Search and rescue on VHF, voice", "Da aereo a aereo, voce": "Aircraft to aircraft, voice", "ACARS, messaggi degli aerei": "ACARS, aircraft messages", "ADS-B, posizione degli aerei": "ADS-B, aircraft positions", "AIS, posizione delle navi": "AIS, ship positions", "Soccorso e chiamata in VHF, voce": "Distress and calling on VHF, voice", "Meteomar, bollettino continuo in Italia": "Meteomar, continuous bulletin in Italy", "Marina VHF, canali a una frequenza": "Marine VHF, single-frequency channels", "Marina VHF, stazioni costiere": "Marine VHF, coast stations", "Radiosonde RS41, lanci verso le 11 e le 23 UTC": "RS41 weather balloons, launched around 11 and 23 UTC", "Meteo NOAA in voce, Nord America": "NOAA weather in voice, North America", "Sensori, telecomandi e pressione delle gomme": "Sensors, remote controls and tyre pressure",
    // VHF, UHF and sensors: texts made of pieces joined by " · "
    "messaggio riservato": "private message", "numero incompleto": "incomplete number", "messaggio binario": "binary message", "indirizzo lungo": "long address", "dati della rete": "network data", "rete cifrata": "encrypted network", "senza cifratura": "no encryption", "emergenza": "emergency", "canale di controllo": "control channel", "richiesta": "request", "risposta": "answer", "rete radio, controllo degli errori corretto": "radio network, error check passed", "chiamate lette, controllo degli errori corretto": "calls read, error check passed", "identificativo": "identification", "prova di collegamento": "link test", "stazione a terra": "ground station", "a terra": "on the ground", "ripetuto da terra": "repeated from the ground", "veicolo": "vehicle", "meteo per gli aerei": "aviation weather", "Atlantico est": "Atlantic East", "Pacifico": "Pacific", "Indiano": "Indian Ocean", "sicurezza": "safety", "urgenza": "urgency", "a tutte le navi": "to all ships", "avviso per una zona": "warning for an area", "avviso costiero": "coastal warning", "soccorso, da terra alle navi": "distress, shore to ship", "avviso NAVAREA o meteo": "NAVAREA or weather warning", "ricerca e soccorso": "search and rescue", "notiziari": "news", "attualità": "current affairs", "informazione": "information", "istruzione": "education", "teatro": "drama", "cultura": "culture", "scienza": "science", "varietà": "varied", "musica leggera": "easy listening", "classica leggera": "light classical", "classica": "classical", "altra musica": "other music", "meteo": "weather", "economia": "finance", "bambini": "children", "società": "social affairs", "religione": "religion", "telefonate": "phone-in", "viaggi": "travel", "tempo libero": "leisure", "musica nazionale": "national music", "documentari": "documentary", "prova di allarme": "alarm test", "allarme": "alarm", "MSK144, tracce di meteore": "MSK144, meteor trails", "dPMR446, canali": "dPMR446 channels", "UAT, aerei leggeri e meteo (con chiavetta)": "UAT, light aircraft and weather (with a stick)", "Inmarsat-C, avvisi alle navi (con chiavetta e antenna adatta)": "Inmarsat-C, warnings to ships (with a stick and a suitable antenna)",
    "Atlantico ovest": "Atlantic West", "Atlantico est, Pacifico": "Atlantic East, Pacific",
    "tutti": "everyone", "VDL2, messaggi degli aerei": "VDL2, aircraft messages", "comune a tutto il mondo": "common worldwide", "DSC in VHF, canale 70": "VHF DSC, channel 70",
    "Radiosonde DFM, M10, M20 e iMet, secondo il paese": "DFM, M10, M20 and iMet weather balloons, depending on the country", "Satelliti meteo Meteor-M, immagini (con chiavetta)": "Meteor-M weather satellites, pictures (with a stick)", "frequenza abituale": "usual frequency", "riserva": "backup",
    "Sensore": "Sensor", "letto dal segnale con rtl_433": "read from the signal by rtl_433", "letto dal segnale, controllo degli errori corretto": "read from the signal, error check passed", "ripetitore senza traffico": "repeater, no traffic", "dati": "data", "voce": "voice", "voce e dati": "voice and data", "voce a banda intera": "full-band voice", "cifrato": "encrypted", "solo avviso": "alert only", "incompleto": "incomplete",
    "nave": "ship", "stazione costiera": "shore station", "boa o faro": "buoy or lighthouse", "aereo di soccorso": "rescue aircraft", "radiosonda": "weather balloon", "senza posizione": "no position", "letto dal segnale FM, controllo degli errori corretto": "read from the FM signal, error check passed",
    "messaggio di un aereo, controllo degli errori corretto": "message from an aircraft, error check passed", "batteria scarica": "low battery", "richiesta di accesso": "join request", "dal dispositivo": "from the device", "dalla rete": "from the network", "posizione": "position", "telemetria": "telemetry",
    "La chiavetta non risponde più: staccala e riattaccala": "The stick no longer answers: unplug it and plug it in again", "rtl_tcp non raggiungibile a questo indirizzo": "rtl_tcp cannot be reached at this address", "rtl_tcp non manda più dati": "rtl_tcp has stopped sending data", "rtl_tcp ha chiuso il collegamento": "rtl_tcp closed the connection",
    "A questo indirizzo non risponde rtl_tcp": "The program at this address is not rtl_tcp", "Manca il componente per le chiavette RTL-SDR": "The component for RTL-SDR sticks is missing", "rigctld non risponde a questo indirizzo": "rigctld does not answer at this address", "La porta non si apre: il cavo è staccato o la usa un altro programma": "The port does not open: the cable is unplugged or another program is using it", "Collegamento perso": "Connection lost", "La radio non risponde: controlla che sia accesa, la velocità e il modello": "The radio does not answer: check that it is on, the speed and the model", "Kenwood (altri e compatibili)": "Kenwood (others and compatible)", "Il file della radio non si legge": "The radio file cannot be read", "Questo file di OmniRig non dice come leggere la frequenza": "This OmniRig file does not say how to read the frequency", "La chiavetta scelta non è collegata: scegline un'altra": "The chosen stick is not plugged in: pick another one", "Nessuna chiavetta RTL-SDR collegata": "No RTL-SDR stick plugged in", "La chiavetta è occupata da un altro programma": "The stick is being used by another program",
    // modes
    "Voce LSB": "Voice, LSB", "Voce AM": "Voice, AM", "Voce digitale": "Digital voice", "Segnali deboli": "Weak signals", "Pacchetti e ARQ": "Packet and ARQ", "Navi e aerei": "Ships and aircraft",
    "ALE e chiamate selettive": "ALE and selective calling", "Segnali orari e radiofari": "Time signals and beacons",
    "Voce": "Voice", "Radiofaro": "Letter beacon", "Radio AM": "AM radio", "Portante fissa": "Steady carrier", "Tono intermittente": "Intermittent tone", "Segnale sconosciuto": "Unknown signal", "Disturbo": "Interference", "voce digitale o dati, trame di 60 ms: si riconosce soltanto": "digital voice or data, 60 ms frames: recognised only", "striscia di rumore instabile, probabile alimentatore o inverter vicino al ricevitore: nessun contenuto": "unstable band of noise, probably a power supply or inverter near the receiver: no content", "Voce o altro non digitale": "Voice or other non-digital",
    // details
    "identificativo RSID ricevuto": "RSID identifier received", "codice VIS ricevuto": "VIS code received", "sincronismo debole": "weak sync", "messaggio in arrivo, si legge quando finisce: dura quasi due minuti": "message arriving, read when it ends: it lasts almost two minutes", "sincronismo riscontrato": "sync confirmed",
    "messaggi letti": "messages read", "Risposta inattesa da WSPRnet": "Unexpected answer from WSPRnet", "Nessuna risposta": "No answer",
    "messaggi letti, CRC corretto": "messages read, CRC correct", "CRC corretto": "CRC correct", "dati degli aerei di linea, CRC corretto": "airliner data, CRC correct",
    "dati degli aerei di linea, trama di 25 ms riscontrata": "airliner data, 25 ms frame confirmed", "parlato in SSB o AM": "speech in SSB or AM", "periodo di riga riscontrato": "line period confirmed",
    "17,5 colonne al secondo": "17.5 columns per second", "modem PSK 2400 baud, trama riscontrata": "2400 baud PSK modem, frame confirmed", "8 fasi o segnale debole: contenuto non leggibile": "8 phases or weak signal: content cannot be read", "velocità non riconosciuta, contenuto non leggibile": "speed not recognised, content cannot be read", "trama da 106,7 ms, ma il sincronismo non si riconosce": "106.7 ms frame, but the sync is not recognised", "testo varicode valido": "valid varicode text",
    "a riposo (nessun testo)": "idle (no text)", "chiamata selettiva navale": "maritime selective calling", "codice di Walsh valido": "valid Walsh code", "parole ripetute tre volte": "words repeated three times",
    "salti di tono tipici della famiglia": "tone hops typical of this family", "32 toni, 7,8 baud": "32 tones, 7.8 baud", "codice 4 su 7 valido": "valid 4-of-7 code", "codice 4 su 7 in parte": "partly valid 4-of-7 code",
    // input, clips and KiwiSDR
    "Ingresso audio non utilizzabile": "Audio input cannot be used",
    "Disco quasi pieno: non salvo altri spezzoni": "Disk almost full: no more clips are being saved", "Archivio pieno di spezzoni con nome tuo: non salvo altro": "The archive is full of clips you named: nothing else is being saved",
    "Indirizzo del ricevitore non valido": "Invalid receiver address", "nessun audio": "no audio",
    "Questo OpenWebRX risponde ma non manda audio: la radio può essere spenta o occupata": "This OpenWebRX answers but sends no audio: its radio may be off or busy",
    "Questo OpenWebRX non accetta altri ascoltatori adesso: scegline un altro o riprova più tardi": "This OpenWebRX accepts no more listeners now: choose another or try again later",
    "La radio di questo OpenWebRX non funziona adesso: scegline un altro": "The radio of this OpenWebRX is not working now: choose another",
    "La pagina del WebSDR non suona ancora: se mostra un pulsante per avviare l'audio, premilo": "The WebSDR page is not playing yet: if it shows a button to start the audio, press it",
    "La pagina del WebSDR non suona più: guarda che cosa dice la sua finestra": "The WebSDR page has stopped playing: see what its window says",
    "Indirizzo del KiwiSDR non valido": "Invalid KiwiSDR address", "non risponde": "no answer", "al rientro i posti sono occupati": "all slots were taken on reconnecting",
    "Questo KiwiSDR ha tutti i posti occupati: scegline un altro o riprova più tardi": "All slots on this KiwiSDR are taken: choose another or try again later",
    "Questo KiwiSDR accetta solo il browser, non i programmi: è una scelta del gestore. Scegline un altro": "This KiwiSDR accepts browsers only, not programs: its owner chose so. Choose another",
    "Questo KiwiSDR chiede una password": "This KiwiSDR asks for a password", "Questo KiwiSDR rifiuta il collegamento: forse ne hai già uno aperto": "This KiwiSDR refuses the connection: you may already have one open",
    "Questo KiwiSDR è spento per manutenzione": "This KiwiSDR is down for maintenance", "Hai raggiunto il limite di tempo giornaliero di questo KiwiSDR": "You have reached this KiwiSDR's daily time limit",
    "Il KiwiSDR ha chiuso il collegamento per limite di tempo: premi Ascolta per riprendere": "The KiwiSDR closed the connection because of its time limit: press Listen to resume",
    "Questo KiwiSDR rimanda a un altro indirizzo non valido": "This KiwiSDR redirects to an invalid address", "Questo KiwiSDR rimanda di continuo ad altri indirizzi": "This KiwiSDR keeps redirecting to other addresses",
    // speech languages
    "Italiano": "Italian", "Inglese": "English", "Francese": "French", "Spagnolo": "Spanish", "Tedesco": "German",
    // groups and names of the known frequencies
    "Radioamatori": "Amateur radio", "Radiofari": "Beacons", "Segnali orari": "Time signals", "Onde lunghe": "Long wave", "Navi": "Maritime", "Aerei": "Aviation", "Meteo": "Weather", "Militari": "Military",
    "SSTV e immagini": "SSTV and images", "Telegrafia a bassa potenza": "Low-power Morse", "Voce a bassa potenza": "Low-power voice", "Emergenza radioamatori": "Amateur emergency traffic",
    "Radiofari IBP": "IBP beacons", "DK0WCY, avvisi di aurora": "DK0WCY, aurora alerts", "Radiofari russi a una lettera": "Russian letter beacons",
    "DCF77, Germania": "DCF77, Germany", "MSF, Regno Unito": "MSF, United Kingdom", "TDF, Francia": "TDF, France", "WWV, Stati Uniti": "WWV, United States",
    "SAQ Grimeton, poche volte l'anno": "SAQ Grimeton, a few times a year", "Marina norvegese JXN": "Norwegian Navy JXN", "Marina francese HWU": "French Navy HWU", "Marina britannica": "Royal Navy", "Marina italiana ICV, Tavolara": "Italian Navy ICV, Tavolara",
    "Marina tedesca DHO38": "German Navy DHO38", "Marina degli Stati Uniti, Islanda": "US Navy, Iceland", "Marina degli Stati Uniti, Niscemi": "US Navy, Niscemi", "Comandi alle reti elettriche (EFR)": "Power grid control (EFR)",
    "Polskie Radio, Polonia": "Polskie Radio, Poland", "Radio Algerina, Chaîne 3": "Radio Algeria, Chaîne 3",
    "NAVTEX internazionale": "NAVTEX international", "NAVTEX nazionale": "NAVTEX national", "NAVTEX in onde corte": "NAVTEX on short wave", "DSC, chiamate di soccorso": "DSC, distress calls", "Soccorso in mare, voce": "Distress at sea, voice", "Avvisi ai naviganti in SITOR": "SITOR maritime safety information",
    "HFDL Canarie": "HFDL Canaries", "HFDL Bahrein": "HFDL Bahrain", "VOLMET Shannon, voce": "VOLMET Shannon, voice", "VOLMET RAF, voce": "VOLMET RAF, voice", "VOLMET Russia, voce": "VOLMET Russia, voice", "Rotte atlantiche, voce": "North Atlantic routes, voice", "Ricerca e soccorso, voce": "Search and rescue, voice",
    "Fax DWD, Amburgo": "DWD fax, Hamburg", "Fax Northwood, Regno Unito": "Northwood fax, United Kingdom", "Fax Atene": "Athens fax", "Fax Boston": "Boston fax", "RTTY DWD, Amburgo": "DWD RTTY, Hamburg",
    "ALE radioamatori": "ALE amateur radio", "ALE aeronautica USA": "ALE US Air Force", "Aeronautica USA (HFGCS), voce": "US Air Force (HFGCS), voice", "UVB-76, il ronzio russo": "UVB-76, the Russian Buzzer", "STANAG 4285, marina francese": "STANAG 4285, French Navy", "RTTY, marina olandese": "RTTY, Dutch Navy",
    // more known frequencies
    "Rotte europee, voce": "European routes, voice", "Rotte africane, voce": "African routes, voice", "Rotte del Medio Oriente, voce": "Middle East routes, voice", "Rotte dell'Oceano Indiano, voce": "Indian Ocean routes, voice", "Rotte dell'Asia centrale e Siberia, voce": "Central Asia and Siberia routes, voice", "Rotte dell'Asia orientale, voce": "East Asia routes, voice", "Rotte del Sud-est asiatico, voce": "South-East Asia routes, voice", "Rotte dei Caraibi, voce": "Caribbean routes, voice", "Rotte del Sud America, voce": "South America routes, voice", "Rotte del Sud Atlantico, voce": "South Atlantic routes, voice", "Rotte del Pacifico centro-orientale, voce": "Central East Pacific routes, voice", "Rotte del Pacifico centro-occidentale, voce": "Central West Pacific routes, voice", "Rotte del Pacifico settentrionale, voce": "North Pacific routes, voice", "Rotte del Pacifico meridionale, voce": "South Pacific routes, voice", "Banda cittadina": "Citizens band", "Spie e disturbatori": "Spies and jammers", "Emittenti": "Broadcasters", "Radiofari aeronautici (NDB)": "Aeronautical beacons (NDB)", "FT8, spedizioni": "FT8, DXpeditions", "Voce digitale (FreeDV)": "Digital voice (FreeDV)", "Telegrafia lenta": "Slow Morse", "Chiamata in FM": "FM calling", "CB, canali 1-40 in FM": "CB, channels 1-40 in FM", "CB, canali 1-40 in AM": "CB, channels 1-40 in AM", "CB, chiamata internazionale in SSB": "CB, international SSB calling", "OK0EPB, pendolo": "OK0EPB, pendulum", "ALS162, Francia": "ALS162, France", "Segnali Beta, Russia": "Beta signals, Russia", "Italcable, Italia": "Italcable, Italy", "MIKES, Finlandia": "MIKES, Finland", "WWVB, Stati Uniti": "WWVB, United States", "JJY, Giappone": "JJY, Japan", "BPC, Cina": "BPC, China", "BPM, Cina": "BPM, China", "HLA, Corea del Sud": "HLA, South Korea", "PPE, Brasile": "PPE, Brazil", "Navigazione Alpha, Russia": "Alpha navigation, Russia", "Marina russa": "Russian Navy", "Marina degli Stati Uniti, America e Pacifico": "US Navy, America and Pacific", "Marina australiana NWC": "Royal Australian Navy NWC", "Marina giapponese JJI": "Japanese Navy JJI", "Loran-C cinese BPL": "Chinese Loran-C BPL", "Voli interni in Russia, voce": "Domestic flights in Russia, voice", "Voli interni in Asia centrale, voce": "Domestic flights in Central Asia, voice", "Voli interni in Grecia, voce": "Domestic flights in Greece, voice", "Voli interni in Australia, voce": "Domestic flights in Australia, voice", "Voli interni in Alaska, voce": "Domestic flights in Alaska, voice", "Piattaforme petrolifere USA, voce": "US offshore oil platforms, voice", "HFDL Krasnojarsk": "HFDL Krasnoyarsk", "HFDL Hat Yai, Thailandia": "HFDL Hat Yai, Thailand", "HFDL Muan, Corea del Sud": "HFDL Muan, South Korea", "Stockholm Radio, servizio alle compagnie": "Stockholm Radio, airline company service", "New York e San Francisco, servizio alle compagnie": "New York and San Francisco, airline company service", "Compagnie aeree: reti proprie": "Airlines: own networks", "Compagnie aeree: canali mondiali assegnati": "Airlines: channels allotted worldwide", "Collaudi Airbus, Tolosa": "Airbus flight tests, Toulouse", "Soccorso in telescrivente (SITOR)": "Distress by teleprinter (SITOR)", "Radio costiere italiane": "Italian coast stations", "Radio costiere del Mediterraneo": "Mediterranean coast stations", "Radio costiere del Mar Nero e del Baltico": "Black Sea and Baltic coast stations", "Da nave a nave, voce": "Ship to ship, voice", "ALE aeronautica britannica": "ALE Royal Air Force", "ALE aeronautica italiana, Pisa": "ALE Italian Air Force, Pisa", "ALE guardia costiera USA (COTHEN)": "ALE US Coast Guard (COTHEN)", "ALE esercito USA e NATO, Kosovo": "ALE US Army and NATO, Kosovo", "Aeronautica britannica (TASCOMM), voce": "Royal Air Force (TASCOMM), voice", "Aeronautica francese, voce": "French Air Force, voice", "Aeronautica canadese, voce": "Canadian Forces, voice", "Aeronautica tedesca, voce": "German Air Force, voice", "Soccorso aereo: Glücksburg e Kinloss, voce": "Air rescue: Glücksburg and Kinloss, voice", "Marina italiana, Roma, voce": "Italian Navy, Rome, voice", "Guardia costiera USA, aerei, voce": "US Coast Guard aircraft, voice", "Bombardieri russi, voce": "Russian bombers, voice", "Bombardieri russi, telegrafia": "Russian bombers, Morse", "Trasporti militari russi, voce": "Russian military transport, voice", "Praga": "Prague", "Roma": "Rome", "Napoli": "Naples", "Livorno": "Leghorn", "Genova": "Genoa", "Algeri": "Algiers", "Tripoli": "Tripoli", "Rodi": "Rhodes", "Tunisi": "Tunis", "Orano": "Oran", "Corfù": "Corfu", "Costanza": "Constanta", "Berdjansk": "Berdyansk",
    // HF Selcall and IBP beacons
    "chiamata selettiva letta": "selective call read", "catena di radiofari, passo di dieci secondi riscontrato": "beacon chain, ten-second steps confirmed",
    "chiamata": "call", "prova di canale": "channel test", "fine collegamento": "end of contact", "chiede la posizione": "asks for position", "chiede lo stato della radio": "asks for radio status", "comando di blocco della radio": "radio lock command",
    "chiamata telefonica": "telephone call", "messaggio in codice": "coded message", "posizione in codice": "coded position", "posizione non disponibile": "position not available", "EMERGENZA": "EMERGENCY",
    "Nazioni Unite, New York": "United Nations, New York", "Madera": "Madeira", "Perù": "Peru", "0,1": "0.1",
    // countries
    "Italia": "Italy", "Francia": "France", "Regno Unito": "United Kingdom", "Germania": "Germany", "Spagna": "Spain", "Stati Uniti": "United States", "Brasile": "Brazil", "Portogallo": "Portugal", "Svizzera": "Switzerland",
    "Belgio": "Belgium", "Paesi Bassi": "Netherlands", "Lussemburgo": "Luxembourg", "Cechia": "Czechia", "Slovacchia": "Slovakia", "Polonia": "Poland", "Ungheria": "Hungary", "Croazia": "Croatia",
    "Macedonia del Nord": "North Macedonia", "Grecia": "Greece", "Turchia": "Turkey", "Ucraina": "Ukraine", "Bielorussia": "Belarus", "Lituania": "Lithuania", "Lettonia": "Latvia", "Finlandia": "Finland",
    "Svezia": "Sweden", "Norvegia": "Norway", "Danimarca": "Denmark", "Irlanda": "Ireland", "Islanda": "Iceland", "Vaticano": "Vatican", "Cipro": "Cyprus", "Israele": "Israel", "Giappone": "Japan",
    "Nuova Zelanda": "New Zealand", "Sudafrica": "South Africa", "Marocco": "Morocco", "Egitto": "Egypt",
    // new modes
    // longwave
    "codice orario": "time code", "ora legale": "daylight saving time", "ora solare": "standard time", "anomalia al trasmettitore": "transmitter fault", "cambio d'ora alla fine dell'ora": "clock change at the end of the hour", "cambio d'ora entro un'ora": "clock change within an hour", "secondo intercalare alla fine dell'ora": "leap second at the end of the hour", "secondo intercalare a fine mese": "leap second at the end of the month", "domani festivo": "public holiday tomorrow", "oggi festivo": "public holiday today", "ora legale negli USA": "daylight saving time in the USA", "ora solare negli USA": "standard time in the USA", "oggi negli USA comincia l'ora legale": "daylight saving time starts today in the USA", "oggi negli USA finisce l'ora legale": "daylight saving time ends today in the USA", "telecomando di rete, somma di controllo corretta": "power-grid remote control, correct checksum", "ora trasmessa, ora legale": "broadcast time, daylight saving", "ora trasmessa, ora solare": "broadcast time, standard time", "telegramma": "telegram",
    "Telegrafia": "Morse", "Immagini": "Pictures", "MT63 e Throb": "MT63 and Throb", "PSK con correzione": "PSK with error correction", "Telescrivente": "Teleprinter", "codice di correzione riscontrato": "error-correcting code confirmed", "coppie di toni a tempo": "timed tone pairs",
    "indirizzi letti": "addresses read", "testo letto": "text read", "voce decodificata": "voice decoded", "Segnale orario": "Time signal", "FSK a metà": "Half-heard FSK", "Slot machine": "Slot machine", "OFDM a 17 portanti, voce digitale": "17-carrier OFDM, digital voice", "OFDM a 21 portanti, voce digitale": "21-carrier OFDM, digital voice", "OFDM a 31 portanti, voce digitale": "31-carrier OFDM, digital voice", "trama di 287 simboli a 2400 baud": "287-symbol frame at 2400 baud", "trama di 213,3 ms a 1200 baud": "213.3 ms frame at 1200 baud", "17 portanti a 50 baud, voce digitale": "17 carriers at 50 baud, digital voice", "portanti ogni 120 Hz a 100 baud": "carriers every 120 Hz at 100 baud", "modem PSK 1200 baud, trama riscontrata": "1200 baud PSK modem, frame confirmed", "a riposo, nessun dato in transito": "idle, no data passing", "trama riconosciuta, ma il sincronismo non si riconosce": "frame recognised, but it cannot be locked on to", "pacchetti STANAG 5066, dati binari": "STANAG 5066 packets, binary data", "tedesco compresso": "compressed German", "inglese compresso": "compressed English", "dati binari": "binary data", "12 portanti ogni 200 Hz a 120 baud, di solito cifrato: contenuto non leggibile": "12 carriers every 200 Hz at 120 baud, usually encrypted: content not readable", "compressione sconosciuta": "unknown compression", "dati compressi o binari, CRC corretto": "compressed or binary data, CRC correct", "pacchetti letti, CRC corretto": "packets read, CRC correct", "blocchi da 3 caratteri ogni 450 ms": "3-character blocks every 450 ms", "8 fasi, codice non riconosciuto: contenuto non leggibile": "8 phases, code not recognised: content not readable", "segnale debole: contenuto non leggibile": "weak signal: content not readable", "ora campione dal Canada": "standard time from Canada", "CHU, codice orario letto": "CHU, time code read", "chiamata selettiva aeronautica": "aeronautical selective calling", "un impulso al secondo": "one tick per second", "un impulso al secondo, come WWV e BPM": "one tick per second, like WWV and BPM", "un impulso al secondo, come WWVH": "one tick per second, like WWVH", "un impulso al secondo, come CHU": "one tick per second, like CHU", "un impulso al secondo, come RWM": "one tick per second, like RWM", "chiamata selettiva": "selective call", "soccorso": "distress", "radiofaro IBP": "IBP beacon", "marina militare giapponese, cifrata": "Japanese Navy, encrypted", "ottetti ASCII": "ASCII octets", "segnale debole": "weak signal", "voce digitale: non leggibile": "digital voice: not readable", "2400 bit/s, voce digitale": "2400 bit/s, digital voice", "telescrivente a 5 bit": "5-bit teleprinter", "a riposo": "idle", "flusso senza caratteri riconoscibili, probabilmente cifrato": "no recognisable characters, probably encrypted",
], [
    ("Sito (\\d+)", "Site $1"), ("canale di controllo (\\d+)", "control channel $1"), ("canale (\\d+) libero", "channel $1 clear"), ("(Atlantico ovest|Atlantico est|Pacifico|Indiano) · stazione (\\d+)", "$1 · station $2"), ("stazione (\\d+)", "station $1"), ("(avviso .+|soccorso, .+|ricerca e soccorso|a tutte le navi), (sicurezza|urgenza|soccorso)", "$1, $2"),
    ("rete ATN, (\\d+) byte", "ATN network, $1 bytes"), ("canali ([1-6 ]+)", "channels $1"), ("(\\d+) righe", "$1 rows"), ("destinazione (.+)", "destination $1"), ("posizione (-?[\\d.]+, .+)", "position $1"), ("aeroporti (.+)", "airports $1"), ("aeroporto (.+)", "airport $1"), ("stazione a (.+)", "station at $1"),
    ("Stazioni costiere, canali (\\d+) MHz", "Coast stations, $1 MHz channels"),     ("larghezza circa (.+) Hz", "about $1 Hz wide"), ("(.+) righe al minuto", "$1 lines per minute"), ("scarto (\\d+) Hz, sincrona, probabilmente cifrata", "$1 Hz shift, synchronous, probably encrypted"), ("scarto (.+) Hz(.*)", "$1 Hz shift$2"), (", invertito", ", inverted"), (", forse PACTOR-1", ", maybe PACTOR-1"),
    (", (.+) baud, forse PACTOR-1", ", $1 baud, maybe PACTOR-1"), ("(\\d+) toni, (.+) baud", "$1 tones, $2 baud"), ("MFSK (.+) toni", "MFSK $1 tones"), ("(.+) baud, passo (.+) Hz", "$1 baud, $2 Hz spacing"),
    ("Non trovo (.+)", "Cannot find $1"), ("Invio non riuscito", "Sending failed"), ("WSPRnet risponde con errore (.+)", "WSPRnet answers with error $1"), ("WSPRnet non ha accettato (.+) avvistamenti", "WSPRnet did not accept $1 reports"),
    ("livello (\\d), ciclo corto, (.+), CRC corretto", "level $1, short cycle, $2, CRC correct"), ("livello (\\d), ciclo lungo, (.+), CRC corretto", "level $1, long cycle, $2, CRC correct"),
    ("(\\d+) bit/s, senza correzione, (.+)", "$1 bit/s, no error correction, $2"), ("(\\d+) bit/s, intercalatore di (\\d+) tram[ae], (.+)", "$1 bit/s, $2-frame interleaving, $3"), ("(\\d+) bit/s, intercalatore di (\\d+) tram[ae]", "$1 bit/s, $2-frame interleaving"),
    ("(\\d+) bit/s, intercalatore lungo", "$1 bit/s, long interleaving"),
    ("(\\d+) bit/s, intercalatore lungo, telescrivente a 5 bit", "$1 bit/s, long interleaving, 5-bit teleprinter"),
    ("(\\d+) bit/s, intercalatore lungo, ASCII a (\\d) bit", "$1 bit/s, long interleaving, $2-bit ASCII"),
    ("(\\d+) bit/s, intercalatore lungo, a riposo", "$1 bit/s, long interleaving, idle"),
    ("(\\d+) bit/s, intercalatore lungo, cifrato \\(sincronismo KW-46 ogni (\\d) bit\\): il contenuto non si può leggere", "$1 bit/s, long interleaving, encrypted (KW-46 sync every $2 bits): the content cannot be read"),
    ("(\\d+) bit/s, intercalatore lungo, flusso senza caratteri riconoscibili, probabilmente cifrato", "$1 bit/s, long interleaving, no recognisable characters, probably encrypted"),
    ("(\\d+) bit/s, intercalatore corto", "$1 bit/s, short interleaving"),
    ("(\\d+) bit/s, intercalatore corto, telescrivente a 5 bit", "$1 bit/s, short interleaving, 5-bit teleprinter"),
    ("(\\d+) bit/s, intercalatore corto, ASCII a (\\d) bit", "$1 bit/s, short interleaving, $2-bit ASCII"),
    ("(\\d+) bit/s, intercalatore corto, a riposo", "$1 bit/s, short interleaving, idle"),
    ("(\\d+) bit/s, intercalatore corto, cifrato \\(sincronismo KW-46 ogni (\\d) bit\\): il contenuto non si può leggere", "$1 bit/s, short interleaving, encrypted (KW-46 sync every $2 bits): the content cannot be read"),
    ("(\\d+) bit/s, intercalatore corto, flusso senza caratteri riconoscibili, probabilmente cifrato", "$1 bit/s, short interleaving, no recognisable characters, probably encrypted"),
    ("(.+) impulsi al secondo", "$1 pulses per second"), ("portante a (\\d+) Hz con bande speculari: si ascolta in AM", "carrier at $1 Hz with mirrored sidebands: listen in AM"),
    ("lettera (.) ripetuta ogni (.+) s", "letter $1 repeated every $2 s"),
    ("segnale debole, (.+)", "weak signal, $1"),
    ("OpenWebRX non raggiungibile: (.+)", "OpenWebRX cannot be reached: $1"), ("WebSDR non raggiungibile: (.+)", "WebSDR cannot be reached: $1"),
    ("OpenWebRX: collegamento caduto \\((.+)\\)\\. Riprovo fra (.+) s", "OpenWebRX: connection lost ($1). Trying again in $2 s"),
    ("Il ricevitore ora copre (.+) kHz: la frequenza scelta è fuori\\. Scegli un'altra banda o un'altra frequenza", "The receiver now covers $1 kHz: your frequency is outside. Choose another band or frequency"),
    ("KiwiSDR non raggiungibile: (.+)", "KiwiSDR cannot be reached: $1"), ("KiwiSDR: collegamento caduto \\((.+)\\)\\. Riprovo fra (.+) s", "KiwiSDR: connection lost ($1). Trying again in $2 s"),
    ("Il gestore di questo KiwiSDR accetta pochi programmi esterni insieme(?: \\(massimo (.+)\\))?: scegline un altro", "The owner of this KiwiSDR accepts only a few external programs at a time ($1): choose another"),
    ("Non riesco a salvare lo spezzone: (.+)", "Cannot save the clip: $1"),
    // HF Selcall and IBP beacons
    ("([A-Z0-9]+) (.+), sentito a 100 W", "$1 $2, heard at 100 W"), ("([A-Z0-9]+) (.+), sentito fino a (.+) W", "$1 $2, heard down to $3 W"),
    ("A tutti \\((\\d+)\\) da (\\d+), (.+)", "To all ($1) from $2, $3"), ("Al gruppo (\\d+) da (\\d+), (.+)", "To group $1 from $2, $3"), ("A (\\d+) da (\\d+), (.+)", "To $1 from $2, $3"),
    ("chiamata telefonica al numero (.+)", "telephone call to number $1"), ("messaggio: (.*)", "message: $1"), ("comando (\\d+) non noto", "unknown command $1"), ("EMERGENZA, (.+)", "EMERGENCY, $1"),
    ("posizione (.+) alle (.+), emisfero non indicato", "position $1 at $2, hemisphere not given"), ("posizione (\\d+)°(\\d+),(\\d+)′(.) (\\d+)°(\\d+),(\\d+)′(.)", "position $1°$2.$3′$4 $5°$6.$7′$8"),
    ("OFDM a (\\d+) portanti, (.+) baud, di solito cifrato: contenuto non leggibile", "$1-carrier OFDM, $2 baud, usually encrypted: content not readable"),
    ("radio digitale \\(DRM\\), modo ([A-D]): nome della stazione non ancora letto, audio non decodificato", "digital radio (DRM), mode $1: station name not read yet, sound not decoded"),
    ("The Buzzer: ronzio ogni (.+) s, stazione militare russa", "The Buzzer: a buzz every $1 s, Russian military station"),
    ("(\\d+) baud, si sente un solo tono: sposta la sintonia di qualche centinaio di Hz", "$1 baud, only one tone is heard: move the tuning by a few hundred Hz"),
    ("(\\d+) bit corretti", "$1 bits corrected"),
    ("toni spostati di (.+) Hz", "tones off by $1 Hz"),
    ("(.+), chiamata selettiva (.+)", "$1, selective call $2"),
    ("chiamata selettiva (.+)", "selective call $1"),
    ("(\\d+) baud, (CRC corretto|compressione sconosciuta|dati compressi o binari, CRC corretto)", "$1 baud, $2"),
    ("(\\d+) bit/s senza correzione", "$1 bit/s, uncorrected"),
    ("(\\d+) bit/s senza correzione, (.+)", "$1 bit/s, uncorrected, $2"),
    ("(\\d+) bit/s, intercalatore lungo, (.+)", "$1 bit/s, long interleaving, $2"),
    ("(\\d+) bit/s, intercalatore corto, (.+)", "$1 bit/s, short interleaving, $2"),
    ("tipo (\\d+)", "type $1"), ("canale (.+)", "channel $1"), ("umidità (.+)", "humidity $1"), ("pioggia (.+)", "rain $1"), ("vento da (.+)", "wind from $1"), ("vento (.+)", "wind $1"), ("dispositivo ([0-9A-F]+)", "device $1"), ("(!.+) → tutti", "$1 → everyone"),
    ("ASCII a (\\d) bit", "$1-bit ASCII"),
    // longwave
    ("telegramma, indirizzo (.+)", "telegram, address $1"), ("radiofaro di navigazione, nota a (.+) Hz, ogni (.+) s", "navigation beacon, $1 Hz tone, every $2 s"), ("radiofaro ([A-Z0-9]+)", "beacon $1"),
    ("(\\d+) baud, usata dalle stazioni navali VLF \\(cifrate\\) e dal DGPS", "$1 baud, used by naval VLF stations (encrypted) and by DGPS"), ("correzioni GPS, (\\d+) baud, parità corretta", "GPS corrections, $1 baud, correct parity"),
    ("correzioni GPS per la navigazione, (\\d+) baud", "GPS corrections for navigation, $1 baud"), ("((?:ora|oggi|domani|cambio|secondo|anomalia)[^,]*), (.+)", "$1, $2"),
    ("(.+), sentito a 100 W", "$1, heard at 100 W"),
    ("(.+), sentito fino a (.+)", "$1, heard down to $2"),
])
