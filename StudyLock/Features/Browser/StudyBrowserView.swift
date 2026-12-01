import SwiftUI

struct StudyBrowserView: View {
    @Bindable var coordinator: AppCoordinator

    private var browser: StudyBrowserViewModel {
        coordinator.browserViewModel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            headerSection

            toolbarCard

            if !browser.allowedWebsites.isEmpty {
                allowedWebsitesQuickBar
            }

            if let errorMessage = browser.navigationErrorMessage {
                CardContainer(padding: StudyLockSpacing.sm) {
                    HStack(spacing: StudyLockSpacing.sm) {
                        Image(systemName: "wifi.exclamationmark")
                            .foregroundStyle(StudyLockTheme.warningAmber)
                        Text(errorMessage)
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Spacer()
                        Button("Reload") {
                            browser.reload()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                    }
                }
            }

            browserViewport
                .frame(minHeight: 460)
                .clipShape(RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous)
                        .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
                )

            limitationNoticeCard
        }
    }

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Study Browser")
                    .font(StudyLockTypography.pageTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                Text(browser.pageTitle.isEmpty ? "Controlled WKWebView for permitted educational websites." : browser.pageTitle)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: StudyLockSpacing.xs) {
                if browser.blockedSubframeCount > 0 {
                    StatusBadge(
                        title: "\(browser.blockedSubframeCount) blocked subframes",
                        systemImage: "shield.slash",
                        tone: .warning
                    )
                }

                StatusBadge(
                    title: browser.isEnforcingAllowlist
                        ? (browser.isSessionSnapshotLocked ? "Session Locked: \(browser.activeScopeName)" : "Allowlist Active: \(browser.activeScopeName)")
                        : "Unrestricted Policy",
                    systemImage: browser.isEnforcingAllowlist ? "checkmark.shield.fill" : "globe",
                    tone: browser.isEnforcingAllowlist ? .accent : .neutral
                )
            }
        }
    }

    private var toolbarCard: some View {
        CardContainer(padding: StudyLockSpacing.sm) {
            VStack(spacing: StudyLockSpacing.xs) {
                HStack(spacing: StudyLockSpacing.xs) {
                    Button {
                        browser.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                    .disabled(!browser.canGoBack)
                    .accessibilityLabel("Back")

                    Button {
                        browser.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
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
                    .buttonStyle(SecondaryActionButtonStyle())
                    .disabled(browser.currentURL == nil && !browser.isLoading)
                    .accessibilityLabel(browser.isLoading ? "Stop loading" : "Reload")

                    TextField(
                        "Enter allowed domain or URL (e.g., https://developer.apple.com)",
                        text: Binding(
                            get: { browser.addressBarText },
                            set: { browser.addressBarText = $0 }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        browser.navigateToAddressBarInput()
                    }

                    Button("Go") {
                        browser.navigateToAddressBarInput()
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
                }

                if browser.isLoading {
                    ProgressView(value: max(0.05, browser.estimatedProgress))
                        .progressViewStyle(.linear)
                        .tint(StudyLockTheme.primaryAccent)
                }
            }
        }
    }

    private var allowedWebsitesQuickBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: StudyLockSpacing.xs) {
                Text("Allowed:")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.tertiaryText)

                ForEach(browser.allowedWebsites) { rule in
                    Button {
                        browser.openAllowedWebsite(rule)
                    } label: {
                        Label(rule.domain, systemImage: "globe")
                            .font(StudyLockTypography.caption)
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                }
            }
        }
    }

    private var browserViewport: some View {
        ZStack {
            StudyWebView(viewModel: browser)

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
            }
        }
    }
}
