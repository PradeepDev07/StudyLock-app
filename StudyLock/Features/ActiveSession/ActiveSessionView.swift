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
                PageHeader(
                    "Live focus",
                    title: "No session is running.",
                    subtitle: "When a session starts, this becomes a quiet, full-attention timer."
                )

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
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(
                "Live focus",
                title: session.name,
                subtitle: session.goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "One block. One screen. Everything else can wait."
                    : session.goal
            ) {
                WrappingFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                    StatusBadge(
                        title: engine.integrityStatus.displayTitle,
                        systemImage: integrityBadgeIcon,
                        tone: integrityBadgeTone
                    )
                    if let snapshot {
                        StatusBadge(
                            title: snapshot.environmentName,
                            systemImage: "square.stack.3d.up.fill",
                            tone: .brand
                        )
                    }
                    Button {
                        coordinator.openStudyBrowser()
                    } label: {
                        Label("Study browser", systemImage: "globe")
                    }
                    .buttonStyle(PrimaryActionButtonStyle())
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

            focusStage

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

    private var focusStage: some View {
        ZStack(alignment: .topLeading) {
            focusStageBackdrop

            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 8) {
                    PulsingStatusDot(color: StudyLockTheme.activeEmerald)
                    Text("SESSION IN PROGRESS")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.5)
                        .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
                    Spacer(minLength: 8)
                    Label("Ends \(plannedEndText)", systemImage: "flag.checkered")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 36) {
                        stageRing
                        stageTimer
                        Spacer(minLength: 0)
                    }
                    .frame(minWidth: 580)

                    VStack(alignment: .leading, spacing: 24) {
                        stageRing
                        stageTimer
                    }
                }

                Rectangle()
                    .fill(Color.white.opacity(0.09))
                    .frame(height: 1)

                HStack(alignment: .top, spacing: 32) {
                    stageStat(label: "STARTED", value: startedAtText, icon: "play.fill")
                    stageStat(label: "PLANNED END", value: plannedEndText, icon: "flag.fill")
                    stageStat(
                        label: "POLICY",
                        value: snapshot?.restrictionPolicy.preset.shortLabel ?? session.strictness.shortLabel,
                        icon: "shield.lefthalf.filled"
                    )
                    Spacer(minLength: 0)
                }
            }
            .padding(26)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 24, x: 0, y: 12)
    }

    private var focusStageBackdrop: some View {
        ZStack {
            LinearGradient(
                colors: [
                    StudyLockTheme.sidebarBackground,
                    Color(red: 0.07, green: 0.078, blue: 0.088)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(StudyLockTheme.primaryAccent.opacity(0.22))
                .frame(width: 340, height: 340)
                .blur(radius: 90)
                .offset(x: 300, y: -120)

            Circle()
                .fill(StudyLockTheme.activeEmerald.opacity(0.08))
                .frame(width: 280, height: 280)
                .blur(radius: 80)
                .offset(x: -280, y: 190)
        }
    }

    private var stageRing: some View {
        ZStack {
            FocusRing(
                progress: engine.progress,
                lineWidth: 13,
                tint: StudyLockTheme.primaryAccent,
                track: Color.white.opacity(0.10)
            )

            VStack(spacing: 4) {
                Text("\(Int((engine.progress * 100).rounded()))%")
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(StudyLockTheme.sidebarText)
                Text("COMPLETE")
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(1.3)
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
            }
        }
        .frame(width: 176, height: 176)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Session progress")
        .accessibilityValue("\(Int((engine.progress * 100).rounded())) percent")
    }

    private var stageTimer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("REMAINING")
                .font(.system(size: 9, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(StudyLockTheme.sidebarSecondaryText)

            Text(DurationFormatting.countdownString(for: engine.remainingSeconds))
                .font(.system(size: 60, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(StudyLockTheme.sidebarText)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityLabel("Remaining time")
                .accessibilityValue(DurationFormatting.countdownString(for: engine.remainingSeconds))

            Text("The lock is doing its job. Stay with the work.")
                .font(.system(size: 12))
                .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stageStat(label: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(StudyLockTheme.primaryAccent)
                Text(label)
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(1.1)
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
            }
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(StudyLockTheme.sidebarText)
                .lineLimit(1)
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
