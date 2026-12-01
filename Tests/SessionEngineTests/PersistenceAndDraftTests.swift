import SwiftData
import XCTest
@testable import StudyLock

final class PersistenceAndDraftTests: XCTestCase {
    func testDomainNormalizationAndValidation() {
        XCTAssertEqual(
            AllowedWebsiteEntry.normalizeInputDomain("  HTTPS://Docs.GitHub.com:443/en/get-started  "),
            "docs.github.com"
        )
        XCTAssertEqual(
            AllowedWebsiteEntry.normalizeInputDomain("leetcode.com."),
            "leetcode.com"
        )
        XCTAssertEqual(
            AllowedWebsiteEntry.normalizeInputDomain("   "),
            ""
        )

        XCTAssertTrue(AllowedWebsiteEntry.isValidDomain("https://leetcode.com/problems"))
        XCTAssertTrue(AllowedWebsiteEntry.isValidDomain("docs.github.com"))
        XCTAssertFalse(AllowedWebsiteEntry.isValidDomain(""))
        XCTAssertFalse(AllowedWebsiteEntry.isValidDomain("localhost"))
        XCTAssertFalse(AllowedWebsiteEntry.isValidDomain("not a domain"))
        XCTAssertFalse(AllowedWebsiteEntry.isValidDomain("-bad.com"))
    }

    func testSessionDraftValidationAndBoundaryDurations() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        var invalidDraft = SessionConfigurationDraft(
            name: "   ",
            goal: "Solve graphs",
            durationMinutes: 2,
            hasScheduledStart: true,
            scheduledStartAt: now.addingTimeInterval(-60)
        )
        let errors = invalidDraft.validationErrors(now: now)
        XCTAssertEqual(errors.count, 3)

        invalidDraft.name = "Algorithms"
        invalidDraft.durationMinutes = 4
        invalidDraft.scheduledStartAt = now.addingTimeInterval(300)
        XCTAssertEqual(invalidDraft.validationErrors(now: now).count, 1)

        invalidDraft.durationMinutes = 721
        XCTAssertEqual(invalidDraft.validationErrors(now: now).count, 1)

        invalidDraft.durationMinutes = SessionConfigurationDraft.minimumDurationMinutes
        XCTAssertTrue(invalidDraft.validationErrors(now: now).isEmpty)

        invalidDraft.durationMinutes = SessionConfigurationDraft.maximumDurationMinutes
        XCTAssertTrue(invalidDraft.validationErrors(now: now).isEmpty)
    }

    func testStudySessionRecordCreationDefaultsAndFocusedTimeProtection() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let defaultRecord = StudySessionRecord(name: "Default Check", durationSeconds: -120)
        XCTAssertEqual(defaultRecord.durationSeconds, 0)
        XCTAssertEqual(defaultRecord.strictness, .standardMultiApp)
        XCTAssertEqual(defaultRecord.state, .idle)
        XCTAssertEqual(defaultRecord.goal, "")
        XCTAssertEqual(defaultRecord.actualFocusedSeconds(asOf: now), 0)

        let invalidDraft = SessionConfigurationDraft(name: "", durationMinutes: 1)
        XCTAssertThrowsError(try StudySessionRecord.create(from: invalidDraft, now: now))

        let validDraft = SessionConfigurationDraft(
            name: "  System Design  ",
            goal: "  Read DDIA Ch 5  ",
            durationMinutes: 45,
            strictness: .strictSingleApp,
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com")],
            sourcePresetName: "Deep Work"
        )
        let record = try StudySessionRecord.create(from: validDraft, state: .activeLocked, now: now)
        XCTAssertEqual(record.name, "System Design")
        XCTAssertEqual(record.goal, "Read DDIA Ch 5")
        XCTAssertEqual(record.durationSeconds, 2700)
        XCTAssertEqual(record.strictness, .strictSingleApp)
        XCTAssertEqual(record.state, .activeLocked)

        // Before start or with negative skew, focused time is clamped to 0.
        record.startedAt = now
        XCTAssertEqual(record.actualFocusedSeconds(asOf: now.addingTimeInterval(-30)), 0)

        // Mid-session elapsed calculation is capped at durationSeconds.
        XCTAssertEqual(record.actualFocusedSeconds(asOf: now.addingTimeInterval(600)), 600)
        XCTAssertEqual(record.actualFocusedSeconds(asOf: now.addingTimeInterval(5000)), 2700)

        // Completed session preserves exact duration up to scheduled duration.
        record.state = .unlocked
        record.endedAt = now.addingTimeInterval(1800)
        record.endReason = .guardianUnlocked
        XCTAssertEqual(record.actualFocusedSeconds(asOf: now.addingTimeInterval(4000)), 1800)
    }

    func testCorruptedCodableDataFallsBackSafely() {
        let corrupted = Data("not-valid-json".utf8)
        let decodedApps = CodableDataHelper.decode([AllowedApplicationEntry].self, from: corrupted, fallback: [])
        XCTAssertTrue(decodedApps.isEmpty)
        let decodedSites = CodableDataHelper.decode([AllowedWebsiteEntry].self, from: Data(), fallback: [])
        XCTAssertTrue(decodedSites.isEmpty)
    }

    @MainActor
    func testInMemoryContainerAndSeedDataAreIdempotent() throws {
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let context = container.mainContext

        try SeedDataProvider.seedIfNeeded(in: context)
        try SeedDataProvider.seedIfNeeded(in: context)

        let presets = try context.fetch(FetchDescriptor<SessionPreset>())
        let preferences = try context.fetch(FetchDescriptor<AppPreferences>())
        let environments = try context.fetch(FetchDescriptor<StudyEnvironmentEntity>())

        XCTAssertEqual(preferences.count, 1)
        XCTAssertEqual(presets.count, 4)
        XCTAssertEqual(environments.count, 3)

        let presetNames = Set(presets.map(\.name))
        XCTAssertEqual(
            presetNames,
            ["Backend Development", "DSA Practice", "Exam Preparation", "Deep Work"]
        )
        let environmentNames = Set(environments.map(\.name))
        XCTAssertEqual(
            environmentNames,
            ["Programming Study", "Mathematics Study", "Browser-Focused Reading"]
        )
    }

    @MainActor
    func testDiskBackedPersistenceSurvivesContainerRestart() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockTests-\(UUID().uuidString)", isDirectory: true)
        let storeURL = tempDir.appendingPathComponent("TestStudyLock.store", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sessionID = UUID()
        let startedAt = Date(timeIntervalSince1970: 1_700_000_000)

        do {
            let container = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
            let context = container.mainContext
            try SeedDataProvider.seedIfNeeded(in: context)

            let prefs = try XCTUnwrap(context.fetch(FetchDescriptor<AppPreferences>()).first)
            prefs.hasCompletedOnboarding = true
            prefs.defaultDurationMinutes = 90
            prefs.preferredAppearance = .dark

            let session = StudySessionRecord(
                sessionID: sessionID,
                name: "Persistence Restart Check",
                goal: "Verify SwiftData store survives restart",
                durationSeconds: 1800,
                strictness: .standardMultiApp,
                state: .unlocked,
                startedAt: startedAt,
                scheduledEndAt: startedAt.addingTimeInterval(1800),
                endedAt: startedAt.addingTimeInterval(1800),
                endReason: .completedNormally,
                allowedApplications: [
                    AllowedApplicationEntry(bundleIdentifier: "com.apple.Notes", displayName: "Notes")
                ],
                allowedWebsites: [
                    AllowedWebsiteEntry(domain: "docs.github.com", includeSubdomains: false)
                ]
            )
            context.insert(session)
            try context.save()
        }

        // Reopen a brand new ModelContainer at the same storeURL to verify disk persistence.
        let reopenedContainer = try PersistenceContainer.makeContainer(inMemory: false, storeURL: storeURL)
        let reopenedContext = reopenedContainer.mainContext

        let fetchedPrefs = try XCTUnwrap(reopenedContext.fetch(FetchDescriptor<AppPreferences>()).first)
        XCTAssertTrue(fetchedPrefs.hasCompletedOnboarding)
        XCTAssertEqual(fetchedPrefs.defaultDurationMinutes, 90)
        XCTAssertEqual(fetchedPrefs.preferredAppearance, .dark)

        let fetchedSessions = try reopenedContext.fetch(FetchDescriptor<StudySessionRecord>())
        XCTAssertEqual(fetchedSessions.count, 1)
        let restored = try XCTUnwrap(fetchedSessions.first)
        XCTAssertEqual(restored.sessionID, sessionID)
        XCTAssertEqual(restored.name, "Persistence Restart Check")
        XCTAssertEqual(restored.goal, "Verify SwiftData store survives restart")
        XCTAssertEqual(restored.state, .unlocked)
        XCTAssertEqual(restored.endReason, .completedNormally)
        XCTAssertEqual(restored.actualFocusedSeconds(asOf: startedAt.addingTimeInterval(2000)), 1800)
        XCTAssertEqual(restored.allowedApplications.first?.bundleIdentifier, "com.apple.Notes")
        XCTAssertEqual(restored.allowedWebsites.first?.domain, "docs.github.com")
    }

    @MainActor
    func testAppCoordinatorNavigationAndOnboardingFlow() throws {
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let context = container.mainContext
        try SeedDataProvider.seedIfNeeded(in: context)

        let prefs = try XCTUnwrap(context.fetch(FetchDescriptor<AppPreferences>()).first)
        prefs.defaultDurationMinutes = 75
        prefs.defaultStrictness = .strictSingleApp

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockCoordinatorTests-\(UUID().uuidString)", isDirectory: true)
        let snapshotURL = tempDir.appendingPathComponent("active_session.json", isDirectory: false)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let persistenceService = SwiftDataSessionPersistenceService(modelContext: context)
        let snapshotStore = ActiveSessionSnapshotStore(fileURL: snapshotURL)
        let engine = SessionEngine(persistenceService: persistenceService, snapshotStore: snapshotStore)
        let coordinator = AppCoordinator(sessionEngine: engine)
        XCTAssertEqual(coordinator.currentState, .idle)
        XCTAssertEqual(coordinator.selectedSection, .dashboard)

        coordinator.openNewSession(preferences: prefs)
        XCTAssertEqual(coordinator.currentState, .configuring)
        XCTAssertEqual(coordinator.selectedSection, .sessionSetup)
        XCTAssertEqual(coordinator.sessionDraft.durationMinutes, 75)
        XCTAssertEqual(coordinator.sessionDraft.strictness, .strictSingleApp)

        coordinator.cancelConfiguration()
        XCTAssertEqual(coordinator.currentState, .idle)
        XCTAssertEqual(coordinator.selectedSection, .dashboard)

        coordinator.handleSectionSelectionChanged(to: .sessionSetup)
        XCTAssertEqual(coordinator.currentState, .configuring)

        coordinator.completeOnboarding(preferences: prefs, context: context)
        XCTAssertTrue(prefs.hasCompletedOnboarding)
        XCTAssertNil(coordinator.lastErrorMessage)
    }

    @MainActor
    func testPresetToDraftPreservesRules() {
        let preset = SessionPreset(
            name: "DSA Practice",
            summary: "Test summary",
            durationMinutes: 75,
            strictness: .strictSingleApp,
            isBuiltIn: true,
            allowedApplications: [
                AllowedApplicationEntry(bundleIdentifier: "com.microsoft.VSCode", displayName: "Visual Studio Code")
            ],
            allowedWebsites: [
                AllowedWebsiteEntry(domain: "leetcode.com", includeSubdomains: true)
            ]
        )

        let draft = preset.toDraft()
        XCTAssertEqual(draft.name, "DSA Practice")
        XCTAssertEqual(draft.goal, "Test summary")
        XCTAssertEqual(draft.durationMinutes, 75)
        XCTAssertEqual(draft.strictness, .strictSingleApp)
        XCTAssertEqual(draft.allowedApplications.count, 1)
        XCTAssertEqual(draft.allowedWebsites.first?.domain, "leetcode.com")
    }
}
