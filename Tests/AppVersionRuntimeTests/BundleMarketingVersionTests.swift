import AppVersionModel
@testable import AppVersionRuntime
import XCTest

final class BundleMarketingVersionTests: XCTestCase {
    func testValidatesMetadataBeforeComparing() throws {
        let key = "CFBundleShortVersionString"
        XCTAssertEqual(try BundleAppVersionProvider.marketingVersion(in: [key: "2.3.4"]), .init(2, 3, 4))
        XCTAssertThrowsError(try BundleAppVersionProvider.marketingVersion(in: nil)) {
            XCTAssertEqual($0 as? BundleAppVersionProvider.MetadataError, .missing)
        }
        XCTAssertThrowsError(try BundleAppVersionProvider.marketingVersion(in: [key: 12])) {
            XCTAssertEqual($0 as? BundleAppVersionProvider.MetadataError, .expectedString)
        }
        XCTAssertThrowsError(try BundleAppVersionProvider.marketingVersion(in: [key: "2.3"])) {
            XCTAssertEqual($0 as? AppVersion.ParseError, .invalidFormat)
        }
    }

    func testBuildMetadataParsing() {
        let key = "CFBundleVersion"
        XCTAssertEqual(BundleAppVersionProvider.build(in: [key: "1200.1"]), .init(1200, 1, 0))
        XCTAssertNil(BundleAppVersionProvider.build(in: nil))
        for invalid: Any in [1200, "1200.0.0.1", "\(UInt.max)0"] {
            XCTAssertNil(BundleAppVersionProvider.build(in: [key: invalid]))
        }
    }
}
