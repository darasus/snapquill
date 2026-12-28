import AppKit
import SnipCore
import Vision

struct Shot: Identifiable {
    let id: UUID
    let date: Date
    let image: CGImage

    init(image: CGImage, id: UUID = UUID(), date: Date = Date()) {
        self.id = id
        self.date = date
        self.image = image
    }

    var dimensions: String { "\(image.width) × \(image.height)" }
    var displayImage: NSImage { NSImage(cgImage: image, size: .zero) }
    var png: Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}

enum CaptureFailure: LocalizedError {
    case permission, failed, emptyText, export, clipboard

    var errorDescription: String? {
        switch self {
        case .permission:
            let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Snapquill"
            return """
                Enable \(app) in Privacy & Security → Screen & System Audio Recording, then quit and reopen it.

                If it’s already enabled, remove the old entry with − and use + to add the app at \(Bundle.main.bundleURL.path).
                """
        case .failed: return "The screen capture failed. Check screen recording access and try again."
        case .emptyText: return "No text found. Try selecting a larger area."
        case .export: return "Couldn’t create the PNG image."
        case .clipboard: return "Couldn’t copy to the clipboard."
        }
    }
}

enum CaptureService {
    /// The macOS picker handles Escape, cross-display coordinates and Retina scaling.
    static func capture(_ mode: CaptureMode, pointer: Bool, shadows: Bool) async throws -> CGImage? {
        guard mode != .record else { throw CaptureFailure.failed }
        return try await Task.detached {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: directory) }
            let file = directory.appendingPathComponent("capture.png")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = mode.arguments(pointer: pointer, shadows: shadows) + [file.path]
            try process.run()
            process.waitUntilExit()
            guard FileManager.default.fileExists(atPath: file.path) else {
                if !CGPreflightScreenCaptureAccess() { throw CaptureFailure.permission }
                if mode != .screen && process.terminationStatus <= 1 { return nil }
                throw CaptureFailure.failed
            }
            guard let image = Files.loadCapture(file) else { throw CaptureFailure.failed }
            return image
        }.value
    }

    static func recognize(_ image: CGImage) async throws -> String {
        try await Task.detached {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            try VNImageRequestHandler(cgImage: image).perform([request])
            let text = request.results?.compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n") ?? ""
            guard !text.isEmpty else { throw CaptureFailure.emptyText }
            return text
        }.value
    }
}
