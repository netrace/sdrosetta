import Foundation
@testable import ModeCore

/// `--areas [FILE…] [--only MODE] [--base N] [--fine] [-v]`: the areas of what was not recognised, looked at every 2.5 s as the window shows them. None may lie over a signal that was recognised and is still active, nor over another such area.
/// `--steady`: instead, how often a signal still on the air is shown as gone and comes back. Without files, generated scenes: a known signal, steady or fading, alone or with an unknown one beside it at several distances, which must be shown, with its own band. Exit code 1 if an area covers another signal.
func areasBench() {
    let files = args.dropFirst().filter { $0.lowercased().hasSuffix(".wav") }, talk = args.contains("-v"); var over = 0, twice = 0, looks = 0, some = 0, back = 0, active = 0
    if !files.isEmpty {
        for f in files { guard let (x, r) = load(f) else { print("not readable: \(f)"); exit(2) }
            let g = watch(Array(x.prefix(Int(150 * r))), r); over += g.over; twice += g.twice; looks += g.looks; some += g.stray; let b = blinks(Array(x.prefix(Int(150 * r))), r); back += b.back; active += b.active; if b.back > 0 { print("\((f as NSString).lastPathComponent): goes out and comes back: \(b.said.joined(separator: ", "))") }
            if g.over + g.twice > 0 { print("\((f as NSString).lastPathComponent): of \(g.looks) looks \(g.over) with an area over a recognised signal, \(g.twice) over another area"); g.said.filter { !$0.contains("stray") || talk }.forEach { print("    " + $0) } } }
        print("recordings: \(files.count), \(looks) looks, \(some) with an area of any kind, \(over) over a recognised signal, \(twice) over another area; signals with a name came back \(back) times, active \(active) s"); if over + twice > 0 { exit(1) }; return
    }
    if args.contains("--twins") { twinsBench(); return }
    if args.contains("--between") { betweenBench(); return }
    if args.contains("--edge") { if edgeBench() > 0 { exit(1) }; return }
    if args.contains("--steady") { if steadyBench() > 0 { exit(1) }; return }
    let all = scenes(), l = NSLock(); var by: [String: Sum] = [:]
    DispatchQueue.concurrentPerform(iterations: all.count) { i in
        let s = all[i], g = watch(s.x(), fs, s.unknown); l.lock(); defer { l.unlock() }
        by[s.known, default: Sum()].add(g, s.unknown != nil)
        if talk || g.over + g.twice > 0 { print("  \(s.name): \(g.over) over, \(g.twice) twice, shown \(g.shown), stray \(g.stray) of \(g.looks)"); if talk { g.said.forEach { print("      " + $0) } } }
    }
    var t = Sum()
    for (k, s) in by.sorted(by: { $0.key < $1.key }) { print("\(k): \(s.line)"); t.join(s) }
    print("all: \(t.line)"); if t.over + t.twice > 0 { exit(1) }
}
/// How often a signal with a name, still on the air, goes out and comes back: every second, active or not. Generated ones never stop, so none should.
private func steadyBench() -> Int {
    let kinds: [(String, (inout RNG) -> [Float])] = [("PSK31", { r in psk(1200, 31.25, 88, mode: 0, &r) }), ("RTTY", { r in rtty(1200, 45.45, 170, 88, inv: false, &r) }), ("CW", { r in cw(1200, 22, 88, &r) }),
        ("Olivia 8/250", { r in olivia(1200, 8, 250, 88, contestia: false, &r) }), ("MFSK16", { r in tones((0..<1375).map { _ in r.i(16) }, 0.064, 15.625, 1083) })]
    var jobs: [(Int, Double, Bool, UInt64)] = []; for k in kinds.indices { for snr in [20.0, 3] { for fade in [false, true] { jobs.append((k, snr, fade, 0)) } } }
    var by = [Int](repeating: 0, count: kinds.count), on = by; let l = NSLock(), base = UInt64(opt("--base").flatMap(Int.init) ?? 0), second = args.contains("--second")
    DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
        let j = jobs[i]; var r = RNG(s: 77 + 31 * UInt64(i) + 1000 * base); let y = kinds[j.0].1(&r), g = blinks(channel(y, pre: 0, total: 90, Chan(snr: j.1, fade: j.2), &r), fs, at: 1200)
        l.lock(); by[j.0] += g.back; on[j.0] += g.active; if g.back > 0 { print("  \(kinds[j.0].0), \(Int(j.1)) dB\(j.2 ? ", fading" : ""): \(g.said.joined(separator: ", "))") }; l.unlock()
    }
    print("steady signals, 4 each of 90 s, times one goes out and comes back (seconds active): " + kinds.indices.map { "\(kinds[$0].0) \(by[$0]) (\(on[$0]))" }.joined(separator: ", ")); return by.reduce(0, +)
}
/// `--twins`: two unknown signals at the same distance on the two sides of a known one, the second as strong or weaker: how often each is shown. They look like the side lobes of the known one, the hardest case for the search.
private func twinsBench() {
    let kinds: [(String, Double, Double, (inout RNG) -> [Float])] = [("PSK31", 1184, 1216, { r in psk(1200, 31.25, 34, mode: 0, &r) }), ("RTTY", 1108, 1292, { r in rtty(1200, 45.45, 170, 34, inv: false, &r) }), ("CW", 1185, 1215, { r in cw(1200, 22, 34, &r) })]
    let gaps = [30.0, 60, 150, 250], levels: [Float] = [1, 0.5, 0.25], n = opt("--seeds").flatMap(Int.init) ?? 2, l = NSLock(); var by: [String: (Int, Int, Int)] = [:]
    DispatchQueue.concurrentPerform(iterations: kinds.count * gaps.count * levels.count * n) { i in
        let k = kinds[i % kinds.count], gap = gaps[i / kinds.count % gaps.count], v = levels[i / kinds.count / gaps.count % levels.count]; var r = RNG(s: 501 + UInt64(i)); var y = k.3(&r); y += [Float](repeating: 0, count: max(0, 280_000 - y.count)); y = Array(y.prefix(280_000))
        let a = level(y), up = (k.2 + gap, k.2 + gap + 120), down = (k.1 - gap - 120, k.1 - gap), p = patch(up.0, up.1, 35, &r), q = patch(down.0, down.1, 35, &r), b = level(p), c = level(q); for j in y.indices { y[j] = y[j] / a + 0.35 * p[j] / b + 0.35 * v * q[j] / c }
        let x = channel(y, pre: 0, total: 35, Chan(snr: 25), &r), g = watch(x, fs, up), h = watch(x, fs, down); l.lock(); let o = by["\(k.0), second at \(v)"] ?? (0, 0, 0); by["\(k.0), second at \(v)"] = (o.0 + g.looks, o.1 + g.shown, o.2 + h.shown); l.unlock()
    }
    for (k, v) in by.sorted(by: { $0.key < $1.key }) { print("\(k): of \(v.0) looks the first shown in \(v.1), the second in \(v.2)") }
}
/// `--between`: an unknown signal beside a known one, and another known one on the other side, at the same distance or not: how often the unknown one is shown, and looks with an area where there is nothing unknown.
private func betweenBench() {
    let kinds: [(String, Double, Double, (Double, inout RNG) -> [Float])] = [("PSK31", -16, 16, { f, r in psk(f, 31.25, 34, mode: 0, &r) }), ("RTTY", -92, 92, { f, r in rtty(f, 45.45, 170, 34, inv: false, &r) }), ("CW", -15, 15, { f, r in cw(f, 22, 34, &r) })]
    let gaps = [30.0, 60, 150], shifts = [0.0, 40, 90], n = opt("--seeds").flatMap(Int.init) ?? 1, l = NSLock(); var by: [String: (Int, Int, Int, Int)] = [:]
    DispatchQueue.concurrentPerform(iterations: 9 * gaps.count * shifts.count * n) { i in
        let k = kinds[i % 3], o = kinds[i / 3 % 3], gap = gaps[i / 9 % gaps.count], shift = shifts[i / 9 / gaps.count % shifts.count]; var r = RNG(s: 901 + UInt64(i))
        let f = 1500.0, up = (f + k.2 + gap, f + k.2 + gap + 120), g = f + k.1 - gap - 60 - shift - (o.2 > 60 ? 32 : 0); func fit(_ y: [Float]) -> [Float] { let z = Array((y + [Float](repeating: 0, count: max(0, 280_000 - y.count))).prefix(280_000)), a = level(z); return z.map { $0 / a } }
        let a = fit(k.3(f, &r)), b = fit(o.3(g, &r)), p = patch(up.0, up.1, 35, &r), v = level(p); let y = a.indices.map { a[$0] + b[$0] + 0.35 * p[$0] / v }
        let w = watch(channel(y, pre: 0, total: 35, Chan(snr: 25), &r), fs, up); l.lock(); let key = "\(k.0), \(o.0) on the other side, \(Int(gap)) Hz away", q = by[key] ?? (0, 0, 0, 0); by[key] = (q.0 + w.looks, q.1 + w.shown, q.2 + w.stray, q.3 + w.over); l.unlock()
    }
    for (k, v) in by.sorted(by: { $0.key < $1.key }) { print("\(k): of \(v.0) looks the unknown one shown in \(v.1), something else in \(v.2), over a known one \(v.3)") }
    let t = by.values.reduce((0, 0, 0, 0)) { ($0.0 + $1.0, $0.1 + $1.1, $0.2 + $1.2, $0.3 + $1.3) }; print("between two known: of \(t.0) looks shown in \(t.1), something else in \(t.2), over a known one \(t.3)")
    if Double(t.1) < 0.7 * Double(t.0) || Double(t.2) > 0.05 * Double(t.0) || t.3 > 0 { exit(1) }      // the first 10 seconds cannot show anything
}
/// `--edge [--fade] [--seeds N]`: a known PSK31, RTTY or CW at 25 dB, its outer edge 20 Hz inside the radio's filter (300-2700 Hz or 1000-1600 Hz, lower and upper edge), where the filter hides its other side; an unknown one 12 dB weaker on the inner side, 35, 60 or 120 Hz wide, 30, 60, 100 or 150 Hz away, must be shown. The same known signals alone must get no area beside them.
/// `--second`: the unknown one becomes a second PSK31, 12 dB weaker, at the centre of the same band: it has a name, so every vague area counts as "something else" (printed with `-v`); compare line by line with `main`, where the edges of the second signal give areas already.
/// Exit code 1 if at 60 Hz or more the unknown one is shown in less than 60% of the looks from the fourth on (the first ones cannot show it), for any mode, or if an area appears where nothing unknown is.
private func edgeBench() -> Int {
    let kinds: [(String, Double, (Double, inout RNG) -> [Float])] = [("PSK31", 16, { f, r in psk(f, 31.25, 34, mode: 0, &r) }), ("RTTY", 92, { f, r in rtty(f, 45.45, 170, 34, inv: false, &r) }), ("CW", 15, { f, r in cw(f, 22, 34, &r) })]
    let filters: [(Double, Double)] = [(300, 2700), (1000, 1600)], gaps: [Double?] = [nil, 30, 60, 100, 150], widths = [35.0, 60, 120], n = opt("--seeds").flatMap(Int.init) ?? 1, fade = args.contains("--fade"), base = UInt64(opt("--base").flatMap(Int.init) ?? 0), second = args.contains("--second")
    var jobs: [(k: Int, f: Int, up: Bool, gap: Double?, w: Double, seed: Int)] = []
    for k in kinds.indices { for f in filters.indices { for up in [false, true] { for gap in gaps { for w in (gap == nil ? [0] : widths) { for s in 0..<n { jobs.append((k, f, up, gap, w, s)) } } } } } }
    struct Tally { var looks = 0, late = 0, shown = 0, stray = 0 }
    let l = NSLock(); var by: [String: Tally] = [:]
    DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
        let j = jobs[i], k = kinds[j.k], (lo, hi) = filters[j.f]; var r = RNG(s: 7001 + UInt64(i) + 100_000 * base)
        let c = j.up ? hi - 20 - k.1 : lo + 20 + k.1, near = j.up ? c - k.1 : c + k.1
        let truth: (Double, Double)? = j.gap.map { g in j.up ? (near - g - j.w, near - g) : (near + g, near + g + j.w) }
        func fit(_ y: [Float]) -> [Float] { let z = Array((y + [Float](repeating: 0, count: max(0, 280_000 - y.count))).prefix(280_000)), a = level(z); return z.map { $0 / a } }
        var y = fit(k.2(c, &r))
        if let t = truth { let p = second ? fit(psk((t.0 + t.1) / 2, 31.25, 34, mode: 0, &r)) : patch(t.0, t.1, 35, &r), v = level(p); for q in y.indices { y[q] += 0.25 * p[q] / v } }
        let g = watch(channel(y, pre: 0, total: 35, Chan(snr: 25, fade: fade, filter: (lo, hi)), &r), fs, second ? nil : truth)
        let key = j.gap.map { "\(k.0), unknown \(Int($0)) Hz away" } ?? "\(k.0) alone"
        l.lock(); var t = by[key] ?? Tally(); t.looks += g.looks; t.late += max(0, g.looks - 3); t.shown += g.shown; t.stray += g.stray; by[key] = t; l.unlock()
        if args.contains("-v") { print("  \(k.0) \(j.up ? "upper" : "lower") edge of \(Int(lo))-\(Int(hi))\(j.gap.map { ", \(Int($0)) Hz away, \(Int(j.w)) Hz wide" } ?? ", alone"): shown \(g.shown), stray \(g.stray) of \(g.looks)" + (second ? g.said.filter { $0.contains("stray") }.map { "\n    " + $0 }.joined() : "")) }
    }
    var bad = 0, far = Tally()
    for (key, t) in by.sorted(by: { $0.key < $1.key }) {
        print("\(key): of \(t.looks) looks the unknown one shown in \(t.shown), something else in \(t.stray)")
        if key.hasSuffix("alone") { bad += t.stray; continue }
        if !key.contains(" 30 Hz") { far.looks += t.looks; far.late += t.late; far.shown += t.shown; far.stray += t.stray }
    }
    for k in kinds { let s = by.filter { $0.key.hasPrefix(k.0 + ",") && !$0.key.contains(" 30 Hz") }.values; let late = s.reduce(0) { $0 + $1.late }, shown = s.reduce(0) { $0 + $1.shown }
        if Double(shown) < 0.6 * Double(late) { print("\(k.0): shown in \(shown) of \(late) looks from the fourth on, 60 to 150 Hz away: too few"); bad += 1 } }
    print("at the edge of the filter\(fade ? ", fading" : ""), 60 to 150 Hz away: of \(far.looks) looks the unknown one shown in \(far.shown), something else in \(far.stray)")
    return bad + far.stray
}
/// `at`: only the signals that take this frequency, not the ghosts beside.
private func blinks(_ x: [Float], _ rate: Double, at: Double? = nil) -> (back: Int, active: Int, said: [String]) {
    let d = ModeDetector(sampleRate: rate); var was: [Int: Bool] = [:], back = 0, active = 0, second = 0, by: [String: Int] = [:]
    for i in stride(from: 0, to: x.count, by: 400) {
        d.process(Array(x[i..<min(x.count, i + 400)])); guard d.time >= Double(second + 1) else { continue }; second += 1
        for s in d.signals where s.hit.certainty > .described && at.map({ s.hit.lo < $0 && s.hit.hi > $0 }) ?? true { let a = ModeDetector.isActive(s, at: d.time); if a { active += 1 }; if a, was[s.id] == false { back += 1; by["\(s.hit.mode) \(Int(s.hit.lo))-\(Int(s.hit.hi)) Hz", default: 0] += 1 }; was[s.id] = a }
    }
    return (back, active, by.map { "\($0.key) \($0.value)" }.sorted())
}
private struct Sum {
    var looks = 0, over = 0, twice = 0, scenes = 0, found = 0, want = 0, shown = 0, stray = 0, wide = 0
    mutating func add(_ g: Watched, _ u: Bool) { looks += g.looks; over += g.over; twice += g.twice; stray += g.stray; wide += g.wide; scenes += 1; if u { want += 1; shown += g.shown; found += g.shown > 0 ? 1 : 0 } }
    mutating func join(_ s: Sum) { looks += s.looks; over += s.over; twice += s.twice; scenes += s.scenes; found += s.found; want += s.want; shown += s.shown; stray += s.stray; wide += s.wide }
    var line: String { "\(scenes) scenes, \(looks) looks: \(over) with an area over a recognised signal, \(twice) over another area; unknown signal shown in \(found) of \(want) scenes (\(shown) looks, \(wide) much wider than it is), \(stray) looks with an area where there is nothing unknown" }
}
private struct Watched { var looks = 0, over = 0, twice = 0, shown = 0, wide = 0, stray = 0, said: [String] = [] }
private func shared(_ a: (Double, Double), _ b: (Double, Double)) -> Double { min(a.1, b.1) - max(a.0, b.0) }
/// More than a third of the narrower one, or 25 Hz of it: edges may touch.
private func covers(_ a: (Double, Double), _ b: (Double, Double)) -> Bool { let w = shared(a, b); return w > 25 || w > 0.34 * min(a.1 - a.0, b.1 - b.0) }
/// `truth`: band of the unknown signal of the scene, if there is one.
private func watch(_ x: [Float], _ rate: Double, _ truth: (Double, Double)? = nil) -> Watched {
    let d = ModeDetector(sampleRate: rate); var g = Watched(), said = Set<String>()
    for i in stride(from: 0, to: x.count, by: 400) {
        d.process(Array(x[i..<min(x.count, i + 400)])); guard d.time >= Double(g.looks + 1) * 2.5 else { continue }
        g.looks += 1; let on = d.signals.filter { ModeDetector.isActive($0, at: d.time) }, vague = on.filter { $0.hit.certainty == .described && !["Portante fissa", "Voce"].contains($0.hit.mode) }
        var a = false, b = false, seen = false, big = false, odd = false
        for u in vague {
            let band = (u.hit.lo, u.hit.hi)
            for v in on where v.hit.certainty > .described {
                let w = v.hit.hi - v.hit.lo, places = v.others.isEmpty ? [v.hit.lo] : v.others
                for p in places where covers(band, (p, p + w)) { a = true; if said.insert("\(u.id) \(v.id)").inserted { g.said.append(String(format: "%.0f s: %@ %.0f-%.0f Hz over %@ %.0f-%.0f, heard %.0f s before", d.time, u.hit.mode, band.0, band.1, v.hit.mode, p, p + w, d.time - v.last)) } }
            }
            for v in vague where v.id > u.id && covers(band, (v.hit.lo, v.hit.hi)) { b = true; if said.insert("\(u.id) \(v.id)").inserted { g.said.append(String(format: "%.0f s: %@ %.0f-%.0f Hz over %@ %.0f-%.0f", d.time, u.hit.mode, band.0, band.1, v.hit.mode, v.hit.lo, v.hit.hi)) } }
            if let t = truth, shared(band, t) > 0.5 * (t.1 - t.0) { seen = true; if band.1 - band.0 > 1.6 * (t.1 - t.0) { big = true } }
            else if truth.map({ shared(band, $0) < 0 }) ?? true { odd = true; if said.insert("stray \(u.id)").inserted { g.said.append(String(format: "%.0f s: stray %@ %.0f-%.0f", d.time, u.hit.mode, band.0, band.1)) } }
        }
        g.over += a ? 1 : 0; g.twice += b ? 1 : 0; g.shown += seen ? 1 : 0; g.wide += big ? 1 : 0; g.stray += odd ? 1 : 0
    }
    return g
}
private struct Scene { let known: String, name: String, unknown: (Double, Double)?, x: () -> [Float] }
/// Noise in a band with sharp edges: like no mode.
private func patch(_ f0: Double, _ f1: Double, _ secs: Double, _ r: inout RNG) -> [Float] {
    let n = Int(secs * fs), c = (f0 + f1) / 2, L = 641, half = (f1 - f0) / 2
    let h: [Float] = (0..<L).map { k in let t = Double(k - L / 2) / fs, s = t == 0 ? 2 * half : sin(2 * .pi * half * t) / (.pi * t); return Float(s / fs * (0.5 - 0.5 * cos(2 * .pi * Double(k) / Double(L - 1)))) }
    let g: [Float] = (0..<n + L).map { _ in Float(r.g()) }, q: [Float] = (0..<n + L).map { _ in Float(r.g()) }; var y = [Float](repeating: 0, count: n)
    for i in 0..<n { var a: Float = 0, b: Float = 0; for k in 0..<L { a += h[k] * g[i + k]; b += h[k] * q[i + k] }; let p = 2 * .pi * c * Double(i) / fs; y[i] = a * Float(cos(p)) - b * Float(sin(p)) }
    return y
}
private func level(_ x: [Float]) -> Float { let p = x.filter { $0 != 0 }; return (p.reduce(0) { $0 + $1 * $1 } / Float(max(1, p.count))).squareRoot() }
private func scenes() -> [Scene] {
    let D = 35.0, n = Int(D * fs), base = UInt64(opt("--base").flatMap(Int.init) ?? 0), second = args.contains("--second"), only = opt("--only"); var out: [Scene] = []
    // name, highest audio frequency it takes when centred at 1200 Hz or started there
    let kinds: [(String, Double, (inout RNG) -> [Float])] = [
        ("PSK31", 1216, { r in psk(1200, 31.25, D - 1, mode: 0, &r) }), ("RTTY", 1292, { r in rtty(1200, 45.45, 170, D - 1, inv: false, &r) }), ("CW", 1215, { r in cw(1200, 22, D - 1, &r) }),
        ("Olivia 8/250", 1325, { r in olivia(1200, 8, 250, D - 1, contestia: false, &r) }), ("MFSK16", 1325, { r in tones((0..<Int((D - 1) * 15.625)).map { _ in r.i(16) }, 0.064, 15.625, 1083) }),
        ("FT8", 1250, { r in var y = [Float](repeating: 0, count: Int(D * fs)); for t in [0.5, 15.5] { let s = slot(SyncMode.all[0], 1200, &r); for i in s.indices where i + Int(t * fs) < y.count { y[i + Int(t * fs)] += s[i] } }; return y }),
        ("FT8, five", 1500, { r in var y = [Float](repeating: 0, count: Int(D * fs)); for t in [0.5, 15.5] { for f in [1000.0, 1090, 1200, 1320, 1450] { let s = slot(SyncMode.all[0], f, &r); for i in s.indices where i + Int(t * fs) < y.count { y[i + Int(t * fs)] += s[i] } } }; return y })]
    var count: UInt64 = 0      // the noise of a scene is the same with `--only` too
    for (k, top, make) in kinds { for (way, snr, fade) in [("strong", 25.0, false), ("medium", 10, false), ("strong, fading", 25, true), ("medium, fading", 12, true), ("strong, pauses", 25, false)] {
        for gap in args.contains("--fine") ? [nil, 15, 30, 60, 100, 150] : [nil, 15, 60] as [Double?] {
            count += 1; guard only == nil || k.contains(only!) else { continue }
            let seed = count + 1000 * base, u = gap.map { (top + $0, top + $0 + 120) }
            out.append(Scene(known: k, name: "\(k), \(way)" + (gap.map { ", unknown at \(Int($0)) Hz" } ?? ""), unknown: u) {
                var r = RNG(s: seed), y = make(&r); y += [Float](repeating: 0, count: max(0, n - y.count)); y = Array(y.prefix(n)); let a = level(y); for i in y.indices { y[i] /= a }
                if way.hasSuffix("pauses") { for i in y.indices where Int(Double(i) / fs) % 14 >= 9 { y[i] = 0 } }
                // the unknown one is steady and as strong as a medium signal: its own level does not follow the other's
                if let u { let q = patch(u.0, u.1, D, &r), b = level(q), g = 0.35 / b * Float(snr > 20 ? 1 : 1.4); for i in y.indices { y[i] += g * q[i] } }
                return channel(y, pre: 0, total: D, Chan(snr: snr, fade: fade), &r)
            })
        }
    } }
    return out
}
