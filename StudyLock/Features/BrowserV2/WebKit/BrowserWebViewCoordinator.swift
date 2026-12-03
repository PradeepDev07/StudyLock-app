import Foundation
import WebKit

@MainActor
final class BrowserWebViewCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    private weak var controller: BrowserTabController?

    init(controller: BrowserTabController) {
        self.controller = controller
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard let controller else {
            decisionHandler(.cancel)
            return
        }
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        let isNewWindow = navigationAction.targetFrame == nil
        switch controller.evaluateNavigationAction(
            url: navigationAction.request.url,
            isForMainFrame: isMainFrame,
            isNewWindowRequest: isNewWindow
        ) {
        case .allow:
            decisionHandler(.allow)
        case let .allowInCurrentTab(url):
            decisionHandler(.cancel)
            controller.navigate(to: url)
        case .block:
            decisionHandler(.cancel)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
    ) {
        guard let controller else {
            decisionHandler(.cancel)
            return
        }
        let decision = controller.evaluateNavigationAction(
            url: navigationResponse.response.url,
            isForMainFrame: navigationResponse.isForMainFrame,
            isNewWindowRequest: false
        )
        decisionHandler(decision.isAllowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        controller?.handleProvisionalNavigationStarted(navigation, url: webView.url)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        controller?.handleNavigationCommitted(navigation, url: webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        controller?.handleNavigationFinished(navigation, url: webView.url)
        controller?.loadFavicon(from: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        controller?.handleNavigationError(error, navigation: navigation, failingURL: webView.url, isProvisional: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        controller?.handleNavigationError(error, navigation: navigation, failingURL: webView.url, isProvisional: true)
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let controller else { return nil }
        let decision = controller.evaluateNavigationAction(
            url: navigationAction.request.url,
            isForMainFrame: true,
            isNewWindowRequest: true
        )
        if case let .allowInCurrentTab(url) = decision {
            controller.navigate(to: url)
        }
        return nil
    }
}
