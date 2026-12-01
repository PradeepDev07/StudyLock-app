import SwiftData
import SwiftUI

struct DashboardView: View {
    @Bindable var coordinator: AppCoordinator
    @Query(sort: \SessionPreset.createdAt) private var presets: [SessionPreset]
    @Query(sort: \StudySessionRecord.createdAt, order: .reverse) private var sessions: [StudySessionRecord]
    @Query private var preferencesList: [AppPreferences]

    private var todayStudyMinutes: Int {
        let calendar = Calendar.current
        let todaySessions = sessions.filter { session in
            guard let startedAt = session.startedAt else { return false }
            let isCompleted = session.state == .unlocked || session.state == .expired || session.endedAt != nil
            return isCompleted && calendar.isDateInToday(startedAt)
        }
        let totalSeconds = todaySessions.reduce(0.0) { $0 + $1.actualFocusedSeconds }
        return Int(totalSeconds / 60)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xl) {
            headerSection

            metricsRow

            presetsSection

            recentSessionsSection
        }
    }

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                Text("Dashboard")
                    .font(StudyLockTypography.pageTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                Text("Plan focused study sessions and inspect restriction readiness.")
                    .font(StudyLockTypography.body)
                    .foregroundStyle(StudyLockTheme.secondaryText)
            }

            Spacer()

            Button {
                coordinator.openNewSession(preferences: preferencesList.first)
            } label: {
                Label("New Study Session", systemImage: "plus")
            }
            .buttonStyle(PrimaryActionButtonStyle())
            .disabled(!coordinator.currentState.isConfigurationEditable)
        }
    }

    private var metricsRow: some View {
        HStack(spacing: StudyLockSpacing.md) {
            MetricTileView(
                title: "Today's Study Time",
                value: formatMinutes(todayStudyMinutes),
                subtitle: "Completed today",
                systemImage: "clock.fill",
                tone: .accent
            )

            MetricTileView(
                title: "Restriction Status",
                value: coordinator.currentState.displayTitle,
                subtitle: coordinator.isSessionLocked ? "Configuration locked" : "Configuration editable",
                systemImage: coordinator.isSessionLocked ? "lock.fill" : "lock.open.fill",
                tone: coordinator.isSessionLocked ? .success : .neutral
            )

            MetricTileView(
                title: "Saved Presets",
                value: "\(presets.count)",
                subtitle: "Ready to configure",
                systemImage: "slider.horizontal.3",
                tone: .accent
            )
        }
    }

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
            HStack {
                Text("Saved Presets")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                Spacer()
                Button("Manage Presets") {
                    coordinator.selectedSection = .presets
                }
                .buttonStyle(.plain)
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.primaryAccent)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: StudyLockSpacing.md), GridItem(.flexible(), spacing: StudyLockSpacing.md)], spacing: StudyLockSpacing.md) {
                ForEach(presets) { preset in
                    CardContainer(padding: StudyLockSpacing.md) {
                        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                                    Text(preset.name)
                                        .font(StudyLockTypography.cardTitle)
                                        .foregroundStyle(StudyLockTheme.primaryText)

                                    Text(preset.summary)
                                        .font(StudyLockTypography.caption)
                                        .foregroundStyle(StudyLockTheme.secondaryText)
                                        .lineLimit(2)
                                }
                                Spacer()
                                StatusBadge(
                                    title: "\(preset.durationMinutes)m",
                                    systemImage: "timer",
                                    tone: .accent
                                )
                            }

                            HStack(spacing: StudyLockSpacing.xs) {
                                StatusBadge(
                                    title: preset.strictness.shortLabel,
                                    systemImage: preset.strictness.systemImage,
                                    tone: preset.strictness == .strictSingleApp ? .warning : .neutral
                                )

                                StatusBadge(
                                    title: "\(preset.allowedApplications.count) apps",
                                    systemImage: "app.badge.checkmark",
                                    tone: .neutral
                                )

                                StatusBadge(
                                    title: "\(preset.allowedWebsites.count) sites",
                                    systemImage: "globe",
                                    tone: .neutral
                                )

                                Spacer()

                                Button("Use") {
                                    coordinator.openNewSession(from: preset)
                                }
                                .buttonStyle(SecondaryActionButtonStyle())
                                .disabled(!coordinator.currentState.isConfigurationEditable)
                            }
                        }
                    }
                }
            }
        }
    }

    private var recentSessionsSection: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
            Text("Recent Sessions")
                .font(StudyLockTypography.sectionTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

            CardContainer(padding: StudyLockSpacing.md) {
                if sessions.isEmpty {
                    EmptyStateView(
                        title: "No Study Sessions Yet",
                        message: "Configure a new session or pick a preset above. Active timer execution and session history logging arrive in Phase 2.",
                        systemImage: "clock.badge.checkmark",
                        actionTitle: "Configure Session",
                        action: { coordinator.openNewSession(preferences: preferencesList.first) }
                    )
                } else {
                    VStack(spacing: StudyLockSpacing.xs) {
                        ForEach(sessions.prefix(5)) { session in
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
                                StatusBadge(
                                    title: session.state.displayTitle,
                                    systemImage: "checkmark.circle",
                                    tone: .neutral
                                )
                            }
                            .padding(.vertical, StudyLockSpacing.xxs)
                            if session.id != sessions.prefix(5).last?.id {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func formatMinutes(_ minutes: Int) -> String {
        if minutes < 60 {
            return "\(minutes)m"
        }
        let hours = minutes / 60
        let remainder = minutes % 60
        return remainder == 0 ? "\(hours)h" : "\(hours)h \(remainder)m"
    }
}
