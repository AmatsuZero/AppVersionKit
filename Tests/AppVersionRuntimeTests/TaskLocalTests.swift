@testable import AppVersionRuntime
import AppVersionModel
import XCTest

private struct FixedVersion: AppVersionProvider { let currentVersion = AppVersion(1, 0, 0) }

final class TaskLocalTests: XCTestCase {
    func testDetachedTaskUsesItsOwnScope() async {
        await AppVersionRuntime.withProvider(FixedVersion()) {
            let detachedUsesDefault = await Task.detached { AppVersionRuntime.scopedProvider == nil }.value
            XCTAssertTrue(detachedUsesDefault)
            XCTAssertNotNil(AppVersionRuntime.scopedProvider)
        }
        XCTAssertNil(AppVersionRuntime.scopedProvider)
    }
}
