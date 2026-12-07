import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

public struct AppAvailableClassMacro: MemberMacro {
    public static func expansion(
        of node: AttributeSyntax, providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo protocols: [TypeSyntax], in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let type = declaration.as(ClassDeclSyntax.self) else {
            throw AvailabilityDiagnostic.error(node, "class", "@AppAvailableClass requires a class declaration")
        }
        let arguments = try AvailabilityArguments(node)
        guard arguments.min != nil || arguments.max != nil else { return [] }
        let message = "\(type.name.text) requires App version \(arguments.requirements)"
        let name = context.makeUniqueName("appVersionCheck")
        // Never? can only contain nil. Swift synthesizes Codable without adding a payload key.
        // The compiler-generated name is private; decoding may initialize it, and no code mutates it afterward.
        return ["""
            nonisolated(unsafe) private var \(name): Swift.Never? = {
                guard \(arguments.availabilityCheck) else {
                    Swift.preconditionFailure(\(literal: message))
                }
                return nil
            }()
            """]
    }
}
