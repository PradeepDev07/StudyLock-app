import SwiftUI

struct EmptyStateView: View {
    let title: String
    let message: String
    let systemImage: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: StudyLockSpacing.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(StudyLockTheme.tertiaryText)

            Text(title)
                .font(StudyLockTypography.sectionTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

            Text(message)
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryActionButtonStyle())
                    .padding(.top, StudyLockSpacing.xxs)
            }
        }
        .padding(StudyLockSpacing.xxl)
        .frame(maxWidth: .infinity)
    }
}
