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
        ZStack {
            NavigationSplitView(columnVisibility: splitViewVisibilityBinding) {
                sidebar
                    .navigationSplitViewColumnWidth(min: 216, ideal: 238, max: 268)
            } detail: {
                detailContent
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(StudyLockTheme.canvasBackground)
            }
            .navigationSplitViewStyle(.balanced)

            if coordinator.isCommandPalettePresented {
                CommandPaletteView(
                    coordinator: coordinator,
                    isPresented: $coordinator.isCommandPalettePresented
                )
                .zIndex(10)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: coordinator.isCommandPalettePresented)
    }

    private var sidebarGroups: [SidebarGroup] {
        let visible = Set(coordinator.visibleSidebarSections)
        let definitions: [(String, [AppNavigationSection])] = [
            ("Focus", [.dashboard, .activeSession, .sessionSetup, .browser]),
            ("Library", [.environments, .presets, .history]),
            ("System", [.settings])
        ]
        return definitions.compactMap { title, sections in
            let filtered = sections.filter(visible.contains)
            return filtered.isEmpty ? nil : SidebarGroup(title: title, sections: filtered)
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            sidebarBrand
            sidebarQuickOpen

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(sidebarGroups) { group in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(group.title.uppercased())
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(1.5)
                                .foregroundStyle(StudyLockTheme.sidebarSecondaryText.opacity(0.8))
                                .padding(.horizontal, 22)
                                .padding(.bottom, 3)

                            ForEach(group.sections) { section in
                                SidebarNavigationRow(
                                    section: section,
                                    isSelected: coordinator.selectedSection == section
                                ) {
                                    coordinator.navigate(to: section)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 20)
                .padding(.bottom, 14)
            }
            .frame(minHeight: 0, maxHeight: .infinity)

            sidebarStatusFooter
                .padding(10)
        }
        .background(
            LinearGradient(
                colors: [StudyLockTheme.sidebarBackground, StudyLockTheme.sidebarBackground.opacity(0.96)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var sidebarBrand: some View {
        HStack(spacing: 10) {
            Image("StudyLockLogo")
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 1) {
                Text("StudyLock")
                    .font(.system(size: 16, weight: .semibold, design: .serif))
                    .foregroundStyle(StudyLockTheme.sidebarText)
                Text("A QUIET PLACE TO FOCUS")
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(1.35)
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("StudyLock — a quiet place to focus")
    }

    private var sidebarQuickOpen: some View {
        Button {
            coordinator.isCommandPalettePresented = true
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5, weight: .semibold))
                Text("Quick open")
                    .font(.system(size: 11.5, weight: .medium))
                Spacer(minLength: 4)
                Text("⌘K")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
            }
            .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
            .padding(.horizontal, 10)
            .frame(height: 31)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(StudyLockTheme.sidebarHover.opacity(0.8))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(StudyLockTheme.sidebarHairline, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .help("Search commands and pages (⌘K)")
    }

    private var sidebarStatusFooter: some View {
        let isActive = coordinator.sessionEngine.hasActiveSession

        return VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
            if isActive {
                HStack(spacing: 7) {
                    PulsingStatusDot(color: StudyLockTheme.activeEmerald)
                    Text("FOCUS IN PROGRESS")
                        .font(.system(size: 8.5, weight: .semibold))
                        .tracking(1.25)
                        .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
                    Spacer(minLength: 4)
                    Text(DurationFormatting.countdownString(for: coordinator.sessionEngine.remainingSeconds))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(StudyLockTheme.sidebarText)
                }

                Text(coordinator.sessionDraft.goal.isEmpty ? coordinator.sessionDraft.name : coordinator.sessionDraft.goal)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(StudyLockTheme.sidebarText.opacity(0.9))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    coordinator.navigate(to: .activeSession)
                } label: {
                    HStack(spacing: 6) {
                        Text("Return to focus")
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StudyLockTheme.accentForeground)
                    .padding(.horizontal, 10)
                    .frame(height: 29)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(StudyLockTheme.primaryAccent)
                    )
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 7) {
                    Text("READY WHEN YOU ARE")
                        .font(.system(size: 8.5, weight: .semibold))
                        .tracking(1.25)
                        .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
                    Spacer(minLength: 4)
                    Circle()
                        .fill(StudyLockTheme.activeEmerald)
                        .frame(width: 5, height: 5)
                }

                Text(sidebarEnvironmentName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(StudyLockTheme.sidebarText.opacity(0.9))
                    .lineLimit(2)

                Button {
                    coordinator.openNewSession()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 9, weight: .bold))
                        Text("Start a focus block")
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StudyLockTheme.sidebarText)
                    .padding(.horizontal, 10)
                    .frame(height: 29)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(0.07))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(StudyLockTheme.sidebarHairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            Rectangle()
                .fill(StudyLockTheme.sidebarHairline)
                .frame(height: 1)

            HStack(spacing: 6) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(coordinator.isSessionLocked ? StudyLockTheme.activeEmerald : StudyLockTheme.sidebarSecondaryText)
                Text(coordinator.isSessionLocked ? "Protection active" : coordinator.restrictionEngine.statusSummary.headline)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(StudyLockTheme.sidebarHover.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(StudyLockTheme.sidebarHairline, lineWidth: 1)
        )
    }

    private var sidebarEnvironmentName: String {
        coordinator.activeOrSelectedEnvironment?.name ?? "Choose a study environment"
    }

    private struct SidebarGroup: Identifiable {
        let title: String
        let sections: [AppNavigationSection]
        var id: String { title }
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
            HStack(spacing: 9) {
                Image(systemName: section.systemImage)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? StudyLockTheme.primaryAccent : StudyLockTheme.sidebarSecondaryText)
                    .frame(width: 17)

                Text(section.title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? StudyLockTheme.sidebarText : StudyLockTheme.sidebarSecondaryText)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.leading, 13)
            .padding(.trailing, 10)
            .frame(height: 35)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? StudyLockTheme.sidebarSelected : (isHovered ? StudyLockTheme.sidebarHover : .clear))
            )
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(StudyLockTheme.primaryAccent)
                    .frame(width: 2.5, height: 16)
                    .padding(.leading, 4)
                    .opacity(isSelected ? 1 : 0)
                    .scaleEffect(y: isSelected ? 1 : 0.4)
            }
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.14), value: isSelected)
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
}

struct PulsingStatusDot: View {
    let color: Color
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.32))
                .frame(width: 13, height: 13)
                .scaleEffect(isPulsing ? 1.45 : 0.65)
                .opacity(isPulsing ? 0 : 1)
            Circle()
                .fill(color)
                .frame(width: 5.5, height: 5.5)
        }
        .frame(width: 14, height: 14)
        .onAppear {
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                isPulsing = true
            }
        }
        .accessibilityHidden(true)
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
