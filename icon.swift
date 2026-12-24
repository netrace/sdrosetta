import AppKit
// Genera l'icona: swift icon.swift <cartella.iconset>
for (n, s) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let k = CGFloat(s) / 1024
    let box = NSBezierPath(roundedRect: NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k), xRadius: 185 * k, yRadius: 185 * k)
    NSGradient(starting: NSColor(red: 0.05, green: 0.12, blue: 0.3, alpha: 1), ending: NSColor(red: 0.03, green: 0.04, blue: 0.1, alpha: 1))!.draw(in: box, angle: -90)
    // C = -.-.   W = .--
    for (y, code) in [(590.0, "-.-."), (330.0, ".--")] {
        let w = code.map { $0 == "-" ? 180.0 : 60.0 }.reduce(0, +) + Double(code.count - 1) * 50
        var x = 512 - w / 2
        (y > 500 ? NSColor.white : NSColor(red: 0.35, green: 0.9, blue: 0.5, alpha: 1)).setFill()
        for c in code {
            let e = c == "-" ? 180.0 : 60.0
            NSBezierPath(roundedRect: NSRect(x: CGFloat(x) * k, y: CGFloat(y) * k, width: CGFloat(e) * k, height: 100 * k), xRadius: 30 * k, yRadius: 30 * k).fill()
            x += e + 50
        }
    }
    NSGraphicsContext.current!.flushGraphics()
    try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/icon_\(n).png"))
}
