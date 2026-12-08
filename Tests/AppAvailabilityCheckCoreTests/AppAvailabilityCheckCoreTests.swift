@testable import AppAvailabilityCheckCore
import AppVersionModel
import XCTest

final class AppAvailabilityCheckCoreTests: XCTestCase {
    func testReportsAnUnguardedClassConstructionBelowTheHostVersion() {
        let findings = check(
            """
            @AppAvailableClass(min: "1.15.0")
            final class Feature {}

            func show() {
                _ = Feature()
            }
            """,
            version: .init(1, 14, 9)
        )

        XCTAssertEqual(findings.count, 1)
        XCTAssertEqual(findings.first?.line, 5)
        XCTAssertTrue(findings[0].message.contains("Feature requires App version >= 1.15.0"))
        XCTAssertTrue(findings[0].message.contains("Feature.isAppAvailable"))
    }

    func testClassGuardSuppressesTheFinding() {
        XCTAssertTrue(check(
            """
            @AppAvailableClass(min: "1.15.0")
            final class Feature {}

            func show() {
                guard Feature.isAppAvailable else { return }
                _ = Feature()
            }
            """,
            version: .init(1, 14, 9)
        ).isEmpty)
    }

    func testHostVersionAtTheMinimumSuppressesTheFinding() {
        XCTAssertTrue(check(
            """
            @AppAvailableClass(min: "1.15.0")
            final class Feature {}

            func show() { _ = Feature() }
            """,
            version: .init(1, 15, 0)
        ).isEmpty)
    }

    func testReportsTheCallThatMustPropagateToTheCaller() {
        let findings = check(
            """
            final class UserCenter {
                func selectedAbout() {
                    self.skipToAboutSetting()
                }

                @AppAvailable(min: "1.15.0")
                private func skipToAboutSetting() {}
            }
            """,
            version: .init(1, 14, 9)
        )

        XCTAssertEqual(findings.count, 1)
        XCTAssertEqual(findings.first?.line, 3)
        XCTAssertTrue(findings[0].message.contains("skipToAboutSetting() requires App version >= 1.15.0"))
    }

    func testAFunctionRequirementThatCoversItsCalleeSuppressesTheFinding() {
        XCTAssertTrue(check(
            """
            @AppAvailable(min: "1.15.0")
            func start() {
                next()
            }

            @AppAvailable(min: "1.15.0", onUnavailable: .skip)
            func next() {}
            """,
            version: .init(1, 14, 9)
        ).isEmpty)
    }

    func testRuntimeVersionGuardSuppressesAFunctionOnlyRequirement() {
        XCTAssertTrue(check(
            """
            @AppAvailable(min: "1.15.0")
            func next() {}

            func start() {
                guard AppVersionRuntime.isAvailable(min: .init(1, 15, 0)) else { return }
                next()
            }
            """,
            version: .init(1, 14, 9)
        ).isEmpty)
    }

    func testBuildFloorStillReportsAtTheMinimumMarketingVersion() {
        let findings = check(
            """
            @AppAvailableClass(min: "1.15.0", minBuild: 1200)
            final class Feature {}

            func show() { _ = Feature() }
            """,
            version: .init(1, 15, 0), build: 1199
        )

        XCTAssertEqual(findings.count, 1)
        XCTAssertTrue(check(
            """
            @AppAvailableClass(min: "1.15.0", minBuild: 1200)
            final class Feature {}

            func show() { _ = Feature() }
            """,
            version: .init(1, 15, 0), build: 1200
        ).isEmpty)
    }

    func testStringLiteralAvailabilityGuardCoversVersionBuildAndFeatureBounds() {
        let source = """
        @AppAvailable(min: "1.15.0", minBuild: 1200, max: "2.0.0", feature: "checkout")
        func next() {}

        func start() {
            guard AppVersionRuntime.isAvailable(min: "1.15.0", minBuild: 1200, max: "2.0.0", feature: "checkout") else { return }
            next()
        }
        """
        XCTAssertTrue(check(source, version: .init(1, 14, 9)).isEmpty)
        for bound in ["bad", "1.14.0"] {
            let weakerGuard = source.replacingOccurrences(of: "isAvailable(min: \"1.15.0\"", with: "isAvailable(min: \"\(bound)\"")
            XCTAssertEqual(check(weakerGuard, version: .init(1, 14, 9)).count, 1)
        }
    }

    func testStringLiteralWithExplicitNilBuildProtectsAVersionOnlyCall() {
        XCTAssertTrue(check(
            """
            @AppAvailable(min: "1.15.0")
            func next() {}

            func start() {
                if AppVersionRuntime.isAvailable(min: "1.15.0", minBuild: nil) { next() }
            }
            """,
            version: .init(1, 14, 9)
        ).isEmpty)
    }

    func testDoesNotTreatAnIfElsePathAsProtected() {
        let findings = check(
            """
            @AppAvailableClass(min: "1.15.0")
            final class Feature {}

            func show(_ enabled: Bool) {
                if Feature.isAppAvailable || enabled {
                    _ = Feature()
                }
            }
            """,
            version: .init(1, 14, 9)
        )

        XCTAssertEqual(findings.count, 1)
    }

    func testReportsAnUnprotectedSameTypeCallInsideAPropertyClosureSwitch() {
        let findings = check(
            """
            final class UserCenter {
                private lazy var select: (Int) -> Void = { [unowned self] row in
                    switch row {
                    case 1:
                        self.showAbout()
                    default:
                        break
                    }
                }

                @AppAvailable(min: "1.15.0")
                private func showAbout() {}
            }
            """,
            version: .init(1, 14, 9)
        )

        XCTAssertEqual(findings.count, 1)
        XCTAssertEqual(findings.first?.line, 5)
    }

    func testSwitchCaseGuardSuppressesTheFindingInsideAPropertyClosure() {
        XCTAssertTrue(check(
            """
            @AppAvailableClass(min: "1.15.0")
            final class Feature {}

            final class UserCenter {
                private lazy var select: (Int) -> Void = { [unowned self] row in
                    switch row {
                    case 1:
                        guard Feature.isAppAvailable else { return }
                        self.showAbout()
                    default:
                        break
                    }
                }

                @AppAvailable(min: "1.15.0")
                private func showAbout() {}
            }
            """,
            version: .init(1, 14, 9)
        ).isEmpty)
    }

    func testClassAvailabilityGuardCoversAnEquivalentMethodRequirement() {
        XCTAssertTrue(check(
            """
            @AppAvailableClass(min: "1.15.0")
            final class Feature {}

            final class UserCenter {
                func start() {
                    guard Feature.isAppAvailable else { return }
                    self.showFeature()
                }

                @AppAvailable(min: "1.15.0")
                private func showFeature() {}
            }
            """,
            version: .init(1, 14, 9)
        ).isEmpty)
    }

    private func check(_ contents: String, version: AppVersion, build: UInt? = nil) -> [AvailabilityFinding] {
        checkAvailability(sources: [.init(path: "/tmp/Fixture.swift", contents: contents)], version: version, build: build)
    }
}
