import Foundation
import SwiftData

@MainActor
enum PersistenceContainer {
    static let appSupportFolderName = "StudyLock"
    static let storeFileName = "StudyLock.store"

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([
            SessionPreset.self,
            StudySessionRecord.self,
            AppPreferences.self
        ])

        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            let storeURL = try resolveStoreURL()
            configuration = ModelConfiguration(schema: schema, url: storeURL)
        }

        return try ModelContainer(for: schema, configurations: [configuration])
    }

    static func resolveApplicationSupportDirectory() throws -> URL {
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
