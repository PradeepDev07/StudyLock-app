import SwiftUI

struct ActiveSessionContainerView: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        if let activeSession = coordinator.sessionEngine.activeSession,
           coordinator.sessionEngine.hasActiveSession {
            ActiveSessionView(coordinator: coordinator, session: activeSession)
        } else if let completed = coordinator.sessionEngine.lastCompletedSession {
            SessionCompletionView(coordinator: coordinator, session: completed)
        } else {
            VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
                Text("Active Session")
                    .font(StudyLockTypography.pageTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                CardContainer {
                    EmptyStateView(
                        title: "No Active Study Session",
                        message: "Configure and start a new study session from the Dashboard or New Session screen.",
                        systemImage: "timer",
                        actionTitle: "Configure Session",
                        action: { coordinator.openNewSession() }
                    )
                }
            }
        }
    }
}

struct ActiveSessionView: View {
    @Bindable var coordinator: AppCoordinator
    let session: StudySessionRecord

    @State private var showingEarlyExitConfirm = false

    private var engine: SessionEngine {
        coordinator.sessionEngine
    }

    private var startedAtText: String {
        (session.startedAt ?? session.createdAt).formatted(date: .omitted, time: .shortened)
    }

    private var plannedEndText: String {
        let fallback = (session.startedAt ?? session.createdAt).addingTimeInterval(session.durationSeconds)
        return (session.scheduledEndAt ?? fallback).formatted(date: .omitted, time: .shortened)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xl) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                    StatusBadge(
                        title: "Active Session · Phase 2",
                        systemImage: "lock.fill",
                        tone: .success
                    )

                    Text(session.name)
                        .font(StudyLockTypography.pageTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                        .padding(.top, StudyLockSpacing.xxs)

                    if !session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(session.goal)
                            .font(StudyLockTypography.body)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }
                }

                Spacer()

                StatusBadge(
                    title: session.strictness.shortLabel,
                    systemImage: session.strictness.systemImage,
                    tone: .accent
                )
            }

            CardContainer(padding: StudyLockSpacing.xxl) {
                VStack(spacing: StudyLockSpacing.lg) {
                    Text("REMAINING TIME")
                        .font(StudyLockTypography.badge)
                        .foregroundStyle(StudyLockTheme.tertiaryText)
                        .tracking(1.2)

                    Text(DurationFormatting.countdownString(for: engine.remainingSeconds))
                        .font(StudyLockTypography.heroTimer)
                        .foregroundStyle(StudyLockTheme.primaryText)
                        .contentTransition(.numericText())
                        .accessibilityLabel("Remaining time")
                        .accessibilityValue(DurationFormatting.countdownString(for: engine.remainingSeconds))

                    VStack(spacing: StudyLockSpacing.xs) {
                        ProgressView(value: engine.progress)
                            .progressViewStyle(.linear)
                            .tint(StudyLockTheme.activeEmerald)
                            .frame(maxWidth: 480)
                            .accessibilityLabel("Session progress")
                            .accessibilityValue("\(Int((engine.progress * 100).rounded())) percent")

                        Text("\(Int((engine.progress * 100).rounded()))% complete")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: StudyLockSpacing.md) {
                MetricTileView(
                    title: "Started At",
                    value: startedAtText,
                    subtitle: "Actual start timestamp",
                    systemImage: "play.circle.fill",
                    tone: .accent
                )

                MetricTileView(
                    title: "Planned End",
                    value: plannedEndText,
                    subtitle: "Target completion",
                    systemImage: "flag.checkered",
                    tone: .success
                )

                MetricTileView(
                    title: "Configured Duration",
                    value: DurationFormatting.humanDuration(seconds: session.durationSeconds),
                    subtitle: session.strictness.title,
                    systemImage: "timer",
                    tone: .neutral
                )
            }

            CardContainer(padding: StudyLockSpacing.md) {
                HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(StudyLockTheme.primaryAccent)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Phase 2 Session Engine Active")
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Text("Countdown and crash/sleep recovery are active. Restricted browser (Phase 3), Guardian password protection (Phase 4), and App Guard blocking (Phase 5) are not active in this phase.")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }

                    Spacer()

                    Button("End Session Early (Dev / Phase 2)") {
                        showingEarlyExitConfirm = true
                    }
                    .buttonStyle(DestructiveActionButtonStyle())
                }
            }
        }
        .confirmationDialog(
            "End Session Early (Phase 2 Dev Action)?",
            isPresented: $showingEarlyExitConfirm,
            titleVisibility: .visible
        ) {
            Button("End Session Early", role: .destructive) {
                coordinator.endSessionEarlyInDevelopment()
            }
            Button("Keep Session Running", role: .cancel) {}
        } message: {
            Text("This is an unprotected Phase 2 development action. Guardian password enforcement is implemented in Phase 4.")
        }
    }
}
