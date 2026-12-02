# StudyLock — Study Browser Code & Architecture Export

> Self-contained code and layout export for diagnosing Study Browser tab UI / WebView / layout issues.

---

## Architecture & Directory Structure

```text
StudyLock/
├── App/
│   ├── StudyLockApp.swift                 # WindowGroup, defaultSize(1180x760), minWidth 760x540, SidebarCommands
│   ├── RootContainerView.swift            # NavigationSplitView sidebar + detailContent switch (routes .browser -> StudyBrowserView)
│   └── AppCoordinator.swift               # Selected section, sidebarColumnState, isBrowserImmersive toggle/exit
├── Features/
│   └── Browser/
│       └── StudyBrowserView.swift         # Header, URL toolbar, quick-access domain chips, immersive bar, WKWebView container, overlays
├── Core/
│   └── StudyBrowser/
│       ├── StudyWebView.swift             # NSViewRepresentable wrapping persistent WKWebView
│       ├── StudyBrowserViewModel.swift    # WKWebView ownership, KVO progress/title/nav, WKNavigationDelegate & WKUIDelegate bridge
│       └── StudyBrowserNavigationPolicy.swift # Allowlist URL/scheme/subframe/popup policy evaluator
├── Components/
│   ├── ResponsiveLayoutComponents.swift   # StudyLockScrollPage, WrappingFlowLayout, SidebarColumnState
│   ├── CardContainer.swift                # Card surface + hairline/highlight stroke
│   └── StatusBadge.swift                  # Status pills used in browser header & nav bar
└── DesignSystem/
    ├── StudyLockButtonStyles.swift        # PrimaryActionButtonStyle, SecondaryActionButtonStyle, BrandIconButtonStyle, brandTextField
    ├── StudyLockTheme.swift               # Dynamic color token facade
    ├── ThemeSystem.swift                  # Light/Dark hex pairs + ThemeManager
    ├── StudyLockSpacing.swift             # Spacing constants & radii
    └── StudyLockTypography.swift          # Font styles

Tests/
└── StudyBrowserTests/
    ├── StudyBrowserTests.swift
    └── ResponsiveLayoutAndFullscreenTests.swift
```

## View & State Ownership Chain

1. `StudyLockApp` holds `@State private var coordinator: AppCoordinator` and configures `.frame(minWidth: 760, minHeight: 540)` + `.defaultSize(width: 1180, height: 760)` + `SidebarCommands()`.
2. `RootContainerView` renders `NavigationSplitView(columnVisibility: splitViewVisibilityBinding)` whose `detail` switches cleanly on `coordinator.selectedSection`. For `.browser`, it mounts `StudyBrowserView(coordinator: coordinator)` directly (outside `StudyLockScrollPage`, so `WKWebView` fills available width & height).
3. `StudyBrowserView` switches layout via `coordinator.isBrowserImmersive` (`if isImmersive { immersiveTopBar } else { headerSection + toolbarCard + allowedWebsitesQuickBar }`), and switches `browserContainer` (`if isImmersive { browserViewport... } else { browserViewport...clipShape... }`) around `StudyWebView(viewModel: browser)`.
4. `StudyWebView` (`NSViewRepresentable`) calls `viewModel.resolveOrCreateWebView()` once in `makeNSView` and `viewModel.attach(webView: nsView)` in `updateNSView`.

---

## 1. Study Browser UI & WebKit Layer

### `StudyLock/Features/Browser/StudyBrowserView.swift` (426 lines)

```swift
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
```

### `StudyLock/Core/StudyBrowser/StudyBrowserViewModel.swift` (484 lines)

```swift
import Foundation
import Observation
import os
import WebKit

struct BlockedNavigationState: Equatable, Sendable {
    let blockedURLString: String
    let reason: WebsiteBlockReason
    let environmentName: String
    let timestamp: Date

    var headline: String {
        switch reason {
        case .unsupportedScheme:
            "Unsupported URL Scheme Blocked"
        case .ipAddressBlocked:
            "Direct IP Navigation Blocked"
        case .emptyAllowlist:
            "No Allowed Websites Configured"
        case .hostNotAllowlisted, .invalidURL:
            "Website Blocked by Study Environment"
        }
    }

    var explanation: String {
        "\(reason.userMessage) StudyLock's built-in browser enforces allowlist rules only inside StudyLock and does not control external browsers."
    }
}

@MainActor
@Observable
final class StudyBrowserViewModel {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "StudyBrowserViewModel")

    var addressBarText: String = ""
    private(set) var currentURL: URL?
    private(set) var pageTitle: String = ""
    private(set) var isLoading: Bool = false
    private(set) var estimatedProgress: Double = 0
    private(set) var canGoBack: Bool = false
    private(set) var canGoForward: Bool = false
    private(set) var blockedState: BlockedNavigationState?
    private(set) var navigationErrorMessage: String?
    private(set) var blockedSubframeCount: Int = 0
    private(set) var lastEvaluatedDecision: BrowserNavigationDecision?
    private(set) var isHTMLFullscreenActive: Bool = false

    private(set) var allowedWebsites: [AllowedWebsiteEntry] = []
    private(set) var browserSettings: BrowserSettings = BrowserSettings()
    private(set) var isEnforcingAllowlist: Bool = true
    private(set) var activeScopeName: String = "Default Study Environment"
    private(set) var isSessionSnapshotLocked: Bool = false

    private var webView: WKWebView?
    private var delegateBridge: WebViewDelegateBridge?
    private var kvoObservations: [NSKeyValueObservation] = []

    init() {
        self.delegateBridge = WebViewDelegateBridge(owner: self)
    }

    /// Returns a persistent, safely configured `WKWebView` retained across SwiftUI layout,
    /// sidebar, and fullscreen transitions so page content and history are preserved.
    func resolveOrCreateWebView() -> WKWebView {
        if let existing = webView {
            return existing
        }
        let configuration = WKWebViewConfiguration()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        let created = WKWebView(frame: .zero, configuration: configuration)
        created.allowsBackForwardNavigationGestures = true
        attach(webView: created)
        return created
    }

    func attach(webView: WKWebView) {
        guard self.webView !== webView else { return }
        self.webView = webView
        webView.configuration.preferences.isElementFullscreenEnabled = true
        webView.navigationDelegate = delegateBridge
        webView.uiDelegate = delegateBridge
        observe(webView: webView)
    }

    func updateConfiguration(
        allowedWebsites: [AllowedWebsiteEntry],
        browserSettings: BrowserSettings,
        isEnforcingAllowlist: Bool,
        scopeName: String,
        isSessionSnapshotLocked: Bool
    ) {
        self.allowedWebsites = allowedWebsites
        self.browserSettings = browserSettings
        self.isEnforcingAllowlist = isEnforcingAllowlist
        self.activeScopeName = scopeName
        self.isSessionSnapshotLocked = isSessionSnapshotLocked

        if isEnforcingAllowlist, let currentURL {
            let decision = StudyBrowserNavigationPolicy.evaluate(
                url: currentURL,
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: allowedWebsites,
                browserSettings: browserSettings
            )
            if case let .block(reason, blockedString, _) = decision {
                webView?.stopLoading()
                self.currentURL = nil
                blockedState = BlockedNavigationState(
                    blockedURLString: blockedString,
                    reason: reason,
                    environmentName: scopeName,
                    timestamp: Date()
                )
            }
        }
    }

    func navigateToAddressBarInput() {
        navigationErrorMessage = nil
        switch StudyBrowserNavigationPolicy.parseAddressBarInput(addressBarText) {
        case let .loadableURL(url):
            load(url: url)
        case let .blocked(reason, rawInput):
            lastEvaluatedDecision = .block(reason: reason, blockedURLString: rawInput, isMainFrame: true)
            blockedState = BlockedNavigationState(
                blockedURLString: rawInput,
                reason: reason,
                environmentName: activeScopeName,
                timestamp: Date()
            )
        }
    }

    func isActiveDomainRule(_ entry: AllowedWebsiteEntry) -> Bool {
        guard let currentURL else { return false }
        return WebsiteAllowlistMatcher.evaluate(url: currentURL, against: [entry]).isAllowed
    }

    func handleHTMLFullscreenStateChange(_ state: WKWebView.FullscreenState) {
        switch state {
        case .enteringFullscreen, .inFullscreen:
            isHTMLFullscreenActive = true
        case .notInFullscreen, .exitingFullscreen:
            isHTMLFullscreenActive = false
        @unknown default:
            isHTMLFullscreenActive = false
        }
    }

    func openAllowedWebsite(_ entry: AllowedWebsiteEntry) {
        let domain = entry.domain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty, let url = URL(string: "https://\(domain)") else { return }
        load(url: url)
    }

    func openHomepageOrFirstAllowedSite() {
        if let homepage = browserSettings.validatedHomepageURL {
            let decision = StudyBrowserNavigationPolicy.evaluate(
                url: homepage,
                isForMainFrame: true,
                isEnforcingAllowlist: isEnforcingAllowlist,
                allowedWebsites: allowedWebsites,
                browserSettings: browserSettings
            )
            if decision.isAllowed {
                load(url: homepage)
                return
            }
        }
        if let first = allowedWebsites.first {
            openAllowedWebsite(first)
        } else {
            returnToStudy()
        }
    }

    func load(url: URL) {
        navigationErrorMessage = nil
        let decision = StudyBrowserNavigationPolicy.evaluate(
            url: url,
            isForMainFrame: true,
            isEnforcingAllowlist: isEnforcingAllowlist,
            allowedWebsites: allowedWebsites,
            browserSettings: browserSettings
        )
        lastEvaluatedDecision = decision

        switch decision {
        case .allow, .allowInCurrentTab:
            blockedState = nil
            addressBarText = url.absoluteString
            currentURL = url
            webView?.load(URLRequest(url: url))

        case let .block(reason, blockedString, _):
            Self.logger.info("Blocked browser navigation to '\(blockedString, privacy: .public)': \(reason.userMessage, privacy: .public)")
            blockedState = BlockedNavigationState(
                blockedURLString: blockedString,
                reason: reason,
                environmentName: activeScopeName,
                timestamp: Date()
            )
        }
    }

    func goBack() {
        blockedState = nil
        navigationErrorMessage = nil
        webView?.goBack()
    }

    func goForward() {
        blockedState = nil
        navigationErrorMessage = nil
        webView?.goForward()
    }

    func reload() {
        navigationErrorMessage = nil
        if blockedState != nil, let currentURL {
            load(url: currentURL)
            return
        }
        webView?.reload()
    }

    func stopLoading() {
        webView?.stopLoading()
    }

    func returnToStudy() {
        blockedState = nil
        navigationErrorMessage = nil
        if let currentURL {
            let decision = StudyBrowserNavigationPolicy.evaluate(
                url: currentURL,
                isForMainFrame: true,
                isEnforcingAllowlist: isEnforcingAllowlist,
                allowedWebsites: allowedWebsites,
                browserSettings: browserSettings
            )
            if decision.isAllowed {
                addressBarText = currentURL.absoluteString
                return
            }
        }
        if let homepage = browserSettings.validatedHomepageURL {
            let decision = StudyBrowserNavigationPolicy.evaluate(
                url: homepage,
                isForMainFrame: true,
                isEnforcingAllowlist: isEnforcingAllowlist,
                allowedWebsites: allowedWebsites,
                browserSettings: browserSettings
            )
            if decision.isAllowed {
                load(url: homepage)
                return
            }
        }
        if let first = allowedWebsites.first {
            openAllowedWebsite(first)
        } else {
            currentURL = nil
            addressBarText = ""
        }
    }

    func resetBrowserState(clearWebsiteData: Bool) {
        webView?.stopLoading()
        blockedState = nil
        navigationErrorMessage = nil
        blockedSubframeCount = 0
        currentURL = nil
        pageTitle = ""
        addressBarText = ""
        isLoading = false
        estimatedProgress = 0

        if clearWebsiteData {
            let dataTypes = WKWebsiteDataStore.allWebsiteDataTypes()
            WKWebsiteDataStore.default().removeData(ofTypes: dataTypes, modifiedSince: .distantPast) {
                Self.logger.info("Cleared WKWebsiteDataStore browsing data after session completion.")
            }
        }
    }

    func evaluateNavigationAction(url: URL?, isForMainFrame: Bool, isNewWindowRequest: Bool) -> BrowserNavigationDecision {
        let decision = StudyBrowserNavigationPolicy.evaluate(
            url: url,
            isForMainFrame: isForMainFrame,
            isNewWindowRequest: isNewWindowRequest,
            isEnforcingAllowlist: isEnforcingAllowlist,
            allowedWebsites: allowedWebsites,
            browserSettings: browserSettings
        )
        lastEvaluatedDecision = decision

        switch decision {
        case .allow, .allowInCurrentTab:
            if isForMainFrame {
                blockedState = nil
                navigationErrorMessage = nil
            }
        case let .block(reason, blockedString, mainFrame):
            if mainFrame {
                blockedState = BlockedNavigationState(
                    blockedURLString: blockedString,
                    reason: reason,
                    environmentName: activeScopeName,
                    timestamp: Date()
                )
            } else {
                blockedSubframeCount += 1
            }
            Self.logger.info("Policy blocked navigation (\(mainFrame ? "main" : "subframe", privacy: .public)): \(blockedString, privacy: .public)")
        }
        return decision
    }

    fileprivate func handleNavigationFinished(url: URL?) {
        if let url {
            currentURL = url
            addressBarText = url.absoluteString
        }
        navigationErrorMessage = nil
    }

    fileprivate func handleNavigationError(_ error: Error) {
        let nsError = error as NSError
        // WebKit fires NSURLErrorCancelled (-999) when our policy delegate cancels a blocked request.
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        // WebKitErrorFrameLoadInterruptedByPolicyChange (102) also fires on policy cancellation.
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 {
            return
        }
        Self.logger.error("WKWebView navigation error: \(error.localizedDescription, privacy: .public)")
        navigationErrorMessage = error.localizedDescription
    }

    private func observe(webView: WKWebView) {
        kvoObservations.forEach { $0.invalidate() }
        kvoObservations = [
            webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] _, change in
                guard let value = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.isLoading = value
                }
            },
            webView.observe(\.estimatedProgress, options: [.initial, .new]) { [weak self] _, change in
                guard let value = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.estimatedProgress = value
                }
            },
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] _, change in
                guard let value = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.canGoBack = value
                }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] _, change in
                guard let value = change.newValue else { return }
                Task { @MainActor [weak self] in
                    self?.canGoForward = value
                }
            },
            webView.observe(\.title, options: [.initial, .new]) { [weak self] _, change in
                guard let newTitle = change.newValue else { return }
                let resolved = newTitle ?? ""
                Task { @MainActor [weak self] in
                    self?.pageTitle = resolved
                }
            },
            webView.observe(\.url, options: [.initial, .new]) { [weak self] _, change in
                guard let newURL = change.newValue, let value = newURL else { return }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.blockedState == nil {
                        self.currentURL = value
                        self.addressBarText = value.absoluteString
                    }
                }
            },
            webView.observe(\.fullscreenState, options: [.initial, .new]) { [weak self] _, change in
                let rawState = change.newValue?.rawValue
                Task { @MainActor [weak self] in
                    guard let self,
                          let rawState,
                          let state = WKWebView.FullscreenState(rawValue: rawState) else { return }
                    self.handleHTMLFullscreenStateChange(state)
                }
            }
        ]
    }
}

@MainActor
private final class WebViewDelegateBridge: NSObject, WKNavigationDelegate, WKUIDelegate {
    weak var owner: StudyBrowserViewModel?

    init(owner: StudyBrowserViewModel) {
        self.owner = owner
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard let owner else {
            decisionHandler(.cancel)
            return
        }
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        let isNewWindow = navigationAction.targetFrame == nil
        let decision = owner.evaluateNavigationAction(
            url: navigationAction.request.url,
            isForMainFrame: isMainFrame,
            isNewWindowRequest: isNewWindow
        )
        switch decision {
        case .allow:
            decisionHandler(.allow)
        case let .allowInCurrentTab(url):
            decisionHandler(.cancel)
            webView.load(URLRequest(url: url))
        case .block:
            decisionHandler(.cancel)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
    ) {
        guard let owner else {
            decisionHandler(.cancel)
            return
        }
        let decision = owner.evaluateNavigationAction(
            url: navigationResponse.response.url,
            isForMainFrame: navigationResponse.isForMainFrame,
            isNewWindowRequest: false
        )
        decisionHandler(decision.isAllowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        owner?.handleNavigationFinished(url: webView.url)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        owner?.handleNavigationError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        owner?.handleNavigationError(error)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let owner else { return nil }
        let decision = owner.evaluateNavigationAction(
            url: navigationAction.request.url,
            isForMainFrame: true,
            isNewWindowRequest: true
        )
        if case let .allowInCurrentTab(url) = decision {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}
```

### `StudyLock/Core/StudyBrowser/StudyBrowserNavigationPolicy.swift` (116 lines)

```swift
import Foundation

enum BrowserNavigationDecision: Equatable, Sendable {
    case allow
    case allowInCurrentTab(URL)
    case block(reason: WebsiteBlockReason, blockedURLString: String, isMainFrame: Bool)

    var isAllowed: Bool {
        switch self {
        case .allow, .allowInCurrentTab: true
        case .block: false
        }
    }
}

enum BrowserAddressInputResult: Equatable, Sendable {
    case loadableURL(URL)
    case blocked(reason: WebsiteBlockReason, rawInput: String)
}

/// Pure, side-effect-free navigation policy evaluator for StudyLock's controlled browser.
enum StudyBrowserNavigationPolicy {
    private static let allowedSchemes: Set<String> = ["http", "https"]

    /// Parses user input from the browser address bar without permitting unsafe schemes.
    static func parseAddressBarInput(_ rawInput: String) -> BrowserAddressInputResult {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .blocked(reason: .invalidURL, rawInput: rawInput)
        }

        if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            return .blocked(reason: .invalidURL, rawInput: trimmed)
        }

        if let schemeRange = trimmed.range(of: "://") {
            let scheme = String(trimmed[..<schemeRange.lowerBound]).lowercased()
            guard allowedSchemes.contains(scheme) else {
                return .blocked(reason: .unsupportedScheme(scheme), rawInput: trimmed)
            }
            guard let url = URL(string: trimmed) else {
                return .blocked(reason: .invalidURL, rawInput: trimmed)
            }
            return .loadableURL(url)
        }

        // Catch `javascript:...`, `data:...`, `file:...`, `mailto:...` without `://`.
        if let colonIndex = trimmed.firstIndex(of: ":") {
            let beforeColon = String(trimmed[..<colonIndex])
            let afterColon = String(trimmed[trimmed.index(after: colonIndex)...])
            let portPrefix = afterColon.prefix(while: { $0.isNumber })
            let charAfterPort = afterColon.dropFirst(portPrefix.count).first
            let looksLikeHostPort = !beforeColon.isEmpty
                && beforeColon.contains(".")
                && !portPrefix.isEmpty
                && (charAfterPort == nil || charAfterPort == "/" || charAfterPort == "?" || charAfterPort == "#")

            if !looksLikeHostPort {
                return .blocked(reason: .unsupportedScheme(beforeColon.lowercased()), rawInput: trimmed)
            }
        }

        guard let url = URL(string: "https://\(trimmed)") else {
            return .blocked(reason: .invalidURL, rawInput: trimmed)
        }
        return .loadableURL(url)
    }

    static func evaluate(
        url: URL?,
        isForMainFrame: Bool,
        isNewWindowRequest: Bool = false,
        isEnforcingAllowlist: Bool,
        allowedWebsites: [AllowedWebsiteEntry],
        browserSettings: BrowserSettings
    ) -> BrowserNavigationDecision {
        guard let url else {
            return .block(reason: .invalidURL, blockedURLString: "", isMainFrame: isForMainFrame)
        }

        let scheme = url.scheme?.lowercased() ?? ""
        guard allowedSchemes.contains(scheme) else {
            return .block(
                reason: .unsupportedScheme(scheme.isEmpty ? "(missing)" : scheme),
                blockedURLString: url.absoluteString,
                isMainFrame: isForMainFrame
            )
        }

        if !isEnforcingAllowlist {
            if isNewWindowRequest {
                return browserSettings.openPopupsInCurrentTab
                    ? .allowInCurrentTab(url)
                    : .block(reason: .invalidURL, blockedURLString: url.absoluteString, isMainFrame: isForMainFrame)
            }
            return .allow
        }

        let matchDecision = WebsiteAllowlistMatcher.evaluate(url: url, against: allowedWebsites)
        switch matchDecision {
        case .allowed:
            if isNewWindowRequest {
                return browserSettings.openPopupsInCurrentTab
                    ? .allowInCurrentTab(url)
                    : .block(reason: .hostNotAllowlisted(host: url.host ?? url.absoluteString), blockedURLString: url.absoluteString, isMainFrame: isForMainFrame)
            }
            return .allow

        case let .blocked(reason):
            if !isForMainFrame && !browserSettings.blockDisallowedSubframes {
                return .allow
            }
            return .block(reason: reason, blockedURLString: url.absoluteString, isMainFrame: isForMainFrame)
        }
    }
}
```

### `StudyLock/Core/StudyBrowser/StudyWebView.swift` (14 lines)

```swift
import SwiftUI
import WebKit

struct StudyWebView: NSViewRepresentable {
    let viewModel: StudyBrowserViewModel

    func makeNSView(context: Context) -> WKWebView {
        viewModel.resolveOrCreateWebView()
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        viewModel.attach(webView: nsView)
    }
}
```

## 2. App Window, Navigation & State Coordination

### `StudyLock/App/StudyLockApp.swift` (120 lines)

```swift
import os
import SwiftData
import SwiftUI

@main
struct StudyLockApp: App {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "StudyLockApp")
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var coordinator: AppCoordinator

    private let modelContainer: ModelContainer
    private let lifecycleMonitor: SystemLifecycleMonitor
    private let startupError: String?

    init() {
        let container: ModelContainer
        let initError: String?

        do {
            let persistent = try PersistenceContainer.makeContainer(inMemory: false)
            try SeedDataProvider.seedIfNeeded(in: persistent.mainContext)
            container = persistent
            initError = nil
        } catch {
            Self.logger.error("Persistent container or seed initialization failed: \(error.localizedDescription, privacy: .public)")
            let fallback: ModelContainer
            do {
                fallback = try PersistenceContainer.makeContainer(inMemory: true)
            } catch let fallbackError {
                fatalError("Failed to initialize both persistent (\(error)) and in-memory (\(fallbackError)) ModelContainer")
            }

            var combinedError = "Local database initialization failed (\(error.localizedDescription)). Running in temporary in-memory mode."
            do {
                try SeedDataProvider.seedIfNeeded(in: fallback.mainContext)
            } catch let seedError {
                Self.logger.error("Fallback seed initialization failed: \(seedError.localizedDescription, privacy: .public)")
                combinedError += " Default presets could not be seeded (\(seedError.localizedDescription))."
            }
            container = fallback
            initError = combinedError
        }

        let keychainStore = LegacyMacOSKeychainStore()
        let integrityService = SessionIntegrityService(keychain: keychainStore)
        let auditLog = SecurityAuditLog(integrityService: integrityService)
        let rateLimiter = AuthorizationRateLimiter(integrityService: integrityService)
        let guardianService = GuardianAuthorizationService(
            keychain: keychainStore,
            rateLimiter: rateLimiter,
            auditLog: auditLog,
            integrityService: integrityService
        )

        var watchdogInitiallyEnabled = false
        var initialAppearance: AppearancePreference = .system
        do {
            let prefs = try container.mainContext.fetch(FetchDescriptor<AppPreferences>())
            watchdogInitiallyEnabled = prefs.first?.watchdogEnabled ?? false
            initialAppearance = prefs.first?.preferredAppearance ?? .system
        } catch {
            Self.logger.error("Failed reading AppPreferences for startup configuration: \(error.localizedDescription, privacy: .public)")
        }
        let watchdogService = WatchdogService(auditLog: auditLog, initiallyEnabled: watchdogInitiallyEnabled)
        let themeManager = ThemeManager(initialPreference: initialAppearance)

        let browserViewModel = StudyBrowserViewModel()
        let restrictionEngine = RestrictionEngine(
            browserViewModel: browserViewModel,
            recoveryStore: RestrictionRecoveryStore(integrityService: integrityService),
            auditLog: auditLog
        )
        let persistenceService = SwiftDataSessionPersistenceService(modelContext: container.mainContext)
        let environmentRepository = SwiftDataStudyEnvironmentRepository(modelContext: container.mainContext)
        let engine = SessionEngine(
            persistenceService: persistenceService,
            snapshotStore: ActiveSessionSnapshotStore(integrityService: integrityService),
            restrictionEngine: restrictionEngine,
            integrityService: integrityService,
            guardianService: guardianService,
            auditLog: auditLog,
            watchdogService: watchdogService
        )
        let appCoordinator = AppCoordinator(
            sessionEngine: engine,
            restrictionEngine: restrictionEngine,
            browserViewModel: browserViewModel,
            environmentRepository: environmentRepository,
            guardianService: guardianService,
            integrityService: integrityService,
            auditLog: auditLog,
            watchdogService: watchdogService,
            themeManager: themeManager
        )
        appCoordinator.performLaunchRecovery()

        self.modelContainer = container
        self.lifecycleMonitor = SystemLifecycleMonitor(engine: engine)
        self.startupError = initError
        self._coordinator = State(initialValue: appCoordinator)
    }

    var body: some Scene {
        WindowGroup("StudyLock") {
            RootContainerView(
                coordinator: coordinator,
                startupError: startupError
            )
            .frame(minWidth: 760, minHeight: 540)
            .onAppear {
                appDelegate.coordinator = coordinator
            }
        }
        .modelContainer(modelContainer)
        .defaultSize(width: 1180, height: 760)
        .commands {
            SidebarCommands()
        }
    }
}
```

### `StudyLock/App/RootContainerView.swift` (293 lines)

```swift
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
                let mapped: SidebarColumnState = (newVisibility == .detailOnly) ? .collapsed : .expanded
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

                List(coordinator.visibleSidebarSections, selection: $coordinator.selectedSection) { section in
                    let isSelected = coordinator.selectedSection == section
                    HStack(spacing: StudyLockSpacing.xs + 2) {
                        Image(systemName: section.systemImage)
                            .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? StudyLockTheme.primaryAccent : StudyLockTheme.secondaryText)
                            .frame(width: 18)

                        Text(section.title)
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(isSelected ? StudyLockTheme.primaryText : StudyLockTheme.secondaryText)

                        Spacer()
                    }
                    .padding(.vertical, 5)
                    .padding(.horizontal, StudyLockSpacing.xs)
                    .background(
                        RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                            .fill(isSelected ? StudyLockTheme.accentSelection : .clear)
                    )
                    .listRowBackground(Color.clear)
                    .tag(section)
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)

                Divider()

                sidebarStatusFooter
                    .padding(StudyLockSpacing.sm)
            }
            .background(StudyLockTheme.sidebarBackground)
            .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 255)
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(StudyLockTheme.canvasBackground)
        }
    }

    private var sidebarStatusFooter: some View {
        let restrictionSummary = coordinator.restrictionEngine.statusSummary
        let restrictionTone: BadgeTone = switch restrictionSummary.tone {
        case .active: .success
        case .partial, .browserOnly: .accent
        case .authorizationRequired, .unsupported, .configuredOnly, .uncertain: .warning
        case .failed, .recoveryRequired, .deactivationFailed: .danger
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
            StudyLockScrollPage {
                DashboardView(coordinator: coordinator)
            }
        case .activeSession:
            StudyLockScrollPage(maxContentWidth: 1120) {
                ActiveSessionContainerView(coordinator: coordinator)
            }
        case .sessionSetup:
            StudyLockScrollPage(maxContentWidth: 1120) {
                SessionSetupView(coordinator: coordinator)
            }
        case .environments:
            StudyLockScrollPage {
                StudyEnvironmentsView(coordinator: coordinator)
            }
        case .presets:
            StudyLockScrollPage {
                PresetsOverviewView(coordinator: coordinator)
            }
        case .browser:
            StudyBrowserView(coordinator: coordinator)
        case .history:
            StudyLockScrollPage {
                HistoryView()
            }
        case .settings:
            StudyLockScrollPage(maxContentWidth: 1120) {
                SettingsView(coordinator: coordinator)
            }
        }
    }
}
```

### `StudyLock/App/AppCoordinator.swift` (516 lines)

```swift
import AppKit
import Foundation
import Observation
import SwiftData

@MainActor
struct GuardianPromptRequest: Identifiable {
    let id = UUID()
    let action: ProtectedGuardianAction
    let sessionID: UUID?
    let onAuthorized: @MainActor (GuardianAuthorizationOutcome) -> Void
}

enum SidebarColumnState: String, Equatable, Sendable {
    case expanded
    case collapsed
}

enum AppNavigationSection: String, CaseIterable, Identifiable, Sendable {
    case dashboard
    case activeSession
    case sessionSetup
    case environments
    case presets
    case browser
    case history
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .activeSession: "Active Session"
        case .sessionSetup: "New Session"
        case .environments: "Environments"
        case .presets: "Presets"
        case .browser: "Study Browser"
        case .history: "History"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .activeSession: "timer"
        case .sessionSetup: "plus.circle"
        case .environments: "square.stack.3d.up"
        case .presets: "slider.horizontal.3"
        case .browser: "globe"
        case .history: "clock.arrow.circlepath"
        case .settings: "gearshape"
        }
    }
}

@MainActor
@Observable
final class AppCoordinator {
    var selectedSection: AppNavigationSection = .dashboard
    var sidebarColumnState: SidebarColumnState = .expanded
    private(set) var isBrowserImmersive: Bool = false
    private var sidebarStateBeforeImmersive: SidebarColumnState?

    let sessionEngine: SessionEngine
    let restrictionEngine: RestrictionEngine
    let browserViewModel: StudyBrowserViewModel
    let environmentRepository: (any StudyEnvironmentProviding)?
    let applicationCatalog: ApplicationCatalogService
    let guardianService: GuardianAuthorizationService
    let integrityService: SessionIntegrityService
    let auditLog: SecurityAuditLog
    let watchdogService: (any WatchdogControlling)?
    let themeManager: ThemeManager

    var environments: [StudyEnvironmentConfiguration] = []
    var selectedEnvironmentID: UUID?
    var sessionDraft = SessionConfigurationDraft()
    var lastErrorMessage: String?
    var showingQuitBlockedNotice = false
    var allowControlledQuit = false
    var pendingGuardianPrompt: GuardianPromptRequest?

    private var presentedCompletedSessionID: UUID?

    init(
        sessionEngine: SessionEngine,
        restrictionEngine: RestrictionEngine? = nil,
        browserViewModel: StudyBrowserViewModel? = nil,
        environmentRepository: (any StudyEnvironmentProviding)? = nil,
        applicationCatalog: ApplicationCatalogService = ApplicationCatalogService(),
        guardianService: GuardianAuthorizationService? = nil,
        integrityService: SessionIntegrityService? = nil,
        auditLog: SecurityAuditLog? = nil,
        watchdogService: (any WatchdogControlling)? = nil,
        themeManager: ThemeManager? = nil
    ) {
        let resolvedBrowser = browserViewModel ?? StudyBrowserViewModel()
        let resolvedRestrictions = restrictionEngine ?? RestrictionEngine(browserViewModel: resolvedBrowser)
        let resolvedIntegrity = integrityService ?? SessionIntegrityService()
        let resolvedAudit = auditLog ?? SecurityAuditLog(integrityService: resolvedIntegrity)
        let resolvedGuardian = guardianService ?? GuardianAuthorizationService(
            auditLog: resolvedAudit,
            integrityService: resolvedIntegrity
        )

        self.sessionEngine = sessionEngine
        self.restrictionEngine = resolvedRestrictions
        self.browserViewModel = resolvedBrowser
        self.environmentRepository = environmentRepository
        self.applicationCatalog = applicationCatalog
        self.guardianService = resolvedGuardian
        self.integrityService = resolvedIntegrity
        self.auditLog = resolvedAudit
        self.watchdogService = watchdogService
        self.themeManager = themeManager ?? ThemeManager()

        sessionEngine.onSessionCompleted = { [weak self] completedSession in
            self?.handleSessionCompleted(completedSession)
        }
        reloadEnvironments()
    }

    var displayedErrorMessage: String? {
        lastErrorMessage
            ?? sessionEngine.lastError?.localizedDescription
            ?? restrictionEngine.lastError?.localizedDescription
    }

    var canRetryPendingCompletion: Bool {
        sessionEngine.hasActiveSession && sessionEngine.remainingSeconds <= 0 && sessionEngine.lastError != nil
    }

    var canRetryRestrictionCleanup: Bool {
        restrictionEngine.currentState == .recoveryRequired || restrictionEngine.currentState == .deactivationFailed
    }

    var currentState: SessionState {
        sessionEngine.currentState
    }

    var isSessionLocked: Bool {
        sessionEngine.hasActiveSession || sessionEngine.currentState.isLocked
    }

    var activeOrSelectedEnvironment: StudyEnvironmentConfiguration? {
        if let selectedID = selectedEnvironmentID,
           let matched = environments.first(where: { $0.id == selectedID }) {
            return matched
        }
        return environments.first(where: \.isDefault) ?? environments.first
    }

    var visibleSidebarSections: [AppNavigationSection] {
        AppNavigationSection.allCases.filter { section in
            switch section {
            case .activeSession:
                sessionEngine.hasActiveSession || sessionEngine.lastCompletedSession != nil
            case .sessionSetup:
                !sessionEngine.hasActiveSession
            default:
                true
            }
        }
    }

    func reloadEnvironments() {
        guard let environmentRepository else { return }
        do {
            let loaded = try environmentRepository.fetchAll()
            environments = loaded
            if let currentID = selectedEnvironmentID, loaded.contains(where: { $0.id == currentID }) {
                selectedEnvironmentID = currentID
            } else {
                selectedEnvironmentID = loaded.first(where: \.isDefault)?.id ?? loaded.first?.id
            }
            syncBrowserPreviewIfIdle()
        } catch {
            lastErrorMessage = "Failed loading study environments: \(error.localizedDescription)"
        }
    }

    func selectEnvironment(_ environment: StudyEnvironmentConfiguration, applyToDraft: Bool = true) {
        selectedEnvironmentID = environment.id
        if applyToDraft && currentState.isConfigurationEditable {
            let preservedDuration = sessionDraft.durationMinutes
            let preservedGoal = sessionDraft.goal
            sessionDraft = environment.toSessionDraft(
                durationMinutes: preservedDuration,
                goalOverride: preservedGoal.isEmpty ? environment.summary : preservedGoal
            )
        }
        syncBrowserPreviewIfIdle()
    }

    func performLaunchRecovery() {
        let outcome = sessionEngine.recoverOnLaunch()
        switch outcome {
        case .restoredActive, .completedExpired:
            selectedSection = .activeSession
        case let .failed(error):
            lastErrorMessage = error.localizedDescription
        case .none, .recoveredFromInvalidSnapshot:
            syncBrowserPreviewIfIdle()
        }
    }

    func openNewSession(from preset: SessionPreset? = nil, preferences: AppPreferences? = nil) {
        guard !sessionEngine.hasActiveSession else {
            selectedSection = .activeSession
            return
        }
        guard sessionEngine.currentState.isConfigurationEditable else { return }

        let defaultDuration = min(
            SessionConfigurationDraft.maximumDurationMinutes,
            max(
                SessionConfigurationDraft.minimumDurationMinutes,
                preferences?.defaultDurationMinutes ?? 60
            )
        )

        if let preset {
            sessionDraft = preset.toDraft()
            sessionDraft.restrictionPolicy = RestrictionPolicy.fromStrictness(preset.strictness)
        } else if let env = activeOrSelectedEnvironment {
            sessionDraft = env.toSessionDraft(durationMinutes: defaultDuration)
        } else {
            let defaultStrictness = preferences?.defaultStrictness ?? .standardMultiApp
            sessionDraft = SessionConfigurationDraft(
                durationMinutes: defaultDuration,
                strictness: defaultStrictness,
                restrictionPolicy: RestrictionPolicy.fromStrictness(defaultStrictness)
            )
        }

        sessionDraft.hasScheduledStart = false
        sessionEngine.enterConfiguration()
        selectedSection = .sessionSetup
    }

    func openNewSession(from environment: StudyEnvironmentConfiguration, preferences: AppPreferences? = nil) {
        guard !sessionEngine.hasActiveSession else {
            selectedSection = .activeSession
            return
        }
        guard sessionEngine.currentState.isConfigurationEditable else { return }

        let defaultDuration = min(
            SessionConfigurationDraft.maximumDurationMinutes,
            max(
                SessionConfigurationDraft.minimumDurationMinutes,
                preferences?.defaultDurationMinutes ?? 60
            )
        )
        selectedEnvironmentID = environment.id
        sessionDraft = environment.toSessionDraft(durationMinutes: defaultDuration)
        sessionDraft.hasScheduledStart = false
        sessionEngine.enterConfiguration()
        selectedSection = .sessionSetup
    }

    func handleSectionSelectionChanged(to section: AppNavigationSection) {
        if section != .browser && isBrowserImmersive {
            exitBrowserImmersive(restoreSidebar: true)
        }
        if section == .sessionSetup {
            if sessionEngine.hasActiveSession {
                selectedSection = .activeSession
                return
            }
            sessionEngine.enterConfiguration()
        } else if section == .browser {
            syncBrowserPreviewIfIdle()
        }
    }

    func setSidebarColumnState(_ newState: SidebarColumnState) {
        sidebarColumnState = newState
        // If user explicitly re-expands the sidebar via native controls while immersive,
        // keep sidebar expanded and exit immersive mode without snapping sidebar closed.
        if isBrowserImmersive && newState == .expanded {
            isBrowserImmersive = false
            sidebarStateBeforeImmersive = nil
        }
    }

    func toggleSidebarVisibility() {
        setSidebarColumnState(sidebarColumnState == .expanded ? .collapsed : .expanded)
    }

    func enterBrowserImmersive() {
        selectedSection = .browser
        guard !isBrowserImmersive else { return }
        sidebarStateBeforeImmersive = sidebarColumnState
        sidebarColumnState = .collapsed
        isBrowserImmersive = true
    }

    func exitBrowserImmersive(restoreSidebar: Bool = true) {
        guard isBrowserImmersive else { return }
        isBrowserImmersive = false
        if restoreSidebar {
            sidebarColumnState = sidebarStateBeforeImmersive ?? .expanded
        }
        sidebarStateBeforeImmersive = nil
    }

    func toggleBrowserImmersive() {
        if isBrowserImmersive {
            exitBrowserImmersive(restoreSidebar: true)
        } else {
            enterBrowserImmersive()
        }
    }

    func cancelConfiguration() {
        guard sessionEngine.currentState.isConfigurationEditable else { return }
        sessionEngine.cancelConfiguration()
        sessionDraft = SessionConfigurationDraft()
        syncBrowserPreviewIfIdle()
        selectedSection = .dashboard
    }

    func startSession(durationSecondsOverride: TimeInterval? = nil) {
        do {
            _ = try sessionEngine.startSession(
                from: sessionDraft,
                durationSecondsOverride: durationSecondsOverride
            )
            lastErrorMessage = nil
            selectedSection = .activeSession
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func startExplicitlyUnrestrictedSession(durationSecondsOverride: TimeInterval? = nil) {
        var unrestrictedDraft = sessionDraft
        unrestrictedDraft.restrictionPolicy = RestrictionPolicy(
            preset: .custom,
            enforceBrowserAllowlist: false,
            enforceAppGuard: false,
            blockExternalBrowsers: false,
            enableForegroundKioskOptions: false,
            allowEarlyCancellation: true
        )
        do {
            _ = try sessionEngine.startSession(
                from: unrestrictedDraft,
                durationSecondsOverride: durationSecondsOverride
            )
            lastErrorMessage = nil
            selectedSection = .activeSession
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func cancelActiveSession(guardianOutcome: GuardianAuthorizationOutcome? = nil) {
        do {
            _ = try sessionEngine.cancelActiveSession(guardianOutcome: guardianOutcome)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func requestProtectedAction(
        _ action: ProtectedGuardianAction,
        requireEvenIfUnlocked: Bool = false,
        onAuthorized: @escaping @MainActor (GuardianAuthorizationOutcome) -> Void
    ) {
        let shouldGate = guardianService.isConfigured && (isSessionLocked || requireEvenIfUnlocked)
        if shouldGate {
            pendingGuardianPrompt = GuardianPromptRequest(
                action: action,
                sessionID: sessionEngine.activeSession?.sessionID,
                onAuthorized: onAuthorized
            )
        } else {
            onAuthorized(GuardianAuthorizationOutcome(authorized: true, action: action, authorizedAt: Date()))
        }
    }

    func requestCancelActiveSession() {
        requestProtectedAction(.endSessionEarly) { [weak self] outcome in
            self?.cancelActiveSession(guardianOutcome: outcome)
        }
    }

    func requestCancelAndQuit() {
        requestProtectedAction(.endSessionEarly) { [weak self] outcome in
            guard let self else { return }
            self.cancelActiveSession(guardianOutcome: outcome)
            if !self.isSessionLocked {
                self.allowControlledQuit = true
                NSApplication.shared.terminate(nil)
            }
        }
    }

    func requestRevokeAppGuardPermission() {
        requestProtectedAction(.disableRestriction) { [weak self] _ in
            self?.restrictionEngine.authorizationManager.revokeAppGuardAuthorization()
            self?.restrictionEngine.refreshCapabilities()
        }
    }

    func requestResetUncertainSession() {
        requestProtectedAction(.resetUncertainRecovery) { [weak self] outcome in
            guard let self else { return }
            do {
                try self.sessionEngine.resetUncertainSession(guardianOutcome: outcome)
                self.lastErrorMessage = nil
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    func retryPendingCompletion() {
        do {
            _ = try sessionEngine.retryPendingCompletion()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func retryPendingRestrictionCleanup() {
        do {
            try sessionEngine.retryPendingRestrictionCleanup()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func dismissError() {
        lastErrorMessage = nil
        sessionEngine.clearLastError()
        restrictionEngine.clearErrors()
    }

    func endSessionEarlyInDevelopment() {
        do {
            _ = try sessionEngine.completeActiveSession(reason: .endedEarlyInDevelopment)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    func dismissCompletedSession(goToHistory: Bool = false) {
        sessionEngine.clearCompletedBanner()
        sessionDraft = SessionConfigurationDraft()
        syncBrowserPreviewIfIdle()
        selectedSection = goToHistory ? .history : .dashboard
    }

    func openStudyBrowser() {
        syncBrowserPreviewIfIdle()
        selectedSection = .browser
        if browserViewModel.currentURL == nil {
            browserViewModel.openHomepageOrFirstAllowedSite()
        }
    }

    func syncBrowserPreviewIfIdle() {
        guard !sessionEngine.hasActiveSession else { return }
        if let env = activeOrSelectedEnvironment {
            browserViewModel.updateConfiguration(
                allowedWebsites: env.allowedWebsites,
                browserSettings: env.browserSettings,
                isEnforcingAllowlist: env.restrictionPolicy.enforceBrowserAllowlist,
                scopeName: "\(env.name) (Preview)",
                isSessionSnapshotLocked: false
            )
        } else {
            browserViewModel.updateConfiguration(
                allowedWebsites: sessionDraft.allowedWebsites,
                browserSettings: sessionDraft.effectiveBrowserSettings,
                isEnforcingAllowlist: sessionDraft.effectiveRestrictionPolicy.enforceBrowserAllowlist,
                scopeName: "Draft Preview",
                isSessionSnapshotLocked: false
            )
        }
    }

    private func handleSessionCompleted(_ session: StudySessionRecord) {
        guard presentedCompletedSessionID != session.sessionID else { return }
        presentedCompletedSessionID = session.sessionID
        if isBrowserImmersive {
            exitBrowserImmersive(restoreSidebar: true)
        }
        syncBrowserPreviewIfIdle()
        selectedSection = .activeSession
    }

    func completeOnboarding(preferences: AppPreferences?, context: ModelContext) {
        preferences?.hasCompletedOnboarding = true
        preferences?.updatedAt = Date()
        saveContext(context)
    }

    func saveContext(_ context: ModelContext) {
        do {
            try context.save()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }
}
```

## 3. Layout Helpers, Shared UI Components & Theme Tokens

### `StudyLock/Components/ResponsiveLayoutComponents.swift` (113 lines)

```swift
import SwiftUI

/// Wraps horizontal badge/chip collections cleanly onto additional lines when space is constrained.
struct WrappingFlowLayout: Layout {
    var horizontalSpacing: CGFloat = StudyLockSpacing.xs
    var verticalSpacing: CGFloat = StudyLockSpacing.xs

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalWidth: CGFloat = 0
        var totalHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth > 0 && rowWidth + horizontalSpacing + size.width > maxWidth {
                totalWidth = max(totalWidth, rowWidth)
                totalHeight += rowHeight + verticalSpacing
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth = rowWidth == 0 ? size.width : rowWidth + horizontalSpacing + size.width
                rowHeight = max(rowHeight, size.height)
            }
        }

        totalWidth = max(totalWidth, rowWidth)
        totalHeight += rowHeight
        return CGSize(width: totalWidth, height: totalHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var originX = bounds.minX
        var originY = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if originX > bounds.minX && originX + size.width > bounds.maxX {
                originX = bounds.minX
                originY += rowHeight + verticalSpacing
                rowHeight = 0
            }

            subview.place(
                at: CGPoint(x: originX, y: originY),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )

            originX += size.width + horizontalSpacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Shared scroll wrapper providing consistent margins and leading title alignment across scrollable views,
/// while allowing pages like Dashboard to expand across wide windows and readable forms to cap line lengths.
struct StudyLockScrollPage<Content: View>: View {
    private let maxContentWidth: CGFloat?
    private let content: Content

    init(maxContentWidth: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.maxContentWidth = maxContentWidth
        self.content = content()
    }

    var body: some View {
        ScrollView {
            Group {
                if let maxContentWidth {
                    content
                        .frame(maxWidth: maxContentWidth, alignment: .leading)
                } else {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(StudyLockSpacing.pagePadding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(StudyLockTheme.canvasBackground)
    }
}

/// Deterministic grid column calculations shared by adaptive screens and unit tests.
enum ResponsiveGridMetrics {
    static func metricColumnCount(forWidth availableWidth: CGFloat) -> Int {
        if availableWidth >= 960 { return 4 }
        if availableWidth >= 500 { return 2 }
        return 1
    }

    static func cardColumnCount(forWidth availableWidth: CGFloat) -> Int {
        if availableWidth >= 1060 { return 3 }
        if availableWidth >= 660 { return 2 }
        return 1
    }

    static func adaptiveColumns(count: Int, spacing: CGFloat = StudyLockSpacing.md) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: max(1, count))
    }
}
```

### `StudyLock/Components/CardContainer.swift` (44 lines)

```swift
import SwiftUI

struct CardContainer<Content: View>: View {
    private let padding: CGFloat
    private let fillHeight: Bool
    private let elevated: Bool
    private let isHighlighted: Bool
    private let content: Content

    init(
        padding: CGFloat = StudyLockSpacing.lg,
        fillHeight: Bool = false,
        elevated: Bool = false,
        isHighlighted: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.fillHeight = fillHeight
        self.elevated = elevated
        self.isHighlighted = isHighlighted
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(
                maxWidth: .infinity,
                maxHeight: fillHeight ? .infinity : nil,
                alignment: .topLeading
            )
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous)
                    .fill(elevated ? StudyLockTheme.elevatedSurface : StudyLockTheme.cardSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous)
                    .stroke(
                        isHighlighted ? StudyLockTheme.primaryAccent.opacity(0.65) : StudyLockTheme.hairlineBorder,
                        lineWidth: isHighlighted ? 1.5 : 1
                    )
            )
    }
}
```

### `StudyLock/Components/StatusBadge.swift` (73 lines)

```swift
import SwiftUI

enum BadgeTone {
    case neutral
    case brand
    case accent
    case success
    case warning
    case danger

    var foreground: Color {
        switch self {
        case .neutral: StudyLockTheme.secondaryText
        case .brand, .accent: StudyLockTheme.accentText
        case .success: StudyLockTheme.activeEmerald
        case .warning: StudyLockTheme.warningAmber
        case .danger: StudyLockTheme.dangerCrimson
        }
    }

    var background: Color {
        switch self {
        case .neutral:
            StudyLockTheme.subtleSurface
        case .brand, .accent:
            StudyLockTheme.accentSelection
        case .success, .warning, .danger:
            foreground.opacity(0.13)
        }
    }
}

struct StatusBadge: View {
    let title: String
    let systemImage: String
    var tone: BadgeTone = .neutral

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(StudyLockTypography.badge)
            .foregroundStyle(tone.foreground)
            .padding(.horizontal, StudyLockSpacing.xs + 2)
            .padding(.vertical, StudyLockSpacing.xxs)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                    .fill(tone.background)
            )
    }

    static func forSession(_ session: StudySessionRecord) -> StatusBadge {
        if session.state.isLocked && session.endedAt == nil {
            return StatusBadge(title: "Active", systemImage: "lock.fill", tone: .brand)
        }
        switch session.endReason {
        case .completedNormally, .recoveredExpired:
            return StatusBadge(
                title: session.endReason?.displayTitle ?? "Completed",
                systemImage: "checkmark.circle.fill",
                tone: .success
            )
        case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledByUser:
            return StatusBadge(
                title: session.endReason?.displayTitle ?? "Ended Early",
                systemImage: "flag.slash",
                tone: .warning
            )
        case .cancelledBeforeStart:
            return StatusBadge(title: "Cancelled", systemImage: "xmark.circle", tone: .neutral)
        case .none:
            return StatusBadge(title: session.state.displayTitle, systemImage: "clock", tone: .neutral)
        }
    }
}
```

### `StudyLock/DesignSystem/StudyLockButtonStyles.swift` (217 lines)

```swift
import SwiftUI

struct PrimaryActionButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var foreground: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        PrimaryActionButtonBody(
            configuration: configuration,
            customTint: tint,
            customForeground: foreground
        )
    }
}

private struct PrimaryActionButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let customTint: Color?
    let customForeground: Color?

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var resolvedBackground: Color {
        if let customTint {
            let opacity = isEnabled ? (configuration.isPressed ? 0.85 : (isHovered ? 0.92 : 1.0)) : 0.45
            return customTint.opacity(opacity)
        }
        if !isEnabled {
            return StudyLockTheme.primaryAccent.opacity(0.45)
        }
        if configuration.isPressed {
            return StudyLockTheme.accentPressed
        }
        if isHovered {
            return StudyLockTheme.accentHover
        }
        return StudyLockTheme.primaryAccent
    }

    private var resolvedForeground: Color {
        if let customForeground {
            return isEnabled ? customForeground : customForeground.opacity(0.7)
        }
        if customTint != nil {
            return .white
        }
        return isEnabled ? StudyLockTheme.accentForeground : StudyLockTheme.accentForeground.opacity(0.65)
    }

    var body: some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(resolvedForeground)
            .padding(.horizontal, StudyLockSpacing.md)
            .padding(.vertical, StudyLockSpacing.xs + 1)
            .frame(minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(resolvedBackground)
            )
            .scaleEffect(configuration.isPressed ? 0.99 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

struct SecondaryActionButtonStyle: ButtonStyle {
    var isSelected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        SecondaryActionButtonBody(configuration: configuration, isSelected: isSelected)
    }
}

private struct SecondaryActionButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let isSelected: Bool

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(
                isEnabled
                    ? (isSelected ? StudyLockTheme.accentText : StudyLockTheme.primaryText)
                    : StudyLockTheme.tertiaryText
            )
            .padding(.horizontal, StudyLockSpacing.md)
            .padding(.vertical, StudyLockSpacing.xs + 1)
            .frame(minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(
                        configuration.isPressed || isHovered
                            ? StudyLockTheme.subtleSurface
                            : (isSelected ? StudyLockTheme.accentSelection : StudyLockTheme.elevatedSurface)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .stroke(
                        isSelected ? StudyLockTheme.primaryAccent : StudyLockTheme.hairlineBorder,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

struct DestructiveActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        DestructiveActionButtonBody(configuration: configuration)
    }
}

private struct DestructiveActionButtonBody: View {
    let configuration: ButtonStyle.Configuration

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(isEnabled ? StudyLockTheme.dangerCrimson : StudyLockTheme.tertiaryText)
            .padding(.horizontal, StudyLockSpacing.md)
            .padding(.vertical, StudyLockSpacing.xs + 1)
            .frame(minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(
                        StudyLockTheme.dangerCrimson.opacity(
                            configuration.isPressed ? 0.18 : (isHovered ? 0.13 : 0.09)
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .stroke(StudyLockTheme.dangerCrimson.opacity(0.32), lineWidth: 1)
            )
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

struct BrandIconButtonStyle: ButtonStyle {
    var isSelected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        BrandIconButtonBody(configuration: configuration, isSelected: isSelected)
    }
}

private struct BrandIconButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let isSelected: Bool

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(
                isEnabled
                    ? (isSelected ? StudyLockTheme.accentText : StudyLockTheme.primaryText)
                    : StudyLockTheme.tertiaryText
            )
            .padding(.horizontal, StudyLockSpacing.xs + 2)
            .padding(.vertical, StudyLockSpacing.xs)
            .frame(minWidth: 30, minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(
                        configuration.isPressed || isHovered
                            ? StudyLockTheme.subtleSurface
                            : (isSelected ? StudyLockTheme.accentSelection : StudyLockTheme.elevatedSurface)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .stroke(
                        isSelected ? StudyLockTheme.primaryAccent : StudyLockTheme.hairlineBorder,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

extension View {
    func brandTextField(isFocused: Bool) -> some View {
        padding(.horizontal, StudyLockSpacing.sm)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(StudyLockTheme.elevatedSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .stroke(
                        isFocused ? StudyLockTheme.focusRing : StudyLockTheme.hairlineBorder,
                        lineWidth: isFocused ? 2 : 1
                    )
            )
    }
}
```

### `StudyLock/DesignSystem/StudyLockTheme.swift` (27 lines)

```swift
import SwiftUI

/// Centralized facade exposing dynamic Light/Dark semantic tokens from `AppTheme.colors`.
enum StudyLockTheme {
    static var canvasBackground: Color { AppTheme.colors.canvasBackground }
    static var sidebarBackground: Color { AppTheme.colors.sidebarBackground }
    static var cardSurface: Color { AppTheme.colors.cardSurface }
    static var subtleSurface: Color { AppTheme.colors.subtleSurface }
    static var elevatedSurface: Color { AppTheme.colors.elevatedSurface }
    static var hairlineBorder: Color { AppTheme.colors.hairlineBorder }

    static var primaryText: Color { AppTheme.colors.primaryText }
    static var secondaryText: Color { AppTheme.colors.secondaryText }
    static var tertiaryText: Color { AppTheme.colors.tertiaryText }

    static var primaryAccent: Color { AppTheme.colors.primaryAccent }
    static var accentHover: Color { AppTheme.colors.accentHover }
    static var accentPressed: Color { AppTheme.colors.accentPressed }
    static var accentForeground: Color { AppTheme.colors.accentForeground }
    static var accentText: Color { AppTheme.colors.accentText }
    static var accentSelection: Color { AppTheme.colors.accentSelection }
    static var focusRing: Color { AppTheme.colors.focusRing }

    static var activeEmerald: Color { AppTheme.colors.activeEmerald }
    static var warningAmber: Color { AppTheme.colors.warningAmber }
    static var dangerCrimson: Color { AppTheme.colors.dangerCrimson }
}
```

### `StudyLock/DesignSystem/ThemeSystem.swift` (167 lines)

```swift
import AppKit
import Foundation
import Observation
import SwiftUI

typealias ThemePreference = AppearancePreference

struct ThemeRGB: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(hex: UInt32) {
        self.red = Double((hex >> 16) & 0xFF) / 255.0
        self.green = Double((hex >> 8) & 0xFF) / 255.0
        self.blue = Double(hex & 0xFF) / 255.0
    }

    var relativeLuminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    static func contrastRatio(_ a: ThemeRGB, _ b: ThemeRGB) -> Double {
        let la = a.relativeLuminance
        let lb = b.relativeLuminance
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    func nsColor(alpha: Double = 1.0) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }
}

struct ThemeColorPair: Equatable, Sendable {
    let light: ThemeRGB
    let dark: ThemeRGB
    let lightAlpha: Double
    let darkAlpha: Double

    init(light: UInt32, dark: UInt32, lightAlpha: Double = 1.0, darkAlpha: Double = 1.0) {
        self.light = ThemeRGB(hex: light)
        self.dark = ThemeRGB(hex: dark)
        self.lightAlpha = lightAlpha
        self.darkAlpha = darkAlpha
    }

    var color: Color {
        let lightNS = light.nsColor(alpha: lightAlpha)
        let darkNS = dark.nsColor(alpha: darkAlpha)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? darkNS : lightNS
        })
    }
}

struct ThemeColors: Sendable {
    // Surfaces
    let canvasBackgroundPair = ThemeColorPair(light: 0xF5F3EE, dark: 0x191B20)
    let sidebarBackgroundPair = ThemeColorPair(light: 0xEEECE6, dark: 0x1E2027)
    let primarySurfacePair = ThemeColorPair(light: 0xFFFFFF, dark: 0x252832)
    let secondarySurfacePair = ThemeColorPair(light: 0xEEECE6, dark: 0x2D303A)
    let elevatedSurfacePair = ThemeColorPair(light: 0xFFFFFF, dark: 0x343844)
    let hairlineBorderPair = ThemeColorPair(light: 0xDEDBD3, dark: 0x414550)

    // Typography
    let primaryTextPair = ThemeColorPair(light: 0x252832, dark: 0xF5F3EE)
    let secondaryTextPair = ThemeColorPair(light: 0x626773, dark: 0xB4B8C2)
    let tertiaryTextPair = ThemeColorPair(light: 0x666B78, dark: 0x8E94A2)

    // Brand Orange Accents
    let primaryAccentPair = ThemeColorPair(light: 0xFF7900, dark: 0xFF7900)
    let accentHoverPair = ThemeColorPair(light: 0xE86D00, dark: 0xE86D00)
    let accentPressedPair = ThemeColorPair(light: 0xD85F00, dark: 0xD85F00)
    let accentForegroundPair = ThemeColorPair(light: 0x191B20, dark: 0x191B20)
    let accentTextPair = ThemeColorPair(light: 0xB54A00, dark: 0xFF922E)
    let accentSelectionPair = ThemeColorPair(light: 0xFF7900, dark: 0xFF7900, lightAlpha: 0.12, darkAlpha: 0.18)
    let focusRingPair = ThemeColorPair(light: 0xFF7900, dark: 0xFF7900)

    // Semantic Status (Kept distinct from Brand Orange)
    let successPair = ThemeColorPair(light: 0x047857, dark: 0x26C491)
    let warningPair = ThemeColorPair(light: 0xB45309, dark: 0xF59E0B)
    let dangerPair = ThemeColorPair(light: 0xDC2626, dark: 0xF87171)

    var canvasBackground: Color { canvasBackgroundPair.color }
    var sidebarBackground: Color { sidebarBackgroundPair.color }
    var cardSurface: Color { primarySurfacePair.color }
    var subtleSurface: Color { secondarySurfacePair.color }
    var elevatedSurface: Color { elevatedSurfacePair.color }
    var hairlineBorder: Color { hairlineBorderPair.color }

    var primaryText: Color { primaryTextPair.color }
    var secondaryText: Color { secondaryTextPair.color }
    var tertiaryText: Color { tertiaryTextPair.color }

    var primaryAccent: Color { primaryAccentPair.color }
    var accentHover: Color { accentHoverPair.color }
    var accentPressed: Color { accentPressedPair.color }
    var accentForeground: Color { accentForegroundPair.color }
    var accentText: Color { accentTextPair.color }
    var accentSelection: Color { accentSelectionPair.color }
    var focusRing: Color { focusRingPair.color }

    var activeEmerald: Color { successPair.color }
    var warningAmber: Color { warningPair.color }
    var dangerCrimson: Color { dangerPair.color }
}

enum AppTheme {
    static let colors = ThemeColors()
}

@MainActor
protocol AppearanceApplying: AnyObject {
    func applyAppearance(_ preference: AppearancePreference)
}

@MainActor
final class NSAppThemeAppearanceApplier: AppearanceApplying {
    func applyAppearance(_ preference: AppearancePreference) {
        let app = NSApplication.shared
        switch preference {
        case .system:
            app.appearance = nil
        case .light:
            app.appearance = NSAppearance(named: .aqua)
        case .dark:
            app.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
@Observable
final class ThemeManager {
    private(set) var preference: AppearancePreference
    private let appearanceApplier: (any AppearanceApplying)?

    init(
        initialPreference: AppearancePreference = .system,
        appearanceApplier: (any AppearanceApplying)? = NSAppThemeAppearanceApplier()
    ) {
        self.preference = initialPreference
        self.appearanceApplier = appearanceApplier
        appearanceApplier?.applyAppearance(initialPreference)
    }

    var preferredColorScheme: ColorScheme? {
        switch preference {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    func apply(_ newPreference: AppearancePreference) {
        guard preference != newPreference else {
            appearanceApplier?.applyAppearance(newPreference)
            return
        }
        preference = newPreference
        appearanceApplier?.applyAppearance(newPreference)
    }
}
```

### `StudyLock/DesignSystem/StudyLockSpacing.swift` (17 lines)

```swift
import CoreGraphics

enum StudyLockSpacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32

    static let cardRadius: CGFloat = 12
    static let controlRadius: CGFloat = 8
    static let badgeRadius: CGFloat = 6
    static let pagePadding: CGFloat = 24
    static let maxContentWidth: CGFloat = 1040
}
```

### `StudyLock/DesignSystem/StudyLockTypography.swift` (14 lines)

```swift
import SwiftUI

enum StudyLockTypography {
    static let pageTitle = Font.system(size: 24, weight: .semibold, design: .default)
    static let sectionTitle = Font.system(size: 16, weight: .semibold, design: .default)
    static let cardTitle = Font.system(size: 14, weight: .semibold, design: .default)
    static let body = Font.system(size: 13, weight: .regular, design: .default)
    static let bodyMedium = Font.system(size: 13, weight: .medium, design: .default)
    static let caption = Font.system(size: 11.5, weight: .regular, design: .default)
    static let badge = Font.system(size: 11, weight: .medium, design: .default)
    static let metricValue = Font.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit()
    static let heroTimer = Font.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit()
    static let monoCode = Font.system(size: 12.5, weight: .medium, design: .monospaced)
}
```

---

*Exported 15 files (2641 total Swift source lines).*
