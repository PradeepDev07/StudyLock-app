import SwiftData
import SwiftUI

struct SettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @Environment(\.modelContext) private var modelContext
    @Query private var preferencesList: [AppPreferences]

    private var preferences: AppPreferences? {
        preferencesList.first
    }

    private var isEditable: Bool {
        coordinator.currentState.isConfigurationEditable
    }

    private var authManager: RestrictionAuthorizationManager {
        coordinator.restrictionEngine.authorizationManager
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            Text("Settings & Capabilities")
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

            if let preferences {
                appearanceAndDefaultsCard(preferences: preferences)
            }

            authorizationCard

            capabilitiesMatrixCard

            recoveryAndPrivacyCard
        }
        .onAppear {
            coordinator.restrictionEngine.refreshCapabilities()
        }
    }

    private func appearanceAndDefaultsCard(preferences: AppPreferences) -> some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                Text("General Preferences")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                HStack {
                    Text("Appearance")
                        .font(StudyLockTypography.bodyMedium)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Spacer()
                    Picker("Appearance", selection: Binding(
                        get: { preferences.preferredAppearance },
                        set: { newValue in
                            preferences.preferredAppearance = newValue
                            preferences.updatedAt = Date()
                            coordinator.saveContext(modelContext)
                        }
                    )) {
                        ForEach(AppearancePreference.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Default Session Duration")
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Text("Used when starting a custom session from the Dashboard.")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }
                    Spacer()
                    Stepper(
                        "\(preferences.defaultDurationMinutes) min",
                        value: Binding(
                            get: { preferences.defaultDurationMinutes },
                            set: { newValue in
                                preferences.defaultDurationMinutes = newValue
                                preferences.updatedAt = Date()
                                coordinator.saveContext(modelContext)
                            }
                        ),
                        in: SessionConfigurationDraft.minimumDurationMinutes...SessionConfigurationDraft.maximumDurationMinutes,
                        step: 5
                    )
                    .disabled(!isEditable)
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Welcome Tour")
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Text("Re-open the first-launch onboarding overview.")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }
                    Spacer()
                    Button("Show Onboarding") {
                        preferences.hasCompletedOnboarding = false
                        preferences.updatedAt = Date()
                        coordinator.saveContext(modelContext)
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                    .disabled(!isEditable)
                }
            }
        }
    }

    private var authorizationCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                HStack {
                    Text("Restriction Authorization")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Spacer()
                    StatusBadge(
                        title: authManager.appGuardAuthorization.displayTitle,
                        systemImage: authManager.appGuardAuthorization == .authorized ? "checkmark.shield.fill" : "hand.raised.fill",
                        tone: authManager.appGuardAuthorization == .authorized ? .success : .warning
                    )
                }

                Text(authManager.explanationText)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)

                HStack(spacing: StudyLockSpacing.sm) {
                    switch authManager.appGuardAuthorization {
                    case .authorized:
                        Button("Revoke App Guard Permission", role: .destructive) {
                            authManager.revokeAppGuardAuthorization()
                        }
                        .buttonStyle(DestructiveActionButtonStyle())
                    case .notDetermined:
                        Button("Authorize App Guard") {
                            authManager.isPresentingAuthorizationPrompt = true
                        }
                        .buttonStyle(PrimaryActionButtonStyle())
                    case .denied, .revoked:
                        Button("Retry Authorization") {
                            authManager.resetForRetry()
                        }
                        .buttonStyle(PrimaryActionButtonStyle())
                    case .unavailable:
                        Text("App Guard is unavailable because App Sandbox is enabled.")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.dangerCrimson)
                    }
                }
            }
        }
    }

    private var capabilitiesMatrixCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                Text("macOS Restriction Capabilities")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                ForEach(coordinator.restrictionEngine.capabilityDescriptors) { capability in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(capability.kind.title)
                                .font(StudyLockTypography.bodyMedium)
                                .foregroundStyle(StudyLockTheme.primaryText)
                            Spacer()
                            StatusBadge(
                                title: capability.status.displayTitle,
                                systemImage: capability.status.isUsable ? "checkmark.circle.fill" : "info.circle",
                                tone: tone(for: capability.status)
                            )
                        }
                        Text("API: \(capability.kind.apiMechanism)")
                            .font(StudyLockTypography.monoCode)
                            .foregroundStyle(StudyLockTheme.tertiaryText)
                        Text(capability.detail)
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                        Text("Limitation: \(capability.limitationNote)")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.tertiaryText)
                    }
                    .padding(.vertical, StudyLockSpacing.xxs)

                    if capability.id != coordinator.restrictionEngine.capabilityDescriptors.last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    private var recoveryAndPrivacyCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                HStack {
                    Text("Recovery, Privacy & System Boundaries")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Spacer()
                    if coordinator.canRetryRestrictionCleanup {
                        Button("Run Restriction Cleanup") {
                            coordinator.retryPendingRestrictionCleanup()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                    }
                }

                Text("• Local-First & Private: Environments, session snapshots, and history stay on your Mac under ~/Library/Application Support/StudyLock/. StudyLock collects no telemetry, browsing content, or administrator passwords.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)

                Text("• Honest Administrator Limits: StudyLock is a normal user-space macOS application. It cannot prevent Force Quit, kill -9, Terminal commands, or account switching while you are logged into an Administrator account. For stronger OS-level limits, study inside a Standard (non-admin) macOS account with System Settings > Screen Time.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
            }
        }
    }

    private func tone(for status: RestrictionCapabilityStatus) -> BadgeTone {
        switch status {
        case .active: .success
        case .supported: .accent
        case .requiresAuthorization, .requiresConfiguration: .warning
        case .unsupported, .requiresEntitlement, .failed: .neutral
        }
    }
}
