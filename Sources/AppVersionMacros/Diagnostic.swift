import SwiftDiagnostics
import SwiftSyntax

struct AvailabilityDiagnostic: DiagnosticMessage {
    let id: String
    let message: String
    var diagnosticID: MessageID { .init(domain: "AppVersionKit.AppAvailable", id: id) }
    var severity: DiagnosticSeverity { .error }

    static func error(_ node: some SyntaxProtocol, _ id: String, _ text: String) -> DiagnosticsError {
        DiagnosticsError(diagnostics: [Diagnostic(node: Syntax(node), message: Self(id: id, message: text))])
    }
}
