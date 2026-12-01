import Foundation
import os
import SwiftData

@MainActor
protocol StudyEnvironmentProviding {
    func fetchAll() throws -> [StudyEnvironmentConfiguration]
    func fetch(id: UUID) throws -> StudyEnvironmentConfiguration?
    func defaultEnvironment() throws -> StudyEnvironmentConfiguration?
    @discardableResult
    func create(_ configuration: StudyEnvironmentConfiguration) throws -> StudyEnvironmentConfiguration
    @discardableResult
    func update(_ configuration: StudyEnvironmentConfiguration) throws -> StudyEnvironmentConfiguration
    @discardableResult
    func rename(id: UUID, to newName: String) throws -> StudyEnvironmentConfiguration
    @discardableResult
    func duplicate(id: UUID, newName: String?) throws -> StudyEnvironmentConfiguration
    func delete(id: UUID, allowDeletingLast: Bool) throws
    func setDefault(id: UUID) throws
}

@MainActor
final class SwiftDataStudyEnvironmentRepository: StudyEnvironmentProviding {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "StudyEnvironmentRepository")
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func fetchAll() throws -> [StudyEnvironmentConfiguration] {
        let descriptor = FetchDescriptor<StudyEnvironmentEntity>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        let entities = try modelContext.fetch(descriptor)
        return entities.map { $0.toConfiguration() }
    }

    func fetch(id: UUID) throws -> StudyEnvironmentConfiguration? {
        guard let entity = try fetchEntity(id: id) else { return nil }
        return entity.toConfiguration()
    }

    func defaultEnvironment() throws -> StudyEnvironmentConfiguration? {
        let all = try fetchAll()
        return all.first(where: \.isDefault) ?? all.first
    }

    @discardableResult
    func create(_ configuration: StudyEnvironmentConfiguration) throws -> StudyEnvironmentConfiguration {
        var normalized = configuration
        normalized.name = normalized.name.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.summary = normalized.summary.trimmingCharacters(in: .whitespacesAndNewlines)

        let errors = normalized.validationErrors()
        guard errors.isEmpty else {
            throw StudyEnvironmentValidationError.invalidConfiguration(errors)
        }

        let existing = try fetchAll()
        if existing.contains(where: { $0.name.caseInsensitiveCompare(normalized.name) == .orderedSame }) {
            throw StudyEnvironmentValidationError.duplicateName(normalized.name)
        }

        let now = Date()
        normalized.createdAt = now
        normalized.updatedAt = now
        if existing.isEmpty {
            normalized.isDefault = true
        }

        if normalized.isDefault {
            try clearDefaultFlagOnAllEntities()
        }

        let entity = StudyEnvironmentEntity(
            environmentID: normalized.id,
            name: normalized.name,
            summary: normalized.summary,
            allowedApplications: normalized.allowedApplications,
            allowedWebsites: normalized.allowedWebsites,
            restrictionPolicy: normalized.restrictionPolicy,
            browserSettings: normalized.browserSettings,
            isDefault: normalized.isDefault,
            createdAt: normalized.createdAt,
            updatedAt: normalized.updatedAt
        )
        try entity.apply(normalized)
        modelContext.insert(entity)
        try modelContext.save()
        Self.logger.info("Created study environment '\(normalized.name, privacy: .public)' (\(normalized.id.uuidString, privacy: .public)).")
        return entity.toConfiguration()
    }

    @discardableResult
    func update(_ configuration: StudyEnvironmentConfiguration) throws -> StudyEnvironmentConfiguration {
        guard let entity = try fetchEntity(id: configuration.id) else {
            throw StudyEnvironmentValidationError.notFound(configuration.id)
        }

        var normalized = configuration
        normalized.name = normalized.name.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.summary = normalized.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        normalized.updatedAt = Date()

        let errors = normalized.validationErrors()
        guard errors.isEmpty else {
            throw StudyEnvironmentValidationError.invalidConfiguration(errors)
        }

        let all = try fetchAll()
        if all.contains(where: {
            $0.id != normalized.id &&
            $0.name.caseInsensitiveCompare(normalized.name) == .orderedSame
        }) {
            throw StudyEnvironmentValidationError.duplicateName(normalized.name)
        }

        if normalized.isDefault {
            try clearDefaultFlagOnAllEntities(except: normalized.id)
        } else if entity.isDefault {
            // Prevent having zero default environments when other environments exist.
            let others = all.filter { $0.id != normalized.id }
            if others.isEmpty {
                normalized.isDefault = true
            } else if let firstOther = others.first, let otherEntity = try fetchEntity(id: firstOther.id) {
                otherEntity.isDefault = true
                otherEntity.updatedAt = normalized.updatedAt
            }
        }

        try entity.apply(normalized)
        try modelContext.save()
        Self.logger.info("Updated study environment '\(normalized.name, privacy: .public)'.")
        return entity.toConfiguration()
    }

    @discardableResult
    func rename(id: UUID, to newName: String) throws -> StudyEnvironmentConfiguration {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw StudyEnvironmentValidationError.emptyName
        }
        guard var current = try fetch(id: id) else {
            throw StudyEnvironmentValidationError.notFound(id)
        }
        current.name = trimmed
        return try update(current)
    }

    @discardableResult
    func duplicate(id: UUID, newName: String? = nil) throws -> StudyEnvironmentConfiguration {
        guard let source = try fetch(id: id) else {
            throw StudyEnvironmentValidationError.notFound(id)
        }
        let existingNames = Set(try fetchAll().map { $0.name.lowercased() })
        let resolvedName: String
        if let explicit = newName?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
            resolvedName = explicit
        } else {
            var candidate = "\(source.name) Copy"
            var counter = 2
            while existingNames.contains(candidate.lowercased()) {
                candidate = "\(source.name) Copy \(counter)"
                counter += 1
            }
            resolvedName = candidate
        }

        let copy = StudyEnvironmentConfiguration(
            id: UUID(),
            name: resolvedName,
            summary: source.summary,
            allowedApplications: source.allowedApplications.map {
                AllowedApplicationEntry(
                    bundleIdentifier: $0.bundleIdentifier,
                    displayName: $0.displayName,
                    bundlePath: $0.bundlePath,
                    isBrowser: $0.isBrowser
                )
            },
            allowedWebsites: source.allowedWebsites.map {
                AllowedWebsiteEntry(
                    domain: $0.domain,
                    includeSubdomains: $0.includeSubdomains,
                    subdomainPolicy: $0.effectiveSubdomainPolicy,
                    label: $0.label
                )
            },
            restrictionPolicy: source.restrictionPolicy,
            browserSettings: source.browserSettings,
            isDefault: false
        )
        return try create(copy)
    }

    func delete(id: UUID, allowDeletingLast: Bool = false) throws {
        let all = try fetchEntities()
        guard let target = all.first(where: { $0.environmentID == id }) else {
            throw StudyEnvironmentValidationError.notFound(id)
        }
        if !allowDeletingLast && all.count <= 1 {
            throw StudyEnvironmentValidationError.cannotDeleteLastEnvironment
        }

        let wasDefault = target.isDefault
        let deletedName = target.name
        modelContext.delete(target)

        if wasDefault, let replacement = all.first(where: { $0.environmentID != id }) {
            replacement.isDefault = true
            replacement.updatedAt = Date()
        }

        try modelContext.save()
        Self.logger.info("Deleted study environment '\(deletedName, privacy: .public)'.")
    }

    func setDefault(id: UUID) throws {
        guard let target = try fetchEntity(id: id) else {
            throw StudyEnvironmentValidationError.notFound(id)
        }
        try clearDefaultFlagOnAllEntities(except: id)
        target.isDefault = true
        target.updatedAt = Date()
        try modelContext.save()
    }

    private func fetchEntities() throws -> [StudyEnvironmentEntity] {
        let descriptor = FetchDescriptor<StudyEnvironmentEntity>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        return try modelContext.fetch(descriptor)
    }

    private func fetchEntity(id: UUID) throws -> StudyEnvironmentEntity? {
        let descriptor = FetchDescriptor<StudyEnvironmentEntity>(
            predicate: #Predicate { $0.environmentID == id }
        )
        return try modelContext.fetch(descriptor).first
    }

    private func clearDefaultFlagOnAllEntities(except excludedID: UUID? = nil) throws {
        let all = try fetchEntities()
        for entity in all where entity.environmentID != excludedID && entity.isDefault {
            entity.isDefault = false
        }
    }
}
