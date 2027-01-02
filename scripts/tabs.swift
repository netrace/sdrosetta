// Do the settings pictures of a `--tour` show the tab in their name? swift scripts/tabs.swift FOLDER… (#13)
// The six pictures differ only in the chosen tab: in each, the columns of the tab bar that differ most from the
// same columns in the other five are its chosen tab. Going from general to spots they must move from left to right,
// each to a new place, and none may be missing. Prints one line per folder and ends with 1 if one is wrong.
import AppKit

let names = ["general", "station", "rig", "listen", "clips", "spots"]
var bad = false
for dir in CommandLine.arguments.dropFirst() {
    var bars: [[[Double]]] = []     // picture, column, colour of the tab bar
    var missing: [String] = []
    for n in names {
        guard let d = FileManager.default.contents(atPath: dir + "/set-" + n + ".png"), let r = NSBitmapImageRep(data: d) else { missing.append(n); continue }
        let k = Double(r.pixelsWide) / 540, rows = Int(3 * k)..<Int(20 * k)       // the bar is the top 22 points of the picture
        var cols: [[Double]] = []
        for x in 0..<r.pixelsWide {
            var c = [0.0, 0, 0]
            for y in rows { if let p = r.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) { c[0] += p.redComponent; c[1] += p.greenComponent; c[2] += p.blueComponent } }
            cols.append(c.map { $0 / Double(rows.count) })
        }
        bars.append(cols)
    }
    guard missing.isEmpty else { print("\(dir): missing set-\(missing.joined(separator: ", set-"))"); bad = true; continue }
    guard Set(bars.map(\.count)).count == 1 else { print("\(dir): pictures of different widths"); bad = true; continue }
    // for each picture, the middle of the columns that differ from the median of the same column in all six
    var at: [Int] = []
    for i in bars.indices {
        var w: [Double] = []
        for x in bars[i].indices {
            var d = 0.0
            for ch in 0..<3 { let v = bars.map { $0[x][ch] }.sorted(); d += abs(bars[i][x][ch] - (v[2] + v[3]) / 2) }
            w.append(d)
        }
        let top = w.max() ?? 0, on = w.indices.filter { top > 0.05 && w[$0] > top / 2 }
        at.append(on.isEmpty ? -1 : (on.first! + on.last!) / 2)
    }
    let ok = !at.contains(-1) && zip(at, at.dropFirst()).allSatisfy { $0.0 + 10 < $0.1 }
    print("\(dir): \(ok ? "each tab its own" : "WRONG") — middle of the chosen tab: " + zip(names, at).map { "\($0.0) \($0.1)" }.joined(separator: ", "))
    if !ok { bad = true }
}
exit(bad ? 1 : 0)
