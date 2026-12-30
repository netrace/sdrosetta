import Foundation

/// Data of a contact read from the decoded text. They are guesses: the original text must always be shown alongside.
public struct Qso: Equatable, Sendable {
    public var from: String?, to: String?, name: String?, qth: String?, rst: String?
    public var isEmpty: Bool { from == nil && to == nil && name == nil && qth == nil && rst == nil }
    public init() {}

    private static let callPattern = try! NSRegularExpression(pattern: "^([A-Z]{1,2}|[2-9][A-Z]|[A-Z][2-9])[0-9][A-Z]{1,4}(/[A-Z0-9]{1,4})?$")
    static func isCall(_ s: String) -> Bool { callPattern.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    static func distance(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b); var p = Array(0...y.count)
        for i in 0..<x.count { var q = [i + 1]; for j in 0..<y.count { q.append(min(q[j] + 1, p[j + 1] + 1, p[j] + (x[i] == y[j] ? 0 : 1))) }; p = q }
        return p[y.count]
    }
    /// Among variants of the same word the valid form nearest to all the others wins.
    private static func vote(_ v: [String]) -> String? {
        let c = v.filter { x in isCall(x) || v.contains { $0 != x && distance($0, x) <= 2 && isCall($0) } }
        func cost(_ a: String) -> Int { c.reduce(0) { $0 + min(3, distance($1, a)) } }
        return c.filter(isCall).min { cost($0) < cost($1) }
    }

    /// Labels and repetitions are recognised even with one wrong character.
    public static func parse(_ text: String) -> Qso {
        let w = text.uppercased().split { " ,?.\n\r;:=".contains($0) }.map(String.init)
        var o = Qso()
        let de = w.indices.filter { i in
            w[i] == "DE" || (w[i].count == 2 && distance(w[i], "DE") == 1 && i + 1 < w.count && isCall(w[i + 1]) && (i == 0 || isCall(w[i - 1]) || w[i - 1].hasPrefix("C")))
        }
        var fr: [String] = [], groups: [(at: Int, calls: [String])] = []
        for i in de {
            var j = i + 1, g: [String] = []
            while j < w.count, isCall(w[j]) || (j == i + 1 && w[j].count >= 4) { g.append(w[j]); j += 1 }
            groups.append((i, g))
        }
        // on the same frequency they speak in turn: whoever transmitted last counts
        let last = groups.last { $0.calls.contains(where: isCall) }?.calls.last(where: isCall)
        let mine = groups.filter { g in g.calls.isEmpty || last == nil || g.calls.contains { distance($0, last!) <= 2 } || !g.calls.contains(where: isCall) }
        for g in mine { fr += g.calls }
        o.from = vote(fr)
        let cq = w.filter { $0 == "CQ" }.count >= 2 || w.prefix(3).filter { distance($0, "CQ") <= 1 }.count >= 2
        if !cq, !de.isEmpty {
            let c = mine.compactMap { $0.at > 0 ? w[$0.at - 1] : nil } + (groups.count == mine.count ? Array(w.prefix(1)) : [])
            o.to = vote(c.filter { x in o.from.map { distance(x, $0) > 1 } ?? true })
        }
        // name, QTH and RST count only after the last change of transmitting station
        let start = groups.last { g in !mine.contains { $0.at == g.at } }?.at ?? 0
        let t = Array(w[start...])
        func after(_ labels: [String]) -> String? {
            for i in t.indices where labels.contains(where: { $0.count <= 2 ? t[i] == $0 : distance(t[i], $0) <= 1 }) {
                var j = i + 1; if j < t.count, distance(t[j], "IS") <= 1 || t[j] == "IN" { j += 1 }
                guard j < t.count else { continue }
                let v = t[j..<min(t.count, j + 2)].filter { $0.count >= 3 && $0.allSatisfy(\.isLetter) }
                if v.count == 2, distance(v[0], v[1]) > 2 { return v[0] }
                if let x = v.max(by: { $0.count < $1.count }) { return x }
            }
            return nil
        }
        o.name = after(["NAME", "QUI"]); o.qth = after(["QTH", "LIVE", "DA"])
        if let n = o.name, ["QTH", "RST", "NAME"].contains(n) { o.name = nil }
        if let n = o.qth, ["QTH", "RST", "NAME"].contains(n) { o.qth = nil }
        // in CW 9 is shortened to N: 5NN = 599
        o.rst = t.lazy.map { $0.count == 3 && $0.first == "5" ? $0.replacingOccurrences(of: "N", with: "9") : $0 }
            .first { $0.count == 3 && $0.first == "5" && $0.last == "9" && $0.allSatisfy(\.isNumber) }
        return o
    }

    /// Joins two text windows that overlap in time, hooking them at the longest common stretch.
    static func stitch(_ old: String, _ new: String, hole: Bool = false) -> String {
        if old.isEmpty { return new }; if new.isEmpty { return old }
        let a = Array(old), n = Array(new), from = max(0, a.count - n.count - 25), t = Array(a[from...])
        var row = [Int](repeating: 0, count: n.count + 1), best = (len: 0, t: 0, n: 0)
        for i in t.indices {
            var prev = 0
            for j in n.indices {
                let c = row[j + 1]
                row[j + 1] = t[i] == n[j] ? prev + 1 : 0
                prev = c
                if row[j + 1] > best.len || (row[j + 1] == best.len && best.len > 0 && i + 1 > best.t) { best = (row[j + 1], i + 1, j + 1) }
            }
        }
        let out: [Character]
        if best.len >= min(5, max(3, n.filter { !$0.isWhitespace }.count / 2)) {     // slow CW gives few letters per window, with cut edges
            out = Array(a[..<(from + best.t)]) + n[best.n...] } else { out = a + (hole ? " … " : " ") + n }
        return String(out.suffix(1200))
    }
}
