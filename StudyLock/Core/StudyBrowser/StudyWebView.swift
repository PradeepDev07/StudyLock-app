import SwiftUI
import WebKit

struct StudyWebView: NSViewRepresentable {
    let viewModel: StudyBrowserViewModel

    func makeNSView(context: Context) -> WKWebView {
        viewModel.resolveOrCreateWebView()
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        viewModel.attach(webView: nsView)
    }
}
