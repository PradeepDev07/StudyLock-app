import Foundation
import os

struct AllowedApplicationEntry: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    var bundleIdentifier: String
    var displayName: String
    var bundlePath: String?
    var isBrowser: Bool

    init(
        id: UUID = UUID(),
        bundleIdentifier: String,
        displayName: String,
        bundlePath: String? = nil,
        isBrowser: Bool? = nil
    ) {
        let trimmedID = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.id = id
        self.bundleIdentifier = trimmedID
        self.displayName = trimmedName
        self.bundlePath = bundlePath
        self.isBrowser = isBrowser ?? Self.isKnownBrowser(bundleIdentifier: trimmedID, displayName: trimmedName)
    }

    var normalizedBundleIdentifier: String {
        bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static let knownBrowserBundleIdentifiers: Set<String> = [
        "com.apple.safari",
        "com.apple.safaritechnologypreview",
        "com.google.chrome",
        "com.google.chrome.canary",
        "org.mozilla.firefox",
        "org.mozilla.firefoxdeveloperedition",
        "company.thebrowser.browser",
        "com.brave.browser",
        "com.microsoft.edgemac",
        "com.operasoftware.opera",
        "com.vivaldi.vivaldi",
        "com.duckduckgo.macos.browser",
        "ai.perplexity.comet",
        "org.chromium.chromium",
        "com.sigmaos.sigmaos",
        "app.zen-browser.zen"
    ]

    static func isKnownBrowser(bundleIdentifier: String, displayName: String = "") -> Bool {
        let normalizedID = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if knownBrowserBundleIdentifiers.contains(normalizedID) {
            return true
        }
        let lowerName = displayName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lowerName.contains("comet") || lowerName.contains("browser")
    }
}

struct AllowedWebsiteEntry: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    var domain: String
    var includeSubdomains: Bool
    var subdomainPolicy: SubdomainMatchingPolicy?
    var displayDomain: String?
    var label: String?

    init(
        id: UUID = UUID(),
        domain: String,
        includeSubdomains: Bool = true,
        subdomainPolicy: SubdomainMatchingPolicy? = nil,
        label: String? = nil
    ) {
        self.id = id
        switch WebsiteNormalization.normalizeAllowlistInput(domain) {
        case let .success(normalized):
            self.domain = normalized.asciiHost
            self.displayDomain = normalized.isInternationalized ? normalized.displayHost : nil
        case .failure:
            self.domain = WebsiteNormalization.normalizedDomainString(from: domain)
            self.displayDomain = nil
        }

        let resolvedPolicy = subdomainPolicy ?? (includeSubdomains ? .includeSubdomains : .exactOnly)
        self.subdomainPolicy = resolvedPolicy
        self.includeSubdomains = (resolvedPolicy == .includeSubdomains)
        self.label = label
    }

    var effectiveSubdomainPolicy: SubdomainMatchingPolicy {
        subdomainPolicy ?? (includeSubdomains ? .includeSubdomains : .exactOnly)
    }

    var formattedDisplayDomain: String {
        if let displayDomain, !displayDomain.isEmpty, displayDomain != domain {
            return "\(displayDomain) (\(domain))"
        }
        return domain
    }

    static func normalizeInputDomain(_ raw: String) -> String {
        WebsiteNormalization.normalizedDomainString(from: raw)
    }

    static func isValidDomain(_ raw: String) -> Bool {
        if case .success = WebsiteNormalization.normalizeAllowlistInput(raw) {
            return true
        }
        return false
    }

    static func validateAndCreate(
        _ raw: String,
        subdomainPolicy: SubdomainMatchingPolicy = .includeSubdomains,
        label: String? = nil
    ) -> Result<AllowedWebsiteEntry, WebsiteValidationError> {
        switch WebsiteNormalization.normalizeAllowlistInput(raw) {
        case let .success(normalized):
            var entry = AllowedWebsiteEntry(
                domain: normalized.asciiHost,
                includeSubdomains: subdomainPolicy == .includeSubdomains,
                subdomainPolicy: subdomainPolicy,
                label: label
            )
            entry.displayDomain = normalized.isInternationalized ? normalized.displayHost : nil
            return .success(entry)
        case let .failure(error):
            return .failure(error)
        }
    }
}

struct SessionConfigurationDraft: Codable, Hashable, Sendable {
    var name: String
    var goal: String
    var durationMinutes: Int
    var hasScheduledStart: Bool
    var scheduledStartAt: Date
    var strictness: StrictnessLevel
    var allowedApplications: [AllowedApplicationEntry]
    var allowedWebsites: [AllowedWebsiteEntry]
    var sourcePresetName: String?
    var environmentID: UUID?
    var restrictionPolicy: RestrictionPolicy?
    var browserSettings: BrowserSettings?

    static let minimumDurationMinutes = 5
    static let maximumDurationMinutes = 720

    init(
        name: String = "Focused Study Session",
        goal: String = "",
        durationMinutes: Int = 60,
        hasScheduledStart: Bool = false,
        scheduledStartAt: Date = Date().addingTimeInterval(300),
        strictness: StrictnessLevel = .standardMultiApp,
        allowedApplications: [AllowedApplicationEntry] = [],
        allowedWebsites: [AllowedWebsiteEntry] = [],
        sourcePresetName: String? = nil,
        environmentID: UUID? = nil,
        restrictionPolicy: RestrictionPolicy? = nil,
        browserSettings: BrowserSettings? = nil
    ) {
        self.name = name
        self.goal = goal
        self.durationMinutes = durationMinutes
        self.hasScheduledStart = hasScheduledStart
        self.scheduledStartAt = scheduledStartAt
        self.strictness = strictness
        self.allowedApplications = allowedApplications
        self.allowedWebsites = allowedWebsites
        self.sourcePresetName = sourcePresetName
        self.environmentID = environmentID
        self.restrictionPolicy = restrictionPolicy
        self.browserSettings = browserSettings
    }

    var effectiveRestrictionPolicy: RestrictionPolicy {
        restrictionPolicy ?? RestrictionPolicy.fromStrictness(strictness)
    }

    var effectiveBrowserSettings: BrowserSettings {
        browserSettings ?? BrowserSettings()
    }

    func validationErrors(now: Date = Date(), bypassDurationRange: Bool = false) -> [String] {
        var errors: [String] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("Session name cannot be empty.")
        }
        if !bypassDurationRange && (durationMinutes < Self.minimumDurationMinutes || durationMinutes > Self.maximumDurationMinutes) {
            errors.append("Duration must be between \(Self.minimumDurationMinutes) and \(Self.maximumDurationMinutes) minutes.")
        }
        if hasScheduledStart && scheduledStartAt <= now {
            errors.append("Scheduled start time must be in the future.")
        }
        return errors
    }
}

/// Development-only shortened session durations strictly separated from production presets.
enum DevelopmentDurationOption: Int, CaseIterable, Identifiable, Sendable {
    case tenSeconds = 10
    case thirtySeconds = 30
    case sixtySeconds = 60

    var id: Int { rawValue }

    var durationSeconds: TimeInterval {
        TimeInterval(rawValue)
    }

    var title: String {
        "\(rawValue)s (Dev)"
    }
}

enum CodableDataHelper {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "CodableDataHelper")

    static func encodeStrict<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        return try encoder.encode(value)
    }

    static func encode<T: Encodable>(_ value: T) -> Data {
        do {
            return try encodeStrict(value)
        } catch {
            logger.error("Failed encoding \(String(describing: T.self), privacy: .public): \(error.localizedDescription, privacy: .public)")
            return Data()
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data, fallback: T) -> T {
        guard !data.isEmpty else { return fallback }
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(type, from: data)
        } catch {
            logger.error("Failed decoding \(String(describing: T.self), privacy: .public): \(error.localizedDescription, privacy: .public)")
            return fallback
        }
    }
}
