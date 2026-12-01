import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SessionSetupView: View {
    @Bindable var coordinator: AppCoordinator
    @Environment(\.modelContext) private var modelContext

    @State private var newWebsiteDomain = ""
    @State private var includeSubdomains = true
    @State private var websiteValidationError: String?
    @State private var customDurationText = ""
    @State private var customPresetSavedNotice: String?
    @State private var showingDeveloperTesting = false

    private let durationPresets = [25, 45, 60, 90, 120]

    private var isEditable: Bool {
        coordinator.currentState.isConfigurationEditable
    }

    private var customDurationParseError: String? {
        let trimmed = customDurationText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "Duration must be between \(SessionConfigurationDraft.minimumDurationMinutes) and \(SessionConfigurationDraft.maximumDurationMinutes) minutes."
        }
        guard Int(trimmed) != nil else {
            return "Custom duration must be a whole number of minutes."
        }
        return nil
    }

    private var validationErrors: [String] {
        var errors = coordinator.sessionDraft.validationErrors()
        if let parseError = customDurationParseError {
            errors.append(parseError)
        }
        return errors
    }

    private var devOverrideValidationErrors: [String] {
        coordinator.sessionDraft.validationErrors(bypassDurationRange: true)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            headerBar

            if !isEditable {
                CardContainer(padding: StudyLockSpacing.md) {
                    Label(
                        "Configuration is read-only while a session is locked.",
                        systemImage: "lock.fill"
                    )
                    .font(StudyLockTypography.bodyMedium)
                    .foregroundStyle(StudyLockTheme.warningAmber)
                }
            }

            sessionBasicsCard

            strictnessCard

            allowedApplicationsCard

            allowedWebsitesCard

            sessionSummaryCard

            developerTestingCard

            actionFooterCard
        }
        .onAppear {
            customDurationText = "\(coordinator.sessionDraft.durationMinutes)"
        }
        .onChange(of: coordinator.sessionDraft.durationMinutes) { _, newValue in
            let expected = "\(newValue)"
            if Int(customDurationText.trimmingCharacters(in: .whitespacesAndNewlines)) != newValue {
                customDurationText = expected
            }
        }
        .onChange(of: coordinator.sessionDraft.hasScheduledStart) { _, isEnabled in
            if isEnabled && coordinator.sessionDraft.scheduledStartAt <= Date() {
                coordinator.sessionDraft.scheduledStartAt = Date().addingTimeInterval(300)
            }
        }
        .alert(
            "Preset Saved",
            isPresented: Binding(
                get: { customPresetSavedNotice != nil },
                set: { if !$0 { customPresetSavedNotice = nil } }
            )
        ) {
            Button("OK") { customPresetSavedNotice = nil }
        } message: {
            Text(customPresetSavedNotice ?? "")
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                Text("Configure Study Session")
                    .font(StudyLockTypography.pageTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                if let presetName = coordinator.sessionDraft.sourcePresetName {
                    Text("Based on preset: \(presetName)")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.primaryAccent)
                } else {
                    Text("Define duration, strictness, allowed apps, and allowed study domains.")
                        .font(StudyLockTypography.body)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
            }
            Spacer()

            Button("Cancel") {
                coordinator.cancelConfiguration()
            }
            .buttonStyle(SecondaryActionButtonStyle())
            .disabled(!isEditable)
        }
    }

    private var sessionBasicsCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                Text("Session Details")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                    Text("Session Name")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                    TextField("e.g., LeetCode Graph Problems", text: $coordinator.sessionDraft.name)
                        .textFieldStyle(.roundedBorder)
                        .disabled(!isEditable)
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                    Text("Session Goal (Optional)")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                    TextField("e.g., Complete 4 medium graph problems without external tabs", text: $coordinator.sessionDraft.goal)
                        .textFieldStyle(.roundedBorder)
                        .disabled(!isEditable)
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                    Text("Duration")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)

                    HStack(spacing: StudyLockSpacing.xs) {
                        ForEach(durationPresets, id: \.self) { minutes in
                            let selected = coordinator.sessionDraft.durationMinutes == minutes
                            Button("\(minutes) min") {
                                coordinator.sessionDraft.durationMinutes = minutes
                                customDurationText = "\(minutes)"
                            }
                            .buttonStyle(.plain)
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(selected ? .white : StudyLockTheme.primaryText)
                            .padding(.horizontal, StudyLockSpacing.sm)
                            .padding(.vertical, StudyLockSpacing.xs)
                            .background(
                                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                                    .fill(selected ? StudyLockTheme.primaryAccent : StudyLockTheme.subtleSurface)
                            )
                            .disabled(!isEditable)
                        }

                        Spacer()

                        HStack(spacing: StudyLockSpacing.xs) {
                            Text("Custom (min):")
                                .font(StudyLockTypography.caption)
                                .foregroundStyle(StudyLockTheme.secondaryText)

                            TextField("60", text: $customDurationText)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 68)
                                .disabled(!isEditable)
                                .onChange(of: customDurationText) { _, newText in
                                    let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if let parsed = Int(trimmed) {
                                        coordinator.sessionDraft.durationMinutes = parsed
                                    }
                                }

                            Stepper(
                                "",
                                value: $coordinator.sessionDraft.durationMinutes,
                                in: SessionConfigurationDraft.minimumDurationMinutes...SessionConfigurationDraft.maximumDurationMinutes,
                                step: 5
                            )
                            .labelsHidden()
                            .disabled(!isEditable)
                        }
                    }
                }

                Divider()

                Toggle(isOn: $coordinator.sessionDraft.hasScheduledStart) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Schedule Future Start (Optional)")
                            .font(StudyLockTypography.bodyMedium)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Text("Specify an upcoming start time before the lock engages.")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }
                }
                .disabled(!isEditable)

                if coordinator.sessionDraft.hasScheduledStart {
                    DatePicker(
                        "Scheduled Start",
                        selection: $coordinator.sessionDraft.scheduledStartAt,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .disabled(!isEditable)

                    Text("Note: In Phase 2, clicking Start Study Session begins the session immediately using the current timestamp.")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.tertiaryText)
                }
            }
        }
    }

    private var strictnessCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                Text("Strictness Level")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                HStack(spacing: StudyLockSpacing.md) {
                    ForEach(StrictnessLevel.allCases) { level in
                        let isSelected = coordinator.sessionDraft.strictness == level
                        Button {
                            coordinator.sessionDraft.strictness = level
                        } label: {
                            VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                                HStack {
                                    Label(level.title, systemImage: level.systemImage)
                                        .font(StudyLockTypography.cardTitle)
                                        .foregroundStyle(StudyLockTheme.primaryText)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(StudyLockTheme.primaryAccent)
                                    }
                                }
                                Text(level.summary)
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.secondaryText)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(StudyLockSpacing.md)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                                    .fill(isSelected ? StudyLockTheme.primaryAccent.opacity(0.08) : StudyLockTheme.subtleSurface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                                    .stroke(isSelected ? StudyLockTheme.primaryAccent : StudyLockTheme.hairlineBorder, lineWidth: isSelected ? 1.5 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!isEditable)
                    }
                }
            }
        }
    }

    private var allowedApplicationsCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Allowed Applications")
                            .font(StudyLockTypography.sectionTitle)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Text("StudyLock is always permitted. External browsers (Safari, Chrome, Firefox, Comet, Arc, Brave) are blocked by default unless explicitly added.")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.secondaryText)
                    }
                    Spacer()

                    Button {
                        pickApplicationFromDisk()
                    } label: {
                        Label("Add App...", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                    .disabled(!isEditable)
                }

                HStack(spacing: StudyLockSpacing.xs) {
                    Text("Quick add:")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.tertiaryText)

                    quickAddAppButton(bundleID: "com.microsoft.VSCode", name: "Visual Studio Code", path: "/Applications/Visual Studio Code.app")
                    quickAddAppButton(bundleID: "com.apple.Terminal", name: "Terminal", path: "/System/Applications/Utilities/Terminal.app")
                    quickAddAppButton(bundleID: "com.apple.Notes", name: "Notes", path: "/System/Applications/Notes.app")
                }

                if coordinator.sessionDraft.allowedApplications.isEmpty {
                    Text("No extra apps added. Only StudyLock and its built-in browser will be allowed.")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.tertiaryText)
                        .padding(.vertical, StudyLockSpacing.xs)
                } else {
                    VStack(spacing: StudyLockSpacing.xs) {
                        ForEach(coordinator.sessionDraft.allowedApplications) { app in
                            HStack {
                                Image(systemName: app.isBrowser ? "globe" : "app.fill")
                                    .foregroundStyle(app.isBrowser ? StudyLockTheme.warningAmber : StudyLockTheme.primaryAccent)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(app.displayName)
                                        .font(StudyLockTypography.bodyMedium)
                                        .foregroundStyle(StudyLockTheme.primaryText)
                                    Text(app.bundleIdentifier)
                                        .font(StudyLockTypography.monoCode)
                                        .foregroundStyle(StudyLockTheme.tertiaryText)
                                }
                                Spacer()
                                if app.isBrowser {
                                    StatusBadge(title: "External Browser", systemImage: "exclamationmark.triangle", tone: .warning)
                                }
                                Button(role: .destructive) {
                                    coordinator.sessionDraft.allowedApplications.removeAll { $0.id == app.id }
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(StudyLockTheme.dangerCrimson)
                                .disabled(!isEditable)
                            }
                            .padding(.vertical, StudyLockSpacing.xxs)
                        }
                    }
                }
            }
        }
    }

    private var allowedWebsitesCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allowed Websites (Built-in Browser)")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text("Enforced inside StudyLock's native WKWebView browser (Phase 3). All unapproved domains, redirects, and popups are blocked.")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }

                HStack(spacing: StudyLockSpacing.xs) {
                    TextField("Enter domain (e.g., leetcode.com)", text: $newWebsiteDomain)
                        .textFieldStyle(.roundedBorder)
                        .disabled(!isEditable)
                        .onChange(of: newWebsiteDomain) { _, _ in
                            websiteValidationError = nil
                        }
                        .onSubmit(addWebsiteFromInput)

                    Toggle("Include subdomains", isOn: $includeSubdomains)
                        .toggleStyle(.checkbox)
                        .font(StudyLockTypography.caption)
                        .disabled(!isEditable)

                    Button("Add Domain", action: addWebsiteFromInput)
                        .buttonStyle(SecondaryActionButtonStyle())
                        .disabled(!isEditable || !AllowedWebsiteEntry.isValidDomain(newWebsiteDomain))
                }

                if let websiteValidationError {
                    Label(websiteValidationError, systemImage: "exclamationmark.circle.fill")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.dangerCrimson)
                }

                HStack(spacing: StudyLockSpacing.xs) {
                    Text("Suggestions:")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.tertiaryText)
                    ForEach(["github.com", "docs.github.com", "developer.mozilla.org", "leetcode.com", "stackoverflow.com", "chatgpt.com"], id: \.self) { domain in
                        Button(domain) {
                            addWebsite(domain: domain, includeSubdomains: domain != "docs.github.com" && domain != "developer.mozilla.org")
                        }
                        .buttonStyle(.plain)
                        .font(StudyLockTypography.caption)
                        .padding(.horizontal, StudyLockSpacing.xs)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                                .fill(StudyLockTheme.subtleSurface)
                        )
                        .disabled(!isEditable)
                    }
                }

                if coordinator.sessionDraft.allowedWebsites.isEmpty {
                    Text("No websites allow-listed yet. The built-in browser will block all external sites.")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.tertiaryText)
                        .padding(.vertical, StudyLockSpacing.xs)
                } else {
                    VStack(spacing: StudyLockSpacing.xs) {
                        ForEach(coordinator.sessionDraft.allowedWebsites) { rule in
                            HStack {
                                Image(systemName: "checkmark.shield.fill")
                                    .foregroundStyle(StudyLockTheme.activeEmerald)
                                Text(rule.domain)
                                    .font(StudyLockTypography.monoCode)
                                    .foregroundStyle(StudyLockTheme.primaryText)
                                Spacer()
                                StatusBadge(
                                    title: rule.includeSubdomains ? "*.subdomains" : "Exact host",
                                    systemImage: rule.includeSubdomains ? "arrow.triangle.branch" : "equal",
                                    tone: .neutral
                                )
                                Button(role: .destructive) {
                                    coordinator.sessionDraft.allowedWebsites.removeAll { $0.id == rule.id }
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(StudyLockTheme.dangerCrimson)
                                .disabled(!isEditable)
                            }
                            .padding(.vertical, StudyLockSpacing.xxs)
                        }
                    }
                }
            }
        }
    }

    private var sessionSummaryCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                Text("Session Summary")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                summaryRow(
                    label: "Session",
                    value: coordinator.sessionDraft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Untitled"
                        : coordinator.sessionDraft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                )

                let trimmedGoal = coordinator.sessionDraft.goal.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedGoal.isEmpty {
                    summaryRow(label: "Goal", value: trimmedGoal)
                }

                summaryRow(
                    label: "Duration",
                    value: "\(coordinator.sessionDraft.durationMinutes) minutes"
                )
                summaryRow(
                    label: "Start Mode",
                    value: coordinator.sessionDraft.hasScheduledStart
                        ? "Scheduled: \(coordinator.sessionDraft.scheduledStartAt.formatted(date: .abbreviated, time: .shortened))"
                        : "Immediate upon start"
                )
                summaryRow(label: "Strictness", value: coordinator.sessionDraft.strictness.title)
                summaryRow(
                    label: "Allowed Apps",
                    value: coordinator.sessionDraft.allowedApplications.isEmpty
                        ? "StudyLock only"
                        : coordinator.sessionDraft.allowedApplications.map(\.displayName).joined(separator: ", ")
                )
                summaryRow(
                    label: "Allowed Websites",
                    value: coordinator.sessionDraft.allowedWebsites.isEmpty
                        ? "None (all external sites blocked in built-in browser)"
                        : coordinator.sessionDraft.allowedWebsites.map(\.domain).joined(separator: ", ")
                )
            }
        }
    }

    private func summaryRow(label: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .frame(width: 120, alignment: .leading)
            Text(value)
                .font(StudyLockTypography.bodyMedium)
                .foregroundStyle(StudyLockTheme.primaryText)
            Spacer()
        }
    }

    private var developerTestingCard: some View {
        CardContainer(padding: StudyLockSpacing.md) {
            DisclosureGroup(isExpanded: $showingDeveloperTesting) {
                VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                    Text("Use shortened durations strictly for Phase 2 development testing of countdown, auto-completion, crash snapshots, and sleep/wake recovery. Production sessions always use the 5–720 minute configuration above.")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .padding(.top, StudyLockSpacing.xs)

                    HStack(spacing: StudyLockSpacing.sm) {
                        ForEach(DevelopmentDurationOption.allCases) { option in
                            Button {
                                coordinator.startSession(durationSecondsOverride: option.durationSeconds)
                            } label: {
                                Label("Start \(option.title)", systemImage: "hare.fill")
                            }
                            .buttonStyle(SecondaryActionButtonStyle())
                            .disabled(!isEditable || !devOverrideValidationErrors.isEmpty)
                            .accessibilityLabel("Start \(option.rawValue) second development test session")
                        }
                    }
                }
            } label: {
                HStack(spacing: StudyLockSpacing.sm) {
                    StatusBadge(
                        title: "DEV / TESTING ONLY",
                        systemImage: "wrench.and.screwdriver.fill",
                        tone: .warning
                    )
                    Text("Shortened Test Sessions (10s / 30s / 60s)")
                        .font(StudyLockTypography.bodyMedium)
                        .foregroundStyle(StudyLockTheme.primaryText)
                }
            }
        }
    }

    private var actionFooterCard: some View {
        CardContainer(padding: StudyLockSpacing.md) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                if !validationErrors.isEmpty {
                    ForEach(validationErrors, id: \.self) { error in
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.dangerCrimson)
                    }
                }

                HStack {
                    Button("Save as Custom Preset") {
                        saveDraftAsPreset()
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                    .disabled(!isEditable || !validationErrors.isEmpty)

                    Spacer()

                    Button {
                        coordinator.startSession()
                    } label: {
                        Label("Start Study Session", systemImage: "lock.fill")
                    }
                    .buttonStyle(PrimaryActionButtonStyle(tint: StudyLockTheme.activeEmerald))
                    .disabled(!isEditable || !validationErrors.isEmpty)
                    .accessibilityLabel("Start Study Session")
                }
            }
        }
    }

    private func quickAddAppButton(bundleID: String, name: String, path: String) -> some View {
        Button(name) {
            addAllowedApp(AllowedApplicationEntry(bundleIdentifier: bundleID, displayName: name, bundlePath: path))
        }
        .buttonStyle(.plain)
        .font(StudyLockTypography.caption)
        .padding(.horizontal, StudyLockSpacing.xs)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                .fill(StudyLockTheme.subtleSurface)
        )
        .disabled(!isEditable)
    }

    private func addAllowedApp(_ entry: AllowedApplicationEntry) {
        guard !coordinator.sessionDraft.allowedApplications.contains(where: { $0.bundleIdentifier == entry.bundleIdentifier }) else {
            return
        }
        coordinator.sessionDraft.allowedApplications.append(entry)
    }

    private func pickApplicationFromDisk() {
        let panel = NSOpenPanel()
        panel.title = "Choose Allowed Application"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK, let appURL = panel.url else { return }
        let bundle = Bundle(url: appURL)
        let bundleID = bundle?.bundleIdentifier ?? appURL.lastPathComponent
        let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? appURL.deletingPathExtension().lastPathComponent
        let knownBrowsers: Set<String> = [
            "com.apple.Safari",
            "com.google.Chrome",
            "org.mozilla.firefox",
            "company.thebrowser.Browser",
            "com.brave.Browser",
            "com.microsoft.edgemac",
            "com.operasoftware.Opera",
            "ai.perplexity.comet"
        ]
        let isBrowser = knownBrowsers.contains(bundleID) || displayName.lowercased().contains("comet")
        addAllowedApp(AllowedApplicationEntry(bundleIdentifier: bundleID, displayName: displayName, bundlePath: appURL.path, isBrowser: isBrowser))
    }

    private func addWebsiteFromInput() {
        let trimmed = newWebsiteDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard AllowedWebsiteEntry.isValidDomain(trimmed) else {
            websiteValidationError = "Enter a valid domain such as leetcode.com or docs.github.com."
            return
        }
        websiteValidationError = nil
        addWebsite(domain: trimmed, includeSubdomains: includeSubdomains)
        newWebsiteDomain = ""
    }

    private func addWebsite(domain: String, includeSubdomains: Bool) {
        let normalized = AllowedWebsiteEntry.normalizeInputDomain(domain)
        guard AllowedWebsiteEntry.isValidDomain(normalized) else { return }
        guard !coordinator.sessionDraft.allowedWebsites.contains(where: { $0.domain == normalized }) else { return }
        coordinator.sessionDraft.allowedWebsites.append(
            AllowedWebsiteEntry(domain: normalized, includeSubdomains: includeSubdomains)
        )
    }

    private func saveDraftAsPreset() {
        let trimmedName = coordinator.sessionDraft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, validationErrors.isEmpty else { return }

        let trimmedGoal = coordinator.sessionDraft.goal.trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = SessionPreset(
            name: trimmedName,
            summary: trimmedGoal.isEmpty
                ? "Custom preset (\(coordinator.sessionDraft.durationMinutes) min, \(coordinator.sessionDraft.strictness.shortLabel))"
                : trimmedGoal,
            durationMinutes: coordinator.sessionDraft.durationMinutes,
            strictness: coordinator.sessionDraft.strictness,
            isBuiltIn: false,
            allowedApplications: coordinator.sessionDraft.allowedApplications,
            allowedWebsites: coordinator.sessionDraft.allowedWebsites
        )
        modelContext.insert(preset)
        coordinator.saveContext(modelContext)
        if coordinator.lastErrorMessage == nil {
            customPresetSavedNotice = "Saved '\(trimmedName)' to Presets."
        }
    }
}
