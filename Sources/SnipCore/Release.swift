import Foundation

/// Snapquill's release workflow publishes stable vMAJOR.MINOR.PATCH tags.
public struct ReleaseVersion: Comparable, CustomStringConvertible {
    private let parts: [Int]

    public init?(_ string: String) {
        let fields = string.split(separator: ".", omittingEmptySubsequences: false)
        let values = fields.compactMap { Int($0) }
        guard values.count == 3, values.allSatisfy({ $0 >= 0 }),
              values.map(String.init).joined(separator: ".") == string else { return nil }
        parts = values
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
}
