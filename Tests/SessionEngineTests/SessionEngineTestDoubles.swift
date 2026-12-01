import Foundation
import SwiftData
@testable import StudyLock

final class MockClockSource: ClockSource, @unchecked Sendable {
    private let lock = NSLock()
    private var _now: Date
    private var _continuousUptimeSeconds: TimeInterval?
    private var _bootSessionID: String?

    init(
        now: Date = Date(timeIntervalSince1970: 1_700_000_000),
        continuousUptimeSeconds: TimeInterval? = 10_000,
        bootSessionID: String? = "BOOT-UUID-1"
    ) {
        self._now = now
        self._continuousUptimeSeconds = continuousUptimeSeconds
        self._bootSessionID = bootSessionID
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return _now
    }

    var continuousUptimeSeconds: TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        return _continuousUptimeSeconds
    }

    var bootSessionID: String? {
        lock.lock()
        defer { lock.unlock() }
        return _bootSessionID
    }

    func advance(seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        _now = _now.addingTimeInterval(seconds)
        if let uptime = _continuousUptimeSeconds {
            _continuousUptimeSeconds = uptime + seconds
        }
    }

    func setWallClockOnly(_ newNow: Date) {
        lock.lock()
        defer { lock.unlock() }
        _now = newNow
    }

    func simulateSleepAndWake(sleepSeconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        _now = _now.addingTimeInterval(sleepSeconds)
        if let uptime = _continuousUptimeSeconds {
            _continuousUptimeSeconds = uptime + sleepSeconds
        }
    }

    func simulateReboot(newWallClock: Date, newUptimeSeconds: TimeInterval, newBootSessionID: String) {
        lock.lock()
        defer { lock.unlock() }
        _now = newWallClock
        _continuousUptimeSeconds = newUptimeSeconds
        _bootSessionID = newBootSessionID
    }
}

struct MockPersistenceFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class ConfigurablePersistenceService: SessionPersistenceProviding {
    private let backing: SwiftDataSessionPersistenceService
    var shouldFailSave = false
    var shouldFailFetchActive = false
    private(set) var saveCallCount = 0

    init(modelContext: ModelContext) {
        self.backing = SwiftDataSessionPersistenceService(modelContext: modelContext)
    }

    func fetchSession(id: UUID) throws -> StudySessionRecord? {
        try backing.fetchSession(id: id)
    }

    func fetchActiveSessions() throws -> [StudySessionRecord] {
        if shouldFailFetchActive {
            throw MockPersistenceFailure(message: "Simulated fetchActiveSessions failure")
        }
        return try backing.fetchActiveSessions()
    }

    func fetchAllSessions() throws -> [StudySessionRecord] {
        try backing.fetchAllSessions()
    }

    func insert(_ session: StudySessionRecord) throws {
        try backing.insert(session)
    }

    func delete(_ session: StudySessionRecord) throws {
        try backing.delete(session)
    }

    func save() throws {
        saveCallCount += 1
        if shouldFailSave {
            throw MockPersistenceFailure(message: "Simulated save failure")
        }
        try backing.save()
    }
}

final class ConfigurableSnapshotStore: ActiveSessionSnapshotStoring, @unchecked Sendable {
    private let lock = NSLock()
    private let backing: ActiveSessionSnapshotStore
    private var _shouldFailSave = false
    private var _shouldFailClear = false

    init(fileURL: URL) {
        self.backing = ActiveSessionSnapshotStore(fileURL: fileURL)
    }

    var shouldFailSave: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _shouldFailSave
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _shouldFailSave = newValue
        }
    }

    var shouldFailClear: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _shouldFailClear
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _shouldFailClear = newValue
        }
    }

    func save(_ snapshot: ActiveSessionSnapshot) throws {
        if shouldFailSave {
            throw MockPersistenceFailure(message: "Simulated snapshot write failure")
        }
        try backing.save(snapshot)
    }

    func loadAndValidate(at now: Date, clock: ClockSource) -> SnapshotLoadResult {
        backing.loadAndValidate(at: now, clock: clock)
    }

    func clear() throws {
        if shouldFailClear {
            throw MockPersistenceFailure(message: "Simulated snapshot clear failure")
        }
        try backing.clear()
    }
}
