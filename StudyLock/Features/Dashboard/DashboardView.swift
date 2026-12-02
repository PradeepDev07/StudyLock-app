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

    private var metricGridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 205, maximum: 420), spacing: StudyLockSpacing.md, alignment: .top)]
    }

    private var cardGridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 320, maximum: 560), spacing: StudyLockSpacing.md, alignment: .top)]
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
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                        activeSessionBannerInfo(session: session)
                        Spacer(minLength: StudyLockSpacing.md)
                        activeSessionBannerControls
                    }

                    VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                        activeSessionBannerInfo(session: session)
                        HStack {
                            activeSessionBannerControls
                            Spacer()
                        }
                    }
                }

                ProgressView(value: coordinator.sessionEngine.progress)
                    .progressViewStyle(.linear)
                    .tint(StudyLockTheme.primaryAccent)
            }
        }
    }

    private func activeSessionBannerInfo(session: StudySessionRecord) -> some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
            WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xxs) {
                StatusBadge(
                    title: "Active Session Running",
                    systemImage: "timer",
                    tone: .brand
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
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, StudyLockSpacing.xxs)

            if !session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(session.goal)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var activeSessionBannerControls: some View {
        HStack(spacing: StudyLockSpacing.md) {
            VStack(alignment: .trailing, spacing: StudyLockSpacing.xxs) {
                Text(DurationFormatting.countdownString(for: coordinator.sessionEngine.remainingSeconds))
                    .font(StudyLockTypography.metricValue)
                    .foregroundStyle(StudyLockTheme.accentText)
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
            .buttonStyle(PrimaryActionButtonStyle())
        }
    }

    private var headerSection: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                headerTitleStack
                Spacer(minLength: StudyLockSpacing.md)
                newStudySessionButton
            }

            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                headerTitleStack
                newStudySessionButton
            }
        }
    }

    private var headerTitleStack: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
            Text("Dashboard")
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

            Text("Configure study environments, inspect supported restrictions, and run focused sessions.")
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var newStudySessionButton: some View {
        Button {
            coordinator.openNewSession(preferences: preferencesList.first)
        } label: {
            Label("New Study Session", systemImage: "plus")
        }
        .buttonStyle(PrimaryActionButtonStyle())
        .disabled(!coordinator.currentState.isConfigurationEditable)
    }

    private var metricsRow: some View {
        LazyVGrid(columns: metricGridColumns, spacing: StudyLockSpacing.md) {
            MetricTileView(
                title: "Today's Study Time",
                value: todayStudyText,
                subtitle: todayStudySubtitle,
                systemImage: "clock.fill",
                tone: .brand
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
                tone: coordinator.isSessionLocked ? .brand : .neutral
            )

            MetricTileView(
                title: "Environments",
                value: "\(coordinator.environments.count)",
                subtitle: coordinator.activeOrSelectedEnvironment?.name ?? "None configured",
                systemImage: "square.stack.3d.up",
                tone: .brand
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
                .foregroundStyle(StudyLockTheme.accentText)
            }

            LazyVGrid(columns: cardGridColumns, spacing: StudyLockSpacing.md) {
                ForEach(coordinator.environments.prefix(6)) { env in
                    CardContainer(
                        padding: StudyLockSpacing.md,
                        fillHeight: true,
                        isHighlighted: coordinator.selectedEnvironmentID == env.id
                    ) {
                        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                            HStack(alignment: .top, spacing: StudyLockSpacing.xs) {
                                Text(env.name)
                                    .font(StudyLockTypography.cardTitle)
                                    .foregroundStyle(StudyLockTheme.primaryText)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .layoutPriority(1)

                                Spacer(minLength: StudyLockSpacing.xs)

                                if env.isDefault {
                                    StatusBadge(title: "Default", systemImage: "star.fill", tone: .brand)
                                        .fixedSize()
                                }
                            }

                            if !env.summary.isEmpty {
                                Text(env.summary)
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.secondaryText)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 0)

                            WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xxs) {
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
                            }

                            Divider()

                            HStack {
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
                .foregroundStyle(StudyLockTheme.accentText)
            }

            LazyVGrid(columns: cardGridColumns, spacing: StudyLockSpacing.md) {
                ForEach(presets) { preset in
                    CardContainer(padding: StudyLockSpacing.md, fillHeight: true) {
                        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                            HStack(alignment: .top, spacing: StudyLockSpacing.xs) {
                                Text(preset.name)
                                    .font(StudyLockTypography.cardTitle)
                                    .foregroundStyle(StudyLockTheme.primaryText)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .layoutPriority(1)

                                Spacer(minLength: StudyLockSpacing.xs)

                                StatusBadge(
                                    title: "\(preset.durationMinutes)m",
                                    systemImage: "timer",
                                    tone: .brand
                                )
                                .fixedSize()
                            }

                            if !preset.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(preset.summary)
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.secondaryText)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 0)

                            WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xxs) {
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
                            }

                            Divider()

                            HStack {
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
                    .foregroundStyle(StudyLockTheme.accentText)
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
                            HStack(alignment: .top, spacing: StudyLockSpacing.sm) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.name)
                                        .font(StudyLockTypography.bodyMedium)
                                        .foregroundStyle(StudyLockTheme.primaryText)
                                    Text(recentSessionSubtitle(for: session))
                                        .font(StudyLockTypography.caption)
                                        .foregroundStyle(StudyLockTheme.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: StudyLockSpacing.sm)
                                StatusBadge.forSession(session)
                                    .fixedSize()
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
