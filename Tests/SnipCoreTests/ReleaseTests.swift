import XCTest
@testable import SnipCore

final class ReleaseTests: XCTestCase {
    private func response(_ version: String = "v0.1.10", draft: Bool = false, preview: Bool = false) -> Data {
        Data("""
        {
          "tag_name": "\(version)", "draft": \(draft), "prerelease": \(preview),
          "assets": [
            {"name": "Snapquill-0.1.10-arm64.dmg", "browser_download_url": "https://example.com/wrong"},
            {"name": "Snapquill-0.1.10-x64.dmg"}
          ]
        }
        """.utf8)
    }

    func testVersionsUseNumericOrdering() throws {
        let releases = try ["0.1.2", "0.1.10", "0.2.0", "0.10.0", "1.0.0"].map { try XCTUnwrap(ReleaseVersion($0)) }
        XCTAssertEqual(releases.reversed().sorted(), releases)
        XCTAssertFalse(releases[2] > releases[2])
        for invalid in ["", "v0.1.2", "0.1", "0.1.2.3", "0.1.2-rc", "00.1.2", "0.-1.2", "0..1.2", "0.1.2/"] {
            XCTAssertNil(ReleaseVersion(invalid))
        }
    }

    func testReleaseTargetsCorrectDiskImage() throws {
        for (silicon, suffix) in [(true, "arm64"), (false, "x64")] {
            let item = try PublishedRelease(data: response(), status: 200, appleSilicon: silicon)
            XCTAssertEqual(item.page.absoluteString, "https://github.com/darasus/snapquill/releases/tag/v0.1.10")
            XCTAssertEqual(item.download?.absoluteString,
                           "https://github.com/darasus/snapquill/releases/download/v0.1.10/Snapquill-0.1.10-\(suffix).dmg")
        }
        let missing = try PublishedRelease(data: response("v1.0.0"), status: 200, appleSilicon: true)
        XCTAssertNil(missing.download)
    }

    func testStableReleaseCanReplaceMatchingPreview() throws {
        let item = try PublishedRelease(data: response(), status: 200, appleSilicon: true)
        XCTAssertTrue(item.isUpdate(for: "0.1.9", preview: false))
        XCTAssertFalse(item.isUpdate(for: "0.1.10", preview: false))
        XCTAssertTrue(item.isUpdate(for: "0.1.10", preview: true))
        XCTAssertFalse(item.isUpdate(for: "0.1.11", preview: true))
        XCTAssertFalse(item.isUpdate(for: nil, preview: false))
    }

    func testRejectsUnexpectedReleasesAndFailures() {
        for data in [response(draft: true), response(preview: true), response("latest"), response("v0.1.2-beta"), Data()] {
            XCTAssertThrowsError(try PublishedRelease(data: data, status: 200, appleSilicon: true))
        }
        for status in [403, 404, 429, 500] {
            XCTAssertThrowsError(try PublishedRelease(data: response(), status: status, appleSilicon: true))
        }
    }

    func testActionSearch() {
        XCTAssertEqual(Command.matching(" "), CaptureMode.allCases.map(Command.capture))
        XCTAssertEqual(Command.matching("OCR"), [.capture(.text)])
        XCTAssertEqual(Command.matching("se").first, .settings)
        XCTAssertEqual(Command.matching("shortcuts"), [.settings])
        XCTAssertEqual(Command.matching("window cap"), [.capture(.window)])
        XCTAssertEqual(Command.matching("version"), [.updates])
        XCTAssertEqual(Command.matching("edit"), [.open])
        XCTAssertTrue(Command.matching("zzz").isEmpty)
    }
}
