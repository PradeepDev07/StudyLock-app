import WebKit
import XCTest
@testable import StudyLock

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
}
