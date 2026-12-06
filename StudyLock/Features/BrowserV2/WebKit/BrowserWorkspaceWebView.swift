import AppKit
import SwiftUI
import WebKit

/// A stable WebKit surface for the browser workspace.
///
/// SwiftUI used to rebuild `BrowserWebViewContainer` with `.id(activeTabID)` on every
/// tab switch, which tore the `WKWebView` out of its window and made switching flash.
/// This host keeps one AppKit view alive and simply swaps the active tab's web view
/// in and out, so Safari WebKit state, scroll position, and media keep running.
struct BrowserWorkspaceWebView: NSViewRepresentable {
    let controller: BrowserController
    let tabID: UUID

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeNSView(context: Context) -> BrowserSurfaceHostView {
        let host = BrowserSurfaceHostView()
        context.coordinator.sync(host: host, tabID: tabID)
        return host
    }

    func updateNSView(_ host: BrowserSurfaceHostView, context: Context) {
        context.coordinator.sync(host: host, tabID: tabID)
    }

    static func dismantleNSView(_ host: BrowserSurfaceHostView, coordinator: Coordinator) {
        coordinator.dismantle(host: host)
    }

    @MainActor
    final class Coordinator {
        private let controller: BrowserController

        init(controller: BrowserController) {
            self.controller = controller
        }

        func sync(host: BrowserSurfaceHostView, tabID: UUID) {
            guard let webView = controller.createWebView(forTab: tabID) else { return }
            if host.installedWebView !== webView {
                if let previous = host.installedWebView {
                    controller.detachWebView(previous)
                }
                host.install(webView)
            }
            controller.attachWebView(webView)
        }

        func dismantle(host: BrowserSurfaceHostView) {
            if let webView = host.installedWebView {
                controller.detachWebView(webView)
            }
            host.uninstall()
        }
    }
}

/// The AppKit container that owns the visible position of the active web view.
@MainActor
final class BrowserSurfaceHostView: NSView {
    private(set) weak var installedWebView: WKWebView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func install(_ webView: WKWebView) {
        guard installedWebView !== webView else { return }
        installedWebView?.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.topAnchor.constraint(equalTo: topAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        installedWebView = webView
    }

    func uninstall() {
        installedWebView?.removeFromSuperview()
        installedWebView = nil
    }
}
