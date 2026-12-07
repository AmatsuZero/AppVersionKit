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
}
