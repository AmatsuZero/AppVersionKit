import AppVersionModel
import SwiftParser
import SwiftSyntax
import SwiftSyntaxBuilder

struct AvailabilityArguments {
    var min: AppVersion?
    var minBuild: UInt?
    var max: AppVersion?
    var feature: String?
    var checkStaticMethods = false
    var skip = false

    init(_ attribute: AttributeSyntax) throws {
        guard case let .argumentList(arguments) = attribute.arguments else { return }
        var labels = Set<String>()
        for argument in arguments {
            guard let label = argument.label?.text, labels.insert(label).inserted else {
                throw AvailabilityDiagnostic.error(argument, "label", "Expected a unique AppAvailable argument label")
            }
            switch label {
            case "min": min = try Self.version(argument.expression)
            case "minBuild": minBuild = try Self.build(argument.expression)
            case "max": max = try Self.version(argument.expression)
            case "feature": feature = try Self.feature(argument.expression)
            case "checkStaticMethods":
                guard let literal = argument.expression.as(BooleanLiteralExprSyntax.self) else {
                    throw AvailabilityDiagnostic.error(argument.expression, "checkStaticMethods", "checkStaticMethods requires true or false")
                }
                checkStaticMethods = literal.literal.tokenKind == .keyword(.true)
            case "severity":
                guard let member = argument.expression.as(MemberAccessExprSyntax.self),
                      AppAvailabilityDiagnosticSeverity(rawValue: member.declName.baseName.text) != nil,
                      member.base.map({ Self.isEnumType($0, name: "AppAvailabilityDiagnosticSeverity", module: "AppVersionModel") }) ?? true
                else {
                    throw AvailabilityDiagnostic.error(argument.expression, "severity", "Expected .warning or .error")
                }
            case "onUnavailable":
                guard let member = argument.expression.as(MemberAccessExprSyntax.self),
                      ["assert", "skip"].contains(member.declName.baseName.text)
                else {
                    throw AvailabilityDiagnostic.error(argument.expression, "policy", "Expected .assert or .skip")
                }
                if let base = member.base, !Self.isEnumType(base, name: "AppAvailabilityFailurePolicy", module: "AppVersionRuntime") {
                    throw AvailabilityDiagnostic.error(base, "policy", "Expected .assert or .skip")
                }
                skip = member.declName.baseName.text == "skip"
            default: throw AvailabilityDiagnostic.error(argument, "label", "Unknown AppAvailable argument")
            }
        }
        if minBuild != nil, min == nil {
            throw AvailabilityDiagnostic.error(attribute, "buildWithoutMin", "minBuild requires a min version")
        }
        if let min, let max, min >= max {
            throw AvailabilityDiagnostic.error(attribute, "range", "min version must be lower than max")
        }
    }

    private static func isEnumType(_ base: ExprSyntax, name: String, module: String) -> Bool {
        if let type = base.as(DeclReferenceExprSyntax.self) {
            return type.baseName.text == name
        }
        guard let qualified = base.as(MemberAccessExprSyntax.self),
              let namespace = qualified.base?.as(DeclReferenceExprSyntax.self)?.baseName.text else { return false }
        return [module, "AppVersionKit"].contains(namespace) && qualified.declName.baseName.text == name
    }

    private static func version(_ expression: ExprSyntax) throws -> AppVersion? {
        if expression.is(NilLiteralExprSyntax.self) { return nil }
        guard let value = expression.as(StringLiteralExprSyntax.self)?.representedLiteralValue,
              let version = try? AppVersion(parsing: value)
        else {
            throw AvailabilityDiagnostic.error(expression, "version", "Invalid App version format; expected a literal such as \"3.2.0\"")
        }
        return version
    }

    private static func build(_ expression: ExprSyntax) throws -> UInt? {
        if expression.is(NilLiteralExprSyntax.self) { return nil }
        if let literal = expression.as(IntegerLiteralExprSyntax.self), !literal.hasError {
            let radix = literal.radix
            let digits = literal.literal.text.dropFirst(radix.literalPrefix.count).filter { $0 != "_" }
            if let value = UInt(digits, radix: radix.size) { return value }
        }
        throw AvailabilityDiagnostic.error(expression, "build", "minBuild must be a nonnegative UInt literal")
    }

    private static func feature(_ expression: ExprSyntax) throws -> String? {
        if expression.is(NilLiteralExprSyntax.self) { return nil }
        guard let value = expression.as(StringLiteralExprSyntax.self)?.representedLiteralValue,
              value.contains(where: { !$0.isWhitespace })
        else {
            throw AvailabilityDiagnostic.error(expression, "feature", "feature must be a nonempty string literal")
        }
        return value
    }

    var hasRequirement: Bool { min != nil || max != nil || feature != nil }

    var availabilityCheck: ExprSyntax {
        let call = FunctionCallExprSyntax(callee: ExprSyntax("AppVersionKit.AppVersionRuntime.isAvailable")) {
            LabeledExprSyntax(label: "min", expression: Self.bound(min))
            if let minBuild {
                LabeledExprSyntax(label: "minBuild", expression: IntegerLiteralExprSyntax(literal: .integerLiteral(String(minBuild))))
            }
            LabeledExprSyntax(label: "max", expression: Self.bound(max))
            if let feature {
                LabeledExprSyntax(label: "feature", expression: StringLiteralExprSyntax(content: feature))
            }
        }
        return ExprSyntax(call)
    }

    private static func bound(_ version: AppVersion?) -> ExprSyntax {
        guard let version else { return "nil" }
        return ".init(\(raw: version.major), \(raw: version.minor), \(raw: version.patch))"
    }

    var requirementDescription: String {
        let buildSuffix = minBuild.map { " (build \($0))" } ?? ""
        let versions = [min.map { ">= \($0)\(buildSuffix)" }, max.map { "< \($0)" }]
            .compactMap { $0 }
            .joined(separator: ", ")
        guard let feature else { return "App version \(versions)" }
        guard !versions.isEmpty else { return "feature \"\(feature)\" enabled" }
        return "App version \(versions), feature \"\(feature)\" enabled"
    }

    func unavailableEvent(
        declaration: String,
        kind: String,
        failurePolicy: String,
        sourceFile: ExprSyntax?,
        line: ExprSyntax?,
        column: ExprSyntax?
    ) -> ExprSyntax {
        let call = FunctionCallExprSyntax(callee: ExprSyntax("AppVersionKit.AppAvailabilityEvent")) {
            LabeledExprSyntax(label: "kind", expression: ExprSyntax(".\(raw: kind)"))
            LabeledExprSyntax(label: "declaration", expression: StringLiteralExprSyntax(content: declaration))
            LabeledExprSyntax(label: "sourceFile", expression: sourceFile ?? ExprSyntax("\"\""))
            LabeledExprSyntax(label: "line", expression: line ?? ExprSyntax("0"))
            LabeledExprSyntax(label: "column", expression: column ?? ExprSyntax("0"))
            LabeledExprSyntax(label: "min", expression: Self.bound(min))
            if let minBuild {
                LabeledExprSyntax(label: "minBuild", expression: IntegerLiteralExprSyntax(literal: .integerLiteral(String(minBuild))))
            }
            LabeledExprSyntax(label: "max", expression: Self.bound(max))
            if let feature {
                LabeledExprSyntax(label: "feature", expression: StringLiteralExprSyntax(content: feature))
            }
            LabeledExprSyntax(label: "failurePolicy", expression: ExprSyntax(".\(raw: failurePolicy)"))
        }
        return ExprSyntax(call)
    }
}
