import SwiftData
import SwiftUI

struct HistoryView: View {
    @Query(sort: \StudySessionRecord.createdAt, order: .reverse) private var sessions: [StudySessionRecord]

    @State private var rangeDays = 14
    @State private var filter: HistoryFilter = .all

    private var metrics: DashboardMetrics {
        DashboardMetrics.compute(from: sessions)
    }

    private var deduplicatedSessions: [StudySessionRecord] {
        var seen = Set<UUID>()
        return sessions.filter { seen.insert($0.sessionID).inserted }
    }

    private var filteredSessions: [StudySessionRecord] {
        switch filter {
        case .all:
            return deduplicatedSessions
        case .completed:
            return deduplicatedSessions.filter { session in
                session.endReason == .completedNormally || session.endReason == .recoveredExpired
            }
        case .endedEarly:
            return deduplicatedSessions.filter { session in
                switch session.endReason {
                case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledByUser: true
                default: false
                }
            }
        }
    }

    private var focusDays: [HistoryDay] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let finished = deduplicatedSessions.filter { $0.endedAt != nil }

        return (0..<rangeDays).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let seconds = finished.reduce(0.0) { partial, session in
                guard let endedAt = session.endedAt, calendar.isDate(endedAt, inSameDayAs: date) else {
                    return partial
                }
                return partial + session.actualFocusedSeconds
            }
            return HistoryDay(date: date, seconds: seconds, isToday: offset == 0)
        }
    }

    private var rangeSeconds: TimeInterval {
        focusDays.reduce(0) { $0 + $1.seconds }
    }

    private var averageSecondsPerDay: TimeInterval {
        rangeSeconds / Double(max(rangeDays, 1))
    }

    private var bestDay: HistoryDay? {
        focusDays.max { $0.seconds < $1.seconds }.flatMap { $0.seconds > 0 ? $0 : nil }
    }

    private var averageSessionSeconds: TimeInterval {
        let focused = deduplicatedSessions.filter { $0.endedAt != nil }
        guard !focused.isEmpty else { return 0 }
        return focused.reduce(0.0) { $0 + $1.actualFocusedSeconds } / Double(focused.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            PageHeader(
                "History",
                title: "Patterns, not a scoreboard.",
                subtitle: deduplicatedSessions.isEmpty
                    ? "Every block you finish will leave a trace here."
                    : "\(deduplicatedSessions.count) recorded blocks · \(metrics.totalCompletedCount) completed all-time."
            )

            LazyVGrid(columns: ResponsiveGridMetrics.metricAdaptiveColumns, spacing: 14) {
                MetricTileView(
                    title: "Focus logged",
                    value: rangeSeconds > 0 ? DurationFormatting.humanDuration(seconds: rangeSeconds) : "0m",
                    subtitle: "In the last \(rangeDays) days",
                    systemImage: "chart.bar.fill",
                    tone: .brand
                )

                MetricTileView(
                    title: "Average session",
                    value: averageSessionSeconds > 0 ? DurationFormatting.humanDuration(seconds: averageSessionSeconds) : "—",
                    subtitle: "Across every recorded block",
                    systemImage: "timer",
                    tone: .success
                )

                MetricTileView(
                    title: "Completed",
                    value: "\(metrics.totalCompletedCount)",
                    subtitle: metrics.todayCompletedCount == 1 ? "1 completed today" : "\(metrics.todayCompletedCount) completed today",
                    systemImage: "checkmark.seal.fill",
                    tone: .success
                )

                MetricTileView(
                    title: "Total focus",
                    value: metrics.totalStudySeconds > 0 ? DurationFormatting.humanDuration(seconds: metrics.totalStudySeconds) : "0m",
                    subtitle: "Time that actually counted",
                    systemImage: "hourglass",
                    tone: .neutral
                )
            }

            if !deduplicatedSessions.isEmpty {
                trendCard
            }

            sessionsCard
        }
    }

    // MARK: - Trend

    private var trendCard: some View {
        CardContainer(padding: 20) {
            VStack(alignment: .leading, spacing: 16) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 16) {
                        trendTitle
                        Spacer(minLength: 8)
                        rangePicker
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        trendTitle
                        rangePicker
                    }
                }

                HStack(alignment: .bottom, spacing: rangeDays > 14 ? 3 : 6) {
                    ForEach(Array(focusDays.enumerated()), id: \.element.id) { index, day in
                        trendBar(day, index: index)
                    }
                }
                .frame(height: 132, alignment: .bottom)

                Rectangle()
                    .fill(StudyLockTheme.hairlineBorder)
                    .frame(height: 1)

                HStack(spacing: 20) {
                    insight(label: "Best day", value: bestDayValue, icon: "arrow.up.right")
                    insight(label: "Average / day", value: DurationFormatting.humanDuration(seconds: averageSecondsPerDay), icon: "equal")
                    insight(
                        label: "Completion rate",
                        value: completionRateText,
                        icon: "checkmark.circle"
                    )
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var trendTitle: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Focus over time")
                .font(StudyLockTypography.sectionTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text("Actual focused time, including ended-early sessions.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
        }
    }

    private var rangePicker: some View {
        Picker("Range", selection: $rangeDays) {
            ForEach([7, 14, 30], id: \.self) { days in
                Text("\(days) days").tag(days)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 210)
    }

    private func trendBar(_ day: HistoryDay, index: Int) -> some View {
        let maxSeconds = max(focusDays.map(\.seconds).max() ?? 0, 1)
        let height = day.seconds > 0 ? max(5, CGFloat(day.seconds / maxSeconds) * 100) : 4
        let stride = rangeDays > 14 ? 5 : (rangeDays > 7 ? 2 : 1)
        let showLabel = index % stride == 0 || index == focusDays.count - 1

        return VStack(spacing: 6) {
            Spacer(minLength: 0)

            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(
                    day.isToday
                        ? AnyShapeStyle(LinearGradient(
                            colors: [StudyLockTheme.primaryAccent, StudyLockTheme.primaryAccent.opacity(0.6)],
                            startPoint: .top,
                            endPoint: .bottom
                        ))
                        : AnyShapeStyle(StudyLockTheme.primaryAccent.opacity(day.seconds > 0 ? 0.30 : 0.08))
                )
                .frame(height: height)

            Text(showLabel ? day.date.formatted(.dateTime.day()) : " ")
                .font(.system(size: 8.5, weight: day.isToday ? .bold : .medium))
                .foregroundStyle(day.isToday ? StudyLockTheme.accentText : StudyLockTheme.tertiaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .help("\(day.date.formatted(date: .abbreviated, time: .omitted)) · \(DurationFormatting.humanDuration(seconds: day.seconds)) focused")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.date.formatted(date: .long, time: .omitted))
        .accessibilityValue(DurationFormatting.humanDuration(seconds: day.seconds))
    }

    private func insight(label: String, value: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(StudyLockTheme.accentText)
                .frame(width: 17, height: 17)
                .background(StudyLockTheme.accentSelection, in: Circle())

            VStack(alignment: .leading, spacing: 1) {
                Text(label.uppercased())
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(StudyLockTheme.tertiaryText)
                Text(value)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(StudyLockTheme.primaryText)
            }
        }
    }

    private var bestDayValue: String {
        guard let bestDay else { return "—" }
        return "\(bestDay.date.formatted(.dateTime.weekday(.abbreviated))) · \(DurationFormatting.humanDuration(seconds: bestDay.seconds))"
    }

    private var completionRateText: String {
        let completed = deduplicatedSessions.filter { session in
            session.endReason == .completedNormally || session.endReason == .recoveredExpired
        }.count
        let recordable = deduplicatedSessions.filter { $0.endReason != .cancelledBeforeStart }.count
        guard recordable > 0 else { return "—" }
        return "\(Int((Double(completed) / Double(recordable) * 100).rounded()))%"
    }

    // MARK: - Sessions

    private var sessionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 14) {
                    SectionHeading(
                        title: "All sessions",
                        subtitle: "\(filteredSessions.count) of \(deduplicatedSessions.count) shown"
                    )
                    Spacer(minLength: 8)
                    filterPicker
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionHeading(
                        title: "All sessions",
                        subtitle: "\(filteredSessions.count) of \(deduplicatedSessions.count) shown"
                    )
                    filterPicker
                }
            }

            CardContainer(padding: 8) {
                if filteredSessions.isEmpty {
                    EmptyStateView(
                        title: deduplicatedSessions.isEmpty ? "No session history" : "Nothing matches this filter",
                        message: deduplicatedSessions.isEmpty
                            ? "Completed and early-ended sessions will appear here once you run your first block."
                            : "Try another filter to see the rest of your history.",
                        systemImage: "clock.arrow.circlepath"
                    )
                    .padding(12)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filteredSessions.enumerated()), id: \.element.sessionID) { index, session in
                            sessionRow(for: session)
                            if index < filteredSessions.count - 1 {
                                Divider()
                                    .overlay(StudyLockTheme.hairlineBorder)
                                    .padding(.leading, 52)
                            }
                        }
                    }
                }
            }
        }
    }

    private var filterPicker: some View {
        Picker("Filter", selection: $filter) {
            ForEach(HistoryFilter.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 280)
    }

    private func sessionRow(for session: StudySessionRecord) -> some View {
        let isActive = session.state.isLocked && session.endedAt == nil
        let isCancelled = session.endReason == .cancelledBeforeStart

        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle()
                    .fill(rowTint(session).opacity(0.11))
                    .frame(width: 36, height: 36)
                Image(systemName: rowIcon(session))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(rowTint(session))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(session.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(StudyLockTheme.primaryText)
                    .lineLimit(1)

                if !session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(session.goal)
                        .font(.system(size: 10.5))
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .lineLimit(1)
                }

                HStack(spacing: 10) {
                    Label(
                        isActive
                            ? "In progress"
                            : (isCancelled ? "Not started" : DurationFormatting.humanDuration(seconds: session.actualFocusedSeconds)),
                        systemImage: "clock"
                    )
                    Text(formattedTimestamp(session.startedAt))
                    Text("\(Int((session.durationSeconds / 60).rounded())) min planned")
                }
                .font(.system(size: 9.5))
                .foregroundStyle(StudyLockTheme.tertiaryText)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            StatusBadge.forSession(session)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
    }

    private func rowTint(_ session: StudySessionRecord) -> Color {
        if session.state.isLocked && session.endedAt == nil { return StudyLockTheme.primaryAccent }
        switch session.endReason {
        case .completedNormally, .recoveredExpired: return StudyLockTheme.activeEmerald
        case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledByUser: return StudyLockTheme.warningAmber
        default: return StudyLockTheme.tertiaryText
        }
    }

    private func rowIcon(_ session: StudySessionRecord) -> String {
        if session.state.isLocked && session.endedAt == nil { return "timer" }
        switch session.endReason {
        case .completedNormally, .recoveredExpired: return "checkmark"
        case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledByUser: return "flag"
        default: return "clock"
        }
    }

    private func formattedTimestamp(_ date: Date?) -> String {
        guard let date else { return "—" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

private struct HistoryDay: Identifiable {
    let date: Date
    let seconds: TimeInterval
    let isToday: Bool
    var id: Date { date }
}

private enum HistoryFilter: String, CaseIterable, Identifiable {
    case all
    case completed
    case endedEarly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .completed: "Completed"
        case .endedEarly: "Ended early"
        }
    }
}
