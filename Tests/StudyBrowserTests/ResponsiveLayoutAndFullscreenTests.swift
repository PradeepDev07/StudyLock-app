import SwiftData
import WebKit
import XCTest
@testable import StudyLock

final class ResponsiveLayoutAndFullscreenTests: XCTestCase {
    @MainActor
    private func makeCoordinator(tempDir: URL) throws -> AppCoordinator {
        let keychain = InMemoryKeychainStore()
        let integrity = SessionIntegrityService(keychain: keychain)
        let clock = MockClockSource(now: Date(timeIntervalSince1970: 1_700_000_000))
        let auditLog = SecurityAuditLog(
            integrityService: integrity,
            clock: clock,
            fileURL: tempDir.appendingPathComponent("audit.json")
        )
        let container = try PersistenceContainer.makeContainer(inMemory: true)
        let browserViewModel = StudyBrowserViewModel()
        let restrictionEngine = RestrictionEngine(
            browserViewModel: browserViewModel,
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
        return AppCoordinator(
            sessionEngine: engine,
            restrictionEngine: restrictionEngine,
            browserViewModel: browserViewModel,
            integrityService: integrity,
            auditLog: auditLog
        )
    }

    @MainActor
    func testSidebarCollapseExpansionAndImmersiveRestore() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockLayoutTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let coordinator = try makeCoordinator(tempDir: tempDir)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
        XCTAssertFalse(coordinator.isBrowserImmersive)

        // Entering immersive from expanded collapses sidebar and remembers expanded state
        coordinator.enterBrowserImmersive()
        XCTAssertEqual(coordinator.selectedSection, .browser)
        XCTAssertTrue(coordinator.isBrowserImmersive)
        XCTAssertEqual(coordinator.sidebarColumnState, .collapsed)

        // Exiting immersive restores expanded sidebar
        coordinator.exitBrowserImmersive(restoreSidebar: true)
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)

        // If user already collapsed sidebar manually before immersive, exit preserves collapsed state
        coordinator.setSidebarColumnState(.collapsed)
        coordinator.enterBrowserImmersive()
        XCTAssertTrue(coordinator.isBrowserImmersive)
        XCTAssertEqual(coordinator.sidebarColumnState, .collapsed)

        coordinator.exitBrowserImmersive(restoreSidebar: true)
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertEqual(coordinator.sidebarColumnState, .collapsed)

        // Navigating away from browser automatically exits immersive mode and restores sidebar state
        coordinator.setSidebarColumnState(.expanded)
        coordinator.enterBrowserImmersive()
        coordinator.selectedSection = .dashboard
        coordinator.handleSectionSelectionChanged(to: .dashboard)
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)

        // Manually re-expanding sidebar via native controls while immersive exits immersive cleanly
        coordinator.enterBrowserImmersive()
        coordinator.setSidebarColumnState(.expanded)
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
    }

    @MainActor
    func testBrowserPreservesWKWebViewInstanceURLAndAllowlistAcrossImmersiveTransitions() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockBrowserUITests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let coordinator = try makeCoordinator(tempDir: tempDir)
        let browser = coordinator.browserViewModel

        // Same WKWebView instance retained across repeated mounts & element fullscreen enabled
        let firstView = browser.resolveOrCreateWebView()
        let secondView = browser.resolveOrCreateWebView()
        XCTAssertTrue(firstView === secondView)
        XCTAssertTrue(firstView.configuration.preferences.isElementFullscreenEnabled)

        browser.updateConfiguration(
            allowedWebsites: [AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains)],
            browserSettings: BrowserSettings(),
            isEnforcingAllowlist: true,
            scopeName: "Programming Study",
            isSessionSnapshotLocked: true
        )

        let allowedURL = try XCTUnwrap(URL(string: "https://github.com/apple"))
        browser.load(url: allowedURL)
        XCTAssertEqual(browser.currentURL, allowedURL)
        XCTAssertEqual(browser.addressBarText, allowedURL.absoluteString)
        XCTAssertNil(browser.blockedState)

        // Enter & exit immersive mode -> URL, instance, and allowlist stay intact
        coordinator.toggleBrowserImmersive()
        XCTAssertTrue(coordinator.isBrowserImmersive)
        XCTAssertTrue(browser.resolveOrCreateWebView() === firstView)
        XCTAssertEqual(browser.currentURL, allowedURL)
        XCTAssertTrue(browser.isEnforcingAllowlist)

        // Disallowed URL remains blocked during immersive mode
        browser.load(url: try XCTUnwrap(URL(string: "https://youtube.com")))
        XCTAssertNotNil(browser.blockedState)
        browser.returnToStudy()
        XCTAssertNil(browser.blockedState)
        XCTAssertEqual(browser.currentURL, allowedURL)

        coordinator.toggleBrowserImmersive()
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertEqual(browser.currentURL, allowedURL)

        // HTML fullscreen state tracking
        browser.handleHTMLFullscreenStateChange(.enteringFullscreen)
        XCTAssertTrue(browser.isHTMLFullscreenActive)
        browser.handleHTMLFullscreenStateChange(.inFullscreen)
        XCTAssertTrue(browser.isHTMLFullscreenActive)
        browser.handleHTMLFullscreenStateChange(.exitingFullscreen)
        XCTAssertFalse(browser.isHTMLFullscreenActive)
        browser.handleHTMLFullscreenStateChange(.notInFullscreen)
        XCTAssertFalse(browser.isHTMLFullscreenActive)
    }

    func testResponsiveGridMetricsColumnBreakpoints() {
        XCTAssertEqual(ResponsiveGridMetrics.metricColumnCount(forWidth: 420), 1)
        XCTAssertEqual(ResponsiveGridMetrics.metricColumnCount(forWidth: 560), 2)
        XCTAssertEqual(ResponsiveGridMetrics.metricColumnCount(forWidth: 980), 4)

        XCTAssertEqual(ResponsiveGridMetrics.cardColumnCount(forWidth: 520), 1)
        XCTAssertEqual(ResponsiveGridMetrics.cardColumnCount(forWidth: 700), 2)
        XCTAssertEqual(ResponsiveGridMetrics.cardColumnCount(forWidth: 1120), 3)
    }
}
