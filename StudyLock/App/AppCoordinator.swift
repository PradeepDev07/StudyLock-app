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

    func openNewSession(from preset: SessionPreset? = nil) {
        guard stateMachine.currentState.isConfigurationEditable else { return }

        if let preset {
            sessionDraft = preset.toDraft()
        } else {
            sessionDraft = SessionConfigurationDraft()
        }

        if stateMachine.currentState == .idle || stateMachine.currentState == .unlocked {
            try? stateMachine.transition(to: .configuring, reason: "Opened session setup")
        }
        selectedSection = .sessionSetup
    }

    func cancelConfiguration() {
        guard stateMachine.currentState == .configuring else { return }
        try? stateMachine.transition(to: .idle, reason: "Cancelled configuration")
        selectedSection = .dashboard
    }

    func completeOnboarding(preferences: AppPreferences?, context: ModelContext) {
        preferences?.hasCompletedOnboarding = true
        preferences?.updatedAt = Date()
        try? context.save()
    }
}
