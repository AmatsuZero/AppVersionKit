import AppVersionKit
import XCTest

final class AppVersionTests: XCTestCase {
    func testNumericOrderingAndEquality() throws {
        for (higher, lower) in [("3.2.0", "3.1.9"), ("3.10.0", "3.2.0"), ("3.2.1", "3.2.0"), ("4.0.0", "3.99.99")] {
            XCTAssertGreaterThan(try AppVersion(parsing: higher), try AppVersion(parsing: lower))
        }
        let padded = try AppVersion(parsing: "03.02.000")
        XCTAssertEqual(Set([padded, AppVersion(3, 2, 0)]).count, 1)
        XCTAssertEqual(padded.description, "3.2.0")
    }

    func testInvalidVersions() {
        for value in ["", "abc", "3.2", "3.2.0.0", "3.x.0", "-1.0.0", "3..0", "３.2.0", "3.2.0 ", "3.2.0-beta", "3.2.+0"] {
            XCTAssertThrowsError(try AppVersion(parsing: value)) { XCTAssertEqual($0 as? AppVersion.ParseError, .invalidFormat) }
        }
        XCTAssertThrowsError(try AppVersion(parsing: "\(UInt.max)0.0.0")) { XCTAssertEqual($0 as? AppVersion.ParseError, .overflow) }
    }

    func testBuildParsingAndOrdering() throws {
        XCTAssertEqual(try AppBuild(parsing: "1200"), .init(1200, 0, 0))
        XCTAssertEqual(try AppBuild(parsing: "1200.1"), .init(1200, 1, 0))
        XCTAssertEqual(try AppBuild(parsing: "1200.1.2"), .init(1200, 1, 2))
        XCTAssertEqual(try AppBuild(parsing: "001.00.000"), .init(1, 0, 0))
        XCTAssertGreaterThan(try AppBuild(parsing: "1200.0.1"), .init(1200))
        XCTAssertEqual(AppBuild(1200).description, "1200")
        XCTAssertEqual(AppBuild(1200, 1).description, "1200.1")
    }

    func testInvalidBuilds() {
        for value in ["", "1.2.3.4", "1..2", "1.x", "-1", "1.2 ", "１"] {
            XCTAssertThrowsError(try AppBuild(parsing: value)) {
                XCTAssertEqual($0 as? AppBuild.ParseError, .invalidFormat)
            }
        }
        XCTAssertThrowsError(try AppBuild(parsing: "\(UInt.max)0")) {
            XCTAssertEqual($0 as? AppBuild.ParseError, .overflow)
        }
    }
}
