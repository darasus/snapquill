import AppKit
import SnipCore

/// Each editor owns its document, toolbar actions and undo history.
@MainActor
final class MarkupSession: NSResponder, ObservableObject, NSToolbarDelegate, NSMenuItemValidation {
    @Published var document: MarkupDocument {
        didSet { updateToolbar() }
    }

    private weak var window: NSWindow?
    private weak var controller: Controller?
    private let undoItem = NSToolbarItem(itemIdentifier: .init("Undo"))
    private let redoItem = NSToolbarItem(itemIdentifier: .init("Redo"))
    private let saveItem = NSToolbarItem(itemIdentifier: .init("Save"))
    private let copyItem = NSToolbarItem(itemIdentifier: .init("Copy"))

    init(shot: Shot, controller: Controller, window: NSWindow) {
        self.document = MarkupDocument(shot.image)
        self.window = window
        self.controller = controller
        super.init()

        nextResponder = window.nextResponder
        window.nextResponder = self
        configure(undoItem, "Undo", "arrow.uturn.backward", #selector(undoMark))
        configure(redoItem, "Redo", "arrow.uturn.forward", #selector(redoMark))
        configure(saveItem, "Save As…", "square.and.arrow.down", #selector(saveImage))
        configure(copyItem, "Copy & Close", nil, #selector(copyImage))
        copyItem.title = "Copy"
        #if compiler(>=6.2)
        if #available(macOS 26, *) { copyItem.style = .prominent }
        #endif

        let toolbar = NSToolbar(identifier: "Markup")
        toolbar.displayMode = .iconOnly
        toolbar.showsBaselineSeparator = false
        toolbar.delegate = self
        window.toolbarStyle = .unified
        window.toolbar = toolbar
        window.titlebarAppearsTransparent = true
        updateToolbar()
    }

    required init?(coder: NSCoder) { fatalError("Use init(shot:controller:window:)") }

    private func configure(_ item: NSToolbarItem, _ label: String, _ symbol: String?, _ action: Selector) {
        item.label = label
        item.toolTip = label
        item.isBordered = true
        item.autovalidates = false
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) }
        item.action = action
        item.target = self
    }

    private func updateToolbar() {
        let size = document.bounds
        window?.title = "\(Int(size.width)) × \(Int(size.height))"
        undoItem.isEnabled = !document.marks.isEmpty
        redoItem.isEnabled = !document.redoStack.isEmpty
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, undoItem.itemIdentifier, redoItem.itemIdentifier,
         .space, saveItem.itemIdentifier, copyItem.itemIdentifier]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        [undoItem, redoItem, saveItem, copyItem].first { $0.itemIdentifier == id }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undoMark): return undoItem.isEnabled
        case #selector(redoMark): return redoItem.isEnabled
        default: return true
        }
    }

    @objc func undoMark() { window?.makeFirstResponder(nil); document.undo() }
    @objc func redoMark() { document.redo() }
    @objc func saveImage() { export(copy: false) }
    @objc func copyImage() { export(copy: true) }

    private func export(copy: Bool) {
        guard let controller, let window, window.makeFirstResponder(nil) else { return }
        guard let image = document.render() else { controller.report(CaptureFailure.export); return }
        let shot = Shot(image: image)
        if copy {
            if controller.copy(shot) { window.close() }
        } else {
            controller.save(shot)
        }
    }
}
