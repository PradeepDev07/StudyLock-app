import AppKit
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
        .preferredColorScheme(coordinator.themeManager.preferredColorScheme)
        .tint(StudyLockTheme.primaryAccent)
        .background(StudyLockTheme.canvasBackground)
        .onAppear {
            if let pref = preferences?.preferredAppearance {
                coordinator.themeManager.apply(pref)
            }
        }
        .onChange(of: preferences?.preferredAppearance) { _, newAppearance in
            if let newAppearance {
                coordinator.themeManager.apply(newAppearance)
            }
        }
        .background(
            NativeWindowFullscreenBridge { isFullScreen in
                coordinator.setNativeFullscreen(isFullScreen)
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        )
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
            if coordinator.canRetryRestrictionCleanup {
                Button("Retry Cleanup") {
                    coordinator.retryPendingRestrictionCleanup()
                }
            }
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
            .preferredColorScheme(coordinator.themeManager.preferredColorScheme)
            .tint(StudyLockTheme.primaryAccent)
        }
    }

    private var splitViewVisibilityBinding: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: {
                coordinator.sidebarColumnState == .collapsed ? .detailOnly : .all
            },
            set: { newVisibility in
                guard let mapped = AppCoordinator.resolvedSidebarState(
                    for: newVisibility,
                    isBrowserImmersive: coordinator.isBrowserImmersive,
                    currentState: coordinator.sidebarColumnState
                ) else {
                    return
                }
                if coordinator.sidebarColumnState != mapped {
                    coordinator.setSidebarColumnState(mapped)
                }
            }
        )
    }

    private var mainWorkspace: some View {
        NavigationSplitView(columnVisibility: splitViewVisibilityBinding) {
            VStack(spacing: 0) {
                StudyLockBrandMark(style: .compactHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, StudyLockSpacing.md)
                    .padding(.vertical, StudyLockSpacing.sm)

                Divider()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(coordinator.visibleSidebarSections) { section in
                            SidebarNavigationRow(
                                section: section,
                                isSelected: coordinator.selectedSection == section
                            ) {
                                coordinator.navigate(to: section)
                            }
                        }
                    }
                    .padding(.horizontal, StudyLockSpacing.sm)
                    .padding(.vertical, StudyLockSpacing.xs)
                }
                .frame(minHeight: 0, maxHeight: .infinity)

                Divider()

                sidebarStatusFooter
                    .padding(StudyLockSpacing.sm)
            }
            .background(StudyLockTheme.sidebarBackground)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 255)
        } detail: {
            detailContent
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(StudyLockTheme.canvasBackground)
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var sidebarStatusFooter: some View {
        let restrictionSummary = coordinator.restrictionEngine.statusSummary
        let restrictionTone: BadgeTone = switch restrictionSummary.tone {
        case .active: .success
        case .partial, .browserOnly: .brand
        case .authorizationRequired, .unsupported, .configuredOnly, .uncertain: .warning
        case .failed, .recoveryRequired, .deactivationFailed: .danger
        case .unrestricted: .neutral
        }

        return VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
            StatusBadge(
                title: coordinator.currentState.displayTitle,
                systemImage: coordinator.isSessionLocked ? "lock.fill" : "lock.open",
                tone: coordinator.isSessionLocked ? .brand : .neutral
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
                    .truncationMode(.tail)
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
            SectionContentContainer {
                DashboardView(coordinator: coordinator)
            }
        case .activeSession:
            SectionContentContainer(maxContentWidth: 1120) {
                ActiveSessionContainerView(coordinator: coordinator)
            }
        case .sessionSetup:
            SectionContentContainer(maxContentWidth: 960) {
                SessionSetupView(coordinator: coordinator)
            }
        case .environments:
            SectionContentContainer(maxContentWidth: 1_040) {
                StudyEnvironmentsView(coordinator: coordinator)
            }
        case .presets:
            SectionContentContainer(maxContentWidth: 1_040) {
                PresetsOverviewView(coordinator: coordinator)
            }
        case .browser:
            StudyBrowserRootView(coordinator: coordinator, browser: coordinator.browserController)
        case .history:
            SectionContentContainer(maxContentWidth: 1_040) {
                HistoryView()
            }
        case .settings:
            SectionContentContainer(maxContentWidth: 960) {
                SettingsView(coordinator: coordinator)
            }
        }
    }
}

private struct SidebarNavigationRow: View {
    let section: AppNavigationSection
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: StudyLockSpacing.xs + 2) {
                Image(systemName: section.systemImage)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? StudyLockTheme.primaryAccent : StudyLockTheme.secondaryText)
                    .frame(width: 18)

                Text(section.title)
                    .font(StudyLockTypography.bodyMedium)
                    .foregroundStyle(isSelected ? StudyLockTheme.primaryText : StudyLockTheme.secondaryText)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, StudyLockSpacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                    .fill(
                        isSelected
                            ? StudyLockTheme.accentSelection
                            : (isHovered ? StudyLockTheme.cardSurface.opacity(0.65) : .clear)
                    )
            )
        }
        .buttonStyle(.plain)
        .transaction { transaction in
            transaction.animation = nil
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
}

private struct NativeWindowFullscreenBridge: NSViewRepresentable {
    let onFullscreenChange: @MainActor (Bool) -> Void

    func makeCoordinator() -> Observer {
        Observer(onFullscreenChange: onFullscreenChange)
    }

    func makeNSView(context: Context) -> BridgeView {
        let view = BridgeView()
        view.onWindowChange = { [weak obs = context.coordinator] window in
            obs?.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: BridgeView, context: Context) {
        context.coordinator.onFullscreenChange = onFullscreenChange
        context.coordinator.attach(to: nsView.window)
    }

    final class BridgeView: NSView {
        var onWindowChange: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindowChange?(window)
        }
    }

    @MainActor
    final class Observer: NSObject {
        var onFullscreenChange: @MainActor (Bool) -> Void
        private weak var observedWindow: NSWindow?

        init(onFullscreenChange: @escaping @MainActor (Bool) -> Void) {
            self.onFullscreenChange = onFullscreenChange
            super.init()
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func attach(to window: NSWindow?) {
            guard observedWindow !== window else { return }
            let center = NotificationCenter.default
            center.removeObserver(self)
            observedWindow = window

            guard let window else {
                onFullscreenChange(false)
                return
            }

            onFullscreenChange(window.styleMask.contains(.fullScreen))

            center.addObserver(
                self,
                selector: #selector(handleWillOrDidEnterFullScreen),
                name: NSWindow.willEnterFullScreenNotification,
                object: window
            )
            center.addObserver(
                self,
                selector: #selector(handleWillOrDidEnterFullScreen),
                name: NSWindow.didEnterFullScreenNotification,
                object: window
            )
            center.addObserver(
                self,
                selector: #selector(handleWillOrDidExitFullScreen),
                name: NSWindow.willExitFullScreenNotification,
                object: window
            )
            center.addObserver(
                self,
                selector: #selector(handleWillOrDidExitFullScreen),
                name: NSWindow.didExitFullScreenNotification,
                object: window
            )
        }

        @objc nonisolated private func handleWillOrDidEnterFullScreen(_ notification: Notification) {
            Task { @MainActor [weak self] in
                self?.onFullscreenChange(true)
            }
        }

        @objc nonisolated private func handleWillOrDidExitFullScreen(_ notification: Notification) {
            Task { @MainActor [weak self] in
                self?.onFullscreenChange(false)
            }
        }
    }
}
