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

    private var cardGridColumns: [GridItem] {
        ResponsiveGridMetrics.cardAdaptiveColumns
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning."
        case 12..<17: return "Good afternoon."
        case 17..<22: return "Good evening."
        default: return "Still up?"
        }
    }

    private var todayLabel: String {
        Date().formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    private var weeklySeconds: TimeInterval {
        lastSevenDays.reduce(0) { $0 + $1.seconds }
    }

    private var currentStreak: Int {
        guard !lastSevenDays.isEmpty else { return 0 }
        var index = lastSevenDays.count - 1
        if lastSevenDays[index].seconds <= 0 { index -= 1 }
        var streak = 0
        while index >= 0 && lastSevenDays[index].seconds > 0 {
            streak += 1
            index -= 1
        }
        return streak
    }

    private var lastSevenDays: [DashboardDay] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let finished = sessions.filter { session in
            guard session.endedAt != nil else { return false }
            return session.endReason != .cancelledBeforeStart
        }

        return (0..<7).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let seconds = finished.reduce(0.0) { partial, session in
                guard let endedAt = session.endedAt, calendar.isDate(endedAt, inSameDayAs: date) else {
                    return partial
                }
                return partial + session.actualFocusedSeconds
            }
            return DashboardDay(date: date, seconds: seconds, isToday: offset == 0)
        }
    }

    private var bestDay: DashboardDay? {
        lastSevenDays.max { $0.seconds < $1.seconds }.flatMap { $0.seconds > 0 ? $0 : nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            headerSection
            focusHero
            insightRow
            spacesSection
            if !presets.isEmpty { presetsSection }
            recentSessionsSection
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        PageHeader(
            "Focus cockpit",
            title: greeting,
            subtitle: "\(todayLabel) · A clear view of where your attention has been going."
        ) {
            Button {
                coordinator.openNewSession(preferences: preferencesList.first)
            } label: {
                Label("New study session", systemImage: "plus")
            }
            .buttonStyle(PrimaryActionButtonStyle())
            .disabled(!coordinator.currentState.isConfigurationEditable)
            .help("Compose a new focused session (⌘N)")
        }
    }

    // MARK: - Hero

    private var focusHero: some View {
        ZStack(alignment: .topLeading) {
            heroBackdrop

            VStack(alignment: .leading, spacing: 22) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 32) {
                        heroCopy
                        Spacer(minLength: 20)
                        heroRing
                    }

                    VStack(alignment: .leading, spacing: 22) {
                        heroCopy
                        heroRing
                    }
                }

                Rectangle()
                    .fill(Color.white.opacity(0.09))
                    .frame(height: 1)

                heroStats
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

    private var heroBackdrop: some View {
        ZStack {
            LinearGradient(
                colors: [
                    StudyLockTheme.sidebarBackground,
                    Color(red: 0.075, green: 0.082, blue: 0.092)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(StudyLockTheme.primaryAccent.opacity(0.24))
                .frame(width: 300, height: 300)
                .blur(radius: 80)
                .offset(x: 280, y: -110)

            Circle()
                .fill(StudyLockTheme.activeEmerald.opacity(0.09))
                .frame(width: 260, height: 260)
                .blur(radius: 75)
                .offset(x: -250, y: 180)

            LinearGradient(
                colors: [.white.opacity(0.035), .clear],
                startPoint: .top,
                endPoint: .center
            )
        }
    }

    @ViewBuilder
    private var heroCopy: some View {
        if let activeSession = coordinator.sessionEngine.activeSession,
           coordinator.sessionEngine.hasActiveSession {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    PulsingStatusDot(color: StudyLockTheme.activeEmerald)
                    Text("SESSION IN PROGRESS")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.5)
                        .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
                }

                Text(activeSession.name)
                    .font(.system(size: 21, weight: .semibold, design: .serif))
                    .foregroundStyle(StudyLockTheme.sidebarText)
                    .lineLimit(2)

                Text(DurationFormatting.countdownString(for: coordinator.sessionEngine.remainingSeconds))
                    .font(.system(size: 58, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(StudyLockTheme.sidebarText)
                    .accessibilityLabel("Remaining session time")
                    .accessibilityValue(DurationFormatting.countdownString(for: coordinator.sessionEngine.remainingSeconds))

                Text(activeSession.goal.isEmpty ? "Stay with the work. You are already here." : activeSession.goal)
                    .font(.system(size: 12.5))
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 9) {
                    heroButton("Return to focus", icon: "arrow.up.right", isPrimary: true) {
                        coordinator.navigate(to: .activeSession)
                    }
                    heroButton("Study browser", icon: "globe", isPrimary: false) {
                        coordinator.openStudyBrowser()
                    }
                }
                .padding(.top, 5)
            }
        } else {
            VStack(alignment: .leading, spacing: 9) {
                Text("TODAY’S FOCUS")
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(1.5)
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText)

                Text(todayStudyText)
                    .font(.system(size: 54, weight: .semibold, design: .serif))
                    .foregroundStyle(StudyLockTheme.sidebarText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Text(idleSubtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 9) {
                    heroButton("Set up 25 minutes", icon: "play.fill", isPrimary: true) {
                        composeQuickFocus(minutes: 25)
                    }
                    heroButton("Compose a session", icon: "slider.horizontal.3", isPrimary: false) {
                        coordinator.openNewSession(preferences: preferencesList.first)
                    }
                }
                .padding(.top, 5)
            }
        }
    }

    private var idleSubtitle: String {
        let environment = coordinator.activeOrSelectedEnvironment?.name ?? "Choose an environment"
        if metrics.todayCompletedCount == 0 && metrics.todayStudySeconds == 0 {
            return "A clean slate. \(environment) is ready when you are."
        }
        let completed = metrics.todayCompletedCount == 1 ? "1 session" : "\(metrics.todayCompletedCount) sessions"
        return "\(completed) completed today · \(environment)"
    }

    private var heroRingProgress: Double {
        if coordinator.sessionEngine.hasActiveSession {
            return coordinator.sessionEngine.progress
        }
        guard weeklySeconds > 0 else { return 0 }
        return metrics.todayStudySeconds / weeklySeconds
    }

    private var heroRingValue: String {
        if coordinator.sessionEngine.hasActiveSession {
            return "\(Int((coordinator.sessionEngine.progress * 100).rounded()))%"
        }
        return DurationFormatting.humanDuration(seconds: weeklySeconds)
    }

    private var heroRingLabel: String {
        coordinator.sessionEngine.hasActiveSession ? "complete" : "this week"
    }

    private var heroRing: some View {
        ZStack {
            FocusRing(
                progress: heroRingProgress,
                lineWidth: 11,
                tint: StudyLockTheme.primaryAccent,
                track: Color.white.opacity(0.10)
            )

            VStack(spacing: 3) {
                Text(heroRingValue)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(StudyLockTheme.sidebarText)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text(heroRingLabel.uppercased())
                    .font(.system(size: 8, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
            }
            .frame(maxWidth: 112)
        }
        .frame(width: 158, height: 158)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(coordinator.sessionEngine.hasActiveSession ? "Session progress" : "Focus this week")
    }

    private var heroStats: some View {
        HStack(alignment: .top, spacing: 30) {
            heroStat(
                label: "CURRENT STREAK",
                value: currentStreak == 1 ? "1 day" : "\(currentStreak) days",
                icon: "flame.fill"
            )
            heroStat(
                label: "COMPLETED",
                value: "\(metrics.totalCompletedCount)",
                icon: "checkmark.circle.fill"
            )
            heroStat(
                label: "ALL-TIME FOCUS",
                value: DurationFormatting.humanDuration(seconds: metrics.totalStudySeconds),
                icon: "hourglass"
            )
            Spacer(minLength: 0)
        }
    }

    private func heroStat(label: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(StudyLockTheme.primaryAccent)
                Text(label)
                    .font(.system(size: 8.5, weight: .semibold))
                    .tracking(1.1)
                    .foregroundStyle(StudyLockTheme.sidebarSecondaryText)
            }
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(StudyLockTheme.sidebarText)
        }
    }

    // MARK: - Insights

    private var insightRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                rhythmCard
                    .frame(maxWidth: .infinity)
                protectionColumn
                    .frame(width: 350)
            }

            VStack(alignment: .leading, spacing: 16) {
                rhythmCard
                protectionColumn
            }
        }
    }

    private var rhythmCard: some View {
        CardContainer(padding: 20) {
            VStack(alignment: .leading, spacing: 16) {
                SectionHeading(
                    title: "Seven-day rhythm",
                    subtitle: "Focused minutes, including sessions ended early.",
                    actionTitle: "History",
                    action: { coordinator.navigate(to: .history) }
                )

                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(lastSevenDays) { day in
                        rhythmBar(day)
                    }
                }
                .frame(height: 122, alignment: .bottom)

                HStack(spacing: StudyLockSpacing.sm) {
                    if let bestDay {
                        Label(
                            "\(bestDay.date.formatted(.dateTime.weekday(.abbreviated))) · \(DurationFormatting.humanDuration(seconds: bestDay.seconds))",
                            systemImage: "arrow.up.right"
                        )
                    } else {
                        Label("No focus logged this week yet", systemImage: "leaf")
                    }
                    Spacer(minLength: 4)
                    Text("Avg \(DurationFormatting.humanDuration(seconds: weeklySeconds / 7))/day")
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(StudyLockTheme.tertiaryText)
            }
        }
    }

    private func rhythmBar(_ day: DashboardDay) -> some View {
        let maxSeconds = max(lastSevenDays.map(\.seconds).max() ?? 0, 1)
        let height = day.seconds > 0
            ? max(7, CGFloat(day.seconds / maxSeconds) * 92)
            : 5

        return VStack(spacing: 7) {
            Spacer(minLength: 0)

            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(
                    day.isToday
                        ? AnyShapeStyle(LinearGradient(
                            colors: [StudyLockTheme.primaryAccent, StudyLockTheme.primaryAccent.opacity(0.62)],
                            startPoint: .top,
                            endPoint: .bottom
                        ))
                        : AnyShapeStyle(StudyLockTheme.primaryAccent.opacity(day.seconds > 0 ? 0.32 : 0.10))
                )
                .frame(height: height)

            Text(day.date.formatted(.dateTime.weekday(.narrow)))
                .font(.system(size: 9.5, weight: day.isToday ? .bold : .medium))
                .foregroundStyle(day.isToday ? StudyLockTheme.accentText : StudyLockTheme.tertiaryText)
        }
        .frame(maxWidth: .infinity)
        .help("\(day.date.formatted(.dateTime.weekday(.wide))) · \(DurationFormatting.humanDuration(seconds: day.seconds)) focused")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.date.formatted(.dateTime.weekday(.wide)))")
        .accessibilityValue(DurationFormatting.humanDuration(seconds: day.seconds))
    }

    private var protectionColumn: some View {
        RestrictionStatusCard(
            summary: coordinator.restrictionEngine.statusSummary(
                for: coordinator.isSessionLocked
                    ? coordinator.sessionEngine.activeEnvironmentSnapshot?.restrictionPolicy
                    : coordinator.activeOrSelectedEnvironment?.restrictionPolicy
            ),
            actionTitle: restrictionActionTitle,
            action: restrictionAction
        )
    }

    private var restrictionActionTitle: String? {
        if coordinator.canRetryRestrictionCleanup { return "Retry Cleanup" }
        if coordinator.restrictionEngine.authorizationManager.appGuardAuthorization != .authorized {
            return "Manage Permissions"
        }
        return nil
    }

    private var restrictionAction: (() -> Void)? {
        if coordinator.canRetryRestrictionCleanup {
            return { coordinator.retryPendingRestrictionCleanup() }
        }
        if coordinator.restrictionEngine.authorizationManager.appGuardAuthorization != .authorized {
            return { coordinator.navigate(to: .settings) }
        }
        return nil
    }

    // MARK: - Spaces

    private var spacesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(
                title: "Your spaces",
                subtitle: "Each environment is a set of rules you trust.",
                actionTitle: "Manage spaces",
                action: { coordinator.navigate(to: .environments) }
            )

            if coordinator.environments.isEmpty {
                CardContainer(padding: 18) {
                    EmptyStateView(
                        title: "No environments yet",
                        message: "Create a space with its own allowlist and restriction policy. It will appear here for one-click sessions.",
                        systemImage: "square.stack.3d.up",
                        actionTitle: "Create an environment",
                        action: { coordinator.navigate(to: .environments) }
                    )
                }
            } else {
                LazyVGrid(columns: cardGridColumns, spacing: 14) {
                    ForEach(coordinator.environments.prefix(3)) { env in
                        spaceCard(env)
                    }
                }
            }
        }
    }

    private func spaceCard(_ env: StudyEnvironmentConfiguration) -> some View {
        CardContainer(
            padding: 16,
            fillHeight: true,
            isHighlighted: coordinator.selectedEnvironmentID == env.id
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    IconTile(systemName: "square.stack.3d.up", tint: StudyLockTheme.primaryAccent, size: 34)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(env.name)
                            .font(StudyLockTypography.cardTitle)
                            .foregroundStyle(StudyLockTheme.primaryText)
                            .lineLimit(2)
                        Text(env.restrictionPolicy.preset.shortLabel)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(StudyLockTheme.tertiaryText)
                    }

                    Spacer(minLength: 0)

                    if env.isDefault {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(StudyLockTheme.accentText)
                            .help("Default environment")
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

                HStack(spacing: 12) {
                    Label("\(env.allowedApplications.count) apps", systemImage: "app.badge.checkmark")
                    Label("\(env.allowedWebsites.count) sites", systemImage: "globe")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(StudyLockTheme.tertiaryText)

                Button {
                    coordinator.openNewSession(from: env, preferences: preferencesList.first)
                } label: {
                    HStack {
                        Text("Use this space")
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(SecondaryActionButtonStyle())
                .disabled(!coordinator.currentState.isConfigurationEditable)
            }
        }
    }

    // MARK: - Presets

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(
                title: "Reusable rituals",
                subtitle: "Your saved presets, ready to start again.",
                actionTitle: "Manage presets",
                action: { coordinator.navigate(to: .presets) }
            )

            LazyVGrid(columns: cardGridColumns, spacing: 14) {
                ForEach(presets.prefix(3)) { preset in
                    CardContainer(padding: 16, fillHeight: true) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .top, spacing: 10) {
                                IconTile(systemName: "slider.horizontal.3", tint: StudyLockTheme.activeEmerald, size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.name)
                                        .font(StudyLockTypography.cardTitle)
                                        .foregroundStyle(StudyLockTheme.primaryText)
                                        .lineLimit(2)
                                    Text("\(preset.durationMinutes) min · \(preset.strictness.shortLabel)")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(StudyLockTheme.tertiaryText)
                                }
                                Spacer(minLength: 0)
                            }

                            if !preset.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(preset.summary)
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.secondaryText)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 0)

                            Button {
                                coordinator.openNewSession(from: preset, preferences: preferencesList.first)
                            } label: {
                                HStack {
                                    Text("Start this ritual")
                                    Spacer(minLength: 0)
                                    Image(systemName: "arrow.right")
                                }
                            }
                            .buttonStyle(SecondaryActionButtonStyle())
                            .disabled(!coordinator.currentState.isConfigurationEditable)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Recent

    private var recentSessionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(
                title: "Recent sessions",
                subtitle: "The last few blocks, with the honest numbers.",
                actionTitle: "View all",
                action: { coordinator.navigate(to: .history) }
            )

            CardContainer(padding: 8) {
                if sessions.isEmpty {
                    EmptyStateView(
                        title: "No sessions yet",
                        message: "Your first focused block will show up here. Start with 25 minutes — that is enough to begin.",
                        systemImage: "clock.badge.checkmark",
                        actionTitle: "Compose a session",
                        action: {
                            coordinator.openNewSession(preferences: preferencesList.first)
                        }
                    )
                    .padding(12)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(sessions.prefix(5).enumerated()), id: \.element.sessionID) { index, session in
                            recentSessionRow(session)
                            if index < min(5, sessions.count) - 1 {
                                Divider()
                                    .overlay(StudyLockTheme.hairlineBorder)
                                    .padding(.leading, 50)
                            }
                        }
                    }
                }
            }
        }
    }

    private func recentSessionRow(_ session: StudySessionRecord) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle()
                    .fill(sessionTint(session).opacity(0.12))
                    .frame(width: 34, height: 34)
                Image(systemName: sessionIcon(session))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(sessionTint(session))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(session.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(StudyLockTheme.primaryText)
                    .lineLimit(1)
                Text(recentSessionSubtitle(for: session))
                    .font(.system(size: 10.5))
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            StatusBadge.forSession(session)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private func sessionTint(_ session: StudySessionRecord) -> Color {
        if session.state.isLocked && session.endedAt == nil { return StudyLockTheme.primaryAccent }
        switch session.endReason {
        case .completedNormally, .recoveredExpired: return StudyLockTheme.activeEmerald
        case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledByUser: return StudyLockTheme.warningAmber
        default: return StudyLockTheme.tertiaryText
        }
    }

    private func sessionIcon(_ session: StudySessionRecord) -> String {
        if session.state.isLocked && session.endedAt == nil { return "timer" }
        switch session.endReason {
        case .completedNormally, .recoveredExpired: return "checkmark"
        case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledByUser: return "flag"
        default: return "clock"
        }
    }

    private func recentSessionSubtitle(for session: StudySessionRecord) -> String {
        let planned = DurationFormatting.humanDuration(seconds: session.durationSeconds)
        let focused = DurationFormatting.humanDuration(seconds: session.actualFocusedSeconds)
        let date = (session.startedAt ?? session.createdAt).formatted(date: .abbreviated, time: .shortened)
        if session.state.isLocked && session.endedAt == nil {
            return "In progress · planned \(planned)"
        }
        return "\(focused) focused of \(planned) · \(date)"
    }

    // MARK: - Helpers

    private var todayStudyText: String {
        metrics.todayStudySeconds > 0
            ? DurationFormatting.humanDuration(seconds: metrics.todayStudySeconds)
            : "0m"
    }

    private func composeQuickFocus(minutes: Int) {
        coordinator.openNewSession(preferences: preferencesList.first)
        coordinator.sessionDraft.durationMinutes = minutes
    }

    private func heroButton(
        _ title: String,
        icon: String,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HeroActionButton(title: title, systemImage: icon, isPrimary: isPrimary, action: action)
    }
}

private struct DashboardDay: Identifiable {
    let date: Date
    let seconds: TimeInterval
    let isToday: Bool
    var id: Date { date }
}

private struct HeroActionButton: View {
    let title: String
    let systemImage: String
    let isPrimary: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 9.5, weight: .bold))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(isPrimary ? StudyLockTheme.accentForeground : StudyLockTheme.sidebarText)
            .padding(.horizontal, 12)
            .frame(height: 33)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isPrimary
                            ? StudyLockTheme.primaryAccent.opacity(isHovered ? 0.9 : 1)
                            : Color.white.opacity(isHovered ? 0.13 : 0.07)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isPrimary ? Color.white.opacity(0.12) : Color.white.opacity(0.10), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}
