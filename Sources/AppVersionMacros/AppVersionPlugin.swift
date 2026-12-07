import SwiftCompilerPlugin
import SwiftSyntaxMacros

@main struct AppVersionPlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [AppAvailableMacro.self, AppAvailableClassMacro.self]
}
