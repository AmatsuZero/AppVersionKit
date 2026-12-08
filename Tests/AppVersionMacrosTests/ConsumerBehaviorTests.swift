import AppVersionKit
import XCTest

private struct Fixed: AppVersionProvider { let currentVersion: AppVersion }
private struct FixedFeatureFlags: FeatureFlagProvider {
    let enabled: Set<String>

    func isEnabled(_ feature: String) -> Bool { enabled.contains(feature) }
}

private enum TestFailure: Error { case expected }
private final class EventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [AppAvailabilityEvent] = []

    func append(_ event: AppAvailabilityEvent) {
        lock.withLock { values.append(event) }
    }

    var events: [AppAvailabilityEvent] { lock.withLock { values } }
}

@AppAvailable(min: "2.0.0")
private func identity<T>(_ value: T, failing: Bool) async throws -> T {
    try await asyncIdentity(value, failing: failing)
}

private func asyncIdentity<T>(_ value: T, failing: Bool) async throws -> T {
    if failing { throw TestFailure.expected }
    return value
}

@AppAvailable(feature: "MacroFeature", onUnavailable: .skip, severity: .error)
private func featureOnly(_ calls: inout Int) { calls += 1 }

private class Features {
    @AppAvailable(min: "2.0.0", onUnavailable: .skip)
    fileprivate static func trace(_ current: inout [Int]) {
        defer { current.append(3) }
        guard current.isEmpty else { return }
        current += [0, 1].map { $0 + 1 }
    }

    @AppAvailable(max: "3.0.0") class func choice(_ flag: Bool) -> Int {
        if flag { 4 } else { 9 }
    }

    @AppAvailable(min: "2.0.0")
    func chooseWithReturn(_ flag: Bool) -> Int {
        if flag { return 1 } else { return 2 }
    }

    @AppAvailable(min: "2.0.0")
    func switchValue(_ value: Bool) -> Int {
        switch value {
        case true: 1
        case false: 2
        }
    }

    @AppAvailable(min: "2.0.0")
    func unfinished() -> String { stop() }

    private func stop() -> Never { fatalError("unfinished") }

    @AppAvailable(min: "2.0.0")
    func withConditionalPreamble() -> Int {
        #if AVK_ALTERNATE
            return 9
        #endif
        #if !AVK_ALTERNATE
            7
        #endif
    }

    @AppAvailable(min: nil, max: nil) func unchecked() -> Int { 12 }

    @AppAvailable(min: "1.0.0")
    func configured() -> Int {
        #if AVK_ALTERNATE
            22
        #else
            11
        #endif
    }

    @AppAvailable(min: "2.0.0", onUnavailable: .skip)
    func empty() {}
}

@AppAvailableClass(max: "3.0.0")
private class GatedBase: NSObject {}

private class InheritingGate: GatedBase {}

@AppAvailableClass(min: "2.0.0", severity: .warning)
private final class GatedChild: InheritingGate {}

@AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
private class StaticPayment {
    static func identity<T>(_ value: T) async throws -> T { value }
    class func choice() -> Int { 42 }
    static var format: String { "v1" }
    func cachedValue() -> Int { 7 }

    @AppAvailable(feature: "Extra", onUnavailable: .skip)
    static func append(_ calls: inout Int) { calls += 1 }
}

final class ConsumerBehaviorTests: XCTestCase {
    func testInstanceMethodsPropertiesAndOptedOutTypeMethodsRemainAvailable() {
        @AppAvailableClass(min: "1.15.0", checkStaticMethods: false) final class OptedOut {
            class func start() -> Int { 9 }
            @AppAvailable(min: "1.15.0", onUnavailable: .skip)
            static func record(_ count: inout Int) { count += 1 }
        }
        let payment = AppVersionRuntime.withProvider(Fixed(currentVersion: .init(1, 15, 0))) { StaticPayment() }
        AppVersionRuntime.withProvider(Fixed(currentVersion: .init(1, 11, 0))) {
            XCTAssertEqual(StaticPayment.format, "v1")
            XCTAssertEqual(payment.cachedValue(), 7)
            XCTAssertEqual(OptedOut.start(), 9)
            XCTAssertFalse(OptedOut.isAppAvailable)
            var count = 0
            OptedOut.record(&count)
            XCTAssertEqual(count, 0)
        }
    }

    func testOptedInMethodsPreserveReturnAndAdditionalMethodRule() async throws {
        try await AppVersionRuntime.withProvider(Fixed(currentVersion: .init(1, 15, 0))) {
            let value = try await StaticPayment.identity("ok")
            XCTAssertEqual(value, "ok")
            XCTAssertEqual(StaticPayment.choice(), 42)
            var calls = 0
            for enabled in [false, true] {
                AppVersionRuntime.withFeatureFlagProvider(FixedFeatureFlags(enabled: enabled ? ["Extra"] : [])) {
                    StaticPayment.append(&calls)
                    XCTAssertEqual(calls, enabled ? 1 : 0)
                }
            }
        }
    }

    func testClassQueryIncludesInheritedRestrictionsBeforeConstruction() {
        for (version, expected) in [(1, false), (2, true), (3, false)] {
            AppVersionRuntime.withProvider(Fixed(currentVersion: .init(UInt(version), 0, 0))) {
                XCTAssertEqual(GatedChild.isAppAvailable, expected)
                XCTAssertEqual(InheritingGate.isAppAvailable, version < 3)
                if GatedChild.isAppAvailable { _ = GatedChild() }
            }
        }
    }

    func testLocalClassQueryUsesTheCurrentFeatureProvider() {
        @AppAvailableClass(feature: "Pay") final class Session {}
        for enabled in [false, true] {
            AppVersionRuntime.withFeatureFlagProvider(FixedFeatureFlags(enabled: enabled ? ["Pay"] : [])) {
                XCTAssertEqual(Session.isAppAvailable, enabled)
            }
        }
    }

    func testMatchingAndSkippedCalls() {
        let features = Features()
        var trace: [Int] = []
        AppVersionRuntime.withProvider(Fixed(currentVersion: .init(1, 0, 0))) { Features.trace(&trace) }
        XCTAssertEqual(trace, [])
        AppVersionRuntime.withProvider(Fixed(currentVersion: .init(2, 0, 0))) {
            Features.trace(&trace)
            features.empty()
            XCTAssertEqual(features.chooseWithReturn(false), 2)
            XCTAssertEqual(features.switchValue(true), 1)
            XCTAssertEqual(trace, [1, 2, 3])
            XCTAssertEqual(Features.choice(false), 9)
            #if AVK_ALTERNATE
                XCTAssertEqual(features.configured(), 22)
                XCTAssertEqual(features.withConditionalPreamble(), 9)
            #else
                XCTAssertEqual(features.configured(), 11)
                XCTAssertEqual(features.withConditionalPreamble(), 7)
            #endif
        }
        XCTAssertEqual(features.unchecked(), 12)
    }

    func testAsyncReturnAndError() async throws {
        try await AppVersionRuntime.withProvider(Fixed(currentVersion: .init(2, 0, 0))) {
            let result = try await identity(42, failing: false)
            XCTAssertEqual(result, 42)
            do {
                _ = try await identity(42, failing: true)
                XCTFail("expected error")
            } catch TestFailure.expected {}
        }
    }

    func testFeatureOnlySkipUsesTheScopedProvider() {
        var calls = 0
        let recorder = EventRecorder()
        AppVersionRuntime.configureAvailabilityEventHandler { recorder.append($0) }
        defer { AppVersionRuntime.configureAvailabilityEventHandler(nil) }
        AppVersionRuntime.withFeatureFlagProvider(FixedFeatureFlags(enabled: [])) {
            featureOnly(&calls)
        }
        XCTAssertEqual(calls, 0)
        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertEqual(recorder.events[0].kind, .function)
        XCTAssertEqual(recorder.events[0].declaration, "featureOnly")
        XCTAssertEqual(recorder.events[0].feature, "MacroFeature")
        XCTAssertEqual(recorder.events[0].failurePolicy, .skip)
        XCTAssertFalse(recorder.events[0].sourceFile.isEmpty)
        XCTAssertGreaterThan(recorder.events[0].line, 0)

        AppVersionRuntime.withFeatureFlagProvider(FixedFeatureFlags(enabled: ["MacroFeature"])) {
            featureOnly(&calls)
        }
        XCTAssertEqual(calls, 1)
    }
}
