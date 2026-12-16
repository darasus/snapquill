import AppKit
import XCTest
@testable import SnipCore

final class CoreTests: XCTestCase {
    func testCaptureModes() {
        XCTAssertTrue(CaptureMode.area.arguments.contains("-s"))
        XCTAssertEqual(CaptureMode.area.arguments, CaptureMode.text.arguments)
        XCTAssertTrue(CaptureMode.window.arguments.contains("-w"))
        XCTAssertFalse(CaptureMode.screen.arguments.contains("-i"))
        XCTAssertTrue(CaptureMode.screen.arguments.contains("-m"))
        for mode in CaptureMode.allCases {
            XCTAssertFalse(mode.arguments.contains("-c"))
        }
    }

    func testCaptureCanBeExportedAfterTemporaryFileRemoval() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        let original = try sample().source
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: original).representation(using: .png, properties: [:]))
        try png.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let image = try XCTUnwrap(Files.loadCapture(url))
        try FileManager.default.removeItem(at: url)

        let exported = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        let decoded = try XCTUnwrap(NSBitmapImageRep(data: exported))
        XCTAssertEqual(decoded.pixelsWide, original.width)
        XCTAssertLessThan(try XCTUnwrap(decoded.colorAt(x: 2, y: 2)).redComponent, 0.1)
        XCTAssertGreaterThan(try XCTUnwrap(decoded.colorAt(x: 2, y: 70)).redComponent, 0.9)
    }

    func testRepeatedSaveNeverOverwrites() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let date = Date()
        let first = try Files.save(Data([1]), to: dir, at: date)
        let second = try Files.save(Data([2]), to: dir, at: date)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try Data(contentsOf: first), Data([1]))
        XCTAssertEqual(try Data(contentsOf: second), Data([2]))
        XCTAssertEqual(second.pathExtension, "png")
    }

    func testHistory() {
        struct Item: Identifiable { let id: Int }
        var history = History<Item>(limit: 2)
        for id in [1, 2, 3, 2] { history.add(Item(id: id)) }
        XCTAssertEqual(history.items.map(\.id), [2, 3])
        history.remove(2)
        XCTAssertEqual(history.items.map(\.id), [3])
        history.clear()
        XCTAssertTrue(history.items.isEmpty)
    }

    private func sample() throws -> MarkupDocument {
        let context = try XCTUnwrap(CGContext(data: nil, width: 100, height: 80, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 80))
        context.setFillColor(NSColor.blue.cgColor)
        context.fill(CGRect(x: 0, y: 60, width: 100, height: 20))
        return MarkupDocument(try XCTUnwrap(context.makeImage()))
    }

    private func mark(_ tool: Mark.Tool, from x: CGFloat, _ y: CGFloat, to u: CGFloat, _ v: CGFloat) -> Mark {
        Mark(tool, points: [CGPoint(x: x, y: y), CGPoint(x: u, y: v)], color: .red, width: 3)
    }

    func testExportUsesTopLeftCoordinatesAndFlattensRedaction() throws {
        var doc = try sample()
        doc.add(mark(.redact, from: 30, 25, to: 10, 10))
        doc.add(mark(.crop, from: 55, 55, to: 5, 5))
        let image = try XCTUnwrap(doc.render())
        XCTAssertEqual(image.width, 50)
        XCTAssertEqual(image.height, 50)
        let rep = NSBitmapImageRep(cgImage: image)
        let top = try XCTUnwrap(rep.colorAt(x: 2, y: 2))
        XCTAssertLessThan(top.redComponent, 0.1)
        XCTAssertGreaterThan(top.blueComponent, 0.9)
        let redaction = try XCTUnwrap(rep.colorAt(x: 10, y: 10))
        XCTAssertLessThan(redaction.blueComponent, 0.01)
        XCTAssertEqual(redaction.alphaComponent, 1)
        XCTAssertGreaterThan(try XCTUnwrap(rep.colorAt(x: 10, y: 38)).redComponent, 0.9)
    }

    func testUndoNestedCropAndBranch() throws {
        var doc = try sample()
        doc.add(mark(.crop, from: 20, 10, to: 80, 60))
        doc.add(mark(.crop, from: 40, 30, to: 90, 70))
        XCTAssertEqual(doc.bounds, CGRect(x: 40, y: 30, width: 40, height: 30))
        doc.undo()
        XCTAssertEqual(doc.bounds.width, 60)
        doc.redo()
        XCTAssertEqual(doc.bounds.width, 40)
        doc.undo()
        doc.add(mark(.arrow, from: 23, 12, to: 44, 44))
        XCTAssertTrue(doc.redoStack.isEmpty)
        doc.add(mark(.crop, from: 5, 5, to: 5, 8))
        doc.add(mark(.crop, from: 2, 2, to: 8, 8))
        XCTAssertEqual(doc.marks.count, 2)
    }

    func testDrawingToolsProduceVisibleInk() throws {
        for tool in [Mark.Tool.arrow, .box, .pen, .text] {
            var doc = try sample()
            var stroke = mark(tool, from: 10, 25, to: 77, 52)
            stroke.text = "Test"
            doc.add(stroke)
            let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(doc.render()))
            let ink = (22..<70).contains { y in
                (5..<90).contains { x in
                    guard let pixel = rep.colorAt(x: x, y: y) else { return false }
                    return pixel.redComponent > 0.9 && pixel.greenComponent < 0.2
                }
            }
            XCTAssertTrue(ink, "No ink for \(tool)")
        }
    }
}

extension CoreTests {
    func testModeSpecificOptions() {
        for mode in CaptureMode.allCases {
            let args = mode.arguments(pointer: true, shadows: true)
            XCTAssertEqual(args.contains("-C"), mode == .screen)
            XCTAssertFalse(args.contains("-o"))
            XCTAssertEqual(mode.arguments.contains("-o"), mode == .window)
        }
    }

    func testEditMoveDeleteAndHitTesting() throws {
        var doc = try sample()
        var line = mark(.line, from: 4, 25, to: 80, 25)
        XCTAssertTrue(line.hit(CGPoint(x: 24, y: 25), tolerance: 2))
        XCTAssertFalse(line.hit(CGPoint(x: 24, y: 34), tolerance: 2))
        doc.add(line)
        line.points[1].y += 36
        line.dashed = true
        doc.replace(line)
        XCTAssertEqual(doc.marks.count, 1)
        doc.remove(line.id)
        XCTAssertTrue(doc.marks.isEmpty)
        doc.undo()
        XCTAssertTrue(try XCTUnwrap(doc.marks.first).dashed)
        doc.undo()
        XCTAssertEqual(doc.marks.first?.points.last?.y, 25)
        doc.redo()
        XCTAssertEqual(doc.marks.first?.points.last?.y, 61)
    }

    func testBackdropStaysInsideItsFrameOnALargerCanvas() throws {
        var doc = try sample()
        var backdrop = Backdrop()
        backdrop.colors = [.blue, .green]
        backdrop.padding = 10
        doc.setBackdrop(backdrop)
        // The editor has a margin on every side, unlike an exported bitmap.
        let canvas = try XCTUnwrap(CGContext(data: nil, width: 160, height: 140,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        canvas.translateBy(x: 30, y: 30)
        doc.draw(in: canvas)
        let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(canvas.makeImage()))
        for (x, y) in [(80, 10), (80, 130), (10, 70), (150, 70)] {
            XCTAssertEqual(try XCTUnwrap(rep.colorAt(x: x, y: y)).alphaComponent, 0)
        }
        XCTAssertEqual(try XCTUnwrap(rep.colorAt(x: 80, y: 25)).alphaComponent, 1)
    }

    func testCroppedBackdropMatchesOutputAndUndo() throws {
        var doc = try sample()
        var backdrop = Backdrop()
        backdrop.colors = [.red, .red]
        backdrop.padding = 8
        backdrop.radius = 6
        backdrop.shadow = false
        doc.setBackdrop(backdrop)
        XCTAssertTrue(doc.canUndo)
        doc.add(mark(.crop, from: 10, 5, to: 60, 65))
        let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(doc.render()))
        XCTAssertEqual(rep.pixelsWide, 66)
        XCTAssertEqual(rep.pixelsHigh, 76)
        XCTAssertGreaterThan(try XCTUnwrap(rep.colorAt(x: 8, y: 8)).redComponent, 0.9)
        XCTAssertGreaterThan(try XCTUnwrap(rep.colorAt(x: 32, y: 12)).blueComponent, 0.9)
        XCTAssertLessThan(try XCTUnwrap(rep.colorAt(x: 32, y: 12)).redComponent, 0.1)
        doc.undo()
        doc.undo()
        XCTAssertFalse(doc.canUndo)
        XCTAssertEqual(doc.frame, doc.bounds)
        doc.redo()
        XCTAssertEqual(doc.frame.width, 116)
    }

    func testEffectsIncludeEarlierLayersAndRefreshWhenTheyChange() throws {
        for tool in [Mark.Tool.blur, .pixelate] {
            var doc = try sample()
            var fill = mark(.fill, from: 10, 24, to: 90, 72)
            doc.add(fill)
            doc.add(mark(tool, from: 20, 32, to: 70, 60))
            XCTAssertNotNil(doc.marks.last?.image)
            func pixel() throws -> NSColor {
                try XCTUnwrap(NSBitmapImageRep(cgImage: XCTUnwrap(doc.render())).colorAt(x: 30, y: 50))
            }
            XCTAssertLessThan(try pixel().greenComponent, 0.1)
            fill.color = .green
            doc.replace(fill)
            XCTAssertGreaterThan(try pixel().greenComponent, 0.9)
            XCTAssertLessThan(try pixel().redComponent, 0.1)
            doc.undo()
            XCTAssertLessThan(try pixel().greenComponent, 0.1)
        }
    }

    func testSpotlightHighlightAndImage() throws {
        var doc = try sample()
        doc.add(mark(.spotlight, from: 20, 21, to: 80, 70))
        doc.add(mark(.highlight, from: 25, 30, to: 75, 30))
        var overlay = mark(.image, from: 30, 40, to: 70, 65)
        overlay.image = doc.source
        doc.add(overlay)
        let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(doc.render()))
        XCTAssertLessThan(try XCTUnwrap(rep.colorAt(x: 8, y: 70)).redComponent, 0.5)
        let highlight = try XCTUnwrap(rep.colorAt(x: 50, y: 30))
        XCTAssertGreaterThan(highlight.redComponent, 0.95)
        XCTAssertEqual(highlight.greenComponent, 0.58, accuracy: 0.05)
        XCTAssertLessThan(try XCTUnwrap(rep.colorAt(x: 50, y: 42)).redComponent, 0.1)
        XCTAssertGreaterThan(try XCTUnwrap(rep.colorAt(x: 50, y: 60)).redComponent, 0.9)
    }
}

extension CoreTests {
    func testSliderDragIsOneUndoStep() throws {
        var doc = try sample()
        var arrow = mark(.arrow, from: 6, 8, to: 70, 55)
        doc.add(arrow)
        let group = UUID()
        for size in 4...12 {
            arrow.width = CGFloat(size)
            doc.replace(arrow, group: group)
        }
        doc.undo()
        XCTAssertEqual(doc.marks.first?.width, 3)
        doc.redo()
        XCTAssertEqual(doc.marks.first?.width, 12)
    }
}
