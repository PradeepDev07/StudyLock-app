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
        isBrowser: Bool = false
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        self.displayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.bundlePath = bundlePath
        self.isBrowser = isBrowser
    }
}

struct AllowedWebsiteEntry: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    var domain: String
    var includeSubdomains: Bool
    var label: String?

    init(
        id: UUID = UUID(),
        domain: String,
        includeSubdomains: Bool = true,
        label: String? = nil
    ) {
        self.id = id
        self.domain = Self.normalizeInputDomain(domain)
        self.includeSubdomains = includeSubdomains
        self.label = label
    }

    static func normalizeInputDomain(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let schemeRange = trimmed.range(of: "://") {
            trimmed = String(trimmed[schemeRange.upperBound...])
        }
        if let slashIndex = trimmed.firstIndex(of: "/") {
            trimmed = String(trimmed[..<slashIndex])
        }
        if let colonIndex = trimmed.firstIndex(of: ":") {
            trimmed = String(trimmed[..<colonIndex])
        }
        return trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    static func isValidDomain(_ raw: String) -> Bool {
        let normalized = normalizeInputDomain(raw)
        guard !normalized.isEmpty, normalized.contains(".") else { return false }
        let labels = normalized.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        let allowedChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        return labels.allSatisfy { label in
            !label.isEmpty
                && !label.hasPrefix("-")
                && !label.hasSuffix("-")
                && label.unicodeScalars.allSatisfy { allowedChars.contains($0) }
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
        sourcePresetName: String? = nil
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
