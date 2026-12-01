import Darwin
import Foundation

enum WebsiteValidationError: Error, Equatable, LocalizedError, Sendable {
    case emptyInput
    case invalidURLFormat
    case unsupportedScheme(String)
    case ipAddressNotAllowed(String)
    case invalidHostname(String)
    case duplicateDomain(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            "Enter a website domain or URL."
        case .invalidURLFormat:
            "Enter a valid website URL or domain name."
        case let .unsupportedScheme(scheme):
            "The '\(scheme)' URL scheme is not allowed. Use http:// or https://."
        case let .ipAddressNotAllowed(host):
            "IP addresses (\(host)) are not allowed in website allowlists. Enter a domain name instead."
        case let .invalidHostname(detail):
            detail
        case let .duplicateDomain(domain):
            "'\(domain)' is already in the allowed websites list."
        }
    }
}

enum WebsiteHostKind: Equatable, Sendable {
    case domain(asciiHost: String, displayHost: String)
    case ipv4(String)
    case ipv6(String)
}

struct NormalizedWebsiteResult: Equatable, Sendable {
    let asciiHost: String
    let displayHost: String
    let isInternationalized: Bool
}

/// Strict URL/domain parser and Punycode/IDN normalizer for StudyLock allowlists and browser navigation.
enum WebsiteNormalization {
    private static let allowedSchemes: Set<String> = ["http", "https"]
    private static let asciiLabelCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")

    /// Parses and validates user input (bare domain, URL with or without scheme, IDN, etc.) into a normalized domain.
    static func normalizeAllowlistInput(_ rawInput: String) -> Result<NormalizedWebsiteResult, WebsiteValidationError> {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.emptyInput)
        }

        // Reject whitespace or control characters anywhere inside the input.
        if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) != nil ||
            trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return .failure(.invalidHostname("Domain names cannot contain spaces or control characters."))
        }

        let candidateURLString: String
        if let schemeRange = trimmed.range(of: "://") {
            let scheme = String(trimmed[..<schemeRange.lowerBound]).lowercased()
            guard allowedSchemes.contains(scheme) else {
                return .failure(.unsupportedScheme(scheme))
            }
            candidateURLString = trimmed
        } else if trimmed.contains(":") && !trimmed.hasPrefix("[") {
            // Distinguish `host:port` (or `host:port/path`) from non-HTTP schemes like `javascript:alert(1)` or `mailto:a@b`.
            let prefixBeforeColon = String(trimmed[..<trimmed.firstIndex(of: ":")!])
            let afterColon = String(trimmed[trimmed.index(after: trimmed.firstIndex(of: ":")!)...])
            let portPrefix = afterColon.prefix(while: { $0.isNumber })
            let charAfterPort = afterColon.dropFirst(portPrefix.count).first
            let looksLikeHostPort = !prefixBeforeColon.isEmpty
                && prefixBeforeColon.contains(".")
                && !portPrefix.isEmpty
                && (charAfterPort == nil || charAfterPort == "/" || charAfterPort == "?" || charAfterPort == "#")

            if !looksLikeHostPort {
                return .failure(.unsupportedScheme(prefixBeforeColon.lowercased()))
            }
            candidateURLString = "https://\(trimmed)"
        } else {
            candidateURLString = "https://\(trimmed)"
        }

        guard let components = URLComponents(string: candidateURLString) else {
            return .failure(.invalidURLFormat)
        }

        guard let rawHost = components.host, !rawHost.isEmpty else {
            return .failure(.invalidURLFormat)
        }

        let encodedHost = components.encodedHost ?? rawHost
        return validateHostComponents(rawHost: rawHost, encodedHost: encodedHost)
    }

    /// Extracts and classifies the host of a concrete URL during browser navigation.
    static func extractNavigationHost(from url: URL) -> Result<WebsiteHostKind, WebsiteValidationError> {
        guard let scheme = url.scheme?.lowercased(), !scheme.isEmpty else {
            return .failure(.invalidURLFormat)
        }
        guard allowedSchemes.contains(scheme) else {
            return .failure(.unsupportedScheme(scheme))
        }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawHost = components.host,
              !rawHost.isEmpty else {
            return .failure(.invalidURLFormat)
        }

        let cleanedRaw = cleanTrailingDot(rawHost.lowercased())
        let cleanedEncoded = cleanTrailingDot((components.encodedHost ?? rawHost).lowercased())

        if isIPv4Address(cleanedEncoded) {
            return .success(.ipv4(cleanedEncoded))
        }
        if isIPv6Address(cleanedEncoded) || isIPv6Address(cleanedRaw) {
            return .success(.ipv6(cleanedEncoded))
        }

        switch validateDomainLabels(asciiHost: cleanedEncoded, displayHost: cleanedRaw) {
        case let .success(normalized):
            return .success(.domain(asciiHost: normalized.asciiHost, displayHost: normalized.displayHost))
        case let .failure(error):
            return .failure(error)
        }
    }

    /// Convenience helper returning normalized ASCII domain string or empty string when invalid/unparseable.
    static func normalizedDomainString(from rawInput: String) -> String {
        switch normalizeAllowlistInput(rawInput) {
        case let .success(result):
            return result.asciiHost
        case .failure:
            // Fallback normalization for legacy display callers when validation is checked separately.
            var trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let schemeRange = trimmed.range(of: "://") {
                trimmed = String(trimmed[schemeRange.upperBound...])
            }
            if let atIndex = trimmed.lastIndex(of: "@") {
                let beforeSlash = trimmed[..<atIndex]
                if !beforeSlash.contains("/") && !beforeSlash.contains("?") && !beforeSlash.contains("#") {
                    trimmed = String(trimmed[trimmed.index(after: atIndex)...])
                }
            }
            if let cutIndex = trimmed.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
                trimmed = String(trimmed[..<cutIndex])
            }
            if let colonIndex = trimmed.firstIndex(of: ":") {
                trimmed = String(trimmed[..<colonIndex])
            }
            return cleanTrailingDot(trimmed)
        }
    }

    private static func validateHostComponents(
        rawHost: String,
        encodedHost: String
    ) -> Result<NormalizedWebsiteResult, WebsiteValidationError> {
        let cleanedRaw = cleanTrailingDot(rawHost.lowercased())
        let cleanedEncoded = cleanTrailingDot(encodedHost.lowercased())

        if isIPv4Address(cleanedEncoded) {
            return .failure(.ipAddressNotAllowed(cleanedEncoded))
        }
        if isIPv6Address(cleanedEncoded) || isIPv6Address(cleanedRaw) {
            return .failure(.ipAddressNotAllowed(cleanedRaw))
        }

        return validateDomainLabels(asciiHost: cleanedEncoded, displayHost: cleanedRaw)
    }

    private static func validateDomainLabels(
        asciiHost: String,
        displayHost: String
    ) -> Result<NormalizedWebsiteResult, WebsiteValidationError> {
        guard !asciiHost.isEmpty else {
            return .failure(.invalidHostname("Domain name cannot be empty."))
        }
        guard asciiHost.utf8.count <= 253 else {
            return .failure(.invalidHostname("Domain name exceeds the 253-character limit."))
        }
        guard asciiHost.contains(".") else {
            return .failure(.invalidHostname("Enter a full domain name including a top-level domain (e.g., github.com)."))
        }

        let labels = asciiHost.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else {
            return .failure(.invalidHostname("Domain name must contain at least two labels."))
        }

        for label in labels {
            guard !label.isEmpty else {
                return .failure(.invalidHostname("Domain name cannot contain empty labels ('..')."))
            }
            guard label.count <= 63 else {
                return .failure(.invalidHostname("Each domain label must be 63 characters or fewer."))
            }
            guard !label.hasPrefix("-"), !label.hasSuffix("-") else {
                return .failure(.invalidHostname("Domain labels cannot start or end with a hyphen."))
            }
            guard label.unicodeScalars.allSatisfy({ asciiLabelCharacters.contains($0) }) else {
                return .failure(.invalidHostname("Domain contains unsupported characters."))
            }
        }

        if let tld = labels.last {
            // Reject all-numeric TLDs (catches malformed IPv4-like strings such as 999.999.999.999).
            if tld.allSatisfy(\.isNumber) {
                return .failure(.invalidHostname("Top-level domain cannot be purely numeric."))
            }
            if tld.count < 2 {
                return .failure(.invalidHostname("Top-level domain must be at least 2 characters."))
            }
        }

        return .success(
            NormalizedWebsiteResult(
                asciiHost: asciiHost,
                displayHost: displayHost,
                isInternationalized: asciiHost != displayHost
            )
        )
    }

    private static func cleanTrailingDot(_ value: String) -> String {
        var result = value
        while result.hasSuffix(".") {
            result.removeLast()
        }
        return result
    }

    static func isIPv4Address(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard !part.isEmpty, part.count <= 3, part.allSatisfy(\.isNumber) else { return false }
            guard let num = Int(part), (0...255).contains(num) else { return false }
            return true
        }
    }

    static func isIPv6Address(_ host: String) -> Bool {
        var stripped = host
        if stripped.hasPrefix("[") && stripped.hasSuffix("]") {
            stripped = String(stripped.dropFirst().dropLast())
        }
        guard stripped.contains(":") else { return false }
        var addr = in6_addr()
        return stripped.withCString { inet_pton(AF_INET6, $0, &addr) == 1 }
    }
}
