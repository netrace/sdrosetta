import Foundation

/// Coda per PSKReporter: decide che cosa mandare e quando. Nessuna rete qui dentro.
/// Regole del sito: un datagramma ogni cinque minuti al massimo, salvo quando è pieno; mai a orari tondi; un nominativo non più di una volta
/// ogni cinque minuti e, se nulla è cambiato, una volta all'ora; descrittori nei primi tre datagrammi e poi ogni ora.
struct PskLine {
    static let interval = 300.0, again = 3600.0, slowest = 1800.0, most = 2000
    struct Item { var id: Int, spot: Spot, band: String }
    struct Parcel { var data: Data, items: [Int], described: Bool }
    private struct Key: Hashable { var call: String, band: String, mode: String }

    private(set) var queue: [Item] = [], next: Double, failures = 0
    private var told: [Key: (at: Double, grid: Bool)] = [:], calls: [String: Double] = [:]
    private var made = 0, sequence: UInt32 = 0, descriptions = 0, describedAt = 0.0
    private let id: UInt32

    /// Il primo invio parte dopo l'intervallo intero: così vale anche se il programma viene chiuso e riaperto.
    init(now: Double, random: Double) { id = UInt32(random * Double(UInt32.max)); next = now + Self.interval + 60 * random }

    mutating func add(_ s: Spot, now: Double) -> Refusal? {
        let k = Key(call: s.call, band: Rules.band(s.hz) ?? "", mode: s.mode)
        if let t = calls[s.call], now - t < Self.interval {
            // se il locatore arriva mentre il nominativo è ancora in coda, lo si aggiunge
            if s.grid != nil, let i = queue.lastIndex(where: { $0.spot.call == s.call && $0.band == k.band && $0.spot.mode == s.mode }), queue[i].spot.grid == nil {
                queue[i].spot = s; told[k]?.grid = true; return nil
            }
            return .duplicate
        }
        if let t = told[k], now - t.at < Self.again, t.grid || s.grid == nil { return .duplicate }
        told[k] = (now, s.grid != nil); calls[s.call] = now
        made += 1; queue.append(Item(id: made, spot: s, band: k.band))
        if queue.count > Self.most { queue.removeFirst() }
        return nil
    }

    /// Datagrammi da mandare adesso; vuoto se non è ora.
    mutating func due(now: Double, date: Date, random: Double, receiver: PskPacket.Receiver, test: Bool) -> [Parcel] {
        guard now >= next else { return [] }
        told = told.filter { now - $0.value.at < Self.again }; calls = calls.filter { now - $0.value < Self.interval }
        queue.removeAll { date.timeIntervalSince($0.spot.time) > Rules.maxAge }
        // a coda vuota il ritmo resta quello del programma: partire al primo segnale vorrebbe dire partire tutti insieme a fine turno
        guard !queue.isEmpty else { next = now + Self.interval + 30 * random; return [] }
        var out: [Parcel] = [], part: [Item] = [], seq = sequence, left = max(0, 3 - descriptions), hourly = now - describedAt >= 3600
        func pack(_ p: [Item], _ d: Bool) -> Data { PskPacket.datagram(receiver, p.map(\.spot), describe: d, time: date, sequence: seq, id: id, test: test) }
        func close() {
            let d = left > 0 || hourly
            out.append(Parcel(data: pack(part, d), items: part.map(\.id), described: d))
            seq &+= UInt32(part.count); left = max(0, left - 1); hourly = false; part = []
        }
        for i in queue {
            if !part.isEmpty, pack(part + [i], left > 0 || hourly).count > PskPacket.limit { close() }
            part.append(i)
        }
        close()
        return out
    }
    mutating func sent(_ p: Parcel, now: Double) {
        let ids = Set(p.items); queue.removeAll { ids.contains($0.id) }
        sequence &+= UInt32(p.items.count)
        if p.described { descriptions += 1; describedAt = now }
    }
    mutating func finished(ok: Bool, now: Double, random: Double) {
        failures = ok ? 0 : failures + 1
        next = now + min(Self.interval * pow(2, Double(max(0, min(failures, 10) - 1))), Self.slowest) + 30 * random
    }
}
