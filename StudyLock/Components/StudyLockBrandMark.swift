import SwiftUI

/// Renders the StudyLock brand icon artwork (`StudyLockLogo`) optionally paired with the StudyLock wordmark.
struct StudyLockBrandMark: View {
    enum Style {
        case iconOnly(size: CGFloat)
        case compactHeader
        case wordmark
    }

    let style: Style

    var body: some View {
        switch style {
        case let .iconOnly(size):
            logoImage(size: size)
                .accessibilityLabel("StudyLock logo")

        case .compactHeader:
            HStack(spacing: StudyLockSpacing.xs) {
                logoImage(size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text("StudyLock")
                        .font(StudyLockTypography.cardTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text("Focused Study")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(StudyLockTheme.accentText)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("StudyLock")

        case .wordmark:
            HStack(spacing: StudyLockSpacing.sm) {
                logoImage(size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("StudyLock")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text("Focused Study & Accountability")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("StudyLock — Focused Study & Accountability")
        }
    }

    private func logoImage(size: CGFloat) -> some View {
        Image("StudyLockLogo")
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
    }
}
