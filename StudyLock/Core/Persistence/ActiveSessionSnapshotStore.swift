import Foundation

struct ActiveSessionSnapshot: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 2

    let schemaVersion: Int
    let sessionID: UUID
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

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        sessionID: UUID,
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
        environmentSnapshot: EnvironmentSnapshot? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.sessionID = sessionID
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
    }
}

enum SnapshotLoadResult: Equatable, Sendable {
    case none
    case validActive(ActiveSessionSnapshot)
    case expired(ActiveSessionSnapshot)
    case invalid(reason: String)
}

protocol ActiveSessionSnapshotStoring: Sendable {
    func save(_ snapshot: ActiveSessionSnapshot) throws
    func loadAndValidate(at now: Date, clock: ClockSource) -> SnapshotLoadResult
    func clear() throws
}

/// Atomic JSON snapshot store used to recover active sessions across crashes, restarts, and sleep.
struct ActiveSessionSnapshotStore: ActiveSessionSnapshotStoring {
    static let defaultFileName = "active_session.json"

    private let fileURLProvider: @Sendable () throws -> URL

    init(fileURL: URL? = nil) {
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

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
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
