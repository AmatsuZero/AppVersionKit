import Foundation
#if !COCOAPODS
    import AppVersionModel
#endif

/// Describes a macro invocation that was reached while its App availability requirement was unavailable.
public struct AppAvailabilityEvent: Sendable, Equatable {
    public enum Kind: String, Sendable {
        case function
        case type
    }

    public let kind: Kind
    public let declaration: String
    /// The consumer source file containing the macro declaration.
    public let sourceFile: String
    public let line: UInt
    public let column: UInt
    public let min: AppVersion?
    public let minBuild: UInt?
    public let max: AppVersion?
    public let feature: String?
    public let failurePolicy: AppAvailabilityFailurePolicy

    public init(
        kind: Kind,
        declaration: String,
        sourceFile: String = #fileID,
        line: UInt = #line,
        column: UInt = #column,
        min: AppVersion? = nil,
        minBuild: UInt? = nil,
        max: AppVersion? = nil,
        feature: String? = nil,
        failurePolicy: AppAvailabilityFailurePolicy
    ) {
        self.kind = kind
        self.declaration = declaration
        self.sourceFile = sourceFile
        self.line = line
        self.column = column
        self.min = min
        self.minBuild = minBuild
        self.max = max
        self.feature = feature
        self.failurePolicy = failurePolicy
    }
}

/// Receives unavailable macro invocations synchronously on the calling executor.
public typealias AppAvailabilityEventHandler = @Sendable (AppAvailabilityEvent) -> Void

private final class AppAvailabilityEventConfiguration: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: AppAvailabilityEventHandler?

    func current() -> AppAvailabilityEventHandler? {
        lock.withLock { handler }
    }

    func install(_ newHandler: AppAvailabilityEventHandler?) {
        var previous = newHandler
        lock.withLock { swap(&handler, &previous) }
        withExtendedLifetime(previous) {}
    }
}

public extension AppVersionRuntime {
    private static let availabilityEvents = AppAvailabilityEventConfiguration()

    /// Installs a process-wide handler for unavailable macro invocations. Pass nil to stop receiving events.
    static func configureAvailabilityEventHandler(_ handler: AppAvailabilityEventHandler?) {
        availabilityEvents.install(handler)
    }

    /// Records an unavailable macro invocation. Bool availability queries never call this API.
    static func recordUnavailable(_ event: AppAvailabilityEvent) {
        let handler = availabilityEvents.current()
        handler?(event)
    }

    /// Records an unavailable macro invocation, then terminates the current execution.
    static func unavailable(
        _ event: AppAvailabilityEvent,
        message: String,
        file: StaticString = #fileID,
        line: UInt = #line
    ) -> Never {
        recordUnavailable(event)
        Swift.preconditionFailure(message, file: file, line: line)
    }
}
