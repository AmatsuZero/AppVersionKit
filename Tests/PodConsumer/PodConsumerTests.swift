import AppVersionKit
import GatedFeature
import XCTest

final class PodConsumerTests: XCTestCase {
    func testFeatureProviderIsSharedWithBusinessPod() {
        struct Flags: FeatureFlagProvider {
            let checkout: Bool
            func isEnabled(_ feature: String) -> Bool { feature == "Checkout" && checkout }
        }
        for enabled in [false, true] {
            AppVersionRuntime.withFeatureFlagProvider(Flags(checkout: enabled)) {
                var called = false
                callFlaggedFeature(&called)
                XCTAssertEqual(called, enabled)
            }
        }
    }

    func testClassMacroInsideBusinessPod() {
        XCTAssertTrue(GatedClass.isAppAvailable)
        _ = GatedClass()
    }

    func testMacroInsideBusinessPod() {
        var called = false
        callGatedFeature(&called)
        XCTAssertTrue(called)
    }
}
