/// The one to three numeric fields of an Apple build version.
public struct AppBuild: Comparable, Hashable, Sendable, CustomStringConvertible {
    public enum ParseError: Error { case invalidFormat, overflow }

    public let major: UInt
    public let minor: UInt
    public let patch: UInt

    public init(_ major: UInt, _ minor: UInt = 0, _ patch: UInt = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init(parsing text: String) throws {
        let fields = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(fields.count),
              fields.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            throw ParseError.invalidFormat
        }
        guard let major = UInt(fields[0]),
              let minor = fields.count > 1 ? UInt(fields[1]) : 0,
              let patch = fields.count > 2 ? UInt(fields[2]) : 0 else {
            throw ParseError.overflow
        }
        self.init(major, minor, patch)
    }

    public var description: String {
        if patch != 0 { return "\(major).\(minor).\(patch)" }
        if minor != 0 { return "\(major).\(minor)" }
        return "\(major)"
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}
