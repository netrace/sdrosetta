import AppKit
// Makes the icons of both programs from icon.png, the picture chosen by IU2VTP: swift icon.swift FOLDER.iconset | FILE.ico
// The picture's own edge is ragged and not quite opaque: it is cut again here, a little inside. Small sizes come closer to the stone, or its signs are lost.
let to = CommandLine.arguments[1], picture = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("icon.png")))!
let whole = NSRect(x: 48, y: 46, width: 1150, height: 1150), near = NSRect(x: 176, y: 130, width: 880, height: 880)      // in the picture, from the bottom left
/// `margin`: empty space around, as a share of the side. macOS wants it, Windows does not.
func png(_ s: Int, margin: CGFloat) -> Data {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current!.imageInterpolation = .high
    let d = (CGFloat(s) * margin).rounded(), box = NSRect(x: d, y: d, width: CGFloat(s) - 2 * d, height: CGFloat(s) - 2 * d)
    NSBezierPath(roundedRect: box, xRadius: box.width * 0.25, yRadius: box.width * 0.25).addClip()
    NSColor(red: 0.04, green: 0.07, blue: 0.17, alpha: 1).setFill(); box.fill()
    picture.draw(in: box, from: s <= 48 ? near : whole, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    NSGraphicsContext.current!.flushGraphics(); return r.representation(using: .png, properties: [:])!
}
if to.hasSuffix(".ico") {
    let all = [16, 24, 32, 48, 64, 256].map { ($0, png($0, margin: 0)) }; var o = Data(), at = 6 + 16 * all.count
    func put(_ v: Int, _ bytes: Int) { for k in 0..<bytes { o.append(UInt8(v >> (8 * k) & 255)) } }
    put(0, 2); put(1, 2); put(all.count, 2)
    for (s, d) in all { put(s & 255, 1); put(s & 255, 1); put(0, 2); put(1, 2); put(32, 2); put(d.count, 4); put(at, 4); at += d.count }
    for (_, d) in all { o.append(d) }
    try! o.write(to: URL(fileURLWithPath: to))
} else {
    for s in [16, 32, 128, 256, 512] { for k in [1, 2] { try! png(s * k, margin: 0.0977).write(to: URL(fileURLWithPath: to + "/icon_\(s)x\(s)\(k == 2 ? "@2x" : "").png")) } }
}
