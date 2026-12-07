#if !COCOAPODS
    import AppVersionModel
    import AppVersionRuntime
#endif

/// Checks the host application's version on entry. The minimum build applies only at the minimum version.
@attached(body)
public macro AppAvailable(
    min: String? = nil, minBuild: UInt? = nil, max: String? = nil,
    feature: String? = nil,
    onUnavailable: AppAvailabilityFailurePolicy = .assert,
    severity: AppAvailabilityDiagnosticSeverity = .error
) = #externalMacro(module: "AppVersionMacros", type: "AppAvailableMacro")

/// Exposes isAppAvailable and traps on construction outside the class requirements.
@attached(member, names: arbitrary)
public macro AppAvailableClass(
    min: String? = nil, minBuild: UInt? = nil, max: String? = nil,
    feature: String? = nil, severity: AppAvailabilityDiagnosticSeverity = .error
) = #externalMacro(module: "AppVersionMacros", type: "AppAvailableClassMacro")
