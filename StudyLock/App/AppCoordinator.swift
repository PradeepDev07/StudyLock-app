import AppKit
import Foundation
import Observation
import SwiftData
import SwiftUI

@MainActor
struct GuardianPromptRequest: Identifiable {
    let id = UUID()
    let action: ProtectedGuardianAction
    let sessionID: UUID?
    let onAuthorized: @MainActor (GuardianAuthorizationOutcome) -> Void
}

enum SidebarColumnState: String, Equatable, Sendable {
    case expanded
    case collapsed
}

enum AppNavigationSection: String, CaseIterable, Identifiable, Sendable {
    case dashboard
    case activeSession
    case sessionSetup
    case environments
    case presets
    case browser
    case history
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .activeSession: "Active Session"
        case .sessionSetup: "New Session"
        case .environments: "Environments"
        case .presets: "Presets"
        case .browser: "Study Browser"
        case .history: "History"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .activeSession: "timer"
        case .sessionSetup: "plus.circle"
        case .environments: "square.stack.3d.up"
        case .presets: "slider.horizontal.3"
        case .browser: "globe"
        case .history: "clock.arrow.circlepath"
        case .settings: "gearshape"
        }
    }
}

@MainActor
@Observable
final class AppCoordinator {
    var selectedSection: AppNavigationSection = .dashboard
    var sidebarColumnState: SidebarColumnState = .expanded
    private(set) var isBrowserImmersive: Bool = false
    private(set) var isBrowserWorkspaceFullscreen: Bool = false
    private(set) var isNativeFullscreen: Bool = false
    private(set) var isPreviewAllowlistEnabled: Bool = false
    private var sidebarStateBeforeImmersive: SidebarColumnState?

    let sessionEngine: SessionEngine
    let restrictionEngine: RestrictionEngine
    let browserController: BrowserController
    let environmentRepository: (any StudyEnvironmentProviding)?
    let applicationCatalog: ApplicationCatalogService
    let guardianService: GuardianAuthorizationService
    let integrityService: SessionIntegrityService
    let auditLog: SecurityAuditLog
    let watchdogService: (any WatchdogControlling)?
    let themeManager: ThemeManager

    var environments: [StudyEnvironmentConfiguration] = []
    var selectedEnvironmentID: UUID?
    var sessionDraft = SessionConfigurationDraft()
    var lastErrorMessage: String?
    var showingQuitBlockedNotice = false
    var allowControlledQuit = false
    var pendingGuardianPrompt: GuardianPromptRequest?
    var isCommandPalettePresented = false

    private var presentedCompletedSessionID: UUID?

    init(
        sessionEngine: SessionEngine,
        restrictionEngine: RestrictionEngine? = nil,
        browserController: BrowserController? = nil,
        environmentRepository: (any StudyEnvironmentProviding)? = nil,
        applicationCatalog: ApplicationCatalogService = ApplicationCatalogService(),
        guardianService: GuardianAuthorizationService? = nil,
        integrityService: SessionIntegrityService? = nil,
        auditLog: SecurityAuditLog? = nil,
        watchdogService: (any WatchdogControlling)? = nil,
        themeManager: ThemeManager? = nil
    ) {
        let sessionRestrictions = sessionEngine.restrictionEngine
        let resolvedBrowser = browserController
            ?? restrictionEngine?.browserController
            ?? sessionRestrictions?.browserController
            ?? BrowserController()
        let resolvedRestrictions = restrictionEngine
            ?? sessionRestrictions
            ?? RestrictionEngine(browserController: resolvedBrowser)
        precondition(
            resolvedRestrictions.browserController === resolvedBrowser,
            "AppCoordinator and RestrictionEngine must share one BrowserController."
        )
        let resolvedIntegrity = integrityService ?? SessionIntegrityService()
        let resolvedAudit = auditLog ?? SecurityAuditLog(integrityService: resolvedIntegrity)
        let resolvedGuardian = guardianService ?? GuardianAuthorizationService(
            auditLog: resolvedAudit,
            integrityService: resolvedIntegrity
        )

        self.sessionEngine = sessionEngine
        self.restrictionEngine = resolvedRestrictions
        self.browserController = resolvedBrowser
        self.environmentRepository = environmentRepository
        self.applicationCatalog = applicationCatalog
        self.guardianService = resolvedGuardian
        self.integrityService = resolvedIntegrity
        self.auditLog = resolvedAudit
        self.watchdogService = watchdogService
        self.themeManager = themeManager ?? ThemeManager()

        sessionEngine.onSessionCompleted = { [weak self] completedSession in
            self?.handleSessionCompleted(completedSession)
        }
        reloadEnvironments()
    }

    var displayedErrorMessage: String? {
        lastErrorMessage
            ?? sessionEngine.lastError?.localizedDescription
            ?? restrictionEngine.lastError?.localizedDescription
    }

    var canRetryPendingCompletion: Bool {
        sessionEngine.hasActiveSession && sessionEngine.remainingSeconds <= 0 && sessionEngine.lastError != nil
    }

    var canRetryRestrictionCleanup: Bool {
        restrictionEngine.currentState == .recoveryRequired || restrictionEngine.currentState == .deactivationFailed
    }

    var currentState: SessionState {
        sessionEngine.currentState
    }

    var isSessionLocked: Bool {
        sessionEngine.hasActiveSession || sessionEngine.currentState.isLocked
    }

    var activeOrSelectedEnvironment: StudyEnvironmentConfiguration? {
        if let selectedID = selectedEnvironmentID,
           let matched = environments.first(where: { $0.id == selectedID }) {
            return matched
        }
        return environments.first(where: \.isDefault) ?? environments.first
    }

    var visibleSidebarSections: [AppNavigationSection] {
        AppNavigationSection.allCases.filter { section in
            switch section {
            case .activeSession:
                sessionEngine.hasActiveSession || sessionEngine.lastCompletedSession != nil
            case .sessionSetup:
                !sessionEngine.hasActiveSession
            default:
                true
            }
        }
    }

    func reloadEnvironments() {
        guard let environmentRepository else { return }
        do {
            let loaded = try environmentRepository.fetchAll()
            environments = loaded
            if let currentID = selectedEnvironmentID, loaded.contains(where: { $0.id == currentID }) {
                selectedEnvironmentID = currentID
            } else {
                selectedEnvironmentID = loaded.first(where: \.isDefault)?.id ?? loaded.first?.id
            }
            syncBrowserPreviewIfIdle()
        } catch {
            lastErrorMessage = "Failed loading study environments: \(error.localizedDescription)"
        }
    }

    func selectEnvironment(_ environment: StudyEnvironmentConfiguration, applyToDraft: Bool = true) {
        selectedEnvironmentID = environment.id
        if applyToDraft && currentState.isConfigurationEditable {
            let preservedDuration = sessionDraft.durationMinutes
            let preservedGoal = sessionDraft.goal
            sessionDraft = environment.toSessionDraft(
                durationMinutes: preservedDuration,
                goalOverride: preservedGoal.isEmpty ? environment.summary : preservedGoal
            )
        }
        syncBrowserPreviewIfIdle()
    }

    func performLaunchRecovery() {
        let outcome = sessionEngine.recoverOnLaunch()
        switch outcome {
        case .restoredActive, .completedExpired:
            selectedSection = .activeSession
        case let .failed(error):
            lastErrorMessage = error.localizedDescription
        case .none, .recoveredFromInvalidSnapshot:
            syncBrowserPreviewIfIdle()
        }
    }

    func openNewSession(from preset: SessionPreset? = nil, preferences: AppPreferences? = nil) {
        guard !sessionEngine.hasActiveSession else {
            selectedSection = .activeSession
            return
        }
        guard sessionEngine.currentState.isConfigurationEditable else { return }

        let defaultDuration = min(
            SessionConfigurationDraft.maximumDurationMinutes,
            max(
                SessionConfigurationDraft.minimumDurationMinutes,
                preferences?.defaultDurationMinutes ?? 60
            )
        )

        if let preset {
            sessionDraft = preset.toDraft()
            sessionDraft.restrictionPolicy = RestrictionPolicy.fromStrictness(preset.strictness)
        } else if let env = activeOrSelectedEnvironment {
            sessionDraft = env.toSessionDraft(durationMinutes: defaultDuration)
        } else {
            let defaultStrictness = preferences?.defaultStrictness ?? .standardMultiApp
            sessionDraft = SessionConfigurationDraft(
                durationMinutes: defaultDuration,
                strictness: defaultStrictness,
                restrictionPolicy: RestrictionPolicy.fromStrictness(defaultStrictness)
            )
        }

        sessionDraft.hasScheduledStart = false
        sessionEngine.enterConfiguration()
        selectedSection = .sessionSetup
    }

    func openNewSession(from environment: StudyEnvironmentConfiguration, preferences: AppPreferences? = nil) {
        guard !sessionEngine.hasActiveSession else {
            selectedSection = .activeSession
            return
        }
        guard sessionEngine.currentState.isConfigurationEditable else { return }

        let defaultDuration = min(
            SessionConfigurationDraft.maximumDurationMinutes,
            max(
                SessionConfigurationDraft.minimumDurationMinutes,
                preferences?.defaultDurationMinutes ?? 60
            )
        )
        selectedEnvironmentID = environment.id
        sessionDraft = environment.toSessionDraft(durationMinutes: defaultDuration)
        sessionDraft.hasScheduledStart = false
        sessionEngine.enterConfiguration()
        selectedSection = .sessionSetup
    }

    @MainActor
    func navigate(to section: AppNavigationSection) {
        if section != .browser && isBrowserImmersive {
            exitBrowserImmersive(restoreSidebar: true)
        }

        let targetSection: AppNavigationSection = (section == .sessionSetup && sessionEngine.hasActiveSession)
            ? .activeSession
            : section

        if targetSection == .sessionSetup {
            sessionEngine.enterConfiguration()
        } else if targetSection == .browser {
            syncBrowserPreviewIfIdle()
        }

        if selectedSection != targetSection {
            selectedSection = targetSection
        }
    }

    func handleSectionSelectionChanged(to section: AppNavigationSection) {
        navigate(to: section)
    }

    func setPreviewAllowlistEnabled(_ enabled: Bool) {
        guard !isSessionLocked,
              !browserController.isSessionSnapshotLocked,
              !restrictionEngine.browserProvider.isActive else {
            return
        }
        guard isPreviewAllowlistEnabled != enabled else {
            syncBrowserPreviewIfIdle()
            return
        }
        isPreviewAllowlistEnabled = enabled
        syncBrowserPreviewIfIdle()
    }

    func setSidebarColumnState(_ newState: SidebarColumnState) {
        sidebarColumnState = newState
        // If user explicitly re-expands the sidebar via native controls while immersive,
        // keep sidebar expanded and exit immersive mode without snapping sidebar closed.
        if isBrowserImmersive && newState == .expanded {
            isBrowserImmersive = false
            sidebarStateBeforeImmersive = nil
        }
    }

    static func resolvedSidebarState(
        for visibility: NavigationSplitViewVisibility,
        isBrowserImmersive: Bool,
        currentState: SidebarColumnState
    ) -> SidebarColumnState? {
        if visibility == .detailOnly {
            return .collapsed
        }
        if visibility == .automatic {
            if isBrowserImmersive && currentState == .collapsed {
                return nil
            }
            return currentState
        }
        if visibility == .all {
            return .expanded
        }
        return currentState
    }

    func toggleSidebarVisibility() {
        setSidebarColumnState(sidebarColumnState == .expanded ? .collapsed : .expanded)
    }

    func enterBrowserImmersive() {
        selectedSection = .browser
        guard !isBrowserImmersive else { return }
        sidebarStateBeforeImmersive = sidebarColumnState
        sidebarColumnState = .collapsed
        isBrowserImmersive = true
    }

    func exitBrowserImmersive(restoreSidebar: Bool = true) {
        guard isBrowserImmersive else { return }
        isBrowserImmersive = false
        if restoreSidebar {
            sidebarColumnState = sidebarStateBeforeImmersive ?? .expanded
        }
        sidebarStateBeforeImmersive = nil
    }

    func toggleBrowserImmersive() {
        if isBrowserImmersive {
            exitBrowserImmersive(restoreSidebar: true)
        } else {
            enterBrowserImmersive()
        }
    }

    func toggleBrowserWorkspaceFullscreen() {
        isBrowserWorkspaceFullscreen.toggle()
    }

    func setNativeFullscreen(_ active: Bool) {
        isNativeFullscreen = active
    }

    func toggleNativeWindowFullscreen(window: NSWindow? = nil) {
        let target = window
            ?? NSApp.keyWindow
            ?? NSApp.mainWindow
            ?? NSApp.windows.first(where: { $0.isVisible })
        target?.toggleFullScreen(nil)
    }

    func cancelConfiguration() {
        guard sessionEngine.currentState.isConfigurationEditable else { return }
        sessionEngine.cancelConfiguration()
        sessionDraft = SessionConfigurationDraft()
        syncBrowserPreviewIfIdle()
        selectedSection = .dashboard
    }

    func startSession(durationSecondsOverride: TimeInterval? = nil) {
        do {
            _ = try sessionEngine.startSession(
                from: sessionDraft,
                durationSecondsOverride: durationSecondsOverride
            )
            lastErrorMessage = nil
            selectedSection = .activeSession
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func startExplicitlyUnrestrictedSession(durationSecondsOverride: TimeInterval? = nil) {
        var unrestrictedDraft = sessionDraft
        unrestrictedDraft.restrictionPolicy = RestrictionPolicy(
            preset: .custom,
            enforceBrowserAllowlist: false,
            enforceAppGuard: false,
            blockExternalBrowsers: false,
            enableForegroundKioskOptions: false,
            allowEarlyCancellation: true
        )
        do {
            _ = try sessionEngine.startSession(
                from: unrestrictedDraft,
                durationSecondsOverride: durationSecondsOverride
            )
            lastErrorMessage = nil
            selectedSection = .activeSession
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func cancelActiveSession(guardianOutcome: GuardianAuthorizationOutcome? = nil) {
        do {
            _ = try sessionEngine.cancelActiveSession(guardianOutcome: guardianOutcome)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func requestProtectedAction(
        _ action: ProtectedGuardianAction,
        requireEvenIfUnlocked: Bool = false,
        onAuthorized: @escaping @MainActor (GuardianAuthorizationOutcome) -> Void
    ) {
        let shouldGate = guardianService.isConfigured && (isSessionLocked || requireEvenIfUnlocked)
        if shouldGate {
            pendingGuardianPrompt = GuardianPromptRequest(
                action: action,
                sessionID: sessionEngine.activeSession?.sessionID,
                onAuthorized: onAuthorized
            )
        } else {
            onAuthorized(GuardianAuthorizationOutcome(authorized: true, action: action, authorizedAt: Date()))
        }
    }

    func requestCancelActiveSession() {
        requestProtectedAction(.endSessionEarly) { [weak self] outcome in
            self?.cancelActiveSession(guardianOutcome: outcome)
        }
    }

    func requestCancelAndQuit() {
        requestProtectedAction(.endSessionEarly) { [weak self] outcome in
            guard let self else { return }
            self.cancelActiveSession(guardianOutcome: outcome)
            if !self.isSessionLocked {
                self.allowControlledQuit = true
                NSApplication.shared.terminate(nil)
            }
        }
    }

    func requestRevokeAppGuardPermission() {
        requestProtectedAction(.disableRestriction) { [weak self] _ in
            self?.restrictionEngine.authorizationManager.revokeAppGuardAuthorization()
            self?.restrictionEngine.refreshCapabilities()
        }
    }

    func requestResetUncertainSession() {
        requestProtectedAction(.resetUncertainRecovery) { [weak self] outcome in
            guard let self else { return }
            do {
                try self.sessionEngine.resetUncertainSession(guardianOutcome: outcome)
                self.lastErrorMessage = nil
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    func retryPendingCompletion() {
        do {
            _ = try sessionEngine.retryPendingCompletion()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func retryPendingRestrictionCleanup() {
        do {
            try sessionEngine.retryPendingRestrictionCleanup()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func dismissError() {
        lastErrorMessage = nil
        sessionEngine.clearLastError()
        restrictionEngine.clearErrors()
    }

    func endSessionEarlyInDevelopment() {
        do {
            _ = try sessionEngine.completeActiveSession(reason: .endedEarlyInDevelopment)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func dismissCompletedSession(goToHistory: Bool = false) {
        sessionEngine.clearCompletedBanner()
        sessionDraft = SessionConfigurationDraft()
        syncBrowserPreviewIfIdle()
        navigate(to: goToHistory ? .history : .dashboard)
    }

    func openStudyBrowser() {
        navigate(to: .browser)
        if browserController.currentURL == nil && browserController.isEnforcingAllowlist {
            if browserController.browserSettings.validatedHomepageURL != nil {
                browserController.openHomepage()
            } else if let first = browserController.allowedWebsites.first {
                browserController.openAllowedWebsite(first)
            }
        }
    }

    func syncBrowserPreviewIfIdle() {
        guard !sessionEngine.hasActiveSession,
              !sessionEngine.currentState.isLocked,
              !restrictionEngine.browserProvider.isActive,
              !browserController.isSessionSnapshotLocked else {
            return
        }
        if let env = activeOrSelectedEnvironment {
            let effectivePreview = isPreviewAllowlistEnabled && env.restrictionPolicy.enforceBrowserAllowlist
            browserController.configureIdle(
                allowedWebsites: env.allowedWebsites,
                browserSettings: env.browserSettings,
                previewAllowlistEnabled: effectivePreview,
                scopeName: "\(env.name) (Preview)"
            )
        } else {
            let effectivePreview = isPreviewAllowlistEnabled && sessionDraft.effectiveRestrictionPolicy.enforceBrowserAllowlist
            browserController.configureIdle(
                allowedWebsites: sessionDraft.allowedWebsites,
                browserSettings: sessionDraft.effectiveBrowserSettings,
                previewAllowlistEnabled: effectivePreview,
                scopeName: "Draft Preview"
            )
        }
    }

    private func handleSessionCompleted(_ session: StudySessionRecord) {
        guard presentedCompletedSessionID != session.sessionID else { return }
        presentedCompletedSessionID = session.sessionID
        if isBrowserImmersive {
            exitBrowserImmersive(restoreSidebar: true)
        }
        syncBrowserPreviewIfIdle()
        selectedSection = .activeSession
    }

    func completeOnboarding(preferences: AppPreferences?, context: ModelContext) {
        preferences?.hasCompletedOnboarding = true
        preferences?.updatedAt = Date()
        saveContext(context)
    }

    func saveContext(_ context: ModelContext) {
        do {
            try context.save()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }
}
