import AppAvailabilityCheckCore
import AppVersionModel
import Foundation

private struct InputError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

private func run(_ arguments: [String]) throws -> Int32 {
    var version: AppVersion?
    var build: AppBuild?
    var defaultSeverity = AppAvailabilityDiagnosticSeverity.error
    var paths: [String] = []
    var args = arguments.makeIterator()
    while let argument = args.next() {
        switch argument {
        case "--version", "--build", "--severity", "--file-list":
            guard let value = args.next() else { throw InputError("missing value for \(argument)") }
            switch argument {
            case "--version":
                guard let parsed = try? AppVersion(parsing: value) else { throw InputError("invalid marketing version: \(value)") }
                version = parsed
            case "--build":
                guard let parsed = try? AppBuild(parsing: value) else { throw InputError("invalid build: \(value)") }
                build = parsed
            case "--severity":
                guard let parsed = AppAvailabilityDiagnosticSeverity(rawValue: value) else { throw InputError("expected warning or error, got \(value)") }
                defaultSeverity = parsed
            default:
                let lines = try String(contentsOfFile: value, encoding: .utf8).split(whereSeparator: \.isNewline)
                paths += lines.map(String.init)
            }
        default:
            guard argument.hasSuffix(".swift") else { throw InputError("unexpected argument: \(argument)") }
            paths.append(argument)
        }
    }
    guard let version, !paths.isEmpty else {
        throw InputError("usage: app-availability-check --version X.Y.Z [--build N] [--severity warning|error] --file-list PATH (or Swift files)")
    }
    let sources = try Set(paths).sorted().map { path in
        AvailabilitySource(path: path, contents: try String(contentsOfFile: path, encoding: .utf8))
    }
    // minBuild is an integer floor; for an Apple build A.B.C its comparison
    // with that floor is exactly the comparison of A with the floor.
    let findings = checkAvailability(sources: sources, version: version, build: build?.major, defaultSeverity: defaultSeverity)
    for finding in findings {
        print("\(finding.path):\(finding.line):\(finding.column): \(finding.severity.rawValue): \(finding.message) [AppVersionKit]")
    }
    return findings.contains { $0.severity == .error } ? 1 : 0
}

do {
    exit(try run(Array(CommandLine.arguments.dropFirst())))
} catch {
    FileHandle.standardError.write(Data("error: AppVersionKit availability check: \(error)\n".utf8))
    exit(2)
}
