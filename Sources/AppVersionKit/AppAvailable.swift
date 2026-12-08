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

/// Checks construction and, when requested, static and class methods declared in the class body.
@attached(memberAttribute)
@attached(member, names: arbitrary)
public macro AppAvailableClass(
    min: String? = nil, minBuild: UInt? = nil, max: String? = nil,
    feature: String? = nil, severity: AppAvailabilityDiagnosticSeverity = .error,
    checkStaticMethods: Bool = false
) = #externalMacro(module: "AppVersionMacros", type: "AppAvailableClassMacro")
