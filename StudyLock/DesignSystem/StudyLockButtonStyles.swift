import SwiftUI

struct PrimaryActionButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var foreground: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        PrimaryActionButtonBody(
            configuration: configuration,
            customTint: tint,
            customForeground: foreground
        )
    }
}

private struct PrimaryActionButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let customTint: Color?
    let customForeground: Color?

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    private var resolvedBackground: Color {
        if let customTint {
            let opacity = isEnabled ? (configuration.isPressed ? 0.85 : (isHovered ? 0.92 : 1.0)) : 0.45
            return customTint.opacity(opacity)
        }
        if !isEnabled {
            return StudyLockTheme.primaryAccent.opacity(0.45)
        }
        if configuration.isPressed {
            return StudyLockTheme.accentPressed
        }
        if isHovered {
            return StudyLockTheme.accentHover
        }
        return StudyLockTheme.primaryAccent
    }

    private var resolvedForeground: Color {
        if let customForeground {
            return isEnabled ? customForeground : customForeground.opacity(0.7)
        }
        if customTint != nil {
            return .white
        }
        return isEnabled ? StudyLockTheme.accentForeground : StudyLockTheme.accentForeground.opacity(0.65)
    }

    var body: some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(resolvedForeground)
            .padding(.horizontal, StudyLockSpacing.md)
            .padding(.vertical, StudyLockSpacing.xs + 1)
            .frame(minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(resolvedBackground)
            )
            .scaleEffect(configuration.isPressed ? 0.99 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

struct SecondaryActionButtonStyle: ButtonStyle {
    var isSelected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        SecondaryActionButtonBody(configuration: configuration, isSelected: isSelected)
    }
}

private struct SecondaryActionButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let isSelected: Bool

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(
                isEnabled
                    ? (isSelected ? StudyLockTheme.accentText : StudyLockTheme.primaryText)
                    : StudyLockTheme.tertiaryText
            )
            .padding(.horizontal, StudyLockSpacing.md)
            .padding(.vertical, StudyLockSpacing.xs + 1)
            .frame(minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(
                        configuration.isPressed || isHovered
                            ? StudyLockTheme.subtleSurface
                            : (isSelected ? StudyLockTheme.accentSelection : StudyLockTheme.elevatedSurface)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .stroke(
                        isSelected ? StudyLockTheme.primaryAccent : StudyLockTheme.hairlineBorder,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

struct DestructiveActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        DestructiveActionButtonBody(configuration: configuration)
    }
}

private struct DestructiveActionButtonBody: View {
    let configuration: ButtonStyle.Configuration

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(isEnabled ? StudyLockTheme.dangerCrimson : StudyLockTheme.tertiaryText)
            .padding(.horizontal, StudyLockSpacing.md)
            .padding(.vertical, StudyLockSpacing.xs + 1)
            .frame(minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(
                        StudyLockTheme.dangerCrimson.opacity(
                            configuration.isPressed ? 0.18 : (isHovered ? 0.13 : 0.09)
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .stroke(StudyLockTheme.dangerCrimson.opacity(0.32), lineWidth: 1)
            )
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

struct BrandIconButtonStyle: ButtonStyle {
    var isSelected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        BrandIconButtonBody(configuration: configuration, isSelected: isSelected)
    }
}

private struct BrandIconButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let isSelected: Bool

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(StudyLockTypography.bodyMedium)
            .foregroundStyle(
                isEnabled
                    ? (isSelected ? StudyLockTheme.accentText : StudyLockTheme.primaryText)
                    : StudyLockTheme.tertiaryText
            )
            .padding(.horizontal, StudyLockSpacing.xs + 2)
            .padding(.vertical, StudyLockSpacing.xs)
            .frame(minWidth: 30, minHeight: 28)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(
                        configuration.isPressed || isHovered
                            ? StudyLockTheme.subtleSurface
                            : (isSelected ? StudyLockTheme.accentSelection : StudyLockTheme.elevatedSurface)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .stroke(
                        isSelected ? StudyLockTheme.primaryAccent : StudyLockTheme.hairlineBorder,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
            .onHover { hovering in
                isHovered = hovering
            }
    }
}

extension View {
    func brandTextField(isFocused: Bool) -> some View {
        padding(.horizontal, StudyLockSpacing.sm)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .fill(StudyLockTheme.elevatedSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: StudyLockSpacing.controlRadius, style: .continuous)
                    .stroke(
                        isFocused ? StudyLockTheme.focusRing : StudyLockTheme.hairlineBorder,
                        lineWidth: isFocused ? 2 : 1
                    )
            )
    }
}
