import Foundation

/// A received callsign, ready for PSKReporter.
public struct Spot: Sendable, Equatable {
    /// How far the reading can be trusted.
    public enum Proof: Sendable, Equatable {
        case crc                // message with a correct CRC and callsign written in full
        case repeated(Int)      // modes without a CRC: distinct, identical readings
        case hashed             // callsign derived from a reduced code: it may be somebody else's
        case voice              // transcribed from voice: never sent
    }
    /// Where the receiving antenna is.
    public enum Origin: Sendable, Equatable { case own, remote }

    public var call: String, grid: String?, hz: Int, mode: String, snr: Int?, time: Date, proof: Proof, origin: Origin
    /// `hz`: radio frequency of the signal (dial plus audio). `mode`: ADIF value of MODE or SUBMODE.
    /// `time`: start of the transmission, not end of the reading (for FT8/FT4 the start of the slot).
    public init(call: String, grid: String? = nil, hz: Int, mode: String, snr: Int? = nil, time: Date, proof: Proof, origin: Origin) {
        self.call = Rules.tidy(call); self.grid = grid.flatMap(Rules.grid); self.hz = hz; self.mode = mode.uppercased(); self.snr = snr; self.time = time; self.proof = proof; self.origin = origin
    }
    /// From an FT8/FT4 message with a correct CRC: `from`, `grid` and `text` as in `FtMessage`. Nil if the sender is not known.
    /// In the text, callsigns derived from a code are between < >: the CRC does not cover them.
    public static func ft(mode: String, text: String, from: String?, grid: String?, hz: Int, snr: Int, time: Date, origin: Origin) -> Spot? {
        guard let from else { return nil }
        return Spot(call: from, grid: grid, hz: hz, mode: mode, snr: snr, time: time, proof: text.contains("<\(from)>") ? .hashed : .crc, origin: origin)
    }
}

/// A decoded WSPR signal, for WSPRnet.
public struct WsprSpot: Sendable, Equatable {
    public var call: String, grid: String?, dBm: Int, hz: Int, dialHz: Int, snr: Int, dt: Double, drift: Int, time: Date, reliable: Bool, origin: Spot.Origin
    /// `time`: start of the two-minute slot. `drift` in Hz per minute, `dt` in seconds.
    /// `reliable`: WSPR has no CRC, so the decoder says whether the reading is solid (false also for callsigns derived from a code).
    public init(call: String, grid: String?, dBm: Int, hz: Int, dialHz: Int, snr: Int, dt: Double, drift: Int, time: Date, reliable: Bool, origin: Spot.Origin) {
        self.call = Rules.tidy(call); self.grid = grid.flatMap(Rules.grid); self.dBm = dBm; self.hz = hz; self.dialHz = dialHz; self.snr = snr; self.dt = dt; self.drift = drift; self.time = time; self.reliable = reliable; self.origin = origin
    }
}

/// Why a spot is not sent.
public enum Refusal: String, Sendable {
    case off = "invio spento o dati della stazione incompleti"
    case remote = "ricevuto da un ricevitore in rete, non dalla tua antenna"
    case voice = "nominativo preso dalla voce"
    case unsure = "lettura non abbastanza sicura"
    case call = "nominativo non valido"
    case own = "è il tuo nominativo"
    case frequency = "frequenza ignota o fuori dalle bande radioamatoriali"
    case time = "ora troppo vecchia o nel futuro"
    case duplicate = "già inviato da poco"
}

public enum Rules {
    /// Identical readings required of modes without a CRC.
    public static let repeats = 3
    static let maxAge = 3600.0
    static let withCRC: Set<String> = ["FT8", "FT4", "JS8", "FST4", "Q65", "MSK144"]

    public static func tidy(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }

    /// Amateur callsign, even with prefix or suffix (F/IK1ABC, IK1ABC/P).
    public static func validCall(_ s: String) -> Bool {
        let c = tidy(s), p = c.split(separator: "/", omittingEmptySubsequences: false)
        guard c.utf8.count <= 16, (1...3).contains(p.count), p.allSatisfy({ $0.range(of: "^[A-Z0-9]{1,10}$", options: .regularExpression) != nil }) else { return false }
        return p.contains { $0.range(of: "^(3DA|[0-9]?[A-Z]{1,2}|[A-Z][0-9])[0-9]{1,4}[A-Z]{1,6}$", options: .regularExpression) != nil }
    }
    /// Well-formed locator (JN45 or JN45ab, longer too), or nil.
    public static func grid(_ s: String) -> String? {
        let g = s.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard g.range(of: "^[A-R]{2}[0-9]{2}([A-X]{2}([0-9]{2}([A-X]{2})?)?)?$", options: .regularExpression) != nil else { return nil }
        return String(g.enumerated().map { i, c in i == 4 || i == 5 || i > 7 ? Character(c.lowercased()) : c })
    }
    public static func band(_ hz: Int) -> String? {
        let t: [(Int, Int, String)] = [(135_700, 137_800, "2190m"), (472_000, 479_000, "630m"), (1_800_000, 2_000_000, "160m"), (3_500_000, 4_000_000, "80m"), (5_250_000, 5_450_000, "60m"),
            (7_000_000, 7_300_000, "40m"), (10_100_000, 10_150_000, "30m"), (14_000_000, 14_350_000, "20m"), (18_068_000, 18_168_000, "17m"), (21_000_000, 21_450_000, "15m"),
            (24_890_000, 24_990_000, "12m"), (28_000_000, 29_700_000, "10m"), (40_660_000, 40_700_000, "8m"), (50_000_000, 54_000_000, "6m"), (70_000_000, 70_500_000, "4m"),
            (144_000_000, 148_000_000, "2m"), (430_000_000, 450_000_000, "70cm"), (1_240_000_000, 1_300_000_000, "23cm"), (2_300_000_000, 2_450_000_000, "13cm"), (10_000_000_000, 10_500_000_000, "3cm")]
        return t.first { hz >= $0.0 && hz <= $0.1 }?.2
    }

    private static func common(_ call: String, hz: Int, time: Date, origin: Spot.Origin, me: String, now: Date) -> Refusal? {
        if origin == .remote { return .remote }
        guard validCall(call) else { return .call }
        // IK1ABC/P and F/IK1ABC are the same station too
        func core(_ s: String) -> Substring { s.split(separator: "/").max { $0.count < $1.count } ?? "" }
        if core(call) == core(me) { return .own }
        if band(hz) == nil { return .frequency }
        let age = now.timeIntervalSince(time)
        return age > maxAge || age < -60 ? .time : nil
    }
    static func check(_ s: Spot, me: String, now: Date) -> Refusal? {
        if s.proof == .voice { return .voice }
        if let r = common(s.call, hz: s.hz, time: s.time, origin: s.origin, me: me, now: now) { return r }
        // WSPR has its own route; phone never has certain readings
        guard !["WSPR", "SSB", "USB", "LSB", "AM", "FM"].contains(s.mode), !s.mode.isEmpty else { return .unsure }
        switch s.proof {
        case .crc: return withCRC.contains(s.mode) ? nil : .unsure
        case .repeated(let n): return !withCRC.contains(s.mode) && n >= repeats ? nil : .unsure
        case .hashed, .voice: return .unsure
        }
    }
    static func check(_ s: WsprSpot, me: String, now: Date) -> Refusal? {
        if let r = common(s.call, hz: s.hz, time: s.time, origin: s.origin, me: me, now: now) { return r }
        // the WSPR signal sits between 1400 and 1600 Hz above the dial: elsewhere the frequency is wrong
        if !(1350...1650).contains(s.hz - s.dialHz) { return .frequency }
        return s.reliable && (0...60).contains(s.dBm) ? nil : .unsure
    }
}
