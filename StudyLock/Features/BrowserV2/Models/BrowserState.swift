import Foundation

enum BrowserNavigationState: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case failed
}

struct BrowserError: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case blocked(WebsiteBlockReason)
        case navigationFailure
    }

    let kind: Kind
    let urlString: String
    let message: String
    let environmentName: String?

    var isBlocked: Bool {
        if case .blocked = kind { true } else { false }
    }
}

struct BrowserState: Equatable {
    var addressBarText = ""
    var currentURL: URL?
    var lastCommittedURL: URL?
    var pendingURL: URL?
    var lastFailedURL: URL?
    var faviconData: Data?
    var pageTitle = ""
    var navigationState: BrowserNavigationState = .idle
    var estimatedProgress = 0.0
    var canGoBack = false
    var canGoForward = false
    var blockedSubframeCount = 0
    var isHTMLFullscreenActive = false
    var error: BrowserError?

    var isLoading: Bool {
        navigationState == .loading
    }
}

struct BrowserTab: Equatable, Identifiable {
    let id: UUID
    var title = ""
    var url: URL?
    var faviconData: Data?
    var isLoading = false
    var canGoBack = false
    var canGoForward = false

    init(id: UUID = UUID()) {
        self.id = id
    }

    init(
        id: UUID,
        title: String,
        url: URL?,
        faviconData: Data? = nil,
        isLoading: Bool,
        canGoBack: Bool,
        canGoForward: Bool
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.faviconData = faviconData
        self.isLoading = isLoading
        self.canGoBack = canGoBack
        self.canGoForward = canGoForward
    }

    var displayTitle: String {
        if !title.isEmpty { return title }
        if let host = url?.host { return host }
        return "New Tab"
    }
}
