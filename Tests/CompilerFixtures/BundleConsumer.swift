import AppVersionKit
import Foundation

@AppAvailable(min: "2.0.0")
func protectedValue() -> Int { 42 }

@AppAvailable(min: "2.0.0", onUnavailable: .skip)
func appendValue(_ values: inout [Int]) { values.append(7) }

@AppAvailable(min: "1.11.0", minBuild: 1200, max: "2.0.0", onUnavailable: .skip)
private func markAvailable(_ called: inout Bool) { called = true }

@AppAvailableClass(min: "1.11.0", minBuild: 1200, max: "2.0.0")
private final class BuildGatedFeature {}

@AppAvailableClass(min: "2.0.0", max: "3.0.0")
private class Feature {
    required init(value: Int) {
        FileHandle.standardOutput.write(Data("created \(value)\n".utf8))
    }

    convenience init() { self.init(value: 7) }
}

private final class InheritedFeature: Feature {}

@AppAvailableClass(min: "2.0.0")
private final class ImplicitFeature {}

@AppAvailableClass(min: "2.0.0")
private final class InheritedInitializer: NSObject {}

private struct FixedVersion: AppVersionProvider {
    let currentVersion: AppVersion
}

@AppAvailableClass(min: "2.0.0")
private final class Record: Codable, Sendable {
    let value: Int
    init(value: Int) { self.value = value }
}

private struct Flags: FeatureFlagProvider {
    let enabled: Set<String>
    func isEnabled(_ feature: String) -> Bool { enabled.contains(feature) }
}

@AppAvailableClass(feature: "Checkout")
private final class Checkout {}

@AppAvailableClass(max: "3.0.0")
private class PaymentBase {}

#if os(macOS)
    @AppAvailableClass(min: "1.15.0", checkStaticMethods: true)
#endif
private class StaticPayment: PaymentBase {
    static func start() -> Int { 42 }
    class func quote() -> Int { 7 }

    #if os(macOS)
        @AppAvailable(feature: "Extra", onUnavailable: .skip)
    #endif
    static func extra() { print("extra") }

    #if os(macOS)
        static func platform() -> Int { 17 }
    #endif
}

private extension StaticPayment {
    static func legacy() -> Int { 9 }
}

@main enum Consumer {
    static func main() throws {
        AppVersionRuntime.configureAvailabilityEventHandler { event in
            let message = "AVK_EVENT \(event.kind.rawValue) \(event.declaration) \(event.sourceFile):\(event.line):\(event.column)\n"
            FileHandle.standardError.write(Data(message.utf8))
        }
        switch CommandLine.arguments.last {
        case "flags":
            precondition(!AppVersionRuntime.isAvailable(feature: "Checkout"))
            AppVersionRuntime.configureFeatureFlags(Flags(enabled: ["Checkout"]))
            _ = Checkout()
            AppVersionRuntime.withFeatureFlagProvider(Flags(enabled: [])) {
                precondition(!AppVersionRuntime.isAvailable(feature: "Checkout"))
            }
            precondition(AppVersionRuntime.isAvailable(feature: "Checkout"))
            AppVersionRuntime.configureFeatureFlags(Flags(enabled: []))
            print(AppVersionRuntime.isAvailable(feature: "Checkout"))
        case "closedFlagClass":
            _ = Checkout()
            print("created")
        case "build":
            var called = false
            markAvailable(&called)
            print(called)
        case "buildClass":
            _ = BuildGatedFeature()
            print("created")
        case "assert": print(protectedValue())
        case "skip":
            var values: [Int] = []
            appendValue(&values)
            print(values)
        case "class": _ = Feature(value: 7)
        case "inherited": _ = InheritedFeature()
        case "implicit":
            _ = ImplicitFeature()
            print("created")
        case "inheritedInit":
            _ = InheritedInitializer()
            print("created")
        case "secondInstance":
            AppVersionRuntime.withProvider(FixedVersion(currentVersion: .init(2, 0, 0))) {
                _ = ImplicitFeature()
            }
            _ = ImplicitFeature()
            print("created twice")
        case "decode":
            let bytes = Data(#"{"value":7}"#.utf8)
            let record = try JSONDecoder().decode(Record.self, from: bytes)
            let encoded = try JSONEncoder().encode(record)
            precondition(encoded == bytes)
            print(record.value)
        case "cache":
            let first = AppVersionRuntime.current
            let plist = Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist")
            let replacement = ["CFBundleShortVersionString": "9.0.0"]
            let bytes = try PropertyListSerialization.data(fromPropertyList: replacement, format: .xml, options: 0)
            try bytes.write(to: plist)
            precondition(AppVersionRuntime.current == first)
            print(first)
        default: runStaticMethod(CommandLine.arguments.last)
        }
    }

    private static func runStaticMethod(_ mode: String?) {
        switch mode {
        case "static": print(StaticPayment.start())
        case "classMethod": print(StaticPayment.quote())
        case "guardedStatic":
            if StaticPayment.isAppAvailable { print(StaticPayment.start()) } else { print("fallback") }
        case "explicitStatic": StaticPayment.extra()
        case "extensionStatic": print(StaticPayment.legacy())
        case "conditionalStatic": print(StaticPayment.platform())
        default: preconditionFailure("unknown test case")
        }
    }
}
