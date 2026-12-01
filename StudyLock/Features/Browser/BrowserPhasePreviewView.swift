import SwiftUI

struct BrowserPhasePreviewView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            Text("Restricted Browser")
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

            CardContainer {
                EmptyStateView(
                    title: "WKWebView Browser Arrives in Phase 3",
                    message: "StudyLock's built-in browser will enforce domain and subdomain allow-lists, server redirect verification, popup restrictions, and blocked navigation pages strictly within StudyLock.",
                    systemImage: "globe"
                )
            }
        }
    }
}
