import AppVersionKit
import Foundation
import XCTest

final class FeatureFlagTests: XCTestCase {
    private struct Enabled: FeatureFlagProvider {
        let key: String
        func isEnabled(_ feature: String) -> Bool { feature == key }
    }

    private final class Reads: FeatureFlagProvider, @unchecked Sendable {
        private let lock = NSLock()
        private var keys: [String] = []
        var queried: [String] { lock.withLock { keys } }
        func isEnabled(_ feature: String) -> Bool {
            lock.withLock { keys.append(feature) }
            return feature == "checkout"
        }
    }

    private struct Version: AppVersionProvider {
        let currentVersion = AppVersion(2, 0, 0)
        let currentBuild: AppBuild? = .init(10)
    }

    func testVersionThenBuildThenExactFeatureKey() {
        let flags = Reads()
        let version = Version()
        AppVersionRuntime.withProvider(version) {
            AppVersionRuntime.withFeatureFlagProvider(flags) {
                XCTAssertTrue(AppVersionRuntime.isAvailable(min: version.currentVersion))
                XCTAssertFalse(AppVersionRuntime.isAvailable(min: .init(2, 0, 1), feature: "checkout"))
                XCTAssertFalse(AppVersionRuntime.isAvailable(max: version.currentVersion, feature: "checkout"))
                XCTAssertFalse(AppVersionRuntime.isAvailable(min: version.currentVersion, minBuild: 11, feature: "checkout"))
                XCTAssertFalse(AppVersionRuntime.isAvailable(feature: " \t"))
                XCTAssertFalse(AppVersionRuntime.isAvailable(feature: ""))
                XCTAssertEqual(flags.queried, [])
                XCTAssertTrue(AppVersionRuntime.isAvailable(min: version.currentVersion, minBuild: 10, feature: "checkout"))
                XCTAssertTrue(AppVersionRuntime.isAvailable(min: .init(1, 9, 0), minBuild: 99, feature: "checkout"))
                XCTAssertFalse(AppVersionRuntime.isAvailable(feature: "Checkout"))
                XCTAssertEqual(flags.queried, ["checkout", "checkout", "Checkout"])
            }
        }
    }

    @MainActor func testScopedOverridesRestoreAfterErrorAndChildTasksInherit() async {
        struct Stop: Error {}
        let outer = Enabled(key: "outer"), inner = Enabled(key: "inner")
        await AppVersionRuntime.withFeatureFlagProvider(outer) {
            do {
                try await AppVersionRuntime.withFeatureFlagProvider(inner) {
                    let inherited = await Task { AppVersionRuntime.isAvailable(feature: "inner") }.value
                    XCTAssertTrue(inherited)
                    XCTAssertFalse(AppVersionRuntime.isAvailable(feature: "outer"))
                    throw Stop()
                }
            } catch { XCTAssertTrue(error is Stop) }
            XCTAssertTrue(AppVersionRuntime.isAvailable(feature: "outer"))
            let detached = await Task.detached { AppVersionRuntime.isAvailable(feature: "outer") }.value
            XCTAssertFalse(detached)
        }
        XCTAssertFalse(AppVersionRuntime.isAvailable(feature: "outer"))
    }

    func testStringBoundsWithFeatureFlags() {
        let flags = Reads()
        AppVersionRuntime.withProvider(Version()) {
            AppVersionRuntime.withFeatureFlagProvider(flags) {
                XCTAssertFalse(AppVersionRuntime.isAvailable(min: "bad", feature: "checkout"))
                XCTAssertFalse(AppVersionRuntime.isAvailable(max: "2.0.0", feature: "checkout"))
                XCTAssertFalse(AppVersionRuntime.isAvailable(min: "2.0.0", minBuild: 11, feature: "checkout"))
                XCTAssertEqual(flags.queried, [])
                XCTAssertTrue(AppVersionRuntime.isAvailable(min: "2.0.0", minBuild: 10, feature: "checkout"))
                XCTAssertTrue(AppVersionRuntime.isAvailable(max: "2.0.1", feature: "checkout"))
                XCTAssertFalse(AppVersionRuntime.isAvailable(min: "2.0.0", feature: "missing"))
                XCTAssertEqual(flags.queried, ["checkout", "checkout", "missing"])
            }
        }
    }
}
