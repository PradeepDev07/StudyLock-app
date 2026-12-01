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
}
