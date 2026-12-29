import Foundation

/// A frequency where something specific is usually heard.
public struct KnownFrequency: Identifiable, Equatable, Sendable {
    public enum Group: String, CaseIterable, Sendable, Identifiable {
        case ham = "Radioamatori", cb = "Banda cittadina", data = "Sensori e dati", beacons = "Radiofari", time = "Segnali orari", longwave = "Onde lunghe", air = "Aerei", sea = "Navi", weather = "Meteo", ale = "ALE", military = "Militari", odd = "Spie e disturbatori", broadcast = "Emittenti", ndb = "Radiofari aeronautici (NDB)"
        public var id: String { rawValue }
    }
    /// Hours of transmission in UTC, on some days of the week.
    public struct Slot: Equatable, Sendable {
        /// Monday = 1, Tuesday = 2, Wednesday = 4…; 0 = irregular, or only on some dates.
        public let days: Int
        /// Minutes from midnight; `to` before `from` means the day after.
        public let from: Int, to: Int
        public init(days: Int, from: Int, to: Int) { self.days = days; self.from = from; self.to = to }
        /// `day` 0 = Monday.
        func on(day: Int, minute m: Int) -> Bool {
            let today = days & (1 << day) != 0, yesterday = days & (1 << ((day + 6) % 7)) != 0
            return from < to ? today && m >= from && m < to : today && m >= from || yesterday && m < to
        }
    }
    /// The published one, which for many services is the centre of the signal.
    public let kHz: Double
    /// The one to set on the receiver.
    public let dial: Double
    public let mode: KiwiMode, name: String, group: Group
    /// Station, channel or identifier on this frequency, when one name covers several.
    public var label = ""
    /// ISO code of the country, for the entries that come from the published lists; those names are not translated.
    public var country = ""
    /// Empty: always, or not known.
    public var slots: [Slot] = []
    public var id: String { "\(group.rawValue) \(country) \(name) \(mode.rawValue) \(kHz) \(label)" }

    public init(kHz: Double, dial: Double, mode: KiwiMode, name: String, group: Group, label: String = "", country: String = "", slots: [Slot] = []) {
        self.kHz = kHz; self.dial = dial; self.mode = mode; self.name = name; self.group = group; self.label = label; self.country = country; self.slots = slots
    }
    /// Where the signal falls: a narrow stretch if the centre is known, otherwise the whole channel.
    var span: ClosedRange<Double> {
        if dial != kHz { return kHz - 0.5...kHz + 0.5 }
        switch mode {
        case .usb: return kHz...kHz + 3
        case .lsb: return kHz - 3...kHz
        case .cw: return kHz - 0.35...kHz + 0.35
        default: return kHz - 4.5...kHz + 4.5
        }
    }
    /// On the air according to the schedule: nil if there is no schedule, or it has expired, or it is irregular.
    public func onAir(_ now: Date = Date()) -> Bool? {
        guard !slots.isEmpty, now < Self.scheduleEnd else { return nil }
        let m = Int((now.timeIntervalSince1970 / 60).rounded(.down)), day = (m / 1440 + 3) % 7      // 1 January 1970 was a Thursday
        if slots.contains(where: { $0.on(day: day, minute: m % 1440) }) { return true }
        return slots.contains { $0.days == 0 } ? nil : false
    }
    /// Last moment of validity of the published schedules (`scripts/known.py` renews them twice a year).
    public static let scheduleEnd: Date = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        return (f.date(from: KnownData.until) ?? .distantPast).addingTimeInterval(86400)
    }()

    /// What is usually on this radio frequency: two names at most, most precise first. It is a hint, not a recognition.
    /// Aeronautical beacons are left out (the same frequency is used all over the world), and so is whoever is off the air at this hour.
    public static func near(_ kHz: Double, now: Date = Date()) -> [KnownFrequency] {
        var names = Set<String>()
        let l = all.filter { $0.group != .ndb && $0.span.contains(kHz) && $0.onAir(now) != false }
        func width(_ f: KnownFrequency) -> Double { f.span.upperBound - f.span.lowerBound }
        return Array(l.sorted { (width($0), abs($0.kHz - kHz)) < (width($1), abs($1.kHz - kHz)) }.filter { names.insert($0.name).inserted }.prefix(2))
    }
    /// Services such as NAVTEX (518) or weather fax are published by the centre of the signal: tuned exactly there in SSB it falls at 0 Hz, where the filter cuts it.
    /// Gives the entry whose `dial` must be used instead; nil if the frequency can be tuned as it is.
    public static func centred(_ kHz: Double) -> KnownFrequency? {
        let l = all.filter { $0.group != .ndb && $0.mode != .cw }
        if l.contains(where: { abs($0.dial - kHz) < 0.005 }) { return nil }
        return l.first { $0.mode == .usb && $0.dial != $0.kHz && abs($0.kHz - kHz) < 0.005 }
    }
    public static let navtex: [KnownFrequency] = all.filter { $0.name.hasPrefix("NAVTEX") }
    public static let wspr: [KnownFrequency] = all.filter { $0.name == "WSPR" }

    public static let all: [KnownFrequency] = {
        var l: [KnownFrequency] = [], seen = Set<String>()
        func add(_ f: KnownFrequency) { if seen.insert(f.id).inserted { l.append(f) } }
        for (g, rows) in table { for r in rows.split(separator: "\n") {
            let p = r.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            read(p[0], p[2]) { add(KnownFrequency(kHz: $0, dial: $1, mode: $2, name: p[1], group: g, label: $3, slots: $4)) }
        } }
        let groups: [String: Group] = ["ham": .ham, "odd": .odd, "military": .military, "weather": .weather, "air": .air, "sea": .sea, "broadcast": .broadcast, "ndb": .ndb]
        for r in KnownData.rows.split(separator: "\n") {
            let p = r.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard p.count == 5, let g = groups[p[0]] else { continue }
            read(p[1], p[4]) { add(KnownFrequency(kHz: $0, dial: $1, mode: $2, name: p[3], group: g, label: $3, country: p[2] == "--" ? "" : p[2], slots: $4)) }
        }
        return l
    }()
    /// `USB -1.5` and `518:label@06001800 …`: published frequency, dial, mode, label and hours of each entry.
    private static func read(_ how: String, _ list: String, _ add: (Double, Double, KiwiMode, String, [Slot]) -> Void) {
        let m = how.split(separator: " "), shift = m.count > 1 ? Double(m[1]) ?? 0 : 0
        guard let mode = m.first.flatMap({ KiwiMode(rawValue: String($0)) }) else { return }
        for e in list.split(separator: " ") {
            let at = e.split(separator: "@"), n = at[0].split(separator: ":", maxSplits: 1)
            guard let k = Double(n[0]) else { continue }
            let slots: [Slot] = at.count < 2 ? [] : at[1].split(separator: ",").compactMap { s in
                let p = s.split(separator: "/"), t = Int(p[p.count - 1]) ?? 0, a = t / 10000, b = t % 10000
                return Slot(days: p.count > 1 ? Int(p[0]) ?? 0 : 127, from: a / 100 * 60 + a % 100, to: b / 100 * 60 + b % 100)
            }
            add(k, ((k + shift) * 1000).rounded() / 1000, mode, n.count > 1 ? n[1].replacingOccurrences(of: "_", with: " ") : "", slots)
        }
    }

    /// Mode (and offset between dial and published centre) | name | kHz[:label]. Our own selection; `KnownData` adds the published schedules.
    /// Sources: IARU Region 1 band plan and WSJT-X; ITU Radio Regulations Appendix 27 and US 47 CFR 87.263 (air routes and company channels), Appendix 17 (ship channels);
    /// dumphfdl's HFDL system table 52; W. Hepburn's VOLMET and coast station lists (2025); BIPM time signals (2026); DWD and NOAA (rfax); HFLINK, NCDXF, AirNav Ireland;
    /// ITU for distress; IARU Region 1 VHF and UHF band plans, ETSI and ECC for PMR446, LPD433 and 868 MHz, SondeHub for the balloon sites; priyom.org, UDXF and the Btown Monitoring Post for the military and the airlines.
    private static let table: [(Group, String)] = [
        (.ham, """
        USB | FT8 | 1840 3573 5357 7074 10136 14074 18100 21074 24915 28074
        USB | FT8, spedizioni | 3567 10131 14090 18095 21091 24911 28091
        USB | FT4 | 3575 7047.5 10140 14080 18104 21140 24919 28180
        USB | JS8 | 3578 7078 10130 14078 21078 28078
        USB | WSPR | 136 474.2 1836.6 3568.6 5364.7 7038.6 10138.7 14095.6 18104.6 21094.6 24924.6 28124.6
        USB | FST4W | 136 474.2 1836.8 3568.6 7038.6 10138.7 14095.6 18104.6 21094.6 24924.6 28124.6
        USB | FST4 | 136 474.2 1839
        USB | JT65 | 1838 3570 5357 7076 10138 14076 18102 21076 24917 28076
        USB | JT9 | 136 474.2 1839 3572 5357 7078 10140 14078 18104 21078 24919 28078
        USB | PSK31, Hell, Olivia | 3580 7040 10142 14070 21070 28120
        USB | RTTY | 3585 7043 14083 21083 28083
        USB | VarAC | 14105
        LSB | SSTV e immagini | 3735 7165
        USB | SSTV e immagini | 14230 21340 28680
        LSB | Voce digitale (FreeDV) | 3630 7070
        USB | Voce digitale (FreeDV) | 14130 18150 21180 24960 28330
        USB | APRS | 10147.3
        USB | Packet | 14103.5
        CW | Telegrafia a bassa potenza | 1836 3560 7030 10116 14060 18086 21060 24906 28060
        CW | Telegrafia lenta | 3555 14055 21055
        LSB | Voce a bassa potenza | 3690 7090
        USB | Voce a bassa potenza | 14285 18130 21285 28360
        LSB | Emergenza radioamatori | 3760 7110
        USB | Emergenza radioamatori | 14300 18160 21360
        NBFM | Chiamata in FM | 29600 51510 70450 145500 433500 1297500
        USB | MSK144, tracce di meteore | 50380:Europa 50260:America 70230:Europa 144360:Europa 144150:America 432360
        USB | FT8, FT4 e simili, VHF e UHF | 50313:FT8 50318:FT4 70154:FT8 144170:FT4 144174:FT8 432174:FT8 1296174:FT8
        USB | WSPR, VHF e UHF | 50293 70091 144489 432300
        CW | Chiamata in telegrafia, VHF e UHF | 50090 144050 432050
        USB | Chiamata in SSB, VHF e UHF | 50150 70200 144300 432200 1296200
        NBFM | APRS in VHF | 144800:Europa 144390:America 145825:satelliti
        NBFM | LoRa APRS | 433775
        NBFM | Stazione spaziale (ISS) | 145800:voce_e_SSTV 145825:APRS 437800:ripetitore
        NBFM | Voce digitale, chiamata | 145375 433450
        NBFM | Cercapersone dei radioamatori (DAPNET) | 439987.5
        NBFM | Ponti radioamatori, VHF | 145600:RV48 145612.5:RV49 145625:RV50 145637.5:RV51 145650:RV52 145662.5:RV53 145675:RV54 145687.5:RV55 145700:RV56 145712.5:RV57 145725:RV58 145737.5:RV59 145750:RV60 145762.5:RV61 145775:RV62 145787.5:RV63
        NBFM | Ponti radioamatori, UHF | 438650:R70 438675:R71 438700:R72 438725:R73 438750:R74 438775:R75 438800:R76 438825:R77 438850:R78 438875:R79 438900:R80 438925:R81 438950:R82 438975:R83 439000:R84 439025:R85 439050:R86 439075:R87 439100:R88 439125:R89 439150:R90 439175:R91 439200:R92 439225:R93 439250:R94 439275:R95 439300:R96 439325:R97 439350:R98 439375:R99 439400:R100 439425:R101
        """),
        (.cb, """
        NBFM | CB, canali 1-40 in FM | 26965:1 26975:2 26985:3 27005:4 27015:5 27025:6 27035:7 27055:8 27065:9 27075:10 27085:11 27105:12 27115:13 27125:14 27135:15 27155:16 27165:17 27175:18 27185:19 27205:20 27215:21 27225:22 27255:23 27235:24 27245:25 27265:26 27275:27 27285:28 27295:29 27305:30 27315:31 27325:32 27335:33 27345:34 27355:35 27365:36 27375:37 27385:38 27395:39 27405:40
        AM | CB, canali 1-40 in AM | 26965:1 26975:2 26985:3 27005:4 27015:5 27025:6 27035:7 27055:8 27065:9 27075:10 27085:11 27105:12 27115:13 27125:14 27135:15 27155:16 27165:17 27175:18 27185:19 27205:20 27215:21 27225:22 27255:23 27235:24 27245:25 27265:26 27275:27 27285:28 27295:29 27305:30 27315:31 27325:32 27335:33 27345:34 27355:35 27365:36 27375:37 27385:38 27395:39 27405:40
        NBFM | PMR446, canali 1-16 | 446006.25:1 446018.75:2 446031.25:3 446043.75:4 446056.25:5 446068.75:6 446081.25:7 446093.75:8 446106.25:9 446118.75:10 446131.25:11 446143.75:12 446156.25:13 446168.75:14 446181.25:15 446193.75:16
        NBFM | LPD433, canali 1-69 | 433075:1 433100:2 433125:3 433150:4 433175:5 433200:6 433225:7 433250:8 433275:9 433300:10 433325:11 433350:12 433375:13 433400:14 433425:15 433450:16 433475:17 433500:18 433525:19 433550:20 433575:21 433600:22 433625:23 433650:24 433675:25 433700:26 433725:27 433750:28 433775:29 433800:30 433825:31 433850:32 433875:33 433900:34 433925:35 433950:36 433975:37 434000:38 434025:39 434050:40 434075:41 434100:42 434125:43 434150:44 434175:45 434200:46 434225:47 434250:48 434275:49 434300:50 434325:51 434350:52 434375:53 434400:54 434425:55 434450:56 434475:57 434500:58 434525:59 434550:60 434575:61 434600:62 434625:63 434650:64 434675:65 434700:66 434725:67 434750:68 434775:69
        USB | CB, chiamata internazionale in SSB | 27555
        """),
        (.beacons, """
        CW | Radiofari IBP | 14100 18110 21150 24930 28200
        CW | DK0WCY, avvisi di aurora | 10144
        CW | OK0EPB, pendolo | 7039.4
        CW | Radiofari russi a una lettera | 3593.7:D 3593.8:P 3593.9:S 3594:C 3594.1:A 3594.2:F 3594.3:K 3594.4:M 4557.7:D 4557.8:P 4557.9:S 4558:C 4558.1:A 4558.2:F 4558.3:K 4558.4:M 5153.7:D 5153.8:P 5153.9:S 5154:C 5154.1:A 5154.2:F 5154.3:K 5154.4:M 7038.7:D 7038.8:P 7038.9:S 7039:C 7039.1:A 7039.2:F 7039.3:K 7039.4:M 7508.7:D 7508.8:P 7508.9:S 7509:C 7509.1:A 8494.7:D 8494.8:P 8494.9:S 8495:C 8495.1:A 8495.2:F 8495.3:K 8495.4:M 10871.7:D 10871.8:P 10871.9:S 10872:C 10872.1:A 10872.2:F 10872.3:K 10872.4:M 13527.7:D 13527.8:P 13527.9:S 13528:C 13528.1:A 13528.2:F 13528.3:K 13528.4:M 16331.7:D 16331.8:P 16331.9:S 16332:C 16332.1:A 16332.2:F 16332.3:K 16332.4:M 20047.7:D 20047.8:P 20047.9:S 20048:C 20048.1:A 20048.2:F 20048.3:K 20048.4:M 3168.5:L 4603:D 5156.8:L 5620:W 5620:G 5620:K 8029:W 8029:G 8029:K 8484.5:P 8497.8:L 9116.8:M
        """),
        (.time, """
        CW | DCF77, Germania | 77.5
        CW | MSF, Regno Unito | 60
        CW | RBU, Russia | 66.66
        CW | ALS162, Francia | 162
        CW | RWM, Russia | 4996 9996 14996
        USB -1.5 | Segnali Beta, Russia | 20.5 23 25 25.1 25.5
        AM | Italcable, Italia | 10000 15000
        AM | MIKES, Finlandia | 25000
        AM | WWV, Stati Uniti | 2500 5000 10000 15000 20000 25000
        AM | WWVH, Hawaii | 2500 5000 10000 15000
        CW | WWVB, Stati Uniti | 60
        CW | JJY, Giappone | 40 60
        CW | BPC, Cina | 68.5
        AM | BPM, Cina | 2500 5000 10000 15000
        AM | HLA, Corea del Sud | 5000
        AM | LOL, Argentina | 10000 15000
        AM | PPE, Brasile | 10000
        """),
        (.longwave, """
        CW | SAQ Grimeton, poche volte l'anno | 17.2
        USB -1.5 | Navigazione Alpha, Russia | 11.905 12.649 14.881
        USB -1.5 | Marina norvegese JXN | 16.4
        USB -1.5 | Marina francese HWU | 15.1 18.3 20.9 21.75 22.6
        USB -1.5 | Marina britannica | 19.58 22.1
        USB -1.5 | Marina italiana ICV, Tavolara | 20.27 20.76
        USB -1.5 | Marina tedesca DHO38 | 23.4
        USB -1.5 | Marina russa | 18.1 18.9 21.1
        USB -1.5 | Marina degli Stati Uniti, Islanda | 37.5
        USB -1.5 | Marina degli Stati Uniti, Niscemi | 45.9
        USB -1.5 | Marina degli Stati Uniti, America e Pacifico | 17.8:NAA 21.4:NPM 24:NAA 24.6:NLK 24.8:NLF 25.2:NML
        USB -1.5 | Marina australiana NWC | 19.8
        USB -1.5 | Marina giapponese JJI | 22.2
        USB -1.5 | Loran-C cinese BPL | 100
        USB -1.5 | Comandi alle reti elettriche (EFR) | 129.1 135.6 139
        AM | Radio Romania, Antena Satelor | 153
        AM | Polskie Radio, Polonia | 225
        AM | Radio Algerina, Chaîne 3 | 252
        """),
        (.air, """
        USB | Rotte atlantiche, voce | 2872 2899 2962 2971 3016 3476 4675 5598 5616 5649 6622 6628 8825 8831 8864 8879 8891 8906 11279 11309 11336 13291 13306 17946
        USB | Rotte europee, voce | 3479 5661 6598 10084 13288 17961
        USB | VOLMET Shannon, voce | 3413 5505 8957 13264
        USB | VOLMET RAF, voce | 5450 11253
        USB | VOLMET Russia, voce | 2941 6617 8939 11297
        USB | HFDL Shannon | 2998 3455 5547 6532 8843 8942 10081 11384
        USB | HFDL Reykjavik | 3900 5720 6712 8977 11184 15025 17985
        USB | HFDL Canarie | 6529 8948 11348 13303 17928 21955
        USB | HFDL Bahrein | 2986 5544 6646 8885 10030 13312 17967 21982
        USB | HFDL Krasnojarsk | 5622 6596 8886 10087 13321 17912 21990
        USB | HFDL Johannesburg | 3016 4681 5529 8834 11321 13321 17922 21949
        USB | HFDL New York | 5652 6661 8912 11387 13276 17919 21931
        USB | HFDL San Francisco | 5508 6559 8927 10081 11327 13276 17919 21934
        USB | HFDL Barrow, Alaska | 2944 2992 3007 3497 4654 4687 5529 5538 5544 6646 8927 8936 10027 10093 11354 17919 17934 21928 21937
        USB | HFDL Molokai, Hawaii | 5514 6565 8912 8936 10027 11312 11348 13276 13312 13324 17919 21937
        USB | HFDL Panama | 5589 6589 8894 10063 13264 17901
        USB | HFDL Santa Cruz, Bolivia | 4660 6628 8957 11318 13315 17916 21997
        USB | HFDL Hat Yai, Thailandia | 5655 6535 8825 10066 13270 17928 21949
        USB | HFDL Muan, Corea del Sud | 2941 5502 6619 8939 10060 13342 17958 21931
        USB | HFDL Guam | 5451 6652 8927 11306 13312 17919 21928
        USB | HFDL Auckland | 5583 6535 8921 10084 13351 17916
        USB | Rotte africane, voce | 2851 2878 3419 3425 3467 4657 5493 5652 5658 6559 6574 6673 8894 8903 11300 11330 13273 13288 13294 17961
        USB | Rotte del Medio Oriente, voce | 2944 2992 3467 3473 4669 5658 5667 6625 6631 8918 8951 10018 11375 13288 13312 17961
        USB | Rotte dell'Oceano Indiano, voce | 3476 5634 8879 13306 17961
        USB | Rotte dell'Asia centrale e Siberia, voce | 3004 3019 4678 5646 5664 6592 10096 13303 13315 17958
        USB | Rotte dell'Asia orientale, voce | 3016 3485 3491 5655 5670 6571 8897 10042 11396 13297 13303 13309 17907
        USB | Rotte del Sud-est asiatico, voce | 3470 3485 5649 5655 6556 8942 10066 11396 13309 13318 17907
        USB | Rotte dei Caraibi, voce | 2887 3455 5520 5550 6577 6586 8846 8918 11387 11396 13297 17907
        USB | Rotte del Sud America, voce | 2944 3479 4669 5526 6649 8855 10024 10096 11360 13297 17907
        USB | Rotte del Sud Atlantico, voce | 2854 2935 3452 5565 6535 8861 11291 13315 13357 17955
        USB | Rotte del Pacifico centro-orientale, voce | 2869 3413 4657 5547 5574 6673 8843 10057 11282 13300 17904
        USB | Rotte del Pacifico centro-occidentale, voce | 2998 3455 4666 5652 5661 6532 6562 8903 10081 11384 13300 17904
        USB | Rotte del Pacifico settentrionale, voce | 2932 5628 6655 6661 10048 11330 13300 17904
        USB | Rotte del Pacifico meridionale, voce | 3467 5559 5643 8867 10084 11327 13300 17904
        USB | Voli interni in Russia, voce | 2655 2920 4672 4712 4736 4755 5560 5568 6672
        USB | Voli interni in Asia centrale, voce | 4728
        USB | Voli interni in Grecia, voce | 2989
        USB | Voli interni in Australia, voce | 3452 3461 6541 6565 6610 8822 8831 8843
        USB | Voli interni in Alaska, voce | 2866 2875 2911 2956 3449 3470 5167.5 5472 5484 5490 5496 5631 6580 6604 8855 8876 10066 11357 11363
        USB | Piattaforme petrolifere USA, voce | 2878 3019 3434 4672 5463 5508
        USB | Stockholm Radio, servizio alle compagnie | 3494 5541 8930 11190 11345 13342 17916 23210
        USB | New York e San Francisco, servizio alle compagnie | 3494 6640 8933 10075 11342 13348 17925 21964
        USB | Compagnie aeree: reti proprie | 3007:Air_New_Zealand 5646:Saudia 6592:Aeroflot 6637:Air_New_Zealand 6640:Aeromexico 8829:Turkish 8855:Jetstar 8924:Praga 8927:Ethiopian 8936:Iberia 8989:Saudia 9003:Royal_Jordanian 10072:Air_New_Zealand 11190:Iran_Air 11193:Aeroflot 11206:Turkish 11256:Ethiopian 11288:Saudia 13327:Iberia 13330:Kenya_Airways 13333:Air_New_Zealand 13339:Saudia 13339:Aeromexico 17931:Ethiopian 17934:Iberia 17934:Cubana 17940:Air_New_Zealand
        USB | Compagnie aeree: canali mondiali assegnati | 3007 3010 3013 3497 4654 4687 5529 5532 5535 5538 5541 5544 6637 6640 6643 6646 8921 8924 8927 8930 8933 8936 10027 10030 10033 10069 10072 10075 10078 11342 11345 11348 11351 11354 13324 13327 13330 13333 13336 13339 13342 13345 13348 13351 17916 17919 17922 17925 17928 17931 17934 17937 17940 21940 21943 21946 21949 21952 21955 21958 21961 21964 21967 21970 21973 21976 21979 21982 21985 21988 21991 21994 21997
        USB | Collaudi Airbus, Tolosa | 11345
        USB | Ricerca e soccorso, voce | 3023 5680
        AM | Emergenza aerea, voce | 121500:civile 243000:militare
        AM | Ricerca e soccorso in VHF, voce | 123100
        AM | Da aereo a aereo, voce | 123450
        NBFM | VDL2, messaggi degli aerei | 136975:comune_a_tutto_il_mondo 136725:Europa 136775:Europa 136825:Europa 136875:Europa 136650:America 136700:America 136800:America
        AM | ACARS, messaggi degli aerei | 131525 131550 131725 131825 129125:America 130025:America 130425:America 130450:America 131125:America 131450:Giappone
        NBFM | ADS-B, posizione degli aerei | 1090000
        NBFM | UAT, aerei leggeri e meteo (con chiavetta) | 978000:America
        """),
        (.sea, """
        USB -1 | NAVTEX internazionale | 518
        USB -1 | NAVTEX nazionale | 490
        USB -1 | NAVTEX in onde corte | 4209.5
        USB -1.5 | DSC, chiamate di soccorso | 2187.5 4207.5 6312 8414.5 12577 16804.5
        USB -1.5 | Soccorso in telescrivente (SITOR) | 2174.5 4177.5 6268 8376.5 12520 16695
        USB | Soccorso in mare, voce | 2182 4125 6215 8291 12290 16420
        USB -1.5 | Avvisi ai naviganti in SITOR | 4210 6314 8416.5 12579 16806.5 19680.5 22376
        NBFM | DSC in VHF, canale 70 | 156525
        NBFM | Inmarsat-C, avvisi alle navi (con chiavetta e antenna adatta) | 1537700:Atlantico_ovest 1541450:Atlantico_est,_Pacifico 1537100:Indiano
        NBFM | AIS, posizione delle navi | 161975:AIS_1 162025:AIS_2
        NBFM | Soccorso e chiamata in VHF, voce | 156800:16
        NBFM | Meteomar, bollettino continuo in Italia | 156425:68
        NBFM | Marina VHF, canali a una frequenza | 156300:6 156400:8 156450:9 156500:10 156550:11 156600:12 156650:13 156700:14 156750:15 156850:17 156375:67 156425:68 156475:69 156575:71 156625:72 156675:73 156725:74 156875:77
        NBFM | Marina VHF, stazioni costiere | 160650:1 160700:2 160750:3 160800:4 160850:5 160950:7 161500:18 161550:19 161600:20 161650:21 161700:22 161750:23 161800:24 161850:25 161900:26 161950:27 162000:28 160625:60 160675:61 160725:62 160775:63 160825:64 160875:65 160925:66 161525:78 161575:79 161625:80 161675:81 161725:82 161775:83 161825:84 161875:85 161925:86
        USB | Radio costiere italiane | 1852:Palermo 1855:San_Benedetto_del_Tronto 1876:Lampedusa 1888:Roma 2579:Bari 2591:Livorno 2600:Mazara_del_Vallo 2624:Trieste 2628:Augusta 2632:Napoli 2656:Ancona 2663:Crotone 2680:Cagliari 2719:Porto_Torres 2722:Genova 2789:Messina
        USB | Radio costiere del Mediterraneo | 1696:La_Garde 1704:Malaga 1743:La_Goulette 1755:Palma 1767:Valencia 1792:Algeri 1911:Annaba 2197:Tripoli 2624:Rodi 2625:Malta 2662:Tartus 2670:Tunisi 2677:La_Garde 2719:Orano 2730:Limnos 2799:Iraklio 2830:Corfù
        USB | Radio costiere del Mar Nero e del Baltico | 1650:Tallinn 1674:Tingstäde 1779:Bjuröklubb 1797:Gislövshammar 2586:Rønne 2591:Polonia 2650:Odessa 2650:Berdjansk 2733:Härnösand 2748:Costanza
        USB | Da nave a nave, voce | 4146 4149 4417 6224 6227 6230 6516 8294 8297 12353 12356 12359 16528 16531 16534 18825 18828 18831 22159 22162 22165 22168 22171 25100 25103 25106 25109 25112 25115 25118
        USB | Stazioni costiere, canali 4 MHz | 4357:401 4360:402 4363:403 4366:404 4369:405 4372:406 4375:407 4378:408 4381:409 4384:410 4387:411 4390:412 4393:413 4396:414 4399:415 4402:416 4405:417 4408:418 4411:419 4414:420 4417:421 4420:422 4423:423 4426:424 4429:425 4432:426 4435:427
        USB | Stazioni costiere, canali 6 MHz | 6501:601 6504:602 6507:603 6510:604 6513:605 6516:606 6519:607 6522:608
        USB | Stazioni costiere, canali 8 MHz | 8719:801 8722:802 8725:803 8728:804 8731:805 8734:806 8737:807 8740:808 8743:809 8746:810 8749:811 8752:812 8755:813 8758:814 8761:815 8764:816 8767:817 8770:818 8773:819 8776:820 8779:821 8782:822 8785:823 8788:824 8791:825 8794:826 8797:827 8800:828 8803:829 8806:830 8809:831 8812:832
        USB | Stazioni costiere, canali 12 MHz | 13077:1201 13080:1202 13083:1203 13086:1204 13089:1205 13092:1206 13095:1207 13098:1208 13101:1209 13104:1210 13107:1211 13110:1212 13113:1213 13116:1214 13119:1215 13122:1216 13125:1217 13128:1218 13131:1219 13134:1220 13137:1221 13140:1222 13143:1223 13146:1224 13149:1225 13152:1226 13155:1227 13158:1228 13161:1229 13164:1230 13167:1231 13170:1232 13173:1233 13176:1234 13179:1235 13182:1236 13185:1237 13188:1238 13191:1239 13194:1240 13197:1241
        USB | Stazioni costiere, canali 16 MHz | 17242:1601 17245:1602 17248:1603 17251:1604 17254:1605 17257:1606 17260:1607 17263:1608 17266:1609 17269:1610 17272:1611 17275:1612 17278:1613 17281:1614 17284:1615 17287:1616 17290:1617 17293:1618 17296:1619 17299:1620 17302:1621 17305:1622 17308:1623 17311:1624 17314:1625 17317:1626 17320:1627 17323:1628 17326:1629 17329:1630 17332:1631 17335:1632 17338:1633 17341:1634 17344:1635 17347:1636 17350:1637 17353:1638 17356:1639 17359:1640 17362:1641 17365:1642 17368:1643 17371:1644 17374:1645 17377:1646 17380:1647 17383:1648 17386:1649 17389:1650 17392:1651 17395:1652 17398:1653 17401:1654 17404:1655 17407:1656
        USB | Stazioni costiere, canali 18 MHz | 19755:1801 19758:1802 19761:1803 19764:1804 19767:1805 19770:1806 19773:1807 19776:1808 19779:1809 19782:1810 19785:1811 19788:1812 19791:1813 19794:1814 19797:1815
        USB | Stazioni costiere, canali 22 MHz | 22696:2201 22699:2202 22702:2203 22705:2204 22708:2205 22711:2206 22714:2207 22717:2208 22720:2209 22723:2210 22726:2211 22729:2212 22732:2213 22735:2214 22738:2215 22741:2216 22744:2217 22747:2218 22750:2219 22753:2220 22756:2221 22759:2222 22762:2223 22765:2224 22768:2225 22771:2226 22774:2227 22777:2228 22780:2229 22783:2230 22786:2231 22789:2232 22792:2233 22795:2234 22798:2235 22801:2236 22804:2237 22807:2238 22810:2239 22813:2240 22816:2241 22819:2242 22822:2243 22825:2244 22828:2245 22831:2246 22834:2247 22837:2248 22840:2249 22843:2250 22846:2251 22849:2252 22852:2253
        USB | Stazioni costiere, canali 25 MHz | 26145:2501 26148:2502 26151:2503 26154:2504 26157:2505 26160:2506 26163:2507 26166:2508 26169:2509 26172:2510
        """),
        (.weather, """
        USB -1.9 | Fax DWD, Amburgo | 3855 7880 13882.5
        USB -1.9 | Fax Northwood, Regno Unito | 2618.5 4610 8040 11086.5
        USB -1.9 | Fax Atene | 4481 8105
        USB -1.9 | Fax Boston | 4235 6340.5 9110 12750
        NBFM | Radiosonde RS41, lanci verso le 11 e le 23 UTC | 402500:Altenstadt 403200:Budapest 403500:Cagliari,_Galatina,_Payerne 403700:Cuneo 403900:Bolzano 404000:Udine 404500:Trapani,_Stoccarda 404600:Bologna 404900:Novara 405000:L'Aquila 405500:Bracciano 405800:Pratica_di_Mare
        NBFM | Radiosonde DFM, M10, M20 e iMet, secondo il paese | 402000 402870 403000 404000 405000
        NBFM | Satelliti meteo Meteor-M, immagini (con chiavetta) | 137900:frequenza_abituale 137100:riserva
        NBFM | Meteo NOAA in voce, Nord America | 162400 162425 162450 162475 162500 162525 162550
        USB -1.5 | RTTY DWD, Amburgo | 147.3 4583 7646 10100.8 11039 14467.3
        """),
        (.data, """
        NBFM | Sensori, telecomandi e pressione delle gomme | 433920:Europa 868300:Europa 315000:America 915000:America
        NBFM | dPMR446, canali | 446103.125:1 446109.375:2 446115.625:3 446121.875:4 446128.125:5 446134.375:6 446140.625:7 446146.875:8 446153.125:9 446159.375:10 446165.625:11 446171.875:12 446178.125:13 446184.375:14 446190.625:15 446196.875:16
        NBFM | Meshtastic | 869525:Europa 906875:America
        NBFM | LoRaWAN | 868100 868300 868500
        """),
        (.ale, """
        USB | ALE radioamatori | 3596 7102 10145.5 14109 18106 21096 24926 28146
        USB | ALE aeronautica USA | 3137 4721 5708 6721 9025 11226 13215 15043 18003 23337
        USB | ALE aeronautica britannica | 3086 3095 8980 9022 9028
        USB | ALE aeronautica italiana, Pisa | 3109
        USB | ALE guardia costiera USA (COTHEN) | 8912 13312
        USB | ALE esercito USA e NATO, Kosovo | 8815 8850 8905 8965 9005 9038 11180
        """),
        (.military, """
        USB | Aeronautica USA (HFGCS), voce | 4724 6739 8992 11175 13200 15016
        USB | Aeronautica britannica (TASCOMM), voce | 4742 5702 6733 9031 11247 13257 18018
        USB | Aeronautica francese, voce | 6688 18012 18015
        USB | Aeronautica canadese, voce | 3047 3092 4703 5717 6694 6706 6745 8989 9007 11232 11265 11271 13257 15031 17994 18012 23250
        USB | Aeronautica tedesca, voce | 3143
        USB | Soccorso aereo: Glücksburg e Kinloss, voce | 3116:Glücksburg 4718:Kinloss
        USB | Marina italiana, Roma, voce | 3146 6733
        USB | Guardia costiera USA, aerei, voce | 8980 8983 9034 9037
        USB | Bombardieri russi, voce | 8033 8090 8131 8909
        CW | Bombardieri russi, telegrafia | 8029 8112 8162 8170 8895 8990 8994 9027 9128 11318
        USB | Trasporti militari russi, voce | 6685 8847 11360 18030
        USB | UVB-76, il ronzio russo | 4625
        USB | The Pip, Russia | 3756 5448
        USB | The Squeaky Wheel, Russia | 3363.5 5367
        USB | STANAG 4285, marina francese | 2587.6 4295 4643 6348 7554.6 8478.5 8552.6 8632.6 10264.1 12666.5 17063.4
        USB -1.7 | RTTY, marina olandese | 4280 5667 6358.5 8439 12840.7
        """),
    ]
}
