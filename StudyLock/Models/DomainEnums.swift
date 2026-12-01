import Foundation

enum StrictnessLevel: String, Codable, CaseIterable, Sendable, Identifiable {
    case standardMultiApp
    case strictSingleApp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standardMultiApp: "Standard Study Lock"
        case .strictSingleApp: "Strict Focus Kiosk"
        }
    }

    var shortLabel: String {
        switch self {
        case .standardMultiApp: "Multi-App"
        case .strictSingleApp: "Strict Kiosk"
        }
    }

    var summary: String {
        switch self {
        case .standardMultiApp:
            "Allows switching between StudyLock and explicitly approved apps (such as VS Code or Notes) while blocking disallowed apps."
        case .strictSingleApp:
            "Locks focus to StudyLock and its built-in restricted browser with macOS kiosk presentation options while foregrounded."
        }
    }

    var systemImage: String {
        switch self {
        case .standardMultiApp: "macwindow.on.rectangle"
        case .strictSingleApp: "lock.desktopcomputer"
        }
    }
}

enum AppearancePreference: String, Codable, CaseIterable, Sendable, Identifiable {
    case light
    case system
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .light: "Light (Default)"
        case .system: "Match macOS"
        case .dark: "Dark"
        }
    }
}

enum SessionEndReason: String, Codable, Sendable {
    case completedNormally
    case guardianUnlocked
    case cancelledBeforeStart
    case cancelledByUser
    case recoveredExpired
    case endedEarlyInDevelopment

    var displayTitle: String {
        switch self {
        case .completedNormally: "Completed"
        case .guardianUnlocked: "Guardian Unlocked"
        case .cancelledBeforeStart: "Cancelled"
        case .cancelledByUser: "Cancelled by User"
        case .recoveredExpired: "Completed (Recovered)"
        case .endedEarlyInDevelopment: "Ended Early (Dev)"
        }
    }
}
