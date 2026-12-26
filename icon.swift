import AppKit
// Generates the icon: swift icon.swift <folder.iconset>. A broken stele: the waterfall at the top, then Morse, the text at the bottom.
for (n, s) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let k = CGFloat(s) / 1024
    func bar(_ x: Double, _ y: Double, _ w: Double, _ h: Double) { NSBezierPath(roundedRect: NSRect(x: x * k, y: y * k, width: w * k, height: h * k), xRadius: min(w, h) / 2.6 * k, yRadius: min(w, h) / 2.6 * k).fill() }
    let box = NSBezierPath(roundedRect: NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k), xRadius: 185 * k, yRadius: 185 * k)
    NSGradient(starting: NSColor(red: 0.07, green: 0.20, blue: 0.40, alpha: 1), ending: NSColor(red: 0.03, green: 0.05, blue: 0.13, alpha: 1))!.draw(in: box, angle: -90)
    let stone = NSBezierPath(), pts: [(Double, Double)] = [(262, 190), (742, 190), (776, 300), (768, 640), (716, 770), (596, 838), (430, 812), (330, 858), (258, 742), (246, 420)]
    stone.move(to: NSPoint(x: pts[0].0 * k, y: pts[0].1 * k)); for p in pts.dropFirst() { stone.line(to: NSPoint(x: p.0 * k, y: p.1 * k)) }; stone.close()
    stone.lineJoinStyle = .round; stone.lineWidth = 26 * k
    let rock = NSColor(red: 0.62, green: 0.67, blue: 0.73, alpha: 1); rock.setStroke(); rock.setFill(); stone.stroke(); stone.fill()
    NSGradient(starting: NSColor(red: 0.52, green: 0.57, blue: 0.63, alpha: 1), ending: NSColor(red: 0.30, green: 0.34, blue: 0.41, alpha: 1))!.draw(in: stone, angle: -70)
    // waterfall: jumping tones
    NSColor(red: 0.32, green: 1, blue: 0.66, alpha: 1).setFill()
    for (row, t) in [[1, 4], [0, 5], [2, 4], [1, 6]].enumerated() { for v in t { bar(330 + Double(v) * 56, 722 - Double(row) * 46, 48, 36) } }
    // Morse: SDR on two rows
    NSColor(red: 1, green: 0.75, blue: 0.30, alpha: 1).setFill()
    var x = 318.0; for c in "... -.. .-." { if c == " " { x += 20; continue }; let w = c == "-" ? 62.0 : 26; bar(x, 468, w, 36); x += w + 11 }
    // text
    NSColor.white.setFill()
    for (row, w) in [[118, 60, 150], [70, 170, 84], [140, 96]].enumerated() { var x = 318.0; for v in w { bar(x, 384 - Double(row) * 66, Double(v), 32); x += Double(v) + 26 } }
    NSGraphicsContext.current!.flushGraphics()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/icon_\(n).png"))
}
