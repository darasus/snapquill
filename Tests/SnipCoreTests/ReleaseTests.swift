import XCTest
@testable import SnipCore

final class ReleaseTests: XCTestCase {
    func testVersionsUseNumericOrdering() throws {
        let releases = try ["0.1.2", "0.1.10", "0.2.0", "0.10.0", "1.0.0"].map { try XCTUnwrap(ReleaseVersion($0)) }
        XCTAssertEqual(releases.reversed().sorted(), releases)
        XCTAssertFalse(releases[2] > releases[2])
        for invalid in ["", "v0.1.2", "0.1", "0.1.2.3", "0.1.2-rc", "00.1.2", "0.-1.2", "0..1.2", "0.1.2/"] {
            XCTAssertNil(ReleaseVersion(invalid))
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
