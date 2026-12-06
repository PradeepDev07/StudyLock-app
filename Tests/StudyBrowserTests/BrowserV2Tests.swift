import AppKit
import Observation
import SwiftUI
import WebKit
import XCTest
@testable import StudyLock

@MainActor
private final class RecordingBrowserWebView: WKWebView {
    private(set) var requestedURLs: [URL] = []

    override func load(_ request: URLRequest) -> WKNavigation? {
        if let url = request.url {
            requestedURLs.append(url)
        }
        return nil
    }
}

final class BrowserV2Tests: XCTestCase {
    @MainActor
    private func makeController() -> BrowserController {
        BrowserController {
            RecordingBrowserWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        }
    }

    func testAddressBarAcceptsBareDomainsAndRejectsUnsupportedSchemes() throws {
        for domain in ["google.com", "github.com", "apple.com", "developer.apple.com"] {
            XCTAssertEqual(
                BrowserNavigationValidator.parseAddressBarInput(domain),
                .loadableURL(try XCTUnwrap(URL(string: "https://\(domain)")))
            )
        }
        XCTAssertEqual(
            BrowserNavigationValidator.parseAddressBarInput(
                "study plan",
                searchProvider: .duckDuckGo
            ),
            .loadableURL(try XCTUnwrap(URL(string: "https://duckduckgo.com/?q=study%20plan")))
        )
        XCTAssertEqual(
            BrowserNavigationValidator.parseAddressBarInput("github"),
            .loadableURL(try XCTUnwrap(URL(string: "https://www.google.com/search?q=github")))
        )
        // Locked sessions must never synthesize a search-engine URL (google.com included).
        XCTAssertEqual(
            BrowserNavigationValidator.parseAddressBarInput("study plan", allowSearch: false),
            .blocked(reason: .searchDisabled, rawInput: "study plan")
        )
        XCTAssertEqual(
            BrowserNavigationValidator.parseAddressBarInput("github", allowSearch: false),
            .blocked(reason: .searchDisabled, rawInput: "github")
        )
        XCTAssertEqual(
            BrowserNavigationValidator.parseAddressBarInput("github.com", allowSearch: false),
            .loadableURL(try XCTUnwrap(URL(string: "https://github.com")))
        )
        XCTAssertEqual(
            BrowserNavigationValidator.parseAddressBarInput("javascript:alert(1)"),
            .blocked(reason: .unsupportedScheme("javascript"), rawInput: "javascript:alert(1)")
        )
        XCTAssertEqual(
            BrowserNavigationValidator.parseAddressBarInput(""),
            .blocked(reason: .invalidURL, rawInput: "")
        )
    }

    func testOlderBrowserSettingsDecodeWithDefaultSearchProvider() throws {
        let legacyJSON = """
        {
          "blockDisallowedSubframes": true,
          "openPopupsInCurrentTab": true,
          "clearWebsiteDataOnSessionEnd": false
        }
        """

        let settings = try JSONDecoder().decode(
            BrowserSettings.self,
            from: XCTUnwrap(legacyJSON.data(using: .utf8))
        )

        XCTAssertNil(settings.searchProvider)
        XCTAssertEqual(settings.effectiveSearchProvider, .google)
    }

    func testNavigationValidatorAllowsIdleBrowsingAndBlocksRedirectTargetsAndUnsafeSchemes() throws {
        let rules = [
            AllowedWebsiteEntry(domain: "developer.apple.com", subdomainPolicy: .includeSubdomains),
            AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains)
        ]
        let settings = BrowserSettings(openPopupsInCurrentTab: true)

        for url in [
            "https://google.com",
            "https://github.com/apple",
            "https://apple.com",
            "https://developer.apple.com/documentation",
            "https://docs-assets.developer.apple.com/content"
        ] {
            XCTAssertTrue(
                BrowserNavigationValidator.evaluate(
                    url: URL(string: url),
                    isForMainFrame: true,
                    isEnforcingAllowlist: false,
                    allowedWebsites: [],
                    browserSettings: settings
                ).isAllowed
            )
        }

        XCTAssertFalse(
            BrowserNavigationValidator.evaluate(
                url: URL(string: "https://www.apple.com"),
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ).isAllowed
        )
        for unsafe in ["javascript:alert(1)", "file:///etc/passwd", "data:text/html,hi", "slack://open"] {
            XCTAssertFalse(
                BrowserNavigationValidator.evaluate(
                    url: URL(string: unsafe),
                    isForMainFrame: true,
                    isEnforcingAllowlist: false,
                    allowedWebsites: [],
                    browserSettings: settings
                ).isAllowed
            )
        }
        XCTAssertEqual(
            BrowserNavigationValidator.evaluate(
                url: URL(string: "https://gist.github.com"),
                isForMainFrame: true,
                isNewWindowRequest: true,
                isEnforcingAllowlist: true,
                allowedWebsites: rules,
                browserSettings: settings
            ),
            .allowInCurrentTab(try XCTUnwrap(URL(string: "https://gist.github.com")))
        )
    }

    @MainActor
    func testQueuedNavigationRunsOnceAndWebViewOwnershipSurvivesAttachmentChanges() throws {
        let controller = makeController()
        let requestedURL = try XCTUnwrap(URL(string: "https://github.com"))

        controller.navigate(to: requestedURL)
        XCTAssertEqual(controller.pendingURL, requestedURL)

        let webView = try XCTUnwrap(controller.createWebView() as? RecordingBrowserWebView)
        controller.attachWebView(webView)
        XCTAssertTrue(controller.isWebViewAttached)
        controller.detachWebView(webView)
        XCTAssertFalse(controller.isWebViewAttached)
        controller.attachWebView(webView)
        controller.attachWebView(webView)

        XCTAssertTrue(controller.createWebView() === webView)
        XCTAssertEqual(webView.requestedURLs, [requestedURL])
        XCTAssertNotNil(webView.navigationDelegate)
        XCTAssertNotNil(webView.uiDelegate)
        XCTAssertTrue(controller.isWebViewAttached)
    }

    @MainActor
    func testHomepageActionIssuesARealWebKitNavigationRequest() throws {
        let controller = makeController()
        let homepage = try XCTUnwrap(URL(string: "https://developer.apple.com"))
        controller.configureIdle(
            allowedWebsites: [],
            browserSettings: BrowserSettings(homepageURLString: homepage.absoluteString),
            previewAllowlistEnabled: false,
            scopeName: "Programming"
        )
        let webView = try XCTUnwrap(controller.createWebView() as? RecordingBrowserWebView)

        controller.openHomepage()

        XCTAssertEqual(webView.requestedURLs, [homepage])
        XCTAssertEqual(controller.currentURL, homepage)
        XCTAssertTrue(controller.isLoading)
    }

    @MainActor
    func testAddressBarSubmitsDomainToTheOwnedWebView() throws {
        let controller = makeController()
        let webView = try XCTUnwrap(controller.createWebView() as? RecordingBrowserWebView)

        controller.setAddressBarText("github.com")
        controller.navigateToAddressBarInput()

        XCTAssertEqual(webView.requestedURLs, [try XCTUnwrap(URL(string: "https://github.com"))])
        XCTAssertNil(controller.blockedState)
    }

    @MainActor
    func testAddressBarSearchUsesTheConfiguredProvider() throws {
        let controller = makeController()
        let webView = try XCTUnwrap(controller.createWebView() as? RecordingBrowserWebView)
        controller.configureIdle(
            allowedWebsites: [],
            browserSettings: BrowserSettings(searchProvider: .duckDuckGo),
            previewAllowlistEnabled: false,
            scopeName: "Open Browser"
        )

        controller.setAddressBarText("how to focus")
        controller.navigateToAddressBarInput()

        let requestedURL = try XCTUnwrap(webView.requestedURLs.first)
        XCTAssertEqual(requestedURL.host, "duckduckgo.com")
        XCTAssertEqual(
            URLComponents(url: requestedURL, resolvingAgainstBaseURL: false)?.queryItems?.first?.value,
            "how to focus"
        )
        XCTAssertNil(controller.blockedState)
    }

    @MainActor
    func testAddressBarSearchRemainsSubjectToTheActiveAllowlist() throws {
        let controller = makeController()
        let webView = try XCTUnwrap(controller.createWebView() as? RecordingBrowserWebView)
        let snapshot = EnvironmentSnapshot(
            environmentName: "GitHub Study",
            allowedApplications: [],
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com")],
            restrictionPolicy: .browserFocusedStudy,
            browserSettings: BrowserSettings(searchProvider: .google),
            capabilitiesAtCapture: []
        )
        controller.applySessionSnapshot(snapshot)
        controller.setAddressBarText("how to focus")

        controller.navigateToAddressBarInput()

        XCTAssertNotNil(controller.blockedState)
        XCTAssertNil(controller.pendingURL)
        XCTAssertTrue(webView.requestedURLs.isEmpty)
    }

    @MainActor
    func testTabsRetainSeparateWebViewsAndNavigationStateWhenSwitchedOrClosed() throws {
        let controller = makeController()
        let firstTabID = controller.activeTabID
        let firstWebView = try XCTUnwrap(controller.createWebView() as? RecordingBrowserWebView)
        let firstURL = try XCTUnwrap(URL(string: "https://github.com"))

        controller.navigate(to: firstURL)
        controller.handleNavigationCommitted(nil, url: firstURL)
        controller.handleNavigationFinished(nil, url: firstURL)

        controller.newTab()
        let secondTabID = controller.activeTabID
        let secondWebView = try XCTUnwrap(controller.createWebView() as? RecordingBrowserWebView)
        let secondURL = try XCTUnwrap(URL(string: "https://developer.apple.com"))
        XCTAssertFalse(firstWebView === secondWebView)

        controller.navigate(to: secondURL)
        controller.selectTab(firstTabID)
        XCTAssertEqual(controller.currentURL, firstURL)
        XCTAssertTrue(controller.createWebView() === firstWebView)
        XCTAssertEqual(firstWebView.requestedURLs, [firstURL])

        controller.selectTab(secondTabID)
        controller.closeTab(firstTabID)
        XCTAssertEqual(controller.activeTabID, secondTabID)
        XCTAssertEqual(controller.currentURL, secondURL)
        XCTAssertTrue(controller.createWebView() === secondWebView)
        XCTAssertEqual(secondWebView.requestedURLs, [secondURL])

        controller.closeActiveTab()
        XCTAssertEqual(controller.tabs.count, 1)
        XCTAssertNotEqual(controller.activeTabID, secondTabID)
        XCTAssertNil(controller.currentURL)
    }

    @MainActor
    func testWorkspaceCanResolveStablePerTabWebViews() throws {
        let controller = makeController()
        let firstTabID = controller.activeTabID
        let firstWebView = try XCTUnwrap(controller.createWebView(forTab: firstTabID))
        XCTAssertTrue(controller.createWebView(forTab: firstTabID) === firstWebView)

        controller.newTab()
        let secondTabID = controller.activeTabID
        let secondWebView = try XCTUnwrap(controller.createWebView(forTab: secondTabID))
        XCTAssertFalse(firstWebView === secondWebView)

        controller.selectTab(firstTabID)
        XCTAssertTrue(controller.createWebView(forTab: firstTabID) === firstWebView)
        XCTAssertTrue(controller.createWebView() === firstWebView)
        XCTAssertNil(controller.createWebView(forTab: UUID()))
    }

    @MainActor
    func testNewTabsInheritAndEnforceTheActiveSessionSnapshot() throws {
        let controller = makeController()
        let firstTabID = controller.activeTabID
        let snapshot = EnvironmentSnapshot(
            environmentName: "GitHub Study",
            allowedApplications: [],
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains)],
            restrictionPolicy: .browserFocusedStudy,
            browserSettings: BrowserSettings(),
            capabilitiesAtCapture: []
        )

        controller.applySessionSnapshot(snapshot)
        controller.newTab()
        let secondTabID = controller.activeTabID
        controller.navigate(to: try XCTUnwrap(URL(string: "https://google.com")))
        XCTAssertNotNil(controller.blockedState)

        controller.configureIdle(
            allowedWebsites: [],
            browserSettings: BrowserSettings(),
            previewAllowlistEnabled: false,
            scopeName: "Open Browser"
        )
        controller.selectTab(firstTabID)
        XCTAssertTrue(controller.isSessionSnapshotLocked)
        XCTAssertTrue(controller.isEnforcingAllowlist)
        XCTAssertEqual(controller.sessionSnapshot, snapshot)

        controller.selectTab(secondTabID)
        let redirectDecision = controller.evaluateNavigationAction(
            url: URL(string: "https://google.com/redirect"),
            isForMainFrame: true,
            isNewWindowRequest: false
        )
        XCTAssertFalse(redirectDecision.isAllowed)
        XCTAssertNotNil(controller.blockedState)
    }

    @MainActor
    func testIdlePreviewAllowlistIsOptionalAndReversible() throws {
        let controller = makeController()
        let firstTabID = controller.activeTabID
        let allowedWebsites = [AllowedWebsiteEntry(domain: "github.com")]
        let deniedURL = try XCTUnwrap(URL(string: "https://google.com"))

        controller.configureIdle(
            allowedWebsites: allowedWebsites,
            browserSettings: BrowserSettings(),
            previewAllowlistEnabled: false,
            scopeName: "GitHub Preview"
        )
        controller.newTab()
        let secondTabID = controller.activeTabID
        controller.navigate(to: deniedURL)
        XCTAssertNil(controller.blockedState)

        controller.selectTab(firstTabID)
        controller.navigate(to: deniedURL)
        XCTAssertNil(controller.blockedState)

        controller.configureIdle(
            allowedWebsites: allowedWebsites,
            browserSettings: BrowserSettings(),
            previewAllowlistEnabled: true,
            scopeName: "GitHub Preview"
        )
        controller.navigate(to: deniedURL)
        XCTAssertNotNil(controller.blockedState)

        controller.selectTab(secondTabID)
        controller.navigate(to: deniedURL)
        XCTAssertNotNil(controller.blockedState)

        controller.configureIdle(
            allowedWebsites: allowedWebsites,
            browserSettings: BrowserSettings(),
            previewAllowlistEnabled: false,
            scopeName: "GitHub Preview"
        )
        controller.navigate(to: deniedURL)
        XCTAssertNil(controller.blockedState)

        controller.selectTab(firstTabID)
        controller.navigate(to: deniedURL)
        XCTAssertNil(controller.blockedState)
    }

    @MainActor
    func testActiveSessionSnapshotCannotBeOverriddenByIdleConfiguration() throws {
        let controller = makeController()
        let snapshot = EnvironmentSnapshot(
            environmentName: "GitHub Study",
            allowedApplications: [],
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains)],
            restrictionPolicy: .browserFocusedStudy,
            browserSettings: BrowserSettings(),
            capabilitiesAtCapture: []
        )
        controller.configureIdle(
            allowedWebsites: [],
            browserSettings: BrowserSettings(),
            previewAllowlistEnabled: false,
            scopeName: "Open Browser"
        )
        controller.applySessionSnapshot(snapshot)

        controller.configureIdle(
            allowedWebsites: [],
            browserSettings: BrowserSettings(homepageURLString: "https://google.com"),
            previewAllowlistEnabled: false,
            scopeName: "Edited Environment"
        )
        controller.navigate(to: try XCTUnwrap(URL(string: "https://google.com")))
        let redirectDecision = controller.evaluateNavigationAction(
            url: URL(string: "https://google.com/redirected"),
            isForMainFrame: true,
            isNewWindowRequest: false
        )

        XCTAssertEqual(controller.sessionSnapshot, snapshot)
        XCTAssertTrue(controller.isSessionSnapshotLocked)
        XCTAssertTrue(controller.isEnforcingAllowlist)
        XCTAssertEqual(controller.allowedWebsites.map(\.domain), ["github.com"])
        XCTAssertNotNil(controller.blockedState)
        XCTAssertFalse(redirectDecision.isAllowed)

        controller.endSession()
        XCTAssertFalse(controller.isSessionSnapshotLocked)
        XCTAssertFalse(controller.isEnforcingAllowlist)
        controller.navigate(to: try XCTUnwrap(URL(string: "https://google.com")))
        XCTAssertNil(controller.blockedState)
    }

    @MainActor
    func testNavigationFailureIsVisibleAndRetryTargetsFailedURL() throws {
        let controller = makeController()
        let webView = try XCTUnwrap(controller.createWebView() as? RecordingBrowserWebView)
        let url = try XCTUnwrap(URL(string: "https://missing.example"))

        controller.navigate(to: url)
        controller.handleNavigationError(
            NSError(
                domain: NSURLErrorDomain,
                code: NSURLErrorCannotFindHost,
                userInfo: [NSLocalizedDescriptionKey: "The host could not be found."]
            ),
            navigation: nil,
            failingURL: url,
            isProvisional: true
        )
        XCTAssertEqual(controller.state.navigationState, .failed)
        XCTAssertNotNil(controller.navigationErrorMessage)

        controller.reload()
        XCTAssertEqual(webView.requestedURLs, [url, url])
        XCTAssertNil(controller.navigationErrorMessage)
    }

    @MainActor
    func testStopLoadingRestoresLastCommittedAddress() throws {
        let controller = makeController()
        _ = controller.createWebView()
        let committedURL = try XCTUnwrap(URL(string: "https://github.com"))
        let pendingURL = try XCTUnwrap(URL(string: "https://github.com/apple/swift"))

        controller.navigate(to: committedURL)
        controller.handleNavigationCommitted(nil, url: committedURL)
        controller.handleNavigationFinished(nil, url: committedURL)
        controller.navigate(to: pendingURL)
        controller.stopLoading()

        XCTAssertEqual(controller.currentURL, committedURL)
        XCTAssertEqual(controller.addressBarText, committedURL.absoluteString)
        XCTAssertNil(controller.pendingURL)
        XCTAssertFalse(controller.isLoading)
    }

    @MainActor
    func testSessionRestoreRevalidatesCommittedPageAndDoesNotReplayRejectedURL() throws {
        let controller = makeController()
        let webView = try XCTUnwrap(controller.createWebView() as? RecordingBrowserWebView)
        let previouslyCommittedURL = try XCTUnwrap(URL(string: "https://github.com"))

        controller.navigate(to: previouslyCommittedURL)
        controller.handleNavigationCommitted(nil, url: previouslyCommittedURL)
        controller.handleNavigationFinished(nil, url: previouslyCommittedURL)
        controller.dispose()

        let snapshot = EnvironmentSnapshot(
            environmentName: "Apple Study",
            allowedApplications: [],
            allowedWebsites: [AllowedWebsiteEntry(domain: "developer.apple.com")],
            restrictionPolicy: .browserFocusedStudy,
            browserSettings: BrowserSettings(),
            capabilitiesAtCapture: []
        )
        controller.applySessionSnapshot(snapshot)
        controller.restoreSession()
        let recreatedView = try XCTUnwrap(controller.createWebView() as? RecordingBrowserWebView)

        XCTAssertNotNil(controller.blockedState)
        XCTAssertNil(controller.pendingURL)
        XCTAssertTrue(recreatedView.requestedURLs.isEmpty)
        XCTAssertTrue(webView !== recreatedView)
    }

    @MainActor
    func testRepresentableGetsUsableWindowFrameAndKeepsOwnedWebView() {
        let controller = makeController()
        let host = NSHostingView(
            rootView: BrowserWebViewContainer(controller: controller)
                .frame(width: 640, height: 480)
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        host.layoutSubtreeIfNeeded()

        let webView = controller.createWebView()
        XCTAssertTrue(webView.window === window)
        XCTAssertGreaterThan(webView.bounds.width, 0)
        XCTAssertGreaterThan(webView.bounds.height, 0)
        XCTAssertNotNil(webView.navigationDelegate)
        XCTAssertNotNil(webView.uiDelegate)
        XCTAssertTrue(controller.createWebView() === webView)
        window.orderOut(nil)
    }

    @MainActor
    func testRealWebKitLoadsLocalPageAndPublishesItsTitle() async throws {
        guard ProcessInfo.processInfo.environment["STUDYLOCK_RUN_WEBKIT_INTEGRATION_TESTS"] == "1" else {
            throw XCTSkip("Set STUDYLOCK_RUN_WEBKIT_INTEGRATION_TESTS=1 to run the real WebKit integration test.")
        }

        let controller = BrowserController()
        let host = NSHostingView(
            rootView: BrowserWebViewContainer(controller: controller)
                .frame(width: 640, height: 480)
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()

        let title = "StudyLock Browser V2 Local Page"
        let webView = controller.createWebView()
        webView.loadHTMLString(
            "<html><head><title>\(title)</title></head><body>Browser integration</body></html>",
            baseURL: URL(string: "https://github.com/")
        )

        let deadline = Date().addingTimeInterval(10)
        while controller.pageTitle != title, Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(webView.title, title)
        XCTAssertEqual(controller.pageTitle, title)
        XCTAssertTrue(controller.isWebViewAttached)
    }

    @MainActor
    func testWebViewUsesModernSafariUserAgentAndSharedDataStore() throws {
        let first = BrowserTabController.makeWebView()
        let second = BrowserTabController.makeWebView()

        let suffix = try XCTUnwrap(first.configuration.applicationNameForUserAgent)
        XCTAssertTrue(suffix.contains("Version/"), "Sites need a Safari version token to avoid legacy fallbacks.")
        XCTAssertTrue(suffix.contains("Safari/605.1.15"))
        XCTAssertTrue(first.configuration.websiteDataStore === WKWebsiteDataStore.default())
        XCTAssertTrue(first.allowsMagnification)
        XCTAssertTrue(first.allowsBackForwardNavigationGestures)
        XCTAssertNotNil(first.underPageBackgroundColor)
    }
}
