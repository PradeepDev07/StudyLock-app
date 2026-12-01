import SwiftUI

struct PrimaryActionButtonStyle: ButtonStyle {
    var tint: Color = StudyLockTheme.primaryAccent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(.white)
            .padding(.horizontal, StudyLockSpacing.md)
            .padding(.vertical, StudyLockSpacing.xs + 1)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(tint.opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1.0) : 0.45))
            )
            .scaleEffect(configuration.isPressed ? 0.99 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(isEnabled ? StudyLockTheme.primaryText : StudyLockTheme.tertiaryText)
            .padding(.horizontal, StudyLockSpacing.md)
            .padding(.vertical, StudyLockSpacing.xs + 1)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(configuration.isPressed ? StudyLockTheme.subtleSurface : StudyLockTheme.cardSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .stroke(StudyLockTheme.hairlineBorder, lineWidth: 1)
            )
    }
}

struct DestructiveActionButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(isEnabled ? StudyLockTheme.dangerCrimson : StudyLockTheme.tertiaryText)
            .padding(.horizontal, StudyLockSpacing.md)
            .padding(.vertical, StudyLockSpacing.xs + 1)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(StudyLockTheme.dangerCrimson.opacity(configuration.isPressed ? 0.16 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .stroke(StudyLockTheme.dangerCrimson.opacity(0.28), lineWidth: 1)
            )
    }
}
