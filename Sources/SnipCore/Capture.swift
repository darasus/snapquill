import Foundation
import ImageIO

public enum CaptureMode: String, CaseIterable {
    case area = "Capture Area"
    case window = "Capture Window"
    case screen = "Full Screen"
    case text = "Copy Text"
    case record = "Record Screen"

    public var arguments: [String] {
        arguments(pointer: false, shadows: false)
    }

    public func arguments(pointer: Bool, shadows: Bool) -> [String] {
        let options = ["-x", "-t", "png"]
        switch self {
        case .record: return [] // ScreenCaptureKit handles recording.
        case .area, .text: return options + ["-i", "-s"]
        case .window: return options + ["-i", "-w"] + (shadows ? [] : ["-o"])
        case .screen: return options + ["-m"] + (pointer ? ["-C"] : [])
        }
    }
}

public enum Files {
    /// Finish decoding before the capture task deletes the temporary file.
    public static func loadCapture(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }

    public static func name(at date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Snapquill \(formatter.string(from: date)).png"
    }

    /// Use exclusive creation so even two simultaneous exports keep both files.
    public static func save(_ png: Data, to directory: URL, at date: Date = Date()) throws -> URL {
        let base = directory.appendingPathComponent(name(at: date)).deletingPathExtension()
        var attempt = 1
        while true {
            let suffix = attempt == 1 ? "" : " \(attempt)"
            let url = directory.appendingPathComponent(base.lastPathComponent + suffix + ".png")
            do {
                try png.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists {
                attempt += 1
            }
        }
    }
}

public struct History<Item: Identifiable> {
    public private(set) var items: [Item] = []
    public let limit: Int
    public init(limit: Int = 8) { self.limit = max(1, limit) }

    public mutating func add(_ item: Item) {
        remove(item.id)
        items.insert(item, at: 0)
        if items.count > limit { items.removeLast() }
    }

    public mutating func remove(_ id: Item.ID) { items.removeAll { $0.id == id } }
    public mutating func clear() { items.removeAll() }
}
