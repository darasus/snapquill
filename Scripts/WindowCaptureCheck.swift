import AppKit
import AVFoundation
import ScreenCaptureKit
import SnipCore

/// Integration check for an interactive macOS runner. Never capture the desktop,
/// another application, microphone, or camera. No TCC prompts or settings changes.
@main @MainActor
struct WindowCaptureCheck {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task {
            do {
                guard #available(macOS 14.4, *) else { throw RecordingError.display }
                try await check()
                exit(0)
            } catch {
                print("Window capture check failed", error)
                exit(1)
            }
        }
        app.run()
    }

    @available(macOS 14.4, *)
    static func check() async throws {
        guard let screen = NSScreen.main,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { throw RecordingError.display }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }

        let box = NSRect(x: screen.frame.midX - 160, y: screen.frame.midY - 120, width: 320, height: 240)
        let panel = NSPanel(contentRect: box, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = true
        panel.hidesOnDeactivate = false
        panel.backgroundColor = .blue
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(500))
        let windowID = CGWindowID(panel.windowNumber)
        let content = try await SCShareableContent.currentProcess
        guard let window = content.windows.first(where: { $0.windowID == windowID }) else { throw RecordingError.display }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.width = 320
        config.height = 240
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let pixel = NSBitmapImageRep(cgImage: image).colorAt(x: 150, y: 110)?.usingColorSpace(.sRGB),
              pixel.blueComponent > 0.6, pixel.redComponent < 0.3 else { throw RecordingError.noFrames }
        print("PASS screenshot matches synthetic content")
        for format in RecordingFormat.allCases {
            let recorder = ScreenRecorder()
            let movie = folder.appendingPathComponent(format.rawValue + ".mp4")
            let count = try await recorder.record(displayID: id, rect: CGRect(origin: .zero, size: box.size),
                format: format, cursor: false, systemAudio: false, movie: movie, excluding: 0,
                windowID: windowID, fps: 24, content: content) {
                Task { @MainActor in
                    for color in [NSColor.red, .green, .blue, .purple] {
                        try? await Task.sleep(for: .milliseconds(300))
                        panel.backgroundColor = color
                        panel.display()
                    }
                    try? await Task.sleep(for: .milliseconds(400))
                    recorder.stop()
                }
            } finishing: {}
            guard count > 1 else { throw RecordingError.noFrames }
            if format == .gif {
                let gif = folder.appendingPathComponent("window.gif")
                try await ScreenRecorder.exportGIF(movie: movie, to: gif, frameCount: count)
                guard let src = CGImageSourceCreateWithURL(gif as CFURL, nil),
                      CGImageSourceGetCount(src) == count else { throw RecordingError.gif }
            }
            print("PASS", format.rawValue, count, "frames")
        }
    }
}
