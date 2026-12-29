import AppKit
import XCTest
@testable import SnipCore

final class FeatureTests: XCTestCase {
    private func image(_ w: Int = 240, _ h: Int = 320) throws -> CGImage {
        let c = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4*w,
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let ptr = try XCTUnwrap(c.data).assumingMemoryBound(to: UInt32.self)
        var seed: UInt32 = 197
        for i in 0..<w*h {
            seed = seed &* 1664525 &+ 1013904223
            ptr[i] = 0xff000000 | (seed & 0x00ffffff)
        }
        return try XCTUnwrap(c.makeImage())
    }

    private func bytes(_ image: CGImage) throws -> Data {
        let c = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                       bytesPerRow: 4*image.width, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Data(bytes: try XCTUnwrap(c.data), count: image.width*image.height*4)
    }

    func testScrollStitchExactContentBothDirections() throws {
        for horizontal in [false,true] {
            let input = try image(320,320)
            func crop(_ offset: Int) throws -> CGImage {
                let box = horizontal ? CGRect(x: offset,y: 0,width: 160,height: 320)
                                     : CGRect(x: 0,y: offset,width: 320,height: 160)
                return try XCTUnwrap(input.cropping(to: box))
            }
            var sequence = try ScrollCapture(first: crop(0), horizontal: horizontal)
            XCTAssertEqual(try sequence.append(crop(0)), .unchanged)
            XCTAssertEqual(try sequence.append(crop(160)), .lost)
            for i in [3,65,112,160] { XCTAssertEqual(try sequence.append(crop(i)), .appended) }
            XCTAssertEqual(sequence.length,320)
            XCTAssertEqual(sequence.count,5)
            let result = try XCTUnwrap(sequence.render())
            XCTAssertEqual(try bytes(result), try bytes(input))
        }
    }

    func testProjectAndPresets() throws {
        var doc = try MarkupDocument(image())
        var b = Backdrop()
        b.colors = [.red,.orange]
        b.photo = try image(60,40)
        b.ratio = 1
        b.alignment = CGPoint(x: 0.1, y: 0.9)
        let style = try Backdrop.preset(b.preset())
        XCTAssertEqual(style.photo?.width,60)
        doc.setBackdrop(style)
        var text = Mark(.text,points: [.zero, .zero],color: .blue,width: 4,text:"Snap")
        text.typeface = .mono
        doc.add(text)
        var insert = Mark(.image,points: [.zero, CGPoint(x: 80,y: 55)],color: .yellow,width: 3)
        insert.image = try image(80,55)
        doc.add(insert)
        doc.add(Mark(.pixelate,points: [.zero, CGPoint(x: 35,y: 35)],color: .black,width: 4))
        var reopened = try MarkupDocument(project: doc.project())
        XCTAssertFalse(reopened.canUndo)
        XCTAssertEqual(reopened.marks.count,3)
        XCTAssertEqual(reopened.marks[0].typeface,.mono)
        XCTAssertEqual(reopened.marks[1].image?.width,80)
        XCTAssertNotNil(reopened.marks[2].image)
        XCTAssertEqual(reopened.frame.width,reopened.frame.height)
        XCTAssertEqual(reopened.backdrop.alignment, b.alignment)
        reopened.remove(reopened.marks[0].id)
        XCTAssertEqual(reopened.marks.count,2)
        reopened.undo()
        XCTAssertEqual(reopened.marks.count,3)
        XCTAssertThrowsError(try MarkupDocument(project: Data("broken".utf8)))
    }

    func testAutomaticAlignmentCentersOffsetContent() throws {
        let c = try XCTUnwrap(CGContext(data: nil, width: 160, height: 160, bitsPerComponent: 8, bytesPerRow: 640,
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.setFillColor(NSColor.white.cgColor)
        c.fill(CGRect(x: 0, y: 0, width: 160, height: 160))
        c.setFillColor(NSColor.black.cgColor)
        c.fill(CGRect(x: 8, y: 60, width: 40, height: 40))
        var doc = MarkupDocument(try XCTUnwrap(c.makeImage()))
        var style = Backdrop()
        style.colors = [.blue]
        style.padding = 80
        doc.setBackdrop(style)
        style.alignment = doc.balancedAlignment()
        doc.setBackdrop(style)
        XCTAssertEqual(doc.frame.midX, 28, accuracy: 1)
        XCTAssertEqual(doc.frame.midY, 80, accuracy: 1)
    }

    func testRotationAndFlipUndo() throws {
        var doc = try MarkupDocument(image())
        let source = try bytes(doc.source)
        XCTAssertTrue(doc.transform(.clockwise))
        XCTAssertEqual(doc.source.width,320)
        XCTAssertTrue(doc.transform(.counterclockwise))
        XCTAssertEqual(try bytes(doc.source),source)
        XCTAssertTrue(doc.transform(.horizontal))
        XCTAssertNotEqual(try bytes(doc.source),source)
        doc.undo()
        XCTAssertEqual(try bytes(doc.source),source)
        XCTAssertFalse(doc.transform(.resize(-1,40)))
        XCTAssertTrue(doc.transform(.resize(100,50)))
        XCTAssertEqual(doc.source.height,50)
    }

    func testFilenameTemplateAndCollision() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temp) }
        let date = Date()
        let template = "../../Demo:{time}"
        let first = try Files.save(Data([1]), to: temp, at: date, template: template, jpeg: true)
        let next = try Files.save(Data([2]), to: temp, at: date, template: template, jpeg: true)
        XCTAssertEqual(first.deletingLastPathComponent().path,temp.path)
        XCTAssertEqual(first.pathExtension,"jpg")
        XCTAssertTrue(next.lastPathComponent.hasSuffix(" 2.jpg"))
        XCTAssertFalse(first.lastPathComponent.contains("{"))
        XCTAssertEqual(try Data(contentsOf: first),Data([1]))
    }
}
