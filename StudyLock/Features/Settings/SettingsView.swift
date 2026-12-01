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

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            Text("Settings")
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

            if let preferences {
                appearanceAndDefaultsCard(preferences: preferences)
                securityAndLimitationsCard(preferences: preferences)
            } else {
                CardContainer {
                    EmptyStateView(
                        title: "Preferences Unavailable",
                        message: "App preferences have not finished initializing.",
                        systemImage: "gearshape"
                    )
                }
            }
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
                        Text("Default Strictness Profile")
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Text("Applied to newly created custom sessions.")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }
                    Spacer()
                    Picker("Default Strictness", selection: Binding(
                        get: { preferences.defaultStrictness },
                        set: { newValue in
                            preferences.defaultStrictness = newValue
                            preferences.updatedAt = Date()
                            coordinator.saveContext(modelContext)
                        }
                    )) {
                        ForEach(StrictnessLevel.allCases) { level in
                            Text(level.shortLabel).tag(level)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                    .disabled(!isEditable)
                }

                Divider()

                Toggle(isOn: Binding(
                    get: { preferences.blockExternalBrowsersByDefault },
                    set: { newValue in
                        preferences.blockExternalBrowsersByDefault = newValue
                        preferences.updatedAt = Date()
                        coordinator.saveContext(modelContext)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Block External Browsers by Default (Enforced in Phase 5)")
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Text("Saved preference for Phase 5 App Guard: disallow Safari, Chrome, Firefox, Arc, Brave, Edge, and Comet unless explicitly added.")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }
                }
                .disabled(!isEditable)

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

    private func securityAndLimitationsCard(preferences: AppPreferences) -> some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                Text("Guardian & System Architecture Status")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                HStack {
                    Text("Guardian Exit Protection")
                        .font(StudyLockTypography.bodyMedium)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Spacer()
                    StatusBadge(title: "Phase 4", systemImage: "key.fill", tone: .neutral)
                }

                HStack {
                    Text("App Guard (Unsandboxed NSWorkspace)")
                        .font(StudyLockTypography.bodyMedium)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Spacer()
                    StatusBadge(title: "Phase 5", systemImage: "macwindow.badge.plus", tone: .neutral)
                }

                Divider()

                Text("Note: StudyLock operates as an unsandboxed personal macOS app. For maximum lockdown resistance against admin terminal/force-quit bypasses, run study sessions from a Standard (non-admin) macOS account with macOS Screen Time enabled.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
            }
        }
    }
}
