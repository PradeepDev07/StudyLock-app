import Foundation
import SwiftData

@MainActor
enum SeedDataProvider {
    static func seedIfNeeded(in context: ModelContext) throws {
        try seedPreferencesIfNeeded(in: context)
        try seedPresetsIfNeeded(in: context)
        try context.save()
    }

    private static func seedPreferencesIfNeeded(in context: ModelContext) throws {
        let descriptor = FetchDescriptor<AppPreferences>()
        let count = try context.fetchCount(descriptor)
        guard count == 0 else { return }

        context.insert(AppPreferences())
    }

    private static func seedPresetsIfNeeded(in context: ModelContext) throws {
        let descriptor = FetchDescriptor<SessionPreset>()
        let count = try context.fetchCount(descriptor)
        guard count == 0 else { return }

        let vsCode = AllowedApplicationEntry(
            bundleIdentifier: "com.microsoft.VSCode",
            displayName: "Visual Studio Code",
            bundlePath: "/Applications/Visual Studio Code.app"
        )
        let terminal = AllowedApplicationEntry(
            bundleIdentifier: "com.apple.Terminal",
            displayName: "Terminal",
            bundlePath: "/System/Applications/Utilities/Terminal.app"
        )
        let notes = AllowedApplicationEntry(
            bundleIdentifier: "com.apple.Notes",
            displayName: "Notes",
            bundlePath: "/System/Applications/Notes.app"
        )

        let defaults: [SessionPreset] = [
            SessionPreset(
                name: "Backend Development",
                summary: "IDE, terminal, docs, and AI assistance for API and systems work.",
                durationMinutes: 90,
                strictness: .standardMultiApp,
                isBuiltIn: true,
                allowedApplications: [vsCode, terminal, notes],
                allowedWebsites: [
                    AllowedWebsiteEntry(domain: "github.com", includeSubdomains: true),
                    AllowedWebsiteEntry(domain: "docs.github.com", includeSubdomains: false),
                    AllowedWebsiteEntry(domain: "stackoverflow.com", includeSubdomains: true),
                    AllowedWebsiteEntry(domain: "chatgpt.com", includeSubdomains: true)
                ]
            ),
            SessionPreset(
                name: "DSA Practice",
                summary: "Focused algorithm practice with reference docs and editor.",
                durationMinutes: 60,
                strictness: .standardMultiApp,
                isBuiltIn: true,
                allowedApplications: [vsCode, notes],
                allowedWebsites: [
                    AllowedWebsiteEntry(domain: "leetcode.com", includeSubdomains: true),
                    AllowedWebsiteEntry(domain: "developer.mozilla.org", includeSubdomains: false),
                    AllowedWebsiteEntry(domain: "github.com", includeSubdomains: true),
                    AllowedWebsiteEntry(domain: "chatgpt.com", includeSubdomains: true)
                ]
            ),
            SessionPreset(
                name: "Exam Preparation",
                summary: "Single-app lock for high-focus reading and review.",
                durationMinutes: 120,
                strictness: .strictSingleApp,
                isBuiltIn: true,
                allowedApplications: [notes],
                allowedWebsites: [
                    AllowedWebsiteEntry(domain: "developer.mozilla.org", includeSubdomains: false),
                    AllowedWebsiteEntry(domain: "docs.github.com", includeSubdomains: false)
                ]
            ),
            SessionPreset(
                name: "Deep Work",
                summary: "Distraction-free block with minimal tooling.",
                durationMinutes: 45,
                strictness: .strictSingleApp,
                isBuiltIn: true,
                allowedApplications: [vsCode, notes],
                allowedWebsites: [
                    AllowedWebsiteEntry(domain: "docs.github.com", includeSubdomains: false)
                ]
            )
        ]

        for preset in defaults {
            context.insert(preset)
        }
    }
}
