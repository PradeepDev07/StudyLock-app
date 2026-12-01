import SwiftData
import SwiftUI

struct DashboardView: View {
    @Bindable var coordinator: AppCoordinator
    @Query(sort: \SessionPreset.createdAt) private var presets: [SessionPreset]
    @Query(sort: \StudySessionRecord.createdAt, order: .reverse) private var sessions: [StudySessionRecord]
    @Query private var preferencesList: [AppPreferences]

    private var metrics: DashboardMetrics {
        DashboardMetrics.compute(from: sessions)
    }

    private var todayStudyText: String {
        metrics.todayStudySeconds > 0
            ? DurationFormatting.humanDuration(seconds: metrics.todayStudySeconds)
            : "0m"
    }

    private var todayStudySubtitle: String {
        if metrics.todayEndedEarlyCount > 0 {
            return "\(metrics.todayCompletedCount) completed · \(metrics.todayEndedEarlyCount) ended early"
        }
        return metrics.todayCompletedCount == 1 ? "1 completed session" : "\(metrics.todayCompletedCount) completed sessions"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xl) {
            headerSection

            if let activeSession = coordinator.sessionEngine.activeSession,
               coordinator.sessionEngine.hasActiveSession {
                activeSessionBanner(session: activeSession)
            }

            metricsRow

            RestrictionStatusCard(
                summary: coordinator.restrictionEngine.statusSummary(
                    for: coordinator.isSessionLocked
                        ? coordinator.sessionEngine.activeEnvironmentSnapshot?.restrictionPolicy
                        : coordinator.activeOrSelectedEnvironment?.restrictionPolicy
                ),
                actionTitle: coordinator.canRetryRestrictionCleanup
                    ? "Retry Cleanup"
                    : (coordinator.restrictionEngine.authorizationManager.appGuardAuthorization != .authorized ? "Manage Permissions" : nil),
                action: coordinator.canRetryRestrictionCleanup
                    ? { coordinator.retryPendingRestrictionCleanup() }
                    : (coordinator.restrictionEngine.authorizationManager.appGuardAuthorization != .authorized ? { coordinator.selectedSection = .settings } : nil)
            )

            environmentsSection

            presetsSection

            recentSessionsSection
        }
    }

    private func activeSessionBanner(session: StudySessionRecord) -> some View {
        CardContainer(padding: StudyLockSpacing.lg) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                    VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                        HStack(spacing: StudyLockSpacing.xs) {
                            StatusBadge(
                                title: "Active Session Running",
                                systemImage: "timer",
                                tone: .accent
                            )
                            if let envSnap = coordinator.sessionEngine.activeEnvironmentSnapshot {
                                StatusBadge(
                                    title: envSnap.environmentName,
                                    systemImage: "square.stack.3d.up",
                                    tone: .neutral
                                )
                            }
                        }

                        Text(session.name)
                            .font(StudyLockTypography.sectionTitle)
                            .foregroundStyle(StudyLockTheme.primaryText)
                            .padding(.top, StudyLockSpacing.xxs)

                        if !session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(session.goal)
                                .font(StudyLockTypography.caption)
                                .foregroundStyle(StudyLockTheme.secondaryText)
                        }
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: StudyLockSpacing.xxs) {
                        Text(DurationFormatting.countdownString(for: coordinator.sessionEngine.remainingSeconds))
                            .font(StudyLockTypography.metricValue)
                            .foregroundStyle(StudyLockTheme.activeEmerald)
                            .accessibilityLabel("Remaining session time")
                            .accessibilityValue(DurationFormatting.countdownString(for: coordinator.sessionEngine.remainingSeconds))

                        Text("Remaining")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }

                    Button {
                        coordinator.openStudyBrowser()
                    } label: {
                        Label("Browser", systemImage: "globe")
                    }
                    .buttonStyle(SecondaryActionButtonStyle())

                    Button {
                        coordinator.selectedSection = .activeSession
                    } label: {
                        Label("View Session", systemImage: "arrow.right.circle.fill")
                    }
                    .buttonStyle(PrimaryActionButtonStyle(tint: StudyLockTheme.activeEmerald))
                }

                ProgressView(value: coordinator.sessionEngine.progress)
                    .progressViewStyle(.linear)
                    .tint(StudyLockTheme.activeEmerald)
            }
        }
    }

    private var headerSection: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                Text("Dashboard")
                    .font(StudyLockTypography.pageTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                Text("Configure study environments, inspect supported restrictions, and run focused sessions.")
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
                value: todayStudyText,
                subtitle: todayStudySubtitle,
                systemImage: "clock.fill",
                tone: .accent
            )

            MetricTileView(
                title: "Completed Today",
                value: "\(metrics.todayCompletedCount)",
                subtitle: metrics.totalCompletedCount == 1 ? "1 completed overall" : "\(metrics.totalCompletedCount) completed overall",
                systemImage: "checkmark.circle.fill",
                tone: .success
            )

            MetricTileView(
                title: "Session Status",
                value: coordinator.currentState.displayTitle,
                subtitle: coordinator.isSessionLocked ? "Snapshot locked" : "Configuration editable",
                systemImage: coordinator.isSessionLocked ? "lock.fill" : "lock.open.fill",
                tone: coordinator.isSessionLocked ? .success : .neutral
            )

            MetricTileView(
                title: "Environments",
                value: "\(coordinator.environments.count)",
                subtitle: coordinator.activeOrSelectedEnvironment?.name ?? "None configured",
                systemImage: "square.stack.3d.up",
                tone: .accent
            )
        }
    }

    private var environmentsSection: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
            HStack {
                Text("Study Environments")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                Spacer()
                Button("Manage Environments") {
                    coordinator.selectedSection = .environments
                }
                .buttonStyle(.plain)
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.primaryAccent)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: StudyLockSpacing.md), GridItem(.flexible(), spacing: StudyLockSpacing.md)], spacing: StudyLockSpacing.md) {
                ForEach(coordinator.environments.prefix(4)) { env in
                    CardContainer(padding: StudyLockSpacing.md) {
                        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                                    HStack(spacing: StudyLockSpacing.xs) {
                                        Text(env.name)
                                            .font(StudyLockTypography.cardTitle)
                                            .foregroundStyle(StudyLockTheme.primaryText)
                                        if env.isDefault {
                                            StatusBadge(title: "Default", systemImage: "star.fill", tone: .accent)
                                        }
                                    }
                                    if !env.summary.isEmpty {
                                        Text(env.summary)
                                            .font(StudyLockTypography.caption)
                                            .foregroundStyle(StudyLockTheme.secondaryText)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer()
                            }

                            HStack(spacing: StudyLockSpacing.xs) {
                                StatusBadge(
                                    title: env.restrictionPolicy.preset.shortLabel,
                                    systemImage: env.restrictionPolicy.preset.systemImage,
                                    tone: .neutral
                                )
                                StatusBadge(
                                    title: "\(env.allowedApplications.count) apps",
                                    systemImage: "app.badge.checkmark",
                                    tone: .neutral
                                )
                                StatusBadge(
                                    title: "\(env.allowedWebsites.count) sites",
                                    systemImage: "globe",
                                    tone: .neutral
                                )
                                Spacer()
                                Button("Start Setup") {
                                    coordinator.openNewSession(from: env, preferences: preferencesList.first)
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
                                    coordinator.openNewSession(from: preset, preferences: preferencesList.first)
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
            HStack {
                Text("Recent Sessions")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                Spacer()
                if !sessions.isEmpty {
                    Button("View All History") {
                        coordinator.selectedSection = .history
                    }
                    .buttonStyle(.plain)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.primaryAccent)
                }
            }

            CardContainer(padding: StudyLockSpacing.md) {
                if sessions.isEmpty {
                    EmptyStateView(
                        title: "No Study Sessions Yet",
                        message: "Configure a new session or pick an environment above to begin tracking focused study time.",
                        systemImage: "clock.badge.checkmark",
                        actionTitle: coordinator.isSessionLocked ? nil : "Configure Session",
                        action: coordinator.isSessionLocked ? nil : { coordinator.openNewSession(preferences: preferencesList.first) }
                    )
                } else {
                    VStack(spacing: StudyLockSpacing.xs) {
                        ForEach(sessions.prefix(5)) { session in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.name)
                                        .font(StudyLockTypography.bodyMedium)
                                        .foregroundStyle(StudyLockTheme.primaryText)
                                    Text(recentSessionSubtitle(for: session))
                                        .font(StudyLockTypography.caption)
                                        .foregroundStyle(StudyLockTheme.secondaryText)
                                }
                                Spacer()
                                StatusBadge.forSession(session)
                            }
                            .padding(.vertical, StudyLockSpacing.xxs)
                            if session.sessionID != sessions.prefix(5).last?.sessionID {
                                Divider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func recentSessionSubtitle(for session: StudySessionRecord) -> String {
        let planned = DurationFormatting.humanDuration(seconds: session.durationSeconds)
        let startedText = (session.startedAt ?? session.createdAt).formatted(date: .abbreviated, time: .shortened)
        if session.state.isLocked && session.endedAt == nil {
            return "Planned \(planned) · Started \(startedText) · In progress"
        }
        let focused = DurationFormatting.humanDuration(seconds: session.actualFocusedSeconds)
        return "Focused \(focused) / \(planned) · \(startedText)"
    }
}
