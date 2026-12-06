import Foundation

enum BrowserNavigationDecision: Equatable, Sendable {
    case allow
    case allowInCurrentTab(URL)
    case block(reason: WebsiteBlockReason, urlString: String, isMainFrame: Bool)

    var isAllowed: Bool {
        switch self {
        case .allow, .allowInCurrentTab: true
        case .block: false
        }
    }
}

enum BrowserAddressInputResult: Equatable, Sendable {
    case loadableURL(URL)
    case blocked(reason: WebsiteBlockReason, rawInput: String)
}

enum BrowserNavigationValidator {
    private static let allowedSchemes: Set<String> = ["http", "https"]
    private static let internalSubframeSchemes: Set<String> = ["about", "blob"]

    static func parseAddressBarInput(
        _ rawInput: String,
        searchProvider: BrowserSearchProvider = .google,
        allowSearch: Bool = true
    ) -> BrowserAddressInputResult {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .blocked(reason: .invalidURL, rawInput: rawInput)
        }

        if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            guard allowSearch else {
                return .blocked(reason: .searchDisabled, rawInput: rawInput)
            }
            guard let url = searchProvider.searchURL(for: trimmed) else {
                return .blocked(reason: .invalidURL, rawInput: rawInput)
            }
            return .loadableURL(url)
        }

        if let schemeRange = trimmed.range(of: "://") {
            let scheme = String(trimmed[..<schemeRange.lowerBound]).lowercased()
            guard allowedSchemes.contains(scheme) else {
                return .blocked(reason: .unsupportedScheme(scheme), rawInput: trimmed)
            }
            guard let url = URL(string: trimmed), url.host != nil else {
                return .blocked(reason: .invalidURL, rawInput: trimmed)
            }
            return .loadableURL(url)
        }

        if let colonIndex = trimmed.firstIndex(of: ":") {
            let beforeColon = String(trimmed[..<colonIndex])
            let afterColon = trimmed[trimmed.index(after: colonIndex)...]
            let portPrefix = afterColon.prefix(while: { $0.isNumber })
            let charAfterPort = afterColon.dropFirst(portPrefix.count).first
            let looksLikeHostPort = beforeColon.contains(".")
                && !portPrefix.isEmpty
                && (charAfterPort == nil || charAfterPort == "/" || charAfterPort == "?" || charAfterPort == "#")
            if !looksLikeHostPort {
                return .blocked(reason: .unsupportedScheme(beforeColon.lowercased()), rawInput: trimmed)
            }
        }

        if !trimmed.contains("."),
           !trimmed.contains("/"),
           !trimmed.hasPrefix("["),
           !trimmed.lowercased().hasPrefix("localhost") {
            guard allowSearch else {
                return .blocked(reason: .searchDisabled, rawInput: trimmed)
            }
            guard let url = searchProvider.searchURL(for: trimmed) else {
                return .blocked(reason: .invalidURL, rawInput: trimmed)
            }
            return .loadableURL(url)
        }

        guard let url = URL(string: "https://\(trimmed)"), url.host != nil else {
            return .blocked(reason: .invalidURL, rawInput: trimmed)
        }
        return .loadableURL(url)
    }

    static func evaluate(
        url: URL?,
        isForMainFrame: Bool,
        isNewWindowRequest: Bool = false,
        isEnforcingAllowlist: Bool,
        allowedWebsites: [AllowedWebsiteEntry],
        browserSettings: BrowserSettings
    ) -> BrowserNavigationDecision {
        guard let url,
              let scheme = url.scheme?.lowercased(),
              !scheme.isEmpty else {
            return .block(reason: .invalidURL, urlString: url?.absoluteString ?? "", isMainFrame: isForMainFrame)
        }

        if !isForMainFrame && !isNewWindowRequest && internalSubframeSchemes.contains(scheme) {
            if scheme == "blob" {
                return .allow
            }
            let value = url.absoluteString.lowercased()
            if value == "about:blank" || value == "about:srcdoc" {
                return .allow
            }
        }

        guard allowedSchemes.contains(scheme) else {
            return .block(
                reason: .unsupportedScheme(scheme),
                urlString: url.absoluteString,
                isMainFrame: isForMainFrame
            )
        }
        guard url.host != nil else {
            return .block(reason: .invalidURL, urlString: url.absoluteString, isMainFrame: isForMainFrame)
        }

        if !isEnforcingAllowlist {
            if isNewWindowRequest {
                return browserSettings.openPopupsInCurrentTab
                    ? .allowInCurrentTab(url)
                    : .block(reason: .invalidURL, urlString: url.absoluteString, isMainFrame: isForMainFrame)
            }
            return .allow
        }

        switch WebsiteAllowlistMatcher.evaluate(url: url, against: allowedWebsites) {
        case .allowed:
            if isNewWindowRequest {
                return browserSettings.openPopupsInCurrentTab
                    ? .allowInCurrentTab(url)
                    : .block(
                        reason: .hostNotAllowlisted(host: url.host ?? url.absoluteString),
                        urlString: url.absoluteString,
                        isMainFrame: isForMainFrame
                    )
            }
            return .allow
        case let .blocked(reason):
            if !isForMainFrame && !browserSettings.blockDisallowedSubframes {
                return .allow
            }
            return .block(reason: reason, urlString: url.absoluteString, isMainFrame: isForMainFrame)
        }
    }
}
