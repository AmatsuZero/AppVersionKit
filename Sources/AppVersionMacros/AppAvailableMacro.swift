import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

public struct AppAvailableMacro: BodyMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingBodyFor declaration: some DeclSyntaxProtocol & WithOptionalCodeBlockSyntax,
        in context: some MacroExpansionContext
    ) throws -> [CodeBlockItemSyntax] {
        guard let function = declaration.as(FunctionDeclSyntax.self) else {
            throw AvailabilityDiagnostic.error(node, "declaration", "@AppAvailable is not supported on this declaration")
        }
        let occurrences = function.attributes.compactMap { $0.as(AttributeSyntax.self) }.filter { attribute in
            if let name = attribute.attributeName.as(IdentifierTypeSyntax.self) {
                return name.name.text == "AppAvailable"
            }
            guard let name = attribute.attributeName.as(MemberTypeSyntax.self) else { return false }
            return name.name.text == "AppAvailable"
                && name.baseType.as(IdentifierTypeSyntax.self)?.name.text == "AppVersionKit"
        }
        if occurrences.count > 1 {
            throw AvailabilityDiagnostic.error(node, "conflict", "Conflicting body macros: use a single @AppAvailable")
        }
        guard let body = function.body else {
            throw AvailabilityDiagnostic.error(node, "body", "@AppAvailable requires an implementation body")
        }
        let arguments = try AvailabilityArguments(node)
        let returnsVoid = isVoid(function.signature.returnClause?.type)
        if arguments.skip, !returnsVoid {
            throw AvailabilityDiagnostic.error(node, "skip", ".skip requires a Void-returning function")
        }
        guard arguments.hasRequirement else { return Array(body.statements) }
        let sourceLocation = context.location(of: node)
        let message = "\(function.name.text) requires \(arguments.requirementDescription)"
        let event = arguments.unavailableEvent(
            declaration: function.name.text,
            kind: "function",
            failurePolicy: arguments.skip ? "skip" : "assert",
            sourceFile: sourceLocation?.file,
            line: sourceLocation?.line,
            column: sourceLocation?.column
        )
        let sourceFile = sourceLocation?.file ?? ExprSyntax("#fileID")
        let sourceLine = sourceLocation?.line ?? ExprSyntax("#line")
        let failure: CodeBlockItemSyntax = arguments.skip
            ? "AppVersionKit.AppVersionRuntime.recordUnavailable(\(event))\nreturn"
            : """
            AppVersionKit.AppVersionRuntime.unavailable(
                \(event),
                message: \(literal: message),
                file: \(sourceFile),
                line: \(sourceLine)
            )
            """
        let available = arguments.availabilityCheck
        // Keep single-expression return inference, including Never and if/switch
        // branches that contain explicit returns. A second statement disables it.
        if !returnsVoid {
            let condition = ConditionElementSyntax(condition: .expression(available))
            let unavailable = CodeBlockSyntax(statements: [failure])
            let branch = IfExprSyntax(
                conditions: [condition], body: body, elseKeyword: .keyword(.else), elseBody: .codeBlock(unavailable)
            )
            return [CodeBlockItemSyntax(item: .expr(ExprSyntax(branch)))]
        }
        let check: CodeBlockItemSyntax = """
        guard \(available) else {
            \(failure)
        }
        """
        return [check] + Array(body.statements)
    }

    public static func expansion(
        of node: AttributeSyntax,
        providingBodyFor _: ClosureExprSyntax,
        in _: some MacroExpansionContext
    ) throws -> [CodeBlockItemSyntax] {
        throw AvailabilityDiagnostic.error(node, "declaration", "@AppAvailable is not supported on this declaration")
    }

    private static func isVoid(_ type: TypeSyntax?) -> Bool {
        guard let type else { return true }
        if let tuple = type.as(TupleTypeSyntax.self) { return tuple.elements.isEmpty }
        if let identifier = type.as(IdentifierTypeSyntax.self) { return identifier.name.text == "Void" }
        guard let member = type.as(MemberTypeSyntax.self) else { return false }
        return member.baseType.as(IdentifierTypeSyntax.self)?.name.text == "Swift" && member.name.text == "Void"
    }
}
