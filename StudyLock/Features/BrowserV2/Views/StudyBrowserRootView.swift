import AppKit
import SwiftUI

/// The study browser is deliberately chrome-light: Safari's engine, the
/// allowlist as the only gate, and a start page that answers "where can I go?"
/// before the address bar asks "where do you want to go?".
struct StudyBrowserRootView: View {
    @Bindable var coordinator: AppCoordinator
    @Bindable var browser: BrowserController
    @FocusState private var addressBarFocused: Bool
    @State private var isSiteLibraryPresented = false
    @State private var isPolicyPresented = false

    private var isImmersive: Bool { coordinator.isBrowserImmersive }
    private var isExpanded: Bool { isImmersive || coordinator.isBrowserWorkspaceFullscreen }

    private var addressPlaceholder: String {
        browser.isEnforcingAllowlist ? "Type an allowed website" : "Search or enter a website"
    }

    private var scopeLabel: String {
        browser.activeScopeName
    }

    private var allowedCountLabel: String {
        let count = browser.allowedWebsites.count
        return count == 1 ? "1 allowed site" : "\(count) allowed sites"
    }

    private var previewBinding: Binding<Bool> {
        Binding(
            get: { coordinator.isPreviewAllowlistEnabled },
            set: { coordinator.setPreviewAllowlistEnabled($0) }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            if !isImmersive {
                masthead
            }
            browserShell
        }
        .frame(maxWidth: isExpanded ? CGFloat.infinity : 1_480)
        .padding(.horizontal, isExpanded ? 0 : StudyLockSpacing.md + 2)
        .padding(.bottom, isExpanded ? 0 : StudyLockSpacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                StudyLockTheme.canvasBackground
                RadialGradient(
                    colors: [StudyLockTheme.primaryAccent.opacity(0.045), .clear],
                    center: .topTrailing,
                    startRadius: 20,
                    endRadius: 640
                )
            }
            .ignoresSafeArea()
        )
        .onExitCommand {
            if addressBarFocused {
                addressBarFocused = false
            } else if !browser.isHTMLFullscreenActive && isImmersive {
                coordinator.exitBrowserImmersive(restoreSidebar: true)
            }
        }
        .background { keyboardShortcuts }
        .onChange(of: addressBarFocused) { _, isFocused in
            guard isFocused else { return }
            Task { @MainActor in
                await Task.yield()
                (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectAll(nil)
            }
        }
    }

    // MARK: - Masthead

    private var masthead: some View {
        HStack(spacing: StudyLockSpacing.md) {
            HStack(spacing: StudyLockSpacing.sm) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(StudyLockTheme.primaryAccent.opacity(0.12))
                    Image(systemName: "safari")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(StudyLockTheme.primaryAccent)
                }
                .frame(width: 32, height: 32)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(StudyLockTheme.primaryAccent.opacity(0.18), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text("Study Browser")
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text("\(scopeLabel) · Safari WebKit")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: StudyLockSpacing.sm)

            BrowserFocusChip(coordinator: coordinator)
            securityPill
        }
        .padding(.horizontal, 4)
        .padding(.top, StudyLockSpacing.md)
        .padding(.bottom, StudyLockSpacing.sm)
    }

    private var securityPill: some View {
        Button {
            isPolicyPresented.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: browser.isEnforcingAllowlist ? "checkmark.shield.fill" : "globe")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(browser.isEnforcingAllowlist ? "Allowlist on" : "Open web")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(
                browser.isEnforcingAllowlist
                    ? StudyLockTheme.accentText
                    : StudyLockTheme.secondaryText
            )
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(
                Capsule(style: .continuous)
                    .fill(
                        browser.isEnforcingAllowlist
                            ? StudyLockTheme.accentSelection
                            : StudyLockTheme.subtleSurface.opacity(0.65)
                    )
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(
                        browser.isEnforcingAllowlist
                            ? StudyLockTheme.primaryAccent.opacity(0.24)
                            : StudyLockTheme.hairlineBorder,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .help("How Study Browser protects this session")
        .accessibilityLabel("Browser policy")
        .accessibilityValue(browser.isEnforcingAllowlist ? "Allowlist on" : "Open web")
        .popover(isPresented: $isPolicyPresented, arrowEdge: .bottom) {
            BrowserPolicyPopover(browser: browser, coordinator: coordinator)
        }
    }

    // MARK: - Browser shell

    private var browserShell: some View {
        VStack(spacing: 0) {
            tabStrip
            toolbar
            Rectangle()
                .fill(StudyLockTheme.hairlineBorder.opacity(0.75))
                .frame(height: 1)
            browserWorkspace
        }
        .background(StudyLockTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: isExpanded ? 0 : 18, style: .continuous))
        .overlay {
            if !isExpanded {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
            }
        }
        .shadow(color: .black.opacity(isExpanded ? 0 : 0.10), radius: 24, x: 0, y: 12)
    }

    private var tabStrip: some View {
        HStack(spacing: 4) {
            Button {
                isSiteLibraryPresented.toggle()
            } label: {
                Image(systemName: "square.grid.2x2")
            }
            .buttonStyle(BrowserChromeButtonStyle())
            .help("Study sites")
            .accessibilityLabel("Open study sites")
            .popover(isPresented: $isSiteLibraryPresented, arrowEdge: .top) {
                siteLibraryPopover
            }

            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(browser.tabs) { tab in
                            BrowserTabChip(
                                tab: tab,
                                isActive: tab.id == browser.activeTabID,
                                onSelect: { browser.selectTab(tab.id) },
                                onClose: { browser.closeTab(tab.id) }
                            )
                            .id(tab.id)
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .scrollIndicators(.hidden)
                .onChange(of: browser.activeTabID) { _, tabID in
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(tabID, anchor: .center)
                    }
                }
            }

            Button(action: createNewTab) {
                Image(systemName: "plus")
            }
            .buttonStyle(BrowserChromeButtonStyle())
            .help("New Tab (⌘T)")
            .accessibilityLabel("New tab")
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(StudyLockTheme.canvasBackground.opacity(0.45))
    }

    private var toolbar: some View {
        HStack(spacing: 5) {
            Button { browser.goBack() } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(BrowserChromeButtonStyle())
            .disabled(!browser.canGoBack)
            .help("Back (⌘[)")
            .accessibilityLabel("Back")

            Button { browser.goForward() } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(BrowserChromeButtonStyle())
            .disabled(!browser.canGoForward)
            .help("Forward (⌘])")
            .accessibilityLabel("Forward")

            addressField

            if isImmersive {
                BrowserFocusChip(coordinator: coordinator)
                securityPill
            }

            optionsMenu
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private var addressField: some View {
        HStack(spacing: 6) {
            Image(systemName: addressSymbol)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(addressSymbolTint)
                .frame(width: 11)
                .help(addressSymbolHelp)
                .accessibilityHidden(true)

            TextField(
                addressPlaceholder,
                text: Binding(
                    get: { browser.addressBarText },
                    set: { browser.setAddressBarText($0) }
                )
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(StudyLockTheme.primaryText)
            .focused($addressBarFocused)
            .onSubmit { browser.navigateToAddressBarInput() }
            .accessibilityLabel("Website address")

            Button {
                browser.isLoading ? browser.stopLoading() : browser.reload()
            } label: {
                Image(systemName: browser.isLoading ? "xmark" : "arrow.clockwise")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(
                !browser.isLoading && browser.currentURL == nil && browser.lastFailedURL == nil
            )
            .opacity(browser.currentURL == nil && !browser.isLoading && browser.lastFailedURL == nil ? 0.35 : 1)
            .help(browser.isLoading ? "Stop loading" : "Reload")
            .accessibilityLabel(browser.isLoading ? "Stop loading" : "Reload")
        }
        .padding(.horizontal, 9)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(StudyLockTheme.subtleSurface.opacity(0.52))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(
                    addressBarFocused ? StudyLockTheme.focusRing : StudyLockTheme.hairlineBorder,
                    lineWidth: addressBarFocused ? 1.5 : 1
                )
        )
        .animation(.easeOut(duration: 0.15), value: addressBarFocused)
        .frame(minWidth: 120, maxWidth: .infinity)
        .layoutPriority(1)
    }

    private var addressSymbol: String {
        if browser.blockedState != nil { return "exclamationmark.shield.fill" }
        if browser.currentURL?.scheme?.lowercased() == "https" { return "lock.fill" }
        if browser.currentURL != nil { return "globe" }
        return browser.isEnforcingAllowlist ? "shield.lefthalf.filled" : "magnifyingglass"
    }

    private var addressSymbolTint: Color {
        if browser.blockedState != nil { return StudyLockTheme.dangerCrimson }
        if browser.currentURL?.scheme?.lowercased() == "https" { return StudyLockTheme.activeEmerald }
        return StudyLockTheme.tertiaryText
    }

    private var addressSymbolHelp: String {
        if browser.blockedState != nil { return "This page was blocked by your allowlist." }
        if browser.currentURL?.scheme?.lowercased() == "https" { return "Secure HTTPS connection" }
        return browser.isEnforcingAllowlist ? "Only allowlisted sites can load" : "Open browser"
    }

    private var optionsMenu: some View {
        Menu {
            Button {
                coordinator.toggleBrowserImmersive()
            } label: {
                Label(
                    isImmersive ? "Exit Immersive Mode" : "Enter Immersive Mode",
                    systemImage: isImmersive ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                )
            }
            Button {
                coordinator.toggleBrowserWorkspaceFullscreen()
            } label: {
                Label(
                    coordinator.isBrowserWorkspaceFullscreen ? "Exit Expanded Workspace" : "Expand Browser Workspace",
                    systemImage: coordinator.isBrowserWorkspaceFullscreen
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right"
                )
            }
            Button {
                coordinator.toggleNativeWindowFullscreen()
            } label: {
                Label(
                    coordinator.isNativeFullscreen ? "Exit Full Screen" : "Enter Full Screen",
                    systemImage: coordinator.isNativeFullscreen ? "arrow.down.right.and.arrow.up.left" : "macwindow"
                )
            }

            Divider()

            if !browser.isSessionSnapshotLocked {
                Toggle("Preview allowlist without a session", isOn: previewBinding)
                Divider()
            }

            Button {
                isPolicyPresented = true
            } label: {
                Label("How Study Browser Works", systemImage: "info.circle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(StudyLockTheme.primaryText)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(StudyLockTheme.elevatedSurface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Browser options")
        .accessibilityLabel("Browser options")
    }

    private var siteLibraryPopover: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Study sites")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text(allowedCountLabel)
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
                Spacer(minLength: StudyLockSpacing.sm)
                Button {
                    isSiteLibraryPresented = false
                    coordinator.navigate(to: .environments)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(BrowserChromeButtonStyle())
                .help("Edit this environment")
                .accessibilityLabel("Edit environment")
            }

            Text("Only these places can load while the allowlist is on.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if browser.allowedWebsites.isEmpty {
                BrowserEmptyLibraryView {
                    isSiteLibraryPresented = false
                    coordinator.navigate(to: .environments)
                }
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 152), spacing: 8)],
                        alignment: .leading,
                        spacing: 8
                    ) {
                        ForEach(browser.allowedWebsites) { entry in
                            Button {
                                isSiteLibraryPresented = false
                                browser.openAllowedWebsite(entry)
                            } label: {
                                BrowserSiteRow(entry: entry, compact: true)
                            }
                            .buttonStyle(BrowserSiteTileStyle(isActive: browser.isActiveDomainRule(entry)))
                        }
                    }
                    .padding(1)
                }
                .frame(maxHeight: 250)
            }

            if browser.browserSettings.validatedHomepageURL != nil {
                Divider()
                Button("Open study homepage", action: browser.openHomepage)
                    .buttonStyle(TertiaryActionButtonStyle())
            }
        }
        .padding(StudyLockSpacing.md)
        .frame(width: 372)
    }

    // MARK: - Workspace

    private var browserWorkspace: some View {
        ZStack(alignment: .top) {
            BrowserWorkspaceWebView(controller: browser, tabID: browser.activeTabID)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let blocked = browser.blockedState {
                blockedNavigation(blocked)
            } else if browser.currentURL == nil && !browser.isLoading {
                if let message = browser.navigationErrorMessage {
                    failedNavigation(message)
                } else {
                    startPage
                }
            }

            if browser.isLoading {
                BrowserLoadingOverlay(browser: browser)
            }

            if browser.blockedState == nil,
               let message = browser.navigationErrorMessage,
               browser.currentURL != nil {
                navigationToast(message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StudyLockTheme.cardSurface)
        .animation(.easeInOut(duration: 0.18), value: browser.blockedState != nil)
        .animation(.easeInOut(duration: 0.18), value: browser.currentURL == nil)
    }

    private var startPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                startHero
                if browser.allowedWebsites.isEmpty {
                    emptyAllowlistCard
                } else {
                    allowedPlaces
                }
                if let homepage = browser.browserSettings.validatedHomepageURL {
                    homepageCard(homepage)
                }
                startFooter
            }
            .frame(maxWidth: 980, alignment: .leading)
            .padding(.horizontal, 36)
            .padding(.vertical, 34)
            .frame(maxWidth: .infinity)
        }
        .background(startBackdrop)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var startHero: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 38) {
                startHeroCopy
                Spacer(minLength: 24)
                browserPassport
                    .frame(width: 300)
            }
            VStack(alignment: .leading, spacing: 22) {
                startHeroCopy
                browserPassport
            }
        }
    }

    private var startHeroCopy: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("START PAGE")
                .font(StudyLockTypography.eyebrow)
                .tracking(1.7)
                .foregroundStyle(StudyLockTheme.accentText)

            Text(browser.isEnforcingAllowlist ? "A quieter web." : "Where to, today?")
                .font(.system(size: 40, weight: .semibold, design: .serif))
                .foregroundStyle(StudyLockTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            Text(startSubtitle)
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 520, alignment: .leading)
        }
        .frame(maxWidth: 560, alignment: .leading)
    }

    private var startSubtitle: String {
        if browser.isEnforcingAllowlist {
            let count = browser.allowedWebsites.count
            let places = count == 1 ? "place" : "places"
            return "Safari WebKit renders every page. Your allowlist decides which ones get through — \(count) trusted \(places) in \(scopeLabel)."
        }
        return "Safari WebKit renders the page. The allowlist is off right now, so this browser can reach the open web."
    }

    private var browserPassport: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 7) {
                Image(systemName: browser.isEnforcingAllowlist ? "checkmark.shield.fill" : "globe")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(browser.isEnforcingAllowlist ? StudyLockTheme.accentText : StudyLockTheme.secondaryText)
                Text("Focus policy")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                Spacer(minLength: 4)
                Text(browser.isEnforcingAllowlist ? "ON" : "OFF")
                    .font(StudyLockTypography.badge)
                    .foregroundStyle(browser.isEnforcingAllowlist ? StudyLockTheme.accentText : StudyLockTheme.tertiaryText)
            }

            Rectangle()
                .fill(StudyLockTheme.hairlineBorder)
                .frame(height: 1)

            policyRow("Engine", "Safari WebKit")
            policyRow("Scope", scopeLabel)
            policyRow("Access", browser.isEnforcingAllowlist ? allowedCountLabel : "Open web")
            if let host = browser.browserSettings.validatedHomepageURL?.host {
                policyRow("Homepage", host)
            }

            if browser.isEnforcingAllowlist {
                Text("Pages outside your allowlist are stopped before WebKit starts loading them.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if browser.browserSettings.validatedHomepageURL != nil {
                Button("Open study homepage", action: browser.openHomepage)
                    .buttonStyle(TertiaryActionButtonStyle())
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(StudyLockTheme.elevatedSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.04), radius: 12, x: 0, y: 5)
    }

    private func policyRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.tertiaryText)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(StudyLockTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var allowedPlaces: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(
                title: "Allowed places",
                subtitle: "Open a trusted site, or type a domain in the address bar."
            )

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 196, maximum: 330), spacing: 10)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(browser.allowedWebsites) { entry in
                    Button {
                        browser.openAllowedWebsite(entry)
                    } label: {
                        BrowserSiteRow(entry: entry)
                    }
                    .buttonStyle(BrowserSiteTileStyle(isActive: browser.isActiveDomainRule(entry)))
                }
            }
        }
    }

    private var emptyAllowlistCard: some View {
        HStack(spacing: StudyLockSpacing.md) {
            IconTile(systemName: "lock.shield", tint: StudyLockTheme.secondaryText, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(browser.isEnforcingAllowlist ? "No sites are allowed yet" : "The open web is available")
                    .font(StudyLockTypography.cardTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                Text(browser.isEnforcingAllowlist
                     ? "Add a website to this environment before you begin."
                     : "Turn on the allowlist in Browser Options to make this a focused workspace.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: StudyLockSpacing.sm)
            if browser.isEnforcingAllowlist {
                Button("Edit Environment") {
                    coordinator.navigate(to: .environments)
                }
                .buttonStyle(SecondaryActionButtonStyle())
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(StudyLockTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private func homepageCard(_ homepage: URL) -> some View {
        Button {
            browser.openHomepage()
        } label: {
            HStack(spacing: StudyLockSpacing.md) {
                IconTile(systemName: "house", tint: StudyLockTheme.primaryAccent, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Study homepage")
                        .font(StudyLockTypography.cardTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text(homepage.host ?? homepage.absoluteString)
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: StudyLockSpacing.sm)
                Text("Open")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(StudyLockTheme.accentText)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(StudyLockTheme.accentText)
            }
            .padding(14)
        }
        .buttonStyle(BrowserSiteTileStyle())
    }

    private var startFooter: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "safari")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(StudyLockTheme.tertiaryText)
            Text(browser.isEnforcingAllowlist
                 ? "Rendered by Safari WebKit. Your allowlist is checked before every page loads."
                 : "Rendered by Safari WebKit. External browsers stay blocked during a focus session.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
    }

    private var startBackdrop: some View {
        ZStack {
            StudyLockTheme.canvasBackground
            RadialGradient(
                colors: [StudyLockTheme.primaryAccent.opacity(0.075), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 640
            )
            LinearGradient(
                colors: [StudyLockTheme.elevatedSurface.opacity(0.50), .clear],
                startPoint: .topLeading,
                endPoint: .center
            )
        }
        .ignoresSafeArea()
    }

    private func navigationToast(_ message: String) -> some View {
        HStack(spacing: StudyLockSpacing.sm) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(StudyLockTheme.dangerCrimson)
            VStack(alignment: .leading, spacing: 2) {
                Text("This page could not load")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(StudyLockTheme.primaryText)
                Text(message)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .lineLimit(2)
            }
            Spacer(minLength: StudyLockSpacing.md)
            Button("Retry", action: browser.reload)
                .buttonStyle(TertiaryActionButtonStyle())
            Button {
                browser.dismissError()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(BrowserChromeButtonStyle())
            .accessibilityLabel("Dismiss navigation error")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(StudyLockTheme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.10), radius: 16, x: 0, y: 6)
        .padding(12)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity, alignment: .top)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func blockedNavigation(_ error: BrowserError) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(StudyLockTheme.dangerCrimson.opacity(0.07))
                        .frame(width: 92, height: 92)
                    Circle()
                        .stroke(StudyLockTheme.dangerCrimson.opacity(0.18), lineWidth: 1)
                        .frame(width: 112, height: 112)
                    Image(systemName: "hand.raised.slash.fill")
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(StudyLockTheme.dangerCrimson)
                }
                .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text("FOCUS BOUNDARY")
                        .font(StudyLockTypography.eyebrow)
                        .tracking(1.7)
                        .foregroundStyle(StudyLockTheme.dangerCrimson)
                    Text("This page stays outside your focus.")
                        .font(.system(size: 29, weight: .semibold, design: .serif))
                        .foregroundStyle(StudyLockTheme.primaryText)
                        .multilineTextAlignment(.center)
                    Text(error.message)
                        .font(StudyLockTypography.body)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .frame(maxWidth: 520)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !error.urlString.isEmpty {
                    Text(error.urlString)
                        .font(StudyLockTypography.monoCode)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(StudyLockTheme.subtleSurface.opacity(0.6))
                        )
                }

                if let environmentName = error.environmentName {
                    Text("Policy: \(environmentName)")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.tertiaryText)
                }

                HStack(spacing: StudyLockSpacing.sm) {
                    if browser.canGoBack {
                        Button("Go Back", action: browser.goBack)
                            .buttonStyle(SecondaryActionButtonStyle())
                    }
                    if browser.browserSettings.validatedHomepageURL != nil {
                        Button("Study Homepage", action: browser.openHomepage)
                            .buttonStyle(SecondaryActionButtonStyle())
                    }
                    Button("Return to Study", action: browser.returnToStudy)
                        .buttonStyle(PrimaryActionButtonStyle())
                }

                if !browser.allowedWebsites.isEmpty {
                    VStack(spacing: 9) {
                        Text("ALLOWED RIGHT NOW")
                            .font(StudyLockTypography.eyebrow)
                            .tracking(1.4)
                            .foregroundStyle(StudyLockTheme.tertiaryText)
                        WrappingFlowLayout(horizontalSpacing: 7, verticalSpacing: 7) {
                            ForEach(Array(browser.allowedWebsites.prefix(6))) { entry in
                                Button {
                                    browser.openAllowedWebsite(entry)
                                } label: {
                                    Text(entry.domain)
                                        .font(StudyLockTypography.caption)
                                }
                                .buttonStyle(SecondaryActionButtonStyle())
                            }
                        }
                        .frame(maxWidth: 520)
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 32)
            .padding(.vertical, 44)
            .frame(maxWidth: .infinity)
        }
        .background(startBackdrop)
    }

    private func failedNavigation(_ message: String) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                IconTile(systemName: "wifi.exclamationmark", tint: StudyLockTheme.dangerCrimson, size: 54)
                Text("The page didn't load.")
                    .font(.system(size: 29, weight: .semibold, design: .serif))
                    .foregroundStyle(StudyLockTheme.primaryText)
                Text(message)
                    .font(StudyLockTypography.body)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 520)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: StudyLockSpacing.sm) {
                    Button("Try Again", action: browser.reload)
                        .buttonStyle(PrimaryActionButtonStyle())
                    if browser.browserSettings.validatedHomepageURL != nil {
                        Button("Study Homepage", action: browser.openHomepage)
                            .buttonStyle(SecondaryActionButtonStyle())
                    }
                }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 32)
            .padding(.vertical, 56)
            .frame(maxWidth: .infinity)
        }
        .background(startBackdrop)
    }

    // MARK: - Actions

    private func createNewTab() {
        browser.newTab()
        addressBarFocused = true
    }

    @ViewBuilder
    private var keyboardShortcuts: some View {
        shortcutButton("Focus Address Bar", shortcut: KeyboardShortcut("l", modifiers: .command)) {
            addressBarFocused = true
        }
        shortcutButton("New Tab", shortcut: KeyboardShortcut("t", modifiers: .command)) {
            createNewTab()
        }
        shortcutButton("Close Tab", shortcut: KeyboardShortcut("w", modifiers: .command)) {
            browser.closeActiveTab()
        }
        shortcutButton("Reload", shortcut: KeyboardShortcut("r", modifiers: .command)) {
            browser.reload()
        }
        shortcutButton("Back", shortcut: KeyboardShortcut("[", modifiers: .command)) {
            browser.goBack()
        }
        shortcutButton("Forward", shortcut: KeyboardShortcut("]", modifiers: .command)) {
            browser.goForward()
        }
        shortcutButton(
            "Previous Tab",
            shortcut: KeyboardShortcut(.tab, modifiers: [.control, .shift])
        ) {
            browser.selectAdjacentTab(offset: -1)
        }
        shortcutButton(
            "Previous Tab",
            shortcut: KeyboardShortcut(.leftArrow, modifiers: [.command, .option])
        ) {
            browser.selectAdjacentTab(offset: -1)
        }
        shortcutButton(
            "Next Tab",
            shortcut: KeyboardShortcut(.tab, modifiers: .control)
        ) {
            browser.selectAdjacentTab(offset: 1)
        }
        shortcutButton(
            "Next Tab",
            shortcut: KeyboardShortcut(.rightArrow, modifiers: [.command, .option])
        ) {
            browser.selectAdjacentTab(offset: 1)
        }
    }

    private func shortcutButton(
        _ title: String,
        shortcut: KeyboardShortcut,
        action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action)
            .keyboardShortcut(shortcut)
            .frame(width: 0, height: 0)
            .opacity(0.001)
            .accessibilityHidden(true)
    }
}

// MARK: - Chrome components

private struct BrowserTabChip: View {
    let tab: BrowserTab
    let isActive: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var isHovered = false

    private var fill: Color {
        if isActive { return StudyLockTheme.elevatedSurface }
        if isHovered { return StudyLockTheme.subtleSurface.opacity(0.55) }
        return .clear
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onSelect) {
                HStack(spacing: 6) {
                    tabIcon
                    Text(tab.displayTitle)
                        .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(isActive ? StudyLockTheme.primaryText : StudyLockTheme.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.leading, 9)
                .frame(minWidth: 84, maxWidth: 176, alignment: .leading)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Switch to \(tab.displayTitle)")
            .accessibilityAddTraits(isActive ? .isSelected : AccessibilityTraits())

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .frame(width: 22, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isHovered || isActive ? 1 : 0)
            .accessibilityLabel("Close \(tab.displayTitle)")
        }
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(fill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(
                    isActive ? StudyLockTheme.hairlineBorder : .clear,
                    lineWidth: 1
                )
        )
        .shadow(color: isActive ? .black.opacity(0.05) : .clear, radius: 3, x: 0, y: 1)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
    }

    @ViewBuilder
    private var tabIcon: some View {
        if tab.isLoading {
            ProgressView()
                .controlSize(.small)
                .scaleEffect(0.65)
                .frame(width: 13, height: 13)
        } else if let data = tab.faviconData, let image = NSImage(data: data) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: 13, height: 13)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        } else {
            Image(systemName: "globe")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isActive ? StudyLockTheme.primaryAccent : StudyLockTheme.tertiaryText)
                .frame(width: 13, height: 13)
        }
    }
}

private struct BrowserChromeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BrowserChromeButtonBody(configuration: configuration)
    }
}

private struct BrowserChromeButtonBody: View {
    let configuration: ButtonStyle.Configuration
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(isEnabled ? StudyLockTheme.secondaryText : StudyLockTheme.tertiaryText.opacity(0.65))
            .frame(width: 30, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        configuration.isPressed || isHovered
                            ? StudyLockTheme.subtleSurface.opacity(0.75)
                            : .clear
                    )
            )
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.55)
            .onHover { isHovered = $0 }
    }
}

private struct BrowserSiteTileStyle: ButtonStyle {
    var isActive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        BrowserSiteTileBody(configuration: configuration, isActive: isActive)
    }
}

private struct BrowserSiteTileBody: View {
    let configuration: ButtonStyle.Configuration
    let isActive: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isHovered || configuration.isPressed
                            ? StudyLockTheme.elevatedSurface
                            : StudyLockTheme.cardSurface
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isActive
                            ? StudyLockTheme.primaryAccent.opacity(0.55)
                            : StudyLockTheme.hairlineBorder,
                        lineWidth: isActive ? 1.25 : 1
                    )
            )
            .shadow(
                color: .black.opacity(isHovered ? 0.07 : 0.025),
                radius: isHovered ? 12 : 5,
                x: 0,
                y: 4
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(isEnabled ? 1 : 0.55)
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

private struct BrowserSiteRow: View {
    let entry: AllowedWebsiteEntry
    var compact: Bool = false

    private var title: String {
        let label = entry.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return label.isEmpty ? entry.domain : label
    }

    private var detail: String {
        let label = entry.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !label.isEmpty, label != entry.domain { return entry.domain }
        return entry.effectiveSubdomainPolicy == .includeSubdomains
            ? "Domain + subdomains"
            : "Exact host only"
    }

    private var initial: String {
        let host = entry.domain.lowercased().hasPrefix("www.")
            ? String(entry.domain.dropFirst(4))
            : entry.domain
        return String(host.prefix(1)).uppercased()
    }

    var body: some View {
        HStack(spacing: compact ? 8 : 10) {
            Text(initial)
                .font(.system(size: compact ? 11 : 12, weight: .semibold, design: .serif))
                .foregroundStyle(StudyLockTheme.accentText)
                .frame(width: compact ? 28 : 32, height: compact ? 28 : 32)
                .background(
                    RoundedRectangle(cornerRadius: compact ? 8 : 9, style: .continuous)
                        .fill(StudyLockTheme.primaryAccent.opacity(0.11))
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: compact ? 11 : 12, weight: .semibold))
                    .foregroundStyle(StudyLockTheme.primaryText)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: compact ? 9.5 : 10.5))
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Image(systemName: "arrow.up.right")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(StudyLockTheme.tertiaryText)
        }
        .padding(.horizontal, compact ? 9 : 12)
        .padding(.vertical, compact ? 8 : 11)
    }
}

private struct BrowserEmptyLibraryView: View {
    let onEdit: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(StudyLockTheme.tertiaryText)
            Text("No study sites yet")
                .font(StudyLockTypography.cardTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text("Add websites to this environment to build your allowed library.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Edit Environment", action: onEdit)
                .buttonStyle(TertiaryActionButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(StudyLockTheme.subtleSurface.opacity(0.42))
        )
    }
}

private struct BrowserFocusChip: View {
    let coordinator: AppCoordinator

    var body: some View {
        if coordinator.sessionEngine.hasActiveSession {
            HStack(spacing: 5) {
                Image(systemName: "timer")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(DurationFormatting.countdownString(for: coordinator.sessionEngine.remainingSeconds))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
            }
            .foregroundStyle(StudyLockTheme.primaryText)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                Capsule(style: .continuous)
                    .fill(StudyLockTheme.elevatedSurface.opacity(0.68))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
            )
            .help("Focus session remaining")
            .accessibilityLabel("Focus session remaining")
            .accessibilityValue(DurationFormatting.countdownString(for: coordinator.sessionEngine.remainingSeconds))
        }
    }
}

private struct BrowserPolicyPopover: View {
    let browser: BrowserController
    let coordinator: AppCoordinator

    private var previewBinding: Binding<Bool> {
        Binding(
            get: { coordinator.isPreviewAllowlistEnabled },
            set: { coordinator.setPreviewAllowlistEnabled($0) }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                Image(systemName: browser.isEnforcingAllowlist ? "checkmark.shield.fill" : "globe")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(browser.isEnforcingAllowlist ? StudyLockTheme.accentText : StudyLockTheme.secondaryText)
                Text(browser.isEnforcingAllowlist ? "Allowlist is on" : "Open web is on")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
            }

            Text(browser.isEnforcingAllowlist
                 ? "Study Browser uses Safari WebKit and checks every navigation against your environment allowlist before a page can load."
                 : "Study Browser uses Safari WebKit. The allowlist is currently off, so any website can load.")
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 7) {
                policyRow("Engine", "Safari WebKit")
                policyRow("Scope", browser.activeScopeName)
                policyRow("Allowed", browser.allowedWebsites.isEmpty ? "None" : "\(browser.allowedWebsites.count) sites")
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(StudyLockTheme.subtleSurface.opacity(0.42))
            )

            if !browser.isSessionSnapshotLocked {
                Divider()
                Toggle(isOn: previewBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Preview allowlist")
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Text("Try the allowlist outside an active session.")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    private func policyRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.tertiaryText)
            Spacer(minLength: 6)
            Text(value)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(StudyLockTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

private struct BrowserLoadingOverlay: View {
    let browser: BrowserController

    var body: some View {
        BrowserLoadingBar(progress: browser.estimatedProgress)
    }
}

private struct BrowserLoadingBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Color.clear
                Rectangle()
                    .fill(StudyLockTheme.primaryAccent)
                    .frame(width: geometry.size.width * CGFloat(min(max(progress, 0.035), 1)))
                    .animation(.easeOut(duration: 0.2), value: progress)
            }
        }
        .frame(height: 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
