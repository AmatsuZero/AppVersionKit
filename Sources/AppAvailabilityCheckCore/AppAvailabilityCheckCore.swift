import AppVersionModel
import Foundation
import SwiftParser
import SwiftSyntax

/// One Swift source file that participates in availability checking.
public struct AvailabilitySource: Sendable {
    public let path: String
    public let contents: String

    public init(path: String, contents: String) {
        self.path = path
        self.contents = contents
    }
}

/// A source-located availability requirement that the host build does not prove.
public struct AvailabilityFinding: Equatable, Sendable {
    public let path: String
    public let line: Int
    public let column: Int
    public let severity: AppAvailabilityDiagnosticSeverity
    public let message: String

    public init(path: String, line: Int, column: Int, severity: AppAvailabilityDiagnosticSeverity, message: String) {
        self.path = path
        self.line = line
        self.column = column
        self.severity = severity
        self.message = message
    }
}

/// Finds direct calls to declarations annotated with AppVersionKit availability macros.
///
/// This intentionally stays conservative. It only reports calls that can be resolved
/// from source spelling alone and only accepts guards whose truth is unambiguous.
public func checkAvailability(
    sources: [AvailabilitySource], version: AppVersion, build: UInt?, defaultSeverity: AppAvailabilityDiagnosticSeverity = .error
) -> [AvailabilityFinding] {
    let declarationSources = sources.filter { $0.contents.range(of: "AppAvailable") != nil }
    guard !declarationSources.isEmpty else { return [] }
    let initialSources = declarationSources.map { source in
        ParsedSource(source: source, tree: Parser.parse(source: source.contents))
    }
    let initialIndex = DeclarationIndex(sources: initialSources)
    guard !initialIndex.candidateSpellings.isEmpty else { return [] }
    let declarationPaths = Set(declarationSources.map(\.path))
    let spellings = initialIndex.candidateSpellings
    let parsedSources = initialSources + sources.filter { source in
        !declarationPaths.contains(source.path) && spellings.contains { source.contents.range(of: $0) != nil }
    }.map { source in
        ParsedSource(source: source, tree: Parser.parse(source: source.contents))
    }
    let index = DeclarationIndex(sources: parsedSources)

    let host = HostBuild(version: version, build: build, defaultSeverity: defaultSeverity)
    return parsedSources.flatMap { source in
        SourceAnalyzer(source: source, index: index, host: host).findings
    }.sorted { lhs, rhs in
        (lhs.path, lhs.line, lhs.column) < (rhs.path, rhs.line, rhs.column)
    }
}

private struct ParsedSource {
    let source: AvailabilitySource
    let tree: SourceFileSyntax
}

private struct HostBuild {
    let version: AppVersion
    let build: UInt?
    let defaultSeverity: AppAvailabilityDiagnosticSeverity

    func satisfies(_ requirement: Requirement) -> Bool {
        guard requirement.feature == nil,
              requirement.min.map({ version >= $0 }) ?? true,
              requirement.max.map({ version < $0 }) ?? true else { return false }
        guard let minBuild = requirement.minBuild else { return true }
        guard let min = requirement.min else { return false }
        guard version == min else { return version > min }
        return build.map { $0 >= minBuild } ?? false
    }
}

private struct Requirement: Hashable {
    let min: AppVersion?
    let minBuild: UInt?
    let max: AppVersion?
    let feature: String?
    var severity: AppAvailabilityDiagnosticSeverity? = nil

    var description: String {
        let buildSuffix = minBuild.map { " (build \($0))" } ?? ""
        let versions = [min.map { ">= \($0)\(buildSuffix)" }, max.map { "< \($0)" }]
            .compactMap { $0 }
            .joined(separator: ", ")
        guard let feature else { return versions.isEmpty ? "App availability" : "App version \(versions)" }
        return versions.isEmpty ? "feature \"\(feature)\" enabled" : "App version \(versions), feature \"\(feature)\" enabled"
    }

    var runtimeQuery: String {
        var arguments: [String] = []
        if let min { arguments.append("min: \"\(min)\"") }
        if let minBuild { arguments.append("minBuild: \(minBuild)") }
        if let max { arguments.append("max: \"\(max)\"") }
        if let feature { arguments.append("feature: \(String(reflecting: feature))") }
        return "AppVersionRuntime.isAvailable(\(arguments.joined(separator: ", ")))"
    }

    /// Whether entering `self` guarantees that `other` is available.
    func covers(_ other: Requirement) -> Bool {
        guard other.feature == nil || feature == other.feature else { return false }

        if let otherMax = other.max {
            guard let max, max <= otherMax else { return false }
        }
        if let otherMin = other.min {
            guard let min, min >= otherMin else { return false }
            if let otherBuild = other.minBuild, min == otherMin,
               (minBuild ?? 0) < otherBuild
            {
                return false
            }
        }
        return true
    }
}

private enum Target: Hashable {
    case type(String)
    case globalFunction(name: String, labels: [String?])
    case instanceFunction(type: String, name: String, labels: [String?])
    case staticFunction(type: String, name: String, labels: [String?])

    var displayName: String {
        switch self {
        case let .type(name): name
        case let .globalFunction(name, _), let .instanceFunction(_, name, _), let .staticFunction(_, name, _): "\(name)()"
        }
    }

    var isStaticFunction: Bool {
        if case .staticFunction = self { return true }
        return false
    }
}

private struct DeclarationIndex {
    private(set) var requirements: [Target: Requirement] = [:]
    private let declarations: Set<Target>
    private let staticFunctions: Set<Target>
    private let baseTypes: [String: String]
    private let ambiguousTypes: Set<String>

    init(sources: [ParsedSource]) {
        let collector = DeclarationCollector()
        for source in sources { collector.walk(source.tree) }
        requirements = collector.requirements
        declarations = collector.seen
        staticFunctions = collector.staticFunctions
        baseTypes = collector.baseTypes
        ambiguousTypes = collector.ambiguousTypes
    }

    var candidateSpellings: Set<String> {
        Set((Array(requirements.keys.filter { !$0.isStaticFunction }) + Array(staticFunctions)).map {
            switch $0 {
            case let .type(name): name
            case let .globalFunction(name, _), let .instanceFunction(_, name, _), let .staticFunction(_, name, _): name
            }
        })
    }

    func requirement(for call: FunctionCallExprSyntax, in type: String?, staticContext: Bool) -> (Target, Requirement?)? {
        let labels = call.arguments.map { $0.label?.text }
        let expression = call.calledExpression
        let member = expression.as(MemberAccessExprSyntax.self)
        let simpleName = calledName(expression)
        if let name = simpleName ?? (member?.declName.baseName.text == "init" ? member?.base.flatMap(calledName) : nil),
           !ambiguousTypes.contains(name), let requirement = requirements[.type(name)]
        {
            return (.type(name), requirement)
        }
        guard let name = calledMemberName(expression) else { return nil }
        if let receiver = member?.base.flatMap(calledName) {
            let owner = (receiver == "self" || receiver == "Self") ? type : receiver
            guard let owner, !ambiguousTypes.contains(owner) else { return nil }
            let staticTarget = Target.staticFunction(type: owner, name: name, labels: labels)
            let isStaticReceiver = receiver != "self" || staticContext
            if isStaticReceiver, staticFunctions.contains(staticTarget) {
                return (staticTarget, requirements[staticTarget])
            }
            let target = Target.instanceFunction(type: owner, name: name, labels: labels)
            return requirements[target].map { (target, $0) }
        }
        guard simpleName != nil else { return nil }
        if let type {
            let staticTarget = Target.staticFunction(type: type, name: name, labels: labels)
            if staticContext, !ambiguousTypes.contains(type), staticFunctions.contains(staticTarget) {
                return (staticTarget, requirements[staticTarget])
            }
            let target = Target.instanceFunction(type: type, name: name, labels: labels)
            if declarations.contains(target) {
                guard !ambiguousTypes.contains(type) else { return nil }
                return requirements[target].map { (target, $0) }
            }
        }
        let target = Target.globalFunction(name: name, labels: labels)
        return requirements[target].map { (target, $0) }
    }

    func rules(forTypeNamed name: String) -> [Requirement] {
        var current: String? = name
        var visited = Set<String>()
        var rules: [Requirement] = []
        while let type = current, !ambiguousTypes.contains(type), visited.insert(type).inserted {
            if let rule = requirements[.type(type)] { rules.append(rule) }
            current = baseTypes[type]
        }
        return rules
    }
}

private func typeName(_ node: Syntax) -> String? {
    node.as(ClassDeclSyntax.self)?.name.text
        ?? node.as(StructDeclSyntax.self)?.name.text
        ?? node.as(EnumDeclSyntax.self)?.name.text
        ?? node.as(ActorDeclSyntax.self)?.name.text
        ?? node.as(ExtensionDeclSyntax.self).flatMap { simpleTypeName($0.extendedType) }
}

private final class DeclarationCollector: SyntaxVisitor {
    var requirements: [Target: Requirement] = [:]
    var seen = Set<Target>()
    var staticFunctions = Set<Target>()
    private var staticFunctionSignatures = Set<Target>()
    var baseTypes: [String: String] = [:]
    var ambiguousTypes = Set<String>()
    private var typeNames = Set<String>()

    init() { super.init(viewMode: .sourceAccurate) }

    private func record(_ target: Target, attributes: AttributeListSyntax) {
        if seen.insert(target).inserted {
            requirements[target] = requirement(from: attributes)
        } else {
            // Equal argument labels do not distinguish parameter-type overloads.
            requirements.removeValue(forKey: target)
        }
    }

    override func visit(_ node: ClassDeclSyntax) -> SyntaxVisitorContinueKind {
        if !typeNames.insert(node.name.text).inserted { ambiguousTypes.insert(node.name.text) }
        baseTypes[node.name.text] = node.inheritanceClause?.inheritedTypes.first.flatMap { simpleTypeName($0.type) }
        record(.type(node.name.text), attributes: node.attributes)
        return .visitChildren
    }

    override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
        let labels = node.signature.parameterClause.parameters.map {
            $0.firstName.text == "_" ? nil : $0.firstName.text
        }
        if let owner = directMemberOwner(of: node) {
            if let name = typeName(owner) {
                record(.instanceFunction(type: name, name: node.name.text, labels: labels), attributes: node.attributes)
                if isStaticOrClassMethod(node) {
                    let target = Target.staticFunction(type: name, name: node.name.text, labels: labels)
                    if !staticFunctionSignatures.insert(target).inserted {
                        staticFunctions.remove(target)
                    } else if let classDecl = owner.as(ClassDeclSyntax.self), checksStaticMethods(classDecl.attributes) {
                        staticFunctions.insert(target)
                        record(target, attributes: node.attributes)
                    }
                }
            }
        } else if node.parent?.parent?.parent?.is(SourceFileSyntax.self) == true {
            record(.globalFunction(name: node.name.text, labels: labels), attributes: node.attributes)
        }
        return .visitChildren
    }
}

private final class SourceAnalyzer {
    private let source: ParsedSource
    private let index: DeclarationIndex
    private let host: HostBuild
    private let converter: SourceLocationConverter
    private var findingsStorage: [AvailabilityFinding] = []

    init(source: ParsedSource, index: DeclarationIndex, host: HostBuild) {
        self.source = source
        self.index = index
        self.host = host
        converter = SourceLocationConverter(fileName: source.source.path, tree: source.tree)
    }

    var findings: [AvailabilityFinding] {
        analyze(Syntax(source.tree), owner: nil, protected: Protection(), staticContext: false)
        return findingsStorage
    }

    private func analyze(_ node: Syntax, owner: String?, protected: Protection, staticContext: Bool) {
        if node.is(TokenSyntax.self) || node.is(AttributeListSyntax.self) { return }
        if let items = node.as(CodeBlockItemListSyntax.self) {
            var active = protected
            for item in items {
                analyze(Syntax(item.item), owner: owner, protected: active, staticContext: staticContext)
                // Swift requires control to leave every guard's failure branch.
                if let statement = item.item.as(GuardStmtSyntax.self), let proof = protection(in: statement.conditions, owner: owner) {
                    active.insert(proof)
                }
            }
            return
        }
        if let conditional = node.as(IfExprSyntax.self) {
            analyze(Syntax(conditional.conditions), owner: owner, protected: protected, staticContext: staticContext)
            var success = protected
            if let proof = protection(in: conditional.conditions, owner: owner) { success.insert(proof) }
            analyze(Syntax(conditional.body), owner: owner, protected: success, staticContext: staticContext)
            if let alternate = conditional.elseBody { analyze(Syntax(alternate), owner: owner, protected: protected, staticContext: staticContext) }
            return
        }
        if let function = node.as(FunctionDeclSyntax.self) {
            var entry = Protection()
            if let rule = requirement(from: function.attributes) { entry.insert(.requirement(rule)) }
            if isStaticOrClassMethod(function), let declaration = directMemberOwner(of: function)?.as(ClassDeclSyntax.self),
               checksStaticMethods(declaration.attributes)
            {
                entry.insert(.type(declaration.name.text))
            }
            if let body = function.body {
                analyze(Syntax(body), owner: owner, protected: entry, staticContext: isStaticOrClassMethod(function))
            }
            return
        }
        if let closure = node.as(ClosureExprSyntax.self) {
            // A closure can execute after the surrounding availability check.
            analyze(Syntax(closure.statements), owner: owner, protected: Protection(), staticContext: staticContext)
            return
        }
        if let call = node.as(FunctionCallExprSyntax.self) {
            record(call, owner: owner, protected: protected, staticContext: staticContext)
        }
        let newOwner = node.is(DeclSyntax.self) ? typeName(node) : nil
        for child in node.children(viewMode: .sourceAccurate) {
            analyze(
                child,
                owner: newOwner ?? owner,
                protected: newOwner == nil ? protected : Protection(),
                staticContext: newOwner == nil ? staticContext : false
            )
        }
    }

    private func record(_ call: FunctionCallExprSyntax, owner: String?, protected: Protection, staticContext: Bool) {
        guard let (target, ownRule) = index.requirement(for: call, in: owner, staticContext: staticContext) else { return }
        let rules: [(requirement: Requirement, isClassRequirement: Bool)]
        switch target {
        case let .type(type):
            rules = index.rules(forTypeNamed: type).map { ($0, true) }
        case let .staticFunction(type, _, _):
            rules = index.rules(forTypeNamed: type).map { ($0, true) }
                + (ownRule.map { [($0, false)] } ?? [])
        case .globalFunction, .instanceFunction:
            guard let ownRule else { return }
            rules = [(ownRule, false)]
        }
        let unmet = rules.filter {
            !host.satisfies($0.requirement)
                && !protected.covers(
                    target: target,
                    requirement: $0.requirement,
                    index: index,
                    allowExactTypeMatch: $0.isClassRequirement
                )
        }
        // A warning on a subclass cannot mask an error from an unavailable superclass.
        guard let unmetRequirement = unmet.first(where: { ($0.requirement.severity ?? host.defaultSeverity) == .error }) ?? unmet.first else { return }
        let requirement = unmetRequirement.requirement
        let location = call.startLocation(converter: converter)
        let guidance: String
        switch target {
        case let .type(type):
            guidance = "Check \(type).isAppAvailable before this call"
        case let .staticFunction(type, _, _) where unmetRequirement.isClassRequirement:
            guidance = "Check \(type).isAppAvailable before this call"
        case .globalFunction, .instanceFunction, .staticFunction:
            guidance = "Check \(requirement.runtimeQuery) before this call"
        }
        findingsStorage.append(.init(
            path: source.source.path,
            line: location.line,
            column: location.column,
            severity: requirement.severity ?? host.defaultSeverity,
            message: "\(target.displayName) requires \(requirement.description). \(guidance), or annotate the enclosing method with @AppAvailable."
        ))
    }
}

private struct Protection {
    private var types = Set<String>()
    private var requirements = Set<Requirement>()

    mutating func insert(_ proof: Protection) {
        types.formUnion(proof.types)
        requirements.formUnion(proof.requirements)
    }

    static func type(_ name: String) -> Self {
        var protection = Self()
        protection.types.insert(name)
        return protection
    }

    static func requirement(_ requirement: Requirement) -> Self {
        var protection = Self()
        protection.requirements.insert(requirement)
        return protection
    }

    func covers(
        target: Target, requirement: Requirement, index: DeclarationIndex,
        allowExactTypeMatch: Bool = true
    ) -> Bool {
        if allowExactTypeMatch, case let .type(name) = target, types.contains(name) { return true }
        if allowExactTypeMatch, case let .staticFunction(name, _, _) = target, types.contains(name) { return true }
        if requirements.contains(where: { $0.covers(requirement) }) { return true }
        return types.flatMap(index.rules(forTypeNamed:)).contains(where: { $0.covers(requirement) })
    }
}

private func directMemberOwner(of function: FunctionDeclSyntax) -> Syntax? {
    var current = function.parent
    while let node = current {
        if node.is(CodeBlockSyntax.self) || node.is(ClosureExprSyntax.self) { return nil }
        if node.is(MemberBlockSyntax.self) { return node.parent }
        current = node.parent
    }
    return nil
}

private func requirement(from attributes: AttributeListSyntax) -> Requirement? {
    guard let attribute = attributes.compactMap({ $0.as(AttributeSyntax.self) }).first(where: {
        isAppVersionAttribute($0, named: "AppAvailable") || isAppVersionAttribute($0, named: "AppAvailableClass")
    }) else { return nil }
    return requirement(from: attribute)
}

private func checksStaticMethods(_ attributes: AttributeListSyntax) -> Bool {
    guard let attribute = attributes.compactMap({ $0.as(AttributeSyntax.self) }).first(where: {
        isAppVersionAttribute($0, named: "AppAvailableClass")
    }) else { return false }
    guard case let .argumentList(arguments) = attribute.arguments,
          let option = arguments.first(where: { $0.label?.text == "checkStaticMethods" }) else { return true }
    return option.expression.as(BooleanLiteralExprSyntax.self)?.literal.tokenKind == .keyword(.true)
}

private func isStaticOrClassMethod(_ function: FunctionDeclSyntax) -> Bool {
    function.modifiers.contains { ["static", "class"].contains($0.name.text) }
}

private func requirement(from attribute: AttributeSyntax) -> Requirement? {
    guard case let .argumentList(arguments) = attribute.arguments else { return nil }
    var min: AppVersion?
    var minBuild: UInt?
    var max: AppVersion?
    var feature: String?
    var severity: AppAvailabilityDiagnosticSeverity?
    for argument in arguments {
        switch argument.label?.text {
        case "min": min = versionLiteral(argument.expression)
        case "minBuild": minBuild = uintLiteral(argument.expression)
        case "max": max = versionLiteral(argument.expression)
        case "feature": feature = stringLiteral(argument.expression)
        case "severity":
            if let member = argument.expression.as(MemberAccessExprSyntax.self) {
                severity = AppAvailabilityDiagnosticSeverity(rawValue: member.declName.baseName.text)
            }
        default: continue
        }
    }
    return Requirement(min: min, minBuild: minBuild, max: max, feature: feature, severity: severity)
}

private func protection(in conditions: ConditionElementListSyntax, owner: String?) -> Protection? {
    guard conditions.count == 1,
          case let .expression(expression) = conditions.first!.condition else { return nil }
    return protection(in: expression, owner: owner)
}

private func protection(in expression: ExprSyntax, owner: String?) -> Protection? {
    if let member = expression.as(MemberAccessExprSyntax.self),
       member.declName.baseName.text == "isAppAvailable",
       let base = member.base,
       let name = calledName(base)
    {
        guard expression.trimmedDescription == "\(name).isAppAvailable" else { return nil }
        return .type(name == "Self" ? owner ?? name : name)
    }
    guard let call = expression.as(FunctionCallExprSyntax.self),
          calledMemberName(call.calledExpression) == "isAvailable",
          let member = call.calledExpression.as(MemberAccessExprSyntax.self),
          let base = member.base,
          ["AppVersionRuntime", "AppVersionKit.AppVersionRuntime"].contains(base.trimmedDescription)
    else {
        return nil
    }
    var min: AppVersion?
    var minBuild: UInt?
    var max: AppVersion?
    var feature: String?
    for argument in call.arguments {
        switch argument.label?.text {
        case "min":
            if argument.expression.is(NilLiteralExprSyntax.self) { continue }
            guard let value = appVersionExpression(argument.expression) else { return nil }
            min = value
        case "minBuild":
            if argument.expression.is(NilLiteralExprSyntax.self) { continue }
            guard let value = uintLiteral(argument.expression) else { return nil }
            minBuild = value
        case "max":
            if argument.expression.is(NilLiteralExprSyntax.self) { continue }
            guard let value = appVersionExpression(argument.expression) else { return nil }
            max = value
        case "feature":
            if argument.expression.is(NilLiteralExprSyntax.self) { continue }
            guard let value = stringLiteral(argument.expression) else { return nil }
            feature = value
        default: continue
        }
    }
    return .requirement(Requirement(min: min, minBuild: minBuild, max: max, feature: feature))
}

private func isAppVersionAttribute(_ attribute: AttributeSyntax, named name: String) -> Bool {
    if let identifier = attribute.attributeName.as(IdentifierTypeSyntax.self) { return identifier.name.text == name }
    guard let member = attribute.attributeName.as(MemberTypeSyntax.self), member.name.text == name else { return false }
    return member.baseType.as(IdentifierTypeSyntax.self)?.name.text == "AppVersionKit"
}

private func simpleTypeName(_ type: TypeSyntax) -> String? {
    if let identifier = type.as(IdentifierTypeSyntax.self) { return identifier.name.text }
    return type.as(MemberTypeSyntax.self)?.name.text
}

private func calledName(_ expression: ExprSyntax) -> String? {
    expression.as(DeclReferenceExprSyntax.self)?.baseName.text
}

private func calledMemberName(_ expression: ExprSyntax) -> String? {
    if let name = calledName(expression) { return name }
    return expression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
}

private func stringLiteral(_ expression: ExprSyntax) -> String? {
    expression.as(StringLiteralExprSyntax.self)?.representedLiteralValue
}

private func versionLiteral(_ expression: ExprSyntax) -> AppVersion? {
    guard let text = stringLiteral(expression) else { return nil }
    return try? AppVersion(parsing: text)
}

private func uintLiteral(_ expression: ExprSyntax) -> UInt? {
    guard let literal = expression.as(IntegerLiteralExprSyntax.self), !literal.hasError else { return nil }
    let radix = literal.radix
    let digits = literal.literal.text.dropFirst(radix.literalPrefix.count).filter { $0 != "_" }
    return UInt(digits, radix: radix.size)
}

private func appVersionExpression(_ expression: ExprSyntax) -> AppVersion? {
    if expression.is(StringLiteralExprSyntax.self) { return versionLiteral(expression) }
    guard let call = expression.as(FunctionCallExprSyntax.self),
          [".init", "AppVersion", "AppVersion.init", "AppVersionKit.AppVersion", "AppVersionKit.AppVersion.init"].contains(call.calledExpression.trimmedDescription),
          call.arguments.count == 3 else { return nil }
    let values = call.arguments.compactMap { uintLiteral($0.expression) }
    guard values.count == 3 else { return nil }
    return AppVersion(values[0], values[1], values[2])
}
