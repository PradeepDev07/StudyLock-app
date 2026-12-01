import SwiftData
import SwiftUI

struct HistoryView: View {
    @Query(sort: \StudySessionRecord.createdAt, order: .reverse) private var sessions: [StudySessionRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            Text("Session History")
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

            CardContainer {
                if sessions.isEmpty {
                    EmptyStateView(
                        title: "No Session History",
                        message: "Completed and guardian-unlocked study sessions will appear here starting in Phase 2.",
                        systemImage: "clock.arrow.circlepath"
                    )
                } else {
                    VStack(spacing: StudyLockSpacing.xs) {
                        ForEach(sessions) { session in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.name)
                                        .font(StudyLockTypography.bodyMedium)
                                        .foregroundStyle(StudyLockTheme.primaryText)
                                    Text("\(Int(session.durationSeconds / 60)) min · \(session.strictness.title)")
                                        .font(StudyLockTypography.caption)
                                        .foregroundStyle(StudyLockTheme.secondaryText)
                                }
                                Spacer()
                                StatusBadge(title: session.state.displayTitle, systemImage: "clock", tone: .neutral)
                            }
                            .padding(.vertical, StudyLockSpacing.xxs)
                            if session.sessionID != sessions.last?.sessionID {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
    }
}
