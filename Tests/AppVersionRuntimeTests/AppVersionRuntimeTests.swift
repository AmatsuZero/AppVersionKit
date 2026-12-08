import AppVersionKit
import Foundation
import XCTest

private struct Fixed: AppVersionProvider {
    let currentVersion: AppVersion
    let currentBuild: AppBuild?

    init(currentVersion: AppVersion, currentBuild: AppBuild? = nil) {
        self.currentVersion = currentVersion
        self.currentBuild = currentBuild
    }
}

private enum Sentinel: Error { case error }
private final class EventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [AppAvailabilityEvent] = []

    func append(_ event: AppAvailabilityEvent) {
        lock.withLock { values.append(event) }
    }

    var events: [AppAvailabilityEvent] { lock.withLock { values } }
}

private final class Counter: AppVersionProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var buildCount = 0
    var reads: Int { lock.withLock { count } }
    var buildReads: Int { lock.withLock { buildCount } }
    var currentVersion: AppVersion {
        lock.withLock { count += 1 }
        return AppVersion(3, 2, 0)
    }

    var currentBuild: AppBuild? {
        lock.withLock { buildCount += 1 }
        return .init(1200)
    }
}

final class AppVersionRuntimeTests: XCTestCase {
    func testAvailabilityEventsAreOptInAndQueriesDoNotRecordThem() {
        let recorder = EventRecorder()
        AppVersionRuntime.configureAvailabilityEventHandler { recorder.append($0) }
        defer { AppVersionRuntime.configureAvailabilityEventHandler(nil) }

        AppVersionRuntime.withProvider(Fixed(currentVersion: .init(1, 0, 0))) {
            XCTAssertFalse(AppVersionRuntime.isAvailable(min: .init(2, 0, 0)))
        }
        XCTAssertTrue(recorder.events.isEmpty)

        let expected = AppAvailabilityEvent(
            kind: .function,
            declaration: "showPayment",
            min: .init(2, 0, 0),
            minBuild: 1200,
            max: .init(3, 0, 0),
            feature: "NewPayment",
            failurePolicy: .skip
        )
        AppVersionRuntime.recordUnavailable(expected)
        XCTAssertEqual(recorder.events.count, 1)
        XCTAssertEqual(recorder.events[0], expected)
    }

    func testQueries() {
        let min = AppVersion(3, 2, 0), max = AppVersion(4, 0, 0)
        for (v, want) in [(AppVersion(3, 1, 9), false), (min, true), (AppVersion(3, 9, 9), true), (max, false)] {
            AppVersionRuntime.withProvider(Fixed(currentVersion: v)) {
                XCTAssertEqual(AppVersionRuntime.isAvailable(min: min, max: max), want)
                XCTAssertEqual(AppVersionRuntime.isAvailable(min: min), v >= min)
                XCTAssertEqual(AppVersionRuntime.isAvailable(max: max), v < max)
                XCTAssertEqual(AppVersionRuntime.isCurrentVersion(oneOf: [min, max]), v == min || v == max)
            }
        }
    }

    func testCurrentIsReadAtMostOnce() {
        let provider = Counter()
        AppVersionRuntime.withProvider(provider) {
            XCTAssertTrue(AppVersionRuntime.isAvailable())
            XCTAssertFalse(AppVersionRuntime.isCurrentVersion(oneOf: []))
            XCTAssertEqual(provider.reads, 0)
            XCTAssertTrue(AppVersionRuntime.isAvailable(min: .init(3, 2, 0), max: .init(4, 0, 0)))
            XCTAssertEqual(provider.reads, 1)
            XCTAssertFalse(AppVersionRuntime.isAvailable(min: .init(4, 0, 0), max: .init(4, 0, 0)))
        }
    }

    func testStringBoundsUseTheSameVersionAndBuildRules() {
        let minimum = "3.2.0"
        let maximum = "4.0.0"
        AppVersionRuntime.withProvider(Fixed(currentVersion: .init(3, 2, 0), currentBuild: .init(1200))) {
            XCTAssertTrue(AppVersionRuntime.isAvailable(min: minimum, max: maximum))
            XCTAssertTrue(AppVersionRuntime.isAvailable(max: maximum))
            XCTAssertFalse(AppVersionRuntime.isAvailable(max: minimum))
            XCTAssertTrue(AppVersionRuntime.isAvailable(min: minimum, minBuild: 1200, max: maximum))
            XCTAssertFalse(AppVersionRuntime.isAvailable(min: minimum, minBuild: 1201, max: maximum))
            XCTAssertFalse(AppVersionRuntime.isAvailable(min: maximum, max: minimum))
        }
        AppVersionRuntime.withProvider(Fixed(currentVersion: .init(3, 2, 1))) {
            XCTAssertTrue(AppVersionRuntime.isAvailable(min: minimum, minBuild: 1200))
        }
    }

    func testMalformedStringBoundsFailBeforeReadingTheProvider() {
        let provider = Counter()
        AppVersionRuntime.withProvider(provider) {
            XCTAssertFalse(AppVersionRuntime.isAvailable(min: "3.2"))
            XCTAssertFalse(AppVersionRuntime.isAvailable(max: "4..0"))
            XCTAssertFalse(AppVersionRuntime.isAvailable(min: "3.2.0", minBuild: 1, max: "bad"))
            XCTAssertFalse(AppVersionRuntime.isAvailable(min: "99999999999999999999999.0.0"))
            XCTAssertEqual(provider.reads, 0)
            XCTAssertEqual(provider.buildReads, 0)
        }
    }

    func testMinimumBuildQueries() {
        let minimum = AppVersion(1, 11, 0)
        let maximum = AppVersion(1, 12, 0)
        for (version, build, expected) in [
            (AppVersion(1, 10, 9), AppBuild(9999), false),
            (minimum, AppBuild(1199), false),
            (minimum, AppBuild(1200), true),
            (minimum, AppBuild(1201), true),
            (AppVersion(1, 11, 1), AppBuild(1), true),
            (maximum, AppBuild(9999), false),
        ] {
            AppVersionRuntime.withProvider(Fixed(currentVersion: version, currentBuild: build)) {
                XCTAssertEqual(
                    AppVersionRuntime.isAvailable(min: minimum, minBuild: 1200, max: maximum),
                    expected,
                    "\(version) (\(build))"
                )
            }
        }
    }

    func testMinimumBuildDoesNotReadBuildUntilVersionMatches() {
        let provider = Counter()
        AppVersionRuntime.withProvider(provider) {
            XCTAssertTrue(AppVersionRuntime.isAvailable(min: .init(1, 11, 0), minBuild: 1200))
            XCTAssertFalse(AppVersionRuntime.isAvailable(min: .init(4, 0, 0), minBuild: 1200))
            XCTAssertFalse(AppVersionRuntime.isAvailable(min: .init(3, 2, 0), minBuild: 1200, max: .init(3, 2, 0)))
            XCTAssertTrue(AppVersionRuntime.isAvailable(min: .init(3, 2, 0)))
            XCTAssertEqual(provider.buildReads, 0)
            XCTAssertTrue(AppVersionRuntime.isAvailable(min: .init(3, 2, 0), minBuild: 1200))
            XCTAssertEqual(provider.buildReads, 1)
            XCTAssertEqual(provider.reads, 5)
        }
    }

    func testMinimumBuildRequiresAProviderBuildForMatchingMarketingVersion() {
        struct VersionOnly: AppVersionProvider {
            let currentVersion = AppVersion(1, 11, 0)
        }
        AppVersionRuntime.withProvider(VersionOnly()) {
            XCTAssertTrue(AppVersionRuntime.isAvailable(min: .init(1, 11, 0)))
            XCTAssertFalse(AppVersionRuntime.isAvailable(min: .init(1, 11, 0), minBuild: 1200))
        }
    }

    @MainActor func testNestedAsyncScopeAndIsolation() async throws {
        let outer = Fixed(currentVersion: .init(1, 0, 0)), inner = Fixed(currentVersion: .init(2, 0, 0))
        try await AppVersionRuntime.withProvider(outer) {
            XCTAssertThrowsError(try AppVersionRuntime.withProvider(inner) { throw Sentinel.error })
            do {
                try await AppVersionRuntime.withProvider(inner) {
                    await Task.yield()
                    MainActor.assertIsolated()
                    let inherited = await Task { AppVersionRuntime.current }.value
                    XCTAssertEqual(inherited, inner.currentVersion)
                    throw Sentinel.error
                }
            } catch { XCTAssertTrue(error is Sentinel) }
            XCTAssertEqual(AppVersionRuntime.current, outer.currentVersion)
            let values = await withTaskGroup(of: AppVersion.self) { group in
                for provider in [inner, outer] {
                    group.addTask { await AppVersionRuntime.withProvider(provider) { await Task.yield(); return AppVersionRuntime.current } }
                }
                var values = Set<AppVersion>()
                for await value in group { values.insert(value) }
                return values
            }
            XCTAssertEqual(values, [inner.currentVersion, outer.currentVersion])
        }
    }
}
