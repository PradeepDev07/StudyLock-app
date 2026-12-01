import Foundation
import Observation
import SwiftData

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
    let sessionEngine: SessionEngine
    let restrictionEngine: RestrictionEngine
    let browserViewModel: StudyBrowserViewModel
    let environmentRepository: (any StudyEnvironmentProviding)?
    let applicationCatalog: ApplicationCatalogService

    var environments: [StudyEnvironmentConfiguration] = []
    var selectedEnvironmentID: UUID?
    var sessionDraft = SessionConfigurationDraft()
    var lastErrorMessage: String?
    var showingQuitBlockedNotice = false
    var allowControlledQuit = false

    private var presentedCompletedSessionID: UUID?

    init(
        sessionEngine: SessionEngine,
        restrictionEngine: RestrictionEngine? = nil,
        browserViewModel: StudyBrowserViewModel? = nil,
        environmentRepository: (any StudyEnvironmentProviding)? = nil,
        applicationCatalog: ApplicationCatalogService = ApplicationCatalogService()
    ) {
        let resolvedBrowser = browserViewModel ?? StudyBrowserViewModel()
        let resolvedRestrictions = restrictionEngine ?? RestrictionEngine(browserViewModel: resolvedBrowser)

        self.sessionEngine = sessionEngine
        self.restrictionEngine = resolvedRestrictions
        self.browserViewModel = resolvedBrowser
        self.environmentRepository = environmentRepository
        self.applicationCatalog = applicationCatalog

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
        restrictionEngine.currentState == .recoveryRequired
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

    func handleSectionSelectionChanged(to section: AppNavigationSection) {
        if section == .sessionSetup {
            if sessionEngine.hasActiveSession {
                selectedSection = .activeSession
                return
            }
            sessionEngine.enterConfiguration()
        } else if section == .browser {
            syncBrowserPreviewIfIdle()
        }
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

    func cancelActiveSession() {
        do {
            _ = try sessionEngine.cancelActiveSession()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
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
        selectedSection = goToHistory ? .history : .dashboard
    }

    func openStudyBrowser() {
        syncBrowserPreviewIfIdle()
        selectedSection = .browser
        if browserViewModel.currentURL == nil {
            browserViewModel.openHomepageOrFirstAllowedSite()
        }
    }

    func syncBrowserPreviewIfIdle() {
        guard !sessionEngine.hasActiveSession else { return }
        if let env = activeOrSelectedEnvironment {
            browserViewModel.updateConfiguration(
                allowedWebsites: env.allowedWebsites,
                browserSettings: env.browserSettings,
                isEnforcingAllowlist: env.restrictionPolicy.enforceBrowserAllowlist,
                scopeName: "\(env.name) (Preview)",
                isSessionSnapshotLocked: false
            )
        } else {
            browserViewModel.updateConfiguration(
                allowedWebsites: sessionDraft.allowedWebsites,
                browserSettings: sessionDraft.effectiveBrowserSettings,
                isEnforcingAllowlist: sessionDraft.effectiveRestrictionPolicy.enforceBrowserAllowlist,
                scopeName: "Draft Preview",
                isSessionSnapshotLocked: false
            )
        }
    }

    private func handleSessionCompleted(_ session: StudySessionRecord) {
        guard presentedCompletedSessionID != session.sessionID else { return }
        presentedCompletedSessionID = session.sessionID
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
