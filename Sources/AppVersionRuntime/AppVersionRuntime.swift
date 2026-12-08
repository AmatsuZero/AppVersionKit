#if !COCOAPODS
    import AppVersionModel
#endif

public enum AppVersionRuntime {
    @TaskLocal static var scopedProvider: (any AppVersionProvider)?

    public static var current: AppVersion {
        (scopedProvider ?? BundleAppVersionProvider()).currentVersion
    }

    public static var currentBuild: AppBuild? {
        (scopedProvider ?? BundleAppVersionProvider()).currentBuild
    }

    public static func isAvailable(min: AppVersion? = nil, max: AppVersion? = nil) -> Bool {
        guard min != nil || max != nil else { return true }
        let version = current
        return (min.map { version >= $0 } ?? true) && (max.map { version < $0 } ?? true)
    }

    /// Checks an inclusive marketing-version and build floor. A newer marketing
    /// version satisfies the requirement without comparing its build version.
    public static func isAvailable(min: AppVersion, minBuild: UInt, max: AppVersion? = nil) -> Bool {
        let version = current
        guard version >= min, max.map({ version < $0 }) ?? true else { return false }
        guard version == min else { return true }
        guard let build = currentBuild else { return false }
        return build >= AppBuild(minBuild)
    }

    /// Checks three-part marketing version strings. Invalid bounds return false.
    public static func isAvailable(min: String, minBuild: UInt? = nil, max: String? = nil) -> Bool {
        do {
            let minimum = try AppVersion(parsing: min)
            let maximum = try max.map(AppVersion.init(parsing:))
            if let minBuild { return isAvailable(min: minimum, minBuild: minBuild, max: maximum) }
            return isAvailable(min: minimum, max: maximum)
        } catch {
            return false
        }
    }

    /// Checks an exclusive three-part marketing version ceiling. An invalid bound returns false.
    public static func isAvailable(max: String) -> Bool {
        guard let maximum = try? AppVersion(parsing: max) else { return false }
        return isAvailable(max: maximum)
    }

    public static func isCurrentVersion(oneOf versions: Set<AppVersion>) -> Bool {
        !versions.isEmpty && versions.contains(current)
    }

    public static func withProvider<R>(_ provider: any AppVersionProvider, operation: () throws -> R) rethrows -> R {
        try $scopedProvider.withValue(provider, operation: operation)
    }

    public nonisolated(nonsending) static func withProvider<R>(
        _ provider: any AppVersionProvider, operation: nonisolated(nonsending) () async throws -> R,
    ) async rethrows -> R {
        try await $scopedProvider.withValue(provider, operation: operation)
    }
}
