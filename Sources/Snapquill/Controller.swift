import AppKit
import SwiftUI
import SnipCore

@main
@MainActor
final class Controller: NSObject, NSApplicationDelegate, ObservableObject, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared
        let controller = Controller()
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }

    @Published var history = History<Shot>()
    @Published var busy = false
    @Published var delay = 0
    @Published var message: String?
    @Published var autoCopy = UserDefaults.standard.bool(forKey: "autoCopy") {
        didSet { UserDefaults.standard.set(autoCopy, forKey: "autoCopy") }
    }
    @Published var autoSave = UserDefaults.standard.bool(forKey: "autoSave") {
        didSet { UserDefaults.standard.set(autoSave, forKey: "autoSave") }
    }
    @Published var remember = UserDefaults.standard.object(forKey: "remember") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(remember, forKey: "remember")
            if !remember { history.clear() }
        }
    }

    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var preview: NSPanel?
    private var pins: [UUID: NSPanel] = [:]
    private var editors: [NSWindow: UUID] = [:]
    private var dismissal: Task<Void, Never>?
    private(set) var shortcuts: Shortcuts!

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        shortcuts = Shortcuts { [weak self] mode in self?.capture(mode) }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let button = statusItem.button!
        button.image = NSImage(systemSymbolName: "viewfinder.circle.fill", accessibilityDescription: "Snapquill")
        button.toolTip = "Snapquill"
        button.target = self
        button.action = #selector(toggle)
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: Dashboard(controller: self))
    }

    private func installEditMenu() {
        let bar = NSMenu()
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [
            ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a"),
        ] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        let item = NSMenuItem()
        item.submenu = edit
        bar.addItem(item)
        NSApp.mainMenu = bar
    }

    @objc private func toggle() {
        if popover.isShown { popover.performClose(nil); return }
        guard let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeFirstResponder(nil)
    }

    func capture(_ mode: CaptureMode) {
        guard !busy else { return }
        busy = true
        popover.performClose(nil)
        dismiss()
        let seconds = delay
        Task {
            defer {
                busy = false
                statusItem.button?.title = ""
                statusItem.length = NSStatusItem.squareLength
            }
            do {
                try await Task.sleep(for: .milliseconds(200))
                if seconds > 0 {
                    statusItem.length = NSStatusItem.variableLength
                    for remaining in (1...seconds).reversed() {
                        statusItem.button?.title = " \(remaining)"
                        try await Task.sleep(for: .seconds(1))
                    }
                    statusItem.button?.title = ""
                    statusItem.length = NSStatusItem.squareLength
                    try await Task.sleep(for: .milliseconds(100))
                }
                guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
                    throw CaptureFailure.permission
                }
                guard let image = try await CaptureService.capture(mode) else { return }
                if mode == .text {
                    statusItem.length = NSStatusItem.variableLength
                    statusItem.button?.title = " Reading text…"
                    let text = try await CaptureService.recognize(image)
                    let board = NSPasteboard.general
                    board.clearContents()
                    guard board.setString(text, forType: .string) else { throw CaptureFailure.clipboard }
                    toast("Text copied")
                } else {
                    accept(Shot(image: image))
                }
            } catch { report(error) }
        }
    }

    func accept(_ shot: Shot) {
        if remember { history.add(shot) }
        showPreview(shot)
        let copied = autoCopy && copy(shot, close: false)
        if autoSave {
            do {
                guard let data = shot.png else { throw CaptureFailure.export }
                let folder = try FileManager.default.url(for: .desktopDirectory, in: .userDomainMask,
                                                         appropriateFor: nil, create: false)
                _ = try Files.save(data, to: folder, at: shot.date)
                message = copied ? "Copied and saved" : "Saved to Desktop"
            } catch { report(error) }
        }
    }

    @discardableResult
    func copy(_ shot: Shot, close: Bool = true) -> Bool {
        guard let png = shot.png else { report(CaptureFailure.export); return false }
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setData(png, forType: .png) else { report(CaptureFailure.clipboard); return false }
        if close { popover.performClose(nil); toast("Image copied") }
        else { message = "Copied" }
        return true
    }

    @discardableResult
    func save(_ shot: Shot) -> Bool {
        popover.performClose(nil)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = Files.name(at: shot.date)
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            guard let png = shot.png else { throw CaptureFailure.export }
            try png.write(to: url, options: .atomic)
            toast("Image saved")
            return true
        } catch { report(error); return false }
    }

    func report(_ error: Error) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Snapquill"
        alert.informativeText = error.localizedDescription
        if error as? CaptureFailure == .permission {
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
        } else { alert.runModal() }
    }

    func dismiss() {
        dismissal?.cancel()
        preview?.orderOut(nil)
        preview = nil
        message = nil
    }

    private func showPreview(_ shot: Shot) {
        dismiss()
        preview = floating(PreviewCard(shot: shot, controller: self), size: NSSize(width: 324, height: 236))
    }

    private func toast(_ text: String) {
        dismiss()
        let content = Label(text, systemImage: "checkmark.circle.fill")
            .font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
            .frame(width: 190, height: 46).background(.black.opacity(0.86), in: Capsule())
        preview = floating(content, size: NSSize(width: 190, height: 46))
        dismissal = Task {
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { dismiss() }
        }
    }

    private func floating<Content: View>(_ rootView: Content, size: NSSize) -> NSPanel {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
        let frame = screen.visibleFrame
        let rect = NSRect(x: frame.maxX - size.width - 22, y: frame.minY + 22,
                          width: size.width, height: size.height)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: rootView)
        panel.orderFrontRegardless()
        return panel
    }

    func pin(_ shot: Shot) {
        dismiss()
        popover.performClose(nil)
        let id = UUID()
        let ratio = min(500 / CGFloat(shot.image.width), 440 / CGFloat(shot.image.height), 1)
        let size = CGSize(width: max(100, CGFloat(shot.image.width) * ratio),
                          height: max(60, CGFloat(shot.image.height) * ratio))
        let panel = floating(PinnedShot(shot: shot) { [weak self] in
            self?.pins.removeValue(forKey: id)?.orderOut(nil)
        }, size: size)
        panel.center()
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX + CGFloat(pins.count % 6) * 24,
                                     y: panel.frame.minY - CGFloat(pins.count % 6) * 24))
        pins[id] = panel
    }

    func openImage() {
        popover.performClose(nil)
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else { report(CocoaError(.fileReadCorruptFile)); return }
        edit(Shot(image: image))
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        editors.removeValue(forKey: window)
    }

    func edit(_ shot: Shot) {
        popover.performClose(nil)
        if let editor = editors.first(where: { $0.value == shot.id })?.key {
            NSApp.activate()
            editor.makeKeyAndOrderFront(nil)
            return
        }
        dismiss()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Annotate  ·  \(shot.dimensions)"
        window.contentView = NSHostingView(rootView: Editor(shot: shot, controller: self) { [weak window] in
            window?.close()
        })
        window.center()
        window.cascadeTopLeft(from: NSPoint(x: window.frame.minX + CGFloat(editors.count % 6) * 22, y: window.frame.maxY - CGFloat(editors.count % 6) * 22))
        editors[window] = shot.id
        window.delegate = self
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
