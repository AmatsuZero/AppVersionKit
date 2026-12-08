import Foundation
#if !COCOAPODS
    import AppVersionModel
#endif

/// Synchronously reads the host's feature flags. Return false for unknown keys.
public protocol FeatureFlagProvider: Sendable {
    func isEnabled(_ feature: String) -> Bool
}

private final class FeatureFlagConfiguration: @unchecked Sendable {
    private let lock = NSLock()
    private var provider: (any FeatureFlagProvider)?

    func current() -> (any FeatureFlagProvider)? {
        lock.withLock { provider }
    }

    func install(_ newProvider: any FeatureFlagProvider) {
        // Release the previous provider after unlocking, even if its deinit calls back into the SDK.
        var previous: (any FeatureFlagProvider)? = newProvider
        lock.withLock { swap(&provider, &previous) }
        withExtendedLifetime(previous) {}
    }
}

extension AppVersionRuntime {
    private static let flags = FeatureFlagConfiguration()
    @TaskLocal private static var scopedFlags: (any FeatureFlagProvider)?

    /// Installs an app-wide provider. In-flight calls may finish with the previous provider.
    public static func configureFeatureFlags(_ provider: any FeatureFlagProvider) {
        flags.install(provider)
    }

    public static func withFeatureFlagProvider<R>(_ provider: any FeatureFlagProvider, operation: () throws -> R) rethrows -> R {
        try $scopedFlags.withValue(provider, operation: operation)
    }

    public nonisolated(nonsending) static func withFeatureFlagProvider<R>(
        _ provider: any FeatureFlagProvider, operation: nonisolated(nonsending) () async throws -> R
    ) async rethrows -> R {
        try await $scopedFlags.withValue(provider, operation: operation)
    }

    public static func isAvailable(min: AppVersion? = nil, max: AppVersion? = nil, feature: String) -> Bool {
        isAvailable(min: min, max: max) && isFeatureEnabled(feature)
    }

    public static func isAvailable(min: AppVersion, minBuild: UInt, max: AppVersion? = nil, feature: String) -> Bool {
        isAvailable(min: min, minBuild: minBuild, max: max) && isFeatureEnabled(feature)
    }

    public static func isAvailable(min: String, minBuild: UInt? = nil, max: String? = nil, feature: String) -> Bool {
        isAvailable(min: min, minBuild: minBuild, max: max) && isFeatureEnabled(feature)
    }

    public static func isAvailable(max: String, feature: String) -> Bool {
        isAvailable(max: max) && isFeatureEnabled(feature)
    }

    private static func isFeatureEnabled(_ feature: String) -> Bool {
        guard feature.contains(where: { !$0.isWhitespace }) else { return false }
        return (scopedFlags ?? flags.current())?.isEnabled(feature) ?? false
    }
}
