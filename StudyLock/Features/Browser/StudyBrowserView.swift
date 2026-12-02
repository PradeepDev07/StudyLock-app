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
                VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                    headerSection
                    toolbarCard
                    if !browser.allowedWebsites.isEmpty {
                        allowedWebsitesQuickBar
                    }
                    navigationErrorBanner
                }
                .padding(.horizontal, StudyLockSpacing.pagePadding)
                .padding(.top, StudyLockSpacing.pagePadding)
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
                    .padding(.bottom, StudyLockSpacing.md)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(StudyLockTheme.canvasBackground)
        .onExitCommand {
            if isImmersive && !browser.isHTMLFullscreenActive {
                withAnimation(.easeInOut(duration: 0.16)) {
                    coordinator.exitBrowserImmersive(restoreSidebar: true)
                }
            }
        }
        .background {
            keyboardShortcutHelpers
        }
    }

    @ViewBuilder
    private var browserContainer: some View {
        if isImmersive {
            browserViewport
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            browserViewport
                .frame(minHeight: 260, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous)
                        .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
                )
                .padding(.horizontal, StudyLockSpacing.pagePadding)
        }
    }

    private var headerSection: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                headerTitleStack
                Spacer(minLength: StudyLockSpacing.md)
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
            Text(browser.pageTitle.isEmpty ? "Controlled WKWebView for permitted educational websites." : browser.pageTitle)
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .lineLimit(1)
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

            scopeBadge

            fullscreenToggleButton
        }
    }

    private var scopeBadge: some View {
        StatusBadge(
            title: browser.isEnforcingAllowlist
                ? (browser.isSessionSnapshotLocked ? "Session Locked: \(browser.activeScopeName)" : "Allowlist Active: \(browser.activeScopeName)")
                : "Unrestricted Policy",
            systemImage: browser.isEnforcingAllowlist ? "checkmark.shield.fill" : "globe",
            tone: browser.isEnforcingAllowlist ? .brand : .neutral
        )
    }

    private var fullscreenToggleButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                coordinator.toggleBrowserImmersive()
            }
        } label: {
            Label(
                isImmersive ? "Exit Fullscreen" : "Immersive Fullscreen",
                systemImage: isImmersive
                    ? "arrow.down.right.and.arrow.up.left"
                    : "arrow.up.left.and.arrow.down.right"
            )
        }
        .buttonStyle(SecondaryActionButtonStyle(isSelected: isImmersive))
        .help(isImmersive ? "Exit immersive browser mode (Esc)" : "Expand browser inside window and hide sidebar (Esc to exit)")
        .accessibilityLabel(isImmersive ? "Exit immersive browser mode" : "Enter immersive browser mode")
    }

    private var toolbarCard: some View {
        CardContainer(padding: StudyLockSpacing.sm) {
            VStack(spacing: StudyLockSpacing.xs) {
                navigationControlsRow(includeImmersiveButton: false, includeScopeBadge: false)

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
            navigationControlsRow(includeImmersiveButton: true, includeScopeBadge: true)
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

    private func navigationControlsRow(includeImmersiveButton: Bool, includeScopeBadge: Bool) -> some View {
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
            .disabled(browser.currentURL == nil && !browser.isLoading)
            .accessibilityLabel(browser.isLoading ? "Stop loading" : "Reload")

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
            .layoutPriority(1)
            .onSubmit {
                browser.navigateToAddressBarInput()
            }
            .accessibilityLabel("Website address")

            Button("Go") {
                browser.navigateToAddressBarInput()
            }
            .buttonStyle(PrimaryActionButtonStyle())

            if includeScopeBadge {
                StatusBadge(
                    title: browser.isEnforcingAllowlist ? "Allowlist" : "Open",
                    systemImage: browser.isEnforcingAllowlist ? "checkmark.shield.fill" : "globe",
                    tone: browser.isEnforcingAllowlist ? .brand : .neutral
                )
            }

            if includeImmersiveButton {
                fullscreenToggleButton
            }
        }
    }

    @ViewBuilder
    private var navigationErrorBanner: some View {
        if let errorMessage = browser.navigationErrorMessage {
            CardContainer(padding: StudyLockSpacing.sm) {
                HStack(spacing: StudyLockSpacing.sm) {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundStyle(StudyLockTheme.warningAmber)
                    Text(errorMessage)
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Reload") {
                        browser.reload()
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                }
            }
        }
    }

    private var allowedWebsitesQuickBar: some View {
        WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
            Text("Allowed:")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.tertiaryText)
                .padding(.vertical, 5)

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
        VStack(spacing: StudyLockSpacing.md) {
            Image(systemName: "globe.badge.chevron.backward")
                .font(.system(size: 40))
                .foregroundStyle(StudyLockTheme.primaryAccent)

            Text("Ready for Focused Browsing")
                .font(StudyLockTypography.sectionTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

            Text(
                browser.allowedWebsites.isEmpty
                    ? "No websites are configured in '\(browser.activeScopeName)'. All external HTTP/HTTPS navigation is currently blocked."
                    : "Select one of your \(browser.allowedWebsites.count) allowed websites above or enter an allowed URL in the address bar."
            )
            .font(StudyLockTypography.body)
            .foregroundStyle(StudyLockTheme.secondaryText)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 460)

            if !browser.allowedWebsites.isEmpty {
                Button("Open Study Homepage") {
                    browser.openHomepageOrFirstAllowedSite()
                }
                .buttonStyle(PrimaryActionButtonStyle())
            }
        }
        .padding(StudyLockSpacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StudyLockTheme.cardSurface)
    }

    private func blockedOverlay(for blocked: BlockedNavigationState) -> some View {
        VStack(spacing: StudyLockSpacing.md) {
            Image(systemName: "hand.raised.slash.fill")
                .font(.system(size: 44))
                .foregroundStyle(StudyLockTheme.dangerCrimson)

            StatusBadge(title: "Navigation Blocked", systemImage: "shield.slash", tone: .danger)

            Text(blocked.headline)
                .font(StudyLockTypography.sectionTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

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
            }

            Text(blocked.explanation)
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)

            HStack(spacing: StudyLockSpacing.sm) {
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
        .padding(StudyLockSpacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StudyLockTheme.cardSurface)
    }

    private var limitationNoticeCard: some View {
        CardContainer(padding: StudyLockSpacing.sm) {
            HStack(spacing: StudyLockSpacing.sm) {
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
        Group {
            Button("Focus Address Bar") {
                isAddressBarFocused = true
            }
            .keyboardShortcut("l", modifiers: .command)

            if isImmersive && !browser.isHTMLFullscreenActive {
                Button("Exit Immersive Browser") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        coordinator.exitBrowserImmersive(restoreSidebar: true)
                    }
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0.001)
        .accessibilityHidden(true)
    }
}
