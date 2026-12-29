import AppKit
import CoreImage

public struct Backdrop {
    public var colors: [NSColor] = []
    public var photo: CGImage?
    public var ratio: CGFloat = 0
    public var alignment = CGPoint(x: 0.5, y: 0.5)
    public var padding: CGFloat = 40
    public var radius: CGFloat = 20
    public var shadow = true
    public init() {}

    func draw(in context: CGContext, bounds: CGRect, frame: CGRect) {
        guard let first = colors.first else { return }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        if let photo {
            let scale = max(frame.width / CGFloat(photo.width), frame.height / CGFloat(photo.height))
            let w = CGFloat(photo.width)*scale, h = CGFloat(photo.height)*scale
            context.drawTopDown(photo, in: CGRect(x: frame.midX-w/2, y: frame.midY-h/2, width: w, height: h))
        } else if colors.count > 1, let gradient = CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray,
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
        var source: CGImage
        var marks: [Mark] = []
        var backdrop = Backdrop()
    }
    public var source: CGImage { state.source }
    private var state: Snapshot
    private var editGroup: UUID?
    private var undoStack: [Snapshot] = []
    public private(set) var redoStack: [Snapshot] = []
    public var marks: [Mark] { state.marks }
    public var backdrop: Backdrop { state.backdrop }
    public var canUndo: Bool { !undoStack.isEmpty }
    public init(_ image: CGImage) { state = Snapshot(source: image) }

    private var sourceRect: CGRect { CGRect(x: 0, y: 0, width: source.width, height: source.height) }
    public var bounds: CGRect {
        marks.filter { $0.tool == .crop }.reduce(sourceRect) { $0.intersection($1.rect.integral) }
    }

    public var frame: CGRect {
        guard !backdrop.colors.isEmpty else { return bounds }
        let p = backdrop.padding.rounded()
        var size = bounds.size
        size.width += 2*p
        size.height += 2*p
        if backdrop.ratio > 0 {
            size.width = max(size.width, (size.height*backdrop.ratio).rounded())
            size.height = max(size.height, (size.width/backdrop.ratio).rounded())
        }
        let x = bounds.minX - ((size.width-bounds.width)*backdrop.alignment.x).rounded()
        let y = bounds.minY - ((size.height-bounds.height)*backdrop.alignment.y).rounded()
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    /// Balance the visible foreground, even if the source has uneven empty margins.
    public func balancedAlignment() -> CGPoint {
        let center = CGPoint(x: 0.5, y: 0.5)
        let n = 160
        let region = bounds
        guard let cropped = source.cropping(to: region),
              let context = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n*4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let first = context.data?.assumingMemoryBound(to: UInt8.self) else { return center }
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: n, height: n))
        var left = n, right = 0, top = n, bottom = 0
        for y in 0..<n {
            for x in 0..<n {
                let i = (y*n+x)*4
                if (0..<4).contains(where: { abs(Int(first[i+$0])-Int(first[$0])) > 26 }) {
                    left = min(left,x); right = max(right,x)
                    top = min(top,y); bottom = max(bottom,y)
                }
            }
        }
        guard left < right, top < bottom else { return center }
        func align(_ low: Int, _ high: Int, _ size: CGFloat, _ extra: CGFloat) -> CGFloat {
            guard extra > 0 else { return 0.5 }
            let shift = CGFloat(n-1-high-low) * size / CGFloat(2*n)
            return min(1,max(0,0.5+shift/extra))
        }
        return CGPoint(x: align(left,right,region.width,frame.width-region.width),
                       y: align(top,bottom,region.height,frame.height-region.height))
    }

    public enum Transform { case clockwise, counterclockwise, horizontal, vertical, resize(Int, Int) }

    /// The transformed composite becomes the new base. Undo restores the original layers.
    public mutating func transform(_ action: Transform) -> Bool {
        guard let original = render() else { return false }
        let image = CIImage(cgImage: original)
        let result: CIImage
        switch action {
        case .clockwise: result = image.oriented(.right)
        case .counterclockwise: result = image.oriented(.left)
        case .horizontal: result = image.oriented(.upMirrored)
        case .vertical: result = image.oriented(.downMirrored)
        case .resize(let w, let h):
            guard w > 0, h > 0, w <= 32768, h <= 32768, w*h <= 64_000_000 else { return false }
            result = image.transformed(by: .init(scaleX: CGFloat(w)/image.extent.width, y: CGFloat(h)/image.extent.height))
        }
        guard let output = Self.filters.createCGImage(result, from: result.extent.integral) else { return false }
        checkpoint()
        state = Snapshot(source: output)
        return true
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

    mutating func clearUndoHistory() {
        undoStack.removeAll()
        redoStack.removeAll()
        editGroup = nil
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
        guard region.width > 0, region.height > 0, region.width*region.height <= 80_000_000,
              region.width <= 65536, region.height <= 65536,
              let context = CGContext(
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
