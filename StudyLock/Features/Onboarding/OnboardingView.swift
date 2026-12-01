import SwiftUI

struct OnboardingView: View {
    let preferences: AppPreferences
    let onComplete: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: StudyLockSpacing.xl) {
                Spacer(minLength: StudyLockSpacing.xl)

                VStack(spacing: StudyLockSpacing.sm) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 44, weight: .medium))
                        .foregroundStyle(StudyLockTheme.primaryAccent)
                        .padding(StudyLockSpacing.md)
                        .background(
                            Circle()
                                .fill(StudyLockTheme.primaryAccent.opacity(0.10))
                        )

                    Text("Welcome to StudyLock")
                        .font(StudyLockTypography.pageTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)

                    Text("Personal macOS study focus and accountability built natively for Apple Silicon.")
                        .font(StudyLockTypography.body)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }

                VStack(spacing: StudyLockSpacing.md) {
                    featureCard(
                        icon: "timer",
                        title: "Reliable Session Locking",
                        description: "Configure duration, allowed apps, and allowed study domains before starting. Configuration locks once active."
                    )
                    featureCard(
                        icon: "globe",
                        title: "Built-in Restricted Browser",
                        description: "Study websites open inside StudyLock's WebKit allow-list browser, validating navigations, redirects, and popups."
                    )
                    featureCard(
                        icon: "shield.lefthalf.filled",
                        title: "Layered macOS Enforcement",
                        description: "Uses unsandboxed App Guard and Guardian exit controls. For strict OS-level separation, pair with a Standard macOS study account."
                    )
                }
                .frame(maxWidth: 620)

                Button("Continue to Dashboard", action: onComplete)
                    .buttonStyle(PrimaryActionButtonStyle())

                Spacer(minLength: StudyLockSpacing.xl)
            }
            .padding(StudyLockSpacing.xxl)
            .frame(maxWidth: .infinity)
        }
        .background(StudyLockTheme.canvasBackground)
    }

    private func featureCard(icon: String, title: String, description: String) -> some View {
        CardContainer(padding: StudyLockSpacing.md) {
            HStack(alignment: .top, spacing: StudyLockSpacing.md) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(StudyLockTheme.primaryAccent)
                    .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                    Text(title)
                        .font(StudyLockTypography.cardTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)

                    Text(description)
                        .font(StudyLockTypography.body)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
            }
        }
    }
}
