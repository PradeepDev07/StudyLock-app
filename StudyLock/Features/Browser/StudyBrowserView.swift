import SwiftUI

struct StudyBrowserView: View {
    @Bindable var coordinator: AppCoordinator
    @FocusState private var isAddressBarFocused: Bool

    private var browser: StudyBrowserViewModel {
        coordinator.browserViewModel
    }

    private var isImmersive: Bool {
        coordinator.isBrowserImmersive
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isImmersive ? 0 : StudyLockSpacing.sm) {
            if isImmersive {
                immersiveTopBar
            } else {
                VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                    headerSection
                    toolbarCard
                    if !browser.allowedWebsites.isEmpty {
                        allowedWebsitesQuickBar
                    }
                    navigationErrorBanner
                }
                .padding(.horizontal, StudyLockSpacing.pagePadding)
                .padding(.top, StudyLockSpacing.lg)
            }

            if isImmersive && browser.navigationErrorMessage != nil {
                navigationErrorBanner
                    .padding(.horizontal, StudyLockSpacing.md)
                    .padding(.vertical, StudyLockSpacing.xs)
            }

            browserContainer

            if !isImmersive {
                limitationNoticeCard
                    .padding(.horizontal, StudyLockSpacing.pagePadding)
                    .padding(.bottom, StudyLockSpacing.sm)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(StudyLockTheme.canvasBackground)
        .onExitCommand {
            if isAddressBarFocused {
                isAddressBarFocused = false
            } else if !browser.isHTMLFullscreenActive && isImmersive {
                withAnimation(.easeInOut(duration: 0.16)) {
                    coordinator.exitBrowserImmersive(restoreSidebar: true)
                }
            }
        }
        .background {
            keyboardShortcutHelpers
        }
    }

    /// Single persistent browser container across normal, immersive, and native fullscreen modes
    /// so SwiftUI never tears down or reconstructs `StudyWebView`.
    private var browserContainer: some View {
        browserViewport
            .frame(minHeight: isImmersive ? 220 : 160, maxHeight: .infinity)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: isImmersive ? 0 : StudyLockSpacing.cardRadius,
                    style: .continuous
                )
            )
            .overlay(
                RoundedRectangle(
                    cornerRadius: isImmersive ? 0 : StudyLockSpacing.cardRadius,
                    style: .continuous
                )
                .stroke(StudyLockTheme.hairlineBorder, lineWidth: isImmersive ? 0 : 1)
            )
            .padding(.horizontal, isImmersive ? 0 : StudyLockSpacing.pagePadding)
            .layoutPriority(1)
    }

    private var headerSection: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                headerTitleStack
                Spacer(minLength: StudyLockSpacing.sm)
                headerControls
            }

            VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                headerTitleStack
                headerControls
            }
        }
    }

    private var headerTitleStack: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Study Browser")
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text(
                browser.pageTitle.isEmpty
                    ? (browser.isEnforcingAllowlist ? "Controlled WKWebView enforcing website allowlist." : "Built-in StudyLock browser (Open Browser mode).")
                    : browser.pageTitle
            )
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private var headerControls: some View {
        WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
            if browser.blockedSubframeCount > 0 {
                StatusBadge(
                    title: "\(browser.blockedSubframeCount) blocked subframes",
                    systemImage: "shield.slash",
                    tone: .warning
                )
            }

            if browser.isHTMLFullscreenActive {
                StatusBadge(
                    title: "HTML Fullscreen",
                    systemImage: "play.rectangle.fill",
                    tone: .brand
                )
            }

            if coordinator.isNativeFullscreen {
                StatusBadge(
                    title: "Window Fullscreen",
                    systemImage: "macwindow",
                    tone: .neutral
                )
            }

            scopeBadge

            if !browser.isSessionSnapshotLocked {
                previewAllowlistButton
            }

            immersiveModeButton(compact: false)

            nativeFullscreenButton(compact: true)
        }
    }

    private var scopeBadge: some View {
        StatusBadge(
            title: browser.isEnforcingAllowlist
                ? "Allowlist Active"
                : "Open Browser",
            systemImage: browser.isEnforcingAllowlist ? "checkmark.shield.fill" : "globe",
            tone: browser.isEnforcingAllowlist ? .brand : .neutral
        )
    }

    private var compactScopeBadge: some View {
        StatusBadge(
            title: browser.isEnforcingAllowlist ? "Allowlist Active" : "Open Browser",
            systemImage: browser.isEnforcingAllowlist ? "checkmark.shield.fill" : "globe",
            tone: browser.isEnforcingAllowlist ? .brand : .neutral
        )
    }

    private var previewAllowlistButton: some View {
        Button {
            coordinator.setPreviewAllowlistEnabled(!coordinator.isPreviewAllowlistEnabled)
        } label: {
            Label(
                "Preview Allowlist",
                systemImage: coordinator.isPreviewAllowlistEnabled ? "checkmark.shield.fill" : "shield"
            )
        }
        .buttonStyle(SecondaryActionButtonStyle(isSelected: coordinator.isPreviewAllowlistEnabled))
        .help("Simulate the selected environment's website allowlist while no session is active")
        .accessibilityLabel("Preview Allowlist")
        .accessibilityValue(coordinator.isPreviewAllowlistEnabled ? "On" : "Off")
    }

    private func immersiveModeButton(compact: Bool) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                coordinator.toggleBrowserImmersive()
            }
        } label: {
            Label(
                isImmersive ? "Exit Immersive" : (compact ? "Immersive" : "Browser Immersive"),
                systemImage: isImmersive
                    ? "arrow.down.right.and.arrow.up.left"
                    : "arrow.up.left.and.arrow.down.right"
            )
        }
        .buttonStyle(SecondaryActionButtonStyle(isSelected: isImmersive))
        .help(isImmersive ? "Exit browser immersive mode and restore sidebar (Esc)" : "Hide sidebar and expand browser inside this window")
        .accessibilityLabel(isImmersive ? "Exit browser immersive mode" : "Enter browser immersive mode")
    }

    @ViewBuilder
    private func nativeFullscreenButton(compact: Bool) -> some View {
        if compact {
            Button {
                coordinator.toggleNativeWindowFullscreen()
            } label: {
                Image(systemName: coordinator.isNativeFullscreen
                      ? "arrow.down.right.and.arrow.up.left"
                      : "macwindow")
            }
            .buttonStyle(BrandIconButtonStyle(isSelected: coordinator.isNativeFullscreen))
            .help(coordinator.isNativeFullscreen ? "Exit macOS window fullscreen (Ctrl+Cmd+F)" : "Enter native macOS window fullscreen (Ctrl+Cmd+F)")
            .accessibilityLabel(coordinator.isNativeFullscreen ? "Exit macOS fullscreen" : "Enter macOS fullscreen")
        } else {
            Button {
                coordinator.toggleNativeWindowFullscreen()
            } label: {
                Label(
                    coordinator.isNativeFullscreen ? "Exit Fullscreen" : "macOS Fullscreen",
                    systemImage: coordinator.isNativeFullscreen
                        ? "arrow.down.right.and.arrow.up.left"
                        : "macwindow"
                )
            }
            .buttonStyle(SecondaryActionButtonStyle(isSelected: coordinator.isNativeFullscreen))
            .help(coordinator.isNativeFullscreen ? "Exit macOS window fullscreen (Ctrl+Cmd+F)" : "Enter native macOS window fullscreen (Ctrl+Cmd+F)")
            .accessibilityLabel(coordinator.isNativeFullscreen ? "Exit macOS fullscreen" : "Enter macOS fullscreen")
        }
    }

    private var toolbarCard: some View {
        CardContainer(padding: StudyLockSpacing.sm) {
            VStack(spacing: StudyLockSpacing.xs) {
                coreNavigationRow(minimumAddressWidth: 160)

                if browser.isLoading {
                    ProgressView(value: max(0.05, browser.estimatedProgress))
                        .progressViewStyle(.linear)
                        .tint(StudyLockTheme.primaryAccent)
                }
            }
        }
    }

    private var immersiveTopBar: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudyLockSpacing.xs) {
                    coreNavigationRow(minimumAddressWidth: 240)
                    compactScopeBadge
                    if !browser.isSessionSnapshotLocked {
                        previewAllowlistButton
                    }
                    if browser.isHTMLFullscreenActive {
                        StatusBadge(title: "HTML Fullscreen", systemImage: "play.rectangle.fill", tone: .brand)
                    }
                    immersiveModeButton(compact: true)
                    nativeFullscreenButton(compact: true)
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                    coreNavigationRow(minimumAddressWidth: 140)
                    WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
                        compactScopeBadge
                        if !browser.isSessionSnapshotLocked {
                            previewAllowlistButton
                        }
                        if browser.isHTMLFullscreenActive {
                            StatusBadge(title: "HTML Fullscreen", systemImage: "play.rectangle.fill", tone: .brand)
                        }
                        immersiveModeButton(compact: true)
                        nativeFullscreenButton(compact: false)
                    }
                }
            }
            .padding(.horizontal, StudyLockSpacing.md)
            .padding(.vertical, StudyLockSpacing.xs)
            .background(StudyLockTheme.cardSurface)

            if browser.isLoading {
                ProgressView(value: max(0.05, browser.estimatedProgress))
                    .progressViewStyle(.linear)
                    .tint(StudyLockTheme.primaryAccent)
            }

            Divider()
        }
    }

    @ViewBuilder
    private func coreNavigationRow(minimumAddressWidth: CGFloat) -> some View {
        HStack(spacing: StudyLockSpacing.xs) {
            Button {
                browser.goBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(BrandIconButtonStyle())
            .disabled(!browser.canGoBack)
            .accessibilityLabel("Back")

            Button {
                browser.goForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(BrandIconButtonStyle())
            .disabled(!browser.canGoForward)
            .accessibilityLabel("Forward")

            Button {
                if browser.isLoading {
                    browser.stopLoading()
                } else {
                    browser.reload()
                }
            } label: {
                Image(systemName: browser.isLoading ? "xmark" : "arrow.clockwise")
            }
            .buttonStyle(BrandIconButtonStyle())
            .disabled(browser.currentURL == nil && browser.lastFailedURL == nil && !browser.isLoading)
            .accessibilityLabel(browser.isLoading ? "Stop loading" : (browser.lastFailedURL != nil ? "Retry" : "Reload"))

            TextField(
                "Enter allowed domain or URL (Cmd+L)",
                text: Binding(
                    get: { browser.addressBarText },
                    set: { browser.addressBarText = $0 }
                )
            )
            .textFieldStyle(.plain)
            .brandTextField(isFocused: isAddressBarFocused)
            .focused($isAddressBarFocused)
            .frame(minWidth: minimumAddressWidth, maxWidth: .infinity)
            .layoutPriority(1)
            .onSubmit {
                browser.navigateToAddressBarInput()
            }
            .accessibilityLabel("Website address")

            Button("Go") {
                browser.navigateToAddressBarInput()
            }
            .buttonStyle(PrimaryActionButtonStyle())
        }
    }

    @ViewBuilder
    private var navigationErrorBanner: some View {
        if let errorMessage = browser.navigationErrorMessage {
            let actionTitle = browser.lastFailedURL != nil ? "Retry" : "Reload"
            CardContainer(padding: StudyLockSpacing.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: StudyLockSpacing.sm) {
                        Label(errorMessage, systemImage: "wifi.exclamationmark")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: StudyLockSpacing.sm)
                        HStack(spacing: StudyLockSpacing.xs) {
                            Button(actionTitle) {
                                browser.reload()
                            }
                            .buttonStyle(SecondaryActionButtonStyle())

                            Button {
                                browser.dismissNavigationError()
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .buttonStyle(BrandIconButtonStyle())
                            .accessibilityLabel("Dismiss navigation error")
                        }
                    }

                    VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                        Label(errorMessage, systemImage: "wifi.exclamationmark")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
                            Button(actionTitle) {
                                browser.reload()
                            }
                            .buttonStyle(SecondaryActionButtonStyle())

                            Button("Dismiss") {
                                browser.dismissNavigationError()
                            }
                            .buttonStyle(SecondaryActionButtonStyle())
                        }
                    }
                }
            }
        }
    }

    private var allowedWebsitesQuickBar: some View {
        HStack(alignment: .center, spacing: StudyLockSpacing.xs) {
            Text("Allowed:")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.tertiaryText)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: StudyLockSpacing.xs) {
                    ForEach(browser.allowedWebsites) { rule in
                        let isCurrent = browser.isActiveDomainRule(rule)
                        Button {
                            browser.openAllowedWebsite(rule)
                        } label: {
                            Label(rule.domain, systemImage: isCurrent ? "checkmark.circle.fill" : "globe")
                                .font(StudyLockTypography.caption)
                        }
                        .buttonStyle(SecondaryActionButtonStyle(isSelected: isCurrent))
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var browserViewport: some View {
        ZStack {
            StudyWebView(viewModel: browser)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let blocked = browser.blockedState {
                blockedOverlay(for: blocked)
            } else if browser.currentURL == nil && !browser.isLoading {
                emptyBrowserOverlay
            }
        }
        .background(StudyLockTheme.cardSurface)
    }

    private var emptyBrowserOverlay: some View {
        let configuredHomepage = browser.browserSettings.validatedHomepageURL
        let hasValidHomepage = configuredHomepage != nil
        let isHomepageUsable = hasValidHomepage && (
            !browser.isEnforcingAllowlist
            || StudyBrowserNavigationPolicy.evaluate(
                url: configuredHomepage,
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: browser.allowedWebsites,
                browserSettings: browser.browserSettings
            ).isAllowed
        )

        return centeredScrollableOverlay {
            VStack(spacing: StudyLockSpacing.md) {
                Image(systemName: "globe.badge.chevron.backward")
                    .font(.system(size: 38))
                    .foregroundStyle(StudyLockTheme.primaryAccent)

                Text("Study Browser")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                Text(
                    browser.isEnforcingAllowlist
                        ? (browser.allowedWebsites.isEmpty
                           ? "No websites are configured in '\(browser.activeScopeName)'. External HTTP/HTTPS navigation is currently blocked."
                           : "Browse websites directly or use your configured study homepage ('\(browser.activeScopeName)').")
                        : "Browse websites directly or use your configured study homepage."
                )
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
                .fixedSize(horizontal: false, vertical: true)

                if isHomepageUsable {
                    Button("Open Study Homepage") {
                        browser.openHomepageOrFirstAllowedSite(onlyIfHomepageConfigured: true)
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                } else {
                    Button("Enter Website URL") {
                        isAddressBarFocused = true
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                }
            }
            .padding(StudyLockSpacing.xl)
        }
    }

    private func blockedOverlay(for blocked: BlockedNavigationState) -> some View {
        centeredScrollableOverlay {
            VStack(spacing: StudyLockSpacing.md) {
                Image(systemName: "hand.raised.slash.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(StudyLockTheme.dangerCrimson)

                StatusBadge(title: "Navigation Blocked", systemImage: "shield.slash", tone: .danger)

                Text(blocked.headline)
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                    .multilineTextAlignment(.center)

                if !blocked.blockedURLString.isEmpty {
                    Text(blocked.blockedURLString)
                        .font(StudyLockTypography.monoCode)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .padding(.horizontal, StudyLockSpacing.sm)
                        .padding(.vertical, StudyLockSpacing.xxs)
                        .background(
                            RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                                .fill(StudyLockTheme.subtleSurface)
                        )
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }

                Text(blocked.explanation)
                    .font(StudyLockTypography.body)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 500)
                    .fixedSize(horizontal: false, vertical: true)

                WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.sm, verticalSpacing: StudyLockSpacing.xs) {
                    if browser.canGoBack {
                        Button("Go Back") {
                            browser.goBack()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                    }

                    Button("Return to Study") {
                        browser.returnToStudy()
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                }
            }
            .padding(StudyLockSpacing.xl)
        }
    }

    private func centeredScrollableOverlay<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let bodyContent = content()
        return ViewThatFits(in: .vertical) {
            bodyContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            ScrollView(.vertical, showsIndicators: false) {
                bodyContent
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(StudyLockTheme.cardSurface)
    }

    private var limitationNoticeCard: some View {
        CardContainer(padding: StudyLockSpacing.sm) {
            HStack(spacing: StudyLockSpacing.xs) {
                Image(systemName: "info.circle")
                    .foregroundStyle(StudyLockTheme.secondaryText)
                Text("Scope note: StudyLock's browser controls navigation strictly inside this WKWebView window. It does not filter websites in Safari, Chrome, Firefox, or other external browsers.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var keyboardShortcutHelpers: some View {
        Button("Focus Address Bar") {
            isAddressBarFocused = true
        }
        .keyboardShortcut("l", modifiers: .command)
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .accessibilityHidden(true)
    }
}
