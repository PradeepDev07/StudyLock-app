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
            "Action Failed",
            isPresented: Binding(
                get: { coordinator.lastErrorMessage != nil },
                set: { if !$0 { coordinator.lastErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                coordinator.lastErrorMessage = nil
            }
        } message: {
            Text(coordinator.lastErrorMessage ?? "")
        }
        .alert("Quit Blocked While Locked", isPresented: $coordinator.showingQuitBlockedNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("StudyLock cannot be quit normally during an active locked session.")
        }
    }

    private var mainWorkspace: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(AppNavigationSection.allCases, selection: $coordinator.selectedSection) { section in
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

            Text("Phase 1 Foundation")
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
