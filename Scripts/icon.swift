import AppKit

// The frame and pointer share one 1024-unit drawing, including the menu bar template.
private func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

private func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: nil)!
}

private func linear(_ ctx: CGContext, _ path: CGPath, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip(using: .evenOdd)
    ctx.drawLinearGradient(gradient(colors), start: from, end: to,
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

private func stroke(_ ctx: CGContext, _ path: CGPath, _ ink: CGColor, width: CGFloat) {
    ctx.addPath(path)
    ctx.setLineWidth(width)
    ctx.setStrokeColor(ink)
    ctx.strokePath()
}

// Continuous corners ease into the flat sides of the macOS tile.
private func tile(inset: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let half = 412 - inset
    path.move(to: CGPoint(x: 512, y: 512 - half))
    for i in 0..<4 {
        let quadrant = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: CGFloat(i) * .pi / 2).scaledBy(x: half, y: half)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(quadrant) }
        path.addCurve(to: p(0.876, -0.876), control1: p(0.57, -1), control2: p(0.752, -1))
        path.addCurve(to: p(1, 0), control1: p(1, -0.752), control2: p(1, -0.57))
    }
    path.closeSubpath()
    return path
}

private func pointer() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 490, y: 455))
    p.addLine(to: CGPoint(x: 797, y: 564))
    p.addCurve(to: CGPoint(x: 799, y: 611), control1: CGPoint(x: 822, y: 573), control2: CGPoint(x: 823, y: 601))
    p.addLine(to: CGPoint(x: 700, y: 650))
    p.addLine(to: CGPoint(x: 802, y: 752))
    p.addQuadCurve(to: CGPoint(x: 802, y: 782), control: CGPoint(x: 817, y: 767))
    p.addLine(to: CGPoint(x: 782, y: 802))
    p.addQuadCurve(to: CGPoint(x: 752, y: 802), control: CGPoint(x: 767, y: 817))
    p.addLine(to: CGPoint(x: 650, y: 700))
    p.addLine(to: CGPoint(x: 611, y: 799))
    p.addCurve(to: CGPoint(x: 564, y: 797), control1: CGPoint(x: 601, y: 823), control2: CGPoint(x: 573, y: 822))
    p.addLine(to: CGPoint(x: 455, y: 490))
    p.addCurve(to: CGPoint(x: 490, y: 455), control1: CGPoint(x: 446, y: 465), control2: CGPoint(x: 465, y: 446))
    p.closeSubpath()
    return p
}

private func frame(small: Bool) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 712, y: small ? 408 : 428))
    p.addLine(to: CGPoint(x: 712, y: 374))
    p.addArc(tangent1End: CGPoint(x: 712, y: 263), tangent2End: CGPoint(x: 601, y: 263), radius: 111)
    p.addLine(to: CGPoint(x: 374, y: 263))
    p.addArc(tangent1End: CGPoint(x: 263, y: 263), tangent2End: CGPoint(x: 263, y: 374), radius: 111)
    p.addLine(to: CGPoint(x: 263, y: 601))
    p.addArc(tangent1End: CGPoint(x: 263, y: 712), tangent2End: CGPoint(x: 374, y: 712), radius: 111)
    p.addLine(to: CGPoint(x: small ? 408 : 428, y: 712))
    return p.copy(strokingWithWidth: small ? 118 : 105, lineCap: .round, lineJoin: .round, miterLimit: 1)
}

private func drawTile(_ ctx: CGContext, detail: Bool) {
    let base = tile(inset: 0)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -15), blur: 20, color: color(0x000000, 0.32))
    ctx.addPath(base)
    ctx.setFillColor(color(0x05050a))
    ctx.fillPath()
    ctx.restoreGState()
    linear(ctx, base, [color(0x54525e), color(0x25242e), color(0x101017), color(0x09090f)],
           from: CGPoint(x: 385, y: 80), to: CGPoint(x: 690, y: 934))
    if detail {
        stroke(ctx, base, color(0x070710, 0.7), width: 3)
        linear(ctx, tile(inset: 3), [color(0xffffff, 0.42), color(0x9995ab, 0.14), color(0x000000, 0.18)],
               from: CGPoint(x: 470, y: 99), to: CGPoint(x: 510, y: 910))
        linear(ctx, tile(inset: 8), [color(0x3e3d47), color(0x1c1c24), color(0x0d0e14)],
               from: CGPoint(x: 412, y: 100), to: CGPoint(x: 660, y: 880))
        stroke(ctx, tile(inset: 10), color(0xffffff, 0.07), width: 2)
    }
}

// Light catches the upper edge of each shape, with a soft shade on the underside.
private func bevel(_ ctx: CGContext, _ path: CGPath, _ shade: CGColor) {
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.addPath(path)
    ctx.clip(using: .evenOdd)
    for (offset, ink) in [(CGFloat(-3.5), color(0xffffff, 0.5)), (3.5, shade)] {
        ctx.setShadow(offset: CGSize(width: 0, height: offset), blur: 6, color: ink)
        ctx.setFillColor(color(0))
        ctx.addRect(CGRect(x: 0, y: 0, width: 1024, height: 1024))
        ctx.addPath(path)
        ctx.fillPath(using: .evenOdd)
    }
}

private func drawMark(_ ctx: CGContext, small: Bool, template: Bool) {
    let ring = frame(small: small)
    let arrow = pointer()
    if template {
        ctx.setFillColor(color(0))
        ctx.addPath(ring)
        ctx.addPath(arrow)
        ctx.fillPath()
        return
    }

    ctx.saveGState()
    ctx.addPath(tile(inset: 10))
    ctx.clip()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 50, color: color(0xff3d64, 0.38))
    ctx.addPath(ring)
    ctx.setFillColor(color(0xf92359))
    ctx.fillPath()
    ctx.restoreGState()
    linear(ctx, ring, [color(0x962dff), color(0xfa268c), color(0xff4645), color(0xff8a30), color(0xffda73)],
           from: CGPoint(x: 245, y: 743), to: CGPoint(x: 719, y: 232))
    if !small {
        bevel(ctx, ring, color(0x71002e, 0.4))
        stroke(ctx, ring, color(0xffffff, 0.21), width: 2)
    }
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 22, color: color(0x000000, 0.72))
    ctx.addPath(arrow)
    ctx.setFillColor(color(0x9593a6))
    ctx.fillPath()
    ctx.restoreGState()
    linear(ctx, arrow, [color(0xffffff), color(0xfdfbff), color(0xdad7e7), color(0xf4f5ff)],
           from: CGPoint(x: 632, y: 474), to: CGPoint(x: 680, y: 821))
    if !small {
        bevel(ctx, arrow, color(0x524061, 0.4))
        stroke(ctx, arrow, color(0xffffff, 0.55), width: 2)
    }
}

private func icon(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
    let scale = CGFloat(pixels) / 1024
    ctx.translateBy(x: 0, y: CGFloat(pixels))
    ctx.scaleBy(x: scale, y: -scale)
    drawTile(ctx, detail: pixels >= 64)
    drawMark(ctx, small: pixels < 64, template: false)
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

// Keep the status item vector-based at any display scale. AppKit applies the menu bar tint.
private func menuTemplate(at url: URL) throws {
    var bounds = CGRect(x: 0, y: 0, width: 18, height: 18)
    guard let ctx = CGContext(url as CFURL, mediaBox: &bounds, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    ctx.beginPDFPage(nil)
    ctx.translateBy(x: 9, y: 9)
    ctx.scaleBy(x: 16 / 620, y: -16 / 620)
    ctx.translateBy(x: -512, y: -512)
    drawMark(ctx, small: true, template: true)
    ctx.endPDFPage()
    ctx.closePDF()
}

if CommandLine.arguments.count > 2 {
    try menuTemplate(at: URL(fileURLWithPath: CommandLine.arguments[2]))
}
