import SwiftUI

struct RestrictionStatusCard: View {
    let summary: RestrictionStatusSummary
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    private var badgeInfo: (title: String, icon: String, tone: BadgeTone) {
        switch summary.tone {
        case .unrestricted:
            ("Unrestricted", "lock.open", .neutral)
        case .configuredOnly:
            ("Configured", "slider.horizontal.3", .neutral)
        case .authorizationRequired:
            ("Authorization Required", "hand.raised.fill", .warning)
        case .browserOnly:
            ("Browser Restriction Only", "globe", .accent)
        case .partial:
            ("Partial Restrictions Active", "shield.lefthalf.filled", .accent)
        case .active:
            ("Supported Restrictions Active", "checkmark.shield.fill", .success)
        case .unsupported:
            ("Unsupported on macOS", "exclamationmark.triangle", .warning)
        case .uncertain:
            ("Status Uncertain", "questionmark.diamond.fill", .warning)
        case .recoveryRequired:
            ("Recovery Required", "exclamationmark.arrow.circlepath", .danger)
        case .deactivationFailed:
            ("Deactivation Failed", "exclamationmark.octagon.fill", .danger)
        case .failed:
            ("Restriction Failed", "xmark.shield.fill", .danger)
        }
    }

    var body: some View {
        CardContainer(padding: StudyLockSpacing.md) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.sm) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: StudyLockSpacing.sm) {
                        badgeView
                        Spacer(minLength: StudyLockSpacing.sm)
                        actionButton
                    }

                    VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                        badgeView
                        actionButton
                    }
                }

                Text(summary.headline)
                    .font(StudyLockTypography.cardTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)

                Text(summary.detail)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)

                if !summary.activeMechanisms.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Enforced / Ready:")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.tertiaryText)
                        ForEach(summary.activeMechanisms, id: \.self) { mechanism in
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.activeEmerald)
                                    .padding(.top, 2)
                                Text(mechanism)
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.activeEmerald)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                if !summary.unavailableMechanisms.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Not Enforced on Native macOS:")
                            .font(StudyLockTypography.caption)
                            .foregroundStyle(StudyLockTheme.tertiaryText)
                        ForEach(summary.unavailableMechanisms, id: \.self) { item in
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "info.circle")
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.secondaryText)
                                    .padding(.top, 2)
                                Text(item)
                                    .font(StudyLockTypography.caption)
                                    .foregroundStyle(StudyLockTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private var badgeView: some View {
        StatusBadge(
            title: badgeInfo.title,
            systemImage: badgeInfo.icon,
            tone: badgeInfo.tone
        )
    }

    @ViewBuilder
    private var actionButton: some View {
        if let actionTitle, let action {
            Button(actionTitle, action: action)
                .buttonStyle(SecondaryActionButtonStyle())
        }
    }
}
