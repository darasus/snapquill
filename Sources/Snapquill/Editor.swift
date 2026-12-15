import SwiftUI
import SnipCore

extension Mark.Tool {
    var symbol: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .box: return "rectangle"
        case .pen: return "pencil.tip"
        case .redact: return "rectangle.fill"
        case .text: return "textformat"
        case .crop: return "crop"
        }
    }
}

struct Editor: View {
    @State private var document: MarkupDocument
    @State private var tool = Mark.Tool.arrow
    @State private var color = Color.red
    @State private var weight = 4.0
    @State private var label = ""
    @ObservedObject var controller: Controller
    let close: () -> Void

    init(shot: Shot, controller: Controller, close: @escaping () -> Void) {
        _document = State(initialValue: MarkupDocument(shot.image))
        self.controller = controller
        self.close = close
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(Mark.Tool.allCases, id: \.self) { item in
                    IconButton(item.rawValue, item.symbol) { tool = item }
                        .foregroundStyle(tool == item ? Color.white : .primary)
                        .background(tool == item ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8))
                }
                Divider().frame(height: 22)
                if tool != .redact && tool != .crop {
                    ColorPicker("Color", selection: $color, supportsOpacity: false).labelsHidden()
                    Slider(value: $weight, in: 1...14, step: 1).frame(width: 85).help("Stroke size")
                }
                Spacer()
                IconButton("Undo", "arrow.uturn.backward") { document.undo() }
                    .keyboardShortcut("z").disabled(document.marks.isEmpty)
                IconButton("Redo", "arrow.uturn.forward") { document.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(document.redoStack.isEmpty)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            if tool == .text {
                HStack {
                    TextField("Type a label, then click the image to place it", text: $label)
                        .textFieldStyle(.roundedBorder)
                    Text("Click to place").foregroundStyle(.secondary)
                }.padding(10)
            }
            CanvasHost(document: $document, tool: tool, color: NSColor(color), weight: weight, label: label)
                .padding(24)
                .background(.black.opacity(0.11))
            Divider()
            HStack {
                Text("\(Int(document.bounds.width)) × \(Int(document.bounds.height)) px")
                    .foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("Save As…") { export(copy: false) }.keyboardShortcut("s")
                Button("Copy & Close") { export(copy: true) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
            }
            .controlSize(.large).padding(14)
        }
        .frame(minWidth: 630, minHeight: 420)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func export(copy: Bool) {
        guard let image = document.render() else { controller.report(CaptureFailure.export); return }
        let shot = Shot(image: image)
        if copy {
            if controller.copy(shot) { close() }
        } else {
            controller.save(shot)
        }
    }
}

private struct CanvasHost: NSViewRepresentable {
    @Binding var document: MarkupDocument
    let tool: Mark.Tool
    let color: NSColor
    let weight: CGFloat
    let label: String

    func makeNSView(context: Context) -> MarkupView { MarkupView(frame: .zero) }
    func updateNSView(_ view: MarkupView, context: Context) {
        view.host = self
        view.needsDisplay = true
    }
}

private final class MarkupView: NSView {
    var host: CanvasHost!
    private var draft: Mark?
    override var isFlipped: Bool { true }
    private var region: CGRect { host.document.bounds }
    private var scale: CGFloat { min(bounds.width / region.width, bounds.height / region.height) }
    private var imageRect: CGRect {
        let w = region.width * scale, h = region.height * scale
        return CGRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, scale > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: imageRect.minX, y: imageRect.minY)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -region.minX, y: -region.minY)
        context.clip(to: region)
        host.document.draw(in: context)
        draft?.draw(in: context)
    }

    private func point(_ event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        let x = region.minX + (local.x - imageRect.minX) / scale
        let y = region.minY + (local.y - imageRect.minY) / scale
        return CGPoint(x: min(region.maxX, max(region.minX, x)), y: min(region.maxY, max(region.minY, y)))
    }

    override func mouseDown(with event: NSEvent) {
        guard imageRect.contains(convert(event.locationInWindow, from: nil)) else { return }
        window?.makeFirstResponder(nil)
        let start = point(event)
        draft = Mark(host.tool, points: [start, start], color: host.color,
                     width: max(1, host.weight / scale), text: host.label)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let tool = draft?.tool else { return }
        if tool == .pen { draft?.points.append(point(event)) }
        else if tool != .text { draft?.points[1] = point(event) }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        if let draft { host.document.add(draft) }
        draft = nil
        needsDisplay = true
    }
}
