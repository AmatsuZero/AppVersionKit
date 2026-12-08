import AppVersionKit

@AppAvailable(min: "2.5.0", minBuild: 1, onUnavailable: .skip)
public func callGatedFeature(_ called: inout Bool) {
    called = true
}

@AppAvailableClass(min: "2.5.0", minBuild: 1, max: "3.0.0", checkStaticMethods: true)
public final class GatedClass {
    public init() {}
    public static func value() -> Int { 42 }
}

@AppAvailable(min: "2.5.0", minBuild: 1, feature: "Checkout", onUnavailable: .skip)
public func callFlaggedFeature(_ called: inout Bool) {
    called = true
}
