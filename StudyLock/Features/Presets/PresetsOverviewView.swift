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
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                    presetsHeaderTitle
                    Spacer()
                    newCustomSessionButton
                }

                VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                    presetsHeaderTitle
                    newCustomSessionButton
                }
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
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .center, spacing: StudyLockSpacing.md) {
                                presetInfo(preset)
                                Spacer(minLength: StudyLockSpacing.md)
                                presetActions(preset)
                            }

                            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                                presetInfo(preset)
                                presetActions(preset)
                            }
                        }
                    }
                }
            }
        }
    }

    private var presetsHeaderTitle: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
            Text("RITUALS")
                .font(StudyLockTypography.eyebrow)
                .tracking(1.6)
                .foregroundStyle(StudyLockTheme.accentText)
            Text("Start from a ritual.")
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
            Text("Reusable profiles for the kinds of focus you return to.")
                .font(StudyLockTypography.body)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var newCustomSessionButton: some View {
        Button {
            coordinator.openNewSession()
        } label: {
            Label("New Custom Session", systemImage: "plus")
        }
        .buttonStyle(PrimaryActionButtonStyle())
        .disabled(!isEditable)
    }

    private func presetInfo(_ preset: SessionPreset) -> some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xxs) {
            WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xxs) {
                Text(preset.name)
                    .font(StudyLockTypography.cardTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)

                if preset.isBuiltIn {
                    StatusBadge(title: "Default", systemImage: "sparkles", tone: .brand)
                }
            }

            Text(preset.summary)
                .font(StudyLockTypography.caption)
                .foregroundStyle(StudyLockTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            WrappingFlowLayout(horizontalSpacing: StudyLockSpacing.xs, verticalSpacing: StudyLockSpacing.xxs) {
                StatusBadge(title: "\(preset.durationMinutes) min", systemImage: "timer", tone: .brand)
                StatusBadge(title: preset.strictness.shortLabel, systemImage: preset.strictness.systemImage, tone: .neutral)
                StatusBadge(title: "\(preset.allowedApplications.count) apps", systemImage: "app.badge.checkmark", tone: .neutral)
                StatusBadge(title: "\(preset.allowedWebsites.count) sites", systemImage: "globe", tone: .neutral)
            }
            .padding(.top, StudyLockSpacing.xxs)
        }
    }

    private func presetActions(_ preset: SessionPreset) -> some View {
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
