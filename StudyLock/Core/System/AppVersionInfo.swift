import Foundation

struct ParsedReleaseTag: Equatable, Sendable {
    let rawTag: String
    let marketingVersion: String
    let prereleaseIdentifier: String?
    let isPrerelease: Bool
}

enum ReleaseTagParseError: Error, Equatable, LocalizedError, Sendable {
    case invalidTagFormat(String)

    var errorDescription: String? {
        switch self {
        case let .invalidTagFormat(tag):
            "Invalid release tag '\(tag)'. Expected format vMAJOR.MINOR.PATCH or vMAJOR.MINOR.PATCH-prerelease."
        }
    }
}

enum AppVersionParser {
    /// Parses a Git release tag such as `v1.0.0` or `v1.0.0-beta.1` into
    /// an Apple-compliant numeric `CFBundleShortVersionString` plus prerelease metadata.
    static func parse(tag rawTag: String) throws -> ParsedReleaseTag {
        let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("v") else {
            throw ReleaseTagParseError.invalidTagFormat(rawTag)
        }
        let withoutPrefix = String(trimmed.dropFirst())
        let parts = withoutPrefix.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let versionPart = String(parts[0])

        let numericSegments = versionPart.split(separator: ".", omittingEmptySubsequences: false)
        guard numericSegments.count == 3,
              numericSegments.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) })
        else {
            throw ReleaseTagParseError.invalidTagFormat(rawTag)
        }

        let prerelease: String?
        if parts.count == 2 {
            let candidate = String(parts[1])
            guard !candidate.isEmpty,
                  candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") })
            else {
                throw ReleaseTagParseError.invalidTagFormat(rawTag)
            }
            prerelease = candidate
        } else {
            prerelease = nil
        }

        return ParsedReleaseTag(
            rawTag: trimmed,
            marketingVersion: versionPart,
            prereleaseIdentifier: prerelease,
            isPrerelease: prerelease != nil
        )
    }
}

struct AppVersionInfo: Equatable, Sendable {
    let marketingVersion: String
    let buildNumber: String
    let releaseTag: String?

    var formattedDisplay: String {
        if let releaseTag, !releaseTag.isEmpty, releaseTag != marketingVersion {
            return "\(releaseTag) (Build \(buildNumber))"
        }
        return "v\(marketingVersion) (Build \(buildNumber))"
    }

    static func current(from bundle: Bundle = .main) -> AppVersionInfo {
        from(infoDictionary: bundle.infoDictionary)
    }

    static func from(infoDictionary: [String: Any]?) -> AppVersionInfo {
        let marketing = (infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let build = (infoDictionary?["CFBundleVersion"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let tag = (infoDictionary?["StudyLockReleaseTag"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return AppVersionInfo(
            marketingVersion: (marketing?.isEmpty == false ? marketing! : "0.1.0"),
            buildNumber: (build?.isEmpty == false ? build! : "1"),
            releaseTag: (tag?.isEmpty == false ? tag : nil)
        )
    }
}
