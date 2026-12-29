import AppKit
import UniformTypeIdentifiers

private struct Ink: Codable {
    let r, g, b, a: Double
    init(_ color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? .black
        (r, g, b, a) = (c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent)
    }
    func color() throws -> NSColor {
        guard [r,g,b,a].allSatisfy({ (0...1).contains($0) }) else { throw CocoaError(.fileReadCorruptFile) }
        return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }
}

private struct Raster: Codable {
    let data: Data
    init(_ image: CGImage) throws {
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        data = png
    }

    func decode() throws -> CGImage {
        guard let s = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              (1...65536).contains(w), (1...65536).contains(h), w*h <= 80_000_000,
              let image = CGImageSourceCreateImageAtIndex(s, 0, nil) else { throw CocoaError(.fileReadCorruptFile) }
        return image
    }
}

private struct Style: Codable {
    let colors: [Ink]
    let photo: Raster?
    let padding, radius, ratio: CGFloat
    let alignment: CGPoint
    let shadow: Bool

    init(_ b: Backdrop) throws {
        colors = b.colors.map(Ink.init)
        photo = try b.photo.map(Raster.init)
        padding = b.padding
        radius = b.radius
        ratio = b.ratio
        alignment = b.alignment
        shadow = b.shadow
    }

    func make() throws -> Backdrop {
        guard colors.count <= 16, (0...2048).contains(padding), (0...2048).contains(radius),
              ratio == 0 || (0.1...10).contains(ratio), (0...1).contains(alignment.x),
              (0...1).contains(alignment.y) else { throw CocoaError(.fileReadCorruptFile) }
        var result = Backdrop()
        result.colors = try colors.map { try $0.color() }
        result.photo = try photo?.decode()
        result.padding = padding
        result.radius = radius
        result.ratio = ratio
        result.alignment = alignment
        result.shadow = shadow
        return result
    }
}

extension Backdrop {
    public func preset() throws -> Data { try PropertyListEncoder().encode(Style(self)) }
    public static func preset(_ data: Data) throws -> Self { try PropertyListDecoder().decode(Style.self, from: data).make() }
}

private struct Layer: Codable {
    let tool, head, text: String
    let points: [CGPoint]
    let color: Ink
    let width: CGFloat
    let typeface: Mark.Typeface
    let dashed: Bool
    let image: Raster?

    init(_ mark: Mark) throws {
        tool = mark.tool.rawValue
        head = mark.head.rawValue
        text = mark.text
        points = mark.points
        color = Ink(mark.color)
        typeface = mark.typeface
        width = mark.width
        dashed = mark.dashed
        image = mark.tool == .image ? try mark.image.map(Raster.init) : nil
    }

    func make() throws -> Mark {
        guard let kind = Mark.Tool(rawValue: tool), kind != .select,
              let style = Mark.Head(rawValue: head), (0.01...16384).contains(width),
              (2...1_000_000).contains(points.count), text.utf8.count <= 100_000,
              points.allSatisfy({ abs($0.x) <= 131072 && abs($0.y) <= 131072 }),
              (image != nil) == (kind == .image) else { throw CocoaError(.fileReadCorruptFile) }
        var m = Mark(kind, points: points, color: try color.color(), width: width, text: text)
        m.head = style
        m.dashed = dashed
        m.typeface = typeface
        m.image = try image?.decode()
        guard m.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return m
    }
}

private struct Project: Codable {
    let version: Int
    let source: Raster
    let layers: [Layer]
    let style: Style
}

extension MarkupDocument {
    public func project() throws -> Data {
        let file = try Project(version: 1, source: Raster(source), layers: marks.map(Layer.init), style: Style(backdrop))
        return try PropertyListEncoder().encode(file)
    }

    public init(project data: Data) throws {
        let file = try PropertyListDecoder().decode(Project.self, from: data)
        guard file.version == 1, file.layers.count <= 4096 else { throw CocoaError(.fileReadCorruptFile) }
        self.init(try file.source.decode())
        setBackdrop(try file.style.make())
        for layer in file.layers {
            let count = marks.count
            add(try layer.make())
            guard marks.count == count + 1 else { throw CocoaError(.fileReadCorruptFile) }
        }
        clearUndoHistory()
    }
}
