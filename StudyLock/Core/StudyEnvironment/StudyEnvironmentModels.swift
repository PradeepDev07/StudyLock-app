import Foundation

enum BrowserSearchProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case google
    case duckDuckGo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .google: "Google"
        case .duckDuckGo: "DuckDuckGo"
        }
    }

    func searchURL(for query: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        switch self {
        case .google:
            components.host = "www.google.com"
            components.path = "/search"
        case .duckDuckGo:
            components.host = "duckduckgo.com"
            components.path = "/"
        }
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        return components.url
    }
}

struct BrowserSettings: Codable, Hashable, Sendable {
    var homepageURLString: String?
    var searchProvider: BrowserSearchProvider?
    var blockDisallowedSubframes: Bool
    var openPopupsInCurrentTab: Bool
    var clearWebsiteDataOnSessionEnd: Bool

    init(
        homepageURLString: String? = nil,
        searchProvider: BrowserSearchProvider? = nil,
        blockDisallowedSubframes: Bool = true,
        openPopupsInCurrentTab: Bool = true,
        clearWebsiteDataOnSessionEnd: Bool = false
    ) {
        let trimmed = homepageURLString?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.homepageURLString = (trimmed?.isEmpty == false) ? trimmed : nil
        self.searchProvider = searchProvider
        self.blockDisallowedSubframes = blockDisallowedSubframes
        self.openPopupsInCurrentTab = openPopupsInCurrentTab
        self.clearWebsiteDataOnSessionEnd = clearWebsiteDataOnSessionEnd
    }

    var effectiveSearchProvider: BrowserSearchProvider {
        searchProvider ?? .google
    }

    var validatedHomepageURL: URL? {
        guard let homepageURLString else { return nil }
        guard let url = URL(string: homepageURLString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }
}

enum StudyEnvironmentValidationError: Error, Equatable, LocalizedError, Sendable {
    case emptyName
    case duplicateName(String)
    case invalidConfiguration([String])
    case notFound(UUID)
    case cannotDeleteLastEnvironment

    var errorDescription: String? {
        switch self {
        case .emptyName:
            "Environment name cannot be empty."
        case let .duplicateName(name):
            "An environment named '\(name)' already exists."
        case let .invalidConfiguration(errors):
            errors.joined(separator: " ")
        case .notFound:
            "The selected study environment could not be found."
        case .cannotDeleteLastEnvironment:
            "At least one study environment must remain configured."
        }
    }
}

/// Complete user-configurable study environment (decoupled from enforcement state).
struct StudyEnvironmentConfiguration: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    var name: String
    var summary: String
    var allowedApplications: [AllowedApplicationEntry]
    var allowedWebsites: [AllowedWebsiteEntry]
    var restrictionPolicy: RestrictionPolicy
    var browserSettings: BrowserSettings
    var isDefault: Bool
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        summary: String = "",
        allowedApplications: [AllowedApplicationEntry] = [],
        allowedWebsites: [AllowedWebsiteEntry] = [],
        restrictionPolicy: RestrictionPolicy = .balancedStudy,
        browserSettings: BrowserSettings = BrowserSettings(),
        isDefault: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.allowedApplications = allowedApplications
        self.allowedWebsites = allowedWebsites
        self.restrictionPolicy = restrictionPolicy
        self.browserSettings = browserSettings
        self.isDefault = isDefault
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    func validationErrors() -> [String] {
        var errors: [String] = []

        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("Environment name cannot be empty.")
        }

        var seenBundleIDs = Set<String>()
        for app in allowedApplications {
            let trimmedID = app.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedID.isEmpty {
                errors.append("Application '\(app.displayName)' is missing a bundle identifier.")
                continue
            }
            let normalizedID = trimmedID.lowercased()
            if !seenBundleIDs.insert(normalizedID).inserted {
                errors.append("Duplicate application entry '\(app.displayName)' (\(trimmedID)).")
            }
        }

        var seenDomains = Set<String>()
        for site in allowedWebsites {
            switch WebsiteNormalization.normalizeAllowlistInput(site.domain) {
            case let .success(normalized):
                if !seenDomains.insert(normalized.asciiHost).inserted {
                    errors.append("Duplicate allowed website '\(normalized.asciiHost)'.")
                }
            case let .failure(error):
                errors.append("Invalid website '\(site.domain)': \(error.localizedDescription)")
            }
        }

        if let rawHomepage = browserSettings.homepageURLString,
           !rawHomepage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let url = browserSettings.validatedHomepageURL else {
                errors.append("Browser homepage must be a valid http:// or https:// URL.")
                return errors
            }
            if !allowedWebsites.isEmpty {
                let decision = WebsiteAllowlistMatcher.evaluate(url: url, against: allowedWebsites)
                if !decision.isAllowed {
                    errors.append("Browser homepage '\(rawHomepage)' must match an allowed website in this environment.")
                }
            }
        }

        return errors
    }

    func toSessionDraft(
        durationMinutes: Int = 60,
        goalOverride: String? = nil
    ) -> SessionConfigurationDraft {
        SessionConfigurationDraft(
            name: name,
            goal: goalOverride ?? summary,
            durationMinutes: durationMinutes,
            hasScheduledStart: false,
            scheduledStartAt: Date().addingTimeInterval(300),
            strictness: restrictionPolicy.mappedStrictness,
            allowedApplications: allowedApplications,
            allowedWebsites: allowedWebsites,
            sourcePresetName: name,
            environmentID: id,
            restrictionPolicy: restrictionPolicy,
            browserSettings: browserSettings
        )
    }
}
