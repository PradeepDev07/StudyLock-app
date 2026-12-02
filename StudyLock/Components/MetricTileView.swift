import SwiftUI

struct MetricTileView: View {
    let title: String
    let value: String
    let subtitle: String
    let systemImage: String
    var tone: BadgeTone = .accent

    var body: some View {
        CardContainer(padding: StudyLockSpacing.md, fillHeight: true) {
            VStack(alignment: .leading, spacing: StudyLockSpacing.xs) {
                HStack(alignment: .top, spacing: StudyLockSpacing.xs) {
                    Text(title)
                        .font(StudyLockTypography.caption)
                        .foregroundStyle(StudyLockTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: StudyLockSpacing.xs)
                    Image(systemName: systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tone.foreground)
                        .accessibilityHidden(true)
                }

                Text(value)
                    .font(StudyLockTypography.metricValue)
                    .foregroundStyle(StudyLockTheme.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Spacer(minLength: 0)

                Text(subtitle)
                    .font(StudyLockTypography.caption)
                    .foregroundStyle(StudyLockTheme.tertiaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue("\(value), \(subtitle)")
    }
}
