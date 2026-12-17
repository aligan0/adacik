// Usage: swift Tools/make_icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.1
    let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
    NSGradient(colors: [NSColor(red: 0.07, green: 0.09, blue: 0.13, alpha: 1),
                        NSColor(red: 0.16, green: 0.19, blue: 0.27, alpha: 1)])!.draw(in: path, angle: 90)
    // Island: a black capsule near the top, drawn only with plain paths (no system symbols).
    let island = NSRect(x: body.minX + body.width * 0.17, y: body.minY + body.height * 0.52,
                        width: body.width * 0.66, height: body.height * 0.22)
    NSColor.black.setFill()
    NSBezierPath(roundedRect: island, xRadius: island.height / 2, yRadius: island.height / 2).fill()
    // Artwork square on the left of the island.
    let art = NSRect(x: island.minX + island.height * 0.22, y: island.minY + island.height * 0.22,
                     width: island.height * 0.56, height: island.height * 0.56)
    NSGradient(colors: [NSColor(red: 1.0, green: 0.55, blue: 0.25, alpha: 1),
                        NSColor(red: 0.93, green: 0.27, blue: 0.48, alpha: 1)])!
        .draw(in: NSBezierPath(roundedRect: art, xRadius: art.width * 0.25, yRadius: art.width * 0.25), angle: 45)
    // Equalizer bars on the right of the island.
    let bars: [CGFloat] = [0.45, 0.8, 0.6, 0.95]
    let barW = island.height * 0.11, gap = island.height * 0.09
    var x = island.maxX - island.height * 0.3 - CGFloat(bars.count) * barW - CGFloat(bars.count - 1) * gap
    NSColor(red: 0.35, green: 0.85, blue: 0.95, alpha: 1).setFill()
    for b in bars {
        let h = island.height * 0.56 * b
        let r = NSRect(x: x, y: island.midY - h / 2, width: barW, height: h)
        NSBezierPath(roundedRect: r, xRadius: barW / 2, yRadius: barW / 2).fill()
        x += barW + gap
    }
    // Soft "sea" line under the island.
    let sea = NSRect(x: body.minX + body.width * 0.24, y: body.minY + body.height * 0.3,
                     width: body.width * 0.52, height: body.height * 0.06)
    NSColor.white.withAlphaComponent(0.16).setFill()
    NSBezierPath(roundedRect: sea, xRadius: sea.height / 2, yRadius: sea.height / 2).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
