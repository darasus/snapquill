import AppKit

public struct Mark: Identifiable {
    public enum Tool: String, CaseIterable {
        case select = "Select", box = "Rectangle", fill = "Filled Rectangle", ellipse = "Ellipse"
        case line = "Line", arrow = "Arrow", text = "Text", pixelate = "Pixelate", blur = "Blur"
        case redact = "Redact", spotlight = "Spotlight", counter = "Counter", pen = "Pen"
        case highlight = "Highlighter", crop = "Crop", image = "Image"
    }

    public enum Head: String, CaseIterable {
        case solid = "Solid", open = "Open", double = "Double", curved = "Curved"
    }

    public let id = UUID()
    public var tool: Tool
    public var points: [CGPoint]
    public var color: NSColor
    public var width: CGFloat
    public var text: String
    public var head: Head = .solid
    public var dashed = false
    public var image: CGImage?

    public init(_ tool: Tool, points: [CGPoint], color: NSColor, width: CGFloat, text: String = "") {
        self.tool = tool
        self.points = points
        self.color = color
        self.width = width
        self.text = text
    }

    public enum Typeface: String, CaseIterable, Codable {
        case bold = "Bold", plain = "Regular", mono = "Monospaced", italic = "Italic", heavy = "Black"
    }
    public var typeface: Typeface = .bold
    public var font: NSFont {
        let size = width * 6
        if tool == .counter { return .systemFont(ofSize: width*4.5, weight: .bold) }
        switch typeface {
        case .mono: return .monospacedSystemFont(ofSize: size, weight: .medium)
        case .italic: return NSFontManager.shared.convert(.systemFont(ofSize: size), toHaveTrait: .italicFontMask)
        case .plain: return .systemFont(ofSize: size)
        case .bold: return .boldSystemFont(ofSize: size)
        case .heavy: return .systemFont(ofSize: size, weight: .black)
        }
    }

    public var rect: CGRect {
        guard let a = points.first, let b = points.last else { return .zero }
        switch tool {
        case .text: return CGRect(origin: a, size: (text as NSString).size(withAttributes: [.font: font]))
        case .counter:
            let r = max(width * 4.5, (text as NSString).size(withAttributes: [.font: font]).width / 2 + width)
            return CGRect(x: a.x - r, y: a.y - r, width: r * 2, height: r * 2)
        case .pen, .highlight:
            return points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        default: return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y).standardized
        }
    }

    public var isValid: Bool {
        guard let a = points.first, let b = points.last, width > 0 else { return false }
        switch tool {
        case .select: return false
        case .text, .counter: return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .arrow, .line: return hypot(a.x - b.x, a.y - b.y) > width
        case .pen, .highlight: return points.count > 1
        case .image: return image != nil && rect.width >= 2 && rect.height >= 2
        default: return rect.width >= 2 && rect.height >= 2
        }
    }

    public func hit(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        if tool == .crop { return false }
        if [.line, .pen, .highlight, .arrow].contains(tool) {
            let thickness = max(tolerance * 2, width * (tool == .highlight ? 6 : 2))
            return path.copy(strokingWithWidth: thickness, lineCap: .round, lineJoin: .round, miterLimit: 10).contains(p)
        }
        return rect.insetBy(dx: -tolerance, dy: -tolerance).contains(p)
    }

    private var path: CGPath {
        let path = CGMutablePath()
        guard let a = points.first, let b = points.last else { return path }
        path.move(to: a)
        if tool == .arrow && head == .curved {
            path.addQuadCurve(to: b, control: controlPoint(a, b))
        } else if tool == .pen && points.count > 2 {
            for (p, q) in zip(points.dropFirst(), points.dropFirst(2)) {
                path.addQuadCurve(to: CGPoint(x: (p.x + q.x)/2, y: (p.y + q.y)/2), control: p)
            }
            path.addLine(to: b)
        } else { path.addLines(between: points) }
        return path
    }

    private func controlPoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x)/2 + (b.y - a.y)/4, y: (a.y + b.y)/2 - (b.x - a.x)/4)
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
        if dashed { context.setLineDash(phase: 0, lengths: [width * 2.5, width * 2]) }
        switch tool {
        case .box: context.stroke(rect)
        case .ellipse: context.strokeEllipse(in: rect)
        case .fill: context.fill(rect)
        case .highlight, .line, .pen, .arrow:
            if tool == .highlight {
                context.setLineWidth(width * 6)
                context.setLineCap(.square)
                context.setAlpha(0.42)
            }
            context.addPath(path)
            context.strokePath()
            if tool == .arrow {
                context.setLineDash(phase: 0, lengths: [])
                arrowhead(in: context, at: b, from: head == .curved ? controlPoint(a, b) : a)
                if head == .double { arrowhead(in: context, at: a, from: b) }
            }
        case .redact:
            context.setFillColor(NSColor.black.cgColor)
            context.fill(rect.integral)
        case .text, .counter:
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            var origin = a
            var foreground = color
            if tool == .counter {
                context.fillEllipse(in: rect)
                let size = (text as NSString).size(withAttributes: [.font: font])
                origin = CGPoint(x: a.x - size.width / 2, y: a.y - size.height / 2)
                let rgb = color.usingColorSpace(.sRGB) ?? .black
                let luma = rgb.redComponent * 0.21 + rgb.greenComponent * 0.72 + rgb.blueComponent * 0.07
                foreground = luma > 0.62 ? .black : .white
            }
            (text as NSString).draw(at: origin, withAttributes: [.foregroundColor: foreground, .font: font])
            NSGraphicsContext.restoreGraphicsState()
        case .pixelate, .blur, .image:
            if let image { context.drawTopDown(image, in: tool == .image ? rect : rect.integral) }
            else { context.setFillColor(NSColor.black.cgColor); context.fill(rect.integral) }
        case .spotlight:
            context.addRect(context.boundingBoxOfClipPath)
            context.addRect(rect)
            context.setFillColor(NSColor.black.withAlphaComponent(0.58).cgColor)
            context.fillPath(using: .evenOdd)
        case .crop, .select: break
        }
    }

    private func arrowhead(in context: CGContext, at b: CGPoint, from a: CGPoint) {
        let angle = atan2(b.y - a.y, b.x - a.x)
        let length = min(width * 5, hypot(b.x - a.x, b.y - a.y) * (head == .double ? 0.42 : 0.65))
        func back(_ offset: CGFloat) -> CGPoint {
            CGPoint(x: b.x - length * cos(angle + offset), y: b.y - length * sin(angle + offset))
        }
        context.addLines(between: [back(0.45), b, back(-0.45)])
        if head == .open { context.strokePath() }
        else { context.closePath(); context.drawPath(using: .fillStroke) }
    }
}

extension CGContext {
    func drawTopDown(_ image: CGImage, in rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: CGRect(origin: .zero, size: rect.size))
        restoreGState()
    }
}
