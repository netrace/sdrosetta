import Foundation

/// Una frequenza dove di solito si sente qualcosa di preciso.
public struct KnownFrequency: Identifiable, Equatable, Sendable {
    public enum Group: String, CaseIterable, Sendable, Identifiable {
        case ham = "Radioamatori", beacons = "Radiofari", time = "Segnali orari", longwave = "Onde lunghe", sea = "Navi", air = "Aerei", weather = "Meteo", ale = "ALE", military = "Militari"
        public var id: String { rawValue }
    }
    /// Quella pubblicata, che per molti servizi è il centro del segnale.
    public let kHz: Double
    /// Quella da impostare sul ricevitore.
    public let dial: Double
    public let mode: KiwiMode, name: String, group: Group
    public var id: String { "\(name) \(kHz)" }

    /// Dove cade il segnale: un tratto stretto se si conosce il centro, altrimenti tutto il canale.
    var span: ClosedRange<Double> {
        if dial != kHz { return kHz - 0.5...kHz + 0.5 }
        switch mode {
        case .usb: return kHz...kHz + 3
        case .lsb: return kHz - 3...kHz
        case .cw: return kHz - 0.35...kHz + 0.35
        default: return kHz - 4.5...kHz + 4.5
        }
    }
    /// Che cosa c'è di solito a questa frequenza radio: al massimo due nomi, dal più preciso. È un indizio, non un riconoscimento.
    public static func near(_ kHz: Double) -> [KnownFrequency] {
        var names = Set<String>()
        return Array(all.filter { $0.span.contains(kHz) }.sorted { ($0.span.upperBound - $0.span.lowerBound, abs($0.kHz - kHz)) < ($1.span.upperBound - $1.span.lowerBound, abs($1.kHz - kHz)) }.filter { names.insert($0.name).inserted }.prefix(2))
    }

    public static let all: [KnownFrequency] = table.flatMap { g, rows in
        rows.split(separator: "\n").flatMap { r -> [KnownFrequency] in
            let p = r.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }, m = p[0].split(separator: " ")
            let shift = m.count > 1 ? Double(m[1])! : 0
            return p[2].split(separator: " ").map { let k = Double($0)!; return KnownFrequency(kHz: k, dial: ((k + shift) * 1000).rounded() / 1000, mode: KiwiMode(rawValue: String(m[0]))!, name: p[1], group: g) }
        }
    }
    /// Modo (e scarto fra sintonia e centro pubblicato) | nome | kHz. Scelta nostra, limitata a ciò che si può sentire dall'Europa.
    /// Fonti: piani di banda IARU Regione 1, HFLINK, NCDXF, DWD e NOAA (rfax), AirNav Ireland, tabella HFDL di ARINC, ITU per il soccorso, priyom.org e UDXF per i militari.
    private static let table: [(Group, String)] = [
        (.ham, """
        USB | FT8 | 1840 3573 5357 7074 10136 14074 18100 21074 24915 28074
        USB | FT4 | 3575 7047.5 10140 14080 18104 21140 24919 28180
        USB | JS8 | 3578 7078 10130 14078 21078 28078
        USB | WSPR | 136 474.2 1836.6 3568.6 5364.7 7038.6 10138.7 14095.6 18104.6 21094.6 24924.6 28124.6
        USB | PSK31, Hell, Olivia | 3580 7040 10142 14070 21070 28120
        USB | RTTY | 3585 7043 14083 21083 28083
        LSB | SSTV e immagini | 3735 7165
        USB | SSTV e immagini | 14230 21340 28680
        USB | APRS | 10147.3
        USB | Packet | 14103.5
        CW | Telegrafia a bassa potenza | 1836 3560 7030 10116 14060 18086 21060 24906 28060
        CW | Telegrafia lenta | 3555 14055 21055 28055
        LSB | Voce a bassa potenza | 3690 7090
        USB | Voce a bassa potenza | 14285 18130 21285 28360
        LSB | Emergenza radioamatori | 3760 7110
        USB | Emergenza radioamatori | 14300 18160 21360
        """),
        (.beacons, """
        CW | Radiofari IBP | 14100 18110 21150 24930 28200
        CW | DK0WCY, avvisi di aurora | 10144
        CW | Radiofari russi a una lettera | 3595 4558 5154 7509 8495 10872 13528 16332 20048
        """),
        (.time, """
        CW | DCF77, Germania | 77.5
        CW | MSF, Regno Unito | 60
        CW | RBU, Russia | 66.66
        CW | TDF, Francia | 162
        CW | RWM, Russia | 4996 9996 14996
        AM | WWV, Stati Uniti | 2500 5000 10000 15000 20000
        """),
        (.longwave, """
        CW | SAQ Grimeton, poche volte l'anno | 17.2
        USB -1.5 | Marina norvegese JXN | 16.4
        USB -1.5 | Marina francese HWU | 18.3 21.75 22.6
        USB -1.5 | Marina britannica | 19.58 22.1
        USB -1.5 | Marina italiana ICV, Tavolara | 20.27
        USB -1.5 | Marina tedesca DHO38 | 23.4
        USB -1.5 | Marina degli Stati Uniti, Islanda | 37.5
        USB -1.5 | Marina degli Stati Uniti, Niscemi | 45.9
        USB -1.5 | Comandi alle reti elettriche (EFR) | 129.1 135.6 139
        AM | Radio Romania, Antena Satelor | 153
        AM | Polskie Radio, Polonia | 225
        AM | Radio Algerina, Chaîne 3 | 252
        """),
        (.sea, """
        USB -1 | NAVTEX internazionale | 518
        USB -1 | NAVTEX nazionale | 490
        USB -1 | NAVTEX in onde corte | 4209.5
        USB -1.5 | DSC, chiamate di soccorso | 2187.5 4207.5 6312 8414.5 12577 16804.5
        USB | Soccorso in mare, voce | 2182 4125 6215 8291 12290 16420
        USB -1.5 | Avvisi ai naviganti in SITOR | 4210 6314 8416.5 12579 16806.5 19680.5 22376
        """),
        (.air, """
        USB | HFDL Shannon | 2998 3455 5547 6532 8843 8942 10081 11384
        USB | HFDL Reykjavik | 3900 5720 6712 8977 11184 15025 17985
        USB | HFDL Canarie | 6529 8948 11348 13303 17928 21955
        USB | HFDL Bahrein | 5544 8885 10030 13312 17967 21982
        USB | HFDL New York | 6661 8912 11387 13276 17919
        USB | VOLMET Shannon, voce | 3413 5505 8957 13264
        USB | VOLMET RAF, voce | 5450 11253
        USB | VOLMET Russia, voce | 2941 6617 8939 11297
        USB | Rotte atlantiche, voce | 2872 2899 2971 3016 3476 4675 5598 5616 5649 6622 8831 8864 8879 8891 8906 11279 11336 13291 13306 17946
        USB | Ricerca e soccorso, voce | 3023 5680
        """),
        (.weather, """
        USB -1.9 | Fax DWD, Amburgo | 3855 7880 13882.5
        USB -1.9 | Fax Northwood, Regno Unito | 2618.5 4610 8040 11086.5
        USB -1.9 | Fax Atene | 4481 8105
        USB -1.9 | Fax Boston | 4235 6340.5 9110 12750
        USB -1.5 | RTTY DWD, Amburgo | 147.3 4583 7646 10100.8 11039 14467.3
        """),
        (.ale, """
        USB | ALE radioamatori | 3596 7102 10145.5 14109 18106 21096 24926 28146
        USB | ALE aeronautica USA | 3137 4721 5708 6721 9025 11226 13215 15043 18003 23337
        """),
        (.military, """
        USB | Aeronautica USA (HFGCS), voce | 4724 8992 11175 15016
        USB | UVB-76, il ronzio russo | 4625
        USB | The Pip, Russia | 3756 5448
        USB | The Squeaky Wheel, Russia | 3363.5 5367
        USB | STANAG 4285, marina francese | 2587.6 2638.6 4288.6 4295 4643 5215.6 6348 6406 7554.6 8478.5 8552.6 8632.6 9098.6 10264.1 12666.5 12873.6 17063.4
        USB -1.7 | RTTY, marina olandese | 4280 5667 6358.5 8439 12840.7
        """),
    ]
}
