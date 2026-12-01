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
            "Session Error",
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
            Button("OK", role: .cancel) {
                coordinator.dismissError()
            }
        } message: {
            Text(coordinator.displayedErrorMessage ?? "")
        }
        .alert("Quit Blocked While Locked", isPresented: $coordinator.showingQuitBlockedNotice) {
            Button("Keep Session Running", role: .cancel) {}
            Button("Quit App (Phase 2 Dev)", role: .destructive) {
                coordinator.allowDevelopmentQuit = true
                NSApplication.shared.terminate(nil)
            }
        } message: {
            Text("StudyLock intercepts normal quit during an active session. In Phase 2, you can use the dev quit action below to test restart recovery; Phase 4 adds Guardian password protection.")
        }
        .alert(
            "Session Recovery Notice",
            isPresented: Binding(
                get: { coordinator.sessionEngine.recoveryNotice != nil },
                set: { if !$0 { coordinator.sessionEngine.recoveryNotice = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                coordinator.sessionEngine.recoveryNotice = nil
            }
        } message: {
            Text(coordinator.sessionEngine.recoveryNotice ?? "")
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
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 250)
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
        VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
            HStack {
                StatusBadge(
                    title: coordinator.currentState.displayTitle,
                    systemImage: coordinator.isSessionLocked ? "lock.fill" : "lock.open",
                    tone: coordinator.isSessionLocked ? .success : .neutral
                )
                Spacer()
            }

            Text("Phase 2 Session Engine")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.tertiaryText)
        }
        .padding(StudyLockSpacing.sm)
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
        case .presets:
            PresetsOverviewView(coordinator: coordinator)
        case .browser:
            BrowserPhasePreviewView()
        case .history:
            HistoryView()
        case .settings:
            SettingsView(coordinator: coordinator)
        }
    }
}
