import SwiftUI

struct OnboardingView: View {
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

                    Text("Personal macOS study focus and accountability built natively for Apple Silicon (Phase 2 Session Engine).")
                        .font(StudyLockTypography.body)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }

                VStack(spacing: StudyLockSpacing.md) {
                    featureCard(
                        icon: "slider.horizontal.3",
                        title: "Session Configuration & Presets (Available Now)",
                        description: "Configure duration, study goals, allowed apps, and website allow-lists, and save custom presets locally."
                    )
                    featureCard(
                        icon: "timer",
                        title: "Session Locking & Recovery (Available Now)",
                        description: "Timestamp-accurate countdown execution, sleep/wake recalculation, crash/restart recovery, and session history tracking."
                    )
                    featureCard(
                        icon: "globe",
                        title: "Restricted Browser & App Guard (Phases 3–5)",
                        description: "Built-in WKWebView domain allow-listing, Guardian exit protection, and App Guard arrive in Phases 3–5."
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
