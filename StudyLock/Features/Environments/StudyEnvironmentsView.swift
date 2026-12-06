import SwiftUI

struct StudyEnvironmentsView: View {
    @Bindable var coordinator: AppCoordinator

    @State private var editingEnvironment: StudyEnvironmentConfiguration?
    @State private var isCreatingNew = false
    @State private var renamingEnvironment: StudyEnvironmentConfiguration?
    @State private var renameText = ""
    @State private var deletingEnvironment: StudyEnvironmentConfiguration?
    @State private var actionError: String?

    private var isEditable: Bool {
        coordinator.currentState.isConfigurationEditable
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                    envHeaderTitle
                    Spacer()
                    newEnvButton
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                    envHeaderTitle
                    newEnvButton
                }
            }

            if !isEditable {
                CardContainer(padding: StudyLockSpacing.md) {
                    Label(
                        "Study environments cannot be modified while a study session is active. Changes apply only to future sessions.",
                        systemImage: "lock.fill"
                    )
                    .font(StudyLockTypography.bodyMedium)
                    .foregroundStyle(StudyLockTheme.warningAmber)
                }
            }

            if let actionError {
                CardContainer(padding: StudyLockSpacing.md) {
                    HStack {
                        Label(actionError, systemImage: "exclamationmark.triangle.fill")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.dangerCrimson)
                        Spacer()
                        Button("Dismiss") { self.actionError = nil }
                            .buttonStyle(SecondaryActionButtonStyle())
                    }
                }
            }

            if coordinator.environments.isEmpty {
                CardContainer {
                    EmptyStateView(
                        title: "No Study Environments",
                        message: "Create an environment to configure allowed apps, websites, and restriction policies.",
                        systemImage: "square.stack.3d.up",
                        actionTitle: isEditable ? "Create Environment" : nil,
                        action: isEditable ? {
                            isCreatingNew = true
                            editingEnvironment = StudyEnvironmentConfiguration(name: "Focused Study")
                        } : nil
                    )
                }
            } else {
                ForEach(coordinator.environments) { env in
                    environmentCard(env)
                }
            }
        }
        .sheet(item: $editingEnvironment) { env in
            EnvironmentEditorSheet(
                environment: env,
                isNew: isCreatingNew,
                coordinator: coordinator
            ) { saved in
                saveEnvironment(saved, isNew: isCreatingNew)
            }
            .preferredColorScheme(coordinator.themeManager.preferredColorScheme)
            .tint(StudyLockTheme.primaryAccent)
        }
        .alert("Rename Study Environment", isPresented: Binding(
            get: { renamingEnvironment != nil },
            set: { if !$0 { renamingEnvironment = nil } }
        )) {
            TextField("Environment Name", text: $renameText)
            Button("Save") {
                if let target = renamingEnvironment {
                    performRename(id: target.id, to: renameText)
                }
                renamingEnvironment = nil
            }
            Button("Cancel", role: .cancel) {
                renamingEnvironment = nil
            }
        } message: {
            Text("Enter a unique name for this study environment.")
        }
        .confirmationDialog(
            "Delete Study Environment?",
            isPresented: Binding(
                get: { deletingEnvironment != nil },
                set: { if !$0 { deletingEnvironment = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete '\(deletingEnvironment?.name ?? "")'", role: .destructive) {
                if let target = deletingEnvironment {
                    performDelete(id: target.id)
                }
                deletingEnvironment = nil
            }
            Button("Cancel", role: .cancel) {
                deletingEnvironment = nil
            }
        } message: {
            Text("This permanently deletes the environment configuration. Past session history and snapshots are unaffected.")
        }
    }

    private var envHeaderTitle: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
            Text("STUDY SPACES")
                .font(StudyLockTypography.eyebrow)
                .tracking(1.6)
                .foregroundStyle(StudyLockTheme.accentText)
            Text("Environments that hold the line.")
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text("Reusable boundaries for apps, websites, browser rules, and restriction policy.")
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var newEnvButton: some View {
        Button {
            isCreatingNew = true
            editingEnvironment = StudyEnvironmentConfiguration(
                name: "New Study Environment",
                restrictionPolicy: .balancedStudy
            )
        } label: {
            Label("New Environment", systemImage: "plus")
        }
        .buttonStyle(PrimaryActionButtonStyle())
        .disabled(!isEditable)
    }

    private func environmentCard(_ env: StudyEnvironmentConfiguration) -> some View {
        let validationIssues = env.validationErrors()
        let policySummary = coordinator.restrictionEngine.statusSummary(for: env.restrictionPolicy)

        return CardContainer(
            padding: StudyLockSpacing.md,
            isHighlighted: coordinator.selectedEnvironmentID == env.id
        ) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: StudyLockSpacing.md) {
                        environmentCardHeader(env)
                        Spacer(minLength: StudyLockSpacing.md)
                        environmentCardPrimaryActions(env)
                    }

                    VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                        environmentCardHeader(env)
                        environmentCardPrimaryActions(env)
                    }
                }

                WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xxs) {
                    StatusBadge(
                        title: env.restrictionPolicy.preset.title,
                        systemImage: env.restrictionPolicy.preset.systemImage,
                        tone: .neutral
                    )
                    StatusBadge(
                        title: "\(env.allowedApplications.count) apps",
                        systemImage: "app.badge.checkmark",
                        tone: .neutral
                    )
                    StatusBadge(
                        title: "\(env.allowedWebsites.count) websites",
                        systemImage: "globe",
                        tone: .neutral
                    )
                    StatusBadge(
                        title: policySummary.headline,
                        systemImage: "shield",
                        tone: policySummary.tone == .authorizationRequired ? .warning : .brand
                    )
                }

                if !validationIssues.isEmpty {
                    Label(validationIssues.joined(separator: " "), systemImage: "exclamationmark.triangle.fill")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.dangerCrimson)
                }

                HStack(spacing: StudyLockSpacing.sm) {
                    Button("Rename") {
                        renameText = env.name
                        renamingEnvironment = env
                    }
                    .buttonStyle(.plain)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.accentText)
                    .disabled(!isEditable)

                    Button("Duplicate") {
                        performDuplicate(id: env.id)
                    }
                    .buttonStyle(.plain)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.accentText)
                    .disabled(!isEditable)

                    Button("Preview in Browser") {
                        coordinator.selectEnvironment(env, applyToDraft: false)
                        coordinator.openStudyBrowser()
                    }
                    .buttonStyle(.plain)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.accentText)

                    Spacer()

                    if coordinator.environments.count > 1 {
                        Button("Delete", role: .destructive) {
                            deletingEnvironment = env
                        }
                        .buttonStyle(.plain)
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.dangerCrimson)
                        .disabled(!isEditable)
                    }
                }
            }
        }
    }

    private func environmentCardHeader(_ env: StudyEnvironmentConfiguration) -> some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
            WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xxs) {
                Text(env.name)
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                if env.isDefault {
                    StatusBadge(title: "Default", systemImage: "star.fill", tone: .brand)
                }
                if coordinator.selectedEnvironmentID == env.id {
                    StatusBadge(title: "Selected", systemImage: "checkmark.circle", tone: .success)
                }
            }
            if !env.summary.isEmpty {
                Text(env.summary)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func environmentCardPrimaryActions(_ env: StudyEnvironmentConfiguration) -> some View {
        HStack(spacing: StudyLockSpacing.xs) {
            if !env.isDefault {
                Button("Set Default") {
                    performSetDefault(id: env.id)
                }
                .buttonStyle(SecondaryActionButtonStyle())
                .disabled(!isEditable)
            }

            Button("Edit") {
                isCreatingNew = false
                editingEnvironment = env
            }
            .buttonStyle(SecondaryActionButtonStyle())
            .disabled(!isEditable)

            Button("Use for Session") {
                coordinator.openNewSession(from: env)
            }
            .buttonStyle(PrimaryActionButtonStyle())
            .disabled(!isEditable)
        }
    }

    private func saveEnvironment(_ config: StudyEnvironmentConfiguration, isNew: Bool) {
        guard let repo = coordinator.environmentRepository else { return }
        do {
            let saved = isNew ? try repo.create(config) : try repo.update(config)
            actionError = nil
            coordinator.reloadEnvironments()
            coordinator.selectEnvironment(saved, applyToDraft: false)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func performRename(id: UUID, to newName: String) {
        guard let repo = coordinator.environmentRepository else { return }
        do {
            _ = try repo.rename(id: id, to: newName)
            actionError = nil
            coordinator.reloadEnvironments()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func performDuplicate(id: UUID) {
        guard let repo = coordinator.environmentRepository else { return }
        do {
            _ = try repo.duplicate(id: id, newName: nil)
            actionError = nil
            coordinator.reloadEnvironments()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func performDelete(id: UUID) {
        guard let repo = coordinator.environmentRepository else { return }
        do {
            try repo.delete(id: id, allowDeletingLast: false)
            actionError = nil
            coordinator.reloadEnvironments()
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func performSetDefault(id: UUID) {
        guard let repo = coordinator.environmentRepository else { return }
        do {
            try repo.setDefault(id: id)
            actionError = nil
            coordinator.reloadEnvironments()
        } catch {
            actionError = error.localizedDescription
        }
    }
}

private struct EnvironmentEditorSheet: View {
    let originalEnvironment: StudyEnvironmentConfiguration
    let isNew: Bool
    @Bindable var coordinator: AppCoordinator
    let onSave: (StudyEnvironmentConfiguration) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: StudyEnvironmentConfiguration
    @State private var homepageInput: String
    @State private var showingDiscardAlert = false

    init(
        environment: StudyEnvironmentConfiguration,
        isNew: Bool,
        coordinator: AppCoordinator,
        onSave: @escaping (StudyEnvironmentConfiguration) -> Void
    ) {
        self.originalEnvironment = environment
        self.isNew = isNew
        self.coordinator = coordinator
        self.onSave = onSave
        self._draft = State(initialValue: environment)
        self._homepageInput = State(initialValue: environment.browserSettings.homepageURLString ?? "")
    }

    private var hasUnsavedChanges: Bool {
        draft != originalEnvironment || homepageInput != (originalEnvironment.browserSettings.homepageURLString ?? "")
    }

    private var validationErrors: [String] {
        var copy = draft
        copy.browserSettings.homepageURLString = homepageInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : homepageInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return copy.validationErrors()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(isNew ? "New Study Environment" : "Edit Study Environment")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                Spacer()
                Button("Cancel") {
                    if hasUnsavedChanges {
                        showingDiscardAlert = true
                    } else {
                        dismiss()
                    }
                }
                .buttonStyle(SecondaryActionButtonStyle())

                Button("Save Environment") {
                    var toSave = draft
                    let trimmedHome = homepageInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    toSave.browserSettings.homepageURLString = trimmedHome.isEmpty ? nil : trimmedHome
                    onSave(toSave)
                    dismiss()
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .disabled(!validationErrors.isEmpty)
            }
            .padding(StudyLockSpacing.lg)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
                    CardContainer {
                        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                            Text("Identity")
                                .font(StudyLockTypography.cardTitle)
                            TextField("Environment Name", text: $draft.name)
                                .textFieldStyle(.roundedBorder)
                            TextField("Description / Purpose (optional)", text: $draft.summary)
                                .textFieldStyle(.roundedBorder)
                            Toggle("Default study environment", isOn: $draft.isDefault)
                                .toggleStyle(.checkbox)
                        }
                    }

                    CardContainer {
                        AllowedAppsSectionEditor(
                            allowedApplications: $draft.allowedApplications,
                            catalog: coordinator.applicationCatalog,
                            isEditable: true
                        )
                    }

                    CardContainer {
                        AllowedWebsitesSectionEditor(
                            allowedWebsites: $draft.allowedWebsites,
                            isEditable: true
                        )
                    }

                    CardContainer {
                        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                            Text("Restriction Policy")
                                .font(StudyLockTypography.cardTitle)
                            Picker("Policy Preset", selection: Binding(
                                get: { draft.restrictionPolicy.preset },
                                set: { newPreset in
                                    if newPreset != .custom {
                                        draft.restrictionPolicy = RestrictionPolicy.defaultPolicy(for: newPreset)
                                    } else {
                                        draft.restrictionPolicy.preset = .custom
                                    }
                                }
                            )) {
                                ForEach(RestrictionPolicyPreset.allCases) { preset in
                                    Text(preset.title).tag(preset)
                                }
                            }
                            .pickerStyle(.segmented)

                            Text(draft.restrictionPolicy.preset.summary)
                                .font(StudyLockTypography.caption)
                                .foregroundStyle(StudyLockTheme.secondaryText)

                            Toggle("Enforce StudyLock browser website allowlist", isOn: policyBinding(\.enforceBrowserAllowlist))
                            Toggle("Enforce unsandboxed NSWorkspace App Guard", isOn: policyBinding(\.enforceAppGuard))
                            Toggle("Block unapproved external browsers", isOn: policyBinding(\.blockExternalBrowsers))
                            Toggle("Enable foreground kiosk presentation options", isOn: policyBinding(\.enableForegroundKioskOptions))
                            Toggle("Allow early session cancellation", isOn: policyBinding(\.allowEarlyCancellation))
                        }
                    }

                    CardContainer {
                        VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                            Text("Study Browser Settings")
                                .font(StudyLockTypography.cardTitle)
                            TextField("Optional Homepage URL (https://...)", text: $homepageInput)
                                .textFieldStyle(.roundedBorder)
                            Picker("Search Provider", selection: Binding(
                                get: { draft.browserSettings.effectiveSearchProvider },
                                set: { draft.browserSettings.searchProvider = $0 }
                            )) {
                                ForEach(BrowserSearchProvider.allCases) { provider in
                                    Text(provider.title).tag(provider)
                                }
                            }
                            Toggle("Block disallowed third-party subframes/iframes", isOn: $draft.browserSettings.blockDisallowedSubframes)
                            Toggle("Open allowed target=_blank links in current browser tab", isOn: $draft.browserSettings.openPopupsInCurrentTab)
                            Toggle("Clear browser cookies/cache when session ends", isOn: $draft.browserSettings.clearWebsiteDataOnSessionEnd)
                        }
                    }

                    if !validationErrors.isEmpty {
                        CardContainer(padding: StudyLockSpacing.md) {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(validationErrors, id: \.self) { err in
                                    Label(err, systemImage: "exclamationmark.circle.fill")
                                        .font(StudyLockTypography.caption)
                                        .foregroundStyle(StudyLockTheme.dangerCrimson)
                                }
                            }
                        }
                    }
                }
                .padding(StudyLockSpacing.lg)
            }
        }
        .frame(width: 720, height: 680)
        .background(StudyLockTheme.canvasBackground)
        .alert("Discard Unsaved Changes?", isPresented: $showingDiscardAlert) {
            Button("Discard Changes", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("You have unsaved edits to this study environment.")
        }
    }

    private func policyBinding(_ keyPath: WritableKeyPath<RestrictionPolicy, Bool>) -> Binding<Bool> {
        Binding(
            get: { draft.restrictionPolicy[keyPath: keyPath] },
            set: { newValue in
                draft.restrictionPolicy[keyPath: keyPath] = newValue
                draft.restrictionPolicy.preset = .custom
            }
        )
    }
}
