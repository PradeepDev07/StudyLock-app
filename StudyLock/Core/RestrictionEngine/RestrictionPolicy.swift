import Foundation

enum RestrictionPolicyPreset: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case strictStudy
    case balancedStudy
    case browserFocusedStudy
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .strictStudy: "Strict Study"
        case .balancedStudy: "Balanced Study"
        case .browserFocusedStudy: "Browser-Focused Study"
        case .custom: "Custom"
        }
    }

    var shortLabel: String {
        switch self {
        case .strictStudy: "Strict"
        case .balancedStudy: "Balanced"
        case .browserFocusedStudy: "Browser-Focused"
        case .custom: "Custom"
        }
    }

    var systemImage: String {
        switch self {
        case .strictStudy: "lock.desktopcomputer"
        case .balancedStudy: "macwindow.on.rectangle"
        case .browserFocusedStudy: "globe"
        case .custom: "slider.horizontal.3"
        }
    }

    var summary: String {
        switch self {
        case .strictStudy:
            "Enforces StudyLock browser allowlist, unsandboxed App Guard (approved apps only), external browser blocking, and foreground kiosk focus."
        case .balancedStudy:
            "Enforces StudyLock browser allowlist and unsandboxed App Guard for your selected study apps without foreground kiosk mode."
        case .browserFocusedStudy:
            "Enforces the website allowlist inside StudyLock's built-in browser; external App Guard is disabled unless enabled manually."
        case .custom:
            "Customize each real restriction mechanism independently."
        }
    }
}

/// Real restriction behavior policy for a study environment or session.
/// Every boolean flag corresponds directly to an implemented StudyLock mechanism.
struct RestrictionPolicy: Codable, Hashable, Sendable {
    var preset: RestrictionPolicyPreset
    var enforceBrowserAllowlist: Bool
    var enforceAppGuard: Bool
    var blockExternalBrowsers: Bool
    var enableForegroundKioskOptions: Bool
    var allowEarlyCancellation: Bool

    init(
        preset: RestrictionPolicyPreset = .balancedStudy,
        enforceBrowserAllowlist: Bool = true,
        enforceAppGuard: Bool = true,
        blockExternalBrowsers: Bool = true,
        enableForegroundKioskOptions: Bool = false,
        allowEarlyCancellation: Bool = true
    ) {
        self.preset = preset
        self.enforceBrowserAllowlist = enforceBrowserAllowlist
        self.enforceAppGuard = enforceAppGuard
        self.blockExternalBrowsers = blockExternalBrowsers
        self.enableForegroundKioskOptions = enableForegroundKioskOptions
        self.allowEarlyCancellation = allowEarlyCancellation
    }

    static let strictStudy = RestrictionPolicy(
        preset: .strictStudy,
        enforceBrowserAllowlist: true,
        enforceAppGuard: true,
        blockExternalBrowsers: true,
        enableForegroundKioskOptions: true,
        allowEarlyCancellation: true
    )

    static let balancedStudy = RestrictionPolicy(
        preset: .balancedStudy,
        enforceBrowserAllowlist: true,
        enforceAppGuard: true,
        blockExternalBrowsers: true,
        enableForegroundKioskOptions: false,
        allowEarlyCancellation: true
    )

    static let browserFocusedStudy = RestrictionPolicy(
        preset: .browserFocusedStudy,
        enforceBrowserAllowlist: true,
        enforceAppGuard: false,
        blockExternalBrowsers: false,
        enableForegroundKioskOptions: false,
        allowEarlyCancellation: true
    )

    static func defaultPolicy(for preset: RestrictionPolicyPreset) -> RestrictionPolicy {
        switch preset {
        case .strictStudy: .strictStudy
        case .balancedStudy: .balancedStudy
        case .browserFocusedStudy: .browserFocusedStudy
        case .custom:
            RestrictionPolicy(
                preset: .custom,
                enforceBrowserAllowlist: true,
                enforceAppGuard: true,
                blockExternalBrowsers: true,
                enableForegroundKioskOptions: false,
                allowEarlyCancellation: true
            )
        }
    }

    static func fromStrictness(_ strictness: StrictnessLevel) -> RestrictionPolicy {
        switch strictness {
        case .standardMultiApp: .balancedStudy
        case .strictSingleApp: .strictStudy
        }
    }

    var mappedStrictness: StrictnessLevel {
        enableForegroundKioskOptions ? .strictSingleApp : .standardMultiApp
    }

    var requiresAppGuardAuthorization: Bool {
        enforceAppGuard
    }

    var hasAnyRestrictionEnabled: Bool {
        enforceBrowserAllowlist || enforceAppGuard || enableForegroundKioskOptions
    }
}
