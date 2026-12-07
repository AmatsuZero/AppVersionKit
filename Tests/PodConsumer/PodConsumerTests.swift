import GatedFeature
import XCTest

final class PodConsumerTests: XCTestCase {
    func testClassMacroInsideBusinessPod() {
        _ = GatedClass()
    }

    func testMacroInsideBusinessPod() {
        var called = false
        callGatedFeature(&called)
        XCTAssertTrue(called)
    }
}
