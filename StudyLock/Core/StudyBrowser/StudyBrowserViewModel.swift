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
    private(set) var pendingURL: URL?
    private(set) var lastCommittedURL: URL?
    private(set) var lastFailedURL: URL?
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
    private var activeMainNavigationID: ObjectIdentifier?
    private var lastRedirectBlockSourceURL: URL?
    private var queuedNavigationURL: URL?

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
        let isNewWebView = self.webView !== webView
        if isNewWebView {
            self.webView = webView
            observe(webView: webView)
        }
        webView.configuration.preferences.isElementFullscreenEnabled = true
        webView.navigationDelegate = delegateBridge
        webView.uiDelegate = delegateBridge

        guard isNewWebView, let queuedNavigationURL else { return }
        self.queuedNavigationURL = nil

        let decision = StudyBrowserNavigationPolicy.evaluate(
            url: queuedNavigationURL,
            isForMainFrame: true,
            isEnforcingAllowlist: isEnforcingAllowlist,
            allowedWebsites: allowedWebsites,
            browserSettings: browserSettings
        )
        lastEvaluatedDecision = decision
        switch decision {
        case .allow, .allowInCurrentTab:
            startNavigation(to: queuedNavigationURL, in: webView)
        case let .block(reason, blockedString, _):
            clearPendingNavigation()
            currentURL = lastCommittedURL
            blockedState = BlockedNavigationState(
                blockedURLString: blockedString,
                reason: reason,
                environmentName: activeScopeName,
                timestamp: Date()
            )
        }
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

        if isEnforcingAllowlist, let activeURL = currentURL ?? lastCommittedURL {
            let decision = StudyBrowserNavigationPolicy.evaluate(
                url: activeURL,
                isForMainFrame: true,
                isEnforcingAllowlist: true,
                allowedWebsites: allowedWebsites,
                browserSettings: browserSettings
            )
            if case let .block(reason, blockedString, _) = decision {
                webView?.stopLoading()
                self.currentURL = nil
                clearPendingNavigation()
                blockedState = BlockedNavigationState(
                    blockedURLString: blockedString,
                    reason: reason,
                    environmentName: scopeName,
                    timestamp: Date()
                )
            }
        } else if !isEnforcingAllowlist {
            lastRedirectBlockSourceURL = nil
            if let blockedState {
                switch blockedState.reason {
                case .hostNotAllowlisted, .emptyAllowlist:
                    self.blockedState = nil
                case .unsupportedScheme, .ipAddressBlocked, .invalidURL:
                    break
                }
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

    func openHomepageOrFirstAllowedSite(onlyIfHomepageConfigured: Bool = false) {
        if let homepage = browserSettings.validatedHomepageURL,
           !urlsMatch(homepage, lastRedirectBlockSourceURL) {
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
        guard !onlyIfHomepageConfigured else { return }
        if let first = allowedWebsites.first {
            openAllowedWebsite(first)
        } else {
            returnToStudy()
        }
    }

    func load(url: URL) {
        navigationErrorMessage = nil
        lastFailedURL = nil
        if !urlsMatch(url, lastRedirectBlockSourceURL) {
            lastRedirectBlockSourceURL = nil
        }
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
            pendingURL = url
            addressBarText = url.absoluteString
            currentURL = url
            if let webView {
                queuedNavigationURL = nil
                startNavigation(to: url, in: webView)
            } else {
                queuedNavigationURL = url
            }

        case let .block(reason, blockedString, _):
            clearPendingNavigation()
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
        lastFailedURL = nil
        clearPendingNavigation()
        if let navigation = webView?.goBack() {
            activeMainNavigationID = ObjectIdentifier(navigation)
        }
    }

    func goForward() {
        blockedState = nil
        navigationErrorMessage = nil
        lastFailedURL = nil
        clearPendingNavigation()
        if let navigation = webView?.goForward() {
            activeMainNavigationID = ObjectIdentifier(navigation)
        }
    }

    func reload() {
        navigationErrorMessage = nil
        if let retryURL = lastFailedURL {
            load(url: retryURL)
            return
        }
        if blockedState != nil, let currentURL {
            load(url: currentURL)
            return
        }
        if let webView, let activeURL = webView.url {
            pendingURL = activeURL
            if let navigation = webView.reload() {
                activeMainNavigationID = ObjectIdentifier(navigation)
            }
            return
        }
        if let fallbackURL = pendingURL ?? currentURL {
            load(url: fallbackURL)
        }
    }

    func dismissNavigationError() {
        navigationErrorMessage = nil
    }

    func stopLoading() {
        webView?.stopLoading()
        clearPendingNavigation()
        isLoading = false
        activeMainNavigationID = nil
    }

    func returnToStudy() {
        navigationErrorMessage = nil
        lastFailedURL = nil
        clearPendingNavigation()
        activeMainNavigationID = nil

        // 1. If a safe, non-looping page is already committed, return cleanly to it without reloading.
        let committedCandidate = lastCommittedURL ?? currentURL
        if let committedCandidate,
           !urlsMatch(committedCandidate, lastRedirectBlockSourceURL),
           StudyBrowserNavigationPolicy.evaluate(
               url: committedCandidate,
               isForMainFrame: true,
               isEnforcingAllowlist: isEnforcingAllowlist,
               allowedWebsites: allowedWebsites,
               browserSettings: browserSettings
           ).isAllowed {
            blockedState = nil
            currentURL = committedCandidate
            addressBarText = committedCandidate.absoluteString
            return
        }

        // 2. Try navigating back only if the previous history item passes active policy and won't loop.
        if canGoBack,
           let backURL = webView?.backForwardList.backItem?.url,
           !urlsMatch(backURL, lastRedirectBlockSourceURL),
           StudyBrowserNavigationPolicy.evaluate(
               url: backURL,
               isForMainFrame: true,
               isEnforcingAllowlist: isEnforcingAllowlist,
               allowedWebsites: allowedWebsites,
               browserSettings: browserSettings
           ).isAllowed {
            blockedState = nil
            goBack()
            return
        }

        // 3. In Idle Open Browser mode (no allowlist enforced), recover cleanly to neutral browser state.
        if !isEnforcingAllowlist {
            blockedState = nil
            currentURL = nil
            addressBarText = ""
            return
        }

        // 4. Load configured homepage only when permitted and not the redirect source that caused the block.
        if let homepage = browserSettings.validatedHomepageURL,
           !urlsMatch(homepage, lastRedirectBlockSourceURL),
           !urlsMatch(homepage, URL(string: blockedState?.blockedURLString ?? "")),
           StudyBrowserNavigationPolicy.evaluate(
               url: homepage,
               isForMainFrame: true,
               isEnforcingAllowlist: isEnforcingAllowlist,
               allowedWebsites: allowedWebsites,
               browserSettings: browserSettings
           ).isAllowed {
            blockedState = nil
            load(url: homepage)
            return
        }

        // 5. Try the first safe allowed website that differs from any failed redirect source.
        for rule in allowedWebsites {
            let domain = rule.domain.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !domain.isEmpty,
                  let siteURL = URL(string: "https://\(domain)"),
                  !urlsMatch(siteURL, lastRedirectBlockSourceURL),
                  StudyBrowserNavigationPolicy.evaluate(
                      url: siteURL,
                      isForMainFrame: true,
                      isEnforcingAllowlist: isEnforcingAllowlist,
                      allowedWebsites: allowedWebsites,
                      browserSettings: browserSettings
                  ).isAllowed else {
                continue
            }
            blockedState = nil
            load(url: siteURL)
            return
        }

        // 6. No safe destination exists (e.g., empty allowlist or disallowed homepage): reset to neutral empty study state.
        blockedState = nil
        currentURL = nil
        addressBarText = ""
    }

    func resetBrowserState(clearWebsiteData: Bool) {
        webView?.stopLoading()
        activeMainNavigationID = nil
        clearPendingNavigation()
        lastCommittedURL = nil
        lastFailedURL = nil
        lastRedirectBlockSourceURL = nil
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
                if let pendingURL, !urlsMatch(pendingURL, URL(string: blockedString)) {
                    lastRedirectBlockSourceURL = pendingURL
                    self.clearPendingNavigation()
                    currentURL = lastCommittedURL
                }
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

    func handleProvisionalNavigationStarted(navigation: WKNavigation?, url: URL?) {
        if let navigation {
            activeMainNavigationID = ObjectIdentifier(navigation)
        }
        if let url {
            pendingURL = url
            if blockedState == nil {
                addressBarText = url.absoluteString
            }
        }
        isLoading = true
        navigationErrorMessage = nil
        lastFailedURL = nil
    }

    func handleNavigationCommitted(navigation: WKNavigation?, url: URL?) {
        if let navigation, let activeMainNavigationID, ObjectIdentifier(navigation) != activeMainNavigationID {
            self.activeMainNavigationID = ObjectIdentifier(navigation)
        }
        if let url {
            currentURL = url
            lastCommittedURL = url
            addressBarText = url.absoluteString
        } else if let currentURL {
            lastCommittedURL = currentURL
        }
        clearPendingNavigation()
        lastFailedURL = nil
        lastRedirectBlockSourceURL = nil
        blockedState = nil
        navigationErrorMessage = nil
    }

    func handleNavigationFinished(navigation: WKNavigation? = nil, url: URL?) {
        if let navigation, let activeMainNavigationID, ObjectIdentifier(navigation) != activeMainNavigationID {
            return
        }
        activeMainNavigationID = nil
        clearPendingNavigation()
        lastFailedURL = nil
        lastRedirectBlockSourceURL = nil
        isLoading = false
        if let url {
            currentURL = url
            lastCommittedURL = url
            addressBarText = url.absoluteString
        } else if let currentURL {
            lastCommittedURL = currentURL
        }
        navigationErrorMessage = nil
    }

    func handleNavigationError(
        _ error: Error,
        navigation: WKNavigation? = nil,
        failingURL: URL? = nil,
        isProvisional: Bool = true
    ) {
        if let navigation, let activeMainNavigationID, ObjectIdentifier(navigation) != activeMainNavigationID {
            return
        }

        let nsError = error as NSError
        // WebKit fires NSURLErrorCancelled (-999) when our policy delegate cancels a blocked request or another load supersedes.
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            if let navigation, activeMainNavigationID == ObjectIdentifier(navigation) {
                activeMainNavigationID = nil
                isLoading = false
            }
            return
        }
        // WebKitErrorFrameLoadInterruptedByPolicyChange (102) also fires on policy cancellation / download / redirect.
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 {
            if let navigation, activeMainNavigationID == ObjectIdentifier(navigation) {
                activeMainNavigationID = nil
                isLoading = false
            }
            return
        }

        activeMainNavigationID = nil
        isLoading = false
        let resolvedFailedURL = failingURL
            ?? (nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL)
            ?? pendingURL
            ?? currentURL
        lastFailedURL = resolvedFailedURL
        clearPendingNavigation()

        Self.logger.error("WKWebView navigation error (\(isProvisional ? "provisional" : "committed", privacy: .public)): \(error.localizedDescription, privacy: .public)")
        if let host = resolvedFailedURL?.host, !error.localizedDescription.localizedCaseInsensitiveContains(host) {
            navigationErrorMessage = "Failed to load \(host): \(error.localizedDescription)"
        } else {
            navigationErrorMessage = error.localizedDescription
        }
    }

    private func urlsMatch(_ lhs: URL?, _ rhs: URL?) -> Bool {
        guard let lhs, let rhs else { return false }
        if lhs.standardized == rhs.standardized {
            return true
        }
        guard let lScheme = lhs.scheme?.lowercased(),
              let rScheme = rhs.scheme?.lowercased(),
              lScheme == rScheme else {
            return false
        }
        let lHost = lhs.host?.lowercased() ?? ""
        let rHost = rhs.host?.lowercased() ?? ""
        let lPath = lhs.path == "/" ? "" : lhs.path
        let rPath = rhs.path == "/" ? "" : rhs.path
        return lHost == rHost && lPath == rPath && lhs.query == rhs.query && lhs.port == rhs.port
    }

    private func clearPendingNavigation() {
        pendingURL = nil
        queuedNavigationURL = nil
    }

    private func startNavigation(to url: URL, in webView: WKWebView) {
        if let navigation = webView.load(URLRequest(url: url)) {
            activeMainNavigationID = ObjectIdentifier(navigation)
        }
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
        if !navigationResponse.isForMainFrame && navigationResponse.response.url == nil {
            decisionHandler(.allow)
            return
        }
        let decision = owner.evaluateNavigationAction(
            url: navigationResponse.response.url,
            isForMainFrame: navigationResponse.isForMainFrame,
            isNewWindowRequest: false
        )
        decisionHandler(decision.isAllowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        owner?.handleProvisionalNavigationStarted(navigation: navigation, url: webView.url)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        owner?.handleNavigationCommitted(navigation: navigation, url: webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        owner?.handleNavigationFinished(navigation: navigation, url: webView.url)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        owner?.handleNavigationError(error, navigation: navigation, failingURL: webView.url, isProvisional: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        owner?.handleNavigationError(error, navigation: navigation, failingURL: webView.url, isProvisional: true)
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
