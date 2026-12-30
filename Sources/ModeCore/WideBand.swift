import Foundation
import CSystem

/// Mode S and ADS-B at 1090 MHz from 8 bit pairs at 2.4 million a second.
final class ModeS {
    private struct Plane { var name = "", alt: Int?, speed = "", place = "", even: (Int, Int, Double)?, odd: (Int, Int, Double)?, lat = 0.0, lon = 0.0, fixed = -1e9, seen = 0.0, told = "" }
    private var planes: [Int: Plane] = [:], mag: [Float] = [], time = 0.0
    private(set) var frames = 0
    static let table: [UInt32] = (0..<256).map { n in (0..<8).reduce(UInt32(n) << 16) { c, _ in c & 0x800000 != 0 ? (c << 1 ^ 0xFFF409) & 0xFFFFFF : c << 1 } }
    static func crc(_ b: ArraySlice<UInt8>) -> UInt32 { b.reduce(0) { ($0 << 8 ^ table[Int(($0 >> 16) & 255) ^ Int($1)]) & 0xFFFFFF } }
    private static let square: [Float] = (0..<256).map { let v = Float($0) - 127.4; return v * v }

    func push(_ d: [UInt8]) -> [DigitalCall] {
        let n = d.count / 2, a = mag.count; mag += [Float](repeating: 0, count: n)
        for k in 0..<n { mag[a + k] = (Self.square[Int(d[2 * k])] + Self.square[Int(d[2 * k + 1])]).squareRoot() }
        time += Double(n) / 2.4e6
        // running sum: the energy of any stretch, even with fractions of a sample, is a difference
        var sum = [Float](repeating: 0, count: mag.count + 1); var t: Double = 0; for k in mag.indices { t += Double(mag[k]); sum[k + 1] = Float(t) }
        var out: [DigitalCall] = [], k = 0; let stop = mag.count - 300
        sum.withUnsafeBufferPointer { s in
            func e(_ u: Float, _ w: Float) -> Float { let a = Int(u), b = Int(u + w), f = u - Float(a), g = u + w - Float(b); return s[b] + (s[b + 1] - s[b]) * g - s[a] - (s[a + 1] - s[a]) * f }
            while k < stop {
                // pulses at 0, 1, 3.5 and 4.5 µs; quiet in between
                if mag[k] < 6 && mag[k + 1] < 6 { k += 1; continue }
                var hit: [UInt8]?
                for p in 0..<3 {
                    let u = Float(k) + Float(p) / 3, high = e(u, 1.2) + e(u + 2.4, 1.2) + e(u + 8.4, 1.2) + e(u + 10.8, 1.2)
                    let low = e(u + 1.2, 1.2) + e(u + 3.6, 4.8) + e(u + 12, 7.2)
                    guard high / 4.8 > 2 * low / 13.2 else { continue }
                    var b = [UInt8](repeating: 0, count: 14)
                    for i in 0..<112 { let v = u + 19.2 + 2.4 * Float(i); if e(v, 1.2) > e(v + 1.2, 1.2) { b[i >> 3] |= 128 >> UInt8(i & 7) } }
                    let df = b[0] >> 3; if df == 17 || df == 18, Self.crc(b[..<14]) == 0 { hit = b; break }
                }
                if let b = hit { frames += 1; if let c = read(b) { out.append(c) }; k += 280 } else { k += 1 }
            }
        }
        mag.removeFirst(max(0, k)); planes = planes.filter { time - $0.value.seen < 300 }
        return out
    }
    func read(_ b: [UInt8]) -> DigitalCall? {
        let icao = Int(b[1]) << 16 | Int(b[2]) << 8 | Int(b[3]), m = Bits.of(Array(b[4..<11])), type = Bits.int(m[0..<5]); var p = planes[icao] ?? Plane(); p.seen = time
        switch type {
        case 1...4:
            let a = Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZ      0123456789      ".utf8)
            p.name = String(decoding: (0..<8).map { let c = Bits.int(m[(8 + 6 * $0)..<(14 + 6 * $0)]); return c < 32 ? a[c] : c >= 48 && c < 58 ? UInt8(c) : 32 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        case 9...18:
            let alt = Bits.int(m[8..<15]) << 4 | Bits.int(m[16..<20]); if m[15] == 1, alt > 0 { p.alt = alt * 25 - 1000 }
            let c = (Bits.int(m[22..<39]), Bits.int(m[39..<56]), time); if m[21] == 0 { p.even = c } else { p.odd = c }
            if let (la, lo) = Self.place(p.even, p.odd, last: m[21] == 1, near: time - p.fixed < 60 ? (p.lat, p.lon) : nil) { p.lat = la; p.lon = lo; p.fixed = time; p.place = String(format: "%.4f, %.4f", la, lo) }
        case 19 where (1...2).contains(Bits.int(m[5..<8])):
            let k = m[7] == 0 ? 4.0 : 1, x = Double(Bits.int(m[14..<24]) - 1) * k, y = Double(Bits.int(m[25..<35]) - 1) * k; guard x >= 0, y >= 0 else { break }
            let e = m[13] == 1 ? -x : x, n = m[24] == 1 ? -y : y, c = (atan2(e, n) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360), v = Bits.int(m[37..<46])
            p.speed = String(format: "%.0f kn %03.0f°", (e * e + n * n).squareRoot(), c) + (v > 1 ? String(format: " %+d ft/min", (v - 1) * 64 * (m[36] == 1 ? -1 : 1)) : "")
        default: break
        }
        let t = ([String(format: "%06X", icao), p.name, p.alt.map { "\($0) ft" } ?? "", p.speed, p.place]).filter { !$0.isEmpty }.joined(separator: " · ")
        defer { planes[icao] = p }; guard t != p.told else { return nil }; p.told = t
        return DigitalCall(mode: "ADS-B", key: "adsb\(icao)", text: t)
    }
    static func zones(_ la: Double) -> Int {
        let a = abs(la); if a < 1e-9 { return 59 }; if a > 87 { return a > 87.0000001 ? 1 : 2 }
        return Int((2 * Double.pi / acos(1 - (1 - cos(.pi / 30)) / pow(cos(.pi / 180 * a), 2))).rounded(.down))
    }
    /// Two frames of different kind within ten seconds, or one and the previous position.
    static func place(_ e: (Int, Int, Double)?, _ o: (Int, Int, Double)?, last odd: Bool, near: (Double, Double)?) -> (Double, Double)? {
        func mod(_ a: Double, _ b: Double) -> Double { a - b * (a / b).rounded(.down) }
        let k = 131072.0
        if let (la0, lo0) = near, let c = odd ? o : e {
            let d = 360.0 / (odd ? 59 : 60), y = Double(c.0) / k, la = d * ((la0 / d).rounded(.down) + (0.5 + mod(la0, d) / d - y).rounded(.down) + y)
            let w = 360 / Double(max(1, zones(la) - (odd ? 1 : 0))), x = Double(c.1) / k, lo = w * ((lo0 / w).rounded(.down) + (0.5 + mod(lo0, w) / w - x).rounded(.down) + x)
            return abs(la - la0) < 0.5 && abs(lo - lo0) < 1 ? (la, lo) : nil
        }
        guard let e, let o, abs(e.2 - o.2) < 10 else { return nil }
        let y0 = Double(e.0) / k, y1 = Double(o.0) / k, j = (59 * y0 - 60 * y1 + 0.5).rounded(.down)
        var a = 6 * (mod(j, 60) + y0), b = 360.0 / 59 * (mod(j, 59) + y1); if a >= 270 { a -= 360 }; if b >= 270 { b -= 360 }
        guard zones(a) == zones(b), abs(a) <= 90, abs(a - b) < 0.05 else { return nil }
        let la = odd ? b : a, nl = zones(la), n = max(1, nl - (odd ? 1 : 0)), x0 = Double(e.1) / k, x1 = Double(o.1) / k
        let m = (x0 * Double(nl - 1) - x1 * Double(nl) + 0.5).rounded(.down); var lo = 360 / Double(n) * (mod(m, Double(n)) + (odd ? x1 : x0)); if lo > 180 { lo -= 360 }
        return (la, lo)
    }
}

/// Remote sensors, tyre pressure and remote controls: the band goes to the program rtl_433, shipped with the app, which knows more than two hundred models.
final class SensorReader {
    var onCall: ((DigitalCall) -> Void)?
    private let task = Process(), input = Pipe(), output = Pipe(), line = DispatchQueue(label: "sensors"); private var rest = Data(), turn = 0, waiting = 0, over = false; private let lock = NSLock()
    /// `wide`: 16 bit pairs in place of 8 bit ones.
    init?(rate: Double, wide: Bool = false) {
        guard let p = Helper.path("rtl_433", framework: false) else { return nil }
        task.executableURL = URL(fileURLWithPath: p); task.arguments = ["-c", "/dev/null", "-s", "\(Int(rate))", "-r", wide ? "cs16:-" : "cu8:-", "-F", "json", "-M", "nolevel"]
        task.standardInput = input; task.standardOutput = output; task.standardError = FileHandle.nullDevice
        sys_no_pipe_signal()
        output.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData; guard let self, !d.isEmpty else { h.readabilityHandler = nil; return }
            rest += d
            while let e = rest.firstIndex(of: 10) { let l = rest[rest.startIndex..<e]; rest = Data(rest[(e + 1)...]); if let c = Self.read(Data(l)) { onCall?(c) } }
        }
        guard (try? task.run()) != nil else { return nil }
    }
    /// `turned`: brings the tuned frequency, a quarter of the rate above the centre, back to the middle, where FSK is read better.
    func push(_ d: [UInt8], turned: Bool = false) {
        var d = d
        if turned { for k in 0..<d.count / 2 { let a = d[2 * k], b = d[2 * k + 1]; switch (turn + k) & 3 { case 0: break; case 1: d[2 * k] = b; d[2 * k + 1] = 255 - a; case 2: d[2 * k] = 255 - a; d[2 * k + 1] = 255 - b; default: d[2 * k] = 255 - b; d[2 * k + 1] = a } }; turn = (turn + d.count / 2) & 3 }
        lock.lock(); let late = waiting > 8 || over; if !late { waiting += 1 }; lock.unlock(); guard !late else { return }
        line.async { [self] in try? input.fileHandleForWriting.write(contentsOf: Data(d)); lock.lock(); waiting -= 1; lock.unlock() }
    }
    func push(_ i: [Float], _ q: [Float]) {
        var b = [UInt8](); b.reserveCapacity(i.count * 4)
        for k in i.indices { for v in [i[k], q[k]] { let s = UInt16(bitPattern: Int16(max(-1, min(1, v)) * 32767)); b.append(UInt8(s & 255)); b.append(UInt8(s >> 8)) } }
        push(b)
    }
    /// Bench only: waits instead of dropping when the program is behind.
    func wait() { line.sync {} }
    func close() { lock.lock(); let was = over; over = true; lock.unlock(); if !was { line.async { [self] in try? input.fileHandleForWriting.close() } } }
    func finish() { close(); task.waitUntilExit(); Thread.sleep(forTimeInterval: 0.2) }
    private static let names = ["temperature_C": ("", "°C"), "temperature_F": ("", "°F"), "humidity": ("umidità", "%"), "pressure_hPa": ("", "hPa"), "pressure_kPa": ("", "kPa"), "pressure_PSI": ("", "PSI"), "pressure_bar": ("", "bar"), "rain_mm": ("pioggia", "mm"), "wind_avg_km_h": ("vento", "km/h"), "wind_avg_m_s": ("vento", "m/s"), "wind_dir_deg": ("vento da", "°"), "power_W": ("", "W"), "energy_kWh": ("", "kWh")]
    static func read(_ d: Data) -> DigitalCall? {
        guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let model = j["model"] as? String else { return nil }
        let id = j["id"].map { "\($0)" } ?? "", tyre = j["type"] as? String == "TPMS"
        var bits = [model + (id.isEmpty ? "" : " " + id)]; if let c = j["channel"] { bits.append("canale \(c)") }
        for k in ["temperature_C", "temperature_F", "humidity", "pressure_hPa", "pressure_kPa", "pressure_PSI", "pressure_bar", "rain_mm", "wind_avg_km_h", "wind_avg_m_s", "wind_dir_deg", "power_W", "energy_kWh"] {
            if let v = (j[k] as? NSNumber)?.doubleValue, let (n, u) = names[k] { bits.append((n.isEmpty ? "" : n + " ") + String(format: v == v.rounded() ? "%.0f %@" : "%.1f %@", v, u)) }
        }
        if (j["battery_ok"] as? NSNumber)?.doubleValue == 0 { bits.append("batteria scarica") }
        if bits.count == 1 { for k in ["code", "cmd", "button", "state", "event", "data"] { if let v = j[k] { bits.append("\(k) \(v)") } } }
        return DigitalCall(mode: tyre ? "TPMS" : "Sensore", key: "ism\(model)\(id)\(j["channel"] ?? "")", text: bits.joined(separator: " · "))
    }
}
