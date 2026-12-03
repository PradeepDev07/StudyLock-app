import AppKit
import SwiftData
import SwiftUI
import WebKit
import XCTest
@testable import StudyLock

@MainActor
private final class CountingStudyWebView: WKWebView {
    private(set) var requestedURLs: [URL] = []

    override func load(_ request: URLRequest) -> WKNavigation? {
        if let url = request.url {
            requestedURLs.append(url)
        }
        return nil
    }
}

final class StudyBrowserTests: XCTestCase {
    func testNavigationPolicyAllowsPermittedAndBlocksDisallowedRedirectsSubframesAndSchemes() throws {
        let rules = [
            AllowedWebsiteEntry(domain: "developer.apple.com", subdomainPolicy: .exactOnly),
            AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains)
        ]
        let settings = BrowserSettings(blockDisallowedSubframes: true, openPopupsInCurrentTab: true)

        // Allowed main frame
        XCTAssertEqual(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "https://developer.apple.com/documentation"),
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ),
            .allow
        )

        // Subdomain allowed for github.com, blocked for developer.apple.com
        XCTAssertEqual(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "https://docs.github.com/en"),
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ),
            .allow
        )
        XCTAssertFalse(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "https://forums.developer.apple.com"),
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ).isAllowed
        )

        // Lookalike & redirect target blocked
        XCTAssertFalse(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "https://github.com.evil.example/login"),
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ).isAllowed
        )

        // Unsafe schemes blocked
        for unsafe in ["javascript:alert(1)", "file:///etc/passwd", "data:text/html,hi", "about:blank", "slack://open"] {
            XCTAssertFalse(
                StudyBrowserNavigationPolicy.evaluate(
                    url: URL(string: unsafe),
                    isForMainFrame: true,
                    isEnforcingAllowlist: true,
                    allowedWebsites: rules,
                    browserSettings: settings
                ).isAllowed,
                "Expected scheme '\(unsafe)' to be blocked"
            )
        }

        // Subframe blocked when blockDisallowedSubframes == true
        let subframeDecision = StudyBrowserNavigationPolicy.evaluate(
            url: URL(string: "https://ads.tracker.example/frame"),
            isForMainFrame: false,
            isEnforcingAllowlist: true,
            allowedWebsites: rules,
            browserSettings: settings
        )
        XCTAssertFalse(subframeDecision.isAllowed)

        // New window popup routed to current tab only when allowlisted
        let allowedPopup = StudyBrowserNavigationPolicy.evaluate(
            url: URL(string: "https://gist.github.com"),
            isForMainFrame: true,
            isNewWindowRequest: true,
            isEnforcingAllowlist: true,
            allowedWebsites: rules,
            browserSettings: settings
        )
        XCTAssertEqual(allowedPopup, .allowInCurrentTab(try XCTUnwrap(URL(string: "https://gist.github.com"))))

        let blockedPopup = StudyBrowserNavigationPolicy.evaluate(
            url: URL(string: "https://reddit.com"),
            isForMainFrame: true,
            isNewWindowRequest: true,
            isEnforcingAllowlist: true,
            allowedWebsites: rules,
            browserSettings: settings
        )
        XCTAssertFalse(blockedPopup.isAllowed)
    }

    @MainActor
    func testBrowserViewModelWithRealWKWebViewBlocksDisallowedAndHandlesPolicyUpdates() throws {
        let vm = StudyBrowserViewModel()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        vm.attach(webView: webView)

        vm.updateConfiguration(
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains)],
            browserSettings: BrowserSettings(),
            isEnforcingAllowlist: true,
            scopeName: "Programming Study",
            isSessionSnapshotLocked: true
        )

        // Allowed navigation
        vm.load(url: try XCTUnwrap(URL(string: "https://github.com/apple")))
        XCTAssertNil(vm.blockedState)
        XCTAssertEqual(vm.currentURL?.host, "github.com")

        // Blocked navigation
        vm.load(url: try XCTUnwrap(URL(string: "https://youtube.com")))
        XCTAssertNotNil(vm.blockedState)
        XCTAssertEqual(vm.currentURL?.host, "github.com")

        // Return to study clears blocked state
        vm.returnToStudy()
        XCTAssertNil(vm.blockedState)

        // Address bar rejects javascript: scheme cleanly
        vm.addressBarText = "javascript:alert(1)"
        vm.navigateToAddressBarInput()
        XCTAssertNotNil(vm.blockedState)
        if case let .unsupportedScheme(scheme) = vm.blockedState?.reason {
            XCTAssertEqual(scheme, "javascript")
        } else {
            XCTFail("Expected unsupportedScheme block reason")
        }

        // Subframe counter increments on blocked subframe
        let subDecision = vm.evaluateNavigationAction(
            url: URL(string: "https://doubleclick.net/ad"),
            isForMainFrame: false,
            isNewWindowRequest: false
        )
        XCTAssertFalse(subDecision.isAllowed)
        XCTAssertEqual(vm.blockedSubframeCount, 1)

        // Website list update immediately blocks disallowed currentURL
        vm.returnToStudy()
        vm.updateConfiguration(
            allowedWebsites: [AllowedWebsiteEntry(domain: "developer.apple.com", subdomainPolicy: .exactOnly)],
            browserSettings: BrowserSettings(),
            isEnforcingAllowlist: true,
            scopeName: "Updated Scope",
            isSessionSnapshotLocked: true
        )
        XCTAssertNotNil(vm.blockedState)
    }

    @MainActor
    func testNavigationRequestedBeforeWebViewAttachmentIsStartedOnFirstAttachment() throws {
        let vm = StudyBrowserViewModel()
        vm.updateConfiguration(
            allowedWebsites: [],
            browserSettings: BrowserSettings(),
            isEnforcingAllowlist: false,
            scopeName: "Open Browser",
            isSessionSnapshotLocked: false
        )

        let requestedURL = try XCTUnwrap(URL(string: "https://www.google.com"))
        vm.load(url: requestedURL)
        XCTAssertEqual(vm.currentURL, requestedURL)
        XCTAssertEqual(vm.pendingURL, requestedURL)

        let webView = CountingStudyWebView(frame: .zero)
        vm.attach(webView: webView)
        XCTAssertEqual(webView.requestedURLs, [requestedURL])
        XCTAssertNotNil(webView.navigationDelegate)
        XCTAssertNotNil(webView.uiDelegate)

        // SwiftUI may call updateNSView repeatedly; delegates and the owned instance stay stable.
        vm.attach(webView: webView)
        XCTAssertNotNil(webView.navigationDelegate)
        XCTAssertNotNil(webView.uiDelegate)
        XCTAssertEqual(webView.requestedURLs, [requestedURL])
    }

    @MainActor
    func testLatestValidQueuedURLIsReplayedOnceAcrossRepeatedAttachments() throws {
        let vm = StudyBrowserViewModel()
        vm.updateConfiguration(
            allowedWebsites: [],
            browserSettings: BrowserSettings(),
            isEnforcingAllowlist: false,
            scopeName: "Open Browser",
            isSessionSnapshotLocked: false
        )
        let firstURL = try XCTUnwrap(URL(string: "https://google.com"))
        let latestURL = try XCTUnwrap(URL(string: "https://github.com"))

        vm.load(url: firstURL)
        vm.load(url: latestURL)
        XCTAssertEqual(vm.pendingURL, latestURL)

        let webView = CountingStudyWebView(frame: .zero)
        vm.attach(webView: webView)
        XCTAssertEqual(webView.requestedURLs, [latestURL])
        XCTAssertEqual(vm.pendingURL, latestURL)

        vm.attach(webView: webView)
        vm.attach(webView: webView)
        XCTAssertEqual(webView.requestedURLs, [latestURL])
    }

    @MainActor
    func testBlockedAndCompletedQueuedURLsAreNotReplayed() throws {
        let blockedVM = StudyBrowserViewModel()
        blockedVM.updateConfiguration(
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com")],
            browserSettings: BrowserSettings(),
            isEnforcingAllowlist: true,
            scopeName: "Locked Study",
            isSessionSnapshotLocked: true
        )
        blockedVM.load(url: try XCTUnwrap(URL(string: "https://github.com")))
        blockedVM.load(url: try XCTUnwrap(URL(string: "https://youtube.com")))

        let blockedWebView = CountingStudyWebView(frame: .zero)
        blockedVM.attach(webView: blockedWebView)
        XCTAssertTrue(blockedWebView.requestedURLs.isEmpty)
        XCTAssertEqual(blockedVM.blockedState?.blockedURLString, "https://youtube.com")
        XCTAssertTrue(blockedVM.isSessionSnapshotLocked)

        let completedVM = StudyBrowserViewModel()
        completedVM.updateConfiguration(
            allowedWebsites: [],
            browserSettings: BrowserSettings(),
            isEnforcingAllowlist: false,
            scopeName: "Open Browser",
            isSessionSnapshotLocked: false
        )
        let completedURL = try XCTUnwrap(URL(string: "https://apple.com"))
        completedVM.load(url: completedURL)
        completedVM.handleNavigationFinished(url: completedURL)

        let completedWebView = CountingStudyWebView(frame: .zero)
        completedVM.attach(webView: completedWebView)
        XCTAssertTrue(completedWebView.requestedURLs.isEmpty)
    }

    @MainActor
    func testStudyWebViewAttachesWithUsableFrameInNormalWindow() {
        let vm = StudyBrowserViewModel()
        let hostingView = NSHostingView(
            rootView: StudyWebView(viewModel: vm)
                .frame(width: 640, height: 480)
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hostingView
        window.makeKeyAndOrderFront(nil)
        hostingView.layoutSubtreeIfNeeded()

        let webView = vm.resolveOrCreateWebView()
        XCTAssertTrue(webView.window === window)
        XCTAssertGreaterThan(webView.bounds.width, 0)
        XCTAssertGreaterThan(webView.bounds.height, 0)
        XCTAssertNotNil(webView.navigationDelegate)
        XCTAssertNotNil(webView.uiDelegate)

        window.orderOut(nil)
    }

    func testInternalBenignSubframesAllowedWithoutWeakeningMainFrameOrThirdPartySubframeBlocking() throws {
        let rules = [AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains)]
        let settings = BrowserSettings(blockDisallowedSubframes: true, openPopupsInCurrentTab: true)

        XCTAssertEqual(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "about:blank"),
                isForMainFrame: false,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ),
            .allow
        )
        XCTAssertEqual(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "about:srcdoc"),
                isForMainFrame: false,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ),
            .allow
        )
        XCTAssertEqual(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "blob:https://github.com/resource-id"),
                isForMainFrame: false,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ),
            .allow
        )

        // Dangerous/blocked schemes remain blocked on subframes & main frames alike
        XCTAssertFalse(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "javascript:alert(1)"),
                isForMainFrame: false,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ).isAllowed
        )
        XCTAssertFalse(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "about:blank"),
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ).isAllowed
        )
    }

    @MainActor
    func testNavigationFailureRecordsRetryURLIgnoresCancellationAndClearsOnCommitOrFinish() throws {
        let vm = StudyBrowserViewModel()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        vm.attach(webView: webView)

        vm.updateConfiguration(
            allowedWebsites: [AllowedWebsiteEntry(domain: "docs.github.com", subdomainPolicy: .includeSubdomains)],
            browserSettings: BrowserSettings(),
            isEnforcingAllowlist: true,
            scopeName: "Docs Study",
            isSessionSnapshotLocked: false
        )

        let targetURL = try XCTUnwrap(URL(string: "https://docs.github.com/en"))
        vm.load(url: targetURL)
        vm.handleProvisionalNavigationStarted(navigation: nil, url: targetURL)
        XCTAssertTrue(vm.isLoading)

        // Cancelled error (-999) and policy interruption (102) must never raise an error banner
        vm.handleNavigationError(NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
        XCTAssertNil(vm.navigationErrorMessage)

        vm.handleProvisionalNavigationStarted(navigation: nil, url: targetURL)
        vm.handleNavigationError(NSError(domain: "WebKitErrorDomain", code: 102))
        XCTAssertNil(vm.navigationErrorMessage)

        // Real network error captures lastFailedURL, stops loading, and shows message
        vm.handleProvisionalNavigationStarted(navigation: nil, url: targetURL)
        let networkError = NSError(
            domain: NSURLErrorDomain,
            code: NSURLErrorCannotFindHost,
            userInfo: [NSLocalizedDescriptionKey: "A server with the specified hostname could not be found."]
        )
        vm.handleNavigationError(networkError, failingURL: targetURL, isProvisional: true)

        XCTAssertFalse(vm.isLoading)
        XCTAssertEqual(vm.lastFailedURL, targetURL)
        XCTAssertNotNil(vm.navigationErrorMessage)
        XCTAssertTrue(vm.navigationErrorMessage?.contains("docs.github.com") ?? false)

        // Retry clears stale error and re-targets the failed URL
        vm.reload()
        XCTAssertNil(vm.navigationErrorMessage)
        XCTAssertEqual(vm.pendingURL, targetURL)

        // Superseded navigation failure must NOT emit stale error banner
        let firstNav = webView.load(URLRequest(url: targetURL))
        let secondURL = try XCTUnwrap(URL(string: "https://docs.github.com/get-started"))
        let secondNav = webView.load(URLRequest(url: secondURL))
        vm.handleProvisionalNavigationStarted(navigation: secondNav, url: secondURL)
        vm.handleNavigationError(
            NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut),
            navigation: firstNav,
            failingURL: targetURL,
            isProvisional: true
        )
        XCTAssertNil(vm.navigationErrorMessage)
        XCTAssertTrue(vm.isLoading)

        // Commit/finish clears remaining error & retry state
        vm.handleNavigationCommitted(navigation: secondNav, url: secondURL)
        vm.handleNavigationFinished(navigation: secondNav, url: secondURL)
        XCTAssertNil(vm.navigationErrorMessage)
        XCTAssertNil(vm.lastFailedURL)
        XCTAssertNil(vm.pendingURL)
        XCTAssertFalse(vm.isLoading)
        XCTAssertEqual(vm.currentURL, secondURL)
    }

    @MainActor
    private func makeCoordinatorStack(tempDir: URL) throws -> (
        container: ModelContainer,
        coordinator: AppCoordinator
    ) {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        try SeedDataProvider.seedIfNeeded(in: container.mainContext)

        let keychain = InMemoryKeychainStore()
        let integrity = SessionIntegrityService(keychain: keychain)
        let clock = MockClockSource(now: Date(timeIntervalSince1970: 1_700_000_000))
        let auditLog = SecurityAuditLog(
            integrityService: integrity,
            clock: clock,
            fileURL: tempDir.appendingPathComponent("audit.json")
        )
        let browserVM = StudyBrowserViewModel()
        let restrictionEngine = RestrictionEngine(
            browserViewModel: browserVM,
            appRestrictionProvider: nil,
            recoveryStore: RestrictionRecoveryStore(
                fileURL: tempDir.appendingPathComponent("restriction.json"),
                integrityService: integrity
            ),
            auditLog: auditLog
        )
        let engine = SessionEngine(
            persistenceService: SwiftDataSessionPersistenceService(modelContext: container.mainContext),
            snapshotStore: ActiveSessionSnapshotStore(
                fileURL: tempDir.appendingPathComponent("snapshot.json"),
                integrityService: integrity
            ),
            clock: clock,
            tickInterval: .seconds(60),
            restrictionEngine: restrictionEngine,
            integrityService: integrity,
            auditLog: auditLog
        )
        let coordinator = AppCoordinator(
            sessionEngine: engine,
            restrictionEngine: restrictionEngine,
            browserViewModel: browserVM,
            environmentRepository: SwiftDataStudyEnvironmentRepository(modelContext: container.mainContext),
            integrityService: integrity,
            auditLog: auditLog,
            themeManager: ThemeManager(initialPreference: .system, appearanceApplier: nil)
        )
        return (container, coordinator)
    }

    @MainActor
    func testProgrammingStudySeedAllowsDeveloperAppleSubdomainsWithoutBroadWildcard() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockSeedPolicy-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (container, coordinator) = try makeCoordinatorStack(tempDir: tempDir)
        defer { _ = container }
        let programming = try XCTUnwrap(coordinator.environments.first(where: { $0.name == "Programming Study" }))
        let appleRule = try XCTUnwrap(programming.allowedWebsites.first(where: { $0.domain == "developer.apple.com" }))
        XCTAssertEqual(appleRule.effectiveSubdomainPolicy, .includeSubdomains)

        XCTAssertTrue(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "https://developer.apple.com/documentation"),
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: programming.allowedWebsites,
                browserSettings: programming.browserSettings
            ).isAllowed
        )
        XCTAssertTrue(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "https://docs-assets.developer.apple.com/published/data.json"),
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: programming.allowedWebsites,
                browserSettings: programming.browserSettings
            ).isAllowed
        )
        XCTAssertFalse(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "https://www.apple.com"),
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: programming.allowedWebsites,
                browserSettings: programming.browserSettings
            ).isAllowed
        )
        XCTAssertFalse(
            StudyBrowserNavigationPolicy.evaluate(
                url: URL(string: "https://evildeveloper.apple.com"),
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: programming.allowedWebsites,
                browserSettings: programming.browserSettings
            ).isAllowed
        )
    }

    @MainActor
    func testIdleBrowserPermitsNormalWebsitesAndDoesNotForceAppleRedirect() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockIdleBrowser-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (container, coordinator) = try makeCoordinatorStack(tempDir: tempDir)
        defer { _ = container }
        let browser = coordinator.browserViewModel
        _ = browser.resolveOrCreateWebView()

        XCTAssertFalse(coordinator.isPreviewAllowlistEnabled)
        XCTAssertFalse(browser.isEnforcingAllowlist)
        XCTAssertFalse(browser.isSessionSnapshotLocked)

        coordinator.openStudyBrowser()
        XCTAssertEqual(coordinator.selectedSection, .browser)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertNil(browser.currentURL)

        for urlString in [
            "https://www.google.com",
            "https://github.com/apple/swift",
            "https://www.apple.com",
            "https://developer.apple.com"
        ] {
            let url = try XCTUnwrap(URL(string: urlString))
            browser.load(url: url)
            XCTAssertNil(browser.blockedState, "Expected idle Open Browser to allow \(urlString)")
            XCTAssertEqual(browser.currentURL, url)
        }
    }

    @MainActor
    func testPreviewAllowlistToggleAndEnvironmentPolicyPrecedence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockPreviewToggle-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (container, coordinator) = try makeCoordinatorStack(tempDir: tempDir)
        defer { _ = container }
        let browser = coordinator.browserViewModel
        _ = browser.resolveOrCreateWebView()

        let githubURL = try XCTUnwrap(URL(string: "https://github.com"))
        let googleURL = try XCTUnwrap(URL(string: "https://www.google.com"))
        browser.load(url: githubURL)
        XCTAssertEqual(browser.currentURL, githubURL)

        // Enabling Preview Allowlist enforces Programming Study rules while keeping allowed URL intact
        coordinator.setPreviewAllowlistEnabled(true)
        XCTAssertTrue(coordinator.isPreviewAllowlistEnabled)
        XCTAssertTrue(browser.isEnforcingAllowlist)
        XCTAssertFalse(browser.isSessionSnapshotLocked)
        XCTAssertNil(browser.blockedState)
        XCTAssertEqual(browser.currentURL, githubURL)

        browser.load(url: googleURL)
        XCTAssertNotNil(browser.blockedState)

        // Disabling Preview restores Open Browser and clears host block cleanly
        coordinator.setPreviewAllowlistEnabled(false)
        XCTAssertFalse(coordinator.isPreviewAllowlistEnabled)
        XCTAssertFalse(browser.isEnforcingAllowlist)
        XCTAssertNil(browser.blockedState)

        // Environment with enforceBrowserAllowlist = false never falsely reports Allowlist Active even if preview toggle is ON
        let unrestrictedEnv = StudyEnvironmentConfiguration(
            name: "Unrestricted Study",
            allowedWebsites: [],
            restrictionPolicy: RestrictionPolicy(
                preset: .custom,
                enforceBrowserAllowlist: false,
                enforceAppGuard: false,
                blockExternalBrowsers: false,
                enableForegroundKioskOptions: false,
                allowEarlyCancellation: true
            )
        )
        let savedUnrestricted = try SwiftDataStudyEnvironmentRepository(modelContext: container.mainContext)
            .create(unrestrictedEnv)
        coordinator.reloadEnvironments()
        coordinator.selectEnvironment(savedUnrestricted, applyToDraft: false)
        coordinator.setPreviewAllowlistEnabled(true)
        XCTAssertTrue(coordinator.isPreviewAllowlistEnabled)
        XCTAssertFalse(browser.isEnforcingAllowlist)
    }

    @MainActor
    func testActiveSessionSnapshotOverridesPreviewAndRestoresIdleOnCompletion() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockSessionBrowser-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (container, coordinator) = try makeCoordinatorStack(tempDir: tempDir)
        defer { _ = container }
        let browser = coordinator.browserViewModel
        _ = browser.resolveOrCreateWebView()

        // Ensure idle preview starts OFF
        XCTAssertFalse(coordinator.isPreviewAllowlistEnabled)
        XCTAssertFalse(browser.isEnforcingAllowlist)

        // Start a session with browser allowlist active (and app guard disabled for isolated browser test)
        var draft = coordinator.sessionDraft
        draft.name = "Strict Browser Session"
        draft.durationMinutes = 30
        draft.allowedWebsites = [AllowedWebsiteEntry(domain: "docs.github.com", subdomainPolicy: .exactOnly)]
        draft.restrictionPolicy = RestrictionPolicy(
            preset: .browserFocusedStudy,
            enforceBrowserAllowlist: true,
            enforceAppGuard: false,
            blockExternalBrowsers: false,
            enableForegroundKioskOptions: false,
            allowEarlyCancellation: true
        )
        coordinator.sessionDraft = draft
        coordinator.startSession()

        XCTAssertTrue(coordinator.isSessionLocked)
        XCTAssertTrue(browser.isSessionSnapshotLocked)
        XCTAssertTrue(browser.isEnforcingAllowlist)

        // Attempting to toggle preview, navigate sections, or sync idle preview MUST NOT weaken active session
        coordinator.setPreviewAllowlistEnabled(false)
        coordinator.syncBrowserPreviewIfIdle()
        coordinator.navigate(to: .settings)
        coordinator.openStudyBrowser()
        XCTAssertTrue(browser.isSessionSnapshotLocked)
        XCTAssertTrue(browser.isEnforcingAllowlist)

        browser.load(url: try XCTUnwrap(URL(string: "https://www.google.com")))
        XCTAssertNotNil(browser.blockedState)

        // Ending active session deactivates lock and returns browser cleanly to idle Open Browser mode
        coordinator.endSessionEarlyInDevelopment()
        XCTAssertFalse(coordinator.isSessionLocked)
        XCTAssertFalse(browser.isSessionSnapshotLocked)
        XCTAssertFalse(browser.isEnforcingAllowlist)
    }

    @MainActor
    func testReturnToStudyHandlesCommittedRedirectDisallowedHomepageAndActiveSessionSafely() throws {
        let vm = StudyBrowserViewModel()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        vm.attach(webView: webView)

        let githubURL = try XCTUnwrap(URL(string: "https://github.com"))
        let appleHome = try XCTUnwrap(URL(string: "https://developer.apple.com"))
        let disallowedApple = try XCTUnwrap(URL(string: "https://www.apple.com"))

        // 1. Committed allowed page followed by blocked navigation recovers to committed page without reload loop
        vm.updateConfiguration(
            allowedWebsites: [
                AllowedWebsiteEntry(domain: "developer.apple.com", subdomainPolicy: .exactOnly),
                AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains)
            ],
            browserSettings: BrowserSettings(homepageURLString: appleHome.absoluteString),
            isEnforcingAllowlist: true,
            scopeName: "Test Env",
            isSessionSnapshotLocked: true
        )
        vm.handleNavigationCommitted(navigation: nil, url: githubURL)
        vm.handleNavigationFinished(navigation: nil, url: githubURL)
        vm.load(url: try XCTUnwrap(URL(string: "https://reddit.com")))
        XCTAssertNotNil(vm.blockedState)

        vm.returnToStudy()
        XCTAssertNil(vm.blockedState)
        XCTAssertEqual(vm.currentURL, githubURL)
        XCTAssertTrue(vm.isEnforcingAllowlist)

        // 2. Provisional redirect off homepage avoids looping back to the redirecting homepage
        vm.resetBrowserState(clearWebsiteData: false)
        vm.load(url: appleHome)
        let redirectDecision = vm.evaluateNavigationAction(
            url: disallowedApple,
            isForMainFrame: true,
            isNewWindowRequest: false
        )
        XCTAssertFalse(redirectDecision.isAllowed)
        XCTAssertNotNil(vm.blockedState)

        vm.returnToStudy()
        XCTAssertNil(vm.blockedState)
        XCTAssertEqual(vm.currentURL, githubURL)

        // 3. No history and disallowed homepage cleanly clears to empty neutral state without bypassing active lock
        vm.updateConfiguration(
            allowedWebsites: [],
            browserSettings: BrowserSettings(homepageURLString: "https://reddit.com"),
            isEnforcingAllowlist: true,
            scopeName: "Empty Active Lock",
            isSessionSnapshotLocked: true
        )
        XCTAssertNotNil(vm.blockedState)
        vm.returnToStudy()
        XCTAssertNil(vm.blockedState)
        XCTAssertNil(vm.currentURL)
        XCTAssertTrue(vm.isEnforcingAllowlist)
    }
}
