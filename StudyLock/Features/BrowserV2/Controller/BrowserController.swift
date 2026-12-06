import AppKit
import Foundation
import Observation
import os
import WebKit

@MainActor
@Observable
final class BrowserTabController {
    private static let logger = Logger(subsystem: "com.studylock.app", category: "BrowserController")

    private(set) var state = BrowserState()
    private(set) var allowedWebsites: [AllowedWebsiteEntry] = []
    private(set) var browserSettings = BrowserSettings()
    private(set) var isEnforcingAllowlist = false
    private(set) var activeScopeName = "Open Browser"
    private(set) var sessionSnapshot: EnvironmentSnapshot?
    private(set) var webView: WKWebView?

    private let webViewFactory: @MainActor () -> WKWebView
    private var webViewCoordinator: BrowserWebViewCoordinator?
    private var observations: [NSKeyValueObservation] = []
    private var activeNavigationID: ObjectIdentifier?
    private var faviconRequestID = UUID()
    @ObservationIgnored
    private weak var attachedWebView: WKWebView?

    var isWebViewAttached: Bool {
        attachedWebView === webView
    }

    convenience init() {
        self.init(webViewFactory: Self.makeWebView)
    }

    init(webViewFactory: @escaping @MainActor () -> WKWebView) {
        self.webViewFactory = webViewFactory
    }

    var isSessionSnapshotLocked: Bool {
        sessionSnapshot != nil
    }

    var currentURL: URL? { state.currentURL }
    var lastCommittedURL: URL? { state.lastCommittedURL }
    var pendingURL: URL? { state.pendingURL }
    var lastFailedURL: URL? { state.lastFailedURL }
    var pageTitle: String { state.pageTitle }
    var addressBarText: String { state.addressBarText }
    var isLoading: Bool { state.isLoading }
    var estimatedProgress: Double { state.estimatedProgress }
    var canGoBack: Bool { state.canGoBack }
    var canGoForward: Bool { state.canGoForward }
    var blockedState: BrowserError? { state.error?.isBlocked == true ? state.error : nil }
    var navigationErrorMessage: String? { state.error?.isBlocked == false ? state.error?.message : nil }
    var blockedSubframeCount: Int { state.blockedSubframeCount }
    var isHTMLFullscreenActive: Bool { state.isHTMLFullscreenActive }

    func createWebView() -> WKWebView {
        if let webView {
            return webView
        }
        let created = webViewFactory()
        created.allowsBackForwardNavigationGestures = true
        created.configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        created.configuration.preferences.isElementFullscreenEnabled = true
        created.configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        let coordinator = BrowserWebViewCoordinator(controller: self)
        webViewCoordinator = coordinator
        created.navigationDelegate = coordinator
        created.uiDelegate = coordinator
        webView = created
        observe(created)

        if let pendingURL = state.pendingURL {
            startNavigation(to: pendingURL, in: created)
        }
        return created
    }

    func attachWebView(_ candidate: WKWebView) {
        let ownedView = webView ?? createWebView()
        guard candidate === ownedView, let coordinator = webViewCoordinator else {
            Self.logger.error("Rejected attachment of a WebKit view not owned by BrowserController.")
            return
        }
        if candidate.navigationDelegate !== coordinator {
            candidate.navigationDelegate = coordinator
        }
        if candidate.uiDelegate !== coordinator {
            candidate.uiDelegate = coordinator
        }
        attachedWebView = candidate
    }

    func detachWebView(_ candidate: WKWebView) {
        guard candidate === webView else { return }
        attachedWebView = nil
    }

    func navigate(to url: URL) {
        state.error = nil
        state.lastFailedURL = nil
        let decision = validate(url: url, isMainFrame: true)
        switch decision {
        case .allow, .allowInCurrentTab:
            state.pendingURL = url
            state.addressBarText = url.absoluteString
            state.currentURL = url
            state.navigationState = .loading
            state.estimatedProgress = 0
            if let webView {
                startNavigation(to: url, in: webView)
            }
        case let .block(reason, urlString, _):
            state.error = BrowserError(
                kind: .blocked(reason),
                urlString: urlString,
                message: reason.userMessage,
                environmentName: activeScopeName
            )
        }
    }

    func navigateToAddressBarInput() {
        switch BrowserNavigationValidator.parseAddressBarInput(
            state.addressBarText,
            searchProvider: browserSettings.effectiveSearchProvider,
            // Never synthesize a search-engine URL inside a locked session: the query would
            // either load a non-allowed site or leak google.com into the block overlay.
            allowSearch: !isEnforcingAllowlist
        ) {
        case let .loadableURL(url):
            navigate(to: url)
        case let .blocked(reason, rawInput):
            state.error = BrowserError(
                kind: .blocked(reason),
                urlString: rawInput,
                message: reason.userMessage,
                environmentName: activeScopeName
            )
        }
    }

    func setAddressBarText(_ value: String) {
        state.addressBarText = value
    }

    func openHomepage() {
        guard let homepage = browserSettings.validatedHomepageURL else {
            state.error = BrowserError(
                kind: .navigationFailure,
                urlString: browserSettings.homepageURLString ?? "",
                message: "The configured homepage is not a valid HTTP or HTTPS URL.",
                environmentName: nil
            )
            return
        }
        navigate(to: homepage)
    }

    func openAllowedWebsite(_ entry: AllowedWebsiteEntry) {
        let domain = entry.domain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: "https://\(domain)"), url.host != nil else {
            state.error = BrowserError(
                kind: .navigationFailure,
                urlString: domain,
                message: "The configured website address is invalid.",
                environmentName: nil
            )
            return
        }
        navigate(to: url)
    }

    func configureIdle(
        allowedWebsites: [AllowedWebsiteEntry],
        browserSettings: BrowserSettings,
        previewAllowlistEnabled: Bool,
        scopeName: String
    ) {
        guard sessionSnapshot == nil else { return }
        self.allowedWebsites = allowedWebsites
        self.browserSettings = browserSettings
        isEnforcingAllowlist = previewAllowlistEnabled
        activeScopeName = previewAllowlistEnabled ? scopeName : "Open Browser"
        revalidateCurrentPage()
    }

    func applySessionSnapshot(_ snapshot: EnvironmentSnapshot) {
        sessionSnapshot = snapshot
        allowedWebsites = snapshot.allowedWebsites
        browserSettings = snapshot.browserSettings
        isEnforcingAllowlist = snapshot.restrictionPolicy.enforceBrowserAllowlist
        activeScopeName = snapshot.environmentName
        revalidateCurrentPage()
    }

    func endSession() {
        let shouldClearData = sessionSnapshot?.browserSettings.clearWebsiteDataOnSessionEnd ?? false
        sessionSnapshot = nil
        isEnforcingAllowlist = false
        activeScopeName = "Open Browser"
        if shouldClearData {
            resetBrowserState(clearWebsiteData: true)
        } else {
            revalidateCurrentPage()
        }
    }

    func isActiveDomainRule(_ entry: AllowedWebsiteEntry) -> Bool {
        guard let currentURL else { return false }
        return WebsiteAllowlistMatcher.evaluate(url: currentURL, against: [entry]).isAllowed
    }

    func reload() {
        state.error = nil
        if let failedURL = state.lastFailedURL {
            navigate(to: failedURL)
        } else if let webView, webView.url != nil {
            state.pendingURL = webView.url
            if let navigation = webView.reload() {
                activeNavigationID = ObjectIdentifier(navigation)
            }
            state.navigationState = .loading
            state.estimatedProgress = 0
        } else if let currentURL {
            navigate(to: currentURL)
        }
    }

    func goBack() {
        guard let webView, let navigation = webView.goBack() else { return }
        state.error = nil
        activeNavigationID = ObjectIdentifier(navigation)
        state.navigationState = .loading
        state.estimatedProgress = 0
    }

    func goForward() {
        guard let webView, let navigation = webView.goForward() else { return }
        state.error = nil
        activeNavigationID = ObjectIdentifier(navigation)
        state.navigationState = .loading
        state.estimatedProgress = 0
    }

    func stopLoading() {
        webView?.stopLoading()
        state.pendingURL = nil
        state.currentURL = state.lastCommittedURL
        state.addressBarText = state.lastCommittedURL?.absoluteString ?? ""
        state.navigationState = state.lastCommittedURL == nil ? .idle : .loaded
        activeNavigationID = nil
    }

    func restoreSession() {
        guard let committedURL = state.lastCommittedURL else { return }
        state.pendingURL = nil
        switch validate(url: committedURL, isMainFrame: true) {
        case .allow, .allowInCurrentTab:
            navigate(to: committedURL)
        case let .block(reason, urlString, _):
            state.currentURL = nil
            state.navigationState = .idle
            state.error = BrowserError(
                kind: .blocked(reason),
                urlString: urlString,
                message: reason.userMessage,
                environmentName: activeScopeName
            )
        }
    }

    func dispose() {
        faviconRequestID = UUID()
        webView?.stopLoading()
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView = nil
        webViewCoordinator = nil
        attachedWebView = nil
        activeNavigationID = nil
        state.pendingURL = nil
        state.navigationState = state.lastCommittedURL == nil ? .idle : .loaded
    }

    func dismissError() {
        state.error = nil
    }

    func returnToStudy() {
        state.error = nil
        state.lastFailedURL = nil
        state.pendingURL = nil
        activeNavigationID = nil

        if let committedURL = state.lastCommittedURL,
           validate(url: committedURL, isMainFrame: true).isAllowed {
            state.currentURL = committedURL
            state.addressBarText = committedURL.absoluteString
            state.navigationState = .loaded
            return
        }

        if canGoBack, let backURL = webView?.backForwardList.backItem?.url,
           validate(url: backURL, isMainFrame: true).isAllowed {
            goBack()
            return
        }

        guard isEnforcingAllowlist else {
            state.currentURL = nil
            state.addressBarText = ""
            state.navigationState = .idle
            return
        }

        if let homepage = browserSettings.validatedHomepageURL,
           validate(url: homepage, isMainFrame: true).isAllowed {
            navigate(to: homepage)
            return
        }

        if let firstAllowed = allowedWebsites.first {
            openAllowedWebsite(firstAllowed)
            return
        }

        state.currentURL = nil
        state.addressBarText = ""
        state.navigationState = .idle
    }

    func resetBrowserState(clearWebsiteData: Bool) {
        faviconRequestID = UUID()
        webView?.stopLoading()
        activeNavigationID = nil
        state = BrowserState()
        if clearWebsiteData {
            WKWebsiteDataStore.default().removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                modifiedSince: .distantPast
            ) {
                Self.logger.info("Cleared website data after session completion.")
            }
        }
    }

    func evaluateNavigationAction(
        url: URL?,
        isForMainFrame: Bool,
        isNewWindowRequest: Bool
    ) -> BrowserNavigationDecision {
        let decision = validate(
            url: url,
            isMainFrame: isForMainFrame,
            isNewWindowRequest: isNewWindowRequest
        )
        if case let .block(reason, urlString, isMainFrame) = decision {
            if isMainFrame {
                state.error = BrowserError(
                    kind: .blocked(reason),
                    urlString: urlString,
                    message: reason.userMessage,
                    environmentName: activeScopeName
                )
                state.pendingURL = nil
                state.currentURL = state.lastCommittedURL
            } else {
                state.blockedSubframeCount += 1
            }
        } else if isForMainFrame {
            state.error = nil
        }
        return decision
    }

    func handleProvisionalNavigationStarted(_ navigation: WKNavigation?, url: URL?) {
        faviconRequestID = UUID()
        state.faviconData = nil
        if let navigation {
            activeNavigationID = ObjectIdentifier(navigation)
        }
        if let url {
            state.pendingURL = url
            state.addressBarText = url.absoluteString
        }
        state.navigationState = .loading
        state.estimatedProgress = 0
        state.error = nil
        state.lastFailedURL = nil
    }

    func handleNavigationCommitted(_ navigation: WKNavigation?, url: URL?) {
        guard isCurrentNavigation(navigation) else { return }
        if let url {
            state.currentURL = url
            state.lastCommittedURL = url
            state.addressBarText = url.absoluteString
        }
        state.pendingURL = nil
        state.error = nil
        state.lastFailedURL = nil
    }

    func handleNavigationFinished(_ navigation: WKNavigation?, url: URL?) {
        guard isCurrentNavigation(navigation) else { return }
        activeNavigationID = nil
        state.pendingURL = nil
        state.lastFailedURL = nil
        state.navigationState = .loaded
        if let url {
            state.currentURL = url
            state.lastCommittedURL = url
            state.addressBarText = url.absoluteString
        }
        state.estimatedProgress = 1
        state.error = nil
    }

    func loadFavicon(from webView: WKWebView) {
        guard webView === self.webView,
              let url = webView.url,
              validate(url: url, isMainFrame: true).isAllowed else {
            state.faviconData = nil
            return
        }

        let requestID = UUID()
        faviconRequestID = requestID
        webView.evaluateJavaScript(Self.faviconScript) { [weak self, weak webView] result, _ in
            guard let self,
                  let webView,
                  webView === self.webView,
                  self.faviconRequestID == requestID else {
                return
            }
            guard let dataURL = result as? String,
                  let separator = dataURL.firstIndex(of: ","),
                  dataURL.hasPrefix("data:image/"),
                  let data = Data(base64Encoded: String(dataURL[dataURL.index(after: separator)...])),
                  !data.isEmpty,
                  data.count <= 256 * 1024 else {
                self.state.faviconData = nil
                return
            }
            self.state.faviconData = data
        }
    }

    func handleNavigationError(
        _ error: Error,
        navigation: WKNavigation?,
        failingURL: URL?,
        isProvisional: Bool
    ) {
        guard isCurrentNavigation(navigation) else { return }
        let nsError = error as NSError
        if (nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled)
            || (nsError.domain == "WebKitErrorDomain" && nsError.code == 102) {
            state.navigationState = state.lastCommittedURL == nil ? .idle : .loaded
            activeNavigationID = nil
            return
        }

        activeNavigationID = nil
        let failedURL = failingURL
            ?? nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL
            ?? state.pendingURL
            ?? state.currentURL
        state.lastFailedURL = failedURL
        state.pendingURL = nil
        state.navigationState = .failed
        let detail = failedURL?.host.map { "Failed to load \($0): \(error.localizedDescription)" }
            ?? error.localizedDescription
        state.currentURL = state.lastCommittedURL
        state.error = BrowserError(
            kind: .navigationFailure,
            urlString: failedURL?.absoluteString ?? "",
            message: detail,
            environmentName: nil
        )
        Self.logger.error("WebKit navigation failed (\(isProvisional ? "provisional" : "committed", privacy: .public)): \(error.localizedDescription, privacy: .public)")
    }

    func handleHTMLFullscreenStateChange(_ fullscreenState: WKWebView.FullscreenState) {
        switch fullscreenState {
        case .enteringFullscreen, .inFullscreen:
            state.isHTMLFullscreenActive = true
        case .notInFullscreen, .exitingFullscreen:
            state.isHTMLFullscreenActive = false
        @unknown default:
            state.isHTMLFullscreenActive = false
        }
    }

    func validate(
        url: URL?,
        isMainFrame: Bool,
        isNewWindowRequest: Bool = false
    ) -> BrowserNavigationDecision {
        BrowserNavigationValidator.evaluate(
            url: url,
            isForMainFrame: isMainFrame,
            isNewWindowRequest: isNewWindowRequest,
            isEnforcingAllowlist: isEnforcingAllowlist,
            allowedWebsites: allowedWebsites,
            browserSettings: browserSettings
        )
    }

    private func startNavigation(to url: URL, in webView: WKWebView) {
        guard validate(url: url, isMainFrame: true).isAllowed else {
            _ = evaluateNavigationAction(url: url, isForMainFrame: true, isNewWindowRequest: false)
            return
        }
        if let navigation = webView.load(URLRequest(url: url)) {
            activeNavigationID = ObjectIdentifier(navigation)
        }
    }

    /// WKWebView is WebKit - the same engine as Safari - but its stock user agent omits the
    /// Safari/Version tokens. Some sites then serve legacy or degraded pages that feel slow.
    /// Advertising the host Safari version keeps sites on their modern WebKit path.
    /// (WebKit already shares one WebContent process pool across WKWebViews on macOS 12+.)
    static var safariCompatibleUserAgentSuffix: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let safariMajor = version.majorVersion >= 26
            ? version.majorVersion
            : version.majorVersion + 3
        return "Version/\(safariMajor).\(max(0, version.minorVersion)) Safari/605.1.15"
    }

    static func makeWebView() -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore.default()
        configuration.applicationNameForUserAgent = safariCompatibleUserAgentSuffix
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.preferences.isFraudulentWebsiteWarningEnabled = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(
            frame: NSRect(x: 0, y: 0, width: 800, height: 600),
            configuration: configuration
        )
        webView.allowsMagnification = true
        webView.allowsLinkPreview = true
        webView.allowsBackForwardNavigationGestures = true
        webView.underPageBackgroundColor = NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark
                ? NSColor(calibratedRed: 0.063, green: 0.071, blue: 0.082, alpha: 1)
                : NSColor(calibratedRed: 0.945, green: 0.925, blue: 0.886, alpha: 1)
        }
        return webView
    }

    private static let faviconScript = """
    (async () => {
      const candidates = Array.from(
        document.querySelectorAll('link[rel~="icon"], link[rel="shortcut icon"]'),
        link => link.href
      );
      candidates.push(new URL('/favicon.ico', location.href).href);
      for (const candidate of candidates) {
        try {
          const iconURL = new URL(candidate, location.href);
          if (iconURL.protocol !== 'http:' && iconURL.protocol !== 'https:') continue;
          if (iconURL.origin !== location.origin) continue;
          const response = await fetch(iconURL.href, {
            cache: 'force-cache',
            credentials: 'same-origin',
            mode: 'same-origin',
            redirect: 'error'
          });
          if (!response.ok) continue;
          const icon = await response.blob();
          if (!icon.type.startsWith('image/') || icon.size > 262144) continue;
          return await new Promise(resolve => {
            const reader = new FileReader();
            reader.onload = () => resolve(reader.result);
            reader.onerror = () => resolve(null);
            reader.readAsDataURL(icon);
          });
        } catch (_) {}
      }
      return null;
    })()
    """

    private func isCurrentNavigation(_ navigation: WKNavigation?) -> Bool {
        guard let navigation, let activeNavigationID else { return true }
        return ObjectIdentifier(navigation) == activeNavigationID
    }

    private func updateNavigationCapabilities(canGoBack: Bool, canGoForward: Bool) {
        if state.canGoBack != canGoBack {
            state.canGoBack = canGoBack
        }
        if state.canGoForward != canGoForward {
            state.canGoForward = canGoForward
        }
    }

    private func revalidateCurrentPage() {
        guard isEnforcingAllowlist, let currentURL else {
            if !isEnforcingAllowlist, state.error?.isBlocked == true {
                state.error = nil
            }
            return
        }
        if case let .block(reason, urlString, _) = validate(url: currentURL, isMainFrame: true) {
            webView?.stopLoading()
            state.pendingURL = nil
            state.currentURL = state.lastCommittedURL
            state.error = BrowserError(
                kind: .blocked(reason),
                urlString: urlString,
                message: reason.userMessage,
                environmentName: activeScopeName
            )
        }
    }

    private func observe(_ webView: WKWebView) {
        observations.forEach { $0.invalidate() }
        observations = [
            webView.observe(\.estimatedProgress, options: [.initial, .new]) { [weak self] view, _ in
                let rawProgress = view.estimatedProgress
                // Quantize to 1% so WebKit progress callbacks do not invalidate the SwiftUI
                // browser layout on every animation frame while a heavy page is loading.
                let progress = rawProgress >= 0.999 ? 1.0 : (rawProgress * 100).rounded(.down) / 100
                let canGoBack = view.canGoBack
                let canGoForward = view.canGoForward
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.state.estimatedProgress != progress {
                        self.state.estimatedProgress = progress
                    }
                    self.updateNavigationCapabilities(
                        canGoBack: canGoBack,
                        canGoForward: canGoForward
                    )
                }
            },
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] view, _ in
                let canGoBack = view.canGoBack
                let canGoForward = view.canGoForward
                Task { @MainActor [weak self] in
                    self?.updateNavigationCapabilities(
                        canGoBack: canGoBack,
                        canGoForward: canGoForward
                    )
                }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] view, _ in
                let canGoForward = view.canGoForward
                let canGoBack = view.canGoBack
                Task { @MainActor [weak self] in
                    self?.updateNavigationCapabilities(
                        canGoBack: canGoBack,
                        canGoForward: canGoForward
                    )
                }
            },
            webView.observe(\.title, options: [.new]) { [weak self] view, _ in
                let title = view.title ?? ""
                Task { @MainActor [weak self] in
                    guard let self, self.state.pageTitle != title else { return }
                    self.state.pageTitle = title
                }
            },
            webView.observe(\.fullscreenState, options: [.initial, .new]) { [weak self] view, _ in
                let rawFullscreenState = view.fullscreenState.rawValue
                Task { @MainActor [weak self] in
                    guard let fullscreenState = WKWebView.FullscreenState(rawValue: rawFullscreenState) else { return }
                    self?.handleHTMLFullscreenStateChange(fullscreenState)
                }
            }
        ]
    }
}

@MainActor
@Observable
final class BrowserController {
    private let webViewFactory: @MainActor () -> WKWebView
    private var tabControllers: [UUID: BrowserTabController]
    private(set) var tabIDs: [UUID]
    private(set) var activeTabID: UUID
    private(set) var allowedWebsites: [AllowedWebsiteEntry] = []
    private(set) var browserSettings = BrowserSettings()
    private(set) var isEnforcingAllowlist = false
    private(set) var activeScopeName = "Open Browser"
    private(set) var sessionSnapshot: EnvironmentSnapshot?

    private var activeController: BrowserTabController {
        guard let controller = tabControllers[activeTabID] else {
            preconditionFailure("The active browser tab must have a controller.")
        }
        return controller
    }

    var tabs: [BrowserTab] {
        tabIDs.compactMap { id in
            guard let controller = tabControllers[id] else { return nil }
            return BrowserTab(
                id: id,
                title: controller.pageTitle,
                url: controller.currentURL,
                faviconData: controller.state.faviconData,
                isLoading: controller.isLoading,
                canGoBack: controller.canGoBack,
                canGoForward: controller.canGoForward
            )
        }
    }

    var activeTab: BrowserTab {
        tabs.first(where: { $0.id == activeTabID }) ?? BrowserTab(id: activeTabID)
    }

    var state: BrowserState { activeController.state }
    var webView: WKWebView? { activeController.webView }
    var isWebViewAttached: Bool { activeController.isWebViewAttached }
    var isSessionSnapshotLocked: Bool { sessionSnapshot != nil }
    var currentURL: URL? { activeController.currentURL }
    var lastCommittedURL: URL? { activeController.lastCommittedURL }
    var pendingURL: URL? { activeController.pendingURL }
    var lastFailedURL: URL? { activeController.lastFailedURL }
    var pageTitle: String { activeController.pageTitle }
    var addressBarText: String { activeController.addressBarText }
    var isLoading: Bool { activeController.isLoading }
    var estimatedProgress: Double { activeController.estimatedProgress }
    var canGoBack: Bool { activeController.canGoBack }
    var canGoForward: Bool { activeController.canGoForward }
    var blockedState: BrowserError? { activeController.blockedState }
    var navigationErrorMessage: String? { activeController.navigationErrorMessage }
    var blockedSubframeCount: Int { activeController.blockedSubframeCount }
    var isHTMLFullscreenActive: Bool { activeController.isHTMLFullscreenActive }

    convenience init() {
        self.init(webViewFactory: BrowserTabController.makeWebView)
    }

    init(webViewFactory: @escaping @MainActor () -> WKWebView) {
        self.webViewFactory = webViewFactory
        let initialID = UUID()
        tabIDs = [initialID]
        activeTabID = initialID
        tabControllers = [
            initialID: BrowserTabController(webViewFactory: webViewFactory)
        ]
    }

    func newTab() {
        let id = UUID()
        tabControllers[id] = makeTabController()
        tabIDs.append(id)
        activeTabID = id
    }

    func selectTab(_ id: UUID) {
        guard tabControllers[id] != nil else { return }
        activeTabID = id
    }

    func selectAdjacentTab(offset: Int) {
        guard let currentIndex = tabIDs.firstIndex(of: activeTabID), !tabIDs.isEmpty else { return }
        let nextIndex = (currentIndex + offset % tabIDs.count + tabIDs.count) % tabIDs.count
        activeTabID = tabIDs[nextIndex]
    }

    func closeTab(_ id: UUID) {
        guard let closingIndex = tabIDs.firstIndex(of: id),
              let closingController = tabControllers.removeValue(forKey: id) else {
            return
        }

        let wasActive = activeTabID == id
        tabIDs.remove(at: closingIndex)
        closingController.dispose()

        if tabIDs.isEmpty {
            newTab()
        } else if wasActive {
            activeTabID = tabIDs[min(max(closingIndex - 1, 0), tabIDs.count - 1)]
        }
    }

    func closeActiveTab() {
        closeTab(activeTabID)
    }

    func createWebView() -> WKWebView {
        activeController.createWebView()
    }

    /// Returns the lazily created WebKit view for a specific tab. The browser surface
    /// uses this to keep inactive tabs alive while only one is installed in its host.
    func createWebView(forTab id: UUID) -> WKWebView? {
        tabControllers[id]?.createWebView()
    }

    func attachWebView(_ candidate: WKWebView) {
        guard let owner = tabControllers.values.first(where: { $0.webView === candidate }) else {
            Self.logRejectedAttachment()
            return
        }
        owner.attachWebView(candidate)
    }

    func detachWebView(_ candidate: WKWebView) {
        tabControllers.values.first(where: { $0.webView === candidate })?.detachWebView(candidate)
    }

    func navigate(to url: URL) { activeController.navigate(to: url) }
    func navigateToAddressBarInput() { activeController.navigateToAddressBarInput() }
    func setAddressBarText(_ value: String) { activeController.setAddressBarText(value) }
    func openHomepage() { activeController.openHomepage() }
    func openAllowedWebsite(_ entry: AllowedWebsiteEntry) { activeController.openAllowedWebsite(entry) }
    func reload() { activeController.reload() }
    func goBack() { activeController.goBack() }
    func goForward() { activeController.goForward() }
    func stopLoading() { activeController.stopLoading() }
    func restoreSession() { activeController.restoreSession() }
    func dismissError() { activeController.dismissError() }
    func returnToStudy() { activeController.returnToStudy() }
    func resetBrowserState(clearWebsiteData: Bool) {
        tabControllers.values.forEach { $0.resetBrowserState(clearWebsiteData: clearWebsiteData) }
    }
    func isActiveDomainRule(_ entry: AllowedWebsiteEntry) -> Bool {
        activeController.isActiveDomainRule(entry)
    }
    func evaluateNavigationAction(
        url: URL?,
        isForMainFrame: Bool,
        isNewWindowRequest: Bool
    ) -> BrowserNavigationDecision {
        activeController.evaluateNavigationAction(
            url: url,
            isForMainFrame: isForMainFrame,
            isNewWindowRequest: isNewWindowRequest
        )
    }
    func handleProvisionalNavigationStarted(_ navigation: WKNavigation?, url: URL?) {
        activeController.handleProvisionalNavigationStarted(navigation, url: url)
    }
    func handleNavigationCommitted(_ navigation: WKNavigation?, url: URL?) {
        activeController.handleNavigationCommitted(navigation, url: url)
    }
    func handleNavigationFinished(_ navigation: WKNavigation?, url: URL?) {
        activeController.handleNavigationFinished(navigation, url: url)
    }
    func handleNavigationError(
        _ error: Error,
        navigation: WKNavigation?,
        failingURL: URL?,
        isProvisional: Bool
    ) {
        activeController.handleNavigationError(
            error,
            navigation: navigation,
            failingURL: failingURL,
            isProvisional: isProvisional
        )
    }
    func handleHTMLFullscreenStateChange(_ fullscreenState: WKWebView.FullscreenState) {
        activeController.handleHTMLFullscreenStateChange(fullscreenState)
    }
    func validate(
        url: URL?,
        isMainFrame: Bool,
        isNewWindowRequest: Bool = false
    ) -> BrowserNavigationDecision {
        activeController.validate(
            url: url,
            isMainFrame: isMainFrame,
            isNewWindowRequest: isNewWindowRequest
        )
    }

    func configureIdle(
        allowedWebsites: [AllowedWebsiteEntry],
        browserSettings: BrowserSettings,
        previewAllowlistEnabled: Bool,
        scopeName: String
    ) {
        guard sessionSnapshot == nil else { return }
        self.allowedWebsites = allowedWebsites
        self.browserSettings = browserSettings
        isEnforcingAllowlist = previewAllowlistEnabled
        activeScopeName = previewAllowlistEnabled ? scopeName : "Open Browser"
        tabControllers.values.forEach {
            $0.configureIdle(
                allowedWebsites: allowedWebsites,
                browserSettings: browserSettings,
                previewAllowlistEnabled: previewAllowlistEnabled,
                scopeName: scopeName
            )
        }
    }

    func applySessionSnapshot(_ snapshot: EnvironmentSnapshot) {
        sessionSnapshot = snapshot
        allowedWebsites = snapshot.allowedWebsites
        browserSettings = snapshot.browserSettings
        isEnforcingAllowlist = snapshot.restrictionPolicy.enforceBrowserAllowlist
        activeScopeName = snapshot.environmentName
        tabControllers.values.forEach { $0.applySessionSnapshot(snapshot) }
    }

    func endSession() {
        tabControllers.values.forEach { $0.endSession() }
        sessionSnapshot = nil
        isEnforcingAllowlist = false
        activeScopeName = "Open Browser"
    }

    func dispose() {
        tabControllers.values.forEach { $0.dispose() }
    }

    private func makeTabController() -> BrowserTabController {
        let controller = BrowserTabController(webViewFactory: webViewFactory)
        if let sessionSnapshot {
            controller.applySessionSnapshot(sessionSnapshot)
        } else {
            controller.configureIdle(
                allowedWebsites: allowedWebsites,
                browserSettings: browserSettings,
                previewAllowlistEnabled: isEnforcingAllowlist,
                scopeName: activeScopeName
            )
        }
        return controller
    }

    private static func logRejectedAttachment() {
        Logger(subsystem: "com.studylock.app", category: "BrowserController")
            .error("Rejected attachment of a WebKit view not owned by BrowserController.")
    }
}
