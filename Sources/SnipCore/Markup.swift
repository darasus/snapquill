import AppKit

public struct Mark {
    public enum Tool: String, CaseIterable {
        case arrow = "Arrow", box = "Rectangle", pen = "Pen", redact = "Redact", text = "Text", crop = "Crop"
    }
    public let tool: Tool
    public var points: [CGPoint]
    public let color: NSColor
    public let width: CGFloat
    public var text: String

    public init(_ tool: Tool, points: [CGPoint], color: NSColor, width: CGFloat, text: String = "") {
        self.tool = tool
        self.points = points
        self.color = color
        self.width = width
        self.text = text
    }

    public var rect: CGRect {
        guard let a = points.first, let b = points.last else { return .zero }
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y).standardized
    }

    public var isValid: Bool {
        guard let a = points.first, let b = points.last else { return false }
        switch tool {
        case .text: return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .arrow: return hypot(a.x - b.x, a.y - b.y) > width
        case .pen: return points.count > 1
        default: return rect.width >= 2 && rect.height >= 2
        }
    }

    /// Coordinates are source pixels, with the origin at top left.
    public func draw(in context: CGContext) {
        guard let a = points.first, let b = points.last else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineWidth(width)
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        switch tool {
        case .box:
            context.stroke(rect)
        case .pen:
            context.addLines(between: points)
            context.strokePath()
        case .arrow:
            let angle = atan2(b.y - a.y, b.x - a.x)
            let length = min(width * 5, hypot(b.x - a.x, b.y - a.y) * 0.6)
            func back(_ offset: CGFloat, _ scale: CGFloat = 1) -> CGPoint {
                CGPoint(x: b.x - length * scale * cos(angle + offset),
                        y: b.y - length * scale * sin(angle + offset))
            }
            context.addLines(between: [a, back(0, 0.7)])
            context.strokePath()
            context.addLines(between: [b, back(0.42), back(0, 0.7), back(-0.42)])
            context.closePath()
            context.fillPath()
        case .redact:
            context.setFillColor(NSColor.black.cgColor)
            context.fill(rect.integral)
        case .text:
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            (text as NSString).draw(at: a, withAttributes: [
                .foregroundColor: color, .font: NSFont.systemFont(ofSize: width * 6, weight: .bold),
            ])
            NSGraphicsContext.restoreGraphicsState()
        case .crop:
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(width / 2)
            context.setLineDash(phase: 0, lengths: [width * 2, width])
            context.stroke(rect)
        }
    }
}

public struct MarkupDocument {
    public let source: CGImage
    public private(set) var marks: [Mark] = []
    public private(set) var redoStack: [Mark] = []
    public init(_ image: CGImage) { source = image }

    public var bounds: CGRect {
        marks.filter { $0.tool == .crop }.reduce(
            CGRect(x: 0, y: 0, width: source.width, height: source.height)
        ) { $0.intersection($1.rect.integral) }
    }

    public mutating func add(_ mark: Mark) {
        guard mark.isValid else { return }
        if mark.tool == .crop && bounds.intersection(mark.rect.integral).isEmpty { return }
        marks.append(mark)
        redoStack.removeAll()
    }
    public mutating func undo() {
        if let mark = marks.popLast() { redoStack.append(mark) }
    }
    public mutating func redo() {
        if let mark = redoStack.popLast() { marks.append(mark) }
    }

    public func draw(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: bounds)
        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(source.height))
        context.scaleBy(x: 1, y: -1)
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        context.restoreGState()
        for mark in marks where mark.tool != .crop { mark.draw(in: context) }
    }

    public func render() -> CGImage? {
        let region = bounds
        guard let context = CGContext(
            data: nil, width: Int(region.width), height: Int(region.height),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.translateBy(x: -region.minX, y: region.maxY)
        context.scaleBy(x: 1, y: -1)
        draw(in: context)
        return context.makeImage()
    }
}
