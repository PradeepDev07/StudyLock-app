import Foundation

struct ActiveSessionSnapshot: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 3

    let schemaVersion: Int
    let sessionID: UUID
    let sessionGeneration: Int
    let name: String
    let goal: String
    let durationSeconds: TimeInterval
    let strictness: StrictnessLevel
    let state: SessionState
    let startedAt: Date
    let plannedEndAt: Date
    var lastPersistedAt: Date
    let startedContinuousSeconds: TimeInterval?
    let bootSessionID: String?
    let environmentSnapshot: EnvironmentSnapshot?
    let integrityManifest: SessionIntegrityManifest?
    let integrityTag: String?

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        sessionID: UUID,
        sessionGeneration: Int = 1,
        name: String,
        goal: String = "",
        durationSeconds: TimeInterval,
        strictness: StrictnessLevel,
        state: SessionState,
        startedAt: Date,
        plannedEndAt: Date,
        lastPersistedAt: Date,
        startedContinuousSeconds: TimeInterval? = nil,
        bootSessionID: String? = nil,
        environmentSnapshot: EnvironmentSnapshot? = nil,
        integrityManifest: SessionIntegrityManifest? = nil,
        integrityTag: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.sessionID = sessionID
        self.sessionGeneration = sessionGeneration
        self.name = name
        self.goal = goal
        self.durationSeconds = durationSeconds
        self.strictness = strictness
        self.state = state
        self.startedAt = startedAt
        self.plannedEndAt = plannedEndAt
        self.lastPersistedAt = lastPersistedAt
        self.startedContinuousSeconds = startedContinuousSeconds
        self.bootSessionID = bootSessionID
        self.environmentSnapshot = environmentSnapshot
        self.integrityManifest = integrityManifest
        self.integrityTag = integrityTag
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        self.sessionID = try container.decode(UUID.self, forKey: .sessionID)
        self.sessionGeneration = try container.decodeIfPresent(Int.self, forKey: .sessionGeneration) ?? 1
        self.name = try container.decode(String.self, forKey: .name)
        self.goal = try container.decodeIfPresent(String.self, forKey: .goal) ?? ""
        self.durationSeconds = try container.decode(TimeInterval.self, forKey: .durationSeconds)
        self.strictness = try container.decode(StrictnessLevel.self, forKey: .strictness)
        self.state = try container.decode(SessionState.self, forKey: .state)
        self.startedAt = try container.decode(Date.self, forKey: .startedAt)
        self.plannedEndAt = try container.decode(Date.self, forKey: .plannedEndAt)
        self.lastPersistedAt = try container.decode(Date.self, forKey: .lastPersistedAt)
        self.startedContinuousSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .startedContinuousSeconds)
        self.bootSessionID = try container.decodeIfPresent(String.self, forKey: .bootSessionID)
        self.environmentSnapshot = try container.decodeIfPresent(EnvironmentSnapshot.self, forKey: .environmentSnapshot)
        self.integrityManifest = try container.decodeIfPresent(SessionIntegrityManifest.self, forKey: .integrityManifest)
        self.integrityTag = try container.decodeIfPresent(String.self, forKey: .integrityTag)
    }
}

enum SnapshotLoadResult: Equatable, Sendable {
    case none
    case validActive(ActiveSessionSnapshot)
    case expired(ActiveSessionSnapshot)
    case integrityFailed(ActiveSessionSnapshot, reason: String)
    case invalid(reason: String)
}

protocol ActiveSessionSnapshotStoring: Sendable {
    func save(_ snapshot: ActiveSessionSnapshot) throws
    func loadAndValidate(at now: Date, clock: ClockSource) -> SnapshotLoadResult
    func clear() throws
}

/// Atomic JSON snapshot store with versioned schema migration (v1–v3) and HMAC integrity verification.
struct ActiveSessionSnapshotStore: ActiveSessionSnapshotStoring {
    static let defaultFileName = "active_session.json"

    private let fileURLProvider: @Sendable () throws -> URL
    private let integrityService: SessionIntegrityService?

    init(fileURL: URL? = nil, integrityService: SessionIntegrityService? = nil) {
        self.integrityService = integrityService
        if let fileURL {
            self.fileURLProvider = { fileURL }
        } else {
            self.fileURLProvider = {
                try Self.resolveDefaultFileURL()
            }
        }
    }

    static func resolveDefaultFileURL() throws -> URL {
        let appSupport = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = appSupport.appendingPathComponent(PersistenceContainer.appSupportFolderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory.appendingPathComponent(defaultFileName, isDirectory: false)
    }

    func save(_ snapshot: ActiveSessionSnapshot) throws {
        let url = try fileURLProvider()
        let parent = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }

        let toPersist: ActiveSessionSnapshot
        if let integrityService, snapshot.integrityTag == nil {
            let policy = snapshot.environmentSnapshot?.restrictionPolicy ?? RestrictionPolicy.fromStrictness(snapshot.strictness)
            let manifest = snapshot.integrityManifest ?? SessionIntegrityManifest(
                sessionID: snapshot.sessionID,
                sessionGeneration: snapshot.sessionGeneration,
                startedAt: snapshot.startedAt,
                plannedEndAt: snapshot.plannedEndAt,
                durationSeconds: snapshot.durationSeconds,
                environmentSnapshotID: snapshot.environmentSnapshot?.snapshotID,
                restrictionPolicy: policy,
                sessionState: snapshot.state
            )
            let tag = try integrityService.signCodable(manifest)
            toPersist = ActiveSessionSnapshot(
                schemaVersion: ActiveSessionSnapshot.currentSchemaVersion,
                sessionID: snapshot.sessionID,
                sessionGeneration: snapshot.sessionGeneration,
                name: snapshot.name,
                goal: snapshot.goal,
                durationSeconds: snapshot.durationSeconds,
                strictness: snapshot.strictness,
                state: snapshot.state,
                startedAt: snapshot.startedAt,
                plannedEndAt: snapshot.plannedEndAt,
                lastPersistedAt: snapshot.lastPersistedAt,
                startedContinuousSeconds: snapshot.startedContinuousSeconds,
                bootSessionID: snapshot.bootSessionID,
                environmentSnapshot: snapshot.environmentSnapshot,
                integrityManifest: manifest,
                integrityTag: tag
            )
        } else {
            toPersist = snapshot
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(toPersist)
        try data.write(to: url, options: [.atomic])
    }

    func loadAndValidate(at now: Date, clock: ClockSource) -> SnapshotLoadResult {
        let url: URL
        do {
            url = try fileURLProvider()
        } catch {
            return .invalid(reason: "Unable to resolve snapshot path: \(error.localizedDescription)")
        }

        guard FileManager.default.fileExists(atPath: url.path) else {
            return .none
        }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return .invalid(reason: "Failed to read active session snapshot: \(error.localizedDescription)")
        }

        guard !data.isEmpty else {
            return .invalid(reason: "Active session snapshot file is empty.")
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let snapshot: ActiveSessionSnapshot
        do {
            snapshot = try decoder.decode(ActiveSessionSnapshot.self, from: data)
        } catch {
            return .invalid(reason: "Corrupted active session snapshot JSON.")
        }

        guard (1...ActiveSessionSnapshot.currentSchemaVersion).contains(snapshot.schemaVersion) else {
            return .invalid(reason: "Unsupported snapshot schema version \(snapshot.schemaVersion).")
        }

        if let envSnapshot = snapshot.environmentSnapshot {
            do {
                try envSnapshot.validate()
            } catch {
                return .invalid(reason: error.localizedDescription)
            }
        }

        guard !snapshot.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .invalid(reason: "Snapshot is missing a session name.")
        }

        guard snapshot.durationSeconds.isFinite, snapshot.durationSeconds > 0 else {
            return .invalid(reason: "Snapshot duration must be positive.")
        }

        guard snapshot.plannedEndAt > snapshot.startedAt else {
            return .invalid(reason: "Snapshot planned end time precedes start time.")
        }

        guard snapshot.state == .activeLocked || snapshot.state == .guardianAuth || snapshot.state == .starting else {
            return .invalid(reason: "Snapshot has non-active state '\(snapshot.state.rawValue)'.")
        }

        // Verify integrity manifest when an integrity service is configured.
        if let integrityService {
            if snapshot.schemaVersion >= 3 {
                guard let manifest = snapshot.integrityManifest else {
                    return .integrityFailed(snapshot, reason: "Snapshot v\(snapshot.schemaVersion) is missing its integrity manifest.")
                }
                guard manifest.sessionID == snapshot.sessionID,
                      abs(manifest.durationSeconds - snapshot.durationSeconds) <= 0.5,
                      manifest.sessionGeneration == snapshot.sessionGeneration else {
                    return .integrityFailed(snapshot, reason: "Snapshot fields do not match signed integrity manifest.")
                }
                let result = integrityService.verifyCodable(manifest, mac: snapshot.integrityTag)
                if !result.isVerified {
                    return .integrityFailed(snapshot, reason: result.failureReason ?? "Snapshot HMAC verification failed.")
                }
            } else if let manifest = snapshot.integrityManifest {
                let result = integrityService.verifyCodable(manifest, mac: snapshot.integrityTag)
                if !result.isVerified {
                    return .integrityFailed(snapshot, reason: result.failureReason ?? "Snapshot HMAC verification failed.")
                }
            }
        }

        let evaluation = SessionTimingCalculator.evaluate(
            startedAt: snapshot.startedAt,
            plannedEndAt: snapshot.plannedEndAt,
            durationSeconds: snapshot.durationSeconds,
            startedContinuousSeconds: snapshot.startedContinuousSeconds,
            startedBootSessionID: snapshot.bootSessionID,
            now: now,
            nowContinuousSeconds: clock.continuousUptimeSeconds,
            nowBootSessionID: clock.bootSessionID
        )

        if evaluation.isExpired {
            return .expired(snapshot)
        }
        return .validActive(snapshot)
    }

    func clear() throws {
        let url = try fileURLProvider()
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
