import AppKit
import SwiftData
import SwiftUI
import WebKit
import XCTest
@testable import StudyLock

@MainActor
private final class NonLoadingWKWebView: WKWebView {
    override func load(_ request: URLRequest) -> WKNavigation? {
        nil
    }
}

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
        let browserController = BrowserController {
            NonLoadingWKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        }
        let restrictionEngine = RestrictionEngine(
            browserController: browserController,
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
        return AppCoordinator(
            sessionEngine: engine,
            restrictionEngine: restrictionEngine,
            browserController: browserController,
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
        let browser = coordinator.browserController

        // Same WKWebView instance retained across repeated mounts & element fullscreen enabled
        let firstView = browser.createWebView()
        let secondView = browser.createWebView()
        XCTAssertTrue(firstView === secondView)
        XCTAssertTrue(firstView.configuration.preferences.isElementFullscreenEnabled)

        browser.applySessionSnapshot(
            EnvironmentSnapshot(
                environmentName: "Programming Study",
                allowedApplications: [],
                allowedWebsites: [AllowedWebsiteEntry(domain: "github.com", subdomainPolicy: .includeSubdomains)],
                restrictionPolicy: .browserFocusedStudy,
                browserSettings: BrowserSettings(),
                capabilitiesAtCapture: []
            )
        )

        let allowedURL = try XCTUnwrap(URL(string: "https://github.com/apple"))
        browser.navigate(to: allowedURL)
        browser.handleNavigationCommitted(nil, url: allowedURL)
        browser.handleNavigationFinished(nil, url: allowedURL)
        XCTAssertEqual(browser.currentURL, allowedURL)
        XCTAssertEqual(browser.addressBarText, allowedURL.absoluteString)
        XCTAssertNil(browser.blockedState)

        let originalTabID = browser.activeTabID
        browser.newTab()
        browser.selectTab(originalTabID)
        let tabsBeforeFullscreen = browser.tabs
        let activeTabIDBeforeFullscreen = browser.activeTabID

        coordinator.toggleBrowserWorkspaceFullscreen()
        XCTAssertTrue(coordinator.isBrowserWorkspaceFullscreen)
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertFalse(coordinator.isNativeFullscreen)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
        XCTAssertTrue(browser.createWebView() === firstView)
        XCTAssertEqual(browser.currentURL, allowedURL)
        XCTAssertTrue(browser.isEnforcingAllowlist)
        XCTAssertEqual(browser.tabs, tabsBeforeFullscreen)
        XCTAssertEqual(browser.activeTabID, activeTabIDBeforeFullscreen)

        coordinator.toggleBrowserWorkspaceFullscreen()
        XCTAssertFalse(coordinator.isBrowserWorkspaceFullscreen)
        XCTAssertTrue(browser.createWebView() === firstView)
        XCTAssertEqual(browser.currentURL, allowedURL)
        XCTAssertEqual(browser.tabs, tabsBeforeFullscreen)
        XCTAssertEqual(browser.activeTabID, activeTabIDBeforeFullscreen)

        // Enter & exit immersive mode -> URL, instance, and allowlist stay intact
        coordinator.toggleBrowserImmersive()
        XCTAssertTrue(coordinator.isBrowserImmersive)
        XCTAssertTrue(browser.createWebView() === firstView)
        XCTAssertEqual(browser.currentURL, allowedURL)
        XCTAssertTrue(browser.isEnforcingAllowlist)

        // Disallowed URL remains blocked during immersive mode
        browser.navigate(to: try XCTUnwrap(URL(string: "https://youtube.com")))
        XCTAssertNotNil(browser.blockedState)
        browser.returnToStudy()
        XCTAssertNil(browser.blockedState)
        XCTAssertEqual(browser.currentURL, allowedURL)

        coordinator.toggleBrowserImmersive()
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertEqual(browser.currentURL, allowedURL)

        coordinator.navigate(to: .dashboard)
        XCTAssertEqual(browser.currentURL, allowedURL)
        coordinator.navigate(to: .browser)
        XCTAssertEqual(browser.currentURL, allowedURL)
        XCTAssertTrue(browser.createWebView() === firstView)
        XCTAssertTrue(browser.isEnforcingAllowlist)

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

        XCTAssertTrue(ResponsiveGridMetrics.usesCompactBrowserToolbar(forWidth: 536))
        XCTAssertTrue(ResponsiveGridMetrics.usesCompactBrowserToolbar(forWidth: 760))
        XCTAssertFalse(ResponsiveGridMetrics.usesCompactBrowserToolbar(forWidth: 900))
        XCTAssertFalse(ResponsiveGridMetrics.usesCompactBrowserToolbar(forWidth: 1180))
        XCTAssertFalse(ResponsiveGridMetrics.usesCompactBrowserToolbar(forWidth: 1440))
        XCTAssertFalse(ResponsiveGridMetrics.usesCompactBrowserToolbar(forWidth: 1728))
    }

    func testNormalBrowserWorkspaceTargetsSixtyPercentAndAdaptsToNarrowContent() {
        XCTAssertEqual(
            BrowserWorkspaceMetrics.normalWorkspaceSize(for: CGSize(width: 1_200, height: 900)),
            CGSize(width: 720, height: 540)
        )
        XCTAssertEqual(
            BrowserWorkspaceMetrics.normalWorkspaceSize(for: CGSize(width: 800, height: 600)),
            CGSize(width: 680, height: 520)
        )
        XCTAssertEqual(
            BrowserWorkspaceMetrics.normalWorkspaceSize(for: CGSize(width: 520, height: 400)),
            CGSize(width: 520, height: 400)
        )
    }

    func testSectionContentWidthUsesMaximumAndNarrowAvailableWidth() {
        XCTAssertEqual(
            SectionContentMetrics.contentWidth(availableWidth: 1_500, maxContentWidth: 960),
            960
        )
        XCTAssertEqual(
            SectionContentMetrics.contentWidth(availableWidth: 760, maxContentWidth: 960),
            760 - 2 * StudyLockSpacing.pagePadding
        )
        XCTAssertEqual(
            SectionContentMetrics.contentWidth(availableWidth: 400, maxContentWidth: nil),
            400 - 2 * StudyLockSpacing.pagePadding
        )
        XCTAssertEqual(
            SectionContentMetrics.contentWidth(availableWidth: 40, maxContentWidth: 960),
            0
        )
    }

    func testWrappingFlowGeometryHandlesEmptyOversizedAndWrappedRows() {
        let empty = WrappingFlowGeometry.arrange(
            itemSizes: [],
            availableWidth: 320,
            horizontalSpacing: 8,
            verticalSpacing: 8
        )
        XCTAssertEqual(empty.totalSize, .zero)
        XCTAssertTrue(empty.items.isEmpty)

        // Single oversized child must clamp to availableWidth instead of overflowing parent
        let oversized = WrappingFlowGeometry.arrange(
            itemSizes: [CGSize(width: 480, height: 28)],
            availableWidth: 260,
            horizontalSpacing: 8,
            verticalSpacing: 8
        )
        XCTAssertEqual(oversized.totalSize.width, 260)
        XCTAssertEqual(oversized.totalSize.height, 28)
        XCTAssertEqual(oversized.items.first?.origin, .zero)
        XCTAssertEqual(oversized.items.first?.size.width, 260)

        // Multi-row wrap across narrow 240pt container
        let items = [
            CGSize(width: 110, height: 24),
            CGSize(width: 110, height: 30),
            CGSize(width: 90, height: 24)
        ]
        let wrapped = WrappingFlowGeometry.arrange(
            itemSizes: items,
            availableWidth: 240,
            horizontalSpacing: 8,
            verticalSpacing: 10
        )
        XCTAssertEqual(wrapped.items.count, 3)
        XCTAssertEqual(wrapped.items[0].origin, CGPoint(x: 0, y: 0))
        XCTAssertEqual(wrapped.items[1].origin, CGPoint(x: 118, y: 0))
        // Row 1 maxHeight is 30 -> row 2 y = 30 + 10 = 40
        XCTAssertEqual(wrapped.items[2].origin, CGPoint(x: 0, y: 40))
        XCTAssertEqual(wrapped.totalSize, CGSize(width: 228, height: 64))
        for item in wrapped.items {
            XCTAssertLessThanOrEqual(item.origin.x + item.size.width, 240)
        }

        // Unconstrained (nil) proposal lays items on a single row
        let unconstrained = WrappingFlowGeometry.arrange(
            itemSizes: items,
            availableWidth: nil,
            horizontalSpacing: 8,
            verticalSpacing: 10
        )
        XCTAssertEqual(unconstrained.items[2].origin.y, 0)
        XCTAssertEqual(unconstrained.totalSize, CGSize(width: 110 + 8 + 110 + 8 + 90, height: 30))
    }

    @MainActor
    func testNativeFullscreenBrowserImmersiveAndHTMLFullscreenRemainIndependent() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockFullscreenModes-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let coordinator = try makeCoordinator(tempDir: tempDir)
        let webView = coordinator.browserController.createWebView()

        coordinator.selectedSection = .browser
        coordinator.handleSectionSelectionChanged(to: .browser)
        coordinator.setSidebarColumnState(.expanded)

        // Mode B: Native macOS window fullscreen never mutates section, sidebar, or immersive state
        coordinator.setNativeFullscreen(true)
        XCTAssertTrue(coordinator.isNativeFullscreen)
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertEqual(coordinator.selectedSection, .browser)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
        XCTAssertTrue(coordinator.browserController.createWebView() === webView)

        coordinator.toggleBrowserWorkspaceFullscreen()
        XCTAssertTrue(coordinator.isBrowserWorkspaceFullscreen)
        XCTAssertTrue(coordinator.isNativeFullscreen)
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
        coordinator.toggleBrowserWorkspaceFullscreen()
        XCTAssertFalse(coordinator.isBrowserWorkspaceFullscreen)

        // Enter Mode A (Browser Immersive) while inside Native Fullscreen
        coordinator.enterBrowserImmersive()
        XCTAssertTrue(coordinator.isBrowserImmersive)
        XCTAssertTrue(coordinator.isNativeFullscreen)
        XCTAssertEqual(coordinator.sidebarColumnState, .collapsed)

        // Mode C: HTML video fullscreen toggles independently inside Modes A + B
        coordinator.browserController.handleHTMLFullscreenStateChange(.inFullscreen)
        XCTAssertTrue(coordinator.browserController.isHTMLFullscreenActive)
        XCTAssertTrue(coordinator.isBrowserImmersive)
        XCTAssertTrue(coordinator.isNativeFullscreen)

        coordinator.browserController.handleHTMLFullscreenStateChange(.notInFullscreen)
        XCTAssertFalse(coordinator.browserController.isHTMLFullscreenActive)
        XCTAssertTrue(coordinator.isBrowserImmersive)
        XCTAssertTrue(coordinator.isNativeFullscreen)

        // Exit Native Fullscreen preserves Browser Immersive & selectedSection
        coordinator.setNativeFullscreen(false)
        XCTAssertFalse(coordinator.isNativeFullscreen)
        XCTAssertTrue(coordinator.isBrowserImmersive)
        XCTAssertEqual(coordinator.selectedSection, .browser)

        // Exit Browser Immersive restores expanded sidebar while preserving WKWebView instance
        coordinator.exitBrowserImmersive(restoreSidebar: true)
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
        XCTAssertTrue(coordinator.browserController.createWebView() === webView)
    }

    @MainActor
    func testSidebarSelectionAndAutomaticSplitViewVisibilityPreservation() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockSidebarTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let coordinator = try makeCoordinator(tempDir: tempDir)
        coordinator.selectedSection = .environments
        coordinator.handleSectionSelectionChanged(to: .environments)

        // Collapse and re-expand sidebar keeps selectedSection intact
        coordinator.setSidebarColumnState(.collapsed)
        XCTAssertEqual(coordinator.selectedSection, .environments)
        coordinator.setSidebarColumnState(.expanded)
        XCTAssertEqual(coordinator.selectedSection, .environments)

        // Immersive mode ignores SwiftUI `.automatic` split-view resize proposals while collapsed
        coordinator.enterBrowserImmersive()
        XCTAssertEqual(coordinator.selectedSection, .browser)
        XCTAssertEqual(coordinator.sidebarColumnState, .collapsed)
        XCTAssertNil(
            AppCoordinator.resolvedSidebarState(
                for: .automatic,
                isBrowserImmersive: coordinator.isBrowserImmersive,
                currentState: coordinator.sidebarColumnState
            )
        )
        XCTAssertEqual(
            AppCoordinator.resolvedSidebarState(
                for: .all,
                isBrowserImmersive: coordinator.isBrowserImmersive,
                currentState: coordinator.sidebarColumnState
            ),
            .expanded
        )
        XCTAssertEqual(
            AppCoordinator.resolvedSidebarState(
                for: .detailOnly,
                isBrowserImmersive: coordinator.isBrowserImmersive,
                currentState: coordinator.sidebarColumnState
            ),
            .collapsed
        )
    }

    @MainActor
    func testAtomicNavigationAcrossAllDestinationsPreservesSidebarAndPreviewState() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StudyLockNavAll-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let coordinator = try makeCoordinator(tempDir: tempDir)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
        XCTAssertFalse(coordinator.isPreviewAllowlistEnabled)

        for section in AppNavigationSection.allCases {
            if section == .activeSession {
                // Without an active session, navigating to .activeSession selects it directly without mutating sidebar state
                coordinator.navigate(to: section)
                XCTAssertEqual(coordinator.selectedSection, .activeSession)
                XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
                continue
            }

            coordinator.navigate(to: section)
            XCTAssertEqual(coordinator.selectedSection, section)
            XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
            XCTAssertFalse(coordinator.isBrowserImmersive)
        }

        // Entering browser via openStudyBrowser never auto-collapses sidebar and defaults to Open Browser while idle
        coordinator.navigate(to: .dashboard)
        coordinator.openStudyBrowser()
        XCTAssertEqual(coordinator.selectedSection, .browser)
        XCTAssertEqual(coordinator.sidebarColumnState, .expanded)
        XCTAssertFalse(coordinator.isBrowserImmersive)
        XCTAssertFalse(coordinator.browserController.isEnforcingAllowlist)
        XCTAssertNil(coordinator.browserController.currentURL)
    }
}
