import SwiftUI

/// A keyboard-first layer over the whole app. It is intentionally not a
/// settings screen hidden in a menu: Cmd+K should feel like the fastest way
/// to move around StudyLock.
struct CommandPaletteView: View {
    @Bindable var coordinator: AppCoordinator
    @Binding var isPresented: Bool

    @State private var query = ""
    @State private var highlightedIndex = 0
    @FocusState private var searchFocused: Bool

    fileprivate struct Command: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let systemImage: String
        let shortcut: String?
        let keywords: String
        let action: () -> Void
    }

    private var commands: [Command] {
        var items: [Command] = []

        if coordinator.sessionEngine.hasActiveSession {
            items.append(Command(
                id: "active-session",
                title: "Return to active session",
                subtitle: "Back to your focus timer",
                systemImage: "timer",
                shortcut: "⌘3",
                keywords: "focus session timer locked"
            ) {
                coordinator.navigate(to: .activeSession)
            })
        } else if let environment = coordinator.activeOrSelectedEnvironment {
            for minutes in [25, 50, 90] {
                items.append(Command(
                    id: "quick-\(minutes)",
                    title: "Compose a \(minutes)-minute block",
                    subtitle: "\(environment.name) · review before locking in",
                    systemImage: "bolt.fill",
                    shortcut: nil,
                    keywords: "start quick focus session \(minutes) minutes \(environment.name)"
                ) {
                    coordinator.openNewSession(from: environment)
                    coordinator.sessionDraft.durationMinutes = minutes
                })
            }
        }

        let visible = Set(coordinator.visibleSidebarSections)

        if visible.contains(.dashboard) {
            items.append(Command(
                id: "dashboard",
                title: "Dashboard",
                subtitle: "Your focus cockpit",
                systemImage: "square.grid.2x2",
                shortcut: "⌘1",
                keywords: "home overview today focus"
            ) { coordinator.navigate(to: .dashboard) })
        }

        if visible.contains(.sessionSetup) {
            items.append(Command(
                id: "new-session",
                title: "New study session",
                subtitle: "Compose a focused block",
                systemImage: "plus.circle",
                shortcut: "⌘N",
                keywords: "new start study session timer"
            ) { coordinator.openNewSession() })
        }

        if visible.contains(.browser) {
            items.append(Command(
                id: "browser",
                title: "Study Browser",
                subtitle: "Allowed sites only while locked",
                systemImage: "globe",
                shortcut: "⌘4",
                keywords: "web browser internet research"
            ) { coordinator.navigate(to: .browser) })
        }

        if visible.contains(.environments) {
            items.append(Command(
                id: "environments",
                title: "Study environments",
                subtitle: "Edit your rules and allowed sites",
                systemImage: "square.stack.3d.up",
                shortcut: "⌘5",
                keywords: "environment allowlist apps websites"
            ) { coordinator.navigate(to: .environments) })
        }

        if visible.contains(.presets) {
            items.append(Command(
                id: "presets",
                title: "Session presets",
                subtitle: "Reusable ways to start",
                systemImage: "slider.horizontal.3",
                shortcut: "⌘6",
                keywords: "preset template strictness"
            ) { coordinator.navigate(to: .presets) })
        }

        if visible.contains(.history) {
            items.append(Command(
                id: "history",
                title: "History & insights",
                subtitle: "See how your focus is trending",
                systemImage: "clock.arrow.circlepath",
                shortcut: "⌘7",
                keywords: "history sessions stats insights chart"
            ) { coordinator.navigate(to: .history) })
        }

        if visible.contains(.settings) {
            items.append(Command(
                id: "settings",
                title: "Settings",
                subtitle: "Protection, appearance, and defaults",
                systemImage: "gearshape",
                shortcut: "⌘8",
                keywords: "settings preferences guardian protection"
            ) { coordinator.navigate(to: .settings) })
        }

        return items
    }

    private var filteredCommands: [Command] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return commands }
        return commands.filter { command in
            command.title.localizedCaseInsensitiveContains(needle)
                || command.subtitle.localizedCaseInsensitiveContains(needle)
                || command.keywords.localizedCaseInsensitiveContains(needle)
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.34)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            panel
                .padding(.horizontal, 32)
                .padding(.top, 92)
                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
        }
        .onExitCommand { dismiss() }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            searchField

            Divider()
                .overlay(StudyLockTheme.hairlineBorder)

            if filteredCommands.isEmpty {
                emptyResult
            } else {
                resultList
            }

            paletteFooter
        }
        .frame(maxWidth: 620)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(StudyLockTheme.elevatedSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.28), radius: 36, x: 0, y: 18)
        .onAppear {
            query = ""
            highlightedIndex = 0
            searchFocused = true
        }
    }

    private var searchField: some View {
        HStack(spacing: StudyLockSpacing.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(StudyLockTheme.secondaryText)

            TextField("Search commands, sessions, and settings", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .regular))
                .focused($searchFocused)
                .onSubmit { run(filteredCommands[safe: highlightedIndex]) }
                .onKeyPress(.downArrow) {
                    moveHighlight(1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    moveHighlight(-1)
                    return .handled
                }

            Text("ESC")
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(StudyLockTheme.tertiaryText)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(StudyLockTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 5))
        }
        .padding(.horizontal, StudyLockSpacing.lg)
        .padding(.vertical, StudyLockSpacing.md)
        .onChange(of: query) { _, _ in
            highlightedIndex = 0
        }
    }

    private var resultList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(filteredCommands.enumerated()), id: \.element.id) { index, command in
                        CommandRow(
                            command: command,
                            isHighlighted: index == highlightedIndex
                        ) {
                            run(command)
                        }
                        .id(command.id)
                        .onHover { hovering in
                            if hovering { highlightedIndex = index }
                        }
                    }
                }
                .padding(StudyLockSpacing.xs)
            }
            .frame(maxHeight: 390)
            .onChange(of: highlightedIndex) { _, newValue in
                guard filteredCommands.indices.contains(newValue) else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(filteredCommands[newValue].id, anchor: .center)
                }
            }
        }
    }

    private var emptyResult: some View {
        VStack(spacing: StudyLockSpacing.sm) {
            Image(systemName: "command")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(StudyLockTheme.tertiaryText)
            Text("No matching commands")
                .font(StudyLockTypography.bodyMedium)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text("Try “session”, “browser”, or “settings”.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    private var paletteFooter: some View {
        HStack(spacing: StudyLockSpacing.md) {
            Label("↑↓ Navigate", systemImage: "arrow.up.arrow.down")
            Label("↵ Open", systemImage: "return")
            Spacer()
            Text("STUDYLOCK QUICK OPEN")
                .font(.system(size: 9, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(StudyLockTheme.tertiaryText)
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(StudyLockTheme.secondaryText)
        .padding(.horizontal, StudyLockSpacing.lg)
        .padding(.vertical, StudyLockSpacing.sm)
        .background(StudyLockTheme.subtleSurface.opacity(0.45))
    }

    private func moveHighlight(_ delta: Int) {
        guard !filteredCommands.isEmpty else { return }
        let count = filteredCommands.count
        highlightedIndex = (highlightedIndex + delta + count) % count
    }

    private func run(_ command: Command?) {
        guard let command else { return }
        isPresented = false
        command.action()
    }

    private func dismiss() {
        isPresented = false
    }
}

private struct CommandRow: View {
    let command: CommandPaletteView.Command
    let isHighlighted: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: StudyLockSpacing.sm) {
                Image(systemName: command.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isHighlighted ? StudyLockTheme.accentForeground : StudyLockTheme.accentText)
                    .frame(width: 30, height: 30)
                    .background(
                        (isHighlighted ? StudyLockTheme.primaryAccent : StudyLockTheme.accentSelection),
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(command.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text(command.subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }

                Spacer(minLength: StudyLockSpacing.sm)

                if let shortcut = command.shortcut {
                    Text(shortcut)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(StudyLockTheme.tertiaryText)
                }
            }
            .padding(.horizontal, StudyLockSpacing.sm)
            .padding(.vertical, StudyLockSpacing.xs)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHighlighted ? StudyLockTheme.accentSelection : (isHovered ? StudyLockTheme.subtleSurface.opacity(0.6) : .clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
