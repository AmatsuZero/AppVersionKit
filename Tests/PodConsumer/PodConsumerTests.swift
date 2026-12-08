import AppVersionKit
import Foundation
import GatedFeature
import XCTest

private final class EventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [AppAvailabilityEvent] = []

    func append(_ event: AppAvailabilityEvent) {
        lock.withLock { values.append(event) }
    }

    var events: [AppAvailabilityEvent] { lock.withLock { values } }
}

final class PodConsumerTests: XCTestCase {
    func testAvailabilityEventFromBusinessPodUsesTheHostHandler() {
        struct Flags: FeatureFlagProvider {
            func isEnabled(_: String) -> Bool { false }
        }
        let recorder = EventRecorder()
        AppVersionRuntime.configureAvailabilityEventHandler { recorder.append($0) }
        defer { AppVersionRuntime.configureAvailabilityEventHandler(nil) }

        AppVersionRuntime.withFeatureFlagProvider(Flags()) {
            var called = false
            callFlaggedFeature(&called)
            XCTAssertFalse(called)
        }

        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertEqual(recorder.events[0].declaration, "callFlaggedFeature")
        XCTAssertEqual(recorder.events[0].failurePolicy, .skip)
        XCTAssertFalse(recorder.events[0].sourceFile.isEmpty)
    }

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
        XCTAssertEqual(GatedClass.value(), 42)
    }

    func testMacroInsideBusinessPod() {
        var called = false
        callGatedFeature(&called)
        XCTAssertTrue(called)
    }
}
