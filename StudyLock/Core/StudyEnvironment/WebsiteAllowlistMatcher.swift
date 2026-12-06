import Foundation

enum SubdomainMatchingPolicy: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case exactOnly
    case exactAndWWW
    case includeSubdomains

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exactOnly: "Exact Host Only"
        case .exactAndWWW: "Exact + www"
        case .includeSubdomains: "Include Subdomains"
        }
    }

    var badgeTitle: String {
        switch self {
        case .exactOnly: "Exact host"
        case .exactAndWWW: "Exact + www"
        case .includeSubdomains: "*.subdomains"
        }
    }

    var systemImage: String {
        switch self {
        case .exactOnly: "equal"
        case .exactAndWWW: "globe"
        case .includeSubdomains: "arrow.triangle.branch"
        }
    }
}

enum WebsiteMatchDecision: Equatable, Sendable {
    case allowed(matchedRuleDomain: String, normalizedHost: String)
    case blocked(reason: WebsiteBlockReason)

    var isAllowed: Bool {
        if case .allowed = self { return true }
        return false
    }
}

enum WebsiteBlockReason: Equatable, Sendable {
    case emptyAllowlist(host: String)
    case hostNotAllowlisted(host: String)
    case unsupportedScheme(String)
    case ipAddressBlocked(String)
    case invalidURL
    case searchDisabled

    var userMessage: String {
        switch self {
        case let .emptyAllowlist(host):
            "'\(host)' was blocked because this study environment has no allowed websites configured."
        case let .hostNotAllowlisted(host):
            "'\(host)' is not part of the current study environment's allowed websites."
        case let .unsupportedScheme(scheme):
            "URL scheme '\(scheme)' is blocked. Only HTTP and HTTPS websites are permitted."
        case let .ipAddressBlocked(ip):
            "Direct IP address navigation (\(ip)) is blocked in StudyLock."
        case .invalidURL:
            "The requested URL could not be validated."
        case .searchDisabled:
            "Web search is disabled while a study session is locked. Enter an address from the allowed websites instead."
        }
    }
}

/// Evaluates whether a URL or host is permitted by a list of `AllowedWebsiteEntry` rules
/// using strict DNS label-boundary matching (never substring matching).
enum WebsiteAllowlistMatcher {
    static func evaluate(url: URL, against rules: [AllowedWebsiteEntry]) -> WebsiteMatchDecision {
        switch WebsiteNormalization.extractNavigationHost(from: url) {
        case let .success(hostKind):
            switch hostKind {
            case let .domain(asciiHost, _):
                return evaluate(normalizedHost: asciiHost, against: rules)
            case let .ipv4(ip), let .ipv6(ip):
                return .blocked(reason: .ipAddressBlocked(ip))
            }
        case let .failure(validationError):
            switch validationError {
            case let .unsupportedScheme(scheme):
                return .blocked(reason: .unsupportedScheme(scheme))
            case let .ipAddressNotAllowed(ip):
                return .blocked(reason: .ipAddressBlocked(ip))
            case .emptyInput, .invalidURLFormat, .invalidHostname, .duplicateDomain:
                return .blocked(reason: .invalidURL)
            }
        }
    }

    static func evaluate(normalizedHost: String, against rules: [AllowedWebsiteEntry]) -> WebsiteMatchDecision {
        let host = normalizedHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !host.isEmpty else {
            return .blocked(reason: .invalidURL)
        }
        guard !rules.isEmpty else {
            return .blocked(reason: .emptyAllowlist(host: host))
        }

        for rule in rules {
            if matches(host: host, rule: rule) {
                return .allowed(matchedRuleDomain: rule.domain, normalizedHost: host)
            }
        }

        return .blocked(reason: .hostNotAllowlisted(host: host))
    }

    static func matches(host: String, rule: AllowedWebsiteEntry) -> Bool {
        let candidate = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let ruleDomain = rule.domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !candidate.isEmpty, !ruleDomain.isEmpty else { return false }

        switch rule.effectiveSubdomainPolicy {
        case .exactOnly:
            return candidate == ruleDomain

        case .exactAndWWW:
            if candidate == ruleDomain {
                return true
            }
            if !ruleDomain.hasPrefix("www.") && candidate == "www.\(ruleDomain)" {
                return true
            }
            return false

        case .includeSubdomains:
            if candidate == ruleDomain {
                return true
            }
            // Enforce strict dot-label boundary so `evilgithub.com` never matches `github.com`.
            return candidate.hasSuffix(".\(ruleDomain)")
        }
    }
}
