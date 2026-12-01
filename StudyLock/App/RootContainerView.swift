import SwiftData
import SwiftUI

struct RootContainerView: View {
    @Bindable var coordinator: AppCoordinator
    let startupError: String?

    @Environment(\.modelContext) private var modelContext
    @Query private var preferencesList: [AppPreferences]
    @State private var dismissedStartupError = false

    private var preferences: AppPreferences? {
        preferencesList.first
    }

    private var colorSchemeOverride: ColorScheme? {
        switch preferences?.preferredAppearance ?? .light {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }

    var body: some View {
        Group {
            if let preferences, !preferences.hasCompletedOnboarding {
                OnboardingView(
                    onComplete: {
                        coordinator.completeOnboarding(preferences: preferences, context: modelContext)
                    }
                )
            } else {
                mainWorkspace
            }
        }
        .preferredColorScheme(colorSchemeOverride)
        .background(StudyLockTheme.canvasBackground)
        .onChange(of: coordinator.selectedSection) { _, newValue in
            coordinator.handleSectionSelectionChanged(to: newValue)
        }
        .alert(
            "Storage Initialization Notice",
            isPresented: Binding(
                get: { startupError != nil && !dismissedStartupError },
                set: { if !$0 { dismissedStartupError = true } }
            )
        ) {
            Button("OK", role: .cancel) {
                dismissedStartupError = true
            }
        } message: {
            Text(startupError ?? "")
        }
        .alert(
            "Session & Restriction Error",
            isPresented: Binding(
                get: { coordinator.displayedErrorMessage != nil },
                set: { if !$0 { coordinator.dismissError() } }
            )
        ) {
            if coordinator.canRetryPendingCompletion {
                Button("Retry Completion Save") {
                    coordinator.retryPendingCompletion()
                }
            }
            if coordinator.canRetryRestrictionCleanup {
                Button("Retry Restriction Cleanup") {
                    coordinator.retryPendingRestrictionCleanup()
                }
            }
            Button("OK", role: .cancel) {
                coordinator.dismissError()
            }
        } message: {
            Text(coordinator.displayedErrorMessage ?? "")
        }
        .alert("Quit Blocked During Active Session", isPresented: $coordinator.showingQuitBlockedNotice) {
            Button("Keep Session Running", role: .cancel) {}
            Button("Cancel Session & Quit", role: .destructive) {
                coordinator.requestCancelAndQuit()
            }
        } message: {
            Text(
                coordinator.guardianService.isConfigured
                    ? "StudyLock intercepts quit while a session is active. Guardian authorization is required to cancel the session and quit."
                    : "StudyLock prevents accidental quit while a study session is active. You can keep studying or explicitly cancel the session and restore your environment before quitting."
            )
        }
        .alert(
            "Session Recovery Notice",
            isPresented: Binding(
                get: {
                    coordinator.sessionEngine.recoveryNotice != nil ||
                    coordinator.restrictionEngine.recoveryNotice != nil
                },
                set: {
                    if !$0 {
                        coordinator.sessionEngine.recoveryNotice = nil
                        coordinator.restrictionEngine.clearErrors()
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                coordinator.sessionEngine.recoveryNotice = nil
                coordinator.restrictionEngine.clearErrors()
            }
        } message: {
            Text([
                coordinator.sessionEngine.recoveryNotice,
                coordinator.restrictionEngine.recoveryNotice
            ].compactMap { $0 }.joined(separator: "\n\n"))
        }
        .alert(
            "Authorize App Guard?",
            isPresented: Binding(
                get: { coordinator.restrictionEngine.authorizationManager.isPresentingAuthorizationPrompt },
                set: { if !$0 { coordinator.restrictionEngine.authorizationManager.cancelAuthorizationPrompt() } }
            )
        ) {
            Button("Authorize App Guard") {
                coordinator.restrictionEngine.authorizationManager.grantAppGuardAuthorization()
                coordinator.restrictionEngine.refreshCapabilities()
                coordinator.dismissError()
            }
            Button("Deny", role: .destructive) {
                coordinator.restrictionEngine.authorizationManager.denyAppGuardAuthorization()
                coordinator.restrictionEngine.refreshCapabilities()
            }
            Button("Cancel", role: .cancel) {
                coordinator.restrictionEngine.authorizationManager.cancelAuthorizationPrompt()
            }
        } message: {
            Text(coordinator.restrictionEngine.authorizationManager.explanationText)
        }
        .sheet(item: $coordinator.pendingGuardianPrompt) { request in
            GuardianAuthPromptSheet(
                request: request,
                guardianService: coordinator.guardianService
            ) {
                coordinator.pendingGuardianPrompt = nil
            }
        }
    }

    private var mainWorkspace: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(coordinator.visibleSidebarSections, selection: $coordinator.selectedSection) { section in
                    Label(section.title, systemImage: section.systemImage)
                        .font(StudyLockTypography.bodyMedium)
                        .tag(section)
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)

                Divider()

                sidebarStatusFooter
                    .padding(StudyLockSpacing.sm)
            }
            .background(StudyLockTheme.sidebarBackground)
            .navigationSplitViewColumnWidth(min: 205, ideal: 225, max: 255)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
                    detailContent
                }
                .padding(StudyLockSpacing.pagePadding)
                .frame(maxWidth: StudyLockSpacing.maxContentWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .background(StudyLockTheme.canvasBackground)
        }
    }

    private var sidebarStatusFooter: some View {
        let restrictionSummary = coordinator.restrictionEngine.statusSummary
        let restrictionTone: BadgeTone = switch restrictionSummary.tone {
        case .active: .success
        case .partial, .browserOnly: .accent
        case .authorizationRequired, .unsupported, .configuredOnly, .uncertain: .warning
        case .failed, .recoveryRequired: .danger
        case .unrestricted: .neutral
        }

        return VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
            StatusBadge(
                title: coordinator.currentState.displayTitle,
                systemImage: coordinator.isSessionLocked ? "lock.fill" : "lock.open",
                tone: coordinator.isSessionLocked ? .accent : .neutral
            )

            StatusBadge(
                title: restrictionSummary.tone == .partial ? "Partial Enforcement" : restrictionSummary.headline,
                systemImage: "shield.lefthalf.filled",
                tone: restrictionTone
            )
            .lineLimit(1)

            if let env = coordinator.activeOrSelectedEnvironment {
                Text("Environment: \(env.name)")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.tertiaryText)
                    .lineLimit(1)
            }
        }
        .padding(StudyLockSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                .fill(StudyLockTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var detailContent: some View {
        switch coordinator.selectedSection {
        case .dashboard:
            DashboardView(coordinator: coordinator)
        case .activeSession:
            ActiveSessionContainerView(coordinator: coordinator)
        case .sessionSetup:
            SessionSetupView(coordinator: coordinator)
        case .environments:
            StudyEnvironmentsView(coordinator: coordinator)
        case .presets:
            PresetsOverviewView(coordinator: coordinator)
        case .browser:
            StudyBrowserView(coordinator: coordinator)
        case .history:
            HistoryView()
        case .settings:
            SettingsView(coordinator: coordinator)
        }
    }
}
