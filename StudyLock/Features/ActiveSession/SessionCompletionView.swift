import SwiftUI

struct SessionCompletionView: View {
    @Bindable var coordinator: AppCoordinator
    let session: StudySessionRecord

    private var reasonTone: BadgeTone {
        switch session.endReason {
        case .completedNormally, .recoveredExpired:
            .success
        case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledBeforeStart, .cancelledByUser, .none:
            .warning
        }
    }

    private var endedEarlyOrCancelled: Bool {
        switch session.endReason {
        case .endedEarlyInDevelopment, .cancelledByUser, .cancelledBeforeStart:
            true
        case .completedNormally, .recoveredExpired, .guardianUnlocked, .none:
            false
        }
    }

    private var startText: String {
        (session.startedAt ?? session.createdAt).formatted(date: .abbreviated, time: .shortened)
    }

    private var endText: String {
        (session.endedAt ?? Date()).formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xl) {
            CardContainer(padding: StudyLockSpacing.xxl) {
                VStack(spacing: StudyLockSpacing.md) {
                    Image(systemName: endedEarlyOrCancelled ? "flag.slash.circle.fill" : "checkmark.seal.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(endedEarlyOrCancelled ? StudyLockTheme.warningAmber : StudyLockTheme.activeEmerald)

                    StatusBadge(
                        title: session.endReason?.displayTitle ?? "Completed",
                        systemImage: "checkmark.circle",
                        tone: reasonTone
                    )

                    Text(session.name)
                        .font(StudyLockTypography.pageTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)

                    if !session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(session.goal)
                            .font(StudyLockTypography.body)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            LazyVGrid(columns: ResponsiveGridMetrics.metricAdaptiveColumns, spacing: StudyLockSpacing.md) {
                MetricTileView(
                    title: "Actual Focused Time",
                    value: DurationFormatting.humanDuration(seconds: session.actualFocusedSeconds),
                    subtitle: "Planned: \(DurationFormatting.humanDuration(seconds: session.durationSeconds))",
                    systemImage: "clock.fill",
                    tone: .success
                )

                MetricTileView(
                    title: "Started",
                    value: startText,
                    subtitle: "Session start",
                    systemImage: "play.fill",
                    tone: .brand
                )

                MetricTileView(
                    title: "Ended",
                    value: endText,
                    subtitle: session.endReason?.displayTitle ?? "Completed",
                    systemImage: "checkmark.circle.fill",
                    tone: reasonTone
                )
            }

            WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.sm, verticalSpacing: StudyLockSpacing.xs) {
                Button("View Session History") {
                    coordinator.dismissCompletedSession(goToHistory: true)
                }
                .buttonStyle(SecondaryActionButtonStyle())

                Button("Back to Dashboard") {
                    coordinator.dismissCompletedSession(goToHistory: false)
                }
                .buttonStyle(PrimaryActionButtonStyle())
            }
        }
    }
}
