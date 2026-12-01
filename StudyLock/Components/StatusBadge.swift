import SwiftUI

enum BadgeTone {
    case neutral
    case accent
    case success
    case warning
    case danger

    var foreground: Color {
        switch self {
        case .neutral: StudyLockTheme.secondaryText
        case .accent: StudyLockTheme.primaryAccent
        case .success: StudyLockTheme.activeEmerald
        case .warning: StudyLockTheme.warningAmber
        case .danger: StudyLockTheme.dangerCrimson
        }
    }

    var background: Color {
        foreground.opacity(0.11)
    }
}

struct StatusBadge: View {
    let title: String
    let systemImage: String
    var tone: BadgeTone = .neutral

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(StudyLockTypography.badge)
            .foregroundStyle(tone.foreground)
            .padding(.horizontal, StudyLockSpacing.xs + 2)
            .padding(.vertical, StudyLockSpacing.xxs)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                    .fill(tone.background)
            )
    }
}
