#if !COCOAPODS
    import AppVersionRuntime
#endif

/// Checks the host application's version on entry. The minimum build applies only at the minimum version.
@attached(body)
public macro AppAvailable(
    min: String? = nil, minBuild: UInt? = nil, max: String? = nil,
    feature: String? = nil,
    onUnavailable: AppAvailabilityFailurePolicy = .assert,
) = #externalMacro(module: "AppVersionMacros", type: "AppAvailableMacro")

/// Traps during normal Swift initialization of an instance outside the given version range.
@attached(member, names: arbitrary)
public macro AppAvailableClass(
    min: String? = nil, minBuild: UInt? = nil, max: String? = nil,
    feature: String? = nil
) = #externalMacro(module: "AppVersionMacros", type: "AppAvailableClassMacro")
