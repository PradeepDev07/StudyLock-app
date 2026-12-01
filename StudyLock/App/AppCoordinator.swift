import Foundation
import Observation
import SwiftData

enum AppNavigationSection: String, CaseIterable, Identifiable, Sendable {
    case dashboard
    case activeSession
    case sessionSetup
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
        case .presets: "Presets"
        case .browser: "Restricted Browser"
        case .history: "History"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .activeSession: "timer"
        case .sessionSetup: "plus.circle"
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
    var sessionDraft = SessionConfigurationDraft()
    var lastErrorMessage: String?
    var showingQuitBlockedNotice = false
    var allowDevelopmentQuit = false

    private var presentedCompletedSessionID: UUID?

    init(sessionEngine: SessionEngine) {
        self.sessionEngine = sessionEngine
        sessionEngine.onSessionCompleted = { [weak self] completedSession in
            self?.handleSessionCompleted(completedSession)
        }
    }

    var displayedErrorMessage: String? {
        lastErrorMessage ?? sessionEngine.lastError?.localizedDescription
    }

    var canRetryPendingCompletion: Bool {
        sessionEngine.hasActiveSession && sessionEngine.remainingSeconds <= 0 && sessionEngine.lastError != nil
    }

    var currentState: SessionState {
        sessionEngine.currentState
    }

    var isSessionLocked: Bool {
        sessionEngine.hasActiveSession || sessionEngine.currentState.isLocked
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

    func performLaunchRecovery() {
        let outcome = sessionEngine.recoverOnLaunch()
        switch outcome {
        case .restoredActive, .completedExpired:
            selectedSection = .activeSession
        case let .failed(error):
            lastErrorMessage = error.localizedDescription
        case .none, .recoveredFromInvalidSnapshot:
            break
        }
    }

    func openNewSession(from preset: SessionPreset? = nil, preferences: AppPreferences? = nil) {
        guard !sessionEngine.hasActiveSession else {
            selectedSection = .activeSession
            return
        }
        guard sessionEngine.currentState.isConfigurationEditable else { return }

        if let preset {
            sessionDraft = preset.toDraft()
        } else {
            let clampedDuration = min(
                SessionConfigurationDraft.maximumDurationMinutes,
                max(
                    SessionConfigurationDraft.minimumDurationMinutes,
                    preferences?.defaultDurationMinutes ?? 60
                )
            )
            sessionDraft = SessionConfigurationDraft(
                durationMinutes: clampedDuration,
                strictness: preferences?.defaultStrictness ?? .standardMultiApp
            )
        }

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
        }
    }

    func cancelConfiguration() {
        guard sessionEngine.currentState.isConfigurationEditable else { return }
        sessionEngine.cancelConfiguration()
        sessionDraft = SessionConfigurationDraft()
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

    func retryPendingCompletion() {
        do {
            _ = try sessionEngine.retryPendingCompletion()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func dismissError() {
        lastErrorMessage = nil
        sessionEngine.clearLastError()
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
        selectedSection = goToHistory ? .history : .dashboard
    }

    private func handleSessionCompleted(_ session: StudySessionRecord) {
        guard presentedCompletedSessionID != session.sessionID else { return }
        presentedCompletedSessionID = session.sessionID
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
