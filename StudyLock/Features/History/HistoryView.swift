import SwiftData
import SwiftUI

struct HistoryView: View {
    @Query(sort: \StudySessionRecord.createdAt, order: .reverse) private var sessions: [StudySessionRecord]

    private var metrics: DashboardMetrics {
        DashboardMetrics.compute(from: sessions)
    }

    private var deduplicatedSessions: [StudySessionRecord] {
        var seen = Set<UUID>()
        return sessions.filter { session in
            seen.insert(session.sessionID).inserted
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                Text("Session History")
                    .font(StudyLockTypography.pageTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                Text("Actual study sessions persisted locally via SwiftData.")
                    .font(StudyLockTypography.body)
                    .foregroundStyle(StudyLockTheme.secondaryText)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 210, maximum: 420), spacing: StudyLockSpacing.md, alignment: .top)],
                spacing: StudyLockSpacing.md
            ) {
                MetricTileView(
                    title: "Today's Focused Time",
                    value: metrics.todayStudySeconds > 0
                        ? DurationFormatting.humanDuration(seconds: metrics.todayStudySeconds)
                        : "0m",
                    subtitle: "\(metrics.todayCompletedCount) completed today",
                    systemImage: "clock.fill",
                    tone: .brand
                )

                MetricTileView(
                    title: "Completed Sessions",
                    value: "\(metrics.totalCompletedCount)",
                    subtitle: "All-time completed",
                    systemImage: "checkmark.seal.fill",
                    tone: .success
                )

                MetricTileView(
                    title: "Total Focused Time",
                    value: metrics.totalStudySeconds > 0
                        ? DurationFormatting.humanDuration(seconds: metrics.totalStudySeconds)
                        : "0m",
                    subtitle: "\(deduplicatedSessions.count) recorded entries",
                    systemImage: "chart.bar.fill",
                    tone: .neutral
                )
            }

            if !deduplicatedSessions.isEmpty {
                recentFocusChartCard
            }

            CardContainer {
                if deduplicatedSessions.isEmpty {
                    EmptyStateView(
                        title: "No Session History",
                        message: "Completed and early-ended study sessions will appear here once you run a session.",
                        systemImage: "clock.arrow.circlepath"
                    )
                } else {
                    VStack(spacing: StudyLockSpacing.sm) {
                        ForEach(deduplicatedSessions, id: \.sessionID) { session in
                            sessionRow(for: session)
                                .padding(.vertical, StudyLockSpacing.xxs)

                            if session.sessionID != deduplicatedSessions.last?.sessionID {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func sessionRow(for session: StudySessionRecord) -> some View {
        let isActive = session.state.isLocked && session.endedAt == nil
        let isCancelled = session.endReason == .cancelledBeforeStart

        return HStack(alignment: .top, spacing: StudyLockSpacing.md) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                Text(session.name)
                    .font(StudyLockTypography.cardTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                if !session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(session.goal)
                        .font(StudyLockTypography.body)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }

                WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.md, verticalSpacing: StudyLockSpacing.xxs) {
                    Label(
                        "Planned: \(DurationFormatting.humanDuration(seconds: session.durationSeconds))",
                        systemImage: "timer"
                    )
                    Label(
                        isActive
                            ? "Actual: In progress"
                            : (isCancelled ? "Actual: 0s (not started)" : "Actual: \(DurationFormatting.humanDuration(seconds: session.actualFocusedSeconds))"),
                        systemImage: "clock"
                    )
                    Label(session.strictness.shortLabel, systemImage: session.strictness.systemImage)
                }
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .padding(.top, 2)

                WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.md, verticalSpacing: StudyLockSpacing.xxs) {
                    Text("Started: \(formattedTimestamp(session.startedAt))")
                    Text("Ended: \(isActive ? "Active" : formattedTimestamp(session.endedAt))")
                }
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.tertiaryText)
            }

            Spacer()

            StatusBadge.forSession(session)
        }
    }

    private var recentFocusChartCard: some View {
        let chartSessions = Array(deduplicatedSessions.prefix(7).reversed())
        let maxFocused = max(60.0, chartSessions.map(\.actualFocusedSeconds).max() ?? 60.0)

        return CardContainer(padding: StudyLockSpacing.md) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                HStack {
                    Text("Recent Session Focus")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Spacer()
                    HStack(spacing: StudyLockSpacing.md) {
                        legendDot(color: StudyLockTheme.primaryAccent, label: "Completed")
                        legendDot(color: StudyLockTheme.secondaryText.opacity(0.35), label: "Other")
                    }
                }

                HStack(alignment: .bottom, spacing: StudyLockSpacing.sm) {
                    ForEach(chartSessions, id: \.sessionID) { session in
                        let isCompleted = session.endReason == .completedNormally || session.endReason == .recoveredExpired
                        let ratio = max(0.08, min(1.0, session.actualFocusedSeconds / maxFocused))

                        VStack(spacing: StudyLockSpacing.xxs) {
                            Text(DurationFormatting.humanDuration(seconds: session.actualFocusedSeconds))
                                .font(StudyLockTypography.caption)
                                .foregroundStyle(StudyLockTheme.secondaryText)
                                .lineLimit(1)

                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isCompleted ? StudyLockTheme.primaryAccent : StudyLockTheme.secondaryText.opacity(0.28))
                                .frame(height: max(10, 76 * ratio))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(StudyLockTheme.hairlineBorder, lineWidth: isCompleted ? 0 : 1)
                                )

                            Text(session.name)
                                .font(StudyLockTypography.caption)
                                .foregroundStyle(StudyLockTheme.tertiaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, StudyLockSpacing.xs)
            }
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(label)
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
        }
    }

    private func formattedTimestamp(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
