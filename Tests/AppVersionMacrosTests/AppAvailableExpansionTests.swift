import AppVersionMacros
import SwiftSyntaxMacrosTestSupport
import XCTest

final class AppAvailableExpansionTests: XCTestCase {
    func testBuildGatePreservesResultAndReportsMinimumBuild() {
        assertMacroExpansion(
            """
            @AppAvailable(min: "1.11.0", minBuild: 1_200, max: "2.0.0")
            func answer() -> Int { 42 }
            """, expandedSource: """
            func answer() -> Int {
                if AppVersionKit.AppVersionRuntime.isAvailable(min: .init(1, 11, 0), minBuild: 1200, max: .init(2, 0, 0)) {
                    42
                } else {
                    Swift.preconditionFailure("answer requires App version >= 1.11.0 (build 1200), < 2.0.0")
                }
            }
            """, macros: ["AppAvailable": AppAvailableMacro.self]
        )
    }

    func testFeatureGateCanBeCombinedWithVersionAndBuild() {
        assertMacroExpansion(
            """
            @AppAvailable(min: "1.11.0", minBuild: 1_200, max: "2.0.0", feature: "NewPayment")
            func answer() -> Int { 42 }
            """, expandedSource: """
            func answer() -> Int {
                if AppVersionKit.AppVersionRuntime.isAvailable(min: .init(1, 11, 0), minBuild: 1200, max: .init(2, 0, 0), feature: "NewPayment") {
                    42
                } else {
                    Swift.preconditionFailure(#"answer requires App version >= 1.11.0 (build 1200), < 2.0.0, feature "NewPayment" enabled"#)
                }
            }
            """, macros: ["AppAvailable": AppAvailableMacro.self]
        )
    }

    func testFeatureOnlyClassCheckIsInstalledOnEachInstance() {
        assertMacroExpansion(
            """
            @AppAvailableClass(feature: "NewPayment")
            class Feature {}
            """, expandedSource: """
            class Feature {

                nonisolated static func _appVersionKitAllows(_ base: Feature.Type) -> Swift.Bool {
                    Feature.isAppAvailable
                }

                @_nonoverride @nonobjc nonisolated static var isAppAvailable: Swift.Bool {
                    AppVersionKit.AppVersionRuntime.isAvailable(min: nil, max: nil, feature: "NewPayment")
                }

                nonisolated(unsafe) private var __macro_local_15appVersionCheckfMu_: Swift.Never? = {
                    guard AppVersionKit.AppVersionRuntime.isAvailable(min: nil, max: nil, feature: "NewPayment") else {
                        Swift.preconditionFailure(#"Feature requires feature "NewPayment" enabled"#)
                    }
                    return nil
                }()
            }
            """, macros: ["AppAvailableClass": AppAvailableClassMacro.self]
        )
    }

    func testFeatureLiteralWithQuotesUsesARawLiteralWhenNeeded() {
        assertMacroExpansion(
            "@AppAvailable(feature: \"Payment \\\"Beta\\\"\", onUnavailable: .skip)\nfunc load() {}",
            expandedSource: """
            func load() {
                guard AppVersionKit.AppVersionRuntime.isAvailable(min: nil, max: nil, feature: #"Payment "Beta""#) else {
                    return
                }
            }
            """, macros: ["AppAvailable": AppAvailableMacro.self]
        )
    }

    func testClassCheckIsInstalledOnEachInstance() {
        assertMacroExpansion(
            """
            @AppAvailableClass(min: "1.11.0")
            class Feature {}
            """, expandedSource: """
            class Feature {

                nonisolated static func _appVersionKitAllows(_ base: Feature.Type) -> Swift.Bool {
                    Feature.isAppAvailable
                }

                @_nonoverride @nonobjc nonisolated static var isAppAvailable: Swift.Bool {
                    AppVersionKit.AppVersionRuntime.isAvailable(min: .init(1, 11, 0), max: nil)
                }

                nonisolated(unsafe) private var __macro_local_15appVersionCheckfMu_: Swift.Never? = {
                    guard AppVersionKit.AppVersionRuntime.isAvailable(min: .init(1, 11, 0), max: nil) else {
                        Swift.preconditionFailure("Feature requires App version >= 1.11.0")
                    }
                    return nil
                }()
            }
            """, macros: ["AppAvailableClass": AppAvailableClassMacro.self]
        )
    }

    func testNilBuildWithoutBoundsKeepsTheOriginalBody() {
        assertMacroExpansion(
            "@AppAvailable(minBuild: nil)\nfunc value() -> Int { 7 }",
            expandedSource: """
            func value() -> Int {
                7
            }
            """, macros: ["AppAvailable": AppAvailableMacro.self]
        )
    }

    func testSkipPreservesStatements() {
        assertMacroExpansion(
            """
            @AppAvailable(min: "3.2.0", max: "4.0.0", onUnavailable: .skip)
            func load() {
                defer { finish() }
                start()
            }
            """, expandedSource: """
            func load() {
                guard AppVersionKit.AppVersionRuntime.isAvailable(min: .init(3, 2, 0), max: .init(4, 0, 0)) else {
                    return
                }
                defer {
                    finish()
                }
                start()
            }
            """, macros: ["AppAvailable": AppAvailableMacro.self]
        )
    }

    func testAssertPreservesImplicitAsyncReturn() {
        assertMacroExpansion(
            """
            @AppAvailable(min: "3.2.0")
            func load<T>(_ value: T) async throws -> T {
                try await fetch(value)
            }
            """, expandedSource: """
            func load<T>(_ value: T) async throws -> T {
                if AppVersionKit.AppVersionRuntime.isAvailable(min: .init(3, 2, 0), max: nil) {
                    try await fetch(value)
                } else {
                    Swift.preconditionFailure("load requires App version >= 3.2.0")
                }
            }
            """, macros: ["AppAvailable": AppAvailableMacro.self]
        )
    }
}
