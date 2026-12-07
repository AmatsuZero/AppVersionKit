/// The three numeric fields of an Apple marketing version.
public struct AppVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public enum ParseError: Error { case invalidFormat, overflow }

    public let major: UInt
    public let minor: UInt
    public let patch: UInt

    public init(_ major: UInt, _ minor: UInt, _ patch: UInt) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init(parsing text: String) throws {
        let fields = text.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3, fields.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            throw ParseError.invalidFormat
        }
        guard let major = UInt(fields[0]), let minor = UInt(fields[1]), let patch = UInt(fields[2]) else {
            throw ParseError.overflow
        }
        self.init(major, minor, patch)
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}
