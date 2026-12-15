import SwiftUI
import SnipCore

struct CanvasHost: NSViewRepresentable {
    @Binding var document: MarkupDocument
    let tool: Mark.Tool
    let color: NSColor
    let weight: CGFloat

    func makeNSView(context: Context) -> MarkupView { MarkupView(frame: .zero) }
    func updateNSView(_ view: MarkupView, context: Context) {
        view.host = self
        view.needsDisplay = true
        view.window?.invalidateCursorRects(for: view)
    }
}

final class MarkupView: NSView, NSTextFieldDelegate {
    private var textInput: (field: NSTextField, mark: Mark)?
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
        guard host != nil else { return }
        addCursorRect(imageRect, cursor: host.tool == .text ? .iBeam : .crosshair)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, scale > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -2), blur: 10,
                          color: NSColor.black.withAlphaComponent(0.16).cgColor)
        context.setFillColor(NSColor.windowBackgroundColor.cgColor)
        context.fill(imageRect)
        context.restoreGState()
        context.translateBy(x: imageRect.minX, y: imageRect.minY)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -region.minX, y: -region.minY)
        context.clip(to: region)
        host.document.draw(in: context)
        if let draft, draft.tool == .crop {
            context.addRect(region)
            context.addRect(draft.rect)
            context.setFillColor(NSColor.black.withAlphaComponent(0.48).cgColor)
            context.fillPath(using: .evenOdd)
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(1.5 / scale)
            context.stroke(draft.rect)
        } else {
            draft?.draw(in: context)
        }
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
        let mark = Mark(host.tool, points: [start, start], color: host.color,
                        width: max(1, host.weight / scale))
        if host.tool == .text {
            beginText(mark, at: convert(event.locationInWindow, from: nil))
            return
        }
        draft = mark
        needsDisplay = true
    }

    private func beginText(_ mark: Mark, at location: CGPoint) {
        let field = NSTextField()
        field.placeholderString = "Text"
        field.font = .systemFont(ofSize: mark.width * scale * 6, weight: .bold)
        field.textColor = mark.color
        field.setAccessibilityLabel("Annotation")
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        let width = min(max(120, imageRect.maxX - location.x), 360)
        let height = field.fittingSize.height
        field.frame = CGRect(x: min(location.x - 3, bounds.maxX - width),
                             y: min(location.y - 2, bounds.maxY - height), width: width, height: height)
        textInput = (field, mark)
        addSubview(field)
        window?.makeFirstResponder(field)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard var input = textInput else { return }
        textInput = nil
        input.mark.text = input.field.stringValue
        input.field.removeFromSuperview()
        let font = NSFont.systemFont(ofSize: input.mark.width * 6, weight: .bold)
        let size = (input.mark.text as NSString).size(withAttributes: [.font: font])
        let start = input.mark.points[0]
        input.mark.points[0] = CGPoint(x: max(region.minX, min(start.x, region.maxX - size.width)),
                                       y: max(region.minY, min(start.y, region.maxY - size.height)))
        host.document.add(input.mark)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(cancelOperation(_:)) else { return false }
        let field = textInput?.field
        textInput = nil
        field?.removeFromSuperview()
        return true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let tool = draft?.tool else { return }
        if tool == .pen { draft?.points.append(point(event)) }
        else { draft?.points[1] = point(event) }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDragged(with: event)
        if let draft { host.document.add(draft) }
        draft = nil
        needsDisplay = true
    }
}
