import SwiftData
import SwiftUI

struct PresetsOverviewView: View {
    @Bindable var coordinator: AppCoordinator
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SessionPreset.createdAt) private var presets: [SessionPreset]

    private var isEditable: Bool {
        coordinator.currentState.isConfigurationEditable
    }

    var body: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.lg) {
            HStack {
                VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                    Text("Session Presets")
                        .font(StudyLockTypography.pageTitle)
                        .foregroundStyle(StudyLockTheme.primaryText)
                    Text("Start from reusable profiles or duplicate presets for custom study routines.")
                        .font(StudyLockTypography.body)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
                Spacer()
                Button {
                    coordinator.openNewSession()
                } label: {
                    Label("New Custom Session", systemImage: "plus")
                }
                .buttonStyle(PrimaryActionButtonStyle())
                .disabled(!isEditable)
            }

            if presets.isEmpty {
                CardContainer {
                    EmptyStateView(
                        title: "No Presets Found",
                        message: "Create a session configuration and save it as a preset.",
                        systemImage: "slider.horizontal.3"
                    )
                }
            } else {
                ForEach(presets) { preset in
                    CardContainer(padding: StudyLockSpacing.md) {
                        HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                            VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
                                HStack(spacing: StudyLockSpacing.xs) {
                                    Text(preset.name)
                                        .font(StudyLockTypography.cardTitle)
                                        .foregroundStyle(StudyLockTheme.primaryText)

                                    if preset.isBuiltIn {
                                        StatusBadge(title: "Default", systemImage: "sparkles", tone: .accent)
                                    }
                                }

                                Text(preset.summary)
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.secondaryText)

                                HStack(spacing: StudyLockSpacing.xs) {
                                    StatusBadge(title: "\(preset.durationMinutes) min", systemImage: "timer", tone: .neutral)
                                    StatusBadge(title: preset.strictness.shortLabel, systemImage: preset.strictness.systemImage, tone: .neutral)
                                    StatusBadge(title: "\(preset.allowedApplications.count) apps", systemImage: "app.badge.checkmark", tone: .neutral)
                                    StatusBadge(title: "\(preset.allowedWebsites.count) sites", systemImage: "globe", tone: .neutral)
                                }
                                .padding(.top, StudyLockSpacing.xxs)
                            }

                            Spacer()

                            HStack(spacing: StudyLockSpacing.xs) {
                                Button("Duplicate") {
                                    duplicatePreset(preset)
                                }
                                .buttonStyle(SecondaryActionButtonStyle())
                                .disabled(!isEditable)

                                Button("Load") {
                                    coordinator.openNewSession(from: preset)
                                }
                                .buttonStyle(PrimaryActionButtonStyle())
                                .disabled(!isEditable)

                                if !preset.isBuiltIn {
                                    Button(role: .destructive) {
                                        modelContext.delete(preset)
                                        coordinator.saveContext(modelContext)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(DestructiveActionButtonStyle())
                                    .disabled(!isEditable)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func duplicatePreset(_ preset: SessionPreset) {
        let copy = SessionPreset(
            name: "\(preset.name) Copy",
            summary: preset.summary,
            durationMinutes: preset.durationMinutes,
            strictness: preset.strictness,
            isBuiltIn: false,
            allowedApplications: preset.allowedApplications,
            allowedWebsites: preset.allowedWebsites
        )
        modelContext.insert(copy)
        coordinator.saveContext(modelContext)
    }
}
