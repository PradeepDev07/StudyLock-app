import Foundation

enum BrowserNavigationDecision: Equatable, Sendable {
    case allow
    case allowInCurrentTab(URL)
    case block(reason: WebsiteBlockReason, blockedURLString: String, isMainFrame: Bool)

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

/// Pure, side-effect-free navigation policy evaluator for StudyLock's controlled browser.
enum StudyBrowserNavigationPolicy {
    private static let allowedSchemes: Set<String> = ["http", "https"]
    private static let internalSubframeSchemes: Set<String> = ["about", "blob"]

    /// Parses user input from the browser address bar without permitting unsafe schemes.
    static func parseAddressBarInput(_ rawInput: String) -> BrowserAddressInputResult {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .blocked(reason: .invalidURL, rawInput: rawInput)
        }

        if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            return .blocked(reason: .invalidURL, rawInput: trimmed)
        }

        if let schemeRange = trimmed.range(of: "://") {
            let scheme = String(trimmed[..<schemeRange.lowerBound]).lowercased()
            guard allowedSchemes.contains(scheme) else {
                return .blocked(reason: .unsupportedScheme(scheme), rawInput: trimmed)
            }
            guard let url = URL(string: trimmed) else {
                return .blocked(reason: .invalidURL, rawInput: trimmed)
            }
            return .loadableURL(url)
        }

        // Catch `javascript:...`, `data:...`, `file:...`, `mailto:...` without `://`.
        if let colonIndex = trimmed.firstIndex(of: ":") {
            let beforeColon = String(trimmed[..<colonIndex])
            let afterColon = String(trimmed[trimmed.index(after: colonIndex)...])
            let portPrefix = afterColon.prefix(while: { $0.isNumber })
            let charAfterPort = afterColon.dropFirst(portPrefix.count).first
            let looksLikeHostPort = !beforeColon.isEmpty
                && beforeColon.contains(".")
                && !portPrefix.isEmpty
                && (charAfterPort == nil || charAfterPort == "/" || charAfterPort == "?" || charAfterPort == "#")

            if !looksLikeHostPort {
                return .blocked(reason: .unsupportedScheme(beforeColon.lowercased()), rawInput: trimmed)
            }
        }

        guard let url = URL(string: "https://\(trimmed)") else {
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
        guard let url else {
            return .block(reason: .invalidURL, blockedURLString: "", isMainFrame: isForMainFrame)
        }

        let scheme = url.scheme?.lowercased() ?? ""
        if !isForMainFrame && !isNewWindowRequest && internalSubframeSchemes.contains(scheme) {
            if scheme == "blob" {
                return .allow
            }
            let lowerAbs = url.absoluteString.lowercased()
            if lowerAbs == "about:blank" || lowerAbs == "about:srcdoc" {
                return .allow
            }
        }

        guard allowedSchemes.contains(scheme) else {
            return .block(
                reason: .unsupportedScheme(scheme.isEmpty ? "(missing)" : scheme),
                blockedURLString: url.absoluteString,
                isMainFrame: isForMainFrame
            )
        }

        if !isEnforcingAllowlist {
            if isNewWindowRequest {
                return browserSettings.openPopupsInCurrentTab
                    ? .allowInCurrentTab(url)
                    : .block(reason: .invalidURL, blockedURLString: url.absoluteString, isMainFrame: isForMainFrame)
            }
            return .allow
        }

        let matchDecision = WebsiteAllowlistMatcher.evaluate(url: url, against: allowedWebsites)
        switch matchDecision {
        case .allowed:
            if isNewWindowRequest {
                return browserSettings.openPopupsInCurrentTab
                    ? .allowInCurrentTab(url)
                    : .block(reason: .hostNotAllowlisted(host: url.host ?? url.absoluteString), blockedURLString: url.absoluteString, isMainFrame: isForMainFrame)
            }
            return .allow

        case let .blocked(reason):
            if !isForMainFrame && !browserSettings.blockDisallowedSubframes {
                return .allow
            }
            return .block(reason: reason, blockedURLString: url.absoluteString, isMainFrame: isForMainFrame)
        }
    }
}
