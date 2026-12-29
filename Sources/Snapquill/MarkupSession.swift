import AppKit
import SnipCore

/// Each editor owns its document, toolbar actions and undo history.
@MainActor
final class MarkupSession: NSResponder, ObservableObject, NSToolbarDelegate, NSMenuItemValidation {
    @Published var document: MarkupDocument {
        didSet { updateToolbar() }
    }

    @Published var tool: Mark.Tool = .arrow
    @Published var selection: UUID?
    @Published var color: NSColor = .systemRed
    @Published var weight: CGFloat = 4
    @Published var dashed = false
    @Published var head: Mark.Head = .solid
    @Published var typeface: Mark.Typeface = .bold
    @Published var cropRatio: CGFloat = 0
    @Published var privacy: Mark.Tool = .pixelate
    weak var canvas: MarkupView?

    var selected: Mark? { document.marks.first { $0.id == selection } }
    var activeTool: Mark.Tool { selected?.tool ?? tool }

    func choose(_ next: Mark.Tool) {
        window?.makeFirstResponder(canvas)
        selection = nil
        if next == .highlight && tool != .highlight { color = .systemYellow }
        if tool == .highlight && next != .highlight && color == .systemYellow { color = .systemRed }
        if [.pixelate, .blur, .redact].contains(next) { privacy = next }
        tool = next
    }

    func changePrivacy(_ effect: Mark.Tool) {
        guard var mark = selected else { choose(effect); return }
        guard mark.tool != effect else { return }
        mark.tool = effect
        mark.image = nil
        document.replace(mark)
        privacy = effect
    }

    func select(_ mark: Mark?) {
        selection = mark?.id
        if let mark {
            color = mark.color
            weight = min(16, max(1, mark.width * (canvas?.scale ?? 1)))
            head = mark.head
            typeface = mark.typeface
            dashed = mark.dashed
        }
    }

    func restyle(group: UUID? = nil, _ change: (inout Mark) -> Void) {
        guard var mark = selected else { return }
        change(&mark)
        document.replace(mark, group: group)
    }

    func insertImage() {
        window?.makeFirstResponder(canvas)
        guard let image = controller?.chooseImage() else { return }
        let bounds = document.bounds
        let ratio = min(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height), 1.6) * 0.6
        let w = CGFloat(image.width) * ratio / 2, h = CGFloat(image.height) * ratio / 2
        var mark = Mark(.image, points: [CGPoint(x: bounds.midX - w, y: bounds.midY - h),
                                         CGPoint(x: bounds.midX + w, y: bounds.midY + h)], color: color,
                        width: weight / (canvas?.scale ?? 1))
        mark.image = image
        document.add(mark)
        choose(.select)
        select(mark)
    }

    private weak var window: NSWindow?
    private(set) weak var controller: Controller?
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
        let size = document.frame
        window?.title = "\(Int(size.width)) × \(Int(size.height))"
        undoItem.isEnabled = document.canUndo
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

    @objc func undoMark() { window?.makeFirstResponder(canvas); selection = nil; document.undo() }
    @objc func redoMark() { window?.makeFirstResponder(canvas); selection = nil; document.redo() }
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
