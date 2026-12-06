import SwiftUI

struct EmptyStateView: View {
    let title: String
    let message: String
    let systemImage: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: StudyLockSpacing.md) {
            ZStack {
                Circle()
                    .fill(StudyLockTheme.accentSelection.opacity(0.65))
                    .frame(width: 58, height: 58)
                Circle()
                    .stroke(StudyLockTheme.primaryAccent.opacity(0.16), lineWidth: 1)
                    .frame(width: 70, height: 70)
                Image(systemName: systemImage)
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(StudyLockTheme.accentText)
            }
            .padding(.bottom, 2)

            Text(title)
                .font(.system(size: 20, weight: .semibold, design: .serif))
                .foregroundStyle(StudyLockTheme.primaryText)
                .multilineTextAlignment(.center)

            Text(message)
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .frame(maxWidth: 400)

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
