import AppVersionKit

enum DemoVersion: String, CaseIterable {
    case installed = "Installed"
    case older = "1.9.9"
    case introduced = "2.0.0"
    case removed = "3.0.0"

    var version: AppVersion? {
        switch self {
        case .installed: nil
        case .older: .init(1, 9, 9)
        case .introduced: .init(2, 0, 0)
        case .removed: .init(3, 0, 0)
        }
    }
}

private struct FixedVersion: AppVersionProvider { let currentVersion: AppVersion }

enum DemoFeatures {
    static var installedVersion: String { AppVersionRuntime.current.description }

    @AppAvailable(min: "2.0.0", onUnavailable: .skip, severity: .warning)
    private static func featureA(_ executed: inout [String]) {
        executed.append("Feature A")
    }

    @AppAvailable(min: "2.0.0", max: "3.0.0", onUnavailable: .skip)
    private static func featureB(_ executed: inout [String]) {
        executed.append("Feature B")
    }

    static func run(as selection: DemoVersion) -> [String] {
        func execute() -> [String] {
            var executed: [String] = []
            featureA(&executed)
            featureB(&executed)
            return executed
        }
        guard let version = selection.version else { return execute() }
        return AppVersionRuntime.withProvider(FixedVersion(currentVersion: version), operation: execute)
    }
}
