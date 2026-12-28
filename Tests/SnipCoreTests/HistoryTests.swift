import AppKit
import XCTest
@testable import SnipCore

final class HistoryTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
    }

    private func image() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 960, height: 540, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor.systemBlue.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 960, height: 540))
        return try XCTUnwrap(context.makeImage())
    }

    func testGallerySurvivesReopeningBeyondMenuLimit() async throws {
        let store = HistoryStore(directory: root)
        let shot = try image()
        let date = Date()
        var ids = [UUID]()
        for index in 0..<12 {
            let id = UUID()
            ids.append(id)
            _ = try await store.addScreenshot(shot, id: id, date: date.addingTimeInterval(Double(index)))
        }
        let reopened = HistoryStore(directory: root)
        let items = try await reopened.load()
        XCTAssertEqual(items.map(\.id), ids.reversed())
        let last = try XCTUnwrap(items.last)
        XCTAssertEqual(last.date.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(last.dimensions, "960 × 540")
        let small = await reopened.loadThumbnail(for: last)
        XCTAssertEqual(small?.width, 480)
        XCTAssertEqual(small?.height, 270)
        let full = await reopened.loadScreenshot(for: last)
        XCTAssertEqual(full?.width, 960)
        XCTAssertEqual(full?.height, 540)
        let attributes = try FileManager.default.attributesOfItem(atPath: root.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o700)
    }

    func testRetentionAndRemovalDeleteOnlyHistoryCopies() async throws {
        let store = HistoryStore(directory: root)
        let shot = try image()
        let now = Date()
        let boundary = try XCTUnwrap(HistoryRetention.week.cutoff(at: now))
        let old = try await store.addScreenshot(shot, id: UUID(), date: boundary)
        let recent = try await store.addScreenshot(shot, id: UUID(), date: boundary.addingTimeInterval(1))
        let saved = root.appendingPathComponent("Separate export.png")
        try FileManager.default.copyItem(at: store.file(for: old), to: saved)
        let all = try await store.prune([recent, old], retention: .forever, now: now)
        XCTAssertEqual(all.count, 2)
        let kept = try await store.prune(all, retention: .week, now: now)
        XCTAssertEqual(kept.map(\.id), [recent.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(for: old).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.thumbnail(for: old).path))
        try await store.remove(recent.id)
        try await store.remove(recent.id)
        let remaining = try await store.load()
        XCTAssertTrue(remaining.isEmpty)
        try await store.clear()
        XCTAssertNotNil(Files.loadCapture(saved))
    }

    func testDamageDoesNotHideHealthyEntriesOrFollowForeignPaths() async throws {
        let store = HistoryStore(directory: root)
        let shot = try image()
        let valid = try await store.addScreenshot(shot, id: UUID(), date: Date())
        let missing = try await store.addScreenshot(shot, id: UUID(), date: Date())
        try FileManager.default.removeItem(at: store.file(for: missing))
        let malformed = root.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: malformed, withIntermediateDirectories: false)
        try Data("invalid".utf8).write(to: malformed.appendingPathComponent("capture.json"))
        let unrelated = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: unrelated, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent(UUID().uuidString), withDestinationURL: unrelated)
        let items = try await store.load()
        XCTAssertEqual(items.map(\.id), [valid.id])
        try await store.clear()
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.thumbnail(for: missing).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: malformed.path))
    }

    func testStartupRemovesInterruptedWritesAndExpiredCaptures() async throws {
        let store = HistoryStore(directory: root)
        let now = Date()
        let old = try await store.addScreenshot(image(), id: UUID(), date: now.addingTimeInterval(-31 * 86400))
        let new = try await store.addScreenshot(image(), id: UUID(), date: now)
        let discard = root.appendingPathComponent(".pending-" + UUID().uuidString)
        let unrelated = root.appendingPathComponent(".pending-unrelated")
        for folder in [discard, unrelated] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        }
        let items = try await HistoryStore(directory: root).restore(retention: .month, now: now)
        XCTAssertEqual(items.map(\.id), [new.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file(for: old).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: discard.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))
    }

    func testFailedImportLeavesNoPartialHistoryEntry() async throws {
        let store = HistoryStore(directory: root)
        let missing = root.appendingPathComponent("missing.mp4")
        do {
            _ = try await store.addRecording(missing, date: Date())
            XCTFail("Missing recording was stored")
        } catch {
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        }
    }
}
