import Foundation
@testable import ModeCore

/// `--holes [--only MODE] [--base N] [-v]`: a known callsign in a known text, damaged at every place, not at chosen ones. Two questions each time: is a cut callsign ever listed, even for a moment?
/// Is the whole one listed when, and only when, something received shows that it is whole? The callsign stays valid without its last one or two letters. Exit code 1 if one answer is wrong.
/// `--loss`: only the signal lost in the middle of the text; `--idle`: all but that. `--base`: other noise, and the signal is lost at other instants. `--weak`: weak and fading signals instead, how many right and wrong callsigns the list would take.
func holesBench() {
    let only = opt("--only"), talk = args.contains("-v"); var wrong = 0
    func want(_ m: String) -> Bool { only == nil || m.contains(only!) }
    let modes = ["MFSK16", "MFSK32", "THOR 16", "DominoEX 16", "MT63-1000S", "MT63-1000L", "PSK125R", "PSK250R", "Olivia 8/250", "Olivia 16/500", "Contestia 8/500"].filter(want)
    if args.contains("--weak") { weakList(modes, talk); return }
    if !args.contains("--idle") { wrong += lossHoles(modes, talk) }; let loss = args.contains("--loss")
    if !loss, want("text") { wrong += textHoles(talk); wrong += slashHoles(talk); wrong += writerHoles(talk) }
    if !loss, want("PACTOR-1") { wrong += pactorHoles(talk); wrong += pactorMarks(talk, three: false) }
    if !loss, want("PACTOR-3") { wrong += pactor3Holes(talk); wrong += pactorMarks(talk, three: true) }
    if !loss, !modes.isEmpty { wrong += idleHoles(modes, talk) }
    print(wrong == 0 ? "holes: all as they must be" : "holes: \(wrong) WRONG"); if wrong > 0 { exit(1) }
}
private let C = "OH1TST", near = "IK0TST", short = "TT0T"        // the others: one as long, one so short that it is easily lost whole
private let other = opt("--base").flatMap(Int.init) ?? 0
private func names(_ t: String, _ ended: Bool = false, _ twice: Bool = false) -> Set<String> { Set(Streamed.heard(t, ended: ended, twice: twice).map(\.call)) }

// MARK: the text alone
/// Must the callsign be listed? Written apart from the code it judges: the forms in which "DE" and a whole callsign, followed by something, may be read.
private let forms = shapes(C)
private func shapes(_ C: String) -> [String] {
    var o = ["DE \(C) ", "DE· \(C) ", "DE·\(C) \(C) "]; let c = Array(C)
    for i in c.indices { o.append("DE " + String(c[..<i]) + "·" + String(c[(i + 1)...]) + " \(C) ") }
    for i in 0...c.count { o.append("DE " + String(c[..<i]) + "·" + String(c[i...]) + " \(C) ") }
    return o
}
private func must(_ t: String, _ forms: [String] = forms) -> Bool {
    forms.contains { f in var from = t.startIndex
        while let r = t.range(of: f, range: from..<t.endIndex) { if r.lowerBound == t.startIndex || !(t[t.index(before: r.lowerBound)].isLetter || t[t.index(before: r.lowerBound)].isNumber), !t[r.upperBound...].hasPrefix("…") { return true }; from = t.index(after: r.lowerBound) }
        return false }
}
private func textHoles(_ talk: Bool) -> Int {
    var bad = 0, n = 0, listed = 0
    func say(_ s: String) { bad += 1; print("  text: " + s) }
    // the cases decided by the pm on ticket #5
    for (t, yes) in [("DE· X X PSE", true), ("DE· X PSE", true), ("DE ·X X PSE", true), ("DE·X X PSE", true), ("DE OH·TST X PSE", true), ("DE … X PSE", false), ("DE … X X PSE", false), ("DE OH1T … X PSE", false), ("DE OH1T … X X PSE", false),
                     ("D· X X PSE", false), ("DE ·X PSE", false), ("DE·X PSE", false), ("DE OH·TST PSE", false), ("DE IK·TST X PSE", false), ("DE·· X X PSE", false), ("DE· ·X X PSE", false), ("DE OH·T·T X PSE", false), ("DE X", false), ("DE X\n", true), ("DE X  … ", true), ("DE X … ", false), ("DE X […]\n", false), ("DE X\n[…]\n", true)] {
        n += 1; let s = "CQ " + t.replacingOccurrences(of: "X", with: C), g = names(s); if g != (yes ? [C] : []) { say("“\(s)” gives \(g.sorted()), must \(yes ? "" : "not ")be listed") }
    }
    for s in ["CQ DE \(C) \(C) PSE K", "CQ DE \(C) PSE K", "CQ CQ DE \(C) K THE QUICK BROWN DE \(C) \(C) K", "IK0TST DE \(C) \(C) K "] {
        let c = Array(s)
        for (mark, sizes) in [("·", [0, 1]), ("··", [2]), (" … ", [0, 1, 2, 3, 4, 5, 6, 9])] { for size in sizes { for at in 0...(c.count - size) {
            let got = String(c[..<at]) + mark + String(c[(at + size)...]), g = Array(got), m = Array(mark); n += 1
            // it grows a character at a time, with the mark in one piece as the readers write it
            var seen = Set<String>(); for k in 1...g.count where k <= at || k >= at + m.count { seen.formUnion(names(String(g[..<k]))) }
            let yes = must(got), last = names(got); if yes { listed += 1 }
            if !seen.isSubset(of: [C]) { say("CUT in “\(got)”: \(seen.sorted())") }
            if yes != last.contains(C) { say("“\(got)” \(yes ? "LOST" : "listed, and must not be")") }
            if names(got, false, true) != [] , !last.contains(C) { say("“\(got)” listed because it is there twice") }
        } } }
    }
    // the end was heard: the last word is whole; not if a hole touches it
    for (t, yes) in [("CQ DE \(C)", true), ("CQ DE \(C) … ", true), ("CQ DE \(C)·", true), ("CQ DE ·\(C)", false), ("CQ DE … \(C)", false)] { n += 1; if names(t, true) != (yes ? [C] : []) { say("“\(t)” at the end: must \(yes ? "" : "not ")be listed") } }
    print("text: \(n) cases, \(listed) to be listed, \(bad) wrong"); return bad
}

/// The same for callsigns with a suffix or the prefix of another country: listed as they were sent, never without a piece; and what has a "/" and is no callsign is not listed.
private func slashHoles(_ talk: Bool) -> Int {
    var bad = 0, n = 0, listed = 0
    func say(_ s: String) { bad += 1; if talk || bad < 13 { print("  slash: " + s) } }
    for s in ["\(C)/P", "\(C)/M", "\(C)/MM", "\(C)/AM", "\(C)/QRP", "\(C)/3", "EA8/\(C)", "F/\(C)", "9A/\(C)", "VP2E/\(C)", "3B8/\(C)", "VK9N/\(C)", "\(C)/VP2E", "\(C)/EA8", "EA8/\(C)/P"] { n += 1; let g = names("CQ DE \(s) K"); if g != [s] { say("“\(s)” gives \(g.sorted())") } }
    for s in ["\(C)/", "/\(C)", "\(C)//P", "599/\(C)", "\(C)/\(near)", "\(short)/\(C)", "\(C)/\(short)", "VP2E/P", "\(C)/599", "EA8/", "EA8/P", "\(C)/QTH/P/M", "A/B/C", "/"] { n += 1; let g = names("CQ DE \(s) K"); if !g.isEmpty { say("“\(s)” gives \(g.sorted()), must give none") } }
    for (t, yes) in [("\(C)_· … K", false), ("\(C)_ … K", false), ("\(C).", false), ("\(C)/P.", false), ("\(C)/P. K", true), ("\(C)/P\n", true)] { n += 1; let g = names("CQ DE " + t); if g.isEmpty == yes { say("“\(t)” gives \(g.sorted())") } }
    for call in ["\(C)/P", "\(C)/MM", "\(C)/3", "EA8/\(C)", "F/\(C)", "EA8/\(C)/P"] { let f = shapes(call); for s in ["CQ DE \(call) \(call) PSE K", "CQ DE \(call) PSE K", "\(near) DE \(call) \(call) K "] {
        let c = Array(s)
        for (mark, sizes) in [("", [0]), ("·", [0, 1]), ("··", [2]), (" … ", [0, 1, 2, 3, 4, 5, 6, 9])] { for size in sizes { for at in 0...(c.count - size) {
            let got = String(c[..<at]) + mark + String(c[(at + size)...]), g = Array(got), m = mark.count; n += 1
            var seen = Set<String>(); for k in 1...g.count where k <= at || k >= at + m { seen.formUnion(names(String(g[..<k]))) }
            let yes = must(got, f), last = names(got); if yes { listed += 1 }
            if !seen.isSubset(of: [call]) { say("CUT in “\(got)”: \(seen.sorted())") }
            if yes != last.contains(call) { say("“\(got)” \(yes ? "LOST" : "listed, and must not be")") }
        } } }
    } }
    print("callsigns with a slash: \(n) cases, \(listed) to be listed, \(bad) wrong"); return bad
}

/// What the readers' own writers put in the text for one, two and many unread letters, in one piece and cut in two at every bit: one letter is "·", more are at least "··" and never a single one.
/// The unread bits arrive as sent, or as the error correction makes them up: all zeros, all ones, at random. Those may join two letters into one code, and the one after the hole: from three on they must still be seen.
/// After " … " `Wording` may start the text a letter later: nothing is taken for whole there.
private func writerHoles(_ talk: Bool) -> Int {
    var bad = 0, n = 0
    func bits(_ t: some StringProtocol) -> [UInt8] { t.utf8.flatMap { String(Varicode.mfsk[Int($0)], radix: 2).utf8.map { $0 - 48 } } }
    /// Marks between the two halves of a text.
    func judge(_ who: String, _ got: String, _ head: String, _ rest: String, _ gone: Int, _ sent: Bool, _ calls: Set<String>) {
        n += 1; let a = head.trimmingCharacters(in: .whitespaces); var why: String?
        if !names(got).isSubset(of: calls) { why = "lists \(names(got).sorted())" }
        else if !got.hasPrefix(a) || !got.hasSuffix(sent ? rest : String(rest.dropFirst(got.contains("…") ? 2 : 1))) { why = "letters lost beside the hole" }
        else { let k = got.filter { $0 == "·" }.count, far = got.contains("…"); if sent ? gone == 1 ? k != 1 || far : k < 2 && !far : gone > 2 && k < 2 && !far { why = "\(k) marks for \(gone) letters" } }
        if let why { bad += 1; if talk || bad < 13 { print("  \(who): \(why) in “\(got)”") } }
    }
    for O in [near, short] {
        let start = "THE QUICK BROWN FOX TU DE ", c = Array(start + "\(O) K \(C) DE \(O) K "), at = start.count
        for from in at - 1...at + O.count + 2 { for gone in 1...(O.count + 3) where from + gone <= at + O.count + 3 {
            let head = String(c[..<from]), lost = String(c[from..<from + gone]), rest = String(c[(from + gone)...])
            // the first bit of the hole is still sure: it closes the letter before
            let x = bits(head), y = bits(lost), z = bits(rest); var r = RNG(s: UInt64(from * 100 + gone))
            for (kind, made) in [("as sent", y), ("zeros", y.indices.map { $0 == 0 ? 1 : 0 }), ("ones", y.map { _ in 1 }), ("random", y.indices.map { $0 > 0 && r.u() < 0.5 ? 0 : 1 })] {
                let all = x + made + z, blank = all.indices.map { $0 > x.count && $0 < x.count + y.count }, who = "\(gone) unread, \(kind)"
                for cut in x.count - 1...x.count + y.count + 1 {
                    var m = MfskText(); _ = m.push(bits("\0")); let t = m.push(Array(all[..<cut]), blank: Array(blank[..<cut])).text + m.push(Array(all[cut...]) + [1], blank: Array(blank[cut...]) + [false]).text
                    judge("MfskText, \(who), cut at \(cut - x.count)", t, head, rest, gone, kind == "as sent", [O])
                    // MFSK and THOR: the same bits by their own way
                    var w = Wording(.mfsk), reg = 1, hole = false; let z = bits("\0"); for (b, u) in [(z[...], z.map { _ in false }[...]), (all[..<cut], blank[..<cut]), (all[cut...] + [1], blank[cut...] + [false])] { ToneReader.letters(Array(b), Array(u), &reg, &hole) { c, _, many in if many { w.add(-1) }; w.add(c, bonus: c < 0 ? 0 : 1.5) } }
                    judge("Wording, \(who), cut at \(cut - x.count)", w.text, head, rest, gone, kind == "as sent", [O])
                }
            }
        } }
    }
    print("writers: \(n) cases, \(bad) wrong"); return bad
}

// MARK: signals
/// Every callsign that the list would take, by both ways: the reader of the mode and the recogniser. Asked at every step, as the app does.
private func listed(_ x: [Float]) -> (calls: Set<String>, text: String) {
    let d = ModeDetector(sampleRate: fs); var seen = Set<String>(), texts: [Int: String] = [:]
    d.onRead = { r in guard Streamed.reports(r.mode) else { return }; texts[r.id] = r.text; if r.checked, let c = r.from { seen.insert(c); seen.formUnion(names(r.text, r.ended, r.twice)) } }
    for k in stride(from: 0, to: x.count, by: 20_000) { d.process(Array(x[k..<min(x.count, k + 20_000)])); for s in d.signals where s.hit.certainty > .described && Streamed.reports(s.hit.mode) { if let c = s.qso.from { seen.insert(c) } } }
    return (seen, texts.sorted { $0.key < $1.key }.map(\.value).joined(separator: " | "))
}
/// The reader alone, opened as the detector does: a hundred times quicker than the whole recognition.
private func followed(_ m: String, _ width: Double, _ x: [Float]) -> (calls: Set<String>, text: String) {
    var seen = Set<String>(), texts: [Int: String] = [:], live: LiveText?, from = 0, id = 0
    for k in stride(from: 20_000, through: x.count, by: 20_000) {
        var r: Reading?
        if let l = live { r = l.push(Array(x[(k - 20_000)..<k])) }
        else if k - from >= 60_000 {
            let h = Hit(mode: m, lo: 1500 - width / 2, hi: 1500 + width / 2, certainty: .verified, score: 1), a = Array(x[max(from, k - 480_000)..<k]); id += 1
            live = ToneReader.plan(m) != nil ? ToneReader.open(h, id: id, audio: a, now: k) : Multi.handles(m) || m.hasPrefix("MT63") ? Multi.reader(h, id: id, audio: a, now: k) : OliviaReader(h, id: id, audio: a, now: k); r = live?.push([])
        }
        if let r { texts[r.id] = r.text; if r.checked, let c = r.from { seen.insert(c); seen.formUnion(names(r.text, r.ended, r.twice)) } }
        if live?.over == true { live = nil; from = k }
    }
    return (seen, texts.sorted { $0.key < $1.key }.map(\.value).joined(separator: " | "))
}
private func noisy(_ x: [Float], after: Double, _ seed: UInt64) -> [Float] {
    var r = RNG(s: seed + UInt64(other) * 100), y = [Float](repeating: 0, count: 8000) + x + [Float](repeating: 0, count: Int(after * fs))
    let p = x.filter { $0 != 0 }, g = 0.2 / max(1e-9, (p.reduce(0) { $0 + $1 * $1 } / Float(max(1, p.count))).squareRoot()); for i in y.indices { y[i] = g * y[i] + 0.01 * Float(r.g()) }
    return y
}
private struct Trial { let name: String, x: [Float], yes: Bool? }
/// `yes`: must it be listed at the end (nil: either). A cut callsign is always wrong: lost PACTOR packets leave a mark since ticket #6.
private func judge(_ title: String, _ all: [Trial], _ talk: Bool, _ hear: @escaping ([Float]) -> (calls: Set<String>, text: String)) -> Int {
    var bad = 0; let l = NSLock()
    DispatchQueue.concurrentPerform(iterations: all.count) { i in
        let t = all[i], g = hear(t.x), cut = !g.calls.isSubset(of: [C]), lost = t.yes == true && !g.calls.contains(C), extra = t.yes == false && g.calls.contains(C)
        l.lock(); defer { l.unlock() }
        if talk || cut || lost || extra { print("  \(title) \(t.name): \(cut ? "CUT " : "")\(lost ? "LOST " : "")\(extra ? "listed, and must not be " : "")\(g.calls.sorted()) “\(g.text.replacingOccurrences(of: "\n", with: "¶"))”") }
        if cut || lost || extra { bad += 1 }
    }
    print("\(title): \(all.count) signals, \(bad) wrong"); return bad
}
/// One packet for each piece; nil, a lost one. "\u{4}" as a piece: the end of the link.
/// `numbers`: the packet counter of each piece (a repetition asked for by the other station has the same as the one before); otherwise one more each time.
func pactorPieces(_ p: [String?], huff: Bool, fec: Bool = false, fc: Double = 1500, numbers: [Int]? = nil) -> [Float] {
    var b: [(Bool?, Double)] = [], inv = false
    for (i, s) in p.enumerated() { for _ in 0..<(fec ? 2 : 1) {
        if let s {
            let n = numbers?[i] ?? i + 1
            var d = pactorPacket(Array(s.utf8)[...], 8, n, huff: huff).d
            if s == "\u{4}" { d = Array(C.utf8.reversed()) + [15, 15, UInt8(0x80 | n & 3)]; let c = Fsk.crc(d[...]); d += [UInt8(c & 255), UInt8(c >> 8)] }
            b += pactorBits([0x55] + d, 10, inv)
        } else { b.append((nil, 960)) }
        if !fec { b.append((nil, 290)) }; inv.toggle()
    } }
    return fskWave(b, fc: fc, shift: 200)
}
private func pactorHoles(_ talk: Bool) -> Int {
    var all: [Trial] = []
    for huff in [false, true] { for k in 3...6 {
        let a = String(C.prefix(k)), z = String(C.dropFirst(k)) + " ", kind = huff ? "Huffman" : "ASCII"
        func add(_ n: String, _ p: [String?], _ yes: Bool?, fec: Bool = false) { all.append(Trial(name: "\(kind), \(n), \(k) letters", x: noisy(pactorPieces(["CQ CQ CQ", " CQ DE "] + p, huff: huff, fec: fec), after: 8, 3), yes: yes)) }
        let rest: [String?] = [z, C + " ", "PSE K"]
        for idle in [0, 1, 4, 24] { for gone in idle > 1 ? [0, 6] : [0, 1, 2, 3, 4, 5, 6, 8, 10] { add("idle \(idle) packets then \(gone) lost", [a] + [String?](repeating: "", count: idle) + [String?](repeating: nil, count: gone) + rest, gone == 0) } }      // a lost packet leaves " … " beside the letters before it (ticket #6)
        if k < 6 { add("then nothing", [a, "", ""], false); add("a packet with letters lost", [a, nil, " PSE K"], nil) }
        add("broadcast", [a] + rest, true, fec: true)
        for gone in 1...3 where k < 6 { add("\(gone) lost, then the end of the link", [a] + [String?](repeating: nil, count: gone) + ["\u{4}", "\u{4}"], nil) }
    }
        all.append(Trial(name: "the end of the link right after", x: noisy(pactorPieces(["CQ CQ CQ", " CQ DE ", C, "\u{4}", "\u{4}"], huff: huff), after: 8, 3), yes: true))
        all.append(Trial(name: "idle, then nothing", x: noisy(pactorPieces(["CQ CQ CQ", " CQ DE ", C, "", ""], huff: huff), after: 70, 3), yes: false))
        all.append(Trial(name: "new line", x: noisy(pactorPieces(["CQ CQ CQ", " CQ DE ", C + "\r", "", ""], huff: huff), after: 8, 3), yes: true))
    }
    // the signal lost at every instant: a packet is read whole or not at all, and a lost one leaves " … " (ticket #6)
    for huff in [false, true] {
        let x = pactorPieces(["CQ CQ CQ", " CQ DE ", "OH1T", "ST " + C, " PSE K", "THE QUIC", "K BROWN "], huff: huff)
        for (i, at) in stride(from: 8000 + 600 * (other % 5), to: x.count - 20000, by: 3000).enumerated() { let d = [0.3, 0.7, 1.2, 2, 3, 4.5, 7][(i + other) % 7]; var y = x; for k in at..<min(y.count, at + Int(d * fs)) { y[k] = 0 }; all.append(Trial(name: "\(huff ? "Huffman" : "ASCII"), \(d) s lost at \(at)", x: noisy(y, after: 8, 3), yes: nil)) }
    }
    return judge("PACTOR-1", all, talk) { x in
        let d = ArqReaders(); var seen = Set<String>(), text = ""
        for i in stride(from: 0, to: x.count, by: 4000) { let e = min(x.count, i + 4000); for g in d.push(Array(x[i..<e]), now: Double(e) / fs).reads where g.to == nil || !g.text.isEmpty { text = g.text; if let c = g.from { seen.insert(c); seen.formUnion(names(g.text, g.ended)) } } }
        return (seen, text)
    }
}
private func pactor3Holes(_ talk: Bool) -> Int {
    var all: [Trial] = []
    // a packet of level 1 carries five characters
    func five(_ s: String?) -> [String?] { guard let s, s.count > 5 else { return [s] }; return [String(s.prefix(5)), String(s.dropFirst(5))] }
    for k in 3...6 {
        let a = String(C.prefix(k)), z = String(C.dropFirst(k)) + " "
        func add(_ n: String, _ p: [String?], _ yes: Bool?, turns: Set<Int> = []) { all.append(Trial(name: "\(n), \(k) letters", x: noisy(GenPactor3.make("", level: 0, long: false, pieces: (["CQ", " DE ", a] + p).flatMap(five), turns: turns).x, after: 8, 5), yes: yes)) }
        let rest: [String?] = [z, C, " PSE ", "K"]
        for idle in [0, 1, 4, 24] { for gone in idle == 1 ? [0, 1, 2, 3, 4, 5, 6, 8, 10] : [0, 6] { add("idle \(idle) packets then \(gone) lost", [String?](repeating: "", count: idle) + [String?](repeating: nil, count: gone) + rest, gone == 0) } }
        if k < 6 { add("a packet with letters lost", [nil, " PSE ", "K"], nil) }
        else { add("idle, then nothing", ["", ""], false); add("new line", ["\r", ""], true); add("the other station takes over", ["RR ", "K"], true, turns: [4]) }
    }
    let x = GenPactor3.make("", level: 0, long: false, pieces: ["CQ", " DE ", "OH1T", "ST ", C, " PSE ", "K THE", " FOX "].flatMap(five)).x
    for (i, at) in stride(from: 4000 + 600 * (other % 5), to: x.count - 12000, by: 3000).enumerated() { let d = [0.3, 0.7, 1.2, 2, 3, 4.5, 7][(i + other) % 7]; var y = x; for k in at..<min(y.count, at + Int(d * fs)) { y[k] = 0 }; all.append(Trial(name: "\(d) s lost at \(at)", x: noisy(y, after: 8, 5), yes: nil)) }
    return judge("PACTOR-3", all, talk) { x in
        let d = Pactor3Reader(); var seen = Set<String>(), text = ""
        for i in stride(from: 0, to: x.count, by: 20000) { let e = min(x.count, i + 20000); for g in d.push(Array(x[i..<e]), now: Double(e) / fs).reads { text = g.text; if let c = g.from { seen.insert(c); seen.formUnion(names(g.text, g.ended)) } } }
        return (seen, text)
    }
}
/// Name and width with which the recogniser would hand the mode over.
private func shape(_ m: String) -> (heard: String, width: Double) {
    let heard = m.hasPrefix("THOR") || m.hasPrefix("Domino") ? "DominoEX / THOR " + m.split(separator: " ")[1] : m, size = Double(m.split(separator: " ").last!.split(separator: "/").last!) ?? 0
    return (heard, m.hasPrefix("MT63") ? 1000 : m.hasPrefix("PSK") ? 200 : ToneReader.plan(heard).map { Double($0.tones) * $0.spacing } ?? size)
}
private func wave(_ m: String, _ t: String) -> [Float] {
    var r = RNG(s: 7)
    if m.hasPrefix("MT63") { return mt63(1000, long: m.hasSuffix("L"), 1500, t) }
    if m.hasPrefix("PSK") { return pskR(m, 1500, t) }
    if m.hasPrefix("Olivia") || m.hasPrefix("Contestia") { let p = m.split(separator: " ")[1].split(separator: "/").map { Int($0)! }; return olivia(1500, p[0], Double(p[1]), 0, contestia: m.hasPrefix("C"), &r, text: t) }
    return ChatTx.wave(m, ChatTx.make(m, m.hasPrefix("Domino") ? t.replacingOccurrences(of: "\0", with: "\u{100}") : t), center: 1500)
}
/// The modes with their own reader: whoever types stops inside the callsign and the program sends idle; then the rest arrives, or the signal is lost for a while, or for good.
private func idleHoles(_ modes: [String], _ talk: Bool) -> Int {
    var bad = 0, whole: [Trial] = []
    for m in modes {
        let head = "CQ CQ CQ THE QUICK BROWN FOX DE ", one = Double(wave(m, head + String(repeating: "\0", count: 100)).count - wave(m, head).count) / 100 / fs; var all: [Trial] = []
        // what the program sends after the last letter
        let after = Int((m.hasPrefix("MFSK") ? 0.75 : 0.5) * Double(wave(m, "").count))
        for secs in [1.0, 5, 30, 90] { for k in 3...6 where secs < 90 || k == 4 {
            let idle = String(repeating: "\0", count: max(1, Int((secs / one).rounded(.up)))), a = head + C.prefix(k) + idle, tail = String(C.dropFirst(k)) + " \(C) \(C) PSE K THE QUICK BROWN FOX "
            let full = wave(m, a + tail), cut = min(full.count, full.count - after - (wave(m, tail + tail).count - wave(m, tail).count) + Int(0.13 * Double(other) * fs)), name = "\(k) letters, idle \(Int(secs)) s"
            all.append(Trial(name: name, x: noisy(full, after: 15, 5), yes: !m.hasPrefix("Domino")))      // DominoEX has no error check: it never gives callsigns
            for lost in secs < 90 ? [3.0, 12] : [12] { var x = full; for i in max(0, cut - Int(fs * min(secs, 2)))..<min(x.count, cut + Int(lost * fs)) { x[i] = 0 }; all.append(Trial(name: name + ", \(Int(lost)) s lost", x: noisy(x, after: 15, 5), yes: nil)) }
            all.append(Trial(name: name + ", then nothing", x: noisy(Array(full[..<cut]), after: 45, 5), yes: nil))
        } }
        let (heard, width) = shape(m)
        bad += judge(m, all, talk) { followed(heard, width, $0) }
        // by the whole recognition, which writes texts of its own for Olivia and Contestia
        if ["Olivia", "Contestia", "MFSK16"].contains(where: { m.hasPrefix($0) }) { whole += all.filter { $0.name.hasPrefix("4 letters, idle 5 s") && !$0.name.contains(" 3 s") }.map { Trial(name: m + " " + $0.name, x: $0.x, yes: $0.yes) } }
    }
    bad += judge("recogniser", whole, talk) { listed($0) }
    return bad
}
private func weakList(_ modes: [String], _ talk: Bool) {
    let dbs: [String: [Double]] = ["MFSK": [-6, -9, -11], "THOR": [-6, -8, -10], "Domi": [-3, -6, -8], "MT63": [0, -4, -6], "PSK1": [0, -4, -6], "PSK2": [3, -1, -3], "Oliv": [-8, -11, -13], "Cont": [-6, -8, -10]], n = opt("--tries").flatMap(Int.init) ?? 2, l = NSLock()
    let all = modes.flatMap { m in (0..<6 * n).map { (m, $0) } }; var right: [String: Int] = [:], bad = right, missed = right
    DispatchQueue.concurrentPerform(iterations: all.count) { i in
        let (m, q) = all[i]; var r = RNG(s: UInt64(q * 31 + 9 + other * 1000))
        let t: String = String(repeating: "X", count: q % 3) + " CQ CQ DE \(C) \(C) \(C) PSE K THE QUICK BROWN FOX JUMPS OVER DE \(C) \(C) K ", s = wave(m, t)
        let ch = Chan(snr: dbs[String(m.prefix(4))]![q % 3], fade: q % 6 > 2, filter: nil), start: Double = 2 + r.u(), long: Double = Double(s.count) / fs + 15
        let x = channel(s, pre: start, total: long, ch, &r), g = listed(x)
        l.lock(); defer { l.unlock() }
        if g.calls.contains(C) { right[m, default: 0] += 1 } else if g.text.uppercased().contains("DE \(C) ") { missed[m, default: 0] += 1 }
        bad[m, default: 0] += g.calls.subtracting([C]).count
        if talk { print(m, q, g.calls.sorted(), g.text.replacingOccurrences(of: "\n", with: "¶")) }
    }
    for m in modes { print("\(m): of \(6 * n) signals \(right[m] ?? 0) with the callsign listed, \(missed[m] ?? 0) with it in the text only, \(bad[m] ?? 0) wrong callsigns") }
    print("all: \(right.values.reduce(0, +)) right, \(missed.values.reduce(0, +)) in the text only, \(bad.values.reduce(0, +)) wrong")
}

/// The signal lost while a callsign is being sent, with no idle before: every mode, from before "DE" to after the last callsign, for 0.3 to 7 s. Only who says "DE" may be listed, and whole.
/// A: one station. B: another one answers it, and is then called: `C` is sent whole, but never after "DE". B1: the same with each callsign sent once. S, S1: as B and B1, with a short callsign. P: as A, with a prefix and a suffix.
/// Each instant is tried with two of the seven lengths, others with another `--base`; `--fine`: with all of them. `--burst 1`: in place of the signal, a crash of static as loud.
private func lossHoles(_ modes: [String], _ talk: Bool) -> Int {
    let far = "EA8/\(C)/P", lengths = [0.3, 0.7, 1.2, 2, 3, 4.5, 7], fine = args.contains("--fine"), l = NSLock(), burst = opt("--burst").flatMap(Float.init) ?? 0; var bad = 0
    for m in modes {
        // what a program sends before and after the text (interleaver run out, idle) is counted in the length: start as much earlier
        let (heard, width) = shape(m), after = " THE QUICK BROWN FOX JUMPS "; var all = 0, right = 0, wrong = 0
        for (kind, head, mid, who) in [("A", "CQ CQ CQ THE QUICK BROWN FOX ", "DE \(C) \(C) PSE K", C), ("P", "CQ CQ CQ THE QUICK BROWN FOX ", "DE \(far) \(far) PSE K", far)] + [("B", near), ("S", short)].flatMap { k, O in
            [(k, "THE QUICK BROWN FOX JUMPS TU ", "DE \(O) \(O) K \(C) \(C) DE \(O)", O), (k + "1", "THE QUICK BROWN FOX JUMPS TU ", "DE \(O) K \(C) DE \(O)", O)] } {
            let full = wave(m, head + mid + after), from = max(0, wave(m, head).count - wave(m, "").count - 16000), to = wave(m, head + mid).count, step = max(800, (to - from) / 40), first = from + step * (other % 5) / 5
            var jobs: [(Int, Double)] = []
            for (i, at) in stride(from: first, to: to, by: step).enumerated() { for d in fine ? Array(lengths.indices) : [(i + other) % 7, (i + other + 3) % 7] { jobs.append((at, lengths[d])) } }
            DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
                let (at, d) = jobs[i]; var x = full; var r = RNG(s: UInt64(i)); for k in at..<min(x.count, at + Int(d * fs)) { x[k] = Float(r.g()) * burst }
                let y = noisy(x, after: 8, 5), g = followed(heard, width, y), extra = g.calls.subtracting([who]); l.lock(); defer { l.unlock() }
                all += 1; if g.calls.contains(who) { right += 1 }; if !extra.isEmpty { wrong += 1 }
                if talk || !extra.isEmpty { print("  \(m), \(kind), \(d) s lost at \(at): \(extra.isEmpty ? "" : "CUT ")\(g.calls.sorted()) “\(g.text.replacingOccurrences(of: "\n", with: "¶"))”") }
                if !extra.isEmpty, let o = opt("--dump") { try! WavFile.save(y, rate: fs, to: URL(fileURLWithPath: o + "/\((m + " " + kind).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: " ", with: "_"))-\(at)-\(d)-\(other).wav")) }
            }
        }
        bad += wrong; print("\(m), signal lost in the text: \(all) signals, \(right) with the callsign listed, \(wrong) wrong")
    }
    return bad
}

/// Ticket #6: one to five packets lost in a row, at every place of a text, must leave " … " exactly there, and nothing else must change; with every packet there, or one repeated because the other
/// station asked for it again (same counter, same letters), the text is the one sent. The final text of the reader is compared with the one expected, letter by letter.
private func pactorMarks(_ talk: Bool, three: Bool) -> Int {
    let pieces = three ? ["CQ CQ", " DE O", "H1TST", " OH1T", "ST PS", "E K T", "HE QU", "ICK B", "ROWN ", "FOX J", "UMPS "] : ["CQ CQ DE", " OH1TST ", "OH1TST P", "SE K THE", " QUICK B", "ROWN FOX", " JUMPS O", "VER THE ", "LAZY DOG", " AND MOR", "E TEXT K"]
    var all: [(name: String, x: [Float], want: String)] = []
    let kinds: [(String, Bool, Bool, Bool)] = three ? [("level 1 short", false, false, false), ("level 1 long", false, false, true)] : [("ASCII", false, false, false), ("Huffman", true, false, false), ("broadcast", false, true, false)]
    for (kind, huff, fec, long) in kinds {
        let pieces = huff ? pieces.map { $0.lowercased() } : pieces      // eight capitals do not fit in a Huffman packet
        func make(_ p: [String?], _ numbers: [Int]? = nil) -> [Float] {
            three ? GenPactor3.make("", level: 0, long: long, pieces: p, numbers: numbers).x : pactorPieces(p, huff: huff, fec: fec, numbers: numbers)
        }
        all.append(("\(kind), every packet", noisy(make(pieces), after: 8, 7), pieces.joined()))
        // repetitions: the same packet again, once or three times, at every place
        for at in 1..<pieces.count { for times in [1, 3] where !long || times == 1 {
            let p = Array(pieces[...at]) + [String](repeating: pieces[at], count: times) + Array(pieces[(at + 1)...]), n = Array(0...at) + [Int](repeating: at, count: times) + Array(at + 1..<pieces.count)
            all.append(("\(kind), packet \(at) repeated \(times) times", noisy(make(p, n.map { three ? $0 : $0 + 1 }), after: 8, 7), pieces.joined()))
        } }
        for gone in 1...5 { for at in 1..<(pieces.count - gone) where !long || gone % 2 == 0 {
            var p: [String?] = pieces; for k in at..<at + gone { p[k] = nil }
            all.append(("\(kind), \(gone) lost from packet \(at)", noisy(make(p), after: 8, 7), pieces[..<at].joined() + " … " + pieces[(at + gone)...].joined()))
        } }
    }
    var bad = 0; let l = NSLock(), title = three ? "PACTOR-3 marks" : "PACTOR-1 marks"
    DispatchQueue.concurrentPerform(iterations: all.count) { i in
        let t = all[i]; var text = ""
        if three { let d = Pactor3Reader(); for k in stride(from: 0, to: t.x.count, by: 20000) { let e = min(t.x.count, k + 20000); for g in d.push(Array(t.x[k..<e]), now: Double(e) / fs).reads { text = g.text } } }
        else { let d = ArqReaders(); for k in stride(from: 0, to: t.x.count, by: 4000) { let e = min(t.x.count, k + 4000); for g in d.push(Array(t.x[k..<e]), now: Double(e) / fs).reads where g.to == nil || !g.text.isEmpty { text = g.text } } }
        l.lock(); defer { l.unlock() }
        if text != t.want { bad += 1; if talk || bad < 13 { print("  \(title) \(t.name): “\(text)”, must be “\(t.want)”") } } else if talk { print("  \(title) \(t.name): right") }
    }
    print("\(title): \(all.count) signals, \(bad) wrong"); return bad
}
