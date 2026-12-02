import SwiftUI

struct OnboardingView: View {
    let onComplete: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: StudyLockSpacing.xl) {
                Spacer(minLength: StudyLockSpacing.xl)

                VStack(spacing: StudyLockSpacing.md) {
                    StudyLockBrandMark(style: .wordmark)
                        .padding(StudyLockSpacing.md)
                        .background(
                            RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous)
                                .fill(StudyLockTheme.cardSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: StudyLockSpacing.cardRadius, style: .continuous)
                                .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
                        )

                    Text("Welcome to StudyLock")
                        .font(StudyLockTypography.pageTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)

                    Text("Personal macOS study environment, controlled browser, and restriction engine built natively for Apple Silicon.")
                        .font(StudyLockTypography.body)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }

                VStack(spacing: StudyLockSpacing.md) {
                    featureCard(
                        icon: "square.stack.3d.up",
                        title: "Study Environments & Snapshots",
                        description: "Configure allowed applications, normalized website allowlists, and restriction policies captured as immutable snapshots when sessions start."
                    )
                    featureCard(
                        icon: "globe",
                        title: "Controlled WKWebView Study Browser",
                        description: "Browse permitted educational websites inside StudyLock with redirect, scheme, subframe, and popup enforcement."
                    )
                    featureCard(
                        icon: "shield.lefthalf.filled",
                        title: "Truthful macOS Restriction Engine",
                        description: "Uses supported unsandboxed NSWorkspace App Guard, foreground kiosk presentation, and crash recovery while clearly reporting macOS API limits."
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
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
