import SwiftUI

struct OnboardingView: View {
    let onComplete: () -> Void

    private let features: [OnboardingFeature] = [
        OnboardingFeature(
            number: "01",
            icon: "square.stack.3d.up",
            title: "A space with a spine",
            detail: "Allowed apps, allowlisted sites, and a restriction policy become an immutable snapshot the moment a session begins."
        ),
        OnboardingFeature(
            number: "02",
            icon: "globe",
            title: "A browser that says no",
            detail: "Study Browser only opens permitted educational domains — and blocks redirects, popups, and subframes that try to slip the leash."
        ),
        OnboardingFeature(
            number: "03",
            icon: "shield.lefthalf.filled",
            title: "An honest lock",
            detail: "Native App Guard, a foreground kiosk, recovery snapshots, and force-quit protection that reports exactly what macOS actually enforces."
        )
    ]

    var body: some View {
        ZStack {
            StudyLockTheme.canvasBackground
                .ignoresSafeArea()

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .stretch, spacing: 0) {
                    heroPanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    featurePanel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(minWidth: 900)

                ScrollView {
                    VStack(spacing: 0) {
                        heroPanel
                            .frame(minHeight: 420)
                        featurePanel
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var heroPanel: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [
                    Color(red: 0.065, green: 0.072, blue: 0.082),
                    StudyLockTheme.sidebarBackground
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(StudyLockTheme.primaryAccent.opacity(0.28))
                .frame(width: 420, height: 420)
                .blur(radius: 110)
                .offset(x: 190, y: -190)

            Circle()
                .fill(StudyLockTheme.activeEmerald.opacity(0.10))
                .frame(width: 300, height: 300)
                .blur(radius: 90)
                .offset(x: -170, y: 330)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image("StudyLockLogo")
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 34, height: 34)
                    Text("StudyLock")
                        .font(.system(size: 18, weight: .semibold, design: .serif))
                        .foregroundStyle(StudyLockTheme.sidebarText)
                }

                Spacer(minLength: 44)

                Text("FOCUS, WITH A SHARPER EDGE")
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(1.7)
                    .foregroundStyle(StudyLockTheme.primaryAccent)
                    .padding(.bottom, 14)

                Text("Make distraction\nthe hard option.")
                    .font(.system(size: 44, weight: .semibold, design: .serif))
                    .foregroundStyle(StudyLockTheme.sidebarText)
                    .lineSpacing(-2)
                    .fixedSize(horizontal: false, vertical: true)

                Text("A native macOS study room for the work that deserves your whole attention. Set the boundary once; StudyLock holds it while you go deep.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 380, alignment: .leading)
                    .padding(.top, 18)

                WrappingFlowLayout(horizontalSpacing: 16, verticalSpacing: 8) {
                    trustNote(icon: "lock.fill", text: "Force-quit resistant")
                    trustNote(icon: "globe", text: "Allowlist only")
                    trustNote(icon: "internaldrive", text: "Local data")
                }
                .padding(.top, 24)

                Spacer(minLength: 32)

                Button(action: onComplete) {
                    HStack(spacing: 8) {
                        Text("Enter your focus room")
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .keyboardShortcut(.defaultAction)

                Text("Every rule can be changed later in Settings.")
                    .font(.system(size: 9.5))
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText.opacity(0.8))
                    .padding(.top, 10)
            }
            .padding(40)
        }
    }

    private var featurePanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("WELCOME")
                    .font(StudyLockTypography.eyebrow)
                    .tracking(1.7)
                    .foregroundStyle(StudyLockTheme.accentText)

                Text("Three things do\nthe heavy lifting.")
                    .font(.system(size: 30, weight: .semibold, design: .serif))
                    .foregroundStyle(StudyLockTheme.primaryText)
                    .lineSpacing(-2)
                    .padding(.top, 8)

                Text("No dashboards for the sake of dashboards. Just the machinery that keeps you in one place.")
                    .font(StudyLockTypography.body)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)

                VStack(spacing: 0) {
                    ForEach(features) { feature in
                        featureRow(feature)
                    }
                }
                .padding(.top, 22)

                HStack(spacing: 8) {
                    Image(systemName: "apple.logo")
                    Text("Native macOS 15+ · Apple silicon · no account required")
                }
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(StudyLockTheme.tertiaryText)
                .padding(.top, 22)
            }
            .padding(40)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func featureRow(_ feature: OnboardingFeature) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 8) {
                Text(feature.number)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(StudyLockTheme.accentText)
                Image(systemName: feature.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StudyLockTheme.primaryAccent)
                    .frame(width: 34, height: 34)
                    .background(
                        StudyLockTheme.accentSelection,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(feature.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StudyLockTheme.primaryText)
                Text(feature.detail)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 3)

            Spacer(minLength: 0)
        }
        .padding(.vertical, 17)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(StudyLockTheme.hairlineBorder)
                .frame(height: 1)
        }
    }

    private func trustNote(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(StudyLockTheme.primaryAccent)
            Text(text)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
        }
    }
}

private struct OnboardingFeature: Identifiable {
    let number: String
    let icon: String
    let title: String
    let detail: String

    var id: String { number }
}
