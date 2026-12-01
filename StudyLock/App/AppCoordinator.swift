import Foundation
import Observation
import SwiftData

enum AppNavigationSection: String, CaseIterable, Identifiable, Sendable {
    case dashboard
    case sessionSetup
    case presets
    case browser
    case history
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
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
    private(set) var stateMachine = SessionStateMachine(initialState: .idle)
    var sessionDraft = SessionConfigurationDraft()
    var lastErrorMessage: String?
    var showingQuitBlockedNotice = false

    var currentState: SessionState {
        stateMachine.currentState
    }

    var isSessionLocked: Bool {
        stateMachine.currentState.isLocked
    }

    func openNewSession(from preset: SessionPreset? = nil, preferences: AppPreferences? = nil) {
        guard stateMachine.currentState.isConfigurationEditable else { return }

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

        enterConfiguringState(reason: "Opened session setup")
        selectedSection = .sessionSetup
    }

    func handleSectionSelectionChanged(to section: AppNavigationSection) {
        if section == .sessionSetup {
            enterConfiguringState(reason: "Selected session setup")
        }
    }

    func cancelConfiguration() {
        guard stateMachine.currentState.isConfigurationEditable else { return }
        if stateMachine.currentState == .configuring {
            performTransition(to: .idle, reason: "Cancelled configuration")
        }
        sessionDraft = SessionConfigurationDraft()
        selectedSection = .dashboard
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

    private func enterConfiguringState(reason: String) {
        if stateMachine.currentState == .idle || stateMachine.currentState == .unlocked {
            performTransition(to: .configuring, reason: reason)
        }
    }

    private func performTransition(to nextState: SessionState, reason: String) {
        do {
            _ = try stateMachine.transition(to: nextState, reason: reason)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }
}
