import SwiftIfConfig
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

public struct AppAvailableClassMacro: MemberMacro {
    public static func expansion(
        of node: AttributeSyntax, providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo _: [TypeSyntax], in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let type = declaration.as(ClassDeclSyntax.self) else {
            throw AvailabilityDiagnostic.error(node, "class", "@AppAvailableClass requires a class declaration")
        }
        let arguments = try AvailabilityArguments(node)
        let access: String
        if type.modifiers.contains(where: { ["open", "public"].contains($0.name.text) }) { access = "public " }
        else if type.modifiers.contains(where: { $0.name.text == "package" }) { access = "package " }
        else { access = "" }

        let nameOfClass = type.name.trimmed
        let own: ExprSyntax = arguments.hasRequirement ? arguments.availabilityCheck : "true"
        var predicate = own
        var members: [DeclSyntax] = []
        if var base = type.inheritanceClause?.inheritedTypes.first?.type {
            // The first inherited type can also be a protocol, e.g. @unchecked Sendable.
            if let attributed = base.as(AttributedTypeSyntax.self) { base = attributed.baseType }
            predicate = "_appVersionKitAllows(\(base.trimmed).self) && \(own)"
            members.append("""
            private nonisolated static func _appVersionKitAllows<T>(_ base: T.Type, fallback: \(nameOfClass).Type = \(nameOfClass).self) -> Swift.Bool { true }
            """)
        }
        if !type.modifiers.contains(where: { $0.name.text == "final" }) {
            // A gated superclass supplies the more specific overload; plain bases use the fallback.
            members.append("""
            \(raw: access)nonisolated static func _appVersionKitAllows(_ base: \(nameOfClass).Type) -> Swift.Bool {
                \(nameOfClass).isAppAvailable
            }
            """)
        }
        members.append("""
        @_nonoverride @nonobjc \(raw: access)nonisolated static var isAppAvailable: Swift.Bool {
            \(predicate)
        }
        """)
        guard arguments.hasRequirement else { return members }
        let sourceLocation = context.location(of: node)
        let message = "\(type.name.text) requires \(arguments.requirementDescription)"
        let event = arguments.unavailableEvent(
            declaration: type.name.text,
            kind: "type",
            failurePolicy: "assert",
            sourceFile: sourceLocation?.file,
            line: sourceLocation?.line,
            column: sourceLocation?.column
        )
        let sourceFile = sourceLocation?.file ?? ExprSyntax("#fileID")
        let sourceLine = sourceLocation?.line ?? ExprSyntax("#line")
        let name = context.makeUniqueName("appVersionCheck")
        // Never? can only contain nil. Swift synthesizes Codable without adding a payload key.
        // The compiler-generated name is private; decoding may initialize it, and no code mutates it afterward.
        members.append("""
        nonisolated(unsafe) private var \(name): Swift.Never? = {
            guard \(arguments.availabilityCheck) else {
                    AppVersionKit.AppVersionRuntime.unavailable(
                        \(event),
                        message: \(literal: message),
                        file: \(sourceFile),
                        line: \(sourceLine)
                    )
            }
            return nil
        }()
        """)
        return members
    }
}

extension AppAvailableClassMacro: MemberAttributeMacro {
    public static func expansion(
        of node: AttributeSyntax, attachedTo declaration: some DeclGroupSyntax,
        providingAttributesFor member: some DeclSyntaxProtocol, in context: some MacroExpansionContext
    ) throws -> [AttributeSyntax] {
        // Argument diagnostics are emitted once by the member role.
        guard declaration.is(ClassDeclSyntax.self), let function = member.as(FunctionDeclSyntax.self),
              function.isTypeMethod, (try? AvailabilityArguments(node))?.checkStaticMethods == true,
              try function.attributes.appVersionAttributes(named: "AppAvailable", in: context).isEmpty else { return [] }
        return ["@AppVersionKit.AppAvailable()"]
    }
}

extension FunctionDeclSyntax {
    var isTypeMethod: Bool {
        modifiers.contains { [.keyword(.static), .keyword(.class)].contains($0.name.tokenKind) }
    }
}

extension AttributeListSyntax {
    func appVersionAttributes(named expected: String, in context: some MacroExpansionContext) throws -> [AttributeSyntax] {
        var active = self
        let conditionals = compactMap { $0.as(IfConfigDeclSyntax.self) }
        if !conditionals.isEmpty {
            if let config = context.buildConfiguration {
                let resolved = removingInactive(in: config)
                for diagnostic in resolved.diagnostics { context.diagnose(diagnostic) }
                active = resolved.result.cast(AttributeListSyntax.self)
            } else {
                // Never silently drop a conditional availability rule if the host cannot resolve #if.
                for block in conditionals {
                    for clause in block.clauses {
                        if let attributes = clause.elements?.as(AttributeListSyntax.self),
                           try !attributes.appVersionAttributes(named: expected, in: context).isEmpty
                        {
                            throw AvailabilityDiagnostic.error(block, "conditionalAttribute", "Move #if around the entire declaration")
                        }
                    }
                }
            }
        }
        return active.compactMap { $0.as(AttributeSyntax.self) }.filter { attribute in
            if let name = attribute.attributeName.as(IdentifierTypeSyntax.self) { return name.name.text == expected }
            guard let name = attribute.attributeName.as(MemberTypeSyntax.self) else { return false }
            return name.name.text == expected && name.baseType.as(IdentifierTypeSyntax.self)?.name.text == "AppVersionKit"
        }
    }
}
