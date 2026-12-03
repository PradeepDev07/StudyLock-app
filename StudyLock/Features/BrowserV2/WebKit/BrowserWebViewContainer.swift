import SwiftUI
import WebKit

struct BrowserWebViewContainer: NSViewRepresentable {
    let controller: BrowserController

    func makeCoordinator() -> BrowserWebViewAttachmentCoordinator {
        BrowserWebViewAttachmentCoordinator(controller: controller)
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = controller.createWebView()
        controller.attachWebView(webView)
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        controller.attachWebView(nsView)
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: BrowserWebViewAttachmentCoordinator) {
        coordinator.controller.detachWebView(nsView)
    }
}

@MainActor
final class BrowserWebViewAttachmentCoordinator {
    let controller: BrowserController

    init(controller: BrowserController) {
        self.controller = controller
    }
}
