import SwiftData
import SwiftUI

struct SessionSetupView: View {
    @Bindable var coordinator: AppCoordinator
    @Environment(\.modelContext) private var modelContext

    @State private var customDurationText = ""
    @State private var customPresetSavedNotice: String?
    @State private var showingDeveloperTesting = false

    private let durationPresets = [25, 45, 60, 90, 120]

    private var isEditable: Bool {
        coordinator.currentState.isConfigurationEditable
    }

    private var activePolicy: RestrictionPolicy {
        coordinator.sessionDraft.effectiveRestrictionPolicy
    }

    private var preflightStatusSummary: RestrictionStatusSummary {
        coordinator.restrictionEngine.statusSummary(for: activePolicy)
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
        let missingApps = coordinator.applicationCatalog.validateAll(coordinator.sessionDraft.allowedApplications)
            .filter { !$0.status.isAvailable }
        if !missingApps.isEmpty {
            let names = missingApps.map(\.entry.displayName).joined(separator: ", ")
            errors.append("Unavailable allowed application(s): \(names). Remove or locate them before starting.")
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
                        "Configuration is read-only while a session is active.",
                        systemImage: "lock.fill"
                    )
                    .font(StudyLockTypography.bodyMedium)
                    .foregroundStyle(StudyLockTheme.warningAmber)
                }
            }

            environmentSelectionCard

            sessionBasicsCard

            restrictionPolicyCard

            RestrictionStatusCard(
                summary: preflightStatusSummary,
                actionTitle: preflightStatusSummary.tone == .authorizationRequired ? "Authorize App Guard" : nil,
                action: preflightStatusSummary.tone == .authorizationRequired ? {
                    _ = coordinator.restrictionEngine.authorizationManager.beginAuthorizationRequestIfNeeded(for: activePolicy)
                } : nil
            )

            CardContainer {
                AllowedAppsSectionEditor(
                    allowedApplications: $coordinator.sessionDraft.allowedApplications,
                    catalog: coordinator.applicationCatalog,
                    isEditable: isEditable
                )
            }

            CardContainer {
                AllowedWebsitesSectionEditor(
                    allowedWebsites: $coordinator.sessionDraft.allowedWebsites,
                    isEditable: isEditable
                )
            }

            sessionSummaryCard

            developerTestingCard

            actionFooterCard
        }
        .onAppear {
            customDurationText = "\(coordinator.sessionDraft.durationMinutes)"
            coordinator.sessionDraft.hasScheduledStart = false
            coordinator.restrictionEngine.refreshCapabilities()
        }
        .onChange(of: coordinator.sessionDraft.durationMinutes) { _, newValue in
            let expected = "\(newValue)"
            if Int(customDurationText.trimmingCharacters(in: .whitespacesAndNewlines)) != newValue {
                customDurationText = expected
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
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                setupHeaderTitle
                Spacer(minLength: StudyLockSpacing.sm)
                setupHeaderActions
            }

            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                setupHeaderTitle
                setupHeaderActions
            }
        }
    }

    private var setupHeaderTitle: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
            Text("Configure Study Session")
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)

            if let presetName = coordinator.sessionDraft.sourcePresetName {
                Text("Loaded from: \(presetName)")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.accentText)
            } else {
                Text("Choose a study environment, duration, and restriction policy.")
                    .font(StudyLockTypography.body)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var setupHeaderActions: some View {
        WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
            Button("Manage Environments") {
                coordinator.selectedSection = .environments
            }
            .buttonStyle(SecondaryActionButtonStyle())

            Button("Cancel") {
                coordinator.cancelConfiguration()
            }
            .buttonStyle(SecondaryActionButtonStyle())
            .disabled(!isEditable)
        }
    }

    private var environmentSelectionCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text("Study Environment")
                            .font(StudyLockTypography.sectionTitle)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        Spacer()
                        environmentPicker
                    }

                    VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                        Text("Study Environment")
                            .font(StudyLockTypography.sectionTitle)
                            .foregroundStyle(StudyLockTheme.primaryText)
                        environmentPicker
                    }
                }

                Text("When the session starts, StudyLock captures an immutable snapshot of this environment so later environment edits do not affect your active session.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var environmentPicker: some View {
        if !coordinator.environments.isEmpty {
            Picker("Study Environment", selection: Binding<UUID?>(
                get: { coordinator.sessionDraft.environmentID },
                set: { newID in
                    if let newID, let env = coordinator.environments.first(where: { $0.id == newID }) {
                        coordinator.selectEnvironment(env, applyToDraft: true)
                    }
                }
            )) {
                if coordinator.sessionDraft.environmentID == nil {
                    Text("Custom / Preset Draft").tag(Optional<UUID>.none)
                }
                ForEach(coordinator.environments) { env in
                    Text(env.isDefault ? "\(env.name) (Default)" : env.name)
                        .tag(Optional(env.id))
                }
            }
            .labelsHidden()
            .frame(minWidth: 200, maxWidth: 280)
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
                    TextField("e.g., Operating Systems Review", text: $coordinator.sessionDraft.name)
                        .textFieldStyle(.roundedBorder)
                        .disabled(!isEditable)
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                    Text("Session Goal (Optional)")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                    TextField("e.g., Finish virtual memory problem set", text: $coordinator.sessionDraft.goal)
                        .textFieldStyle(.roundedBorder)
                        .disabled(!isEditable)
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                    Text("Duration")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)

                    WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
                        ForEach(durationPresets, id: \.self) { minutes in
                            let selected = coordinator.sessionDraft.durationMinutes == minutes
                            Button("\(minutes) min") {
                                coordinator.sessionDraft.durationMinutes = minutes
                                customDurationText = "\(minutes)"
                            }
                            .buttonStyle(SecondaryActionButtonStyle(isSelected: selected))
                            .disabled(!isEditable)
                        }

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
            }
        }
    }

    private var restrictionPolicyCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                Text("Restriction Policy")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 170, maximum: 300), spacing: StudyLockSpacing.sm, alignment: .top)],
                    spacing: StudyLockSpacing.sm
                ) {
                    ForEach(RestrictionPolicyPreset.allCases) { preset in
                        let isSelected = activePolicy.preset == preset
                        Button {
                            var nextPolicy = preset == .custom
                                ? activePolicy
                                : RestrictionPolicy.defaultPolicy(for: preset)
                            nextPolicy.preset = preset
                            coordinator.sessionDraft.restrictionPolicy = nextPolicy
                            coordinator.sessionDraft.strictness = nextPolicy.mappedStrictness
                        } label: {
                            VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                                Label(preset.shortLabel, systemImage: preset.systemImage)
                                    .font(StudyLockTypography.cardTitle)
                                    .foregroundStyle(StudyLockTheme.primaryText)
                                Text(preset.title)
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.secondaryText)
                            }
                            .padding(StudyLockSpacing.sm)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                                    .fill(isSelected ? StudyLockTheme.accentSelection : StudyLockTheme.subtleSurface)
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

                Text(activePolicy.preset.summary)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)

                Divider()

                Toggle("Enforce StudyLock browser allowlist", isOn: policyToggleBinding(\.enforceBrowserAllowlist))
                    .disabled(!isEditable)
                Toggle("Enforce unsandboxed NSWorkspace App Guard", isOn: policyToggleBinding(\.enforceAppGuard))
                    .disabled(!isEditable)
                Toggle("Block unapproved external browsers", isOn: policyToggleBinding(\.blockExternalBrowsers))
                    .disabled(!isEditable)
                Toggle("Enable foreground kiosk presentation options", isOn: policyToggleBinding(\.enableForegroundKioskOptions))
                    .disabled(!isEditable)
                Toggle("Allow early session cancellation", isOn: policyToggleBinding(\.allowEarlyCancellation))
                    .disabled(!isEditable)
            }
        }
    }

    private func policyToggleBinding(_ keyPath: WritableKeyPath<RestrictionPolicy, Bool>) -> Binding<Bool> {
        Binding(
            get: { activePolicy[keyPath: keyPath] },
            set: { newValue in
                var updated = activePolicy
                updated[keyPath: keyPath] = newValue
                updated.preset = .custom
                coordinator.sessionDraft.restrictionPolicy = updated
                coordinator.sessionDraft.strictness = updated.mappedStrictness
            }
        )
    }

    private var sessionSummaryCard: some View {
        CardContainer {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                Text("Pre-Session Summary")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                summaryRow(
                    label: "Session",
                    value: coordinator.sessionDraft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "Untitled"
                        : coordinator.sessionDraft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                )
                summaryRow(label: "Duration", value: "\(coordinator.sessionDraft.durationMinutes) minutes")
                summaryRow(label: "Policy", value: activePolicy.preset.title)
                summaryRow(
                    label: "Guardian Gate",
                    value: coordinator.guardianService.isConfigured
                        ? "Active (Guardian password required to end early or quit)"
                        : "Not configured (Configure in Settings for Guardian password accountability)"
                )
                summaryRow(
                    label: "Allowed Apps",
                    value: coordinator.sessionDraft.allowedApplications.isEmpty
                        ? "StudyLock only"
                        : coordinator.sessionDraft.allowedApplications.map(\.displayName).joined(separator: ", ")
                )
                summaryRow(
                    label: "Allowed Websites",
                    value: coordinator.sessionDraft.allowedWebsites.isEmpty
                        ? "None (all external sites blocked in Study Browser)"
                        : coordinator.sessionDraft.allowedWebsites.map(\.domain).joined(separator: ", ")
                )
            }
        }
    }

    private func summaryRow(label: String, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: StudyLockSpacing.sm) {
                Text(label)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .frame(width: 120, alignment: .leading)
                Text(value)
                    .font(StudyLockTypography.bodyMedium)
                    .foregroundStyle(StudyLockTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                Text(value)
                    .font(StudyLockTypography.bodyMedium)
                    .foregroundStyle(StudyLockTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var developerTestingCard: some View {
        CardContainer(padding: StudyLockSpacing.md) {
            DisclosureGroup(isExpanded: $showingDeveloperTesting) {
                VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                    Text("Shortened durations for testing countdown, restriction activation/deactivation, crash snapshots, and sleep/wake recovery.")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .padding(.top, StudyLockSpacing.xs)

                    WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
                        ForEach(DevelopmentDurationOption.allCases) { option in
                            Button {
                                coordinator.startSession(durationSecondsOverride: option.durationSeconds)
                            } label: {
                                Label("Start \(option.title)", systemImage: "hare.fill")
                            }
                            .buttonStyle(SecondaryActionButtonStyle())
                            .disabled(!isEditable || !devOverrideValidationErrors.isEmpty)
                        }
                    }
                }
            } label: {
                WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.sm, verticalSpacing: StudyLockSpacing.xxs) {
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

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: StudyLockSpacing.sm) {
                        savePresetButton
                        Spacer(minLength: StudyLockSpacing.sm)
                        sessionStartActionButtons
                    }

                    VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                        savePresetButton
                        WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.sm, verticalSpacing: StudyLockSpacing.xs) {
                            sessionStartActionButtons
                        }
                    }
                }
            }
        }
    }

    private var savePresetButton: some View {
        Button("Save as Custom Preset") {
            saveDraftAsPreset()
        }
        .buttonStyle(SecondaryActionButtonStyle())
        .disabled(!isEditable || !validationErrors.isEmpty)
    }

    @ViewBuilder
    private var sessionStartActionButtons: some View {
        if preflightStatusSummary.tone == .authorizationRequired {
            Button("Start Unrestricted Session") {
                coordinator.startExplicitlyUnrestrictedSession()
            }
            .buttonStyle(SecondaryActionButtonStyle())
            .disabled(!isEditable || !validationErrors.isEmpty)
        }

        Button {
            coordinator.startSession()
        } label: {
            Label("Start Study Session", systemImage: "play.fill")
        }
        .buttonStyle(PrimaryActionButtonStyle())
        .disabled(!isEditable || !validationErrors.isEmpty)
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
