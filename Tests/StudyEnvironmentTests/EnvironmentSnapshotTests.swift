import SwiftData
import XCTest
@testable import StudyLock

final class EnvironmentSnapshotTests: XCTestCase {
    @MainActor
    func testEnvironmentSnapshotImmutabilityWhenSourceEditedMidSession() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockSnapshotTests-\(UUID().uuidString)", isDirectory: true)
        let storeURL = tempDir.appendingPathComponent("StudyLock.store", isDirectory: false)
        let snapshotURL = tempDir.appendingPathComponent("active_session.json", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let container = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
        let repo = SwiftDataStudyEnvironmentRepository(modelContext: container.mainContext)
        let clock = MockClockSource(now: Date(timeIntervalSince1970: 1_700_000_000), continuousUptimeSeconds: 500, bootSessionID: "BOOT-1")
        let browserVM = StudyBrowserViewModel()
        let restrictionEngine = RestrictionEngine(
            browserViewModel: browserVM,
            appRestrictionProvider: nil,
            recoveryStore: RestrictionRecoveryStore(fileURL: tempDir.appendingPathComponent("restriction_state.json"))
        )

        var env = try repo.create(
            StudyEnvironmentConfiguration(
                name: "Algorithms",
                allowedWebsites: [AllowedWebsiteEntry(domain: "leetcode.com", subdomainPolicy: .includeSubdomains)],
                restrictionPolicy: .browserFocusedStudy
            )
        )

        let engine = SessionEngine(
            persistenceService: SwiftDataSessionPersistenceService(modelContext: container.mainContext),
            snapshotStore: ActiveSessionSnapshotStore(fileURL: snapshotURL),
            clock: clock,
            tickInterval: .seconds(60),
            restrictionEngine: restrictionEngine
        )

        _ = try engine.startSession(from: env.toSessionDraft(durationMinutes: 30))

        // Mutate the saved StudyEnvironmentConfiguration while session is active.
        env.allowedWebsites = [AllowedWebsiteEntry(domain: "youtube.com", subdomainPolicy: .includeSubdomains)]
        env.name = "Mutated Environment"
        _ = try repo.update(env)

        // Active session snapshot & browser rules must remain pinned to the start-time snapshot.
        XCTAssertEqual(engine.activeEnvironmentSnapshot?.environmentName, "Algorithms")
        XCTAssertEqual(engine.activeEnvironmentSnapshot?.allowedWebsites.map(\.domain), ["leetcode.com"])
        XCTAssertEqual(browserVM.allowedWebsites.map(\.domain), ["leetcode.com"])

        // Simulate app restart recovery from persisted snapshot.
        let container2 = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
        let browserVM2 = StudyBrowserViewModel()
        let restrictionEngine2 = RestrictionEngine(
            browserViewModel: browserVM2,
            appRestrictionProvider: nil,
            recoveryStore: RestrictionRecoveryStore(fileURL: tempDir.appendingPathComponent("restriction_state.json"))
        )
        let engine2 = SessionEngine(
            persistenceService: SwiftDataSessionPersistenceService(modelContext: container2.mainContext),
            snapshotStore: ActiveSessionSnapshotStore(fileURL: snapshotURL),
            clock: clock,
            tickInterval: .seconds(60),
            restrictionEngine: restrictionEngine2
        )
        let outcome = engine2.recoverOnLaunch()
        if case .restoredActive = outcome {
            XCTAssertEqual(engine2.activeEnvironmentSnapshot?.environmentName, "Algorithms")
            XCTAssertEqual(engine2.activeEnvironmentSnapshot?.allowedWebsites.map(\.domain), ["leetcode.com"])
            XCTAssertEqual(browserVM2.allowedWebsites.map(\.domain), ["leetcode.com"])
        } else {
            XCTFail("Expected active session recovery with original snapshot, got \(outcome)")
        }
    }

    func testSnapshotVersioningAndCorruptionHandling() throws {
        let envSnapshot = EnvironmentSnapshot(
            environmentName: "Test Env",
            allowedApplications: [],
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com")],
            restrictionPolicy: .browserFocusedStudy,
            browserSettings: BrowserSettings(),
            capabilitiesAtCapture: []
        )
        let data = try envSnapshot.encodeJSON()
        let decoded = try EnvironmentSnapshot.decodeJSON(data)
        XCTAssertEqual(decoded, envSnapshot)

        XCTAssertThrowsError(try EnvironmentSnapshot.decodeJSON(Data())) { err in
            guard case EnvironmentSnapshotError.corruptedData = err else {
                return XCTFail("Expected corruptedData")
            }
        }

        let futureVersionJSON = Data("""
        {
          "schemaVersion": 99,
          "snapshotID": "\(UUID().uuidString)",
          "environmentName": "Future",
          "environmentSummary": "",
          "allowedApplications": [],
          "allowedWebsites": [],
          "restrictionPolicy": {
            "preset": "browserFocusedStudy",
            "enforceBrowserAllowlist": true,
            "enforceAppGuard": false,
            "blockExternalBrowsers": false,
            "enableForegroundKioskOptions": false,
            "allowEarlyCancellation": true
          },
          "browserSettings": {
            "blockDisallowedSubframes": true,
            "openPopupsInCurrentTab": true,
            "clearWebsiteDataOnSessionEnd": false
          },
          "capabilitiesAtCapture": [],
          "capturedAt": "2026-01-01T00:00:00Z"
        }
        """.utf8)
        XCTAssertThrowsError(try EnvironmentSnapshot.decodeJSON(futureVersionJSON)) { err in
            XCTAssertEqual(err as? EnvironmentSnapshotError, .unsupportedSchemaVersion(99))
        }
    }
}
