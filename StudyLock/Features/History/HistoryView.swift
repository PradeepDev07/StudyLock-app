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

            HStack(spacing: StudyLockSpacing.md) {
                MetricTileView(
                    title: "Today's Focused Time",
                    value: metrics.todayStudySeconds > 0
                        ? DurationFormatting.humanDuration(seconds: metrics.todayStudySeconds)
                        : "0m",
                    subtitle: "\(metrics.todayCompletedCount) completed today",
                    systemImage: "clock.fill",
                    tone: .accent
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

                HStack(spacing: StudyLockSpacing.md) {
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

                HStack(spacing: StudyLockSpacing.md) {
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

    private func formattedTimestamp(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
