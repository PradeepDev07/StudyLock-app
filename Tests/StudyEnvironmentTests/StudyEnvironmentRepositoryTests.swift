import SwiftData
import XCTest
@testable import StudyLock

final class StudyEnvironmentRepositoryTests: XCTestCase {
    @MainActor
    func testEnvironmentCRUDRenameDuplicateDefaultAndDiskPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockEnvRepoTests-\(UUID().uuidString)", isDirectory: true)
        let storeURL = tempDir.appendingPathComponent("StudyLock.store", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let container = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
        let repo = SwiftDataStudyEnvironmentRepository(modelContext: container.mainContext)

        let created = try repo.create(
            StudyEnvironmentConfiguration(
                name: "  Programming Study  ",
                summary: "Swift and docs",
                allowedApplications: [
                    AllowedApplicationEntry(bundleIdentifier: "com.apple.dt.Xcode", displayName: "Xcode")
                ],
                allowedWebsites: [
                    AllowedWebsiteEntry(domain: "developer.apple.com", subdomainPolicy: .exactOnly)
                ],
                restrictionPolicy: .balancedStudy,
                browserSettings: BrowserSettings(homepageURLString: "https://developer.apple.com"),
                isDefault: true
            )
        )
        XCTAssertEqual(created.name, "Programming Study")
        XCTAssertTrue(created.isDefault)

        let math = try repo.create(
            StudyEnvironmentConfiguration(
                name: "Mathematics Study",
                allowedWebsites: [AllowedWebsiteEntry(domain: "khanacademy.org", subdomainPolicy: .includeSubdomains)],
                isDefault: false
            )
        )
        XCTAssertFalse(math.isDefault)

        // Rename
        let renamed = try repo.rename(id: math.id, to: "Linear Algebra")
        XCTAssertEqual(renamed.name, "Linear Algebra")

        // Duplicate
        let duplicated = try repo.duplicate(id: created.id)
        XCTAssertEqual(duplicated.name, "Programming Study Copy")
        XCTAssertFalse(duplicated.isDefault)
        XCTAssertEqual(duplicated.allowedWebsites.first?.domain, "developer.apple.com")

        // Set default switches default cleanly
        try repo.setDefault(id: duplicated.id)
        XCTAssertEqual(try repo.defaultEnvironment()?.id, duplicated.id)

        // Delete default reassigns default to remaining environment
        try repo.delete(id: duplicated.id, allowDeletingLast: false)
        let remaining = try repo.fetchAll()
        XCTAssertEqual(remaining.count, 2)
        XCTAssertTrue(remaining.contains(where: \.isDefault))

        // Delete down to one and ensure last environment cannot be accidentally deleted
        try repo.delete(id: math.id, allowDeletingLast: false)
        XCTAssertThrowsError(try repo.delete(id: created.id, allowDeletingLast: false)) { error in
            XCTAssertEqual(error as? StudyEnvironmentValidationError, .cannotDeleteLastEnvironment)
        }

        // Reopen container from disk
        let reopened = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
        let reopenedRepo = SwiftDataStudyEnvironmentRepository(modelContext: reopened.mainContext)
        let loaded = try reopenedRepo.fetchAll()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.id, created.id)
    }

    @MainActor
    func testEnvironmentValidationRejectsDuplicatesInvalidWebsitesAndBadHomepage() throws {
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let repo = SwiftDataStudyEnvironmentRepository(modelContext: container.mainContext)

        let dupApp = StudyEnvironmentConfiguration(
            name: "Duplicate App",
            allowedApplications: [
                AllowedApplicationEntry(bundleIdentifier: "com.apple.Notes", displayName: "Notes"),
                AllowedApplicationEntry(bundleIdentifier: "COM.APPLE.NOTES", displayName: "Notes Duplicate")
            ]
        )
        XCTAssertThrowsError(try repo.create(dupApp))

        let dupSite = StudyEnvironmentConfiguration(
            name: "Duplicate Site",
            allowedWebsites: [
                AllowedWebsiteEntry(domain: "github.com"),
                AllowedWebsiteEntry(domain: "https://GITHUB.com/docs")
            ]
        )
        XCTAssertThrowsError(try repo.create(dupSite))

        let badHomepage = StudyEnvironmentConfiguration(
            name: "Disallowed Homepage",
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com")],
            browserSettings: BrowserSettings(homepageURLString: "https://youtube.com")
        )
        XCTAssertThrowsError(try repo.create(badHomepage))

        _ = try repo.create(StudyEnvironmentConfiguration(name: "Unique Name"))
        XCTAssertThrowsError(try repo.create(StudyEnvironmentConfiguration(name: "unique name"))) { error in
            XCTAssertEqual(error as? StudyEnvironmentValidationError, .duplicateName("unique name"))
        }
    }

    @MainActor
    func testApplicationCatalogValidationRelocationMissingAndDuplicateChecks() throws {
        let relocatedPath = "/Users/tester/Applications/MovedNotes.app"
        let catalog = ApplicationCatalogService(
            inspectBundle: { url in
                switch url.path {
                case "/System/Applications/Calculator.app":
                    return DiscoveredApplication(
                        bundleIdentifier: "com.apple.calculator",
                        displayName: "Calculator",
                        bundlePath: url.path,
                        isBrowser: false
                    )
                case relocatedPath:
                    return DiscoveredApplication(
                        bundleIdentifier: "com.apple.Notes",
                        displayName: "Notes",
                        bundlePath: relocatedPath,
                        isBrowser: false
                    )
                default:
                    return nil
                }
            },
            resolveBundleID: { bundleID in
                if bundleID.caseInsensitiveCompare("com.apple.Notes") == .orderedSame {
                    return URL(fileURLWithPath: relocatedPath)
                }
                return nil
            },
            fileExists: { path in
                path == "/System/Applications/Calculator.app" || path == relocatedPath
            },
            selfBundleIdentifier: "com.studylock.app"
        )

        let calc = AllowedApplicationEntry(
            bundleIdentifier: "com.apple.calculator",
            displayName: "Calculator",
            bundlePath: "/System/Applications/Calculator.app"
        )
        let movedNotes = AllowedApplicationEntry(
            bundleIdentifier: "com.apple.Notes",
            displayName: "Notes",
            bundlePath: "/Applications/OldNotes.app"
        )
        let deletedApp = AllowedApplicationEntry(
            bundleIdentifier: "com.example.deleted",
            displayName: "Deleted App",
            bundlePath: "/Applications/Deleted.app"
        )

        XCTAssertEqual(catalog.validate(calc).status, .valid(resolvedPath: "/System/Applications/Calculator.app"))
        XCTAssertEqual(catalog.validate(movedNotes).status, .relocated(oldPath: "/Applications/OldNotes.app", newPath: relocatedPath))
        XCTAssertFalse(catalog.validate(deletedApp).status.isAvailable)

        // Prevent duplicate & self addition
        if case let .failure(dupErr) = catalog.addApplications([calc], to: [calc]) {
            XCTAssertEqual(dupErr, .duplicateApplication("Calculator"))
        } else {
            XCTFail("Expected duplicateApplication error")
        }

        let selfEntry = AllowedApplicationEntry(bundleIdentifier: "com.studylock.app", displayName: "StudyLock")
        if case let .failure(selfErr) = catalog.addApplications([selfEntry], to: []) {
            XCTAssertEqual(selfErr, .cannotAddSelf)
        } else {
            XCTFail("Expected cannotAddSelf error")
        }
    }

    @MainActor
    func testRealMacOSSystemApplicationsDiscovery() async {
        let catalog = ApplicationCatalogService()
        let systemApps = await catalog.discoverInstalledApplications(
            directories: [URL(fileURLWithPath: "/System/Applications", isDirectory: true)]
        )
        XCTAssertFalse(systemApps.isEmpty, "Expected real macOS /System/Applications bundles to be discovered on CI")
        XCTAssertTrue(systemApps.allSatisfy { !$0.bundleIdentifier.isEmpty && !$0.displayName.isEmpty })
    }
}
