import SwiftUI

struct CardContainer<Content: View>: View {
    private let padding: CGFloat
    private let fillHeight: Bool
    private let elevated: Bool
    private let isHighlighted: Bool
    private let content: Content

    init(
        padding: CGFloat = StudyLockSpacing.lg,
        fillHeight: Bool = false,
        elevated: Bool = false,
        isHighlighted: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.fillHeight = fillHeight
        self.elevated = elevated
        self.isHighlighted = isHighlighted
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .frame(
                maxWidth: .infinity,
                maxHeight: fillHeight ? .infinity : nil,
                alignment: .topLeading
            )
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous)
                    .fill(elevated ? StudyLockTheme.elevatedSurface : StudyLockTheme.cardSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous)
                    .stroke(
                        isHighlighted ? StudyLockTheme.primaryAccent.opacity(0.65) : StudyLockTheme.hairlineBorder,
                        lineWidth: isHighlighted ? 1.5 : 1
                    )
            )
    }
}
