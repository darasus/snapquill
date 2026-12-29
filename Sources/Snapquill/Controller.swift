import AppKit
import SwiftUI
import Carbon.HIToolbox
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

    let history = CaptureHistory()
    let updates = Updates()
    @Published var preferencesPage = PreferencesPage.general
    @Published var appearance = AppAppearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .system {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "appearance")
            applyAppearance()
        }
    }
    @Published var selection: CaptureMode = .area
    @Published var busy = false
    @Published var corner = Corner(rawValue: UserDefaults.standard.string(forKey: "corner") ?? "") ?? .bottomRight {
        didSet { UserDefaults.standard.set(corner.rawValue, forKey: "corner") }
    }
    @Published var pointer = UserDefaults.standard.bool(forKey: "pointer") {
        didSet { UserDefaults.standard.set(pointer, forKey: "pointer") }
    }
    @Published var shadows = UserDefaults.standard.bool(forKey: "shadows") {
        didSet { UserDefaults.standard.set(shadows, forKey: "shadows") }
    }
    @Published var timeout = UserDefaults.standard.integer(forKey: "timeout") {
        didSet { UserDefaults.standard.set(timeout, forKey: "timeout") }
    }
    @Published var afterCapture = UserDefaults.standard.string(forKey: "afterCapture") ?? "preview" {
        didSet { UserDefaults.standard.set(afterCapture, forKey: "afterCapture") }
    }
    @Published var folder = UserDefaults.standard.url(forKey: "folder") ?? URL.desktopDirectory {
        didSet { UserDefaults.standard.set(folder, forKey: "folder") }
    }
    private var settingsWindow: NSWindow?
    private var recentWindow: NSWindow?
    @Published var message: String?
    @Published var autoCopy = UserDefaults.standard.bool(forKey: "autoCopy") {
        didSet { UserDefaults.standard.set(autoCopy, forKey: "autoCopy") }
    }
    @Published var autoSave = UserDefaults.standard.bool(forKey: "autoSave") {
        didSet { UserDefaults.standard.set(autoSave, forKey: "autoSave") }
    }

    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    let desktop = DesktopCover()
    private var preview: FloatingPanel?
    private enum PreviewContent { case image(Shot), movie(URL) }
    private var lastPreview: PreviewContent?
    private var pins: [UUID: NSPanel] = [:]
    private var editors: [NSWindow: UUID] = [:]
    private var recording: RecordingSession?
    private var quitAfterRecording = false
    private var dismissal: Task<Void, Never>?
    private(set) var shortcuts: Shortcuts!

    func applicationDidFinishLaunching(_ notification: Notification) {
        history.start()
        installMainMenu()
        applyAppearance()
        updates.canRestart = { [weak self] in
            guard let self else { return false }
            return !self.busy && self.recording == nil && self.editors.isEmpty && !self.history.isWriting
        }
        updates.start()
        // Only handle navigation inside our own popover. Leave menu tracking and other windows alone.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover.isShown,
                  event.window === self.popover.contentViewController?.view.window,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty
            else { return event }
            return self.navigate(event.keyCode) ? nil : event
        }
        shortcuts = Shortcuts { [weak self] mode in self?.capture(mode) }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let button = statusItem.button!
        button.image = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: "Snapquill")
        button.image?.isTemplate = true
        button.toolTip = "Snapquill"
        button.target = self
        button.action = #selector(toggle)
        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(rootView: Dashboard(controller: self, history: history, updates: updates))
    }

    private func installMainMenu() {
        let bar = NSMenu()
        let application = NSMenuItem()
        let applicationMenu = NSMenu()
        applicationMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        applicationMenu.addItem(withTitle: "Check for Updates…", action: #selector(checkUpdates), keyEquivalent: "").target = self
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: "Quit Snapquill", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q")
        application.submenu = applicationMenu
        bar.addItem(application)
        let file = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Open Image…", action: #selector(openImage), keyEquivalent: "o").target = self
        fileMenu.addItem(withTitle: "Save As…", action: #selector(MarkupSession.saveImage), keyEquivalent: "s")
        fileMenu.addItem(withTitle: "Copy & Close", action: #selector(MarkupSession.copyImage), keyEquivalent: "\r")
        fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        file.submenu = fileMenu
        bar.addItem(file)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: #selector(MarkupSession.undoMark), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: #selector(MarkupSession.redoMark), keyEquivalent: "Z")
        edit.addItem(.separator())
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

    private func applyAppearance() {
        NSApp.appearance = appearance.native
        popover.appearance = appearance.native
    }

    private func navigate(_ key: UInt16) -> Bool {
        switch Int(key) {
        case kVK_Escape:
            popover.performClose(nil)
        case kVK_DownArrow, kVK_UpArrow:
            let items = CaptureMode.allCases
            let index = items.firstIndex(of: selection) ?? 0
            let offset = Int(key) == kVK_DownArrow ? 1 : -1
            selection = items[(index + offset + items.count) % items.count]
        case kVK_Return, kVK_ANSI_KeypadEnter:
            capture(selection)
        default: return false
        }
        return true
    }

    @objc func checkUpdates() {
        if updates.canCheck {
            popover.performClose(nil)
            NSApp.activate()
            updates.check()
        } else {
            preferencesPage = .updates
            openSettings()
        }
    }

    func showRecentCaptures() {
        popover.performClose(nil)
        if recentWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 360),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                  backing: .buffered, defer: false)
            window.title = "Recent Captures"
            window.isReleasedWhenClosed = false
            window.contentMinSize = CGSize(width: 440, height: 240)
            let content = NSHostingView(rootView: RecentCaptures(controller: self, history: history))
            // Let the window size the adaptive grid, including when history becomes empty.
            content.sizingOptions = []
            window.contentView = content
            window.delegate = self
            window.center()
            recentWindow = window
        }
        NSApp.activate()
        recentWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func openSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 744, height: 504),
                                  styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.title = "Snapquill Settings"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            let content = NSHostingView(rootView: Preferences(controller: self, history: history, shortcuts: shortcuts, updates: updates))
            // The sidebar and background cover the title bar. The page supplies its own top inset.
            content.safeAreaRegions = []
            content.sizingOptions = []
            window.contentView = content
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.makeFirstResponder(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        if notification.object as? NSWindow === settingsWindow { shortcuts.stop() }
    }

    @objc private func toggle() {
        if scrolling { scrolling = false; return }
        if countdown { countdown = false; return }
        if let recording { recording.toggle(); return }
        if popover.isShown { popover.performClose(nil); return }
        guard let button = statusItem.button, let content = popover.contentViewController else { return }
        selection = .area
        // Include any recent captures when sizing the popover before AppKit anchors it.
        content.view.layoutSubtreeIfNeeded()
        popover.contentSize = content.view.fittingSize
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        content.view.window?.makeFirstResponder(nil)
    }

    private var scrolling = false
    private var countdown = false
    private let picker = AreaPicker()

    func capture(_ mode: CaptureMode) {
        if scrolling && mode == .scroll { scrolling = false; return }
        if mode == .record, let recording { recording.toggle(); return }
        guard !busy else { return }
        busy = true
        let closingOverlay = popover.isShown || preview != nil
        popover.performClose(nil)
        dismiss()
        if mode == .record {
            beginRecording()
            return
        }
        Task {
            defer {
                if recording == nil { busy = false }
                statusItem.button?.title = ""
                statusItem.length = NSStatusItem.squareLength
            }
            do {
                if closingOverlay { try await Task.sleep(for: .milliseconds(150)) }
                guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
                    throw CaptureFailure.permission
                }
                switch mode {
                case .window, .screen:
                    if let image = try await CaptureService.capture(mode, pointer: pointer, shadows: shadows) {
                        accept(Shot(image: image))
                    }
                case .repeatArea:
                    guard let area = ScreenArea.last else { throw AppIssue("Select a capture area first.") }
                    accept(Shot(image: try await area.frame()))
                default:
                    guard let choice = try await picker.pick(mode) else { return }
                    if choice.action == .record { beginRecording(area: choice.area); return }
                    if choice.delay > 0 {
                        countdown = true
                        defer { countdown = false }
                        statusItem.length = NSStatusItem.variableLength
                        for seconds in (1...choice.delay).reversed() {
                            statusItem.button?.title = " \(seconds)s · Cancel"
                            try await Task.sleep(for: .seconds(1))
                            if !countdown { return }
                        }
                        statusItem.button?.title = ""
                        statusItem.length = NSStatusItem.squareLength
                    }
                    if choice.action == .window {
                        if let image = try await CaptureService.capture(.window, pointer: pointer, shadows: shadows) {
                            accept(Shot(image: image))
                        }
                        return
                    }
                    ScreenArea.last = choice.area
                    if choice.action == .scroll {
                        try await scroll(choice)
                    } else {
                        // Live selections sample after the picker is gone. Freeze keeps the pre-selection pixels.
                        let live = mode == .area || mode == .text
                        if live { try await Task.sleep(for: .milliseconds(90)) }
                        let image = (live || choice.delay > 0) ? try await choice.area.frame() : choice.image
                        if choice.action == .text { try await copyText(image) }
                        else { accept(Shot(image: image)) }
                    }
                }
            } catch is CancellationError {
                return
            } catch { report(error) }
        }
    }

    private func scroll(_ choice: AreaChoice) async throws {
        scrolling = true
        defer { scrolling = false }
        statusItem.length = NSStatusItem.variableLength
        statusItem.button?.title = " Stop · Scroll slowly"
        try await Task.sleep(for: .milliseconds(260))
        let read = try await choice.area.reader()
        var stitch = ScrollCapture(first: try await read(), horizontal: choice.horizontal)
        while scrolling {
            try await Task.sleep(for: .milliseconds(180))
            guard scrolling else { break }
            let frame = try await read()
            guard scrolling else { break }
            switch stitch.append(frame) {
            case .limit: scrolling = false
            case .lost: statusItem.button?.title = " Stop · Scroll back"
            case .unchanged, .appended: statusItem.button?.title = " Stop · \(stitch.length) px"
            }
        }
        guard stitch.count > 1 else {
            throw AppIssue("No overlap detected. Scroll slowly in the selected direction and leave fixed headers outside the selection.")
        }
        guard let image = stitch.render() else { throw CaptureFailure.export }
        accept(Shot(image: image))
    }

    func copyText(_ image: CGImage) async throws {
        let text = try await CaptureService.recognize(image)
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(text, forType: .string) else { throw CaptureFailure.clipboard }
        toast("Text copied")
    }

    func recognize(_ shot: Shot) {
        Task {
            do { try await copyText(shot.image) } catch { report(error) }
        }
    }

    private func beginRecording(area: ScreenArea? = nil) {
        let session = RecordingSession(status: statusItem, history: history, area: area, desktop: desktop)
        recording = session
        let saved = UserDefaults.standard.string(forKey: "recordingFormat") ?? ""
        let format = RecordingFormat(rawValue: saved) ?? .video
        Task {
            defer {
                recording = nil
                busy = false
                if quitAfterRecording { finishHistoryAndQuit() }
            }
            do {
                if let url = try await session.run(format: format, folder: folder) {
                    if afterCapture == "preview" {
                        showRecording(url)
                        if timeout > 0 {
                            dismissal = Task {
                                try? await Task.sleep(for: .seconds(timeout))
                                if !Task.isCancelled { dismiss() }
                            }
                        }
                    } else { toast(url.pathExtension.lowercased() == "gif" ? "GIF saved" : "Video saved") }
                }
            } catch { report(error) }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let recording {
            quitAfterRecording = true
            recording.toggle()
        } else if history.isWriting {
            finishHistoryAndQuit()
        } else {
            return .terminateNow
        }
        return .terminateLater
    }

    private func finishHistoryAndQuit() {
        Task {
            await history.finish()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
    }

    func accept(_ shot: Shot) {
        dismiss()
        var saved = false
        let copied = autoCopy && copy(shot, close: false)
        if autoSave {
            do {
                guard let data = shot.exportData else { throw CaptureFailure.export }
                _ = try Files.save(data, to: folder, at: shot.date, template: ExportOptions.template, jpeg: ExportOptions.jpeg)
                saved = true
                message = copied ? "Copied and saved" : "Image saved"
            } catch { report(error) }
        }
        let needsDestination = !copied && !saved && afterCapture != "editor"
        history.add(shot) { [weak self] in
            if needsDestination { self?.edit(shot) }
        }
        let needsPreview = needsDestination && !history.enabled
        if afterCapture == "editor" { edit(shot) }
        else if afterCapture == "preview" || needsPreview {
            showPreview(shot)
            if timeout > 0 && !needsPreview {
                dismissal = Task {
                    try? await Task.sleep(for: .seconds(timeout))
                    if !Task.isCancelled { dismiss() }
                }
            }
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
        panel.allowedContentTypes = [ExportOptions.jpeg ? .jpeg : .png]
        panel.directoryURL = folder
        panel.nameFieldStringValue = ExportOptions.name(shot.date)
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            guard let png = shot.exportData else { throw CaptureFailure.export }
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
        lastPreview = .image(shot)
        let card = PreviewCard(shot: shot, controller: self)
        preview = floating(card, size: card.size)
    }

    private func showRecording(_ url: URL) {
        dismiss()
        lastPreview = .movie(url)
        let w = ExportOptions.previewWidth
        preview = floating(RecordingCard(url: url, controller: self), size: CGSize(width: w, height: w*0.56+58))
    }

    func restorePreview() {
        popover.performClose(nil)
        dismiss()
        switch lastPreview {
        case .image(let shot): showPreview(shot)
        case .movie(let url) where FileManager.default.fileExists(atPath: url.path): showRecording(url)
        default: toast("No preview available")
        }
    }

    func forgetPreview() { dismiss(); lastPreview = nil }

    func toast(_ text: String) {
        dismiss()
        let content = Label(text, systemImage: "checkmark.circle.fill")
            .font(.system(size: 14, weight: .medium))
            .symbolRenderingMode(.hierarchical)
            .frame(width: 190, height: 46).overlaySurface(Capsule())
        preview = floating(content, size: NSSize(width: 190, height: 46))
        dismissal = Task {
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { dismiss() }
        }
    }

    private func floating<Content: View>(_ rootView: Content, size: NSSize) -> FloatingPanel {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
        let frame = screen.visibleFrame
        let rect = NSRect(origin: corner.origin(in: frame, size: size), size: size)
        let panel = FloatingPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.swipe = { [weak self] in self?.dismiss() }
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
        let panel = floating(PinnedShot(shot: shot, change: { [weak self] action in
            guard let pin = self?.pins[id] else { return }
            switch action {
            case .size(let scale):
                let w = size.width*scale, h = size.height*scale
                pin.setFrame(CGRect(x: pin.frame.midX-w/2, y: pin.frame.midY-h/2, width: w, height: h), display: true)
            case .opacity(let value): pin.alphaValue = value
            case .lock: pin.ignoresMouseEvents = true
            }
        }) { [weak self] in
            self?.pins.removeValue(forKey: id)?.orderOut(nil)
        }, size: size)
        panel.pinned = true
        panel.swipe = nil
        panel.center()
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX + CGFloat(pins.count % 6) * 24,
                                     y: panel.frame.minY - CGFloat(pins.count % 6) * 24))
        pins[id] = panel
    }

    func unlockPins() { pins.values.forEach { $0.ignoresMouseEvents = false } }

    func openRecording(_ url: URL) {
        popover.performClose(nil)
        if !NSWorkspace.shared.open(url) { report(CocoaError(.fileReadUnknown)) }
    }

    @objc func openImage() {
        popover.performClose(nil)
        NSApp.activate()
        if let image = chooseImage() { edit(Shot(image: image)) }
    }

    func chooseImage() -> CGImage? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary) else { report(CocoaError(.fileReadCorruptFile)); return nil }
        return image
    }

    func retainEditor(_ window: NSWindow) {
        popover.performClose(nil)
        editors[window] = UUID()
        window.delegate = self
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === recentWindow { recentWindow = nil }
        editors.removeValue(forKey: window)
    }

    func edit(_ shot: Shot) { edit(shot, project: nil) }

    func edit(_ shot: Shot, project: MarkupDocument?) {
        popover.performClose(nil)
        if let editor = editors.first(where: { $0.value == shot.id })?.key {
            NSApp.activate()
            editor.makeKeyAndOrderFront(nil)
            return
        }
        dismiss()
        guard let visible = NSScreen.main?.visibleFrame else { return }
        let ratio = CGFloat(shot.image.width) / CGFloat(shot.image.height)
        let imageWidth = min(960, visible.width - 96, max(240, visible.height - 210) * ratio)
        let size = CGSize(width: min(visible.width - 48, max(890, imageWidth + 48)), height: max(400, imageWidth / ratio + 90))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let session = MarkupSession(shot: shot, controller: self, window: window)
        if let project { session.document = project }
        window.contentMinSize = CGSize(width: 520, height: 330)
        window.contentView = NSHostingView(rootView: Editor(session: session))
        window.center()
        window.cascadeTopLeft(from: NSPoint(x: window.frame.minX + CGFloat(editors.count % 6) * 22, y: window.frame.maxY - CGFloat(editors.count % 6) * 22))
        editors[window] = shot.id
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
