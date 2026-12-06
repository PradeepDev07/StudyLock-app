import SwiftData
import SwiftUI

struct SettingsView: View {
    @Bindable var coordinator: AppCoordinator
    @Environment(\.modelContext) private var modelContext
    @Query private var preferencesList: [AppPreferences]

    @State private var showingGuardianSetup = false
    @State private var isRegeneratingRecoveryOnly = false
    @State private var showingChangePassword = false
    @State private var showingRemoveGuardian = false
    @State private var showingAuditLog = false
    @State private var settingsErrorMessage: String?
    @State private var settingsSuccessMessage: String?

    private var preferences: AppPreferences? {
        preferencesList.first
    }

    private var isEditable: Bool {
        coordinator.currentState.isConfigurationEditable
    }

    private var authManager: RestrictionAuthorizationManager {
        coordinator.restrictionEngine.authorizationManager
    }

    private var guardian: GuardianAuthorizationService {
        coordinator.guardianService
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            PageHeader(
                "Preferences",
                title: "Settings, security & capabilities.",
                subtitle: "Control how StudyLock protects a session, how it looks, and what it is allowed to do on this Mac."
            )

            if let settingsSuccessMessage {
                CardContainer(padding: StudyLockSpacing.sm) {
                    HStack {
                        Label(settingsSuccessMessage, systemImage: "checkmark.circle.fill")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.activeEmerald)
                        Spacer()
                        Button("Dismiss") { self.settingsSuccessMessage = nil }
                            .buttonStyle(SecondaryActionButtonStyle())
                    }
                }
            }

            if let settingsErrorMessage {
                CardContainer(padding: StudyLockSpacing.sm) {
                    HStack {
                        Label(settingsErrorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.dangerCrimson)
                        Spacer()
                        Button("Dismiss") { self.settingsErrorMessage = nil }
                            .buttonStyle(SecondaryActionButtonStyle())
                    }
                }
            }

            if let preferences {
                appearanceAndDefaultsCard(preferences: preferences)
            }

            guardianSecurityCard

            if let preferences {
                watchdogCard(preferences: preferences)
            }

            authorizationCard

            auditTrailCard

            capabilitiesMatrixCard

            recoveryAndPrivacyCard
        }
        .onAppear {
            coordinator.restrictionEngine.refreshCapabilities()
            guardian.refreshConfigurationStatus()
            coordinator.auditLog.loadAndVerify()
        }
        .sheet(isPresented: $showingGuardianSetup) {
            GuardianSetupSheet(
                guardianService: guardian,
                isRegeneratingRecoveryOnly: isRegeneratingRecoveryOnly
            ) {
                settingsSuccessMessage = isRegeneratingRecoveryOnly
                    ? "Recovery key regenerated and verified."
                    : "Guardian authorization configured and verified."
                settingsErrorMessage = nil
            }
            .preferredColorScheme(coordinator.themeManager.preferredColorScheme)
            .tint(StudyLockTheme.primaryAccent)
        }
        .sheet(isPresented: $showingChangePassword) {
            ChangeGuardianPasswordSheet(guardianService: guardian) {
                settingsSuccessMessage = "Guardian password updated."
                settingsErrorMessage = nil
            }
            .preferredColorScheme(coordinator.themeManager.preferredColorScheme)
            .tint(StudyLockTheme.primaryAccent)
        }
        .sheet(isPresented: $showingRemoveGuardian) {
            RemoveGuardianSheet(
                guardianService: guardian,
                isSessionLocked: coordinator.isSessionLocked
            ) {
                settingsSuccessMessage = "Guardian credentials removed from Keychain."
                settingsErrorMessage = nil
            }
            .preferredColorScheme(coordinator.themeManager.preferredColorScheme)
            .tint(StudyLockTheme.primaryAccent)
        }
        .sheet(isPresented: $showingAuditLog) {
            AuditLogView(auditLog: coordinator.auditLog)
                .preferredColorScheme(coordinator.themeManager.preferredColorScheme)
                .tint(StudyLockTheme.primaryAccent)
        }
    }

    private func appearanceAndDefaultsCard(preferences: AppPreferences) -> some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                Text("General Preferences")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: StudyLockSpacing.md) {
                        appearanceLabelStack
                        Spacer(minLength: StudyLockSpacing.sm)
                        appearanceSegmentedPicker(preferences: preferences)
                    }

                    VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                        appearanceLabelStack
                        appearanceSegmentedPicker(preferences: preferences)
                    }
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

    private var guardianSecurityCard: some View {
        let pwdLimit = guardian.passwordRateLimitStatus()
        let recLimit = guardian.recoveryRateLimitStatus()

        return CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: StudyLockSpacing.md) {
                        Text("Guardian Authorization & Recovery")
                            .font(StudyLockTypography.sectionTitle)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Spacer()
                        guardianConfigBadge
                    }

                    VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                        Text("Guardian Authorization & Recovery")
                            .font(StudyLockTypography.sectionTitle)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        guardianConfigBadge
                    }
                }

                Text("Credentials are hashed with PBKDF2-HMAC-SHA256 (310,000 iterations, 32-byte random salt) and stored as verifiers in the Legacy macOS Keychain. Plaintext passwords and recovery keys are never stored.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
                    StatusBadge(
                        title: guardian.hasRecoveryKey ? "Recovery Key Verified" : "No Recovery Key",
                        systemImage: "key.fill",
                        tone: guardian.hasRecoveryKey ? .brand : .neutral
                    )

                    StatusBadge(
                        title: pwdLimit.isLockedOut
                            ? "Password Cooldown: \(Int(ceil(pwdLimit.remainingCooldownSeconds)))s"
                            : "Rate Limit: \(pwdLimit.freeAttemptsRemaining)/3 free attempts",
                        systemImage: "clock.badge.exclamationmark",
                        tone: pwdLimit.isLockedOut ? .danger : .neutral
                    )

                    if recLimit.failedAttempts > 0 {
                        StatusBadge(
                            title: recLimit.isLockedOut
                                ? "Recovery Cooldown: \(Int(ceil(recLimit.remainingCooldownSeconds)))s"
                                : "Recovery failures: \(recLimit.failedAttempts)",
                            systemImage: "key.viewfinder",
                            tone: recLimit.isLockedOut ? .danger : .warning
                        )
                    }
                }

                Text("Rate-limit policy: 3 free attempts, then progressive cooldowns (30s -> 60s -> 180s -> 300s max for password; 60s -> 180s -> 600s max for recovery key). Never permanently locks you out.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)

                WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.sm, verticalSpacing: StudyLockSpacing.xs) {
                    if !guardian.isConfigured {
                        Button("Set Up Guardian Protection") {
                            isRegeneratingRecoveryOnly = false
                            guardian.cancelPendingSetup()
                            showingGuardianSetup = true
                        }
                        .buttonStyle(PrimaryActionButtonStyle())
                    } else {
                        Button("Change Password") {
                            showingChangePassword = true
                        }
                        .buttonStyle(SecondaryActionButtonStyle())

                        Button("Regenerate Recovery Key") {
                            isRegeneratingRecoveryOnly = true
                            guardian.cancelPendingSetup()
                            showingGuardianSetup = true
                        }
                        .buttonStyle(SecondaryActionButtonStyle())

                        Button("Remove Guardian", role: .destructive) {
                            showingRemoveGuardian = true
                        }
                        .buttonStyle(DestructiveActionButtonStyle())
                        .disabled(coordinator.isSessionLocked)
                    }
                }
            }
        }
    }

    private func watchdogCard(preferences: AppPreferences) -> some View {
        let watchdogStatus = coordinator.watchdogService?.status
        let protectionFailed = watchdogStatus?.lastError != nil

        return CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                HStack {
                    Text("Force-Quit Protection (LaunchAgent)")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Spacer()
                    if protectionFailed {
                        StatusBadge(
                            title: "Protection Error",
                            systemImage: "exclamationmark.triangle.fill",
                            tone: .warning
                        )
                    } else if watchdogStatus?.isArmed == true {
                        StatusBadge(
                            title: "Armed (Locked Session)",
                            systemImage: "bolt.shield.fill",
                            tone: .brand
                        )
                    } else if watchdogStatus?.isEnabled == true {
                        StatusBadge(
                            title: "Installed (Idle)",
                            systemImage: "arrow.clockwise.circle.fill",
                            tone: .accent
                        )
                    } else {
                        StatusBadge(
                            title: "Session-Only (Auto)",
                            systemImage: "lock.shield",
                            tone: .neutral
                        )
                    }
                }

                Text("macOS Force Quit sends SIGKILL, so no app can intercept it with a normal quit handler. While a session is locked, StudyLock automatically installs and arms a transparent LaunchAgent at ~/Library/LaunchAgents/com.studylock.watchdog.plist. If StudyLock is force-quit or crashes, the watcher normally relaunches it within a few seconds (repeated crash loops are throttled) and launch recovery restores the lock before the app is usable. The session-only plist is removed when the session ends unless you keep it installed below. macOS may show a one-time Background Items Added notification, and an administrator can still unload the agent with launchctl bootout.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)

                if let error = watchdogStatus?.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.dangerCrimson)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Toggle("Keep LaunchAgent installed between sessions", isOn: Binding(
                    get: { preferences.watchdogEnabled },
                    set: { enabled in
                        toggleWatchdog(enabled, preferences: preferences)
                    }
                ))
                .disabled(!isEditable || watchdogStatus?.isArmed == true)

                if let watchdogStatus, watchdogStatus.isPlistInstalled {
                    WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.sm, verticalSpacing: StudyLockSpacing.xs) {
                        StatusBadge(
                            title: watchdogStatus.isArmed ? "Armed for Active Session" : "Dormant (Idle)",
                            systemImage: "bolt.shield",
                            tone: watchdogStatus.isArmed ? .brand : .neutral
                        )

                        Button("Disable & Remove Watchdog Plist", role: .destructive) {
                            toggleWatchdog(false, preferences: preferences)
                        }
                        .buttonStyle(DestructiveActionButtonStyle())
                        .disabled(!isEditable || watchdogStatus.isArmed)
                    }
                }
            }
        }
    }

    private var authorizationCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                HStack {
                    Text("Restriction Authorization (App Guard)")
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
                        Button(
                            coordinator.isSessionLocked && guardian.isConfigured
                                ? "Revoke App Guard (Guardian Auth Required)"
                                : "Revoke App Guard Permission",
                            role: .destructive
                        ) {
                            coordinator.requestRevokeAppGuardPermission()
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

    private var auditTrailCard: some View {
        CardContainer {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Security Audit Log")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text("\(coordinator.auditLog.events.count) recorded event(s) · Chain status: \(coordinator.auditLog.chainStatus.isHealthy ? "Verified" : "Attention Needed")")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
                Spacer()
                Button("View Audit Events") {
                    coordinator.auditLog.loadAndVerify()
                    showingAuditLog = true
                }
                .buttonStyle(SecondaryActionButtonStyle())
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
                StudyLockBrandMark(style: .wordmark)
                    .padding(.bottom, StudyLockSpacing.xxs)

                Divider()

                HStack {
                    Text("Recovery, Keychain & System Boundaries")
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

                Text("• Local-First & Private: Environments, snapshots, audit logs, and history stay on your Mac under ~/Library/Application Support/StudyLock/. No telemetry, passwords, recovery keys, or browsing content are collected or logged.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)

                Text("• Legacy Keychain & Ad-Hoc Signing: Ad-hoc personal builds may prompt macOS Keychain ACL approval once per app binary update.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)

                Text("• Honest Administrator Limits: StudyLock cannot stop kill -9, Activity Monitor Force Quit, launchctl bootout, or Keychain Access deletions by a macOS administrator. For stronger OS-level enforcement, run study sessions from a Standard (non-admin) macOS account with System Settings > Screen Time.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)

                Divider()

                HStack {
                    Text("Installed Build:")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                    Text(AppVersionInfo.current().formattedDisplay)
                        .font(StudyLockTypography.monoCode)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Spacer()
                    Text("com.studylock.app (arm64)")
                        .font(StudyLockTypography.monoCode)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
            }
        }
    }

    private var appearanceLabelStack: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Appearance")
                .font(StudyLockTypography.bodyMedium)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text("Choose System macOS appearance, Light (Warm Ivory), or Dark (Charcoal).")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func appearanceSegmentedPicker(preferences: AppPreferences) -> some View {
        Picker("Appearance", selection: Binding(
            get: { coordinator.themeManager.preference },
            set: { newValue in
                coordinator.themeManager.apply(newValue)
                preferences.preferredAppearance = newValue
                preferences.updatedAt = Date()
                coordinator.saveContext(modelContext)
            }
        )) {
            ForEach(AppearancePreference.allCases) { option in
                Text(option.title).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 220)
    }

    private var guardianConfigBadge: some View {
        StatusBadge(
            title: guardian.isConfigured ? "Configured" : "Not Configured",
            systemImage: guardian.isConfigured ? "lock.shield.fill" : "shield.slash",
            tone: guardian.isConfigured ? .success : .neutral
        )
    }

    private func toggleWatchdog(_ enabled: Bool, preferences: AppPreferences) {
        guard let watchdog = coordinator.watchdogService else { return }
        do {
            try watchdog.setEnabled(enabled)
            preferences.watchdogEnabled = enabled
            preferences.updatedAt = Date()
            coordinator.saveContext(modelContext)
            settingsErrorMessage = nil
            settingsSuccessMessage = enabled
                ? "Force-quit LaunchAgent will stay installed between sessions (dormant until a session is active)."
                : "Force-quit LaunchAgent disabled and plist removed."
        } catch {
            settingsErrorMessage = error.localizedDescription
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

private struct ChangeGuardianPasswordSheet: View {
    let guardianService: GuardianAuthorizationService
    let onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            Text("Change Guardian Password")
                .font(StudyLockTypography.sectionTitle)
            SecureField("Current Password", text: $currentPassword)
                .textFieldStyle(.roundedBorder)
            SecureField("New Password (min \(PasswordHasher.minimumPasswordLength) characters)", text: $newPassword)
                .textFieldStyle(.roundedBorder)
            SecureField("Confirm New Password", text: $confirmPassword)
                .textFieldStyle(.roundedBorder)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.dangerCrimson)
            }

            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(SecondaryActionButtonStyle())
                Spacer()
                Button("Update Password") {
                    do {
                        try guardianService.changePassword(
                            currentPassword: currentPassword,
                            newPassword: newPassword,
                            confirmPassword: confirmPassword
                        )
                        onChanged()
                        dismiss()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                .buttonStyle(PrimaryActionButtonStyle())
            }
        }
        .padding(StudyLockSpacing.xl)
        .frame(width: 440)
        .background(StudyLockTheme.canvasBackground)
    }
}

private struct RemoveGuardianSheet: View {
    let guardianService: GuardianAuthorizationService
    let isSessionLocked: Bool
    let onRemoved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var currentPassword = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            Text("Remove Guardian Credentials")
                .font(StudyLockTypography.sectionTitle)
            Text("Enter your current Guardian password to remove password and recovery credentials from Keychain.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)

            SecureField("Current Guardian Password", text: $currentPassword)
                .textFieldStyle(.roundedBorder)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.dangerCrimson)
            }

            HStack {
                Button("Cancel") { dismiss() }
                    .buttonStyle(SecondaryActionButtonStyle())
                Spacer()
                Button("Remove Credentials", role: .destructive) {
                    do {
                        try guardianService.removeGuardian(
                            currentPassword: currentPassword,
                            isSessionLocked: isSessionLocked
                        )
                        onRemoved()
                        dismiss()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                .buttonStyle(DestructiveActionButtonStyle())
            }
        }
        .padding(StudyLockSpacing.xl)
        .frame(width: 440)
        .background(StudyLockTheme.canvasBackground)
    }
}
