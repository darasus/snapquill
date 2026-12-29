import SwiftUI
import SnipCore
import Carbon.HIToolbox

struct CanvasHost: NSViewRepresentable {
    @ObservedObject var session: MarkupSession
    func makeNSView(context: Context) -> MarkupView {
        let view = MarkupView(frame: .zero)
        view.session = session
        session.canvas = view
        return view
    }
    func updateNSView(_ view: MarkupView, context: Context) {
        view.needsDisplay = true
        view.window?.invalidateCursorRects(for: view)
    }
}

final class MarkupView: NSView, NSTextFieldDelegate {
    private var textInput: (field: NSTextField, mark: Mark)?
    var session: MarkupSession!
    private var draft: Mark?
    private var drag: (original: Mark, start: CGPoint, handle: Int?)?
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    private var region: CGRect { session.document.frame }
    var scale: CGFloat { max(0.001, min(bounds.width / region.width, bounds.height / region.height)) }
    private var imageRect: CGRect {
        let w = region.width * scale, h = region.height * scale
        return CGRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h)
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard session != nil else { return }
        let cursor = session.tool == .select ? NSCursor.arrow : (session.tool == .text ? .iBeam : .crosshair)
        addCursorRect(imageRect, cursor: cursor)
    }

    private func handles(_ mark: Mark) -> [CGPoint] {
        switch mark.tool {
        case .arrow, .line: return mark.points
        case .counter, .text, .pen, .highlight: return []
        default:
            let r = mark.rect
            return [r.origin, CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
                    CGPoint(x: r.minX, y: r.maxY)]
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -2), blur: 10,
                          color: NSColor.black.withAlphaComponent(0.18).cgColor)
        context.setFillColor(NSColor.windowBackgroundColor.cgColor)
        context.fill(imageRect)
        context.restoreGState()
        context.translateBy(x: imageRect.minX, y: imageRect.minY)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -region.minX, y: -region.minY)
        session.document.draw(in: context, draft: draft)
        if let draft, draft.tool == .crop {
            context.addRect(region)
            context.addRect(draft.rect)
            context.setFillColor(NSColor.black.withAlphaComponent(0.48).cgColor)
            context.fillPath(using: .evenOdd)
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(1.5 / scale)
            context.stroke(draft.rect)
        }
        if let mark = drag == nil ? session.selected : draft {
            context.setStrokeColor(NSColor.controlAccentColor.cgColor)
            context.setLineWidth(1.5 / scale)
            context.setFillColor(NSColor.white.cgColor)
            if mark.tool != .arrow && mark.tool != .line {
                context.stroke(mark.rect.insetBy(dx: -1/scale, dy: -1/scale))
            }
            for p in handles(mark) {
                let r = CGRect(origin: p, size: .zero).insetBy(dx: -4/scale, dy: -4/scale)
                context.fillEllipse(in: r)
                context.strokeEllipse(in: r)
            }
        }
    }

    private func point(_ event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        let x = region.minX + (local.x - imageRect.minX) / scale
        let y = region.minY + (local.y - imageRect.minY) / scale
        let area = session.document.bounds
        return CGPoint(x: min(area.maxX, max(area.minX, x)), y: min(area.maxY, max(area.minY, y)))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard imageRect.contains(convert(event.locationInWindow, from: nil)) else { return }
        let start = point(event)
        if session.tool == .select {
            if let selected = session.selected, let index = handles(selected).firstIndex(where: {
                hypot($0.x - start.x, $0.y - start.y) * scale <= 8
            }) {
                drag = (selected, start, index)
                return
            }
            let hit = session.document.marks.last { $0.hit(start, tolerance: 5 / scale) }
            session.select(hit)
            if let hit {
                if hit.tool == .text && event.clickCount == 2 { beginText(hit) }
                else { drag = (hit, start, nil) }
            }
            return
        }
        var mark = Mark(session.tool, points: [start, start], color: session.color.usingColorSpace(.sRGB) ?? session.color,
                        width: max(1, session.weight / scale))
        if [.box, .line, .arrow, .ellipse].contains(mark.tool) { mark.dashed = session.dashed }
        mark.head = session.head
        mark.typeface = session.typeface
        if mark.tool == .text { beginText(mark); return }
        if mark.tool == .counter {
            let last = session.document.marks.filter { $0.tool == .counter }.compactMap { Int($0.text) }.max() ?? 0
            mark.text = String(last + 1)
        }
        draft = mark
        needsDisplay = true
    }

    private func beginText(_ mark: Mark) {
        let a = mark.points[0]
        let location = CGPoint(x: (a.x-region.minX)*scale + imageRect.minX, y: (a.y-region.minY)*scale + imageRect.minY)
        let field = NSTextField()
        field.placeholderString = "Text"
        field.stringValue = mark.text
        field.font = NSFontManager.shared.convert(mark.font, toSize: mark.width * scale * 6)
        field.textColor = mark.color
        let rgb = mark.color.usingColorSpace(.sRGB) ?? .black
        let lightInk = rgb.redComponent * 0.21 + rgb.greenComponent * 0.72 + rgb.blueComponent * 0.07 > 0.55
        field.backgroundColor = lightInk ? .black : .white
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
        let size = input.mark.rect.size
        let start = input.mark.points[0]
        let area = session.document.bounds
        input.mark.points[0] = CGPoint(x: max(area.minX, min(start.x, area.maxX - size.width)),
                                       y: max(area.minY, min(start.y, area.maxY - size.height)))
        if session.selection == input.mark.id { session.document.replace(input.mark) }
        else { session.document.add(input.mark) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard command == #selector(cancelOperation(_:)) else { return false }
        let field = textInput?.field
        textInput = nil
        field?.removeFromSuperview()
        return true
    }

    override func mouseDragged(with event: NSEvent) {
        var p = point(event)
        let shift = event.modifierFlags.contains(.shift)
        if let drag {
            var mark = drag.original
            if let index = drag.handle {
                if mark.tool == .line || mark.tool == .arrow { mark.points[index] = p }
                else {
                    let anchor = handles(mark)[(index + 2) % 4]
                    if mark.tool == .image && !shift {
                        let ratio = mark.rect.width / mark.rect.height
                        let w = min(abs(p.x - anchor.x), abs(p.y - anchor.y) * ratio)
                        p = CGPoint(x: anchor.x + (p.x < anchor.x ? -w : w),
                                    y: anchor.y + (p.y < anchor.y ? -w : w) / ratio)
                    }
                    mark.points = [anchor, p]
                }
            } else {
                let dx = p.x - drag.start.x, dy = p.y - drag.start.y
                mark.points = mark.points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
            }
            if mark.tool == .pixelate || mark.tool == .blur { mark.image = nil }
            if drag.handle == nil {
                let area = session.document.bounds
                let box = mark.rect
                let dx = max(area.minX - box.minX, min(0, area.maxX - box.maxX))
                let dy = max(area.minY - box.minY, min(0, area.maxY - box.maxY))
                if dx != 0 || dy != 0 {
                    mark.points = mark.points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
                }
            }
            draft = mark
        } else if let tool = draft?.tool, let start = draft?.points.first {
            if tool == .pen || (tool == .highlight && !shift) { draft?.points.append(p) }
            else {
                if tool == .crop && session.cropRatio > 0 {
                    let ratio = session.cropRatio
                    let width = min(abs(p.x-start.x), abs(p.y-start.y)*ratio)
                    p = CGPoint(x: start.x + (p.x < start.x ? -width : width),
                                y: start.y + (p.y < start.y ? -width : width)/ratio)
                } else if shift {
                    let dx = p.x - start.x, dy = p.y - start.y
                    if [.box, .fill, .ellipse].contains(tool) {
                        let side = min(abs(dx), abs(dy))
                        p = CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
                    } else if [.line, .arrow, .highlight].contains(tool) {
                        if abs(dx) > abs(dy) { p.y = start.y } else { p.x = start.x }
                    }
                }
                draft?.points = [start, p]
            }
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if drag == nil || draft != nil || drag?.start != point(event) { mouseDragged(with: event) }
        if let draft {
            if drag == nil { session.document.add(draft) }
            else { session.document.replace(draft) }
        }
        drag = nil
        draft = nil
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_Delete, kVK_ForwardDelete:
            if let id = session.selection { session.document.remove(id); session.selection = nil }
        case kVK_Escape:
            draft = nil
            drag = nil
            session.choose(.select)
            needsDisplay = true
        default:
            if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
               let key = event.charactersIgnoringModifiers?.uppercased(), !key.isEmpty,
               let tool = Mark.Tool.allCases.first(where: { $0.key == key }) {
                session.choose(tool)
            } else { super.keyDown(with: event) }
        }
    }
}
