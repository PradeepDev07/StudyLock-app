import Foundation
import SwiftData

@MainActor
protocol SessionPersistenceProviding {
    func fetchSession(id: UUID) throws -> StudySessionRecord?
    func fetchActiveSessions() throws -> [StudySessionRecord]
    func fetchAllSessions() throws -> [StudySessionRecord]
    func insert(_ session: StudySessionRecord) throws
    func delete(_ session: StudySessionRecord) throws
    func save() throws
}

@MainActor
final class SwiftDataSessionPersistenceService: SessionPersistenceProviding {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func fetchSession(id: UUID) throws -> StudySessionRecord? {
        let descriptor = FetchDescriptor<StudySessionRecord>(
            predicate: #Predicate { $0.sessionID == id }
        )
        return try modelContext.fetch(descriptor).first
    }

    func fetchActiveSessions() throws -> [StudySessionRecord] {
        let all = try fetchAllSessions()
        return all.filter { $0.state.isLocked && $0.endedAt == nil }
    }

    func fetchAllSessions() throws -> [StudySessionRecord] {
        let descriptor = FetchDescriptor<StudySessionRecord>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        return try modelContext.fetch(descriptor)
    }

    func insert(_ session: StudySessionRecord) throws {
        modelContext.insert(session)
    }

    func delete(_ session: StudySessionRecord) throws {
        modelContext.delete(session)
    }

    func save() throws {
        try modelContext.save()
    }
}
