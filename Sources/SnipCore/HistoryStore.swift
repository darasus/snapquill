import AVFoundation
import ImageIO
import UniformTypeIdentifiers

public struct HistoryEntry: Codable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case screenshot = "png", video = "mp4", gif
    }

    public let id: UUID
    public let date: Date
    public let kind: Kind
    public let width: Int
    public let height: Int
    public var dimensions: String { "\(width) × \(height)" }
}

public enum HistoryRetention: Int, CaseIterable, Sendable {
    case day = 1, week = 7, month = 30, quarter = 90, forever = 0

    public var duration: TimeInterval? { self == .forever ? nil : Double(rawValue) * 86400 }

    public func cutoff(at now: Date) -> Date? {
        duration.map { now.addingTimeInterval(-$0) }
    }
}

/// Each UUID directory is published in one rename. Paths always come from the store,
/// never from an export destination or a path read out of a metadata file.
public actor HistoryStore {
    private let root: URL
    private let manager = FileManager.default
    private static let thumbnailSize = 480

    public init(directory: URL) {
        root = directory
    }

    private nonisolated func directory(_ id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    public nonisolated func file(for entry: HistoryEntry) -> URL {
        directory(entry.id).appendingPathComponent("Snapquill." + entry.kind.rawValue)
    }

    public nonisolated func thumbnail(for entry: HistoryEntry) -> URL {
        directory(entry.id).appendingPathComponent("thumbnail.png")
    }

    public func loadThumbnail(for entry: HistoryEntry) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return Files.loadCapture(thumbnail(for: entry))
    }

    public func loadScreenshot(for entry: HistoryEntry) -> CGImage? {
        guard entry.kind == .screenshot else { return nil }
        return Files.loadCapture(file(for: entry))
    }

    private func folders() throws -> [URL] {
        guard manager.fileExists(atPath: root.path) else { return [] }
        let urls = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return urls.filter { url in
            let name = url.lastPathComponent
            let value = name.hasPrefix(".pending-") ? String(name.dropFirst(".pending-".count)) : name
            guard let id = UUID(uuidString: value), id.uuidString == value,
                  let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            else { return false }
            return values.isDirectory == true && values.isSymbolicLink != true
        }
    }

    /// Only call at launch, before accepting writes. A crash may have left an
    /// unpublished original or a thumbnail without its metadata.
    public func restore(retention: HistoryRetention, now: Date = Date()) throws -> [HistoryEntry] {
        let cutoff = retention.cutoff(at: now)
        let entries = try folders().compactMap { folder -> HistoryEntry? in
            if folder.lastPathComponent.hasPrefix(".pending-") {
                try manager.removeItem(at: folder)
                return nil
            }
            guard let entry = readEntry(folder) else {
                if let cutoff, let created = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate,
                   created <= cutoff {
                    try manager.removeItem(at: folder)
                }
                return nil
            }
            return entry
        }
        return try prune(entries, retention: retention, now: now).sorted { $0.date > $1.date }
    }

    public func load() throws -> [HistoryEntry] {
        try folders().compactMap(readEntry).sorted { $0.date > $1.date }
    }

    private func readEntry(_ folder: URL) -> HistoryEntry? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("capture.json")),
              let entry = try? JSONDecoder().decode(HistoryEntry.self, from: data),
              entry.id.uuidString == folder.lastPathComponent,
              (try? file(for: entry).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { return nil }
        return entry
    }

    public func remove(_ id: UUID) throws {
        let url = directory(id)
        if manager.fileExists(atPath: url.path) { try manager.removeItem(at: url) }
    }

    public func clear() throws {
        for folder in try folders() { try manager.removeItem(at: folder) }
    }

    public func prune(_ items: [HistoryEntry], retention: HistoryRetention, now: Date = Date()) throws -> [HistoryEntry] {
        guard let cutoff = retention.cutoff(at: now) else { return items }
        return try items.filter { item in
            if item.date > cutoff { return true }
            try remove(item.id)
            return false
        }
    }

    private func stage(_ id: UUID) throws -> URL {
        let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try manager.createDirectory(at: root, withIntermediateDirectories: true, attributes: permissions)
        let staging = root.appendingPathComponent(".pending-" + id.uuidString, isDirectory: true)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: permissions)
        return staging
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    private func still(_ url: URL) throws -> (CGImage, Int, Int) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailSize,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
        return (image, width, height)
    }

    private func movie(_ url: URL) async throws -> (CGImage, Int, Int) {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw RecordingError.noFrames }
        let size = try await track.load(.naturalSize)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: Self.thumbnailSize, height: Self.thumbnailSize)
        let (image, _) = try await generator.image(at: .zero)
        return (image, Int(size.width), Int(size.height))
    }

    private func publish(_ staging: URL, id: UUID, date: Date, kind: HistoryEntry.Kind,
                         preview: (CGImage, Int, Int)) throws -> HistoryEntry {
        let (thumbnail, width, height) = preview
        let entry = HistoryEntry(id: id, date: date, kind: kind, width: width, height: height)
        try writePNG(thumbnail, to: staging.appendingPathComponent("thumbnail.png"))
        try JSONEncoder().encode(entry).write(to: staging.appendingPathComponent("capture.json"))
        try manager.moveItem(at: staging, to: directory(id))
        return entry
    }

    public func addScreenshot(_ image: CGImage, id: UUID, date: Date) throws -> HistoryEntry {
        let staging = try stage(id)
        defer { try? manager.removeItem(at: staging) }
        let url = staging.appendingPathComponent("Snapquill.png")
        try writePNG(image, to: url)
        return try publish(staging, id: id, date: date, kind: .screenshot, preview: still(url))
    }

    public func addRecording(_ source: URL, date: Date) async throws -> HistoryEntry {
        let kind: HistoryEntry.Kind = source.pathExtension.lowercased() == "gif" ? .gif : .video
        let id = UUID()
        let staging = try stage(id)
        defer { try? manager.removeItem(at: staging) }
        let url = staging.appendingPathComponent("Snapquill." + kind.rawValue)
        try manager.copyItem(at: source, to: url)
        let preview = kind == .gif ? try still(url) : try await movie(url)
        return try publish(staging, id: id, date: date, kind: kind, preview: preview)
    }
}
