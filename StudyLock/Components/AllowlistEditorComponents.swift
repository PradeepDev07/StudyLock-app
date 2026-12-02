import AppKit
import SwiftUI

struct ApplicationIconView: View {
    let entry: AllowedApplicationEntry
    let catalog: ApplicationCatalogService
    var size: CGFloat = 24

    var body: some View {
        Image(nsImage: catalog.icon(for: entry))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct InstalledAppPickerSheet: View {
    let catalog: ApplicationCatalogService
    let existingBundleIDs: Set<String>
    let onSelect: ([AllowedApplicationEntry]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var installedApps: [DiscoveredApplication] = []
    @State private var selectedIDs: Set<String> = []
    @State private var searchQuery = ""
    @State private var isLoading = true

    private var filteredApps: [DiscoveredApplication] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return installedApps
        }
        return installedApps.filter {
            $0.displayName.localizedCaseInsensitiveContains(trimmed) ||
            $0.bundleIdentifier.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Select Installed Applications")
                        .font(StudyLockTypography.sectionTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text("Choose applications installed on this Mac to allow during this study environment.")
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
                Spacer()
                Button("Browse Disk...") {
                    if case let .success(picked) = catalog.pickApplicationsWithOpenPanel(), !picked.isEmpty {
                        onSelect(picked)
                        dismiss()
                    }
                }
                .buttonStyle(SecondaryActionButtonStyle())
            }

            TextField("Search by app name or bundle identifier...", text: $searchQuery)
                .textFieldStyle(.roundedBorder)

            if isLoading {
                ProgressView("Scanning installed macOS applications...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredApps.isEmpty {
                EmptyStateView(
                    title: "No Matching Applications",
                    message: "Try another search query or use Browse Disk to choose an app bundle directly.",
                    systemImage: "app.dashed"
                )
            } else {
                List(filteredApps) { app in
                    let alreadyAdded = existingBundleIDs.contains(app.bundleIdentifier.lowercased())
                    let isSelected = selectedIDs.contains(app.id)

                    HStack(spacing: StudyLockSpacing.sm) {
                        ApplicationIconView(entry: app.toAllowedEntry(), catalog: catalog, size: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: StudyLockSpacing.xs) {
                                Text(app.displayName)
                                    .font(StudyLockTypography.bodyMedium)
                                    .foregroundStyle(StudyLockTheme.primaryText)
                                if app.isBrowser {
                                    StatusBadge(title: "Browser", systemImage: "globe", tone: .warning)
                                }
                                if alreadyAdded {
                                    StatusBadge(title: "Already Added", systemImage: "checkmark", tone: .neutral)
                                }
                            }
                            Text(app.bundleIdentifier)
                                .font(StudyLockTypography.monoCode)
                                .foregroundStyle(StudyLockTheme.tertiaryText)
                        }

                        Spacer()

                        if !alreadyAdded {
                            Toggle("", isOn: Binding(
                                get: { isSelected },
                                set: { checked in
                                    if checked {
                                        selectedIDs.insert(app.id)
                                    } else {
                                        selectedIDs.remove(app.id)
                                    }
                                }
                            ))
                            .toggleStyle(.checkbox)
                            .labelsHidden()
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.bordered)
            }

            HStack {
                Text("\(selectedIDs.count) selected")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(SecondaryActionButtonStyle())
                Button("Add Selected") {
                    let entries = installedApps
                        .filter { selectedIDs.contains($0.id) }
                        .map { $0.toAllowedEntry() }
                    onSelect(entries)
                    dismiss()
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .disabled(selectedIDs.isEmpty)
            }
        }
        .padding(StudyLockSpacing.lg)
        .frame(width: 620, height: 500)
        .task {
            installedApps = await catalog.discoverInstalledApplications()
            isLoading = false
        }
    }
}

struct AllowedAppsSectionEditor: View {
    @Binding var allowedApplications: [AllowedApplicationEntry]
    let catalog: ApplicationCatalogService
    let isEditable: Bool
    var onError: ((String) -> Void)? = nil

    @State private var showingInstalledPicker = false
    @State private var validationResults: [ValidatedApplicationResult] = []
    @State private var localError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: StudyLockSpacing.sm) {
                    allowedAppsHeaderTitle
                    Spacer(minLength: StudyLockSpacing.sm)
                    allowedAppsHeaderButtons
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                    allowedAppsHeaderTitle
                    allowedAppsHeaderButtons
                }
            }

            if let localError {
                Label(localError, systemImage: "exclamationmark.circle.fill")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.dangerCrimson)
            }

            if allowedApplications.isEmpty {
                Text("No extra apps configured. StudyLock itself is always permitted.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.tertiaryText)
            } else {
                VStack(spacing: StudyLockSpacing.xs) {
                    ForEach(validationResults) { validated in
                        HStack(spacing: StudyLockSpacing.sm) {
                            ApplicationIconView(entry: validated.entry, catalog: catalog, size: 24)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(validated.entry.displayName)
                                    .font(StudyLockTypography.bodyMedium)
                                    .foregroundStyle(StudyLockTheme.primaryText)
                                Text(validated.entry.bundleIdentifier)
                                    .font(StudyLockTypography.monoCode)
                                    .foregroundStyle(StudyLockTheme.tertiaryText)
                                if let path = validated.entry.bundlePath {
                                    Text(path)
                                        .font(StudyLockTypography.caption)
                                        .foregroundStyle(StudyLockTheme.tertiaryText)
                                        .lineLimit(1)
                                }
                            }

                            Spacer()

                            if validated.entry.isBrowser {
                                StatusBadge(title: "External Browser", systemImage: "globe", tone: .warning)
                            }

                            switch validated.status {
                            case .valid:
                                StatusBadge(title: "Installed", systemImage: "checkmark.circle", tone: .success)
                            case let .relocated(_, newPath):
                                Button("Update Path") {
                                    if let idx = allowedApplications.firstIndex(where: { $0.id == validated.entry.id }) {
                                        allowedApplications[idx].bundlePath = newPath
                                        refreshValidation()
                                    }
                                }
                                .buttonStyle(SecondaryActionButtonStyle())
                                .disabled(!isEditable)
                            case .missing, .invalid:
                                StatusBadge(title: "Unavailable", systemImage: "exclamationmark.triangle", tone: .danger)
                            }

                            Button(role: .destructive) {
                                allowedApplications.removeAll { $0.id == validated.entry.id }
                                refreshValidation()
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
        .onAppear(perform: refreshValidation)
        .onChange(of: allowedApplications) { _, _ in
            refreshValidation()
        }
        .sheet(isPresented: $showingInstalledPicker) {
            InstalledAppPickerSheet(
                catalog: catalog,
                existingBundleIDs: Set(allowedApplications.map(\.normalizedBundleIdentifier))
            ) { selected in
                addIncoming(selected)
            }
            .tint(StudyLockTheme.primaryAccent)
        }
    }

    private func refreshValidation() {
        validationResults = catalog.validateAll(allowedApplications)
    }

    private func pickFromDisk() {
        switch catalog.pickApplicationsWithOpenPanel() {
        case let .success(entries):
            if !entries.isEmpty {
                addIncoming(entries)
            }
        case let .failure(error):
            localError = error.localizedDescription
            onError?(error.localizedDescription)
        }
    }

    private var allowedAppsHeaderTitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Allowed Applications")
                .font(StudyLockTypography.sectionTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text("Configuration data only: actual blocking applies only when App Guard is enabled and supported.")
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var allowedAppsHeaderButtons: some View {
        WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
            Button {
                showingInstalledPicker = true
            } label: {
                Label("Choose Installed...", systemImage: "square.grid.2x2")
            }
            .buttonStyle(SecondaryActionButtonStyle())
            .disabled(!isEditable)

            Button {
                pickFromDisk()
            } label: {
                Label("Browse...", systemImage: "folder.badge.plus")
            }
            .buttonStyle(SecondaryActionButtonStyle())
            .disabled(!isEditable)
        }
    }

    private func addIncoming(_ incoming: [AllowedApplicationEntry]) {
        switch catalog.addApplications(incoming, to: allowedApplications) {
        case let .success(updated):
            allowedApplications = updated
            localError = nil
            refreshValidation()
        case let .failure(error):
            localError = error.localizedDescription
            onError?(error.localizedDescription)
        }
    }
}

struct AllowedWebsitesSectionEditor: View {
    @Binding var allowedWebsites: [AllowedWebsiteEntry]
    let isEditable: Bool

    @State private var domainInput = ""
    @State private var selectedPolicy: SubdomainMatchingPolicy = .includeSubdomains
    @State private var validationError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Allowed Websites (StudyLock Browser)")
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                Text("Enforced inside StudyLock's built-in WKWebView browser using strict DNS label-boundary matching.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: StudyLockSpacing.xs) {
                    websiteDomainField
                    matchingPolicyPicker
                    addWebsiteButton
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                    websiteDomainField
                    WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xs) {
                        matchingPolicyPicker
                        addWebsiteButton
                    }
                }
            }

            if case let .success(preview) = WebsiteNormalization.normalizeAllowlistInput(domainInput) {
                Text("Normalized domain: \(preview.asciiHost)\(preview.isInternationalized ? " (\(preview.displayHost))" : "")")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.accentText)
            }

            if let validationError {
                Label(validationError, systemImage: "exclamationmark.circle.fill")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.dangerCrimson)
            }

            if allowedWebsites.isEmpty {
                Text("No websites configured. StudyLock's built-in browser will block all external domains.")
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.tertiaryText)
            } else {
                VStack(spacing: StudyLockSpacing.xs) {
                    ForEach(Array(allowedWebsites.enumerated()), id: \.element.id) { index, rule in
                        HStack(spacing: StudyLockSpacing.sm) {
                            Image(systemName: "checkmark.shield.fill")
                                .foregroundStyle(StudyLockTheme.activeEmerald)
                            Text(rule.formattedDisplayDomain)
                                .font(StudyLockTypography.monoCode)
                                .foregroundStyle(StudyLockTheme.primaryText)

                            Spacer()

                            Picker("Subdomain Policy", selection: Binding(
                                get: { rule.effectiveSubdomainPolicy },
                                set: { newPolicy in
                                    allowedWebsites[index].subdomainPolicy = newPolicy
                                    allowedWebsites[index].includeSubdomains = (newPolicy == .includeSubdomains)
                                }
                            )) {
                                ForEach(SubdomainMatchingPolicy.allCases) { policy in
                                    Text(policy.badgeTitle).tag(policy)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 150)
                            .disabled(!isEditable)

                            Button(role: .destructive) {
                                allowedWebsites.removeAll { $0.id == rule.id }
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

    private var websiteDomainField: some View {
        TextField("Domain or URL (e.g., developer.apple.com)", text: $domainInput)
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 180, maxWidth: .infinity)
            .disabled(!isEditable)
            .onChange(of: domainInput) { _, _ in
                validationError = nil
            }
            .onSubmit(addWebsiteFromInput)
    }

    private var matchingPolicyPicker: some View {
        Picker("Matching", selection: $selectedPolicy) {
            ForEach(SubdomainMatchingPolicy.allCases) { policy in
                Text(policy.title).tag(policy)
            }
        }
        .labelsHidden()
        .frame(width: 170)
        .disabled(!isEditable)
    }

    private var addWebsiteButton: some View {
        Button("Add Website", action: addWebsiteFromInput)
            .buttonStyle(SecondaryActionButtonStyle())
            .disabled(!isEditable || domainInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func addWebsiteFromInput() {
        switch AllowedWebsiteEntry.validateAndCreate(domainInput, subdomainPolicy: selectedPolicy) {
        case let .success(entry):
            if allowedWebsites.contains(where: { $0.domain == entry.domain }) {
                validationError = WebsiteValidationError.duplicateDomain(entry.domain).localizedDescription
                return
            }
            allowedWebsites.append(entry)
            domainInput = ""
            validationError = nil
        case let .failure(error):
            validationError = error.localizedDescription
        }
    }
}
