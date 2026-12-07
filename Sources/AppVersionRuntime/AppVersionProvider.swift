#if !COCOAPODS
    import AppVersionModel
#endif
import Foundation

public protocol AppVersionProvider: Sendable {
    var currentVersion: AppVersion { get }
    var currentBuild: AppBuild? { get }
}

public extension AppVersionProvider {
    var currentBuild: AppBuild? { nil }
}

public struct BundleAppVersionProvider: AppVersionProvider {
    public init() {}

    public var currentVersion: AppVersion { Self.cachedVersion }
    public var currentBuild: AppBuild? { Self.cachedBuild }

    private static let marketingVersionKey = "CFBundleShortVersionString"
    private static let buildVersionKey = "CFBundleVersion"
    private static let cachedVersion: AppVersion = {
        do {
            return try marketingVersion(in: Bundle.main.infoDictionary)
        } catch {
            preconditionFailure("Invalid \(marketingVersionKey): \(error)")
        }
    }()
    private static let cachedBuild = build(in: Bundle.main.infoDictionary)

    enum MetadataError: Error { case missing, expectedString }

    static func marketingVersion(in info: [String: Any]?) throws -> AppVersion {
        guard let raw = info?[marketingVersionKey] else { throw MetadataError.missing }
        guard let text = raw as? String else { throw MetadataError.expectedString }
        return try AppVersion(parsing: text)
    }

    static func build(in info: [String: Any]?) -> AppBuild? {
        guard let text = info?[buildVersionKey] as? String else { return nil }
        return try? AppBuild(parsing: text)
    }
}
