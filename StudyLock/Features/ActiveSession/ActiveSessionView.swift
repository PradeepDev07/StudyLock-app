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
                        message: "Configure and start a new study session from the Dashboard, Environments, or New Session screen.",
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

    @State private var showingCancelConfirm = false

    private var engine: SessionEngine {
        coordinator.sessionEngine
    }

    private var snapshot: EnvironmentSnapshot? {
        engine.activeEnvironmentSnapshot
    }

    private var allowsEarlyCancellation: Bool {
        snapshot?.restrictionPolicy.allowEarlyCancellation ?? true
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
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: StudyLockSpacing.md) {
                    activeSessionHeaderTitle
                    Spacer(minLength: StudyLockSpacing.md)
                    activeSessionHeaderControls
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                    activeSessionHeaderTitle
                    activeSessionHeaderControls
                }
            }

            if let watchdogError = coordinator.watchdogService?.status.lastError {
                CardContainer(padding: StudyLockSpacing.sm) {
                    Label("Force-quit protection is not armed: \(watchdogError)", systemImage: "exclamationmark.triangle.fill")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.dangerCrimson)
                        .fixedSize(horizontal: false, vertical: true)
                }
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
                            .tint(StudyLockTheme.primaryAccent)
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

            LazyVGrid(columns: ResponsiveGridMetrics.metricAdaptiveColumns, spacing: StudyLockSpacing.md) {
                MetricTileView(
                    title: "Started At",
                    value: startedAtText,
                    subtitle: "Actual start timestamp",
                    systemImage: "play.circle.fill",
                    tone: .brand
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
                    subtitle: snapshot?.restrictionPolicy.preset.title ?? session.strictness.title,
                    systemImage: "timer",
                    tone: .neutral
                )
            }

            if coordinator.restrictionEngine.currentState == .uncertain || isIntegrityFailed {
                uncertainRecoveryCard
            }

            RestrictionStatusCard(
                summary: coordinator.restrictionEngine.statusSummary,
                actionTitle: coordinator.canRetryRestrictionCleanup ? "Retry Cleanup" : nil,
                action: coordinator.canRetryRestrictionCleanup ? {
                    coordinator.retryPendingRestrictionCleanup()
                } : nil
            )

            snapshotRulesSummaryCard

            if !coordinator.restrictionEngine.blockedAppEvents.isEmpty {
                blockedEventsCard
            }

            sessionActionsCard
        }
        .confirmationDialog(
            "Cancel Active Study Session?",
            isPresented: $showingCancelConfirm,
            titleVisibility: .visible
        ) {
            Button(
                coordinator.guardianService.isConfigured
                    ? "Authorize & Cancel Session"
                    : "Cancel Session & Restore Environment",
                role: .destructive
            ) {
                coordinator.requestCancelActiveSession()
            }
            Button("Keep Session Running", role: .cancel) {}
        } message: {
            Text(
                coordinator.guardianService.isConfigured
                    ? "Guardian password verification is required before cancelling this session early and restoring your environment."
                    : "Cancelling ends the session early, records your focused time so far, and deactivates all active StudyLock restrictions."
            )
        }
    }

    private var activeSessionHeaderTitle: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
            StatusBadge(
                title: "Active Session",
                systemImage: "timer",
                tone: .brand
            )

            Text(session.name)
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, StudyLockSpacing.xxs)

            if !session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(session.goal)
                    .font(StudyLockTypography.body)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var activeSessionHeaderControls: some View {
        WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
            StatusBadge(
                title: engine.integrityStatus.displayTitle,
                systemImage: integrityBadgeIcon,
                tone: integrityBadgeTone
            )

            StatusBadge(
                title: coordinator.guardianService.isConfigured ? "Guardian Protected" : "No Guardian Configured",
                systemImage: coordinator.guardianService.isConfigured ? "lock.shield.fill" : "shield.slash",
                tone: coordinator.guardianService.isConfigured ? .success : .neutral
            )

            if let snapshot {
                StatusBadge(
                    title: "Snapshot: \(snapshot.environmentName)",
                    systemImage: "camera.aperture",
                    tone: .neutral
                )
            }

            Button {
                coordinator.openStudyBrowser()
            } label: {
                Label("Open Study Browser", systemImage: "globe")
            }
            .buttonStyle(PrimaryActionButtonStyle())
        }
    }

    private var isIntegrityFailed: Bool {
        if case .failed = engine.integrityStatus { return true }
        return false
    }

    private var integrityBadgeIcon: String {
        switch engine.integrityStatus {
        case .verified: "checkmark.seal.fill"
        case .legacyUnsigned, .notApplicable: "seal"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private var integrityBadgeTone: BadgeTone {
        switch engine.integrityStatus {
        case .verified: .success
        case .legacyUnsigned, .notApplicable: .neutral
        case .failed: .danger
        }
    }

    private var uncertainRecoveryCard: some View {
        CardContainer(padding: StudyLockSpacing.md) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                StatusBadge(title: "Integrity / Restriction Recovery Needed", systemImage: "exclamationmark.triangle.fill", tone: .warning)
                Text(
                    isIntegrityFailed
                        ? "StudyLock detected a session integrity mismatch or missing MAC. Active restrictions cannot be assumed verified."
                        : "Restriction enforcement status is currently uncertain after recovery."
                )
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)

                WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.sm, verticalSpacing: StudyLockSpacing.xs) {
                    Button("Re-engage Supported Restrictions") {
                        engine.reengageUncertainRestrictions()
                    }
                    .buttonStyle(PrimaryActionButtonStyle())

                    Button("Authorized Reset & End Session", role: .destructive) {
                        coordinator.requestResetUncertainSession()
                    }
                    .buttonStyle(DestructiveActionButtonStyle())
                }
            }
        }
    }

    private var snapshotRulesSummaryCard: some View {
        let apps = snapshot?.allowedApplications ?? session.allowedApplications
        let websites = snapshot?.allowedWebsites ?? session.allowedWebsites

        return CardContainer(padding: StudyLockSpacing.md) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                HStack {
                    Text("Immutable Session Snapshot Rules")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Spacer()
                    if let snapshot {
                        Text("Captured \(snapshot.capturedAt.formatted(date: .omitted, time: .shortened))")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.tertiaryText)
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: StudyLockSpacing.lg) {
                        allowedAppsSnapshotColumn(apps: apps)
                        allowedWebsitesSnapshotColumn(websites: websites)
                    }

                    VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                        allowedAppsSnapshotColumn(apps: apps)
                        allowedWebsitesSnapshotColumn(websites: websites)
                    }
                }
            }
        }
    }

    private func allowedAppsSnapshotColumn(apps: [AllowedApplicationEntry]) -> some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
            Text("Allowed Applications (\(apps.count) + StudyLock)")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)

            if apps.isEmpty {
                Text("StudyLock only")
                    .font(StudyLockTypography.body)
                    .foregroundStyle(StudyLockTheme.tertiaryText)
            } else {
                ForEach(apps) { app in
                    HStack(spacing: StudyLockSpacing.xs) {
                        ApplicationIconView(entry: app, catalog: coordinator.applicationCatalog, size: 18)
                        Text(app.displayName)
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(StudyLockTheme.primaryText)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func allowedWebsitesSnapshotColumn(websites: [AllowedWebsiteEntry]) -> some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
            Text("Allowed Websites (\(websites.count))")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)

            if websites.isEmpty {
                Text("None (Study Browser blocks all external domains)")
                    .font(StudyLockTypography.body)
                    .foregroundStyle(StudyLockTheme.tertiaryText)
            } else {
                ForEach(websites) { site in
                    WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: 2) {
                        HStack(spacing: StudyLockSpacing.xs) {
                            Image(systemName: "globe")
                                .foregroundStyle(StudyLockTheme.activeEmerald)
                            Text(site.domain)
                                .font(StudyLockTypography.monoCode)
                                .foregroundStyle(StudyLockTheme.primaryText)
                        }
                        Text("(\(site.effectiveSubdomainPolicy.badgeTitle))")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.tertiaryText)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var blockedEventsCard: some View {
        CardContainer(padding: StudyLockSpacing.md) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                Text("Recent App Guard Actions")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                ForEach(coordinator.restrictionEngine.blockedAppEvents.prefix(5)) { event in
                    HStack {
                        Image(systemName: "hand.raised.fill")
                            .foregroundStyle(StudyLockTheme.warningAmber)
                        Text("\(event.action): \(event.displayName)")
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Text(event.bundleIdentifier)
                            .font(StudyLockTypography.monoCode)
                            .foregroundStyle(StudyLockTheme.tertiaryText)
                        Spacer()
                        Text(event.timestamp.formatted(date: .omitted, time: .standard))
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.tertiaryText)
                    }
                }
            }
        }
    }

    private var sessionActionsCard: some View {
        CardContainer(padding: StudyLockSpacing.md) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                    sessionActionsInfo
                    Spacer(minLength: StudyLockSpacing.sm)
                    sessionCancelButton
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                    sessionActionsInfo
                    sessionCancelButton
                }
            }
        }
    }

    private var sessionActionsInfo: some View {
        HStack(alignment: .top, spacing: StudyLockSpacing.md) {
            Image(systemName: "shield.checkered")
                .font(.system(size: 16))
                .foregroundStyle(StudyLockTheme.primaryAccent)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text("Session & Environment Lifecycle")
                    .font(StudyLockTypography.bodyMedium)
                    .foregroundStyle(StudyLockTheme.primaryText)
                Text(
                    allowsEarlyCancellation
                        ? "Restrictions automatically deactivate and restore your environment when the timer finishes or if you cancel the session."
                        : "The selected restriction policy disables early cancellation in this view until the session timer completes."
                )
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var sessionCancelButton: some View {
        if allowsEarlyCancellation {
            Button("Cancel Session") {
                showingCancelConfirm = true
            }
            .buttonStyle(DestructiveActionButtonStyle())
        }
    }
}
