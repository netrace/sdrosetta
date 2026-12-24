import Foundation

/// Coda per WSPRnet. Il sito non pubblica una specifica: i campi sono quelli che mandano WSJT-X e KiwiSDR, un avvistamento per richiesta.
struct WsprLine {
    struct Item { var id: Int, spot: WsprSpot }
    private(set) var queue: [Item] = [], next = Double.infinity, failures = 0
    private var told: [String: Double] = [:], made = 0

    mutating func add(_ s: WsprSpot, now: Double, random: Double) -> Refusal? {
        // ogni turno conta, ma una volta sola per banda
        let k = "\(s.call) \(Rules.band(s.hz) ?? "") \(Int(s.time.timeIntervalSince1970) / 120)"
        guard told[k] == nil else { return .duplicate }
        told[k] = now; made += 1; queue.append(Item(id: made, spot: s))
        if queue.count > 1000 { queue.removeFirst() }
        // un po' di ritardo a caso: a fine turno mandano tutti insieme
        if next == .infinity { next = now + 5 + 40 * random }
        return nil
    }
    mutating func due(now: Double, date: Date) -> [Item] {
        guard now >= next else { return [] }
        told = told.filter { now - $0.value < 2 * Rules.maxAge }
        queue.removeAll { date.timeIntervalSince($0.spot.time) > Rules.maxAge }
        if queue.isEmpty { next = .infinity }
        return queue
    }
    mutating func sent(_ i: Item) { queue.removeAll { $0.id == i.id } }
    mutating func finished(ok: Bool, now: Double, random: Double) {
        failures = ok ? 0 : failures + 1
        next = !ok ? now + min(60 * pow(2, Double(min(failures, 10) - 1)), 1800) + 30 * random : queue.isEmpty ? .infinity : now + 5
    }

    static func form(_ s: WsprSpot, call: String, grid: String, version: String) -> String {
        let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.timeZone = TimeZone(identifier: "UTC")
        func t(_ p: String) -> String { d.dateFormat = p; return d.string(from: s.time) }
        func mhz(_ v: Int) -> String { String(format: "%.6f", Double(v) / 1e6) }
        let ok = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let spot: [(String, String)] = [("function", "wspr"), ("date", t("yyMMdd")), ("time", t("HHmm")), ("sig", "\(s.snr)"), ("dt", String(format: "%.1f", s.dt)), ("drift", "\(s.drift)"),
            ("tqrg", mhz(s.hz)), ("tcall", s.call), ("tgrid", s.grid ?? ""), ("dbm", "\(s.dBm)")]
        let mine: [(String, String)] = [("version", version), ("rcall", call), ("rgrid", grid), ("rqrg", mhz(s.dialHz)), ("mode", "2")]
        return (spot + mine).map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: ok) ?? "")" }.joined(separator: "&")
    }
}
