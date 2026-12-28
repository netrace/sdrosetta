import Foundation
import ModeCore

/// `--frequencies`: checks the table of the known frequencies, the schedules and the hints.
func frequencies() {
    var t = Date(); let all = KnownFrequency.all
    print(all.count, "frequencies,", Set(all.map { "\($0.group) \($0.country) \($0.name)" }).count, "names, read in", Int(-t.timeIntervalSinceNow * 1000), "ms; schedules until", KnownFrequency.scheduleEnd)
    for g in KnownFrequency.Group.allCases { print("  ", g.rawValue, all.filter { $0.group == g }.count) }
    var bad = 0
    func check(_ ok: Bool, _ what: String) { if !ok { bad += 1; print("WRONG:", what) } }
    check(Set(all.map(\.id)).count == all.count, "repeated entries")
    for f in all { check((10...1_766_000).contains(f.dial), "out of the receiver's range: \(f.id) \(f.dial)"); check(f.name.isEmpty == (f.group == .ndb), "without a name: \(f.id)") }
    let sat = Date(timeIntervalSince1970: 1_798_329_600)      // Sunday 27 December 2026, 00:00 UTC
    let slot = { (d: Int, a: Int, b: Int) in KnownFrequency(kHz: 6000, dial: 6000, mode: .am, name: "x", group: .broadcast, slots: [.init(days: d, from: a, to: b)]) }
    let at = { (h: Double) in sat.addingTimeInterval(h * 3600) }
    check(slot(127, 360, 420).onAir(at(6.5)) == true && slot(127, 360, 420).onAir(at(7)) == false, "daily hours")
    check(slot(64, 360, 420).onAir(at(6.5)) == true && slot(32, 360, 420).onAir(at(6.5)) == false, "Sunday only, Saturday only")
    check(slot(32, 1380, 60).onAir(at(0.5)) == true && slot(64, 1380, 60).onAir(at(0.5)) == false && slot(64, 1380, 60).onAir(at(23.5)) == true, "across midnight")
    check(slot(0, 360, 420).onAir(at(6.5)) == nil && slot(127, 0, 1440).onAir(at(0)) == true, "irregular, all day")
    check(slot(127, 360, 420).onAir(KnownFrequency.scheduleEnd) == nil, "expired schedule")
    for (k, d) in [(518.0, 517.0), (490, 489), (4209.5, 4208.5), (2187.5, 2186)] { check(KnownFrequency.centred(k)?.dial == d, "centre \(k) not brought to \(d)") }
    for k in [517.0, 489, 7074, 14074, 7038.6, 145500, 6070, 10000, 5505] { check(KnownFrequency.centred(k) == nil, "\(k) moved to \(KnownFrequency.centred(k)?.dial ?? 0)") }
    t = Date()
    for k in [77.5, 518, 1888.5, 5505.8, 7039.1, 7040.1, 8891.5, 8942.5, 9645, 11175.5, 14075, 27185, 4625.5, 145500, 156425, 145600, 1090000, 433920, 131725] { print("  ", k, "→", KnownFrequency.near(k, now: at(12)).map { "\($0.name) \($0.label)" }.joined(separator: " · ")) }
    print("hint in", Int(-t.timeIntervalSinceNow * 1000 / 19), "ms;", bad == 0 ? "all right" : "\(bad) errors"); if bad > 0 { exit(1) }
}
