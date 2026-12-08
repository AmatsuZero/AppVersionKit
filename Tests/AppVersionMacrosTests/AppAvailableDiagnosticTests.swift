import AppVersionMacros
import SwiftSyntaxMacrosTestSupport
import XCTest

final class AppAvailableDiagnosticTests: XCTestCase {
    private func diagnose(_ attribute: String, function: String = "func run() {}", id: String, message: String, column: Int = 1) {
        assertMacroExpansion(
            attribute + "\n" + function, expandedSource: function,
            diagnostics: [.init(id: .init(domain: "AppVersionKit.AppAvailable", id: id), message: message, line: 1, column: column)],
            macros: ["AppAvailable": AppAvailableMacro.self]
        )
    }

    func testClassGateRejectsStruct() {
        assertMacroExpansion(
            "@AppAvailableClass(min: \"1.11.0\")\nstruct Value {}",
            expandedSource: "struct Value {}",
            diagnostics: [.init(message: "@AppAvailableClass requires a class declaration", line: 1, column: 1)],
            macros: ["AppAvailableClass": AppAvailableClassMacro.self]
        )
    }

    func testInvalidLiteralAndDynamicValue() {
        for argument in ["\"3.2\"", "minimum", "\"3.2.0-beta\""] {
            diagnose("@AppAvailable(min: \(argument))", id: "version",
                     message: "Invalid App version format; expected a literal such as \"3.2.0\"", column: 20)
        }
    }

    func testSeverityRequiresALiteralEnumCase() {
        let prefix = "@AppAvailable(severity: "
        for argument in ["choice", ".fatal", "Other.warning"] {
            diagnose(prefix + argument + ")", id: "severity", message: "Expected .warning or .error", column: prefix.count + 1)
        }
    }

    func testFeatureMustBeANonemptyLiteral() {
        let prefix = "@AppAvailable(feature: "
        for feature in ["featureName", "\"\"", "\"   \"", "\"\\(featureName)\""] {
            diagnose(prefix + feature + ")", id: "feature", message: "feature must be a nonempty string literal", column: prefix.count + 1)
        }
        assertMacroExpansion(
            "@AppAvailableClass(feature: \"\\t\")\nclass Feature {}",
            expandedSource: "class Feature {}",
            diagnostics: [.init(message: "feature must be a nonempty string literal", line: 1, column: 29)],
            macros: ["AppAvailableClass": AppAvailableClassMacro.self]
        )
    }

    func testEmptyAndReversedIntervals() {
        for high in ["3.2.0", "2.9.9"] {
            diagnose("@AppAvailable(min: \"3.2.0\", max: \"\(high)\")", id: "range", message: "min version must be lower than max")
        }
    }

    func testSkipCannotSupplyAValue() {
        diagnose("@AppAvailable(onUnavailable: .skip)", function: "func run() -> Int { 1 }",
                 id: "skip", message: ".skip requires a Void-returning function")
    }

    func testMinimumBuildRequiresVersionAndIntegerLiteral() {
        for attribute in ["@AppAvailable(minBuild: 1200)", "@AppAvailable(min: nil, minBuild: 1200)"] {
            diagnose(attribute, id: "buildWithoutMin", message: "minBuild requires a min version")
        }
        let prefix = "@AppAvailable(min: \"1.11.0\", minBuild: "
        for literal in ["-1", "runtimeBuild", "\"1200\"", "1.5", "18446744073709551616"] {
            diagnose(prefix + literal + ")", id: "build", message: "minBuild must be a nonnegative UInt literal", column: prefix.count + 1)
        }
        assertMacroExpansion(
            "@AppAvailableClass(minBuild: 42)\nclass Feature {}",
            expandedSource: "class Feature {}",
            diagnostics: [.init(message: "minBuild requires a min version", line: 1, column: 1)],
            macros: ["AppAvailableClass": AppAvailableClassMacro.self]
        )
    }

    func testClassStaticMethodOptInRequiresABoolLiteral() {
        let prefix = "@AppAvailableClass(checkStaticMethods: "
        assertMacroExpansion(
            prefix + "enabled)\nclass Payment {}", expandedSource: "class Payment {}",
            diagnostics: [.init(message: "checkStaticMethods requires true or false", line: 1, column: prefix.count + 1)],
            macros: ["AppAvailableClass": AppAvailableClassMacro.self]
        )
    }

    func testPolicyMustBeStatic() {
        diagnose("@AppAvailable(onUnavailable: choice)", id: "policy", message: "Expected .assert or .skip", column: 30)
    }

    func testMissingFunctionBody() {
        diagnose("@AppAvailable(min: \"1.0.0\")", function: "func run()", id: "body", message: "@AppAvailable requires an implementation body")
    }
}
