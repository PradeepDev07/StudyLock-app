import SwiftUI

enum BadgeTone {
    case neutral
    case brand
    case accent
    case success
    case warning
    case danger

    var foreground: Color {
        switch self {
        case .neutral: StudyLockTheme.secondaryText
        case .brand, .accent: StudyLockTheme.accentText
        case .success: StudyLockTheme.activeEmerald
        case .warning: StudyLockTheme.warningAmber
        case .danger: StudyLockTheme.dangerCrimson
        }
    }

    var background: Color {
        switch self {
        case .neutral:
            StudyLockTheme.subtleSurface
        case .brand, .accent:
            StudyLockTheme.accentSelection
        case .success, .warning, .danger:
            foreground.opacity(0.13)
        }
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
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                    .fill(tone.background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.badgeRadius, style: .continuous)
                    .stroke(tone.foreground.opacity(0.18), lineWidth: 1)
            )
    }

    static func forSession(_ session: StudySessionRecord) -> StatusBadge {
        if session.state.isLocked && session.endedAt == nil {
            return StatusBadge(title: "Active", systemImage: "lock.fill", tone: .brand)
        }
        switch session.endReason {
        case .completedNormally, .recoveredExpired:
            return StatusBadge(
                title: session.endReason?.displayTitle ?? "Completed",
                systemImage: "checkmark.circle.fill",
                tone: .success
            )
        case .endedEarlyInDevelopment, .guardianUnlocked, .cancelledByUser:
            return StatusBadge(
                title: session.endReason?.displayTitle ?? "Ended Early",
                systemImage: "flag.slash",
                tone: .warning
            )
        case .cancelledBeforeStart:
            return StatusBadge(title: "Cancelled", systemImage: "xmark.circle", tone: .neutral)
        case .none:
            return StatusBadge(title: session.state.displayTitle, systemImage: "clock", tone: .neutral)
        }
    }
}
