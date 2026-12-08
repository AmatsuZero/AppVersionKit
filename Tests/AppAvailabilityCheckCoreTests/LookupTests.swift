import AppAvailabilityCheckCore
import AppVersionModel
import XCTest

final class LookupTests: XCTestCase {
    private func messages(_ source: String, at version: AppVersion = .init(1, 11, 0), build: UInt = 3) -> [String] {
        checkAvailability(sources: [.init(path: "Lookup.swift", contents: source)], version: version, build: build)
            .map(\.message)
    }

    func testPerDeclarationSeverityAndDefaultOverride() {
        let source = AvailabilitySource(path: "Severity.swift", contents: """
        @AppAvailableClass(min: "2.0.0", severity: .warning) final class Preview {}
        @AppAvailable(min: "2.0.0", severity: AppVersionKit.AppAvailabilityDiagnosticSeverity.error)
        func checkout() {}
        @AppAvailable(min: "2.0.0") func unconfigured() {}
        func trigger() { _ = Preview(); checkout(); unconfigured() }
        """)
        let version = AppVersion(1, 0, 0)
        let ordinary = checkAvailability(sources: [source], version: version, build: nil)
        XCTAssertEqual(ordinary.map(\.severity), [.warning, .error, .error])
        let migration = checkAvailability(sources: [source], version: version, build: nil, defaultSeverity: .warning)
        XCTAssertEqual(migration.map(\.severity), [.warning, .error, .warning])
    }

    func testSubclassKeepsStrongestUnsatisfiedRule() {
        for (base, child) in [("error", "warning"), ("warning", "error")] {
            let source = AvailabilitySource(path: "Hierarchy.swift", contents: """
            @AppAvailableClass(min: "2.0.0", severity: .\(base)) class Base {}
            @AppAvailableClass(min: "3.0.0", severity: .\(child)) final class Child: Base {}
            func entry() { _ = Child() }
            """)
            let both = checkAvailability(sources: [source], version: .init(1, 0, 0), build: nil)
            XCTAssertEqual(both.map(\.severity), [.error])
            XCTAssertTrue(both.first?.message.contains(base == "error" ? "2.0.0" : "3.0.0") == true)
            let childOnly = checkAvailability(sources: [source], version: .init(2, 0, 0), build: nil)
            XCTAssertEqual(childOnly.map { $0.severity.rawValue }, [child])
        }
    }

    func testUnrelatedReceiverDoesNotMatchGlobalOrOtherType() {
        let result = messages("""
        @AppAvailable(min: "1.15.0") func start() {}
        class Gated {
            @AppAvailable(min: "1.15.0") static func next() {}
        }
        struct Plain {
            func start() {}
            func run() { self.start(); start() }
        }
        func entry(_ p: Plain) { p.start(); Gated.next(); start() }
        """)
        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result.first?.hasPrefix("next()") == true)
        XCTAssertTrue(result.last?.hasPrefix("start()") == true)
    }

    func testAmbiguousOverloadsDoNotWarnForAnUnrestrictedOverload() {
        XCTAssertTrue(messages("""
        @AppAvailable(min: "1.15.0") func start(_ value: Int) {}
        func start(_ value: String) {}
        func entry() { start("hello") }
        """).isEmpty)
    }

    func testBuildRadixUpperBoundAndDynamicFlags() {
        let source = """
        @AppAvailable(min: "1.15.0", minBuild: 0x10, max: "2.0.0")
        func versioned() {}
        @AppAvailable(feature: "NewPayment") func flagged() {}
        func entry() { versioned(); flagged() }
        """
        XCTAssertEqual(messages(source, at: .init(1, 15, 0), build: 15).count, 2)
        XCTAssertEqual(messages(source, at: .init(1, 15, 0), build: 16).count, 1)
        XCTAssertEqual(messages(source, at: .init(1, 16, 0)).count, 1)
        XCTAssertEqual(messages(source, at: .init(2, 0, 0)).count, 2)
    }

    func testNestedClosuresGuardFailureAndLoopControl() {
        let source = """
        @AppAvailableClass(min: "1.15.0") final class Feature {}
        func entry(_ items: [Int]) {
            let later = { _ = Feature() }
            for _ in items {
                guard Feature.isAppAvailable else {
                    _ = Feature()
                    continue
                }
                _ = Feature()
            }
            later()
        }
        """
        XCTAssertEqual(messages(source).count, 2)
    }

    func testSubclassChecksBothItsOwnAndItsBaseRule() {
        let source = """
        @AppAvailableClass(max: "2.0.0") class Base {}
        @AppAvailableClass(min: "1.0.0") final class Child: Base {}
        func entry() { _ = Child() }
        """
        XCTAssertEqual(messages(source, at: .init(2, 1, 0)).count, 1)
        XCTAssertTrue(messages(source, at: .init(1, 11, 0)).isEmpty)
    }

    func testUnrelatedRuntimeGuardDoesNotProveAvailability() {
        XCTAssertEqual(messages("""
        @AppAvailable(min: "1.15.0") func start() {}
        func entry() {
            guard TestAppVersionRuntime.isAvailable(min: .init(1, 15, 0)) else { return }
            start()
        }
        """).count, 1)
    }

    func testClassOptInChecksDirectStaticAndClassMethods() {
        let findings = checkAvailability(sources: [.init(path: "Static.swift", contents: """
        @AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
        class Session {
            static func begin() {}
            class func finish() {}
            func instanceOnly() {}
        }
        func entry(_ session: Session) {
            Session.begin()
            Session.finish()
            session.instanceOnly()
        }
        """)], version: .init(1, 14, 9), build: nil)

        XCTAssertEqual(findings.map(\.line), [8, 9])
        XCTAssertTrue(findings.allSatisfy { $0.message.contains("Session.isAppAvailable") })
    }

    func testClassStaticMethodGuardAndStaticMethodBodyAreProtected() {
        let source = """
        @AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
        final class Session {
            static func outer() { inner() }
            static func inner() {}
        }
        func entry() {
            guard Session.isAppAvailable else { return }
            Session.outer()
        }
        """
        XCTAssertTrue(messages(source, at: .init(1, 14, 9)).isEmpty)
    }

    func testClassStaticMethodsResolveSelfQualifiedCallsInsideTheProtectedType() {
        let source = """
        @AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
        final class Session {
            static func outer() { Self.inner() }
            static func inner() {}
        }
        """
        XCTAssertTrue(messages(source, at: .init(1, 14, 9)).isEmpty)
    }

    func testEscapingStaticCallNeedsItsOwnFeatureGuard() {
        let source = """
        @AppAvailableClass(feature: "Pay", checkStaticMethods: true)
        final class Session {
            static func start() {}
            static func deferred() -> () -> Void { { start() } }
        }
        extension Session {
            static func wrapped() { if Self.isAppAvailable { Self.start() } }
        }
        """
        let findings = checkAvailability(sources: [.init(path: "Deferred.swift", contents: source)], version: .init(1, 15, 0), build: nil)
        XCTAssertEqual(findings.map(\.line), [4])
    }

    func testClassStaticMethodsIncludeBaseClassRequirements() {
        let findings = checkAvailability(sources: [.init(path: "StaticBase.swift", contents: """
        @AppAvailableClass(min: "1.15.0") class Base {}
        @AppAvailableClass(min: "1.0.0", checkStaticMethods: true) final class Child: Base {
            static func begin() {}
        }
        func entry() { Child.begin() }
        """)], version: .init(1, 14, 9), build: nil)

        XCTAssertEqual(findings.count, 1)
        XCTAssertTrue(findings[0].message.contains("1.15.0"))
        XCTAssertTrue(findings[0].message.contains("Child.isAppAvailable"))
    }

    func testClassStaticMethodsInsideConditionalCompilationAreChecked() {
        let source = """
        @AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
        final class Session {
            #if os(macOS)
            static func desktop() {}
            #else
            static func mobile() {}
            #endif
        }
        func entry() { Session.desktop(); Session.mobile() }
        """
        let findings = checkAvailability(
            sources: [.init(path: "StaticIfConfig.swift", contents: source)], version: .init(1, 14, 9), build: nil
        )
        XCTAssertEqual(findings.count, 2)
    }

    func testExplicitStaticMethodRequirementIsAdditionalToTheClassRule() {
        let source = """
        @AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
        final class Session {
            @AppAvailable(min: "1.16.0") static func begin() {}
        }
        func entry() { Session.begin() }
        """
        let classUnavailable = checkAvailability(
            sources: [.init(path: "StaticExplicit.swift", contents: source)], version: .init(1, 14, 9), build: nil
        )
        XCTAssertEqual(classUnavailable.count, 1)
        XCTAssertTrue(classUnavailable[0].message.contains("Session.isAppAvailable"))

        let methodUnavailable = checkAvailability(
            sources: [.init(path: "StaticExplicit.swift", contents: source)], version: .init(1, 15, 0), build: nil
        )
        XCTAssertEqual(methodUnavailable.count, 1)
        XCTAssertTrue(methodUnavailable[0].message.contains("1.16.0"))
        XCTAssertTrue(methodUnavailable[0].message.contains("AppVersionRuntime.isAvailable"))
    }

    func testClassStaticMethodOptInDoesNotCoverExtensionsOrOptedOutClasses() {
        let source = """
        @AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
        final class DirectOnly {}
        extension DirectOnly { static func extensionMethod() {} }
        @AppAvailableClass(min: "1.15.0")
        final class OptedOut { static func begin() {} }
        func entry() { DirectOnly.extensionMethod(); OptedOut.begin() }
        """
        XCTAssertTrue(messages(source, at: .init(1, 14, 9)).isEmpty)
    }

    func testExtensionStaticMethodDoesNotReceiveTheClassMethodProof() {
        let sources = [
            AvailabilitySource(path: "Session.swift", contents: """
            @AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
            final class Session {
                static func protected() {}
            }
            """),
            AvailabilitySource(path: "Session+Legacy.swift", contents: """
            extension Session {
                static func legacy() { Session.protected() }
            }
            """),
        ]
        let findings = checkAvailability(sources: sources, version: .init(1, 14, 9), build: nil)
        XCTAssertEqual(findings.count, 1)
        XCTAssertEqual(findings[0].path, "Session+Legacy.swift")
    }

    func testStaticOverloadInAnExtensionDisablesTheConservativeClassLookup() {
        let sources = [
            AvailabilitySource(path: "Session.swift", contents: """
            @AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
            final class Session {
                static func open(_ value: Int) {}
            }
            """),
            AvailabilitySource(path: "Session+Text.swift", contents: """
            extension Session {
                static func open(_ value: String) {}
            }
            func entry() { Session.open("text") }
            """),
        ]
        XCTAssertTrue(checkAvailability(sources: sources, version: .init(1, 14, 9), build: nil).isEmpty)
    }

    func testClassGuardCanProveAnEquivalentExplicitStaticMethodRequirement() {
        let source = """
        @AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
        final class Session {
            @AppAvailable(min: "1.15.0") static func begin() {}
        }
        func entry() {
            guard Session.isAppAvailable else { return }
            Session.begin()
        }
        """
        XCTAssertTrue(messages(source, at: .init(1, 14, 9)).isEmpty)
    }

    func testClassStaticMethodUsesTheClassSeverity() {
        let findings = checkAvailability(sources: [.init(path: "StaticSeverity.swift", contents: """
        @AppAvailableClass(min: "1.15.0", checkStaticMethods: true, severity: .warning)
        final class Session { static func begin() {} }
        func entry() { Session.begin() }
        """)], version: .init(1, 14, 9), build: nil)
        XCTAssertEqual(findings.map(\.severity), [.warning])
    }
}
