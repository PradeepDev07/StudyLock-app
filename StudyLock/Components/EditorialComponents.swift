import SwiftUI

/// Editorial page header used across the app. The eyebrow grounds the page,
/// the serif title gives it a point of view, and actions stay on the same line
/// on wide windows.
struct PageHeader<Actions: View>: View {
    let eyebrow: String
    let title: String
    let subtitle: String?
    let actions: Actions

    init(
        _ eyebrow: String,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.eyebrow = eyebrow
        self.title = title
        self.subtitle = subtitle
        self.actions = actions()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: StudyLockSpacing.xl) {
                titleBlock
                Spacer(minLength: StudyLockSpacing.lg)
                actions
            }

            VStack(alignment: .leading, spacing: StudyLockSpacing.md) {
                titleBlock
                actions
            }
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
            Text(eyebrow.uppercased())
                .font(StudyLockTypography.eyebrow)
                .tracking(1.7)
                .foregroundStyle(StudyLockTheme.accentText)

            Text(title)
                .font(StudyLockTypography.pageTitle)
                .foregroundStyle(StudyLockTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)

            if let subtitle {
                Text(subtitle)
                    .font(StudyLockTypography.body)
                    .foregroundStyle(StudyLockTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension PageHeader where Actions == EmptyView {
    init(_ eyebrow: String, title: String, subtitle: String? = nil) {
        self.init(eyebrow, title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct SectionHeading: View {
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: StudyLockSpacing.md) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(StudyLockTypography.sectionTitle)
                    .foregroundStyle(StudyLockTheme.primaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                }
            }
            Spacer(minLength: StudyLockSpacing.sm)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(TertiaryActionButtonStyle())
            }
        }
    }
}

/// A restrained progress ring. It is deliberately thin and quiet, so the
/// number inside remains the hero.
struct FocusRing: View {
    var progress: Double
    var lineWidth: CGFloat = 10
    var tint: Color = StudyLockTheme.primaryAccent
    var track: Color = StudyLockTheme.hairlineBorder
    var glow: Bool = true

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(track, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            Circle()
                .trim(from: 0, to: max(clampedProgress, 0.001))
                .stroke(
                    AngularGradient(
                        colors: [tint.opacity(0.42), tint, tint.opacity(0.78), tint],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: glow ? tint.opacity(0.32) : .clear, radius: glow ? 10 : 0)
        }
        .accessibilityHidden(true)
    }
}

struct IconTile: View {
    let systemName: String
    var tint: Color = StudyLockTheme.primaryAccent
    var size: CGFloat = 38

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.30, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                    .stroke(tint.opacity(0.16), lineWidth: 1)
            )
            .accessibilityHidden(true)
    }
}

struct FocusStatView: View {
    let label: String
    let value: String
    var icon: String? = nil
    var tint: Color = StudyLockTheme.primaryAccent
    var valueColor: Color = StudyLockTheme.primaryText
    var labelColor: Color = StudyLockTheme.secondaryText

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(tint)
                }
                Text(label.uppercased())
                    .font(StudyLockTypography.eyebrow)
                    .tracking(1.1)
                    .foregroundStyle(labelColor)
            }
            Text(value)
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}
