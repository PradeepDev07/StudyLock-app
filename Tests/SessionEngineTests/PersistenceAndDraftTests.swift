import SwiftData
import XCTest
@testable import StudyLock

final class PersistenceAndDraftTests: XCTestCase {
    func testDomainNormalizationStripsSchemePathPortAndCase() {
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
    }

    func testSessionDraftValidation() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        var invalidDraft = SessionConfigurationDraft(
            name: "   ",
            durationMinutes: 2,
            hasScheduledStart: true,
            scheduledStartAt: now.addingTimeInterval(-60)
        )
        let errors = invalidDraft.validationErrors(now: now)
        XCTAssertEqual(errors.count, 3)

        invalidDraft.name = "Algorithms"
        invalidDraft.durationMinutes = 60
        invalidDraft.scheduledStartAt = now.addingTimeInterval(300)
        XCTAssertTrue(invalidDraft.validationErrors(now: now).isEmpty)
    }

    @MainActor
    func testInMemoryContainerAndSeedDataAreIdempotent() throws {
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let context = container.mainContext

        try SeedDataProvider.seedIfNeeded(in: context)
        try SeedDataProvider.seedIfNeeded(in: context)

        let presets = try context.fetch(FetchDescriptor<SessionPreset>())
        let preferences = try context.fetch(FetchDescriptor<AppPreferences>())

        XCTAssertEqual(preferences.count, 1)
        XCTAssertEqual(presets.count, 4)

        let presetNames = Set(presets.map(\.name))
        XCTAssertEqual(
            presetNames,
            ["Backend Development", "DSA Practice", "Exam Preparation", "Deep Work"]
        )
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
        XCTAssertEqual(draft.durationMinutes, 75)
        XCTAssertEqual(draft.strictness, .strictSingleApp)
        XCTAssertEqual(draft.allowedApplications.count, 1)
        XCTAssertEqual(draft.allowedWebsites.first?.domain, "leetcode.com")
    }
}
