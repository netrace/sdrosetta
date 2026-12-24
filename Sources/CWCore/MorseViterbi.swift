import Foundation

/// Decodificatore Viterbi "a durata esplicita" (semi-Markov).
///
/// Ogni percorso è una sequenza di punti/linee/pause; lo stato è (velocità, nodo dell'albero Morse).
/// La velocità fa parte dello stato: può scivolare di un passo a ogni carattere e saltare
/// dopo un silenzio, quindi l'adattamento al WPM non richiede calibrazione.
/// L'ingresso è, per ogni passo, il log-rapporto di verosimiglianza "tono presente / assente".
final class MorseViterbi {
    struct Decoded { var text: String; var space: Bool; var endStep: Int; var wpm: Double
        /// Evidenza media (nat) per unità di tasto abbassato: bassa quando il "carattere" è fruscio.
        var evidence: Double }

    private struct Rec {
        var parent: Int32, node: Int16, speed: Int16
        var word: Bool
        var endT: Int, t: Int
        var score: Double
    }
    private struct Speed {
        var u: Double
        // intervalli di durata [lo...hi] e log-densità in ordine di tempo crescente (durata decrescente)
        var dit: Dur, dah: Dur, el: Dur, ch: Dur, wd: Dur
        var idleAt: Int
        var T: Int, base: Int      // lunghezza dell'anello e posizione nella memoria comune
    }
    private struct Dur { var lo: Int; var hi: Int; var lp: [Double] }

    private static let ringBits = 10
    private static let T = 1 << ringBits
    private static let recMask = (1 << 18) - 1
    private static let ninf = -1e30

    // albero
    private let nodeParent: [Int]
    private let nodeDah: [Bool]
    private let nodeText: [String?]
    private let nodePrior: [Double]
    private let nodeUnits: [Double]
    private let N: Int

    private var speeds: [Speed] = []
    let wpms: [Double]
    private let S: Int

    // storie: raddoppiate, così ogni finestra è contigua
    private let cum: UnsafeMutablePointer<Double>
    private let mk: UnsafeMutablePointer<Double>
    private let sp: UnsafeMutablePointer<Double>
    private let mkR: UnsafeMutablePointer<Int32>
    private let spR: UnsafeMutablePointer<Int32>
    private let en: UnsafeMutablePointer<Double>
    private let enR: UnsafeMutablePointer<Int32>
    private let enN: UnsafeMutablePointer<Int32>
    private let w1: UnsafeMutablePointer<Double>
    private let w2: UnsafeMutablePointer<Double>
    private let histSize: Int
    // ultimo istante in cui ogni riga aveva un percorso vivo
    private let mkLive: UnsafeMutablePointer<Int32>
    private let spLive: UnsafeMutablePointer<Int32>

    private var recs: [Rec]
    private var nextRec = 0
    private var idle = 0.0, idleRec: Int32 = -1, idleSpeed: Int
    private var hasIdleSpeed = false
    private(set) var t = 0
    private(set) var best = 0.0
    private var lastEmittedEnd = -1
    private(set) var wpm = 0.0
    /// Costo (nat) per far partire un carattere dal silenzio: è lo "squelch".
    var startCost = 7.0

    init(stepsPerSecond: Double, minWPM: Double = 6, maxWPM: Double = 52) {
        var parents = [0], dahs = [false], texts: [String?] = [nil], priors = [Self.ninf]
        for (txt, code) in Morse.table {
            var n = 0
            for c in code {
                let dah = c == "-"
                if let k = parents.indices.dropFirst().first(where: { parents[$0] == n && dahs[$0] == dah }) { n = k }
                else {
                    parents.append(n); dahs.append(dah); texts.append(nil); priors.append(Self.ninf)
                    n = parents.count - 1
                }
            }
            texts[n] = txt; priors[n] = Morse.logPrior(txt)
        }
        nodeParent = parents; nodeDah = dahs; nodeText = texts; nodePrior = priors
        N = parents.count
        var units = [0.0]
        for k in parents.indices.dropFirst() { units.append(units[parents[k]] + (dahs[k] ? 3 : 1)) }
        nodeUnits = units

        func dur(_ mean: Double, _ sig: Double, _ a: Double, _ b: Double, _ u: Double, extra: Double) -> Dur {
            // l'incertezza di campionamento/filtro pesa di più sugli elementi corti
            let s = (sig * sig + pow(1.3 / (mean * u), 2)).squareRoot()
            let lo = max(1, Int((a * u).rounded(.down))), hi = max(lo + 1, Int((b * u).rounded(.up)))
            let lp = (lo...hi).reversed().map { d -> Double in
                let z = log(Double(d) / (mean * u)) / s
                // code più pesanti della gaussiana: la manipolazione umana è irregolare
                return -0.5 * z * z / (1 + 0.08 * z * z) - log(Double(d) * s * 2.5066) + extra
            }
            return Dur(lo: lo, hi: hi, lp: lp)
        }
        var ws: [Double] = [], w = minWPM
        while w <= maxWPM * 1.01 { ws.append(w); w *= 1.11 }
        wpms = ws; S = ws.count
        for w in ws {
            let u = 1.2 / w * stepsPerSecond
            speeds.append(Speed(u: u,
                dit: dur(1.0, 0.20, 0.4, 2.0, u, extra: 0), dah: dur(3.0, 0.17, 1.8, 5.2, u, extra: 0),
                el: dur(1.0, 0.24, 0.3, 2.1, u, extra: log(0.70)),
                ch: dur(3.1, 0.24, 1.7, 6.0, u, extra: log(0.24)),
                wd: dur(7.0, 0.28, 4.0, 11, u, extra: log(0.06)),
                idleAt: Int(11 * u), T: 0, base: 0))
        }
        let T = Self.T
        precondition(speeds.allSatisfy { $0.wd.hi < T })
        var total = 0
        for s in speeds.indices {
            var n = 16; while n <= speeds[s].dah.hi + 1 { n *= 2 }
            speeds[s].T = n; speeds[s].base = total; total += N * 2 * n
        }
        histSize = total
        func alloc(_ n: Int, _ v: Double) -> UnsafeMutablePointer<Double> {
            let p = UnsafeMutablePointer<Double>.allocate(capacity: n); p.initialize(repeating: v, count: n); return p
        }
        func allocI(_ n: Int) -> UnsafeMutablePointer<Int32> {
            let p = UnsafeMutablePointer<Int32>.allocate(capacity: n); p.initialize(repeating: -1, count: n); return p
        }
        cum = alloc(2 * T, 0); mk = alloc(histSize, Self.ninf); sp = alloc(histSize, Self.ninf)
        mkR = allocI(histSize); spR = allocI(histSize)
        en = alloc(S * 2 * T, Self.ninf); enR = allocI(S * 2 * T); enN = allocI(S * 2 * T)
        mkLive = allocI(S * N); spLive = allocI(S * N)
        for k in 0..<S * N { mkLive[k] = -100_000; spLive[k] = -100_000 }
        w1 = alloc(T, 0); w2 = alloc(T, 0)
        recs = Array(repeating: Rec(parent: -1, node: -1, speed: 0, word: false, endT: -1, t: 0, score: 0), count: Self.recMask + 1)
        idleSpeed = S / 2
    }

    deinit {
        for p in [cum, mk, sp, en, w1, w2] { p.deallocate() }
        for p in [mkR, spR, enR, enN, mkLive, spLive] { p.deallocate() }
    }

    private func newRec(_ r: Rec) -> Int32 {
        let i = nextRec & Self.recMask
        recs[i] = r; nextRec += 1
        return Int32(i)
    }

    @inline(__always)
    private func argmax(_ a: UnsafePointer<Double>, _ b: UnsafePointer<Double>, _ n: Int) -> (Double, Int) {
        var m = SIMD4<Double>(repeating: Self.ninf)
        var i = 0
        let ra = UnsafeRawPointer(a), rb = UnsafeRawPointer(b)
        while i + 4 <= n {
            let v = ra.loadUnaligned(fromByteOffset: i * 8, as: SIMD4<Double>.self) + rb.loadUnaligned(fromByteOffset: i * 8, as: SIMD4<Double>.self)
            m = pointwiseMax(m, v); i += 4
        }
        var mm = m.max()
        while i < n { mm = max(mm, a[i] + b[i]); i += 1 }
        if mm < -1e29 { return (Self.ninf, 0) }
        for j in 0..<n where a[j] + b[j] == mm { return (mm, j) }
        return (mm, 0)
    }

    func step(_ llr: Double) {
        let T = Self.T, mask = T - 1
        let prev = cum[t & mask]
        t += 1
        let i = t & mask, hi = i + T
        let c = prev + llr
        cum[i] = c; cum[hi] = c
        let prune = best - 32
        var newBest = idle

        // fine carattere per ogni velocità, prima degli spostamenti di velocità
        struct Root { var score = -1e30; var from: Int32 = -1; var node: Int16 = -1; var endT = 0; var word = false; var s = 0 }
        var roots = [Root](repeating: Root(), count: S)
        var idleCand = Root()

        for s in 0..<S {
            let q = speeds[s]
            let base = q.base, T2 = 2 * q.T, si = t & (q.T - 1), sh = si + q.T
            let live = s * N
            func weights(_ d: Dur, _ w: UnsafeMutablePointer<Double>) -> (Int, Int) {
                let n = d.hi - d.lo + 1, off = sh - d.hi, co = hi - d.hi
                d.lp.withUnsafeBufferPointer { lp in for k in 0..<n { w[k] = c - cum[co + k] + lp[k] } }
                return (off, n)
            }
            let (o1, n1) = weights(q.dit, w1), (o2, n2) = weights(q.dah, w2)
            let oe = sh - q.el.hi, ne = q.el.hi - q.el.lo + 1
            var eBest = Self.ninf, eNode: Int32 = -1, eRec: Int32 = -1
            q.el.lp.withUnsafeBufferPointer { elp in
                for n in 1..<N {
                    let row = base + n * T2, par = nodeParent[n], prow = base + par * T2
                    let isDah = nodeDah[n]
                    var v = Self.ninf
                    if t - Int(spLive[live + par]) <= (isDah ? q.dah.hi : q.dit.hi) {
                        let o = prow + (isDah ? o2 : o1)
                        let (x, k) = argmax(sp + o, isDah ? w2 : w1, isDah ? n2 : n1)
                        if x >= prune {
                            v = x
                            let r = spR[o + k]
                            mkR[row + si] = r; mkR[row + sh] = r
                            mkLive[live + n] = Int32(t)
                            if v > newBest { newBest = v }
                            let e = v + nodePrior[n]
                            if e > eBest { eBest = e; eNode = Int32(n); eRec = r }
                        }
                    }
                    mk[row + si] = v; mk[row + sh] = v
                    var v2 = Self.ninf
                    if t - Int(mkLive[live + n]) <= q.el.hi {
                        let (x, k) = argmax(mk + row + oe, elp.baseAddress!, ne)
                        if x >= prune {
                            v2 = x
                            let r = mkR[row + oe + k]
                            spR[row + si] = r; spR[row + sh] = r
                            spLive[live + n] = Int32(t)
                            if v2 > newBest { newBest = v2 }
                        }
                    }
                    sp[row + si] = v2; sp[row + sh] = v2
                }
            }
            let eb = s * 2 * T
            for x in [i, hi] { en[eb + x] = eBest; enN[eb + x] = eNode; enR[eb + x] = eRec }

            for (d, word) in [(q.ch, false), (q.wd, true)] {
                let off = eb + hi - d.hi
                let (v, k) = d.lp.withUnsafeBufferPointer { argmax(en + off, $0.baseAddress!, d.hi - d.lo + 1) }
                if v > roots[s].score, v > prune {
                    roots[s] = Root(score: v, from: enR[off + k], node: Int16(enN[off + k]), endT: t - d.hi + k, word: word, s: s)
                }
            }
            let j = eb + hi - q.idleAt
            let iv = en[j] - 4.0
            if iv > idleCand.score { idleCand = Root(score: iv, from: enR[j], node: Int16(enN[j]), endT: t - q.idleAt, word: true, s: s) }
        }

        if idleCand.score > idle {
            idle = idleCand.score; idleSpeed = idleCand.s; hasIdleSpeed = true
            idleRec = newRec(Rec(parent: idleCand.from, node: idleCand.node, speed: Int16(idleCand.s), word: true, endT: idleCand.endT, t: t, score: idle))
        } else if idleRec >= 0, t - recs[Int(idleRec)].t > 5000 {
            // silenzio lungo: accorcia la catena prima che l'anello la sovrascriva
            var r = recs[Int(idleRec)]; r.parent = -1; r.node = -1; r.t = t; idleRec = newRec(r)
        }

        for s in 0..<S {
            var r = roots[s]
            for (ds, cost) in [(1, 2.3), (2, 4.5)] {
                if s - ds >= 0, roots[s - ds].score - cost > r.score { r = roots[s - ds]; r.score -= cost }
                if s + ds < S, roots[s + ds].score - cost > r.score { r = roots[s + ds]; r.score -= cost }
            }
            let jump = hasIdleSpeed ? min(3.0, 0.5 * Double(abs(s - idleSpeed))) : 2.0
            let fromIdle = idle - startCost - jump
            var score = r.score, rec: Int32 = -1
            if fromIdle > r.score {
                score = fromIdle; rec = idleRec
            } else if r.score > prune {
                rec = newRec(Rec(parent: r.from, node: r.node, speed: Int16(r.s), word: r.word, endT: r.endT, t: t, score: r.score))
            }
            let q = (base: speeds[s].base, T: speeds[s].T), si = t & (q.T - 1)
            if score < prune { score = Self.ninf } else { spLive[s * N] = Int32(t) }
            for x in [si, si + q.T] { sp[q.base + x] = score; spR[q.base + x] = rec }
            if score > newBest { newBest = score }
        }
        best = newBest
    }

    private func bestRec() -> Int32 {
        var b = idle, r = idleRec
        for s in 0..<S { for n in 0..<N {
            let k = speeds[s].base + n * 2 * speeds[s].T + (t & (speeds[s].T - 1))
            if sp[k] > b { b = sp[k]; r = spR[k] }
            if mk[k] > b { b = mk[k]; r = mkR[k] }
        } }
        return r
    }

    /// Restituisce i caratteri ormai stabili e l'anteprima di quelli ancora in discussione.
    func poll() -> (final: [Decoded], tentative: [Decoded]) {
        var out: [Decoded] = [], tent: [Decoded] = []
        var r = bestRec(), guardN = 0
        while r >= 0, guardN < 400 {
            let x = recs[Int(r)]
            if x.endT <= lastEmittedEnd || x.node < 0 { break }
            let u = speeds[Int(x.speed)].u
            let ev = x.parent >= 0 ? x.score - recs[Int(x.parent)].score : x.score
            let d = Decoded(text: nodeText[Int(x.node)] ?? "", space: x.word, endStep: x.endT, wpm: wpms[Int(x.speed)], evidence: ev / nodeUnits[Int(x.node)])
            if Double(t - x.endT) > max(12 * u, 100) { out.append(d) } else { tent.append(d) }
            r = x.parent; guardN += 1
        }
        out.reverse(); tent.reverse()
        if let l = out.last {
            lastEmittedEnd = l.endStep
            // media robusta della velocità sugli ultimi caratteri
            for d in out { wpm = wpm == 0 || abs(log(d.wpm / wpm)) > 0.35 ? d.wpm : wpm + 0.25 * (d.wpm - wpm) }
        }
        return (out, tent)
    }
}
