// Renders the app icon to icon/AppIcon.icns. Run: swift icon/make_icon.swift
// Same motif as the menu bar icon (spark + two usage bars), on a dark tile.
import AppKit

func render(_ px: Int) -> Data {
    let s = CGFloat(px) / 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: s, y: s)

    // Tile (Apple macOS grid: 824pt square, 100pt margin) with soft drop shadow
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    NSColor.black.set(); tilePath.fill()
    ctx.restoreGState()
    tilePath.addClip()
    NSGradient(colors: [NSColor(srgbRed: 0.20, green: 0.22, blue: 0.30, alpha: 1),
                        NSColor(srgbRed: 0.07, green: 0.08, blue: 0.12, alpha: 1)])!.draw(in: tile, angle: -90)

    // Spark
    NSColor(white: 0.97, alpha: 1).set()
    let c = CGPoint(x: 392, y: 512)
    let lengths: [CGFloat] = [7.0, 5.4, 6.5, 4.9, 6.8, 5.7, 6.1, 5.0, 7.1, 5.2, 6.3, 5.6].map { $0 * 25 }
    for (i, len) in lengths.enumerated() {
        let a = CGFloat(i) / CGFloat(lengths.count) * 2 * .pi + 0.13
        let dir = CGPoint(x: cos(a), y: sin(a)), perp = CGPoint(x: -dir.y, y: dir.x)
        let baseW: CGFloat = 26, tipW: CGFloat = 11, r0: CGFloat = 26
        let p = NSBezierPath()
        p.move(to: CGPoint(x: c.x + dir.x * r0 + perp.x * baseW, y: c.y + dir.y * r0 + perp.y * baseW))
        p.line(to: CGPoint(x: c.x + dir.x * len + perp.x * tipW, y: c.y + dir.y * len + perp.y * tipW))
        p.appendArc(withCenter: CGPoint(x: c.x + dir.x * len, y: c.y + dir.y * len), radius: tipW,
                    startAngle: (a + .pi / 2) * 180 / .pi, endAngle: (a - .pi / 2) * 180 / .pi, clockwise: true)
        p.line(to: CGPoint(x: c.x + dir.x * r0 - perp.x * baseW, y: c.y + dir.y * r0 - perp.y * baseW))
        p.close(); p.fill()
    }
    NSBezierPath(ovalIn: NSRect(x: c.x - 40, y: c.y - 40, width: 80, height: 80)).fill()

    // Two usage bars: 5h (green, ~60%), 7d (amber, ~35%)
    let bars: [(CGFloat, NSColor)] = [(0.62, NSColor(srgbRed: 0.30, green: 0.85, blue: 0.45, alpha: 1)),
                                      (0.36, NSColor(srgbRed: 1.00, green: 0.72, blue: 0.20, alpha: 1))]
    for (i, (pct, col)) in bars.enumerated() {
        let r = NSRect(x: 626 + CGFloat(i) * 116, y: 316, width: 80, height: 392)
        let outline = NSBezierPath(roundedRect: r.insetBy(dx: 9, dy: 9), xRadius: 34, yRadius: 34)
        outline.lineWidth = 18
        NSColor(white: 0.97, alpha: 1).set(); outline.stroke()
        let inner = r.insetBy(dx: 30, dy: 30)
        col.set()
        NSBezierPath(roundedRect: NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: inner.height * pct),
                     xRadius: 12, yRadius: 12).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! render(1024).write(to: dir.appendingPathComponent("AppIcon-1024.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", dir.appendingPathComponent("AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
print("Wrote icon/AppIcon.icns")
