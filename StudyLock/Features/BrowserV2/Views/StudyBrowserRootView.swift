import AppKit
import SwiftUI

struct StudyBrowserRootView: View {
    @Bindable var coordinator: AppCoordinator
    @Bindable var browser: BrowserController
    @FocusState private var addressBarFocused: Bool

    private var isImmersive: Bool {
        coordinator.isBrowserImmersive
    }

    private var addressPlaceholder: String {
        browser.isEnforcingAllowlist ? "Enter an allowed website" : "Search or enter a website"
    }

    private var emptyStateMessage: String {
        if let homepage = browser.browserSettings.validatedHomepageURL {
            return "Study homepage: \(homepage.host ?? homepage.absoluteString)"
        }
        return browser.isEnforcingAllowlist
            ? "Enter an allowed website address to begin browsing."
            : "Search the web or enter a website address to begin browsing."
    }

    var body: some View {
        GeometryReader { geometry in
            let workspaceSize = isImmersive || coordinator.isBrowserWorkspaceFullscreen
                ? geometry.size
                : BrowserWorkspaceMetrics.normalWorkspaceSize(for: geometry.size)

            VStack(spacing: isImmersive ? 0 : StudyLockSpacing.sm) {
                if isImmersive {
                    VStack(spacing: 0) {
                        tabStrip
                        immersiveToolbar
                    }
                } else {
                    VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                        header
                        tabStrip
                        toolbar
                        if !browser.allowedWebsites.isEmpty {
                            allowedSites
                        }
                        if let message = browser.navigationErrorMessage {
                            navigationError(message)
                        }
                    }
                    .padding(.horizontal, StudyLockSpacing.pagePadding)
                    .padding(.top, StudyLockSpacing.lg)
                }

                browserContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: isImmersive ? 0 : StudyLockSpacing.cardRadius))
                    .overlay {
                        if !isImmersive {
                            RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius)
                                .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
                        }
                    }
                    .padding(.horizontal, isImmersive ? 0 : StudyLockSpacing.pagePadding)
                    .layoutPriority(1)

                if !isImmersive {
                    limitationNotice
                        .padding(.horizontal, StudyLockSpacing.pagePadding)
                        .padding(.bottom, StudyLockSpacing.sm)
                }
            }
            .frame(width: workspaceSize.width, height: workspaceSize.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(StudyLockTheme.canvasBackground)
        .onExitCommand {
            if addressBarFocused {
                addressBarFocused = false
            } else if !browser.isHTMLFullscreenActive && isImmersive {
                coordinator.exitBrowserImmersive(restoreSidebar: true)
            }
        }
        .background {
            Button("Focus Address Bar") {
                addressBarFocused = true
            }
            .keyboardShortcut("l", modifiers: .command)
            .frame(width: 0, height: 0)
            .opacity(0.001)
            .accessibilityHidden(true)
            Button("New Tab", action: createNewTab)
                .keyboardShortcut("t", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0.001)
                .accessibilityHidden(true)
            Button("Close Tab", action: browser.closeActiveTab)
                .keyboardShortcut("w", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0.001)
                .accessibilityHidden(true)
            Button("Reload", action: browser.reload)
                .keyboardShortcut("r", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0.001)
                .accessibilityHidden(true)
            Button("Back", action: browser.goBack)
                .keyboardShortcut("[", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0.001)
                .accessibilityHidden(true)
            Button("Forward", action: browser.goForward)
                .keyboardShortcut("]", modifiers: .command)
                .frame(width: 0, height: 0)
                .opacity(0.001)
                .accessibilityHidden(true)
            Button("Previous Tab") {
                browser.selectAdjacentTab(offset: -1)
            }
            .keyboardShortcut(.tab, modifiers: [.control, .shift])
            .frame(width: 0, height: 0)
            .opacity(0.001)
            .accessibilityHidden(true)
            Button("Previous Tab") {
                browser.selectAdjacentTab(offset: -1)
            }
            .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            .frame(width: 0, height: 0)
            .opacity(0.001)
            .accessibilityHidden(true)
            Button("Next Tab") {
                browser.selectAdjacentTab(offset: 1)
            }
            .keyboardShortcut(.tab, modifiers: .control)
            .frame(width: 0, height: 0)
            .opacity(0.001)
            .accessibilityHidden(true)
            Button("Next Tab") {
                browser.selectAdjacentTab(offset: 1)
            }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            .frame(width: 0, height: 0)
            .opacity(0.001)
            .accessibilityHidden(true)
        }
        .onChange(of: addressBarFocused) { _, isFocused in
            guard isFocused else { return }
            Task { @MainActor in
                await Task.yield()
                (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectAll(nil)
            }
        }
    }

    private func createNewTab() {
        browser.newTab()
        addressBarFocused = true
    }

    @ViewBuilder
    private func tabIcon(_ tab: BrowserTab) -> some View {
        if let data = tab.faviconData, let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: 14, height: 14)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .accessibilityHidden(true)
        } else {
            Image(systemName: "globe")
                .foregroundStyle(
                    tab.id == browser.activeTabID
                        ? StudyLockTheme.primaryAccent
                        : StudyLockTheme.secondaryText
                )
                .accessibilityHidden(true)
        }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: StudyLockSpacing.md) {
                headerTitle
                Spacer(minLength: StudyLockSpacing.sm)
                headerActions
            }
            VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                headerTitle
                headerActions
            }
        }
    }

    private var headerTitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Study Browser")
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text(browser.pageTitle.isEmpty ? "Browse the web inside StudyLock." : browser.pageTitle)
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .lineLimit(1)
        }
    }

    private var headerActions: some View {
        HStack(spacing: StudyLockSpacing.xs) {
            securityStatus
            if !browser.isSessionSnapshotLocked {
                previewButton
            }
            immersiveButton
            nativeFullscreenButton
        }
    }

    private var toolbar: some View {
        CardContainer(padding: StudyLockSpacing.sm) {
            VStack(spacing: StudyLockSpacing.xs) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: StudyLockSpacing.xs) {
                        navigationControls(minimumAddressWidth: 160)
                        workspaceFullscreenButton
                    }
                    VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                        navigationControls(minimumAddressWidth: 140)
                        HStack {
                            Spacer(minLength: 0)
                            workspaceFullscreenButton
                        }
                    }
                }
                if browser.isLoading {
                    ProgressView(value: max(0.05, browser.estimatedProgress))
                        .progressViewStyle(.linear)
                        .tint(StudyLockTheme.primaryAccent)
                }
            }
        }
    }

    private var tabStrip: some View {
        HStack(spacing: StudyLockSpacing.xs) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: StudyLockSpacing.xs) {
                    ForEach(browser.tabs) { tab in
                        HStack(spacing: 0) {
                            Button {
                                browser.selectTab(tab.id)
                            } label: {
                                HStack(spacing: StudyLockSpacing.xs) {
                                    if tab.isLoading {
                                        ProgressView()
                                            .controlSize(.small)
                                            .tint(StudyLockTheme.primaryAccent)
                                    } else {
                                        tabIcon(tab)
                                    }
                                    Text(tab.displayTitle)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                .font(StudyLockTypography.caption)
                                .foregroundStyle(StudyLockTheme.primaryText)
                                .frame(minWidth: 76, maxWidth: 168, alignment: .leading)
                                .padding(.leading, StudyLockSpacing.sm)
                                .padding(.vertical, StudyLockSpacing.xs + 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Switch to \(tab.displayTitle)")
                            .accessibilityAddTraits(tab.id == browser.activeTabID ? .isSelected : [])

                            Button {
                                browser.closeTab(tab.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(StudyLockTheme.secondaryText)
                                    .frame(width: 24, height: 26)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Close \(tab.displayTitle)")
                        }
                        .background(
                            RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                                .fill(
                                    tab.id == browser.activeTabID
                                        ? StudyLockTheme.accentSelection
                                        : StudyLockTheme.cardSurface
                                )
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                                .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
                        }
                    }
                }
            }

            Button(action: createNewTab) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(BrandIconButtonStyle())
            .accessibilityLabel("New Tab")
            .help("New Tab (⌘T)")
        }
        .padding(.horizontal, isImmersive ? StudyLockSpacing.md : 0)
        .padding(.vertical, StudyLockSpacing.xs)
        .background(isImmersive ? StudyLockTheme.canvasBackground : .clear)
    }

    private var immersiveToolbar: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudyLockSpacing.xs) {
                    navigationControls(minimumAddressWidth: 190)
                    immersiveActions
                }
                VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                    navigationControls(minimumAddressWidth: 140)
                    immersiveActions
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
            if let message = browser.navigationErrorMessage {
                navigationError(message)
                    .padding(.horizontal, StudyLockSpacing.md)
                    .padding(.vertical, StudyLockSpacing.xs)
            }
            Divider()
        }
    }

    private var immersiveActions: some View {
        HStack(spacing: StudyLockSpacing.xs) {
            securityStatus
            if !browser.isSessionSnapshotLocked {
                previewButton
            }
            immersiveButton
            workspaceFullscreenButton
            nativeFullscreenButton
        }
    }

    private func navigationControls(minimumAddressWidth: CGFloat) -> some View {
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
                browser.openHomepage()
            } label: {
                Image(systemName: "house")
            }
            .buttonStyle(BrandIconButtonStyle())
            .disabled(browser.browserSettings.validatedHomepageURL == nil)
            .accessibilityLabel("Home")
            .help("Open the configured study homepage")

            Button {
                browser.isLoading ? browser.stopLoading() : browser.reload()
            } label: {
                Image(systemName: browser.isLoading ? "xmark" : "arrow.clockwise")
            }
            .buttonStyle(BrandIconButtonStyle())
            .disabled(browser.currentURL == nil && browser.lastFailedURL == nil && !browser.isLoading)
            .accessibilityLabel(
                browser.isLoading
                    ? "Stop loading"
                    : (browser.lastFailedURL != nil ? "Retry" : "Reload")
            )

            TextField(
                addressPlaceholder,
                text: Binding(
                    get: { browser.addressBarText },
                    set: { browser.setAddressBarText($0) }
                )
            )
            .textFieldStyle(.plain)
            .brandTextField(isFocused: addressBarFocused)
            .focused($addressBarFocused)
            .frame(minWidth: minimumAddressWidth, maxWidth: .infinity)
            .layoutPriority(1)
            .onSubmit {
                browser.navigateToAddressBarInput()
            }
            .accessibilityLabel("Website address")

            Button("Go", action: browser.navigateToAddressBarInput)
                .buttonStyle(PrimaryActionButtonStyle())
        }
    }

    private var securityStatus: some View {
        StatusBadge(
            title: browser.isEnforcingAllowlist ? "Allowlist Active" : "Open Browser",
            systemImage: browser.isEnforcingAllowlist ? "checkmark.shield.fill" : "globe",
            tone: browser.isEnforcingAllowlist ? .brand : .neutral
        )
    }

    private var previewButton: some View {
        Button {
            coordinator.setPreviewAllowlistEnabled(!coordinator.isPreviewAllowlistEnabled)
        } label: {
            Label(
                "Preview Allowlist",
                systemImage: coordinator.isPreviewAllowlistEnabled ? "checkmark.shield.fill" : "shield"
            )
        }
        .buttonStyle(SecondaryActionButtonStyle(isSelected: coordinator.isPreviewAllowlistEnabled))
        .accessibilityValue(coordinator.isPreviewAllowlistEnabled ? "On" : "Off")
    }

    private var immersiveButton: some View {
        Button {
            coordinator.toggleBrowserImmersive()
        } label: {
            Image(systemName: isImmersive
                  ? "arrow.down.right.and.arrow.up.left"
                  : "arrow.up.left.and.arrow.down.right")
        }
        .buttonStyle(BrandIconButtonStyle(isSelected: isImmersive))
        .help(isImmersive ? "Exit browser immersive mode (Esc)" : "Enter browser immersive mode")
        .accessibilityLabel(isImmersive ? "Exit browser immersive mode" : "Enter browser immersive mode")
    }

    private var workspaceFullscreenButton: some View {
        Button {
            coordinator.toggleBrowserWorkspaceFullscreen()
        } label: {
            Image(systemName: coordinator.isBrowserWorkspaceFullscreen
                  ? "arrow.down.right.and.arrow.up.left"
                  : "arrow.up.left.and.arrow.down.right")
        }
        .buttonStyle(BrandIconButtonStyle(isSelected: coordinator.isBrowserWorkspaceFullscreen))
        .help(coordinator.isBrowserWorkspaceFullscreen ? "Exit browser fullscreen" : "Expand browser workspace")
        .accessibilityLabel(coordinator.isBrowserWorkspaceFullscreen ? "Exit browser fullscreen" : "Enter browser fullscreen")
    }

    private var nativeFullscreenButton: some View {
        Button {
            coordinator.toggleNativeWindowFullscreen()
        } label: {
            Image(systemName: coordinator.isNativeFullscreen
                  ? "arrow.down.right.and.arrow.up.left"
                  : "macwindow")
        }
        .buttonStyle(BrandIconButtonStyle(isSelected: coordinator.isNativeFullscreen))
        .help(coordinator.isNativeFullscreen ? "Exit macOS fullscreen" : "Enter macOS fullscreen")
        .accessibilityLabel(coordinator.isNativeFullscreen ? "Exit macOS fullscreen" : "Enter macOS fullscreen")
    }

    private var allowedSites: some View {
        HStack(spacing: StudyLockSpacing.xs) {
            Text("Allowed:")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.tertiaryText)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: StudyLockSpacing.xs) {
                    ForEach(browser.allowedWebsites) { entry in
                        Button {
                            browser.openAllowedWebsite(entry)
                        } label: {
                            Label(
                                entry.domain,
                                systemImage: browser.isActiveDomainRule(entry) ? "checkmark.circle.fill" : "globe"
                            )
                            .font(StudyLockTypography.caption)
                        }
                        .buttonStyle(SecondaryActionButtonStyle(isSelected: browser.isActiveDomainRule(entry)))
                    }
                }
            }
        }
    }

    private var browserContent: some View {
        ZStack {
            BrowserWebViewContainer(controller: browser)
                .id(browser.activeTabID)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let blocked = browser.blockedState {
                blockedNavigation(blocked)
            } else if browser.currentURL == nil && !browser.isLoading {
                if let message = browser.navigationErrorMessage {
                    failedNavigation(message)
                } else {
                    emptyState
                }
            }
        }
        .background(StudyLockTheme.cardSurface)
    }

    private var emptyState: some View {
        VStack(spacing: StudyLockSpacing.md) {
            Image(systemName: "globe")
                .font(.system(size: 38))
                .foregroundStyle(StudyLockTheme.primaryAccent)
            Text("Study Browser")
                .font(StudyLockTypography.sectionTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text(emptyStateMessage)
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .multilineTextAlignment(.center)

            HStack(spacing: StudyLockSpacing.xs) {
                TextField(
                    addressPlaceholder,
                    text: Binding(
                        get: { browser.addressBarText },
                        set: { browser.setAddressBarText($0) }
                    )
                )
                .textFieldStyle(.plain)
                .brandTextField(isFocused: addressBarFocused)
                .focused($addressBarFocused)
                .frame(maxWidth: 420)
                .onSubmit {
                    browser.navigateToAddressBarInput()
                }
                .accessibilityLabel(Text(addressPlaceholder))

                Button("Go", action: browser.navigateToAddressBarInput)
                    .buttonStyle(PrimaryActionButtonStyle())
            }

            if browser.browserSettings.validatedHomepageURL != nil {
                Button("Open Study Homepage", action: browser.openHomepage)
                    .buttonStyle(PrimaryActionButtonStyle())
            }
        }
        .padding(StudyLockSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func blockedNavigation(_ error: BrowserError) -> some View {
        VStack(spacing: StudyLockSpacing.md) {
            Image(systemName: "hand.raised.slash.fill")
                .font(.system(size: 40))
                .foregroundStyle(StudyLockTheme.dangerCrimson)
            StatusBadge(title: "Navigation Blocked", systemImage: "shield.slash", tone: .danger)
            Text(error.message)
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.primaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)
            if let environmentName = error.environmentName {
                Text("Policy: \(environmentName)")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
            }
            if !error.urlString.isEmpty {
                Text(error.urlString)
                    .font(StudyLockTypography.monoCode)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: StudyLockSpacing.xs) {
                if browser.canGoBack {
                    Button("Go Back", action: browser.goBack)
                        .buttonStyle(SecondaryActionButtonStyle())
                }
                Button("Return to Study", action: browser.returnToStudy)
                    .buttonStyle(PrimaryActionButtonStyle())
            }
        }
        .padding(StudyLockSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StudyLockTheme.cardSurface)
    }

    private func failedNavigation(_ message: String) -> some View {
        VStack(spacing: StudyLockSpacing.md) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 36))
                .foregroundStyle(StudyLockTheme.dangerCrimson)
            Text("Unable to Load Website")
                .font(StudyLockTypography.sectionTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text(message)
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
            Button("Try Again", action: browser.reload)
                .buttonStyle(PrimaryActionButtonStyle())
        }
        .padding(StudyLockSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func navigationError(_ message: String) -> some View {
        CardContainer(padding: StudyLockSpacing.sm) {
            HStack(spacing: StudyLockSpacing.sm) {
                Label(message, systemImage: "wifi.exclamationmark")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.primaryText)
                    .lineLimit(2)
                Spacer()
                Button("Retry", action: browser.reload)
                    .buttonStyle(SecondaryActionButtonStyle())
                Button {
                    browser.dismissError()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(BrandIconButtonStyle())
                .accessibilityLabel("Dismiss navigation error")
            }
        }
    }

    private var limitationNotice: some View {
        CardContainer(padding: StudyLockSpacing.sm) {
            HStack(spacing: StudyLockSpacing.xs) {
                Image(systemName: "info.circle")
                    .foregroundStyle(StudyLockTheme.secondaryText)
                Text("This browser uses macOS Safari's WebKit engine and enforces your allowlist, so non-allowed sites such as google.com cannot load. Safari.app itself cannot be limited to a URL allowlist, so external browsers stay blocked during a locked session.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
