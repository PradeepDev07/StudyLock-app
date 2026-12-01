import Foundation

struct PersistedRestrictionState: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let sessionID: UUID
    let environmentSnapshotID: UUID
    let state: RestrictionLifecycleState
    let activeProviderIDs: [String]
    let policy: RestrictionPolicy
    let updatedAt: Date

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        sessionID: UUID,
        environmentSnapshotID: UUID,
        state: RestrictionLifecycleState,
        activeProviderIDs: [String],
        policy: RestrictionPolicy,
        updatedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.sessionID = sessionID
        self.environmentSnapshotID = environmentSnapshotID
        self.state = state
        self.activeProviderIDs = activeProviderIDs
        self.policy = policy
        self.updatedAt = updatedAt
    }
}

enum RestrictionRecoveryLoadResult: Equatable, Sendable {
    case none
    case loaded(PersistedRestrictionState)
    case corrupted(reason: String)
}

protocol RestrictionRecoveryStoring: Sendable {
    func save(_ state: PersistedRestrictionState) throws
    func load() -> RestrictionRecoveryLoadResult
    func clear() throws
}

/// Atomic JSON store persisting active restriction state for crash/restart reconciliation.
struct RestrictionRecoveryStore: RestrictionRecoveryStoring {
    static let defaultFileName = "restriction_state.json"
    private let fileURLProvider: @Sendable () throws -> URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURLProvider = { fileURL }
        } else {
            self.fileURLProvider = {
                let dir = try PersistenceContainer.resolveApplicationSupportDirectory()
                return dir.appendingPathComponent(Self.defaultFileName, isDirectory: false)
            }
        }
    }

    func save(_ state: PersistedRestrictionState) throws {
        let url = try fileURLProvider()
        let parent = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        try data.write(to: url, options: [.atomic])
    }

    func load() -> RestrictionRecoveryLoadResult {
        let url: URL
        do {
            url = try fileURLProvider()
        } catch {
            return .corrupted(reason: "Unable to resolve restriction state path: \(error.localizedDescription)")
        }

        guard FileManager.default.fileExists(atPath: url.path) else {
            return .none
        }

        do {
            let data = try Data(contentsOf: url)
            guard !data.isEmpty else {
                return .corrupted(reason: "Restriction state file is empty.")
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode(PersistedRestrictionState.self, from: data)
            guard decoded.schemaVersion == PersistedRestrictionState.currentSchemaVersion else {
                return .corrupted(reason: "Unsupported restriction state schema version \(decoded.schemaVersion).")
            }
            return .loaded(decoded)
        } catch {
            return .corrupted(reason: "Corrupted restriction state JSON: \(error.localizedDescription)")
        }
    }

    func clear() throws {
        let url = try fileURLProvider()
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
