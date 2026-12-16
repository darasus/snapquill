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

public struct PublishedRelease: Equatable {
    public static let endpoint = URL(string: "https://api.github.com/repos/darasus/snapquill/releases/latest")!
    public static let releases = URL(string: "https://github.com/darasus/snapquill/releases")!
    public let version: ReleaseVersion
    public var page: URL { Self.releases.appendingPathComponent("tag/v\(version)") }
    public let download: URL?

    public func isUpdate(for installed: String?, preview: Bool) -> Bool {
        guard let installed, let current = ReleaseVersion(installed) else { return false }
        return version > current || (preview && version == current)
    }

    public enum Failure: LocalizedError {
        case rateLimited, unavailable, invalid
        public var errorDescription: String? {
            switch self {
            case .rateLimited: return "GitHub’s request limit was reached. Try again later."
            case .unavailable: return "GitHub couldn’t provide the latest release. Try again later."
            case .invalid: return "The release information couldn’t be verified."
            }
        }
    }

    public init(data: Data, status: Int, appleSilicon: Bool) throws {
        struct Asset: Decodable { let name: String }
        struct Response: Decodable {
            let tag_name: String
            let draft, prerelease: Bool
            let assets: [Asset]
        }
        if status == 403 || status == 429 { throw Failure.rateLimited }
        guard status == 200 else { throw Failure.unavailable }
        guard let release = try? JSONDecoder().decode(Response.self, from: data),
              !release.draft, !release.prerelease, release.tag_name.first == "v",
              let version = ReleaseVersion(String(release.tag_name.dropFirst())) else { throw Failure.invalid }
        self.version = version
        let name = "Snapquill-\(version)-\(appleSilicon ? "arm64" : "x64").dmg"
        // Never open arbitrary URLs from the response.
        download = release.assets.contains(where: { $0.name == name })
            ? Self.releases.appendingPathComponent("download/v\(version)/\(name)") : nil
    }
}
