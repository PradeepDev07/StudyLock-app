import Foundation

enum RestrictionCapabilityKind: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case studyBrowserWebsiteRestriction
    case sessionRestrictionLifecycle
    case unsandboxedAppGuard
    case foregroundKioskFocus
    case systemWideAppShielding
    case systemWideWebsiteShielding

    var id: String { rawValue }

    var title: String {
        switch self {
        case .studyBrowserWebsiteRestriction:
            "StudyLock Browser Website Allowlist"
        case .sessionRestrictionLifecycle:
            "Session-Based Activation & Recovery"
        case .unsandboxedAppGuard:
            "Unsandboxed App Guard (NSWorkspace)"
        case .foregroundKioskFocus:
            "Foreground Kiosk Focus (PresentationOptions)"
        case .systemWideAppShielding:
            "System-Wide Screen Time App Shielding"
        case .systemWideWebsiteShielding:
            "System-Wide External Website Filtering"
        }
    }

    var apiMechanism: String {
        switch self {
        case .studyBrowserWebsiteRestriction:
            "WebKit (WKWebView + WKNavigationDelegate + WKUIDelegate)"
        case .sessionRestrictionLifecycle:
            "SessionEngine + ActiveSessionSnapshotStore + RestrictionRecoveryStore"
        case .unsandboxedAppGuard:
            "AppKit (NSWorkspace + NSRunningApplication)"
        case .foregroundKioskFocus:
            "AppKit (NSApplication.PresentationOptions)"
        case .systemWideAppShielding:
            "FamilyControls / ManagedSettings (Apple Screen Time API)"
        case .systemWideWebsiteShielding:
            "NetworkExtension (NEFilterDataProvider) / ManagedSettings"
        }
    }
}

enum RestrictionCapabilityStatus: String, Codable, Hashable, Sendable {
    case supported
    case unsupported
    case requiresAuthorization
    case requiresEntitlement
    case requiresConfiguration
    case failed
    case active

    var displayTitle: String {
        switch self {
        case .supported: "Supported"
        case .unsupported: "Unsupported"
        case .requiresAuthorization: "Authorization Required"
        case .requiresEntitlement: "Requires Entitlement"
        case .requiresConfiguration: "Requires Configuration"
        case .failed: "Failed"
        case .active: "Active"
        }
    }

    var isUsable: Bool {
        switch self {
        case .supported, .active: true
        case .unsupported, .requiresAuthorization, .requiresEntitlement, .requiresConfiguration, .failed: false
        }
    }
}

struct RestrictionCapabilityDescriptor: Codable, Hashable, Sendable, Identifiable {
    var id: RestrictionCapabilityKind { kind }
    let kind: RestrictionCapabilityKind
    var status: RestrictionCapabilityStatus
    let detail: String
    let limitationNote: String
}

enum RestrictionAuthorizationState: String, Codable, Hashable, Sendable {
    case notDetermined
    case authorized
    case denied
    case revoked
    case unavailable

    var displayTitle: String {
        switch self {
        case .notDetermined: "Not Authorized Yet"
        case .authorized: "Authorized"
        case .denied: "Denied"
        case .revoked: "Revoked"
        case .unavailable: "Unavailable on macOS"
        }
    }
}

struct RuntimeEnvironmentProbe: Sendable {
    let isSandboxed: Bool
    let isWebKitAvailable: Bool
    let osVersionString: String

    static func current() -> RuntimeEnvironmentProbe {
        let env = ProcessInfo.processInfo.environment
        let isSandboxed = env["APP_SANDBOX_CONTAINER_ID"] != nil
        return RuntimeEnvironmentProbe(
            isSandboxed: isSandboxed,
            isWebKitAvailable: true,
            osVersionString: ProcessInfo.processInfo.operatingSystemVersionString
        )
    }
}

/// Evaluates genuine macOS restriction capabilities from runtime environment and authorization state.
enum RestrictionCapabilityInspector {
    static func inspect(
        probe: RuntimeEnvironmentProbe = .current(),
        appGuardAuthorization: RestrictionAuthorizationState,
        isBrowserActive: Bool = false,
        isAppGuardActive: Bool = false,
        isKioskActive: Bool = false,
        hasValidSnapshot: Bool = true
    ) -> [RestrictionCapabilityDescriptor] {
        let browserStatus: RestrictionCapabilityStatus = if !probe.isWebKitAvailable {
            .unsupported
        } else if isBrowserActive {
            .active
        } else {
            .supported
        }

        let lifecycleStatus: RestrictionCapabilityStatus = hasValidSnapshot ? (isBrowserActive || isAppGuardActive ? .active : .supported) : .failed

        let appGuardStatus: RestrictionCapabilityStatus
        let appGuardDetail: String
        if probe.isSandboxed {
            appGuardStatus = .requiresEntitlement
            appGuardDetail = "App Sandbox is enabled; macOS blocks NSRunningApplication.terminate() on external apps."
        } else {
            switch appGuardAuthorization {
            case .authorized:
                appGuardStatus = isAppGuardActive ? .active : .supported
                appGuardDetail = "Unsandboxed NSWorkspace App Guard is authorized and ready to close unapproved GUI apps."
            case .notDetermined:
                appGuardStatus = .requiresAuthorization
                appGuardDetail = "Requires explicit user permission before StudyLock closes unapproved applications."
            case .denied:
                appGuardStatus = .requiresAuthorization
                appGuardDetail = "App Guard authorization was denied. Grant permission in Settings or Session Setup to enable."
            case .revoked:
                appGuardStatus = .requiresAuthorization
                appGuardDetail = "App Guard authorization was revoked. Re-authorize to enforce application restrictions."
            case .unavailable:
                appGuardStatus = .unsupported
                appGuardDetail = "App Guard is unavailable in the current environment."
            }
        }

        let kioskStatus: RestrictionCapabilityStatus = isKioskActive ? .active : .supported

        return [
            RestrictionCapabilityDescriptor(
                kind: .studyBrowserWebsiteRestriction,
                status: browserStatus,
                detail: "Enforces domain allowlists, redirect checks, scheme filtering, and popup controls inside StudyLock's WKWebView.",
                limitationNote: "Applies solely inside StudyLock's built-in browser; does not block websites in Safari, Chrome, Firefox, or Comet."
            ),
            RestrictionCapabilityDescriptor(
                kind: .sessionRestrictionLifecycle,
                status: lifecycleStatus,
                detail: "Transactional activation, idempotent cleanup, and crash/restart recovery via atomic snapshots.",
                limitationNote: "An administrator user can still terminate StudyLock via kill -9 or Activity Monitor Force Quit."
            ),
            RestrictionCapabilityDescriptor(
                kind: .unsandboxedAppGuard,
                status: appGuardStatus,
                detail: appGuardDetail,
                limitationNote: "Reactive enforcement (post-launch termination/hiding); a brief window flash can occur and CLI tools inside an allowed Terminal are not blocked."
            ),
            RestrictionCapabilityDescriptor(
                kind: .foregroundKioskFocus,
                status: kioskStatus,
                detail: "Applies NSApplication.PresentationOptions (.hideDock, .disableProcessSwitching, .disableForceQuit) when StudyLock is foregrounded.",
                limitationNote: "macOS enforces PresentationOptions only while StudyLock is the active foreground application."
            ),
            RestrictionCapabilityDescriptor(
                kind: .systemWideAppShielding,
                status: .unsupported,
                detail: "Apple's FamilyControls (AuthorizationCenter) and ManagedSettings (ShieldSettings) are available only on iOS, iPadOS, and Mac Catalyst—not native macOS desktop targets.",
                limitationNote: "Use a Standard (non-admin) macOS account with System Settings > Screen Time for OS-level app limits."
            ),
            RestrictionCapabilityDescriptor(
                kind: .systemWideWebsiteShielding,
                status: .requiresEntitlement,
                detail: "System-wide filtering across Safari/Chrome/Terminal requires NetworkExtension (NEFilterDataProvider) or MDM.",
                limitationNote: "Requires a paid Apple Developer Program account, provisioning profile, and Apple System Extension approval unavailable in ad-hoc personal builds."
            )
        ]
    }
}
