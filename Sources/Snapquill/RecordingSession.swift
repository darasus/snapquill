import AppKit
import SwiftUI
import SnipCore
import UniformTypeIdentifiers

final class SelectionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class RecordingSession {
    private let recorder = ScreenRecorder()
    private let status: NSStatusItem
    private let history: CaptureHistory
    private var selection: CheckedContinuation<RecordingSelection?, Never>?
    private var stopping = false
    private var activeInputs: RecordingExtras?

    private let desktop: DesktopCover
    private let area: ScreenArea?

    init(status: NSStatusItem, history: CaptureHistory, area: ScreenArea? = nil, desktop: DesktopCover) {
        self.desktop = desktop
        self.area = area
        self.status = status
        self.history = history
    }

    func toggle() {
        if selection != nil { choose(nil) }
        else if !stopping {
            stopping = true
            activeInputs?.endCapture()
            recorder.stop()
        }
    }

    private func choose(_ result: RecordingSelection?) {
        selection?.resume(returning: result)
        selection = nil
    }

    private func pick(_ format: RecordingFormat) async -> RecordingSelection? {
        var panels = [NSPanel]()
        let observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.choose(nil) }
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
            panels.forEach { $0.orderOut(nil) }
        }
        return await withCheckedContinuation { continuation in
            selection = continuation
            for screen in NSScreen.screens {
                let panel = SelectionPanel(contentRect: screen.frame, styleMask: .borderless,
                                           backing: .buffered, defer: false)
                panel.isOpaque = false
                panel.backgroundColor = .clear
                panel.hasShadow = false
                panel.hidesOnDeactivate = false
                panel.level = .screenSaver
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
                let display = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
                let region = area?.display == display && area?.displaySize == screen.frame.size ? area?.rect : nil
                let content = NSHostingView(rootView: RecordingPicker(screen: screen, format: format,
                                                                     selection: region) { [weak self] in
                    self?.choose($0)
                })
                content.safeAreaRegions = []
                content.sizingOptions = []
                panel.contentView = content
                panel.setFrame(screen.frame, display: true)
                panels.append(panel)
                panel.orderFrontRegardless()
            }
            guard let active = panels.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? panels.first else {
                choose(nil)
                return
            }
            NSApp.activate()
            active.makeKeyAndOrderFront(nil)
        }
    }

    private func showControls(_ choice: RecordingSelection) -> NSPanel {
        let visible = choice.screen.visibleFrame
        let rect = NSRect(x: visible.midX - 92, y: visible.minY + 22, width: 184, height: 44)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: RecordingControls(format: choice.format, started: nil, stop: {}))
        panel.orderFrontRegardless()
        return panel
    }

    func run(format: RecordingFormat, folder: URL) async throws -> URL? {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw CaptureFailure.permission
        }
        let previous = NSWorkspace.shared.frontmostApplication
        let choice = await pick(format)
        previous?.activate()
        guard let choice else { return nil }
        guard let id = choice.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { throw RecordingError.display }
        UserDefaults.standard.set(choice.format.rawValue, forKey: "recordingFormat")

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let movie = directory.appendingPathComponent("recording.mp4")
        let original = status.button?.image
        let panel = showControls(choice)
        defer {
            panel.orderOut(nil)
            status.button?.image = original
            status.button?.contentTintColor = nil
            status.button?.title = ""
            status.button?.toolTip = "Snapquill"
            status.length = NSStatusItem.squareLength
            try? FileManager.default.removeItem(at: directory)
        }
        let extras = RecordingExtras(choice: choice, desktop: desktop, directory: directory)
        let frames: Int
        do {
            try await extras.prepare()
            guard !stopping else {
                try await extras.stop()
                return nil
            }
            frames = try await recorder.record(displayID: id, rect: choice.rect, format: choice.format,
                                               cursor: choice.cursor && !extras.drawsPointer, systemAudio: choice.audio,
                                               movie: movie, excluding: CGWindowID(panel.windowNumber),
                                               windowID: choice.windowID, fps: choice.options.fps,
                                               longestEdge: choice.options.longestEdge, quality: choice.options.quality,
                                               clicks: choice.options.clicks && choice.format == .video && choice.windowID != nil) {
                guard !self.stopping else { return }
                self.activeInputs = extras
                extras.start()
                self.status.button?.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "Stop recording")
                self.status.button?.contentTintColor = .systemRed
                self.status.button?.toolTip = "Stop recording"
                panel.contentView = NSHostingView(rootView: RecordingControls(format: choice.format, started: Date()) { [weak self] in
                    self?.toggle()
                })
            } finishing: {
                self.stopping = true
                extras.endCapture()
                self.activeInputs = nil
                panel.orderOut(nil)
                self.status.button?.image = original
                self.status.button?.contentTintColor = nil
                self.status.length = NSStatusItem.variableLength
                self.status.button?.title = choice.format == .gif ? " Creating GIF…" : " Saving…"
                self.status.button?.toolTip = "Finishing recording"
            }
        } catch {
            try? await extras.stop()
            throw error
        }
        do {
            try await extras.stop()
            if choice.format == .video {
                let ready = try await extras.render(movie)
                return await save(ready, in: folder)
            }
        } catch {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "Couldn’t finish recording effects"
            alert.informativeText = error.localizedDescription + " You can still save the original screen track without camera, microphone or effects."
            alert.addButton(withTitle: "Save Original…")
            alert.addButton(withTitle: "Discard")
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        }
        if choice.format == .gif {
            let gif = directory.appendingPathComponent("recording.gif")
            do {
                try await ScreenRecorder.exportGIF(movie: movie, to: gif, frameCount: frames)
                return await save(gif, in: folder)
            } catch {
                NSApp.activate()
                let alert = NSAlert()
                alert.messageText = error.localizedDescription
                alert.informativeText = "You can still save the recording as an MP4."
                alert.addButton(withTitle: "Save Video…")
                alert.addButton(withTitle: "Discard")
                guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            }
        }
        return await save(movie, in: folder)
    }

    private func save(_ file: URL, in folder: URL) async -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [file.pathExtension == "gif" ? .gif : .mpeg4Movie]
        panel.directoryURL = folder
        panel.nameFieldStringValue = ExportOptions.name(ext: file.pathExtension)
        panel.title = "Save Recording"
        NSApp.activate()
        while true {
            guard panel.runModal() == .OK, let url = panel.url else {
                let confirm = NSAlert()
                confirm.messageText = "Discard this recording?"
                confirm.informativeText = "The recording hasn’t been saved."
                confirm.addButton(withTitle: "Back to Save")
                confirm.addButton(withTitle: "Discard").hasDestructiveAction = true
                if confirm.runModal() == .alertSecondButtonReturn { return nil }
                continue
            }
            do {
                try await Files.exportRecording(file, to: url)
                // Archive the local source before run() removes it. The user can
                // immediately move the export, including on an external volume.
                history.addRecording(file)
                await history.finish()
                return url
            } catch { NSAlert(error: error).runModal() }
        }
    }
}
