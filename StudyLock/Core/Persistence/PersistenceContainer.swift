import Foundation
import SwiftData

@MainActor
enum PersistenceContainer {
    nonisolated static let appSupportFolderName = "StudyLock"
    nonisolated static let storeFileName = "StudyLock.store"

    static func makeContainer(inMemory: Bool = false, storeURL: URL? = nil) throws -> ModelContainer {
        let schema = Schema([
            SessionPreset.self,
            StudyEnvironmentEntity.self,
            StudySessionRecord.self,
            AppPreferences.self
        ])

        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            let resolvedURL: URL
            if let storeURL {
                let parentDirectory = storeURL.deletingLastPathComponent()
                if !FileManager.default.fileExists(atPath: parentDirectory.path) {
                    try FileManager.default.createDirectory(at: parentDirectory, withIntermediateDirectories: true)
                }
                resolvedURL = storeURL
            } else {
                resolvedURL = try resolveStoreURL()
            }
            configuration = ModelConfiguration(schema: schema, url: resolvedURL)
        }

        return try ModelContainer(for: schema, configurations: [configuration])
    }

    nonisolated static func resolveApplicationSupportDirectory() throws -> URL {
        let fileManager = FileManager.default
        let baseURL = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = baseURL.appendingPathComponent(appSupportFolderName, isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    private static func resolveStoreURL() throws -> URL {
        let directory = try resolveApplicationSupportDirectory()
        return directory.appendingPathComponent(storeFileName, isDirectory: false)
    }
}
