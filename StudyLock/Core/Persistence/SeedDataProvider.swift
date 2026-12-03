import Foundation
import SwiftData

@MainActor
enum SeedDataProvider {
    static func seedIfNeeded(in context: ModelContext) throws {
        try seedPreferencesIfNeeded(in: context)
        try seedPresetsIfNeeded(in: context)
        try seedStarterEnvironmentsIfNeeded(in: context)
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

    private static func seedStarterEnvironmentsIfNeeded(in context: ModelContext) throws {
        let descriptor = FetchDescriptor<StudyEnvironmentEntity>()
        let count = try context.fetchCount(descriptor)
        guard count == 0 else { return }

        let vsCode = AllowedApplicationEntry(
            bundleIdentifier: "com.microsoft.VSCode",
            displayName: "Visual Studio Code",
            bundlePath: "/Applications/Visual Studio Code.app"
        )
        let xcode = AllowedApplicationEntry(
            bundleIdentifier: "com.apple.dt.Xcode",
            displayName: "Xcode",
            bundlePath: "/Applications/Xcode.app"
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
        let calculator = AllowedApplicationEntry(
            bundleIdentifier: "com.apple.calculator",
            displayName: "Calculator",
            bundlePath: "/System/Applications/Calculator.app"
        )

        let starterEnvironments: [StudyEnvironmentEntity] = [
            StudyEnvironmentEntity(
                name: "Programming Study",
                summary: "Developer tools and official technical documentation.",
                allowedApplications: [xcode, vsCode, terminal, notes],
                allowedWebsites: [
                    AllowedWebsiteEntry(domain: "developer.apple.com", subdomainPolicy: .includeSubdomains),
                    AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains),
                    AllowedWebsiteEntry(domain: "stackoverflow.com", subdomainPolicy: .includeSubdomains),
                    AllowedWebsiteEntry(domain: "developer.mozilla.org", subdomainPolicy: .exactOnly)
                ],
                restrictionPolicy: .balancedStudy,
                browserSettings: BrowserSettings(homepageURLString: "https://developer.apple.com"),
                isDefault: true
            ),
            StudyEnvironmentEntity(
                name: "Mathematics Study",
                summary: "Problem solving with Calculator, Notes, and math references.",
                allowedApplications: [calculator, notes],
                allowedWebsites: [
                    AllowedWebsiteEntry(domain: "khanacademy.org", subdomainPolicy: .includeSubdomains),
                    AllowedWebsiteEntry(domain: "wolframalpha.com", subdomainPolicy: .includeSubdomains)
                ],
                restrictionPolicy: .balancedStudy,
                browserSettings: BrowserSettings(homepageURLString: "https://www.khanacademy.org"),
                isDefault: false
            ),
            StudyEnvironmentEntity(
                name: "Browser-Focused Reading",
                summary: "In-app restricted browser focus with minimal external app restrictions.",
                allowedApplications: [notes],
                allowedWebsites: [
                    AllowedWebsiteEntry(domain: "developer.mozilla.org", subdomainPolicy: .exactOnly),
                    AllowedWebsiteEntry(domain: "docs.github.com", subdomainPolicy: .exactOnly)
                ],
                restrictionPolicy: .browserFocusedStudy,
                browserSettings: BrowserSettings(homepageURLString: "https://developer.mozilla.org"),
                isDefault: false
            )
        ]

        for environment in starterEnvironments {
            context.insert(environment)
        }
    }
}
