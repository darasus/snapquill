import AppKit
import CoreImage

public struct Backdrop {
    public var colors: [NSColor] = []
    public var padding: CGFloat = 40
    public var radius: CGFloat = 20
    public var shadow = true
    public init() {}

    func draw(in context: CGContext, bounds: CGRect, frame: CGRect) {
        guard let first = colors.first else { return }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        if colors.count > 1, let gradient = CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray,
                                                      locations: nil) {
            context.drawLinearGradient(gradient, start: frame.origin,
                                       end: CGPoint(x: frame.maxX, y: frame.maxY), options: [])
        } else {
            context.setFillColor(first.cgColor)
            context.fill(frame)
        }
        let r = min(radius, min(bounds.width, bounds.height)/2)
        let path = CGPath(roundedRect: bounds, cornerWidth: r, cornerHeight: r, transform: nil)
        if shadow {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -padding * 0.13), blur: padding * 0.65,
                              color: NSColor.black.withAlphaComponent(0.36).cgColor)
            context.addPath(path)
            context.setFillColor(first.cgColor)
            context.fillPath()
            context.restoreGState()
        }
        context.addPath(path)
        context.clip()
    }
}

public struct MarkupDocument {
    public struct Snapshot {
        var marks: [Mark] = []
        var backdrop = Backdrop()
    }
    public let source: CGImage
    private var state = Snapshot()
    private var editGroup: UUID?
    private var undoStack: [Snapshot] = []
    public private(set) var redoStack: [Snapshot] = []
    public var marks: [Mark] { state.marks }
    public var backdrop: Backdrop { state.backdrop }
    public var canUndo: Bool { !undoStack.isEmpty }
    public init(_ image: CGImage) { source = image }

    private var sourceRect: CGRect { CGRect(x: 0, y: 0, width: source.width, height: source.height) }
    public var bounds: CGRect {
        marks.filter { $0.tool == .crop }.reduce(sourceRect) { $0.intersection($1.rect.integral) }
    }

    public var frame: CGRect {
        let inset = backdrop.colors.isEmpty ? 0 : -backdrop.padding.rounded()
        return bounds.insetBy(dx: inset, dy: inset)
    }

    // Keep source images, but don't retain a full-resolution filtered copy for each undo step.
    private var snapshot: Snapshot {
        var result = state
        for index in marks.indices where marks[index].tool == .blur || marks[index].tool == .pixelate {
            result.marks[index].image = nil
        }
        return result
    }

    private mutating func checkpoint(group: UUID? = nil) {
        if let group, editGroup == group { return }
        editGroup = group
        undoStack.append(snapshot)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    public mutating func setBackdrop(_ value: Backdrop) {
        checkpoint()
        state.backdrop = value
    }

    public mutating func add(_ mark: Mark) {
        guard mark.isValid else { return }
        if mark.tool == .crop && bounds.intersection(mark.rect.integral).isEmpty { return }
        checkpoint()
        state.marks.append(mark)
        updateEffects(from: marks.count - 1)
    }

    public mutating func replace(_ mark: Mark, group: UUID? = nil) {
        guard mark.isValid, let index = marks.firstIndex(where: { $0.id == mark.id }) else { return }
        checkpoint(group: group)
        state.marks[index] = mark
        updateEffects(from: index)
    }

    public mutating func remove(_ id: UUID) {
        guard let index = marks.firstIndex(where: { $0.id == id }) else { return }
        checkpoint()
        state.marks.remove(at: index)
        updateEffects(from: index)
    }

    public mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        editGroup = nil
        redoStack.append(snapshot)
        state = previous
        updateEffects(from: 0)
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        editGroup = nil
        undoStack.append(snapshot)
        state = next
        updateEffects(from: 0)
    }

    // Flatten only the affected pixels, including annotations underneath. Never sample outside the selection.
    private static let filters = CIContext()
    private mutating func updateEffects(from first: Int) {
        for index in first..<marks.count {
            let mark = marks[index]
            guard mark.tool == .pixelate || mark.tool == .blur else { continue }
            let region = mark.rect.integral
            let input = bitmap(region) { context in
                context.drawTopDown(source, in: sourceRect)
                for earlier in marks.prefix(index) { earlier.draw(in: context) }
            }
            state.marks[index].image = input.flatMap {
                let original = CIImage(cgImage: $0)
                let effect = mark.tool == .blur
                    ? original.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: mark.width * 3])
                    : original.clampedToExtent().applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: mark.width * 4])
                return Self.filters.createCGImage(effect, from: original.extent)
            }
        }
    }

    public func draw(in context: CGContext, draft: Mark? = nil) {
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: frame)
        backdrop.draw(in: context, bounds: bounds, frame: frame)
        context.clip(to: bounds)
        context.drawTopDown(source, in: sourceRect)
        for mark in marks {
            if let draft, mark.id == draft.id { draft.draw(in: context) }
            else { mark.draw(in: context) }
        }
        if let draft, !marks.contains(where: { $0.id == draft.id }) { draft.draw(in: context) }
    }

    public func render() -> CGImage? { bitmap(frame) { draw(in: $0) } }

    private func bitmap(_ region: CGRect, draw: (CGContext) -> Void) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: Int(region.width), height: Int(region.height),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.translateBy(x: -region.minX, y: region.maxY)
        context.scaleBy(x: 1, y: -1)
        draw(context)
        return context.makeImage()
    }
}
