import AppVersionKit
import XCTest
@testable import AppVersionDemo

final class AppVersionDemoTests: XCTestCase {
    func testInstalledBundleMarketingVersion() {
        XCTAssertEqual(DemoFeatures.installedVersion, "2.5.0")
        XCTAssertTrue(AppVersionRuntime.isAvailable(min: .init(2, 5, 0), minBuild: 1))
        XCTAssertFalse(AppVersionRuntime.isAvailable(min: .init(2, 5, 0), minBuild: 2))
        XCTAssertEqual(DemoFeatures.run(as: .installed), ["Feature A", "Feature B"])
    }

    func testVersionBoundaries() {
        XCTAssertEqual(DemoFeatures.run(as: .older), [])
        XCTAssertEqual(DemoFeatures.run(as: .introduced), ["Feature A", "Feature B"])
        XCTAssertEqual(DemoFeatures.run(as: .removed), ["Feature A"])
        XCTAssertEqual(DemoFeatures.run(as: .installed), ["Feature A", "Feature B"])
    }
}
