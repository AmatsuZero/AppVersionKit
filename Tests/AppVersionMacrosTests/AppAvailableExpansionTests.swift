// swiftlint:disable line_length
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
                    AppVersionKit.AppVersionRuntime.unavailable(
                        AppVersionKit.AppAvailabilityEvent(kind: .function, declaration: "answer", sourceFile: "TestModule/test.swift", line: 1, column: 1, min: .init(1, 11, 0), minBuild: 1200, max: .init(2, 0, 0), failurePolicy: .assert),
                        message: "answer requires App version >= 1.11.0 (build 1200), < 2.0.0",
                        file: "TestModule/test.swift",
                        line: 1
                    )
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
                    AppVersionKit.AppVersionRuntime.unavailable(
                        AppVersionKit.AppAvailabilityEvent(kind: .function, declaration: "answer", sourceFile: "TestModule/test.swift", line: 1, column: 1, min: .init(1, 11, 0), minBuild: 1200, max: .init(2, 0, 0), feature: "NewPayment", failurePolicy: .assert),
                        message: #"answer requires App version >= 1.11.0 (build 1200), < 2.0.0, feature "NewPayment" enabled"#,
                        file: "TestModule/test.swift",
                        line: 1
                    )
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
                            AppVersionKit.AppVersionRuntime.unavailable(
                                AppVersionKit.AppAvailabilityEvent(kind: .type, declaration: "Feature", sourceFile: "TestModule/test.swift", line: 1, column: 1, min: nil, max: nil, feature: "NewPayment", failurePolicy: .assert),
                                message: #"Feature requires feature "NewPayment" enabled"#,
                                file: "TestModule/test.swift",
                                line: 1
                            )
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
                    AppVersionKit.AppVersionRuntime.recordUnavailable(AppVersionKit.AppAvailabilityEvent(kind: .function, declaration: "load", sourceFile: "TestModule/test.swift", line: 1, column: 1, min: nil, max: nil, feature: #"Payment "Beta""#, failurePolicy: .skip))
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
                            AppVersionKit.AppVersionRuntime.unavailable(
                                AppVersionKit.AppAvailabilityEvent(kind: .type, declaration: "Feature", sourceFile: "TestModule/test.swift", line: 1, column: 1, min: .init(1, 11, 0), max: nil, failurePolicy: .assert),
                                message: "Feature requires App version >= 1.11.0",
                                file: "TestModule/test.swift",
                                line: 1
                            )
                    }
                    return nil
                }()
            }
            """, macros: ["AppAvailableClass": AppAvailableClassMacro.self]
        )
    }

    func testClassAddsFunctionMacroOnlyToUnannotatedTypeMethods() {
        // Expand the class role alone so the inserted attributes remain visible.
        assertMacroExpansion(
            """
            @AppAvailableClass(checkStaticMethods: true)
            final class Payment {
                static func pay() {}
                @AppAvailable(feature: "Extra") class func extra() {}
                func instance() {}
                static var enabled: Bool { true }
            }
            """, expandedSource: """
            final class Payment {
                @AppVersionKit.AppAvailable()
                static func pay() {}
                @AppAvailable(feature: "Extra") class func extra() {}
                func instance() {}
                static var enabled: Bool { true }

                @_nonoverride @nonobjc nonisolated static var isAppAvailable: Swift.Bool {
                    true
                }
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
                    AppVersionKit.AppVersionRuntime.recordUnavailable(AppVersionKit.AppAvailabilityEvent(kind: .function, declaration: "load", sourceFile: "TestModule/test.swift", line: 1, column: 1, min: .init(3, 2, 0), max: .init(4, 0, 0), failurePolicy: .skip))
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
                    AppVersionKit.AppVersionRuntime.unavailable(
                        AppVersionKit.AppAvailabilityEvent(kind: .function, declaration: "load", sourceFile: "TestModule/test.swift", line: 1, column: 1, min: .init(3, 2, 0), max: nil, failurePolicy: .assert),
                        message: "load requires App version >= 3.2.0",
                        file: "TestModule/test.swift",
                        line: 1
                    )
                }
            }
            """, macros: ["AppAvailable": AppAvailableMacro.self]
        )
    }
}

// swiftlint:enable line_length
