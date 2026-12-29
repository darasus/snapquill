import SwiftUI
import SnipCore
import AVKit

/// Cover desktop icons without changing Finder preferences or restarting Finder.
@MainActor
final class DesktopCover: ObservableObject {
    @Published private(set) var hidden = false
    private var panels = [NSPanel]()
    private var observer: NSObjectProtocol?

    func toggle() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil }
        hidden.toggle()
        guard hidden else { return }
        for screen in NSScreen.screens {
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.hidesOnDeactivate = false
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            let photo = NSWorkspace.shared.desktopImageURL(for: screen).flatMap { NSImage(contentsOf: $0) }
            panel.contentView = NSHostingView(rootView: ZStack {
                LinearGradient(colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
                if let photo { Image(nsImage: photo).resizable().scaledToFill() }
            }.frame(width: screen.frame.width, height: screen.frame.height).clipped().ignoresSafeArea())
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                         object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.hidden else { return }
                self.toggle()
                self.toggle()
            }
        }
    }
}

final class FloatingPanel: NSPanel {
    var swipe: (() -> Void)?
    var pinned = false
    override var canBecomeKey: Bool { pinned }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, event.hasPreciseScrollingDeltas,
           abs(event.scrollingDeltaX) > max(18, abs(event.scrollingDeltaY)), let swipe {
            swipe()
            return
        }
        if event.type == .swipe, let swipe { swipe(); return }
        if pinned, event.type == .leftMouseDown { makeKey() }
        if pinned, event.type == .keyDown, (123...126).contains(event.keyCode) {
            let delta: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            let dx: CGFloat = event.keyCode == 123 ? -delta : event.keyCode == 124 ? delta : 0
            let dy: CGFloat = event.keyCode == 125 ? -delta : event.keyCode == 126 ? delta : 0
            setFrameOrigin(CGPoint(x: frame.minX+dx, y: frame.minY+dy))
            return
        }
        super.sendEvent(event)
    }
}

struct RecordingCard: View {
    let url: URL
    let controller: Controller
    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                Group {
                    if url.pathExtension.lowercased() == "gif", let image = NSImage(contentsOf: url) {
                        Image(nsImage: image).resizable().scaledToFit()
                    } else { MoviePlayer(player: AVPlayer(url: url)) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 12))
                PreviewIconButton("Dismiss", "xmark", compact: true, action: controller.dismiss).padding(6)
            }
            HStack {
                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).font(.caption)
                    .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
                Spacer()
                PreviewIconButton("Copy Share Link", "icloud.and.arrow.up") { controller.share(url) }
                PreviewIconButton("Show in Finder", "folder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                if url.pathExtension.lowercased() == "mp4" {
                    PreviewIconButton("Edit Video", "scissors") { controller.editMovie(url) }
                }
                PreviewIconButton("Open", "arrow.up.forward.app") { controller.openRecording(url) }
            }
        }.padding(9).overlaySurface(RoundedRectangle(cornerRadius: 21))
    }
}

extension Controller {
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if url.isFileURL, url.pathExtension.lowercased() == "snapquill" { loadProject(url); return }
        guard ["snapquill", "snapquill-dev"].contains(url.scheme?.lowercased() ?? ""),
              let action = url.host?.lowercased() else { return }
        switch action {
        case "history": showRecentCaptures()
        case "settings": openSettings()
        case "edit": openImage()
        default:
            let modes: [String: CaptureMode] = ["area": .area, "window": .window, "screen": .screen,
                "text": .text, "record": .record, "freeze": .freeze, "scroll": .scroll,
                "repeat": .repeatArea, "timer": .timer, "capture": .unified]
            guard let mode = modes[action], !busy else { return }
            // Web links can also launch URL handlers. Never silently capture a screen.
            let alert = NSAlert()
            alert.messageText = "Allow “\(mode.rawValue)”?"
            alert.informativeText = "An external link requested this action. Your usual save, history and clipboard settings apply."
            alert.addButton(withTitle: "Continue")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn { capture(mode) }
        }
    }
}
