import AppKit

// One vector drawing for all macOS icon sizes.
func icon(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = ctx
    let scale = CGFloat(pixels) / 1024
    ctx.cgContext.scaleBy(x: scale, y: scale)
    let tile = NSBezierPath(roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840),
                            xRadius: 202, yRadius: 202)
    let sky = NSColor(srgbRed: 0.19, green: 0.76, blue: 1, alpha: 1)
    let blue = NSColor(srgbRed: 0.24, green: 0.32, blue: 0.98, alpha: 1)
    let violet = NSColor(srgbRed: 0.44, green: 0.14, blue: 0.87, alpha: 1)
    NSGradient(colors: [sky, blue, violet])!.draw(in: tile, angle: -55)
    NSColor.white.withAlphaComponent(0.35).setStroke()
    tile.lineWidth = 6
    tile.stroke()

    // Corner brackets and a diagonal feather.
    NSColor.white.set()
    for _ in 0..<4 {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 238, y: 365))
        path.line(to: NSPoint(x: 238, y: 306))
        path.curve(to: NSPoint(x: 306, y: 238), controlPoint1: NSPoint(x: 238, y: 268),
                   controlPoint2: NSPoint(x: 268, y: 238))
        path.line(to: NSPoint(x: 365, y: 238))
        path.lineWidth = 54
        path.lineCapStyle = .round
        path.stroke()
        ctx.cgContext.translateBy(x: 1024, y: 0)
        ctx.cgContext.rotate(by: .pi / 2)
    }
    let quill = NSBezierPath()
    quill.move(to: NSPoint(x: 311, y: 312))
    quill.curve(to: NSPoint(x: 717, y: 718), controlPoint1: NSPoint(x: 438, y: 466),
                controlPoint2: NSPoint(x: 343, y: 714))
    quill.curve(to: NSPoint(x: 660, y: 526), controlPoint1: NSPoint(x: 716, y: 654),
                controlPoint2: NSPoint(x: 699, y: 573))
    quill.line(to: NSPoint(x: 568, y: 510))
    quill.line(to: NSPoint(x: 630, y: 492))
    quill.curve(to: NSPoint(x: 455, y: 404), controlPoint1: NSPoint(x: 586, y: 439),
                controlPoint2: NSPoint(x: 517, y: 425))
    quill.curve(to: NSPoint(x: 611, y: 613), controlPoint1: NSPoint(x: 494, y: 480),
                controlPoint2: NSPoint(x: 551, y: 559))
    quill.curve(to: NSPoint(x: 344, y: 303), controlPoint1: NSPoint(x: 460, y: 502),
                controlPoint2: NSPoint(x: 422, y: 367))
    quill.curve(to: NSPoint(x: 311, y: 312), controlPoint1: NSPoint(x: 328, y: 290),
                controlPoint2: NSPoint(x: 304, y: 298))
    quill.fill()
    NSGraphicsContext.current = nil
    return bitmap.representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for multiplier in [1, 2] {
        let suffix = multiplier == 1 ? "" : "@2x"
        try icon(size * multiplier).write(to: folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
