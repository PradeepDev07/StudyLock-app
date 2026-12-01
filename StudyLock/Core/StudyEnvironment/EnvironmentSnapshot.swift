import Foundation

enum EnvironmentSnapshotError: Error, Equatable, LocalizedError, Sendable {
    case emptyEnvironmentName
    case unsupportedSchemaVersion(Int)
    case corruptedData(String)

    var errorDescription: String? {
        switch self {
        case .emptyEnvironmentName:
            "Environment snapshot is missing an environment name."
        case let .unsupportedSchemaVersion(version):
            "Environment snapshot schema version \(version) is not supported."
        case let .corruptedData(detail):
            "Environment snapshot is corrupted: \(detail)"
        }
    }
}

/// Immutable, versioned capture of a study environment taken at the moment a session begins.
struct EnvironmentSnapshot: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let snapshotID: UUID
    let environmentID: UUID?
    let environmentName: String
    let environmentSummary: String
    let allowedApplications: [AllowedApplicationEntry]
    let allowedWebsites: [AllowedWebsiteEntry]
    let restrictionPolicy: RestrictionPolicy
    let browserSettings: BrowserSettings
    let capabilitiesAtCapture: [RestrictionCapabilityDescriptor]
    let capturedAt: Date

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        snapshotID: UUID = UUID(),
        environmentID: UUID? = nil,
        environmentName: String,
        environmentSummary: String = "",
        allowedApplications: [AllowedApplicationEntry],
        allowedWebsites: [AllowedWebsiteEntry],
        restrictionPolicy: RestrictionPolicy,
        browserSettings: BrowserSettings,
        capabilitiesAtCapture: [RestrictionCapabilityDescriptor],
        capturedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.snapshotID = snapshotID
        self.environmentID = environmentID
        self.environmentName = environmentName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.environmentSummary = environmentSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        self.allowedApplications = allowedApplications
        self.allowedWebsites = allowedWebsites
        self.restrictionPolicy = restrictionPolicy
        self.browserSettings = browserSettings
        self.capabilitiesAtCapture = capabilitiesAtCapture
        self.capturedAt = Date(timeIntervalSince1970: floor(capturedAt.timeIntervalSince1970))
    }

    static func capture(
        from environment: StudyEnvironmentConfiguration,
        capabilities: [RestrictionCapabilityDescriptor],
        at date: Date = Date()
    ) -> EnvironmentSnapshot {
        EnvironmentSnapshot(
            environmentID: environment.id,
            environmentName: environment.name,
            environmentSummary: environment.summary,
            allowedApplications: environment.allowedApplications,
            allowedWebsites: environment.allowedWebsites,
            restrictionPolicy: environment.restrictionPolicy,
            browserSettings: environment.browserSettings,
            capabilitiesAtCapture: capabilities,
            capturedAt: date
        )
    }

    static func capture(
        from draft: SessionConfigurationDraft,
        capabilities: [RestrictionCapabilityDescriptor],
        at date: Date = Date()
    ) -> EnvironmentSnapshot {
        EnvironmentSnapshot(
            environmentID: draft.environmentID,
            environmentName: draft.sourcePresetName ?? draft.name,
            environmentSummary: draft.goal,
            allowedApplications: draft.allowedApplications,
            allowedWebsites: draft.allowedWebsites,
            restrictionPolicy: draft.effectiveRestrictionPolicy,
            browserSettings: draft.effectiveBrowserSettings,
            capabilitiesAtCapture: capabilities,
            capturedAt: date
        )
    }

    func validate() throws {
        guard schemaVersion <= Self.currentSchemaVersion, schemaVersion >= 1 else {
            throw EnvironmentSnapshotError.unsupportedSchemaVersion(schemaVersion)
        }
        guard !environmentName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw EnvironmentSnapshotError.emptyEnvironmentName
        }
    }

    func encodeJSON() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    static func decodeJSON(_ data: Data) throws -> EnvironmentSnapshot {
        guard !data.isEmpty else {
            throw EnvironmentSnapshotError.corruptedData("Snapshot payload is empty.")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded: EnvironmentSnapshot
        do {
            decoded = try decoder.decode(EnvironmentSnapshot.self, from: data)
        } catch {
            throw EnvironmentSnapshotError.corruptedData(error.localizedDescription)
        }
        try decoded.validate()
        return decoded
    }
}
