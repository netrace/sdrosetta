import AppKit
// Genera l'icona: swift icon-modi.swift <cartella.iconset>
for (n, s) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let k = CGFloat(s) / 1024
    let box = NSBezierPath(roundedRect: NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k), xRadius: 185 * k, yRadius: 185 * k)
    NSGradient(starting: NSColor(red: 0.05, green: 0.12, blue: 0.3, alpha: 1), ending: NSColor(red: 0.03, green: 0.04, blue: 0.1, alpha: 1))!.draw(in: box, angle: -90)
    // tre tracce di cascata diverse, una riconosciuta
    let tracks: [(Double, [Int], NSColor)] = [
        (250, [0, 1, 0, 0, 1, 1, 0, 1], .white), (470, [2, 0, 3, 1, 0, 2, 3, 1], NSColor(red: 0.35, green: 0.9, blue: 0.5, alpha: 1)), (760, [0, 0, 0, 0, 0, 0, 0, 0], NSColor(red: 1, green: 0.7, blue: 0.25, alpha: 1))]
    for (x0, seq, col) in tracks { col.setFill()
        for (i, t) in seq.enumerated() { NSBezierPath(roundedRect: NSRect(x: CGFloat(x0 + Double(t) * 52) * k, y: CGFloat(210 + i * 77) * k, width: 44 * k, height: 62 * k), xRadius: 12 * k, yRadius: 12 * k).fill() }
    }
    NSGraphicsContext.current!.flushGraphics()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/icon_\(n).png"))
}
