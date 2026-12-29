import Foundation
import ImageIO

public enum CaptureMode: String, CaseIterable {
    case area = "Capture Area"
    case window = "Capture Window"
    case screen = "Full Screen"
    case text = "Copy Text"
    case record = "Record Screen"

    case unified = "All-in-One"
    case scroll = "Scrolling Capture"
    case repeatArea = "Repeat Last Area"
    case timer = "Self-Timer"
    case freeze = "Freeze Screen"

    public var arguments: [String] {
        arguments(pointer: false, shadows: false)
    }

    public func arguments(pointer: Bool, shadows: Bool) -> [String] {
        let options = ["-x", "-t", "png"]
        switch self {
        case .record, .unified, .scroll, .repeatArea, .timer, .freeze: return []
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

    public static let template = "Snapquill {date} at {time}"

    public static func name(at date: Date = Date(), template: String = template, ext: String = "png") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: date)
        formatter.dateFormat = "HH.mm.ss"
        let raw = template.replacingOccurrences(of: "{date}", with: day)
            .replacingOccurrences(of: "{time}", with: formatter.string(from: date))
            .components(separatedBy: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\")))
            .joined(separator: "-").trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        var base = raw.isEmpty ? "Snapquill" : String(raw.prefix(180))
        while base.utf8.count > 210 { base.removeLast() }
        return (base.isEmpty ? "Snapquill" : base) + "." + ext
    }

    /// Use exclusive creation so even two simultaneous exports keep both files.
    public static func save(_ png: Data, to directory: URL, at date: Date = Date(), template: String = template, jpeg: Bool = false) throws -> URL {
        let ext = jpeg ? "jpg" : "png"
        let base = directory.appendingPathComponent(name(at: date, template: template, ext: ext)).deletingPathExtension()
        var attempt = 1
        while true {
            let suffix = attempt == 1 ? "" : " \(attempt)"
            let url = directory.appendingPathComponent(base.lastPathComponent + suffix + "." + ext)
            do {
                try png.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists {
                attempt += 1
            }
        }
    }
}
