import SwiftUI

struct CardContainer<Content: View>: View {
    private let padding: CGFloat
    private let content: Content

    init(padding: CGFloat = StudyLockSpacing.lg, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous)
                    .fill(StudyLockTheme.cardSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous)
                    .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
            )
    }
}
